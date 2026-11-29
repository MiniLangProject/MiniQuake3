# Worker follow-up: performance and bug audit — 29 November 2026

Baseline: `4eaece32` on `origin/main`, after the local server worker change. The runs below use the pinned release compiler, Retail Q3DM4, three local bots, the NVIDIA RTX 5080 OpenGL renderer, and 2560×1440 output. The fixed-step comparison uses 1,200 moving frames per run with identical simulated inputs and gameplay counters. FPS is elapsed process-loop throughput and varies with host load.

## Performance

The 600-frame profile measured 1.82–1.87 ms for simulation, 1.92–2.05 ms for geometry, and 4.00–4.11 ms for the render phase per frame. A new `QVM render profile` line isolates 3D drawing (about 3.0–3.2 ms), including world materials (about 2.0–2.1 ms), scene entities (about 0.46–0.48 ms), worker join (about 0.63–0.69 ms), and overlays (about 0.24–0.30 ms). An opt-in native render profile measured about 1.08 ms per frame in native drawing and 0.03 ms in buffer swapping. This points to CPU-side world rendering and the remaining worker dependency, rather than swap blocking, as the next substantial targets. These are overlapping measurements; do not add native drawing to the frame phase totals.

Retained visibility can leave world material passes with zero active triangles. The draw loop now skips their shader update and raster-state calls. In a Q3DM4 fixed-step A/B/B/A comparison, the candidate reached 102.51 and 96.15 FPS versus 96.20 and 96.78 FPS for the baseline; work P95 was 17/18 versus 18/18 ms. The differences track host load and **do not establish an FPS improvement**. The change removes work that cannot contribute pixels and has a specific regression contract.

Two other measured ideas were discarded: caching fog membership per material pass was slower in the alternating replay (102.91/107.31 versus 109.11/110.08 FPS), and preparing the native viewport once for all material passes did not improve throughput (107.89/108.29 versus 108.35/109.80 FPS). Both changes were reverted. The worker remains necessary for bot and server work; moving it earlier would require proving that concurrent game-state writes cannot race with asset and view preparation.

## Bugs

`drawMaterialsLitTarget` previously ignored errors returned by `updatePassAxesFog`, then submitted a stale or invalid material batch. It now returns that error to its caller. A contract damages a native shader batch and verifies the error reaches the draw caller. A second contract verifies that a retained pass with zero triangles is skipped. Both pass in the 75-contract world-material suite.

## Verification and limits

`python scripts/build_release.py` built `MiniQuake3.exe` with MiniLang 1.3.9. The 75 world-material contracts passed. The retained-world gate passed 54 contracts and 432 productive Retail differential cases on q3dm1, q3ctf1 and q3dm0. The productive 600-frame Q3DM4 three-bot moving replay passed with all frames inside the interpolation window. The 120-frame Q3DM4 fog replay and paused q3dm1 Controls/3D-preview replay passed. The Retail tier cinematic returned to level selection. The alternating fixed-step runs matched movement, attacks, ammo and bot route counters. Native window build and pixel/depth parity tests passed during the experimental viewport evaluation; the experimental API was then removed. The visual appearance and subjective smoothness still require an interactive play session. The timing measurements identify CPU costs; they do not prove that a future rewrite of world materials or worker scheduling will improve end-to-end FPS.
