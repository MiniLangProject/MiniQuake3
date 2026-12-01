# Pinned MiniLang 1.3.16 compiler upgrade (2026-12-01)

## Correction and build pin

The playable `MiniQuake3.exe` was still compiled by the pinned MiniLang 1.3.9
release after the separate 1.3.16 Q3DM4 experiments. The benchmark EXEs did
not update `scripts/build_release.py` or the normal playable build. This
upgrade makes the verified 1.3.16 Windows x64 package the release-build pin.

The [official v1.3.16 release](https://github.com/MiniLangProject/MiniLangCompilerML/releases/tag/v1.3.16)
supplies `MiniLangCompilerML-1.3.16-windows-x64.zip`. Its package SHA-256 is
`34de68bc709649104ae1110af3d179b97906d6b3c098b874d4b52d93c0a9faa9`;
the extracted `mlc.exe` SHA-256 is
`ca6b992f598d56b8ba7913d6dcea107e111c4ef964205f95c4b9187ea08bc669`.
The build checks both hashes and every unpacked package entry before reuse.
It keeps the historical `artifacts/toolchain/` unchanged. The playable runtime
continues to use `--gc-concurrent`, a 128 MiB GC limit, and the same heap
reserve/commit settings. No frame-step GC budget is enabled.

The previous 1.3.9 memory and frame-time reports remain historical evidence;
their compiler labels were not rewritten. Future screenshot metadata and
function-call profiles derive the current version from the release pin.

## Local verification

`scripts/build_release.py` rebuilt the complete GUI game and original QVMs
with the verified 1.3.16 compiler. `build/MiniQuake3.exe.release-inputs.json`
records release `1.3.16` and compiler SHA-256
`ca6b992f598d56b8ba7913d6dcea107e111c4ef964205f95c4b9187ea08bc669`.
The new GUI EXE SHA-256 is
`b8c327aa5c60ed4212f05c2e785595c628dbc46176b8723fff7c0ca45c76a546`.
A 16-frame Q3DM4 `--play-qvm-smoke` run exited successfully with hardware
OpenGL. The package cache/extraction test passed. Focused 1.3.16 contract
executables also passed: 64 scene-geometry, 33 scene-batch, and 22 cosmetic
impact-mark checks.

A productive 3,200-frame Q3DM4 replay with three bots, fixed 20 ms input
steps, 2560×1440, VSync 1, and the original QVMs passed with the new pinned
compiler. The 1.3.9 comparison used the same game source and runtime flags;
its numbers are from the immediately preceding release-compiler replay.

| Measure | 1.3.9 | 1.3.16 |
| --- | ---: | ---: |
| Loop FPS | 52.779 | 53.247 |
| Presentation P99 | 46.688 ms | 46.962 ms |
| Presentation intervals ≥25 ms | 344 | 317 |
| Largest GC stop window | 30.372 ms | 0.243 ms |
| Frame 2779 interval | 74.563 ms | 51.043 ms |
| GC stop window in frame 2779 | 20.981 ms | 0 ms |
| Committed heap at frame 3000 | 416 MiB | 400 MiB |

The large 1.3.9 GC pause is absent from the new run, including at the known
impact frame. Overall P99 and FPS are too close and too variable between runs
to claim a general performance gain. `gc_stat(18)` measures a GC-thread stop
window including safepoint coordination, not precisely the blocked main-thread
time, so the frame-2779 difference cannot be assigned wholly to GC. The
new frame-2779 interval remains 51.043 ms with zero recorded worker wait and
a 0.068 ms `SwapBuffers` call. CGame collision, model expansion, and scene
batching remain significant. Collector heap-monitor waits outside the
stop-window counter need direct measurement before ranking all remaining
spike causes.

Both comparison replays inject `gc_stat` diagnostics. Under MiniLang 1.3.16,
that call also enables a collector free-bin statistics scan that the normal
GUI EXE does not compile. These numbers characterize the replay builds, not
an interactive timing trace of the unmodified EXE. The
[follow-up frame-spike audit](2026-12-01-residual-frame-spikes.md) separates
this diagnostic effect from the remaining game and renderer work.

The primary reproduction commands are:

```powershell
python scripts/test_release_toolchain_cache.py
python scripts/build_release.py
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --label release1316
```

The original Q3DM4 impact sequence also has substantial CGame collision,
model expansion, and scene-batch work with no measured GC stop window.
That counter does not exclude heap-monitor waits. Both runtime and scene
paths need direct measurement before claiming a 16.7 ms frame budget.
