# Residual Q3DM4 frame spikes after MiniLang 1.3.16 (2026-12-01)

## Scope and measurement limits

This audit uses the pinned 1.3.16 compiler, original Retail QVMs and `pak0.pk3`,
Q3DM4 with three bots, 3,200 fixed 20 ms simulation steps, 2560×1440, VSync 1,
and hardware OpenGL on an RTX 5080. The replay uses the productive game loop
with test-only input. The principal comparison is
`build/reference/controls_render_replay/release1316/moving_vsync1.{json,log}`.
CPU and QVM overlays are separate diagnostic executables; they change frame
times and must not be used as if they were identical production measurements.

Every prior run of this replay generator injects `gc_stat` calls, including the
otherwise light presentation profile ([replay generator](../../scripts/test_ingame_controls_render.py)).
The normal GUI source does not call `gc_stat`. This distinction changes the
generated compiler runtime at GC completion, so the baseline below is **not**
a direct frame-time measurement of the unmodified GUI executable. Two matching
`--no-gc-stats` replays below get closer to its collector code path, while
remaining scripted replays rather than interactive GUI measurements.

## Presentation intervals in the existing replay

The 1.3.16 replay passed gameplay and interpolation checks. `PRESENT_FRAME`
times the interval between consecutive instants immediately before
`window.present()`, approximately successive presents. It is not a GPU busy
time or display scanout timestamp.

| Measure | Result |
| --- | ---: |
| Intervals | 3,199 |
| P50 / P95 / P99 | 16.791 / 31.498 / 46.962 ms |
| Intervals at least 25 ms | 317 (9.9%) |
| At least 25 ms, frames 2–2400 | 135 / 2,399 |
| At least 25 ms, frames 2401–3200 | 182 / 800 |
| At least 50 ms | 23, of which 17 are in frames 2401–3200 |
| No measured GC stop-window delta and no worker wait, among the 317 | 170 |
| Worker wait at least 5 ms, among the 317 | 66 |
| `SwapBuffers` call P99 | 0.251 ms |

The counts for GC, worker, and drawing overlap. A zero `gc_stat(18)` delta
only means no **timed world-stop window** was observed in that interval; it
does not exclude heap-monitor contention or concurrent collector work.
The late clustering is a real property of this deterministic replay, while
the exact P99 varies between runs. The first measured interval, ending at
frame 2, takes 165.312 ms and includes 155 ms in the broad 3D draw phase.
It is a separate first-use/warmup case.

## Replay comparison without compiled GC statistics

The new `--no-gc-stats` mode removes every `gc_stat` reference from the
generated source. Both 3,200-frame runs passed with the same game sources,
original QVMs, input sequence and runtime flags as the preceding replay. The
two no-stat runs used the **same executable hash**. Their GC fields are
explicitly marked as zero placeholders, not measurements.

| Measure | With `gc_stat` | Without, run A | Without, run B |
| --- | ---: | ---: | ---: |
| Presentation P99 | 46.962 ms | 45.382 ms | 48.883 ms |
| Intervals at least 25 ms | 317 | 394 | 453 |
| Intervals at least 50 ms | 23 | 21 | 24 |
| Loop FPS | 53.247 | 52.045 | 51.001 |
| Frame 2779 interval | 51.043 ms | 57.190 ms | 50.595 ms |

The result is mixed and run-to-run variance is material. Removing the
diagnostic full-bin scan **did not remove the frame spikes** and has no
demonstrated overall smoothness benefit. It does not rule out waits on the
collector's start-side snapshot or end-side free-list merge, which remain in
both compiled variants. The no-stat runs are at
`build/reference/controls_render_replay/release1316_no_gc_stats/`;
`moving_vsync1_a.json` preserves run A.

## CPU-phase and QVM evidence

A current-source CPU-only overlay at
`build/reference/controls_render_replay/release1316_cpu/moving_vsync1.log`
passed all 3,200 frames. It recorded 41 geometry phases at least 20 ms long.
In **31 of those 41**, the main thread had fewer than 2.5 million
`QueryThreadCycleTime` cycles per elapsed geometry millisecond and one GC
cycle-start or background-completion event (19 starts, 12 completions). The
other ten had neither a GC transition nor the low cycle ratio. All 30 geometry
phases at least 25 ms long had a GC transition and low cycle ratio. Normal
5–10 ms geometry phases in the same diagnostic run had about 4.31 million
cycles per elapsed millisecond at the median; the at-least-20-ms cohort had
about 1.34 million. A cycle/wall ratio is **not a calibrated CPU-time or lock
wait measurement**; CPU frequency and instrumentation can affect it. The
phase-specific coincidence warrants a direct lock-wait test.

A second CPU-phase overlay with `--no-gc-stats` and the current source also
passed all 3,200 frames. It recorded 28 geometry phases at least 20 ms long;
16 of its 17 geometry phases at least 25 ms long had fewer than 2.5 million
thread cycles per elapsed millisecond. Its median ratio was 4.31 million for
5–10 ms geometry phases and 1.46 million for the at-least-25-ms phases.
Presentation P99 was 47.792 ms, with 404 intervals at least 25 ms. The
corresponding log is under
`build/reference/controls_render_replay/release1316_no_gc_stats_cpu/`.
This shows the low cycle/wall pattern persists when the diagnostic free-bin
scan is absent. Its GC event fields are zero placeholders, so this run cannot
assign those 16 phases to specific collector transitions. The `CPU_VIEW`
central-requested-byte field is also a zero placeholder in this mode. A
direct monitor wait and thread CPU-time measurement remains necessary.

The stable combat burst at frame 2779 is distinct: 51.043 ms in the lighter
replay and about 50 ms in the deep QVM overlay, with no measured GC stop
window or worker wait in either. The deep overlay records 14 ms CGame,
18 ms geometry and 13 ms 3D drawing. Its original CGame QVM makes 30 world
box traces (7.00 ms host wall time) and 16 mark-fragment calls (2.18 ms).
The main view jumps from 11 models / 1,028 triangles in frame 2778 to
45 models / 3,874 triangles in frame 2779. These trap times are diagnostic
wall times, not isolated production CPU costs. [CGame collision cache](../../src/mq3/vm/cgame_collision_cache.ml)
already handles repeated static queries; its hit/miss rate for this burst is
not logged. The original CGame needs collision and fragment results in the
same QVM call, so simply postponing those computations changes gameplay and
effect behavior.

The QVM overlay also showed individual 18–27 ms host-trap wall readings in
unrelated operations. Only four of those 21 frame numbers reached 25 ms in
the lighter replay. This pattern is **not established as a production trap
problem**. The QVM profiler measures wall time around callbacks
([host timing](../../native/qvm_exec.c)); it cannot tell computation from
descheduling or a lock wait. The overlay's P99 was 48.844 ms versus
46.962 ms in the lighter run. This is consistent with the extra diagnostic
work, but run-to-run variance prevents a causal comparison.

In that deep diagnostic run, the optional OpenGL GPU timestamp interval had
P99 6.294 ms. The interval can include idle time and is not exclusive GPU
work; it is still much shorter than the slow CPU frames on this host.
Windows `timeBeginPeriod(1)` is already enabled in the
[native window layer](../../native/playable_win32.c), and the main loop sleeps
only when its own frame work took less than 1 ms. Timer granularity or an
extra sleep is therefore not a supported explanation for these 25–65 ms
combat intervals.

The local bot/server [worker](../../src/mq3/client/local_server_worker.ml)
is another bounded cause. The main loop submits it after geometry and joins
after drawing ([game loop](../../src/mq3/client/qvm_preview_app.ml)). In the
lighter replay 66 of 317 long intervals waited at least 5 ms for it; the
largest wait was 33 ms. The worker and main thread currently share mutable
match/context state. Moving `join()` alone would move the wait into the next
frame or introduce a race. A nonblocking design needs an independently owned
worker state and versioned, immutable result snapshots.

## Why the GC stop counter is incomplete

The official 1.3.16 compiler [starts a concurrent cycle](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L1686-L1709)
with `heap_monitor` held while it snapshots free ranges and clears a mark
bitmap, **before** it begins the timed world-stop window. At cycle completion,
it [holds the monitor while merging free blocks](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L2719-L2779).
Mutators acquire this same monitor on central allocation and TLAB refill
([thread runtime](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_threads.ml#L452-L493)).
Thus a main-thread allocation can wait for GC-related work without a large
`gc_stat(18)` stop-window value. The code path and frame correlation are
established; the wait duration at the monitor is not yet directly timed.

There is an additional replay-specific effect: the compiler conditionally
emits a free-bin statistics scan at completion when application code calls
`gc_stat` ([conditional call](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L2719-L2733),
[gate](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.16/mlc/codegen/codegen_memory.ml#L2913-L2928)).
The replay generator calls `gc_stat` even without `--cpu-profile`; the GUI
source does not. Therefore the replay may exaggerate completion-side lock
holds. Start-side snapshot and bitmap work remain in both builds. A small
GC stop counter alone cannot prove that the collector is uninvolved.

## Ordered remedy and verification plan

1. **Measure actual wait before changing the compiler.** Add opt-in QPC and
   Windows thread CPU-time stamps around `fn_heap_enter`, GC snapshot/bitmap
   preparation, free-block publication and each scene subphase. Distinguish
   TLAB refills from larger direct allocations. Use a bounded trace buffer,
   then report spikes after the run. `gc_stat(18)` alone is insufficient.
2. **Shorten confirmed compiler critical sections.** Prepare metadata and
   coalesce detached free ranges outside `heap_monitor`; publish free ranges
   in small safe chunks or with a bounded swap. Keep the frozen frontier,
   TLAB retirement and concurrent marker invariants intact. Remove the
   diagnostic full-bin scan from the locked path or maintain its counts
   incrementally. Verify with the compiler's concurrent-GC/fragmentation
   tests, then rebuild and replay MiniQuake3. A larger TLAB alone would not
   cover objects above the compiler's small-allocation cutoff.
3. **Reduce real scene work.** [Scene preparation](../../src/mq3/client/qvm_preview_app.ml)
   rebuilds each view each frame. [Scene batching](../../src/mq3/renderer/qvm_scene_batch.ml)
   converts triangles twice, and [material refresh](../../src/mq3/renderer/playable_world_batch.ml)
   scans the complete triangle list for every pass. First group triangle
   indexes by material once per view, preserving render order and fallbacks;
   then retain unchanged entity geometry with conservative invalidation for
   animation, lights, shaders and portals. Do not defer visible geometry
   across frames. Measure subcalls and pixel/contract parity before claiming
   a P99 benefit.
4. **Target remaining synchronous bursts and worker waits.** Log CGame cache
   hits/misses and BSP/mark work in the 2779 sequence before altering
   collision code. Optimize measured misses while preserving exact trace
   results. Separately time worker queue/start/finish/join; only then consider
   a snapshot pipeline to remove joins. The first-use 3D draw stall can be
   isolated and, if repeatable, moved into loading through scene prewarm.

For every candidate, use the same source, compiler flags, map, input sequence
and graphics mode. Require Retail QVM/gameplay checks, bounded memory,
presentation P95/P99 and spike-count comparisons; average FPS is not enough.

## Reproduction

```powershell
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --label release1316
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --cpu-profile --profile-min-ms 25 --present-profile --swap-interval 1 --label release1316_cpu
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --no-gc-stats --label release1316_no_gc_stats
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --cpu-profile --profile-min-ms 25 --present-profile --swap-interval 1 --no-gc-stats --label release1316_no_gc_stats_cpu
```
