# MiniLang 1.3.19: Q3DM4 frame pacing

MiniQuake3 now pins the [published MiniLang 1.3.19 Windows x64 compiler](https://github.com/MiniLangProject/MiniLangCompilerML/releases/tag/v1.3.19). The verified ZIP SHA-256 is `f688901150b10db5d1c8ce57050b194e0332a099877efc87b232020881a2bf81`; the extracted `mlc.exe` SHA-256 is `cc66e0b3e62d7d3ba30ac81dad3ccac14c02bb91829c46c87ac3f9927b0e49b9`. The shipped game still uses `--gc-concurrent` with a 128 MiB GC limit and does not enable profiling.

The compiler's allocation-aware free index and deferred coalescing were developed and stress-tested in the [preceding experiment](2026-12-01-gc-deferred-coalescing.md). This report tests the actual published compiler against the prior published 1.3.18 build, focusing on long frame intervals rather than average FPS.

## Replay and controls

Three sequential 3,200-frame Q3DM4 runs used the original Retail QVMs, three bots, fixed 20 ms simulation steps, 2560×1440 hardware OpenGL on an RTX 5080, and VSync 1. The order was **1.3.19 A → 1.3.18 fresh → 1.3.19 B**. All three builds used the same 607 product source hashes and `--heap-reserve 2g --heap-commit 128m --gc-limit 128m --gc-concurrent --gc-lock-profile`. The new replay reads `gc_lock_stat(0..304)` with `--gc-snapshot-phases`; the earlier replay reads indices 0..190. Those extra reads and report lines occur after the measured loop. No replay used `gc_stat` diagnostics.

The 1.3.18 control reused its verified test executable, compiled with the pinned 1.3.18 package. The 1.3.19 replay can be reproduced with:

```powershell
python scripts/build_release.py
python scripts/test_ingame_controls_render.py --data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3 --width 2560 --height 1440 --frames 3200 --fixed-step-ms 20 --present-profile --swap-interval 1 --no-gc-stats --gc-lock-profile --gc-snapshot-phases --published-compiler --label gc_lock_1319_release_a
```

Logs are under the ignored `build/reference/controls_render_replay/gc_lock_1319_release_a/`, `gc_lock_1318_fresh/`, and `gc_lock_1319_release_b/` directories. All three runs passed with the same gameplay counters: 707 position changes, 1,650 attacks, 136 ammo decreases and three bots. Each had **416 MiB committed heap at frame 3,000**.

## Long frame intervals

The table uses QPC time between consecutive productive `window.present()` calls. It includes frames 100–3,200 (3,101 intervals), leaving startup and first-use uploads out of the steady-state comparison. Percentiles use the nearest-rank method.

| Measure | 1.3.18 fresh | 1.3.19 A | 1.3.19 B |
| --- | ---: | ---: | ---: |
| Present P95 | 32.290 ms | 31.109 ms | 31.220 ms |
| Present P99 | **50.367 ms** | **40.506 ms** | **41.371 ms** |
| Intervals ≥25 ms | 475 | 468 | 511 |
| Intervals ≥40 ms | 74 | 37 | 39 |
| Intervals ≥50 ms | **32** | **9** | **8** |
| Longest after frame 99 | 69.057 ms | 67.663 ms | 70.855 ms |

The two new runs each had about **half as many ≥40 ms intervals** and about **three quarters fewer ≥50 ms intervals** than the fresh control. P99 improved by 9.0–9.9 ms. Counts at 25 ms varied, and the single longest interval remained about 70 ms. This is a measured reduction in severe stutters for this replay, not proof that every remaining hitch is gone.

## GC monitor timing

`gc_lock_stat` categories cover process startup and the measured loop; they are not per-frame totals. Their QPC event rings can be aligned with individual present intervals. The first collection still seeds the free index and accounts for the longest new snapshot hold.

| Measure | 1.3.18 fresh | 1.3.19 A | 1.3.19 B |
| --- | ---: | ---: | ---: |
| Free-range snapshots | 64 | 63 | 62 |
| Mean snapshot monitor hold | 23.788 ms | **0.894 ms** | **1.022 ms** |
| Longest snapshot monitor hold | 34.253 ms | 16.343 ms | 17.282 ms |
| Snapshots ≥2 ms | 62 | 1 | 4 |
| Longest main-thread TLAB acquisition wait | 34.191 ms | 16.254 ms | 17.338 ms |
| Longest main-thread direct allocation wait | 30.702 ms | **4.624 ms** | **5.073 ms** |

Collection counts stayed nearly equal, so the improvement comes from shorter holds per snapshot. Combined main-thread TLAB and direct allocation wait fell from 1,575.3 ms to 451.2/455.0 ms over the process lifetime; events of at least 2 ms fell from 93 to 52/53. The lock measurements support the reduced severe-frame tail: normal snapshot setup no longer monopolizes the heap monitor for roughly 20–30 ms. Both new runs had their longest snapshot hold at frame 10, during the initial index seed. After frame 99, run A had no snapshot event of at least 2 ms; run B recorded 2.942 ms at frame 835 and 2.799 ms at frame 1,640. The 1.3.18 control instead reached 34.253 ms at frame 2,993, whose present interval was 59.109 ms. The 1.3.19 phase counters subdivide the snapshot monitor hold into bitmap setup, free-range protection and snapshot coalescing; those durations do not themselves show how long the main thread waited.

The release EXE passed a 16-frame Q3DM4 original-QVM smoke test and the Retail fullscreen Tier cinematic smoke test, including return to level selection. Python syntax checks for the modified build and replay scripts passed.

These are three sequential runs on one Windows machine. Bot work, CGame and geometry still produce long intervals, and host load can move percentile values. A longer player session is needed to judge subjective smoothness.
