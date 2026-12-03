# Failure-boundary audit (2026-12-03)

Three independent OpenCode plan agents reviewed numeric/native boundaries,
desktop state/error paths, and renderer/QVM resource lifetimes. Their runs were
time-boxed and the findings below were checked against the current working
tree. This is a static audit, not an exhaustive proof or a runtime reproduction.
No tracked code was changed by the agents.

| Priority | Finding and trigger | Evidence | Recommended regression |
| --- | --- | --- | --- |
| P1 | `vid_restart` destroys the current window/GL context before its replacement is known to work. If both primary and fallback opens, or `setMode`, fail, menu/match log the failure and continue with an invalid renderer. | `src/mq3/client/desktop_video.ml:55-74`; `qvm_menu_app.ml:113-123`; `qvm_preview_app.ml:894-900` | Inject primary/fallback `openConfigured` and `setMode` failures during a fullscreen match; verify recovery or clean exit with settings captured. |
| P1 for mod QVMs | `locateGameData` accepts any positive entity stride. Spatial sync checks only `entityState_t` size but reads through `R_OWNERNUM=512`, requiring at least 516 bytes per entity. A short stride can read another entity or pass an out-of-range address to the VM reader. | `src/mq3/vm/syscall_qagame.ml:121-126`; `src/mq3/engine/local_qvm_match.ml:911-922` | Link the final entity from a synthetic 208-byte-stride QVM layout; reject the layout before any spatial read. |
| P2 | `linkEntity` ignores both spatial-sync and world-link errors and then writes state back. Invalid bounds can therefore be silently retained. | `src/mq3/engine/local_qvm_match.ml:978-980`; `src/mq3/server/world.ml:199-203` | Send inverted bounds through the LinkEntity trap; assert an error reaches the caller and no write-back occurs. |
| P2 | Many menu error exits skip `desktopSession.capture`. Unsaved live cvars/bindings from the current menu session are lost on a render/input failure. | `src/mq3/client/qvm_menu_app.ml:112-140`, regular capture at `:146` | Change an archived cvar, inject a menu-frame error before the next periodic save, restart and verify the value. |
| P2 | `transitionCommands` is cleared at attach, before the next menu executes the commands. A menu boot failure in that interval can lose a cinematic `nextmap` or other queued transition. | `src/mq3/client/desktop_session.ml:375-377`; `src/mq3/client/qvm_menu_app.ml:126` | Queue `nextmap`, inject an asset-load error after attach, then retry menu boot and verify the command still runs. |
| P2 | Hardware texture upload reports success without checking a zero texture ID or GL upload error. On GPU allocation failure, later draws can use a missing texture silently. | `native/playable_gl_renderer.h:538-562`; `native/playable_win32.c:2111-2112` | Instrument GL bridge to return texture ID 0 or `GL_OUT_OF_MEMORY`; assert upload failure reaches the material caller. |
| P3 | Native elapsed milliseconds are returned as signed 32-bit. After about 24.85 days of continuous process runtime the value becomes negative, and the separate mini-game rejects it. | `native/playable_win32.c:460-466`; `src/mq3/client/playable_match.ml:162-163` | Inject values crossing `0x7fffffff` into match timing; migrate to 64-bit or wrap-safe deltas. |
| P3, malformed mod asset | `skyparms - -4096 -` makes the cloud sphere radius zero and produces invalid UVs. The current productive draw path disables the sky on failure, so this no longer ends the match. | `src/mq3/renderer/shader_parser.ml:443-445`; `src/mq3/client/playable_sky.ml:298-306` | Reject nonfinite or nonpositive cloud heights and test the boundary. |

The unclamped `acos` in `src/mq3/renderer/tr_sky.ml:300-301` is currently
reachable only from tests, not the productive sky renderer. Native raster
worker waits and releases were checked and showed no missing join. Very large
but finite shader transforms might overflow to infinity after native packing;
that candidate needs a reproducible mod case before prioritization.

OpenCode raw transcripts are in ignored `build/audits/state.txt` and
`build/audits/render.txt`. The numeric agent's final checks are summarized
above; its OpenCode terminal output was not retained as a separate file.
