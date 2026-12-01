# Q3DM4 frame-spike follow-up (2026-12-01)

This report records both accepted changes and rejected optimization experiments.
See the preceding
[residual-spike audit](2026-12-01-residual-frame-spikes.md) for the compiler
code-path analysis and the earlier GC-statistics comparison.

## Replay and comparison limits

All ten 3,200-frame rows below use MiniLang 1.3.16, the original Retail QVMs,
Q3DM4, three bots, fixed 20 ms simulation steps, hardware OpenGL at 2560×1440,
VSync 1, and the same test-only input sequence. `--no-gc-stats` removes every
`gc_stat` call from the generated program; the GC fields in its log are **zero
placeholders**, not observations. `PRESENT_FRAME` measures the time between
successive calls immediately before `window.present()`. It is neither an
exclusive GPU time nor a display scanout timestamp. The replay is still a
scripted game loop, not an interactive measurement of the shipped GUI.

| Source and run | Loop FPS | Present P95 | Present P99 | Intervals >=25 ms |
| --- | ---: | ---: | ---: | ---: |
| Frozen baseline A | 52.045 | 29.747 ms | 45.382 ms | 394 / 3,199 |
| Frozen baseline B | 51.001 | 31.465 ms | 48.883 ms | 453 / 3,199 |
| Provisional scene-bucket candidate A | 53.869 | 28.734 ms | 41.772 ms | 286 / 3,199 |
| Provisional scene-bucket candidate B | 54.485 | 27.593 ms | 43.690 ms | 251 / 3,199 |
| Frozen baseline C, rerun directly | 56.799 | 24.996 ms | 38.158 ms | 159 / 3,199 |
| Provisional candidate C, immediately after baseline C | 56.211 | 25.474 ms | 39.869 ms | 174 / 3,199 |
| Provisional collision-filter candidate | 49.333 | 35.982 ms | 49.726 ms | 578 / 3,199 |
| Frozen baseline D, rerun directly | 49.329 | 32.931 ms | 49.215 ms | 546 / 3,199 |
| Provisional collision-filter candidate D, immediately after baseline D | 48.439 | 34.033 ms | 51.702 ms | 596 / 3,199 |
| Final source, no diagnostic counters | 53.804 | 28.155 ms | 43.500 ms | 286 / 3,199 |

The first four results suggested an improvement; the interleaved C pair did
not reproduce one. The baseline C and D runs used the preserved pre-change executable
with the same Retail data, arguments and graphics environment, rather than
recompiling the baseline from the changed source. Gameplay, bot and
interpolation counters matched. System and driver conditions visibly changed
between runs, so these data **do not establish a causal FPS or P99 benefit**
from the provisional material buckets. The one-pass benchmark also showed no
clear improvement. A sparse synthetic multipass benchmark found temporary
buckets slower and allocating more; persistent scratch was also slightly slower
in the sparse case. The material-bucket source change was reverted.
The paired D result likewise did not show a gain from a conservative moving
brush-sweep AABB filter. Its production source and contracts were reverted.
Neither experiment is included in the final game build. The final-source
3,200-frame replay passed; its value lies within the variation seen across
these runs and is not evidence that the worker catch-up change raises ordinary
one-tick FPS.
The first measured interval at frame 2 is a separate first-use drawing stall
and should not be confused with the repeated combat spikes.

The comparable logs are under
`build/reference/controls_render_replay/release1316_no_gc_stats/` and
`build/reference/controls_render_replay/res_batch_no_stats/`, plus
`final_collision_1316/moving_vsync1.log`, `final_clean_1316/moving_vsync1.log`, `baseline_d.log`, and
`candidate_d.log` under `build/reference/controls_render_replay/`. The
preserved candidate A and B files have `_a` and `_b` suffixes; baseline C is
`moving_vsync1_c.log`.

## Combat burst: exact cache mix

The 2,800-frame diagnostic run at
`build/reference/controls_render_replay/res_batch_diagnostic/moving_vsync1.log`
enables CPU-phase, CGame cache, mark and worker timing. Its overhead makes its
frame times unsuitable for a direct P99 comparison with the light runs above.
At frame 2779 it recorded a 47.006 ms presentation interval and 48 ms of work:

| Phase or operation | Frame 2779 |
| --- | ---: |
| CGame | 14 ms |
| Geometry preparation | 17 ms |
| 3D drawing | 12 ms |
| Main-thread worker join | 0 ms |
| `window.present()` call | 0.058 ms |
| CGame box traces | 6 hits / 24 misses (30 calls) |
| CGame mark memo | 0 hits / 16 misses (16 projections) |
| Retained mark geometry | 16 hits / 0 BSP decodes |
| Mark triangle candidates / clipper tests | 12,226 / 70 |
| Main view | 45 models / 3,874 triangles |

The mark query keys describe distinct projections; their memo table evicted
one entry for each of the 16 misses. Its geometry cache, however, served all
16 requests without decoding BSP faces. The mark loop still tests many
cached triangles against projection bounds. The 24 trace misses need their
collision results synchronously inside the original CGame QVM call. Moving
them to a later frame would change the current shot/effect result. The
collision broad-phase experiment was rejected after the paired D replay;
this table is from **before** that experiment.

## Worker stalls and the GC measurement gap

In the diagnostic replay, the worker did measurable work in 2,133 frames:
mean 4.11 ms, P95 11 ms, maximum 42 ms. Queue-to-start delay was usually
0 ms. There were 153 frames with at least 5 ms in `join`, including 22 of the
117 presentation intervals at least 25 ms. In frame 2523, the worker ran for
30 ms and the main thread joined for 27 ms; that frame's presentation interval
was 45.156 ms. This identifies actual server work as one cause of stalls,
without implying that all long frames waited on the worker.

No job in this fixed-step run needed two or more server ticks. Building only
the final snapshot of a multi-tick catch-up job cannot improve this replay's
FPS; it is covered separately by a three-tick Retail-QVM/CGame contract.
A truly nonblocking next-frame worker requires server-owned mutable VM/context
state and versioned, immutable snapshots, commands, sounds and events for the
client. Delaying `join()` alone would move the wait or race with CGame/UI.

Separately, all 14 geometry phases lasting at least 25 ms in this diagnostic
run had fewer than 2.5 million `QueryThreadCycleTime` cycles per wall
millisecond. The earlier baseline showed the same low-cycle pattern, sometimes
aligned with GC cycle transitions. This ratio does **not** measure time blocked
on `heap_monitor`: CPU frequency, preemption and other waits can change it.
Because `--no-gc-stats` was used here, zero logged `gc_pause_ticks` cannot
assign or exclude a GC cycle. A direct compiler-side wait measurement is the
next prerequisite for a causal collector fix.

## Accepted game changes and verification

The local server worker now builds and publishes the final snapshot once after
all fixed-step catch-up ticks. It still executes every game tick and keeps the
existing join boundary. The local host previously retained only the newest
snapshot, so intermediate snapshots could not be read by CGame, but snapshot
numbers during catch-up now advance once rather than once per tick. The
three-tick Retail-QVM/CGame probe passed on Q3DM1 without active bots. It
does not establish three-bot event or audio parity, nor an FPS gain in the
usual one-tick frame.

Opt-in, reusable CGame collision-cache and mark-projection counters now expose
the per-frame hit, miss, bypass and triangle mix. Separate opt-in worker
timestamps measure queue delay, each server phase and join. Normal gameplay
leaves this telemetry disabled. The release-compiler contracts passed: 50
CGame cache cases, 37 mark-fragment cases plus five exact Baseq3 oracle
records, and 36 scene-batch cases. A single/dense/sparse scene-bucket
benchmark also passed output parity while rejecting the attempted optimization.
The final GUI executable built with MiniLang 1.3.16 and completed a 16-frame
Q3DM4 original-QVM smoke test with exit code zero.

## Final diagnostic after reverting both experiments

The final-source, 2,800-frame Q3DM4 diagnostic at
`build/reference/controls_render_replay/final_diag_1316/moving_vsync1.log`
passed with three bots. This run enables CPU-phase and cache counters, so its
52.843 loop FPS and 45.969 ms presentation P99 should not be compared as a
lightweight FPS result. At the recurrent combat burst in frame 2779, the
presentation interval was 49.516 ms:

| Work in frame 2779 | Measured time or count |
| --- | ---: |
| CGame | 14 ms |
| Dynamic expansion, material, batching and retained world | 19 ms |
| Drawing | 15 ms |
| Worker join | 0 ms |
| `window.present()` call | 0.069 ms |
| CGame box traces | 6 hits / 24 misses |
| Mark memo | 0 hits / 16 misses |
| Mark geometry | 16 cache hits / 0 decodes |
| Mark triangle candidates / clipper tests | 12,226 / 70 |

The worker ran in 2,442 frames, averaging 4.33 ms when active (P95 12 ms,
maximum 38 ms). There were 262 joins of at least 5 ms, overlapping 104 of
290 presentation intervals of at least 25 ms. In frame 1440, bot work took
34 of the worker's 38 ms, the main thread joined for 34 ms and presentation
took 52.835 ms. Frame 1788 shows a different worker path: snapshot building
took 26 of 34 ms, join took 25 ms and presentation took 43.765 ms. Therefore
bot AI and snapshot building both need attention; CGame/geometry bursts such as
frame 2779 remain even when the join costs nothing. No fixed-step frame in
this run needed more than one server tick, so the accepted catch-up snapshot
change could not affect these measurements.

Fifteen of the sixteen geometry phases lasting at least 25 ms executed fewer
than 2.5 million measured main-thread cycles per wall millisecond. That is
consistent with waiting or descheduling, but cannot distinguish a compiler
heap-monitor wait from the OS or another blocking call. With `gc_stat`
removed, the GC fields are placeholders here too.

## Specific compiler instrumentation request

Please add an opt-in, allocation-free QPC profile to the MiniLang concurrent
runtime, with bounded count/sum/max and timestamped outlier records readable
*after* the run:

1. Time each mutator wait to acquire `heap_monitor` in `fn_heap_enter`, tagging
   TLAB refills separately from direct/large allocations.
2. Time the monitor-held free-range snapshot and mark-bitmap preparation at
   GC-cycle start, separately from the reported world-stop window.
3. Time the monitor-held free-list coalescing/publication at GC-cycle end.
4. Align these events to the game's QPC presentation timestamps. Avoid making
   the readout depend on `gc_stat`, because compiling a `gc_stat` call currently
   enables an extra full free-bin scan under the monitor.

The relevant 1.3.16 paths are the [cycle-start critical section](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L1686-L1709),
[cycle-end merge](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L2719-L2779)
and [mutator monitor entry](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_threads.ml#L452-L493).
If the measured wait is material, move metadata preparation/coalescing out of
the long critical sections or publish bounded chunks while preserving TLAB,
frontier and concurrent-marker invariants. No compiler source was changed in
this MiniQuake3 follow-up.

## Reproduce the diagnostic

```powershell
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --no-gc-stats --label final_clean_1316
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 2800 --fixed-step-ms 20 --cpu-profile --profile-min-ms 25 --present-profile --swap-interval 1 --no-gc-stats --cache-profile-frame 2779 --worker-profile --label final_diag_1316
```

The final lightweight replay passed 3,200 frames at 53.804 loop FPS and
43.500 ms presentation P99. GPU, driver and background load must be held
comparable to make an FPS or P99 improvement claim.
