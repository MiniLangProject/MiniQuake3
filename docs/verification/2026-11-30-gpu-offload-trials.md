# GPU offload trials — 30 November 2026

These are three separate rendering experiments. The production defaults remain
unchanged because neither integrated path produced a repeatable FPS gain in the
Q3DM4 three-bot replay. All measurements used the same local hardware OpenGL
build, RTX 5080, 2,560×1,440 requested resolution, VSync off and fixed 20 ms
simulation steps. Frame work percentiles measure the application loop; they
are not display presentation intervals. Diagnostic profiling itself has
overhead, so small differences should not be interpreted as improvements.

## 1. Static BSP geometry in GPU buffers

`MQ3_GPU_STATIC_BUFFERS=1` enables a four-slot VBO cache for the retained base
world batch. The visibility gather invalidates the old GPU copy before writing
new command bytes. A texture upload or release also invalidates packed colors,
which depend on texture availability. Unavailable VBO functions or an upload
failure use the existing CPU-array draw path. The opt-in path preserves the
same texture grouping, raster state and vertex packing; the native pixel test
compares its framebuffer with CPU arrays and covers visibility and texture
invalidation.

In a 600-frame Q3DM4 replay, the option uploaded 337 batches and drew 600
cached batches. With this option alone the replay reached 106.53 FPS (work P95
18 ms, P99 31 ms); with both new options disabled it reached 107.45 FPS (P95
18 ms, P99 29 ms). The frequently changing selected BSP faces make repeated
uploads more expensive than packing the visible triangles on the CPU. This
option stays disabled by default.

## 2. Packed MD3 frame animation and model transform

`scripts/test_gpu_md3.py` compiles a native WGL proof. It uploads two packed
MD3 frames, interpolates positions, and applies entity origin/axes in a GLSL
vertex shader. The resulting framebuffer matches a CPU world-triangle draw.
This proves the vertex format, interpolation and coordinate transform work on
the GPU. It is **not connected to gameplay rendering** and has no measured FPS
effect.

The current production model path expands MD3 surfaces to world-space
positions and normals before material selection, dynamic lighting, fog,
projected shadows and triangle batching. Adding a vertex shader after that
expansion would perform the transform twice. A useful production path needs a
model draw packet carrying packed frame buffers and entity uniforms directly
to the renderer, with CPU fallback for effects that require expanded geometry.
The proof deliberately avoids changing those semantics without the packet and
parity coverage.

## 3. Time-dependent material UV effects

`MQ3_GPU_UV_MATRIX=1` enables a fixed-function texture matrix for eligible
single-texture material passes. Scroll, rotate, scale and affine transform are
supported; turbulent UVs, deformations, generated coordinates, fog-adjusted
passes, varying colors, shader-time offsets and other cases retain the CPU
path. The matrix is pushed and restored around each eligible draw. The native
test compares the resulting pixels with CPU-transformed UVs.

In a paired 3,200-frame Q3DM4 replay with static buffers disabled, the GPU UV
matrix was used on 1,304 pass draws. It reached 75.24 FPS (work P95 25 ms,
P99 40 ms), versus 75.42 FPS (P95 26 ms, P99 40 ms) with the option disabled.
The mean geometry and render times were 4.464/5.235 ms with it, and
4.405/5.234 ms without it. The replay's positions, attacks, ammo, bot routes
and interpolation counters matched. The difference is below measurement noise
and does not support enabling the path by default.

## Verification

- `python scripts/test_gpu_static_batch.py` — framebuffer parity, visibility
  invalidation, texture invalidation and texture-matrix parity.
- `python scripts/test_gpu_md3.py` — packed-frame vertex-shader parity.
- `MQ3_BUILD_TOOLCHAIN=release python scripts/test_retained_world_batch.py` —
  54 retained-world sparse-selection contracts (set the variable using the
  syntax of the local shell).
- `python scripts/build_release.py` — release build.
- The controlled replay logs are under ignored local
  `build/reference/controls_render_replay/gpu_uv_3200/` and
  `build/reference/controls_render_replay/gpu_both_600/`.

The experiments show that moving a calculation to the GPU is useful only when
the CPU can skip the associated preparation and transfer. The next relevant
redesign target is the model draw-packet boundary, not another shader around
already expanded triangles.
