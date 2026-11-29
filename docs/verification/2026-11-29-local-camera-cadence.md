# Local first-person camera cadence (2026-11-29)

The local playable loop creates a user command before drawing each Cgame frame.
It runs `ClientThink` for that command immediately. Previously the command was
stamped with the preceding Cgame time, following the original network client's
`CL_SendCmd` ordering. In this direct local host, a long frame therefore moved
the camera by the preceding short frame's interval; the next short frame caught
up by the long interval. Average FPS could remain high while the first-person
view alternated between short and long spatial steps.

In an isolated copy of the 1.3.9 build, a 300-frame Retail `q3dm1` OpenGL smoke
run held `+forward` and recorded the camera, Cgame clock, server tick and
pre-presentation time on every frame. On a straight 41-frame segment, the
horizontal displacement was compared with 320 units/second times the current
host frame interval:

| Local usercmd timestamp | Mean absolute step error | Maximum step error |
| --- | ---: | ---: |
| Previous Cgame time | 0.654 units | 3.520 units |
| Current host time | 0.022 units | 0.086 units |

For example, a 20 ms frame in the original path moved the camera about 2.88
units (9 ms at 320 units/second); the following 11 ms frame moved about 6.40
units (20 ms). This was a timing mismatch, not coordinate rounding. The two
runs had different frame-time distributions, so the table measures the
per-frame relationship rather than claiming a controlled FPS improvement.

The productive change stamps only direct local commands with the current host
time. Remote commands and demos keep the preceding Cgame time. The Retail
client-frame regression covers alternating 8/24 ms local frames and checks
that movement does not catch up one frame late.

After the source change, `python scripts/test_client_frame_input.py --data-root
build` (with `MQ3_BUILD_TOOLCHAIN=release`) passed 95 input contracts, 29 app
routing contracts, seven unchanged-C records and 21 Retail QVM contracts.
`python scripts/build_release.py` rebuilt the game with the pinned MiniLang
1.3.9 compiler. A 300-frame `q3dm1` OpenGL smoke of that build completed.

The Windows desktop was locked during this check. The numeric camera and
renderer-path evidence does not replace a visual playthrough on an unlocked
display. The local graphics configuration also has `r_swapInterval=0`; display
synchronization can be assessed separately if residual visual judder remains.
