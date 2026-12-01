# MiniLang 1.3.18 and Q3DM4 heap-monitor profile

The playable Windows release now builds with the [published MiniLang 1.3.18 Windows x64 package](https://github.com/MiniLangProject/MiniLangCompilerML/releases/tag/v1.3.18). `scripts/build_release.py` pins its ZIP SHA-256 to `3074d0377b8a8c32c2ec98b1d25adbbea6a535ca1c75bff0745357de03ac3157` and extracted `mlc.exe` SHA-256 to `59e28bc1f6ba15ef57f55a24b5a7bffa62e6ff5c5edd994ac19e491d036a2c9d`. The normal game does **not** enable `--gc-lock-profile`; the flag is used only by the diagnostic replay below.

## Reproduction

```powershell
python scripts/build_release.py
python scripts/test_ingame_controls_render.py --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --no-gc-stats --gc-lock-profile --published-compiler --label gc_lock_1318
```

The generated replay samples `gc_lock_stat(0..190)` after the measured loop and prints each category plus the last 16 events of at least 2 ms. QPC end timestamps are aligned with the interval between consecutive `window.present()` calls. The generated source contains no `gc_stat` calls, avoiding that separate diagnostic's free-bin scan. `REPLAY_GC` zeros in this configuration are placeholders, not actual collection counts. Full logs and JSON summaries are under `build/reference/controls_render_replay/gc_lock_1318/` (ignored by Git).

The release build passed, as did a native one-frame `q3dm1` QVM preview, a 16-frame `q3dm4` smoke run, and the Retail fullscreen Tier cinematic test (visible video followed by level-selection return). Both 3,200-frame diagnostic replays below passed. Python syntax compilation of the changed scripts also passed.

## Measured three-bot run, default 128 MiB GC limit

The 3,200-frame replay passed. Presentation interval P50/P95/P99 was **16.784/27.360/42.544 ms**; 239 of 3,199 intervals reached 25 ms. The 220.262 ms maximum was frame 2, during startup, so it is not representative of sustained combat. Loop FPS was 54.80. These are one-run measurements, not a cross-version speedup claim.

| Compiler category | Events | Total time | Longest event | Events at least 2 ms |
| --- | ---: | ---: | ---: | ---: |
| Main-thread TLAB refill acquisition wait | 90,456 | 811.888 ms | 27.602 ms | 39 |
| Main-thread direct allocation acquisition wait | 154,089 | 444.883 ms | 24.593 ms | 42 |
| Collector free-range snapshot hold | 64 | 1,310.091 ms | 26.619 ms | 63 |
| Collector mark-bitmap clear hold | 64 | 6.823 ms | 0.195 ms | 0 |
| Collector completion-side monitor hold | 64 | 141.866 ms | 3.740 ms | 49 |

The free-range snapshot held the monitor for **20.47 ms on average**. Within the bounded recent-event rings, 11 of the last 16 snapshot holds overlapped in actual QPC time with a recorded main-thread allocation wait. At frame 2,886, the snapshot lasted 26.619 ms and a TLAB acquisition waited 27.602 ms, with 26.53 ms of exact overlap; the presentation interval was 56.273 ms. Frame 2,834 similarly had a 24.911 ms snapshot, a 25.071 ms TLAB wait, and a 57.762 ms presentation interval. The event rings retain only the last 16 slow events in each category, so they cannot assign every one of the 239 long frames. QPC wait times can include Windows descheduling; the near-complete overlap nevertheless gives direct evidence of heap-monitor contention.

The compiler holds `heap_monitor` around `fn_gc_reuse_snapshot` in [codegen_memory.ml](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.18/mlc/codegen/codegen_memory.ml#L1715-L1725). That helper protects free ranges and scans/coalesces its reuse bitmap in [codegen_concurrent_gc.ml](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.18/mlc/codegen/codegen_concurrent_gc.ml#L444-L650). The main thread waits in `EnterCriticalSection` in [codegen_threads.ml](https://github.com/MiniLangProject/MiniLangCompilerML/blob/v1.3.18/mlc/codegen/codegen_threads.ml#L487-L527). This explains a substantial class of residual frame spikes; CGame, geometry, bot work and scheduling still contribute separately.

## Game-side GC-limit experiment

The diagnostic replay accepts `--gc-limit` so the same scene can be built with a different compiler GC threshold. A second 3,200-frame run used `--gc-limit 256m --label gc_lock_1318_256m`; the shipped flag remains 128 MiB.

| Measure | 128 MiB | 256 MiB |
| --- | ---: | ---: |
| Collector snapshots | 64 | 33 |
| Total snapshot monitor hold | 1,310.1 ms | 685.7 ms |
| Main-thread allocation waits >=2 ms | 81 | 55 |
| Present P50 / P95 / P99 | 16.784 / 27.360 / 42.544 ms | 16.845 / 28.029 / 37.568 ms |
| Intervals >=25 ms | 239 | 290 |
| Loop FPS | 54.80 | 54.07 |
| Committed heap at frame 3,000 | 416 MiB | 544 MiB |

Doubling the threshold halves collector snapshots and lowers this run's P99, but increases memory by 128 MiB and makes P95, the count of long intervals, and average FPS slightly worse. One run per setting is insufficient to treat the P99 difference as a reliable gain. The playable GC limit therefore stays at 128 MiB; the compiler's long monitor hold needs the direct fix.

## Compiler follow-up

First add separate QPC subphase counters within `fn_gc_reuse_snapshot` for bitmap storage/clear, free-list protection, and bitmap scan/coalescing. If coalescing dominates, test an opt-in path that builds the same exclusion bitmap but leaves the 64 size bins intact. After traversing the detached `gc_free_head`, move its entries into those bins with the existing `fn_gc_free_merge` helper, clear the head, and skip snapshot-time bitmap coalescing. Each free block must appear exactly once, ranges must not overlap, and the total free bytes must be conserved. Every range below the frozen concurrent frontier must remain protected from reclamation. Do not simply release `heap_monitor` mid-snapshot: the allocator can mutate free-list nodes. Compare concurrent-GC correctness, frame times, fragmentation, and committed heap before making the path the default.
