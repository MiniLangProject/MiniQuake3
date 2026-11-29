# Local server worker — 29 November 2026

## Change

The local server phase now runs on one bounded native worker after Cgame/UI
have prepared the current frame. The render thread draws the prepared 3D
packet while the worker processes bot AI, fixed 50 ms game ticks, snapshots
and the human ClientThink. It joins before the next Cgame/UI access. QVMs
share a runtime and are never entered concurrently. The current command is
recorded before Cgame prediction; snapshots and game sounds produced by the
worker are published on the next client frame. Remote play and demos retain
their previous path. See [the phase contract](../BOT_AI_FRAME.md#local-match-worker).

The render replay now records the snapshot visible during frame preparation.
Reading it after the worker join would report the *next* snapshot against the
already prepared Cgame image and overstate the visual lag.

## Verification

Windows hardware OpenGL, NVIDIA GeForce RTX 5080, 1280×720, published
MiniLang 1.3.9, original Retail QVMs and a local Retail `pak0.pk3`:

| Replay | Result |
| --- | --- |
| Q3DM4, 3 bots, 600 moving frames | Passed; all 600 frames within the interpolation window, maximum rendered snapshot gap 43 ms |
| Q3DM1, 1 bot, 400 moving frames, fixed 16 ms step | Passed; all 400 frames within the interpolation window, movement, attacks and ammo decrease observed |
| Q3DM1 Controls menu, 1 bot, 120 frames | Passed; paused simulation and 3D player preview |
| Q3DM4 fog, 3 bots, 120 frames | Passed; all 120 frames within the interpolation window |
| Full release build | `python scripts/build_release.py` passed |

A 3,200-frame Q3DM4 three-bot worker replay completed with all 3,200 frames
inside the interpolation window. Committed heap stayed at 402.7 MiB from
frame 1,000 through frame 3,000; GC live data ranged from 132.4 to 136.1 MB
at the sampled 500-frame intervals. This run found no continuing heap growth
from creating and closing a worker job each frame.

For a direct real-time Q3DM4 comparison, the previous replay EXE and worker
EXE were run in candidate/baseline/baseline/candidate order with 600 frames
and three bots. Each run used the same Retail data and hardware renderer.

| Run | FPS | Work P95 | Work P99 |
| --- | ---: | ---: | ---: |
| Worker A | 124.25 | 17 ms | 29 ms |
| Previous A | 118.18 | 19 ms | 32 ms |
| Previous B | 117.83 | 20 ms | 30 ms |
| Worker B | 118.32 | 17 ms | 29 ms |

P95 improved in both pairs. Overall FPS varied under host load, and the
first frame still includes driver/shader work of roughly 130–213 ms. A
single-bot real-time run also varied with simulation trajectory; the fixed
step replay verifies movement and interpolation independently of that timing.
