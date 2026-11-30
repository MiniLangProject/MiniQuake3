# Loading, fog, bot count and motion — 29 November 2026

The checks below use the original Retail QVMs and a locally owned Retail
`pak0.pk3`, hardware OpenGL on an NVIDIA GeForce RTX 5080, and the published
MiniLang 1.3.9 compiler. The replay runs the productive Windows game loop;
only input, camera placement and diagnostics are injected for the test.

## Fullscreen loading transition

The menu handoff opened a loading window at the menu's provisional size before
the match applied its saved video mode. Direct launches did the same. Both
paths now wait until the match configuration is known. If the menu's live
OpenGL mode and pixel format match, the match reuses that window and context;
otherwise it opens the configured mode once. The first levelshot is drawn in
that mode. The menu-startup and desktop-video probes, plus a direct Q3DM4
hardware replay, pass. A packaged Retail fullscreen launch kept the same
fullscreen HWND from the Q3DM0 loading screen into the match. A manual menu
click remains a useful visual acceptance check. The older, broader
`test_desktop_video_retail.py` did not pass its simulated Alt+Enter step on
this host; that separate shortcut is not covered by the handoff result.

## Q3DM4 fog boundary

The BSP shader record stores surface flags at byte 64 and content flags at
byte 68. The renderer read byte 68 as surface flags, and the Q3DM4
`textures/sfx/xdensegreyfog` boundary (which has `CONTENTS_FOG`) was submitted
as opaque world geometry. This produced the pale, flat polygon in the supplied
screenshot. The renderer now reads both fields correctly and omits fog-volume
boundary faces during BSP extraction, before normal and fog-overlay passes.
Fog effects on ordinary geometry remain. The 66 material contracts include
distinct flag values at both offsets; BSP extraction contracts cover planar,
soup and patch fog boundaries.

A 2560×1440 hardware capture at the Q3DM4 fog location is stored locally as
`build/q3dm4_fog_final.bmp`. In a coarse pale-pink pixel mask, the supplied
image's central region was about 19.9% pale, versus 0.07% in the new capture.
The views are not pixel-aligned, so this supports removal of the large flat
surface rather than an exact image comparison. The capture path itself adds
substantial frame time and is not used for the FPS table below.

## One bot versus three

With the fixed fog view, 2560×1440, 600 live frames per run, and no frame
capture, the fog/clock replay binary produced these alternating measurements:

| Pair | Bots | FPS | Work P95 | Work P99 | Game mean | Geometry mean | Render mean |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A | 1 | 48.36 | 34 ms | 47 ms | 3.08 ms | 6.93 ms | 6.72 ms |
| A | 3 | 44.32 | 39 ms | 63 ms | 4.80 ms | 6.65 ms | 6.87 ms |
| B | 1 | 80.72 | 25 ms | 42 ms | 1.77 ms | 4.15 ms | 4.20 ms |
| B | 3 | 83.44 | 24 ms | 34 ms | 1.98 ms | 4.14 ms | 3.66 ms |

The three-bot game phase cost more in both adjacent pairs, consistent with
additional AI and entities. Route-cache builds stayed bounded (3–13 per run).
Whole-frame rates varied sharply, consistent with host load and changing
match states;
pair B even reversed the FPS ordering. A separate three-bot run reached 90.99
FPS and work P95 20 ms. These runs establish that the fog fix runs with three
bots, but do not establish a reliable FPS gain or remove the inherent bot
cost. The user's 37 FPS screenshot is a different live combat state and
cannot be directly compared with this replay.

## Local movement presentation

The local server publishes snapshots every 50 ms. The original Cgame
interpolates other players only when the presentation time lies between two
available snapshots. Before the change, local presentation often reached the
newest snapshot and held a bot position until the next one arrived. Local
matches now present one server tick behind host time, bounded by the newest
snapshot and the first snapshot. Server simulation and user commands keep
their current clock. The last presentation time is held during pause. Demos
and remote games retain their existing clock path.

In the 150-frame Q3DM4 moving replay, the presentation time stayed 0–50 ms
behind the newest snapshot on all 150 frames, while the camera changed on all
150 frames. In the 600-frame fog-view replays, the same timing bound held for
all 600 frames with both bot counts. The 23 clock contracts cover startup,
interpolation and pause. This improves bot motion continuity; it does not
eliminate frame-time spikes or prove subjective smoothness on every machine.

## Reproduce

```powershell
python scripts/build_release.py
python scripts/test_qvm_menu_startup.py
python scripts/test_fullscreen_handoff_retail.py --data-root build/reference/retail-root
python scripts/build_release.py --source tests/cgame_clock_contracts.ml --output cgame_clock_contracts.exe
.\build\cgame_clock_contracts.exe
python scripts/build_release.py --source tests/playable_materials_contracts.ml --output playable_materials_contracts.exe
.\build\playable_materials_contracts.exe
python scripts/build_release.py --source tests/bsp_render_data_contracts.ml --output bsp_render_data_contracts.exe
.\build\bsp_render_data_contracts.exe
python scripts/build_release.py --source tests/desktop_video_settings_probe.ml --output desktop_video_settings_probe.exe
.\build\desktop_video_settings_probe.exe
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode fog --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 600
```

The Retail archive and QVMs must be present locally; they are not included in
the repository.

## Follow-up: unsupported fullscreen mode

The original handoff check used `r_mode 4` (800×600). With the user's
`r_mode 10` (2048×1536), the driver falls back to desktop geometry while
keeping a fullscreen window. The menu stores that actual surface size, but
`reuseForMatch` previously compared it to the requested 2048×1536 and
restarted the window during map loading. The Retail HWND check reproduced
this before the correction. The handoff now asks the native window for its
active dimensions and compares those with the menu's actual dimensions, so
a valid fullscreen fallback can reuse its existing window and GL context.
The regression command is:

```powershell
python scripts/test_fullscreen_handoff_retail.py --data-root build --mode 10
```

After the rebuild, the same-HWND/fullscreen check passed for both `--mode 10`
and `--mode 4`. `test_qvm_menu_startup.py` and the compiled
`desktop_video_settings_probe.exe` also passed. These automated checks observe
the native window throughout loading; manual observation of the menu click
is still useful for visual acceptance.
