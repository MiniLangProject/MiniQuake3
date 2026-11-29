# Bug and performance audit — 29 November 2026

Scope: the productive local Retail QVM frame loop, BSP world visibility and retained rendering, and the renderer scene facade. The source baseline is `6cee92e1` on `origin/main`. The checked data was Retail q3dm1 from `build/PAK0.PK3`, using the pinned MiniLang 1.3.9 compiler and the NVIDIA OpenGL renderer.

## Finding and fix

`world_surface_selection.cachedVisibleFaces` stored its input area-mask buffer by reference. A caller could reuse that buffer and change its bits in place; the next comparison then compared the new mask with itself. Cached PVS faces and native visible indexes stayed stale, potentially drawing a closed area or hiding a reopened one. The existing test only replaced the whole mask buffer, so it missed this case.

The new contracts mutate the same buffer to close and reopen an area. Both paths failed before the fix. The cache now copies the bytes when the mask changes and retains that snapshot for comparison. The normal unchanged-mask path makes no copy.

`tr_scene_runtime.RE_RenderScene` had the same borrowed-mask problem when setting `areamaskModified`. Its new contracts verify both change detection and that an earlier view keeps the earlier mask value. The scene state now copies a changed mask, matching the original Quake III renderer's copy in `tr_scene.c`. The verification script also reports whether its optional Retail trap test actually ran.

## Performance evidence

Both 1,200-frame q3dm1 runs used the productive native OpenGL loop, 20 ms fixed input steps, one local single-player match, and synthetic moving and attacking input. Each produced 254 position changes, 600 attack commands, 480 simulation ticks, 570 retained world selections, zero retained fallbacks and 69 scene textures.

| Metric | Baseline | With area-mask fix |
| --- | ---: | ---: |
| Mean frame work | 10.38 ms | 10.76 ms |
| Work P95 / P99 / max | 20 / 29 / 38 ms | 21 / 30 / 38 ms |
| Elapsed throughput | 96.27 FPS | 92.79 FPS |
| Mean world select / rebuild | 0.127 / 0.123 ms | 0.123 / 0.136 ms |

These are separate wall-clock runs on the same machine, not paired samples. They do not establish a performance gain or regression. Slow frames were spread across game, Cgame, geometry expansion, scene batching and draw submission; no single stage justified an additional optimization. The original local Quake III server also calls `SV_BotFrame` each client frame, so reducing its frequency would change behavior without evidence of a safe speedup.

The test-first reproduction failed with `in-place area mask change invalidates cached PVS` and `in-place area mask change is detected`. After the fix, the world-selection contracts passed (55), and the scene facade contracts passed (34). The full facade gate also covers scene queue, QVM scene geometry and batching, and extended Cgame renderer contracts. Native world selection passed 384 differential cases; retained rendering passed 432 Retail cases across q3dm1, q3ctf1 and q3dm0. The input and snapshot gate passed 95 client-frame, 29 routing, 7 unchanged-C and 21 Retail contracts. The productive 1,200-frame replay passed on both versions, and `python scripts/build_release.py` built `MiniQuake3.exe` with the pinned compiler. Interactive visual inspection was unavailable because the Windows desktop was locked; the GPU-backed automated replay verifies runtime behavior but not how a person perceives transitions.
