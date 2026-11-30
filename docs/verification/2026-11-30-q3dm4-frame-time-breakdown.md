# Q3DM4 frame-time breakdown — 30 November 2026

## Method

The committed `ad097d11` version ran the productive Windows hardware OpenGL
loop for 3,200 deterministic Q3DM4 frames with three Retail bots, a requested
2,560×1,440 mode and a 20 ms game-clock step on an NVIDIA RTX 5080. The replay
logged every frame's phase boundaries, its Cgame/geometry/render subphases and
the native OpenGL CPU calls. All 3,200 frames passed the movement and snapshot
interpolation checks. The native trace has six startup records before frame 1;
alignment of its `spanMs` with the render interval gives an offset of +5 records
(median difference 0.30 ms).

These are elapsed **CPU-side frame-work** times, measured with the engine's
millisecond clock. The means average 3,200 frames; each per-frame percentile
has 1 ms resolution. Native OpenGL call and `SwapBuffers` timings use the
high-resolution Windows counter. The trace does not measure GPU execution or
display scanout. Per-phase percentiles can occur on different frames and must
not be added together.

## Complete frame

The top-level phases are disjoint and add to the 13.52 ms mean frame work.
The late column covers frames 2400–3200, where combat and extra views raise
the frame time. Percentiles cover the complete 3,200-frame run.

| Phase | Mean, all | Mean, late | P95, all | P99, all | Share of mean |
| --- | ---: | ---: | ---: | ---: | ---: |
| Game, Cgame, UI | 3.23 ms | 4.30 ms | 6 ms | 10 ms | 23.9% |
| View and scene geometry | 4.42 ms | 5.75 ms | 10 ms | 23 ms | 32.7% |
| HUD, sound commands, uploads | 0.31 ms | 0.32 ms | 1 ms | 2 ms | 2.3% |
| 3D drawing, worker join, overlays, present | 5.44 ms | 6.21 ms | 11 ms | 25 ms | 40.2% |
| Audio sample generation/submission | 0.13 ms | 0.16 ms | 1 ms | 1 ms | 1.0% |
| **Total frame work** | **13.52 ms** | **16.75 ms** | **27 ms** | **41 ms** | **100%** |

The median frame took 12 ms. Late combat frames had a 35 ms P95 and a 46 ms
P99. The 3,200-frame loop completed in 43.47 s, or 73.61 FPS including replay
bookkeeping outside the measured frame-work boundary.

## Nested costs

Every row below is already included in its parent phase above. The native
OpenGL and swap rows are diagnostics within drawing/presentation; adding them
to the total would count the same time twice.

| Parent | Subphase | Mean | P95 | P99 |
| --- | --- | ---: | ---: | ---: |
| Simulation | Retail Cgame VM | 3.13 ms | 6 ms | 10 ms |
| Simulation | Local game bookkeeping on main thread | 0.09 ms | 1 ms | 1 ms |
| Simulation | UI VM and frame refresh | 0.01 ms | 0 ms | 1 ms |
| Geometry | Entity/polygon expansion | 1.62 ms | 4 ms | 6 ms |
| Geometry | Scene batch construction | 1.93 ms | 5 ms | 7 ms |
| Geometry | Material preparation | 0.40 ms | 1 ms | 2 ms |
| Geometry | World visibility selection | 0.15 ms | — | — |
| Geometry | Retained-world rebuild | 0.27 ms | 1 ms | 2 ms |
| Geometry | Portal preparation | 0.01 ms | 0 ms | 0 ms |
| HUD/assets | HUD refresh | 0.18 ms | 1 ms | 1 ms |
| HUD/assets | Apply sound commands | 0.12 ms | 1 ms | 1 ms |
| HUD/assets | Video binding and texture upload | 0.01 ms | 0 ms | 1 ms |
| Render | 3D drawing, including sky and flares | 3.68 ms | 8 ms | 21 ms |
| Render → 3D | World materials | 1.84 ms | 5 ms | 8 ms |
| Render → 3D | Entities/scene | 1.46 ms | 4 ms | 6 ms |
| Render → 3D | Sky, flares, depth and other draw work | 0.38 ms | 1 ms | 1 ms |
| Render | Remaining wait for local bot/server worker | 1.37 ms | 6 ms | 11 ms |
| Render | HUD and console overlay draw | 0.32 ms | 1 ms | 1 ms |
| Render | Present call | 0.06 ms | 1 ms | 1 ms |
| Render subset | Native OpenGL draw calls, CPU time | 1.02 ms | 1.54 ms | 2.55 ms |
| Present subset | `SwapBuffers`, CPU time | 0.04 ms | 0.06 ms | 0.14 ms |

The bot worker runs concurrently with 3D drawing. Its full job duration is
therefore not another amount to add; only the remaining 1.37 ms mean join
wait extends the main frame on average.

## Slow frames

There were 189 frames at or above 25 ms. Their largest top-level phase was
geometry in 82 frames, rendering in 75, simulation in 28, HUD/assets in three
and audio in one. Within the 75 render-dominated frames, 51 were led by 3D
drawing, 20 by the worker join and four by overlays. Foreground or background
GC occurred in 127 of the 189 slow frames; this is a correlation, not proof
that GC caused each spike.

Frame 2 took 211 ms, including 196.58 ms inside native OpenGL draw calls,
consistent with one-time driver work. After frame 99, the longest frame was
58 ms. In that late frame (2798), 26 ms was scene drawing, 15 ms geometry,
9 ms simulation and only 1.68 ms native OpenGL calls. Other 50+ ms late
frames similarly had large MiniLang scene/world phases with roughly 1–3 ms
native draw calls. This points to CPU work, scheduling and GC as the current
sources of uneven frame delivery; the trace cannot establish GPU time.

## Reproduction

```powershell
$env:MQ3_RENDER_PROFILE='1'
$env:MQ3_RENDER_PROFILE_FILE=(Join-Path (Get-Location).Path 'build/reference/controls_render_replay/frame_time_full/native.log')
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --cpu-profile --profile-min-ms 1 --label frame_time_full
```

The ignored outputs are `build/reference/controls_render_replay/frame_time_full/moving.log`
and `native.log`. The test-only `CPU_STAGE` records supplement `CPU_FRAME`
without changing the productive game loop.
