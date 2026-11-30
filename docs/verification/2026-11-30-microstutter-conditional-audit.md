# Q3DM4 microstutter: conditional interval audit — 30 November 2026

This analysis reuses the adjacent 600-frame Q3DM4 / three-bot QPC logs in
`build/reference/controls_render_replay/present_pacing/`. Both runs used the
same generated replay binary, 2560×1440 hardware OpenGL and fixed 20 ms
simulation steps; VSync was the only setting changed. Presentation intervals
are QPC times between calls to `window.present()`, not measured monitor
scanout. The process-wide `gc_stat(18)` counter reports cooperative GC-pause
ticks; its delta cannot identify which thread was paused or prove that GC
alone caused a specific long interval.

After excluding frames 1–50, each run has 550 intervals. With this host's
10 MHz performance counter, 50,000 pause ticks correspond to 5 ms.

| VSync | Condition | Intervals | Mean interval | P95 interval | Intervals ≥25 ms |
| --- | --- | ---: | ---: | ---: | ---: |
| Off | GC pause <5 ms | 536 | 11.93 ms | 20.41 ms | 10 |
| Off | GC pause ≥5 ms | 14 | 38.26 ms | 44.33 ms | 14 |
| Off | GC <5 ms and worker wait <5 ms | 444 | 10.83 ms | 17.10 ms | 3 |
| On | GC pause <5 ms | 536 | 16.45 ms | 19.56 ms | 6 |
| On | GC pause ≥5 ms | 14 | 35.74 ms | 38.79 ms | 14 |
| On | GC <5 ms and worker wait <5 ms | 526 | 16.35 ms | 18.95 ms | 3 |

A fresh 600-frame Q3DM4 replay of the current source, with the same three
bots, resolution, fixed step and VSync-on setting, also passed. After frame
50, its 550 presentation intervals had a 16.664 ms median, 18.397 ms P95,
31.455 ms P99 and 42.191 ms maximum. Exactly 14 intervals recorded at least
5 ms of GC pause, and all 14 lasted at least 25 ms; none of the other 536
intervals reached 25 ms. This independent run corroborates the GC/long-frame
association but is not a controlled performance comparison with the earlier
run. Its ignored log is at
`build/reference/controls_render_replay/lightning_microstutter_audit/moving_vsync1.log`.

All 14 intervals with at least 5 ms of recorded GC pause in each run lasted
at least 25 ms. The same gameplay locations recur in both runs, including
frames 73, 134, 136, 477 and 558. Frame 134 also loads four new scene
textures and decodes three images, so its 55–65 ms interval mixes loading
with an approximately 19–23 ms GC-pause delta. Frame 477 has no new scene
textures but still has an approximately 21–24 ms pause delta and a 39–44 ms
interval. Some long intervals have worker waits without a GC delta; the
frame-98 VSync-on interval lasted 31 ms with a 12 ms worker wait and zero
recorded pause ticks.

The 5 ms in the table is a classification threshold, not the GC duration of
every long frame. In the VSync-on run, frame 477 took 38.771 ms between
presentation calls and recorded 21.202 ms of GC pause ticks. Its CPU phase
log reports 30 ms in CGame, about 2 ms each in scene expansion and batching,
and 4 ms drawing; the `SwapBuffers` call took only 0.096 ms. The pause ticks
may overlap the CGame measurement and must not be added to those 30 ms.
Because GC counters are process-wide, this overlap is an inference from the
timings rather than a thread-level attribution.

The two conditional groups are observational, not counterfactual timings:
removing GC work could move work elsewhere or change collection frequency.
The fixed-step and CPU-profile instrumentation also differ from interactive
play. Nevertheless, the paired recurrence and the rarity of long intervals
without both GC-pause and worker-wait deltas make these the best measured
contributors to the current frame-time tail. With VSync on, even a frame
without those two signals has P95 18.95 ms, above a nominal 16.7 ms refresh
period, so the remaining render/scene work can still miss a refresh.
The native Windows layer already calls `timeBeginPeriod(1)`; missing timer
resolution is therefore not an explanation for these measured spikes. The
bot worker already overlaps the 3D draw, while an earlier start would race
with the CGame and material paths' shared match state.

An immediate broad allocation or GC-policy rewrite is not supported. The
existing `scene_queue.addPolysDecoded` already transfers QVM-decoded vertices
without a second copy, and the previous scene reuse experiment reduced
main-view requested bytes by about 31% without a repeatable P95/P99 gain.
The Q3DM4 replay used `CG_R_ADDPOLYTOSCENE` 450,576 times over 3,200 frames;
its decoded vertex arrays remain live until rendering, so reusing a single
scratch buffer would overwrite an earlier polygon. The tempting small-array
allocation in `fogForVertices` is not active in this path because the
productive scene has no populated `fogBounds`. A packed frame arena would
need a new polygon ABI and renderer ownership model, followed by snapshot,
fog and polygon parity tests and repeated present-interval A/B runs.
The published 1.3.15 frame-grant GC experiments reduced some percentiles at
small grants but grew the heap substantially; grants that kept memory bounded
did not establish an improvement. `local_server_worker` creates one bounded
task/result per frame, so its record allocation is unlikely to explain the
measured hundreds of kilobytes per view. A useful next experiment needs a
specific high-volume CGame trap or material-expansion allocation target,
frozen baseline/candidate binaries, and repeated identical runs with
requested-byte, pause-tick, worker-wait and presentation-interval outcomes.

See also `2026-11-30-q3dm4-present-intervals.md`,
`2026-11-30-four-path-performance-audit.md`,
`2026-11-30-scene-allocation-reuse.md`, and
`2026-11-30-frame-paced-gc.md`.
