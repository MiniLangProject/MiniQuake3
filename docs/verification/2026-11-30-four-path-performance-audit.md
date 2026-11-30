# Q3DM4 four-path performance audit — 30 November 2026

This audit used the published MiniLang 1.3.9 compiler, Retail QVMs and
`pak0.pk3`, hardware OpenGL on an RTX 5080, a 2,560×1,440 Q3DM4 replay with
three bots, 3,200 fixed 20 ms simulation steps and VSync off. The replay's
input and gameplay counters were checked on each complete run. Frame work
percentiles measure the application loop, not display presentation intervals.
Instrumentation adds overhead, so comparisons below are directional unless
they use the same diagnostic build and workload.

## 1. Per-view geometry and cache

The test-only `--cpu-profile` overlay now prints a `CPU_VIEW` record for each
view on slow frames, with entities, polygons, triangles, model and sprite
counts, expansion/material/batching time, MD3 frame and transform cache misses,
central allocator requested-byte delta and cooperative-GC pause-tick delta.
The central requested-byte counter is a proxy for allocation traffic, not
live memory or a per-thread allocation count. GC pause ticks are process-wide.

The principal view on late combat frames had about 50–94 entities and
2,500–3,900 expanded triangles. Some slow frames had no MD3 cache misses.
Increasing the retained MD3 frame cache from 32 to 128 slots reduced mean
frame misses on sampled late slow views from 8.02 to 5.00 and transform
misses from 29.25 to 20.62. The complete candidate run reached 71.66 FPS,
work P95 26 ms and P99 43 ms; the preceding instrumented 32-slot run reached
72.20 FPS, P95 27 ms and P99 42 ms. The candidate also committed about
16 MiB more heap at frame 3,000. The two runs had different QVM diagnostics,
so this is not a controlled speedup comparison, but it gives no reason to
ship the larger cache. The production cache remains at 32 slots.

## 2. Bot worker and waits

The `--qvm-profile` replay now instruments the *actual worker thread* through
an isolated source copy. Previously the main-thread profile missed its game
VM traps. The worker emits entry/trap records for jobs lasting at least
12 ms. Among the 86 captured `BOTAI_START_FRAME` records in the final run,
mean host time was 13.89 ms, P95 31.19 ms and maximum 36.78 ms. These are
conditional slow-job figures, not the average of every bot tick. In those
jobs, `G_TRACE` accounted for 394.8 ms, `BotMoveToGoal` 242.7 ms,
`BotChooseNBGItem` 164.5 ms and `BotUpdateEntity` 119.3 ms in aggregate.

Most long worker waits coincided with GC pauses, but two frames show an
independent AI cost: frame 2,128 waited 18 ms with zero GC pause ticks while
`BOTAI_START_FRAME` took 17.9 ms, including 7.53 ms of
`BotChooseNBGItem`; frame 3,128 waited 16 ms with zero GC pause ticks while
the bot frame took 13.99 ms, including 5.34 ms of `BotMoveToGoal`.
The existing route-time cache already reduced item selection in a previous
[paired experiment](2026-11-30-q3dm4-worker-route-profile.md). These profiles
do not support another broad worker rewrite without a narrower target and
parity check.

## 3. Cgame traps and pauses

Across the 3,200 frames, `CG_DRAW_ACTIVE_FRAME` recorded 8,272 ms host time
(about 2.59 ms per call) and 1,721 ms native VM time. The largest host trap
totals were `CG_CM_BOXTRACE` 2,091 ms over 63,390 calls,
`CG_R_ADDPOLYTOSCENE` 1,236 ms over 450,576 calls,
`CG_CM_MARKFRAGMENTS` 880 ms over 5,924 calls,
`CG_R_DRAWSTRETCHPIC` 695 ms over 441,418 calls and
`CG_GETSNAPSHOT` 535 ms over 1,279 calls. Box traces and mark fragments
already use bounded caches in `extendedCgameHost`; adding a second cache
would duplicate that work. Individual 20+ ms trap readings often coincided
with GC pauses, so their wall time should not be read as pure trap compute.

The second complete replay reached 73.79 FPS, work P50/P95/P99 of
12/26/42 ms, and had 190 frames at or above 25 ms. Of those, 124 had at
least 100,000 cooperative-GC pause ticks. The host's performance counter
frequency was 10 MHz, making that threshold 10 ms. Every sampled frame
with expansion >=15 ms (25/25) or scene batching >=15 ms (16/16) had at
least 5 ms of GC pause ticks. The same was true for 17/18 Cgame frames,
16/16 scene draw frames and 11/13 worker waits at or above 15 ms. The
counter is process-wide and a pause can land in any phase; this is strong
correlation, not a causal decomposition of each spike. Prior 256 MiB
threshold and frame-paced-GC experiments did not yield a reliable overall
gain without higher memory use, so no GC policy change was made here.

## 4. GPU interval and thread scheduling

`MQ3_RENDER_PROFILE=1` plus `MQ3_RENDER_PROFILE_GPU=1` adds an optional,
bounded 64-slot OpenGL timer-query ring to the native profile. It records
GPU timestamps at frame begin and immediately before `SwapBuffers`, resolves
old queries asynchronously during play, and writes `GPU_FRAME` lines at
shutdown. It does not call `glFinish` during play. The GPU measurement is a
timestamp *interval*, which can contain GPU idle time; it is not exclusive
GPU busy time and cannot be added to overlapping CPU phase times. If timer
queries are unavailable, the profile reports `GPU timerQuery=unsupported`.
Without the GPU option, render profiling retains its normal CPU path.

All 3,206 recorded intervals resolved in the final replay. Mean GPU interval
was 0.623 ms, P95 1.87 ms, P99 2.84 ms and maximum 10.29 ms. The first
profile run gave mean 0.844 ms, P95 2.09 ms and P99 5.76 ms. These are
small beside the 25–42 ms slow CPU frames, which rules out GPU saturation
as the principal cause *on this host and replay*. A Windows Performance
Recorder CPU trace could not be started: `wpr -start CPU -filemode` returned
`0xc5585011` (system-performance profiling policy). Application timestamps
and the actual worker-thread QVM profile identify worker compute and join
time, but do not separate ready-to-run delay from OS scheduler wait.

## Reproduction and checks

Set `MQ3_RENDER_PROFILE=1`, `MQ3_RENDER_PROFILE_GPU=1` and
`MQ3_RENDER_PROFILE_FILE=<absolute log path>`, then run
`python scripts/test_ingame_controls_render.py --published-compiler
--data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3
--width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --cpu-profile
--qvm-profile --profile-min-ms 25 --label four_paths_worker`.
The native output contains CPU `FRAME`, `GPU_FRAME` and timer-query status;
the replay's `moving.log` contains `CPU_FRAME`/`CPU_VIEW`, and
`moving.qvm-profile.log` contains main- and worker-thread VM records.
Worker diagnostics use a source copy under the replay output; production
source and behavior are unaffected.

The final run passed all 3,200 gameplay checks. The optional timer-query
native contract passed on this host. More hardware and interactive play
testing remain necessary before claiming universally smooth motion.
