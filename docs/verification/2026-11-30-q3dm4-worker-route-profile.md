# Q3DM4 late-frame worker and route profile — 30 November 2026

## Cause

The 3,200-frame, 2,560×1,440 fixed-step Retail Q3DM4 replay with three bots
separated world drawing, scene drawing, the worker join, and native OpenGL
submission on a Windows RTX 5080. On the original build, 31 slow frames
waited at least 10 ms for the local server worker. During those frames the
native draw calls averaged
about 1.1 ms. A diagnostic worker build attributed 373 of 383 worker jobs
over 8 ms chiefly to `BOTAI_START_FRAME`. The expensive QVM traps included
`BotChooseNBGItem` (536), `BotChooseLTGItem` (535), and `BotMoveToGoal` (549).
The bot work and occasional Cgame/geometry spikes explain why high measured
FPS can still look uneven; the sampled OpenGL calls were not the principal
late-frame wait.

## Change

The one-source search used by item-goal selection now reads the AAS map's
precomputed within-area travel times. A reachability stores its offset in the
destination area's incoming list, matching the original reverse-link order.
Missing, mismatched, or truncated tables use the original distance calculation.
Other route queries, route ordering, bot cadence, and rendering are unchanged.

## Verification

The reverse-link contracts cover the offset mapping and complete/truncated
search paths. A Retail Q3DM4 probe compares all travel times for 12 source
areas and two travel-flag combinations against the original search (24 full
tables, 5,406 destinations per table). The productive three-bot replay checks
movement, attacks, ammunition, bot route counters, and Cgame interpolation.

The final source passed `python scripts/build_release.py`, 11 AAS table
contracts, 25 Q3DM4 Retail item-route parity checks, and the Q3DM1 Retail
route-cache probe. All four complete replays retained 707 position changes,
1,650 attacks, 136 ammunition decreases, 33 route builds, nine route
fallbacks, and 3,200 interpolated frames.

The worker-thread QVM diagnostic captured 87 jobs over 12 ms in each version.
Among the logged jobs, `BotChooseNBGItem` median host time changed from 4.08 to
3.05 ms (41 versus 37 recorded calls); `BotChooseLTGItem` from 4.08 to 3.04 ms
(14 versus 13 calls). The sample is conditional on worker jobs exceeding 12 ms;
it demonstrates the target operation improved but is not a full-game average.

## Complete replay comparison

| Version | FPS | Work P50 / P95 / P99 | Gameplay parity |
| --- | ---: | --- | --- |
| Original A | 74.36 | 12 / 26 / 41 ms | Passed |
| Original B | 73.92 | 12 / 26 / 41 ms | Passed |
| Updated A | 74.93 | 12 / 26 / 39 ms | Passed |
| Updated B | 73.72 | 12 / 26 / 41 ms | Passed |

The full replay includes other independent Cgame, geometry, scene, and
operating-system scheduling spikes. The paired runs do not establish an
overall FPS or P99 improvement; the route change reduces the measured
item-selection cost while other phases continue to dominate many frames.
