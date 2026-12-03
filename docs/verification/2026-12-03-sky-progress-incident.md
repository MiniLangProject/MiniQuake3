# Sky failure and lost single-player progress (2026-12-03)

## Report and root cause

An original-QVM match returned to the main menu after a message mentioning
"sky". The menu then appeared in windowed mode, and the next launch showed
empty single-player progress. The exact on-screen error text was not retained,
so the particular guard that fired cannot be proven from a runtime log.

The sky cloud UV path passed an unclamped value to `acos`. Its direction is
normalized with binary32 arithmetic. Near the cloud-sphere tangent, a valid
ray can yield `1.0000000036952483` as the double `acos` input. The result is
NaN, which the native sky vertex writer rejects. This reproduces the
`could not retain sky source vertex` failure path on Q3DM7's 512-unit cloud
sphere. It is a concrete possible source of the reported sky error.

The match's sky/render error returns called `window.shutdown()` and
`match.shutdown()` without `desktopSession.capture()`. At the start of the
match, `desktopSession.attach()` also cleared the last good settings snapshot.
The fallback menu consequently booted with default cvars while still treating
the old config as loaded. A later archive save could overwrite the existing
`g_spScores*`, `g_spAwards`, `g_spVideos`, and `r_fullscreen` values.

## Changes

- Clamp both cloud UV `acos` inputs to `[-1,1]`, with a test that uses a
  binary32-normalized tangent ray and passes it through the retained native
  sky batch writer.
- If a sky draw still fails, report it once and disable the sky for that
  match. World and scene draws continue to report their own errors.
- Keep the last complete desktop settings snapshot until the next successful
  capture. Runtime error cleanup joins the local server worker, captures the
  current cvars and progress, releases render/audio resources, and returns to
  the menu without prematurely destroying the desktop window.
- Loading cancellation preserves the desktop window so the caller can finish
  the menu/quit transition.
- Returning to the menu reuses the live GL context when the requested video
  mode and pixel format still match, avoiding a redundant fullscreen reset.

## Local recovery

The active `build/baseq3/q3config.cfg` had all seven progress cvars empty.
The newest locally found nonempty copy, dated 2026-11-29, contained two score
entries plus award and video data. Both the empty active file and the older
copy were preserved under ignored `build/recovery/2026-12-03/` and
`artifacts/recovery/2026-12-03/`. Only the three nonempty progress cvars were
merged into the active config; current video, input, and other settings were
left in place. The progress earned after that older copy was created was not
recoverable from the available local files.

## Verification

- MiniLang 1.3.19 Retail desktop-session probe passed, including a simulated
  match failure that must retain fullscreen settings on menu re-entry.
- `python scripts/build_release.py` built the final Windows EXE with published
  MiniLang 1.3.19 and native MSVC components.
- `python scripts/test_playable_sky.py --published --pak
  build/baseq3/pak0.pk3` passed 37 sky contracts and the Retail probe (three
  map skies, six layers). The native sky blend check also passed.
- `python scripts/test_levelselect_return_retail.py --data-root build
  --fullscreen` passed with a temporary config and the same fullscreen HWND
  before and after the local match.
- Direct `--play-qvm-smoke` runs completed 120 Q3DM7 frames and 60 Q3DM4
  frames on hardware OpenGL. They use no desktop session and did not modify
  the recovered config.
- No frame-time or FPS comparison was attempted on the busy host.
