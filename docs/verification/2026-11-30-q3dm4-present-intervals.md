# Q3DM4 presentation intervals — 30 November 2026

The productive Windows replay now has an optional `--present-profile` mode.
It samples `QueryPerformanceCounter` immediately before each
`window.present()` call, which enters the native `SwapBuffers` path, and once
after the call. Buffers for the counter and per-frame records are allocated
before the game loop; records are printed only after the replay ends. The
interval is **call-site to call-site**, not the physical monitor scanout time.
The report also records the current frame's worker wait, texture-upload stage
and 3D draw time, plus process-wide GC pause ticks between present calls.
These quantities can overlap and do not by themselves prove unique causation.

Two 600-frame Q3DM4 runs used the same generated replay executable, original
Retail QVMs, three bots, 2560×1440 hardware OpenGL and a fixed 20 ms
simulation step. Only `r_swapInterval` changed through a test-only environment
override. The executable and generated-app SHA-256 values match across both
JSON reports. This is one adjacent pair on this Windows host, not a population
estimate.

| VSync | FPS | Present interval P50 | P95 | P99 | Max | Intervals ≥25 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Off | 73.48 | 11.427 ms | 25.844 ms | 40.172 ms | 182.528 ms | 32/599 |
| On | 56.50 | 16.668 ms | 26.369 ms | 38.771 ms | 250.856 ms | 32/599 |

The maximum in both runs is frame 2, a startup draw. After excluding frames
1–50, the 550 intervals are:

| VSync | P50 | P95 | P99 | Max | Intervals ≥25 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Off | 11.049 ms | 24.144 ms | 39.126 ms | 65.408 ms | 24/550 |
| On | 16.651 ms | 22.534 ms | 37.157 ms | 54.989 ms | 20/550 |

Among long intervals at or after frame 4, the aligned counters show:

| VSync | Long intervals | GC pause ≥5 ms | Worker wait ≥5 ms | 3D draw ≥15 ms | Texture-upload stage ≥1 ms | Present call ≥0.5 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Off | 31 | 18 | 12 | 9 | 2 | 2 |
| On | 30 | 18 | 6 | 16 | 2 | 1 |

Columns overlap. No interval in either group had a prior-present-to-next-loop
gap of 5 ms or more. The long gaps are therefore mostly inside the current
frame's work before its present call. Many coincide with GC pauses, but some
have substantial worker waits or draw time. The VSync-on run has more long
3D-draw stages while the measured final present call is short, consistent
with driver pacing occurring in draw calls. The texture-upload stage is
rarely the largest measured contribution here. This does not isolate native
geometry uploads embedded inside draw calls; a targeted per-draw trace would
be needed before changing GPU buffer ownership.

The fixed simulation step holds the per-frame game trajectory comparable;
real interactive input and a display's physical presentation can differ.
The QPC instrumentation adds a small common overhead to both runs, and the
aggregate `work_ms` includes the audio tail after each present. Use the
individual `interval_us`, `pre_us` and `prior_tail_us` columns in the raw
logs when locating a specific spike.

Reproduce:

```powershell
python scripts/test_ingame_controls_render.py --published-compiler --data-root build --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 600 --fixed-step-ms 20 --cpu-profile --profile-min-ms 25 --present-profile --present-spike-ms 25 --swap-interval 0 --label present_pacing
python scripts/test_ingame_controls_render.py --published-compiler --data-root build --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 600 --fixed-step-ms 20 --cpu-profile --profile-min-ms 25 --present-profile --present-spike-ms 25 --swap-interval 1 --label present_pacing
```

Local reports: `build/reference/controls_render_replay/present_pacing/moving_vsync0.json`
and `moving_vsync1.json`, with corresponding `.log` files containing one
`PRESENT_FRAME` record per interval.
