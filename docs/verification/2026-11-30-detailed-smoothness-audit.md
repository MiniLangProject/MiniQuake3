# Detailed motion, performance and restart audit — 30 November 2026

This audit used the published MiniLang 1.3.9 compiler, locally owned Retail
QVMs and `pak0.pk3`, the productive Windows game loop and hardware OpenGL.
Replay controls injected bounded input, camera position and diagnostics. The
measurements are from this Windows host; they do not represent every GPU,
display refresh rate or combat trajectory.

## Motion and snapshot timing

The local server publishes snapshots on a 50 ms tick. The original Cgame
interpolates other entities between snapshot times, but its local presentation
clock was only 50 ms behind host time. Because the worker can publish after
the current draw, the presentation time repeatedly hit the newest available
snapshot and stopped briefly. A deterministic 600-frame, 16 ms motion trace
showed Cgame time steps ranging from 0 to 31 ms; only 214 of 599 steps were
16 ms. The local camera position advanced on every moving frame, and camera
yaw advanced by approximately 0.33 degrees per frame. This points to bot
snapshot presentation rather than angle rounding as the source of the
position stepping seen with otherwise high FPS.

Local presentation now uses a 75 ms buffer. The same deterministic trace had
595 of 599 steps at exactly 16 ms, with the remaining differences at startup.
In a 600-frame real-time trace, 184 of 590 baseline Cgame steps differed from
the host-frame step (mean absolute difference 1.56 ms, P95 9 ms, maximum
28 ms); the buffered run had zero such differences. The short run measured
121.6 FPS before versus 120.6 FPS after, and work P95 was 17 ms in both.
This is a motion-cadence fix, not a demonstrated FPS gain. Snapshot-to-Cgame
lag rose from a median of 16 ms to 40 ms and P95 from 38 ms to 63 ms, so
other players appear about 25 ms later. Local input and prediction retain
their current host clock. The measured improvement in visible bot continuity
is an inference from the Cgame time trace and the original entity interpolation
path; final subjective acceptance still needs interactive play.

The release replay on Q3DM4 with three bots passed 600 fixed-step frames with
bounded presentation timing on all 600 frames. The 26 clock contracts include
regular 16 ms display frames and irregular 8/24 ms frames over 50 ms worker
snapshot boundaries.

## Frame time and bot cost

A 3,200-frame Q3DM4 three-bot replay at 2560×1440 with VSync off measured
72.02 FPS, work P50 12 ms, P95 27 ms, P99 43 ms and maximum 213 ms. The
maximum was at startup. Mean frame costs were simulation 3.34 ms (Cgame
3.24 ms), geometry 4.63 ms (polygon expansion 1.81 ms and scene batching
1.90 ms), and render 5.41 ms (3D draw 3.56 ms and worker wait 1.46 ms).
There were 204 frames at or above 25 ms, 78 at or above 35 ms and 12 at or
above 50 ms. Among the 204 slow frames, the largest measured phase was draw
on 120, expansion on 34, Cgame on 33 and scene batching on 17. Foreground
GC coincided with 61 and background GC with 60 of these frames; overlap
does not establish GC as their sole cause. The count of frames at or above
25 ms rose from 14 in frames 0–399 to 56 in frames 2800–3199. Later combat
also had more views and assets, so a single replay cannot isolate one cause.

The saved user config has `r_swapInterval 1`. In a short 2048×1536 Q3DM4
three-bot real-time comparison, the VSync-on run measured 58.57 FPS, P50
17 ms and P95 21 ms; VSync off measured 107.74 FPS, P50 7 ms and P95 19 ms.
The VSync stall appeared in native draw calls (about 8.98 ms per frame on
versus 1.20 ms off), while the measured final swap call remained near
0.04/0.03 ms. Thus the swap timer alone cannot rule out refresh pacing.
The available Windows displays reported 59 Hz in this session; the active
full-screen mode can differ.

In longer 3,200-frame 2048×1536 VSync-on replays, one bot measured 56.86
FPS, P95 28 ms and P99 42 ms, while three bots measured 55.37 FPS, P95
29 ms and P99 45 ms. Mean Cgame cost rose from 2.74 to 3.44 ms and geometry
from 4.13 to 5.20 ms. More bots also change combat effects and visible scene
content, so these are end-to-end observations rather than isolated AI time.
The worker prevents AI simulation from always blocking render, but it does
not remove entity rendering, effects or the remaining worker wait.

## Memory

In the 2560×1440 replay, committed heap rose from 335.5 MB at frame 16 to
453.0 MB at frame 3000, while reported live GC memory rose from 128.4 to
148.2 MB. Textures increased from 33 to 91 and visible views from three to
four in the sampled frames. This is consistent with assets being loaded as
combat progresses; it is not proof of a leak. A previous 6,000-frame combat
profile reached a committed-heap plateau in another trajectory. A longer
repeat after all assets are discovered is needed to establish a leak or a
reliable plateau in Q3DM4 specifically.

## Graphics restart and verification gates

`desktop_video.apply` recreates the Win32 OpenGL context. The menu previously
kept old texture slots after the restart, and the match restored only world
and scene textures when `r_picmip` changed. The new context also lost the
menu or match window title. Menu and match now re-upload their retained
images after every successful restart, including HUD, console, sky, fog,
dynamic light, flare and lightmap images in the match, and restore the title.
The Retail desktop-video test now follows the newly created HWND. It passed
Alt+Enter in the menu, a live in-match `vid_restart` from 800×600 to
1024×768, return to menu and clean shutdown. The separate fullscreen loading
handoff test passed with one fullscreen HWND through Q3DM0 loading and entry.
These automated checks do not replace a manual visual inspection of all
graphics modes.

Several verification scripts had stale assumptions after earlier refactors:
the frame-input probe searched for the old server-loop shape and called an
outdated frame signature; the lifecycle probe treated a MiniLang list as an
array; and the desktop-video test expected one HWND across a deliberate
context recreation. The probes now use the current production interfaces.
Passed checks include the release build, 26 Cgame-clock contracts, 95
frame-input contracts plus 29 app-routing and 21 Retail frame contracts,
120 Retail Cgame frames with 1,952 cumulative entities, nine original C
entity contracts plus 28 host contracts, nine original C postgame contracts
plus 40 host contracts, the Retail end-film route, the 600-frame three-bot
Q3DM4 replay, the desktop-video test and the fullscreen handoff test.

## Remaining work

The game is demonstrably more even in local bot presentation but is not yet
guaranteed to feel fully smooth. Long combat still has 25–50 ms CPU work
frames; VSync at this host's refresh can make missed frames more apparent.
The next optimization should profile the late combat draw and polygon
expansion phases with the same fixed encounter, then compare a focused change
across alternating runs. A manual moving and turning check on the user's
display should decide whether the remaining perceived issue is frame pacing,
camera input or another animation path.
