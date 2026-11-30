# Q3DM4 scene empty-pass optimization — 30 November 2026

Baseline: `b1f2a7f7` on `main`. All hardware replays used the published
MiniLang 1.3.9 compiler, the locally owned Retail `pak0.pk3` and QVMs,
three bots on Q3DM4, 2560×1440, VSync off and the same 3,200 fixed 20-ms
input frames. Elapsed FPS includes changing host load. The replay's gameplay
counters matched across every comparison: 707 position changes, 1,650
attacks, 136 ammo decreases, 1,827 camera changes, 33 route builds and nine
route fallbacks.

## Changes

- When an entity view on a fog map contains no fogged triangles, skip building
  an empty native fog overlay and scanning all retained shader passes to
  assign fog indexes. Clear a retained overlay after the view leaves fog.
  The static world cache retains its existing stream behavior.
- When the scene has no eligible inline brush-model triangles, skip the empty
  oriented dynamic-light batch and clear any retained batch from a prior
  frame. Player and effect model triangles do not receive that projection.
- Compute the view-left vector once per drawn material batch instead of
  allocating it once for every shader pass.

The tests cover entry into and exit from fog, loss of the last oriented light
receiver, and existing shaded geometry. A first attempt to group all scene
triangles by texture before pass refresh was discarded: the headless Retail
probe measured 0.683 ms per refresh both before and after, while its full
scene-batch time rose from 0.767 to 0.833 ms. It did not justify the extra
allocations.

## End-to-end measurements

| Adjacent run | Baseline FPS | Candidate FPS | Baseline scene batch | Candidate scene batch | Work P95 / P99 |
| --- | ---: | ---: | ---: | ---: | --- |
| First combined no-op paths | 61.33 | 62.33 | 2.48 ms | 2.24 ms | baseline 31/48 ms, candidate 30/46 ms |
| Reversed run | 59.44 | 59.41 | 2.51 ms | 2.45 ms | baseline 31/47 ms, candidate 32/48 ms |
| Final scoped paths and shared view vector | 67.99 | 68.05 | 2.20 ms | 2.14 ms | both 28/43 ms |

The final adjacent pair's 3D draw phase was 3.94 ms for baseline and 3.75 ms
for candidate, while geometry expansion and Cgame varied in the opposite
direction. The first two rows used the earlier generic fog fast path; the
last row used the final scene-only path. The observed phase savings support
removing useless work, but **these runs do not establish a whole-game FPS
increase**. The combat-time 25–50 ms outliers remain. In particular, the
user's VSync-on configuration and late combat asset/GC load are not solved
by this change.

## Verification

The 30 QVM scene-batch contracts, 75 world material contracts, three exact
Baseq3 fog-color records plus 18 host contracts, 54 retained-world contracts
and 432 productive Retail differential cases passed. The final source passed
the 3,200-frame Q3DM4 three-bot hardware replay and 120-frame fog and
Controls replays. These checks verify command bytes and productive loop
behavior; an interactive visual check remains useful for subjective motion.
