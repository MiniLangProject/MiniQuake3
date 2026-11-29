# Q3DM4 frame-time investigation — 29 November 2026

## Cause

The slowdown was CPU work, not fog or GPU draw time. Turning fog off in the
Q3DM4 comparison did not materially change frame time. Native GL draw and
swap together took roughly 1–2 ms even on frames that stalled for 3–6 seconds.
Those stalls occurred in MiniLang's per-vertex world-stage update. Q3DM4's
`textures/gothic_block/gkcspinemove` has two 672-triangle stages with
`deformVertexes bulge 3 10 1`. Both stages rebuilt many short-lived arrays
and sampled sine separately for each vertex every frame. The accumulating
allocations caused severe collector pauses.

Bot chat also had an independent quadratic allocation path: removing the
first console-message free slot appended each remaining slot to a new array
one at a time. Botlib trap 509 consumed 44.5 seconds across seven calls in a
diagnostic run. Free-slot initialization and removal now allocate their final
array size once and copy by index. Allocation order is unchanged.

## Change

Eligible static-UV, identity-color bulge stages now retain packed source
positions, normals and base U coordinates. A 1024-sample float32 table is
computed once with the existing MiniLang shader waveform. One native call
updates an entire visible stage, including specular alpha when needed. Other
stages and fog-affected passes continue through the existing update path.
The retained-world selection copies the matching packed source records for
its visible triangles. The native source-buffer layout and shader constraints
are documented at the C export and MiniLang wrapper.

## Verification

Windows hardware OpenGL, NVIDIA GeForce RTX 5080, 1280×720, published
MiniLang 1.3.9, original Retail QVMs and a locally owned Retail `pak0.pk3`:

| Run | Frames | FPS | Work P95 | Work P99 | Work max |
| --- | ---: | ---: | ---: | ---: | ---: |
| Q3DM4 final | 900 | 101.95 | 13 ms | 27 ms | 31 ms |
| Q3DM1 control | 300 | 110.58 | 12 ms | 21 ms | 26 ms |

The earlier Q3DM4 180-frame run was about 47 FPS; later longer diagnostic
runs exposed multi-second frames. Those baselines have different durations
and simulation states, so the table above is the reproducible final
measurement rather than a paired percentage claim. An intermediate Q3DM4
300-frame run also reached 97.59 FPS, work P95 14 ms and max 30 ms.

The bulge contract compares every output byte for both lightmap and specular
stages across 128 triangles, two viewpoints and three times. Vertex colors,
alpha, UVs and unchanged fields are exact; position differences are bounded
to float32 rounding (10⁻⁵ near the origin, 10⁻⁴ for larger coordinates).
`playable_world_batch_contracts.exe` passed 73 contracts.
`ai_console_message_contracts.exe` passed 25 contracts. The native playable
window build and lifecycle suite passed. The retained-world suite passed 54
contracts and 432 Retail differential cases across three maps. A Q3DM4
hardware frame capture was visually inspected.

Reproduce the long run with:

```powershell
python scripts/benchmark_playable.py --frames 900 --map q3dm4 --data-root build/reference/retail-root --output build/reference/q3dm4_bulge_900
```

The local Retail archive and QVMs must be present; the repository does not
provide game data. This test uses a fixed starting viewpoint and automated
simulation, so it does not cover every camera angle or a complete match.
