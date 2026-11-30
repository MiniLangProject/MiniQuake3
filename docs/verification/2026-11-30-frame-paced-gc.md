# MiniLang 1.3.15 frame-paced GC experiment — 30 November 2026

## Setup

The [published MiniLang 1.3.15 Windows x64 release](https://github.com/MiniLangProject/MiniLangCompilerML/releases/tag/v1.3.15) adds `gc_frame_step(budgetMicroseconds)` for programs compiled with `--gc-concurrent`. A positive call after presentation gives the background collector a soft work grant for that frame. Zero restores unrestricted background work. The grant does not start a collection or guarantee a maximum frame pause; allocation failure can bypass it.

The package ZIP SHA-256 was checked against the published asset digest (`43bd23b48a760b821fab89772f1316909540452e1fddd769253664ca79c89e71`). The extracted `mlc.exe` SHA-256 was `8206d0d0c2fcd546aff2de0422dab7dd35250ff6c70c0ddd59d5067e7d345bc0`. The existing pinned compiler is 1.3.9. Both used the playable runtime flags: 2 GiB heap reserve, 128 MiB initial commit, 128 MiB GC limit, and concurrent GC. The experiment did not change the shipped game or its compiler pin.

Each row below is the productive Windows hardware OpenGL loop with the same deterministic 3,200-frame Q3DM4 replay, three Retail bots, requested 2,560×1,440 mode, and 20 ms game-clock step on an RTX 5080. Gameplay counters matched in every run: 707 position changes, 1,650 attacks, 136 ammo decreases, 1,827 camera changes, 3,200 interpolation frames, 33 bot route builds and nine route fallbacks. Runs were sequential, so host load can still affect their times. Frame-work percentiles have 1 ms clock resolution. FPS includes replay bookkeeping; it is not a GPU timing measurement.

| Compiler / GC grant | FPS | Work P95 | Work P99 | Longest work frame | Heap used at frame 3000 | Completed GC cycles at frame 3000 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1.3.9, normal, run 1 | 71.91 | 27 ms | 41 ms | 213 ms | 424 MiB | 67 |
| 1.3.15, normal, run 1 | 70.54 | 28 ms | 43 ms | 203 ms | 418 MiB | 68 |
| 1.3.15, 500 µs/frame | 75.00 | 23 ms | 32 ms | 239 ms | 2,048 MiB | 19 |
| 1.3.15, 2,000 µs/frame | 72.16 | 25 ms | 37 ms | 204 ms | 1,056 MiB | 39 |
| 1.3.15, 5,000 µs/frame | 69.38 | 27 ms | 39 ms | 201 ms | 655 MiB | 54 |
| 1.3.15, 10,000 µs/frame | 71.40 | 27 ms | 39 ms | 211 ms | 525 MiB | 62 |
| 1.3.9, normal, run 2 | 73.32 | 26 ms | 42 ms | 200 ms | 422 MiB | 67 |
| 1.3.15, normal, run 2 | 67.41 | 29 ms | 45 ms | 155 ms | 407 MiB | 67 |

The 500 µs setting improves the measured percentiles but fills the full 2 GiB reserved heap by frame 2500. Its worst work frame is also 239 ms. At 2 ms the collector still falls behind and uses more than 1 GiB. The 5–10 ms grants retain more heap than normal collection and do not improve overall frame delivery reliably. `heap_bytes_used()` is the allocation frontier, not the live-object set; committed heap is the better comparison of retained process memory. The longest cooperative GC pause (`gc_stat(19)`, QueryPerformanceCounter frequency 10 MHz) is about 20–28 ms across runs; the frame grants are not pause caps. At 500 µs the cumulative cooperative pause time at frame 3000 drops to 652 ms versus about 2,442 ms in the first normal run, largely because many fewer collections complete.

The longer 6,000-frame comparison checks whether the 10 ms heap continues growing. It plateaus by frame 3000, but still retains more memory and is slower overall than 1.3.9 without pacing:

| 6,000-frame run | FPS | Work P95 | Work P99 | Longest work frame | Heap frontier at frame 6000 | Committed heap at frame 6000 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1.3.9, normal | 74.30 | 26 ms | 40 ms | 204 ms | 424 MiB | 432 MiB |
| 1.3.15, 10,000 µs/frame | 72.24 | 26 ms | 39 ms | 207 ms | 510 MiB | 512 MiB |

Both 6,000-frame runs matched the gameplay counters: 1,314 position changes, 3,000 attacks, 260 ammo decreases, 3,427 camera changes, 6,000 interpolated frames, 51 route builds and 16 fallbacks. The one-millisecond P99 difference is at the clock's resolution and does not establish a smoother game.

## Higher-grant follow-up

At the user's request, the same 6,000-frame replay was repeated with 15 and 20 ms grants. A separate, memory-intensive compiler was running on the host during these runs. The 1.3.9 control was repeated under that load; timings across the three runs remain subject to changing contention and should not be compared directly with the earlier, quieter runs.

| Run with concurrent host load | FPS | Work P95 | Work P99 | Committed heap at frame 6000 | Longest GC pause |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.3.9, normal | 67.94 | 28 ms | 43 ms | 432 MiB | 27.6 ms |
| 1.3.15, 15,000 µs/frame | 66.47 | 28 ms | 42 ms | 480 MiB | 30.5 ms |
| 1.3.15, 20,000 µs/frame | 66.67 | 29 ms | 44 ms | 464 MiB | 28.3 ms |

Both higher-grant heaps plateaued by frame 5000. Their completed GC cycles at frame 6000 were 118 and 120, close to the normal run's 122. All three runs passed with identical gameplay counters. A larger grant lets the collector keep up and nearly removes the memory penalty, but also removes the measured P99 advantage; the slight differences fall within test resolution and host-load variation. The decision to retain the pinned, unrestricted 1.3.9 runtime stands.

**Decision:** Keep the playable build on MiniLang 1.3.9 with unrestricted concurrent GC. No tested fixed frame grant combines a reliable frame-time gain with bounded memory in this workload. The replay harness retains an opt-in compiler root, a `gc_frame_step` injection, and GC diagnostics so later compiler releases or adaptive policies can be tested against the same gameplay path.

## Reproduction

Unpack the published 1.3.15 release under `build/toolchains` and verify its ZIP digest first. Then run, for example:

```powershell
python scripts/test_ingame_controls_render.py --published-compiler --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --label gc_baseline
python scripts/test_ingame_controls_render.py --compiler-root build/toolchains/MiniLang-1.3.15/MiniLangCompilerML-1.3.15-windows-x64 --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --gc-frame-step --gc-frame-budget-us 5000 --label gc_paced
```

Use `--gc-frame-budget-us 0` to disable an injected frame grant or `-1` to skip its call. Test-only `REPLAY_GC` lines report collector phase, cycle counts, cooperative-pause ticks and heap usage every 500 frames. The `.log` and `.json` outputs stay under ignored `build/reference/controls_render_replay/<label>/`.
