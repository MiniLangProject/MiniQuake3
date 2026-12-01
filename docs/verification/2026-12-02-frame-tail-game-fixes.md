# Q3DM4 remaining long frames and game-side fixes (2026-12-02)

## Cause in the current MiniLang 1.3.19 game

The original Retail QVM replay ran Q3DM4 with three bots, fixed 20 ms game
steps, 2560×1440 hardware OpenGL and VSync 1. The detailed 3,200-frame trace
is `build/reference/controls_render_replay/frame_tail_1319_diag/moving_vsync1.log`.
Its optional CPU timestamps add overhead, so the numbers below describe phase
mix rather than an uninstrumented presentation percentile.

| Recurrent example | Wall time | CGame | Model and polygon expansion | Materials | Scene batch | Draw | Worker wait |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Combat frame 2779 | 54 ms | 16 ms | 9 ms | 2 ms | 7 ms | 16 ms | 0 ms |
| First blood/smoke use, frame 1114 | 48 ms | 18 ms | 5 ms | 10 ms | 5 ms | 6 ms | 0 ms |

At frame 2779 the main view contains 45 models and 3,874 triangles. CGame
performs 24 uncached box traces and 16 distinct mark projections. The combat
tail is therefore an accumulation of synchronous CGame, dynamic geometry,
batching and drawing work; there is no single bot join or presentation call
that explains this frame. At frame 1114 the material phase decodes six
previously unseen smoke/blood images. The frame-2009 diagnostic finds three
other first-use images (an environment map, shell and gib), and frame 2779
finds a shotgun image, so first-use decoding is a repeated but smaller factor.

The replay was built with `--no-gc-stats`; zero `gc_pause_ticks` in this log
are placeholders and cannot exclude a collector contribution. The compiler's
separate lock profile is available in the light replay logs. Frame 2779 has
zero recorded worker wait; occasional other frames do wait for bots.

## Game-side changes

`warmRegisteredEffectImages` now decodes only six named smoke, blood and
explosion shaders **if already registered by the match**, into the existing
archive-scoped image cache during map loading. It does not allocate runtime
texture slots or materials. The first draw can use the cached stage images.

The QVM scene batch now detects a changed source triangle count before
calling `refreshMaterials`. That refresh otherwise resets and rewrites the old
native base stream before discovering it must build a new batch. A changed
count takes the existing full-build path directly. The retained refresh path
still handles unchanged topology.

## Measurements and limits

The presentation interval is measured immediately before successive
`window.present()` calls. It includes game work and scheduling; it is not an
exclusive GPU time or display-scanout timestamp. The table excludes startup
frames 2–99 and uses all 3,101 remaining intervals. All runs completed the
same 3,200-frame replay with identical movement, attack, bot and interpolation
counters. The first two baseline logs precede these edits. The candidate runs
use the same rebuilt executable.

| Run | P95 | P99 | Frames ≥40 ms | Frame 1114 |
| --- | ---: | ---: | ---: | ---: |
| Previous source A | 31.11 ms | 40.51 ms | 37 | 67.66 ms |
| Previous source B | 31.22 ms | 41.37 ms | 39 | 58.23 ms |
| Changed source A | 29.63 ms | 37.95 ms | 23 | 40.94 ms |
| Changed source B | 32.04 ms | 40.16 ms | 32 | 45.90 ms |
| Previous source direct, immediately before | 28.65 ms | 37.38 ms | 14 | 50.09 ms |
| Changed source direct | 43.66 ms | 56.73 ms | 251 | 61.80 ms |
| Previous source direct, immediately after | 29.10 ms | 38.06 ms | 26 | 46.90 ms |

The interleaved direct candidate suffered a broad slowdown: even its CGame,
audio and worker timings rose, although neither edit touches those paths. The
previous executable returned to its prior speed immediately afterward. This
indicates that the host conditions were not stable enough to attribute an
overall P99 or FPS change to these edits. The targeted Retail cache test does
establish that the six blood/smoke images can be decoded before combat use.
A separate changed-source 1,150-frame CPU diagnostic confirms this in the
productive Q3DM4 match: at frame 1114, `scene_image_decodes=0` instead of 6,
and the material phase took 1 ms instead of 10 ms in the older diagnostic.
The six runtime textures still first bind in that frame, with 1 ms of measured
texture upload. CGame still took 19 ms, and the profiled frame lasted 37 ms
versus 48 ms before the fix. These diagnostic wall times include profiler and
host effects; the decode count is the direct check. The batch contract
establishes unchanged scene output for topology growth/shrink. An interactive
smoothness claim remains unverified.

## Verification

- `python scripts/test_qvm_player_skin_warm.py --data-root build`:
  14 Retail skin, model and effect warmup contracts passed with MiniLang 1.3.19.
- `python scripts/test_qvm_scene_batch.py`: 36 retained QVM batch contracts
  passed with MiniLang 1.3.19.
- Two changed-source 3,200-frame Q3DM4 three-bot moving replays passed; logs
  are in `build/reference/controls_render_replay/frame_tail_1319_candidate_a/`.
- The targeted 1,150-frame CPU diagnostic passed; frame-1114 measurements are
  in `build/reference/controls_render_replay/frame_tail_1319_warm_diag/moving_vsync1.log`.
- `python scripts/build_release.py` built `build/MiniQuake3.exe` with the pinned
  MiniLang 1.3.19. A waited 16-frame Q3DM4 smoke run with the original QVMs
  exited successfully.

Reproduce the light replay:

```powershell
python scripts/test_ingame_controls_render.py --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --no-gc-stats --gc-lock-profile --gc-snapshot-phases --published-compiler --profile-min-ms 40 --label frame_tail_1319_candidate_a
```
