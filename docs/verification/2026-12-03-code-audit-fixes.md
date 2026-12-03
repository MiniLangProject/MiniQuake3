# Code-audit follow-up (2026-12-03)

This change set follows three static OpenCode audits of the current MiniQuake3
workspace. The original-QVM game (`qvm_preview_app`) and the separate mini-game
(`playable_app`) have different frame paths. The changes below are correctness
fixes or reductions in repeated work; they are not a measured FPS improvement.

## Changes

- The productive original-QVM menu and match now read the live archived
  `r_finish` cvar. Value `1` invokes the native OpenGL `glFinish` barrier at the
  matching frame boundary. It remains separate from `r_swapInterval`/VSync and
  defaults to `0`. The software renderer treats this as a no-op.
- The render-command queue records a frame's rejected commands. `snapshot` and
  `execute` return an error for an incomplete frame, and the productive CGame
  and UI frame boundaries propagate that error. `reset` clears the drop count.
- QVM scene material bindings have a retained shader/surface index. Lookup
  still compares shader handle, custom skin, shader name, and surface name;
  shader-remap registry validation remains active after cache hits.
- Scene fog batches and per-pass fog-index arrays reuse storage at stable size.
  Geometry refresh still updates changed fog membership and triangle order.
  Fog triangles use the native position writer without temporary ScreenPoint
  objects.
- Spatial entity linking reads only the QVM fields needed by collision and
  visibility instead of decoding a complete `entityState_t` on every link.
  Rotated brush-model radius calculation no longer creates a corner vector.
- In the separate mini-game, BSP visibility is selected each frame with
  retained geometry reuse. The frame loop attempts an in-place material refresh
  before rebuilding, and its 1 ms sleep is conditional. The visibility
  configuration no longer stores render resources in the field reserved for
  camera axes; a short mini-game smoke had exposed that runtime type error.
  The lightmap-slot limit reports an excess instead of truncating silently.

## Correctness checks

- `python scripts/build_release.py` built `build/MiniQuake3.exe` with verified
  MiniLang 1.3.19 and the native DLL with MSVC warnings treated as errors.
- `scripts/test_default_launcher.py` and
  `scripts/test_default_exe_startup.py` passed. The latter reached the original
  retail menu from the no-argument executable.
- Short `--play-qvm-smoke` and `--play-smoke` runs completed 20 frames each on
  Retail Q3DM1 and Q3DM4. These are execution checks, not benchmarks.
- A direct native smoke opened a hardware OpenGL window and returned success
  from `playable_window_gl_finish()` with a live context.
- The original-C server-world oracle passed on Q3DM0 and Q3DM7 (1,840
  operations each, all result words exact). The local-server-worker snapshot
  and retail-door probes passed.
- Focused contracts passed: render commands 35, world visibility 56, QVM
  scene materials 30, playable fog 18, QVM scene batch 36, fog stage 10, MD3
  vertex identity 19, shader entity color 8. The Retail QVM 2D probe emitted
  40 CGame and 174 UI quads without queue overflow.

## Limits and follow-up

The host was busy during this work, so no FPS, P95, P99, or frame-spike
comparison was run. The short smoke output contains timing numbers that must
not be used as evidence of improvement. The opt-in `r_finish=1` path compiles
in the full app and its native barrier passes a live-context smoke, but the
menu toggle still needs an interactive check on a quiet host. The mini-game's
per-frame PVS selection may increase steady CPU work while removing the
15-frame visibility delay; its net pacing effect needs a controlled comparison.

The snapshot ring was left unchanged because client-frame entity ordering and
object lifetime would need a stronger correctness proof before deduplication.
`server.world.linkEntity` still normalizes four vectors into new arrays, so the
linking change does not eliminate every per-link allocation. The per-material
pass scan, image-cache cap, and static-VBO experiment were also left alone:
their end-to-end benefit is unproven, and the earlier static-VBO trial did not
show a reproducible FPS gain.

Source API comments and this verification note were updated. Strict MiniDoc
regeneration surfaced repository-wide documentation warnings, including
unchanged modules, and was stopped. Its partial generated output was removed.
The checked-in `docs/api/` reference still describes the preceding source
revision.
