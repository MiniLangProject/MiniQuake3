# Postgame menu return and original-code comparison — 30 November 2026

## Disconnected level selection

After a single-player round, the original UI's `levelselect` command resets
its menu stack and opens level selection as the only menu. Its Back action
pops that menu and clears `KEYCATCH_UI`. Original `CL_Frame` reopens
`UIMENU_MAIN` whenever the client is disconnected, the local server is not
running, and no UI catches input (`code/client/cl_main.c`, `CL_Frame`). The
MiniQuake3 disconnected menu loop had no corresponding fallback, so it kept
presenting an empty command queue and appeared frozen.

`qvm_menu_app.restoreDisconnectedMenu` now opens and refreshes the main menu
when the UI catcher is absent and no transition command is pending. The
Retail `disconnected_menu_retail_probe` exercises `levelselect`, its Back
action, and the same production fallback against the original `ui.qvm`.
The rebuilt Retail EXE also passed `test_levelselect_return_retail.py` in
windowed `r_mode 4` and fullscreen `r_mode 10`: it starts Q3DM0 in an
isolated package, runs the postgame
`disconnect; levelselect` command, presses Back, and verifies that the
restored UI catches a key that would otherwise run a quit binding.

```powershell
python scripts/build_release.py --source tests/disconnected_menu_retail_probe.ml --output disconnected_menu_retail_probe.exe
.\build\disconnected_menu_retail_probe.exe build/baseq3 build/qvms build/reference/empty-config
python scripts/build_release.py
python scripts/test_levelselect_return_retail.py --data-root build
python scripts/test_levelselect_return_retail.py --data-root build --mode 10 --fullscreen
```

## Movement and frame pipeline comparison

| Area | Original Quake III | MiniQuake3 | Assessment |
| --- | --- | --- | --- |
| CGame movement and interpolation | `cgame.qvm` from the original C source | The same original QVM is compiled and packaged by `scripts/build_qvms.py` | No separate MiniLang port of CGame movement to fix. |
| Local frame order | `SV_Frame`, loopback packet pump, then `CL_Frame` (`code/qcommon/common.c`) | CGame prepares the image before a local server worker publishes its next snapshot (`qvm_preview_app.ml`) | Saves blocking time but adds local snapshot age. The measured 75 ms presentation buffer smooths bot interpolation at the cost of latency. |
| Mouse input | Windows input combines deltas into one mouse event per frame (`code/win32/win_input.c`) | Raw Input reports entered a 256-entry event ring (`native/playable_win32.c`); the match drains at most 256 events per frame | At 8 kHz, a frame longer than about 32 ms could overwrite earlier reports. The native producer now combines adjacent mouse reports while keeping key/character event order. Actual user polling rate and subjective impact remain unknown. |
| Frame work | Original native C pipeline | QVM host, scene preparation and native draw | The measured Q3DM4 3-bot run had 204/3200 frames at or above 25 ms work; mean FPS alone hides this. |

Original snapshots also use a history ring, whereas the local host exposes its
latest snapshot. That difference alone is not proof of a motion bug: original
`SV_Frame` can run several game ticks before sending one client snapshot.

The native input regression injects 400 consecutive Raw Input reports and
checks that the consumer receives their full summed delta. A separate event
queue test places a key transition between two groups of 400 mouse reports
and verifies that the two sums retain their order around the key. Both pass
under `scripts/playable_window_build_test.py`. The change removes a proven
overflow path; no claim about the user's physical mouse or perceived
smoothness follows from this synthetic test alone.

## Assessment of proposed pacing changes

`timeBeginPeriod(1)` is already enabled in `native/playable_win32.c` and
released on shutdown. The productive match sleeps only when work took less
than 1 ms; a spin-wait cannot remove the measured 12 ms median / 27 ms P95
workload and may compete with the server worker.

Concurrent GC is active. Earlier Q3DM4 trials of the newer frame-grant GC
improved some percentiles but caused memory growth or failed to reproduce a
P99 improvement with bounded memory. GC activity coincided with some slow
frames, but the available measurements do not isolate it as their cause.
Targeted allocation reduction remains worthwhile after locating a repeatable
CPU hotpath.

The tested static VBO cache did not improve FPS. GPU timing was much lower
than the CPU frame spikes on this host. With VSync on, however, driver pacing
appeared inside draw calls, so per-draw timing by VSync mode is a better gate
before changing dynamic buffer ownership. Reading input only after the
worker join would miss the current prediction/render pass and add latency.

References: `docs/verification/2026-11-30-detailed-smoothness-audit.md`,
`docs/verification/2026-11-30-frame-paced-gc.md`,
`docs/verification/2026-11-30-gpu-offload-trials.md`, and
`docs/verification/2026-11-30-scene-allocation-reuse.md`.
