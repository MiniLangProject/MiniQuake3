# Failure-boundary fixes (2026-12-03)

This follows the [three-agent static audit](2026-12-03-opencode-failure-audit.md).
The changes protect error paths and malformed inputs; they do not claim an FPS
improvement.

- Menu failures capture the live desktop session before audio, texture, window,
  and QVM shutdown. A failed `vid_restart` is returned as an error instead of
  continuing without a valid GL context. The match takes its existing
  capture-and-release error path for the same failure.
- Desktop transition commands stay in the session until the menu command
  buffer is executed, so a failed menu boot can retry a cinematic `nextmap`.
- `LocateGameData` rejects entity strides shorter than the last spatial
  field, and the engine repeats the boundary check before spatial reads.
  `LinkEntity` propagates synchronization and world-link errors and does not
  write a failed link back to QVM memory. Brush-model linking propagates the
  same result through the qagame syscall bridge.
- Hardware texture uploads check a zero GL texture ID and `glGetError`, and
  propagate failure through the existing upload result. A failed texture ID
  is deleted so the slot can be retried.
- Invalid or nonfinite sky cloud heights fall back to the finite 512-unit
  default. The separate mini-game uses a binary64, integer-millisecond QPC
  clock so its match time does not become negative at the signed 32-bit limit.

## Verification

- Published MiniLang 1.3.19: 50 qagame syscall contracts, including short
  entity strides and link/brush callback errors; 39 shader parser contracts;
  26 mini-game match contracts with a timestamp past signed 32-bit range.
- The Retail desktop-session probe passed after adding a pending transition
  command to the menu boot fixture. A fullscreen level-selection return test
  passed with an isolated config. Q3DM7 original-QVM and Q3DM1 mini-game
  short smokes completed on hardware OpenGL.
- A direct native DLL check observed the new 64-bit clock advance by 31 ms
  over a 30 ms sleep.
- Final `python scripts/build_release.py` passed with MiniLang 1.3.19. The
  final EXE then passed the isolated fullscreen menu return, a 60-frame
  hardware-OpenGL Q3DM7 original-QVM smoke, and a 20-frame mini-game smoke.
  The desktop video settings probe passed a legacy GL-driver fallback and a
  live graphics restart.
- GL allocation failure injection and a 24-day live process were not run;
  those failure paths were checked statically and with boundary contracts.

The Retail configuration in `build/baseq3/q3config.cfg` was not used as a test
fixture. No FPS or frame-time claim follows from these short runs.
