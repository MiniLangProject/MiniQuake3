# Concurrent GC: coalescing after the root handshake (2026-12-01)

This continues [the indexed free-range snapshot experiment](2026-12-01-gc-snapshot-followup.md). The change is confined to the experimental `fix/gc-snapshot-lock` branches of MiniLangCompilerPy and MiniLangCompilerML. The published 1.3.18 compiler and playable game build are unchanged.

## Design and safety boundary

The collector copies the allocation-aware central free bitmap while holding `heap_monitor`. It keeps blocks of at least 64 KiB in the central bins so mutators can use them immediately. It detaches smaller blocks and copies their bits into a second, private coalescing bitmap. The full immutable snapshot bitmap still excludes every previously free block from this collection. After the world-stop handshake captures roots and revokes private TLAB cursors, the worker resumes mutators, coalesces the detached ranges without holding `heap_monitor`, and publishes finished runs in short locked batches. New frees and allocations keep updating the active index.

Releasing the monitor *before* root capture was rejected: the earlier unlocked prototype corrupted live TLAB chains in 13 of 200 runs even after protecting new frees. Moving coalescing after the handshake passed 400 of 400 repeated `tlab_shared_heap` runs, the complete Windows concurrent-GC matrix with identical Python/native output images, and the native bitmap boundary test. `gc_concurrent_reuse.ml` completed 64 cycles with zero committed-heap growth.

The 64-KiB reserve came from replay measurements. Retaining only blocks of at least 1 MiB grew the committed game heap to 432 MiB at frame 3,000; retaining only blocks of at least 8 MiB grew it to 528 MiB. The 64-KiB version held it at 416 MiB, matching the indexed control.

## Matched Q3DM4 replay

Both compilers were built from their corresponding source trees. The control was freshly built from MiniLangCompilerML commit `eff1ab2`; an older prebuilt compiler was excluded after its phase counters showed the old full free-list scan. Each row is one 3,200-frame replay with three bots, fixed 20-ms simulation steps, 2560×1440 presentation, and no `gc_stat` diagnostics.

| Measure | Indexed control | Deferred coalescing, 64-KiB reserve |
| --- | ---: | ---: |
| Snapshot monitor hold, mean | 6.737 ms | **0.937 ms** |
| Snapshot monitor hold, max | 15.015 ms | 15.866 ms |
| TLAB acquisition wait, max | 9.173 ms | **4.073 ms** |
| Direct allocation acquisition wait, max | 15.248 ms | **3.972 ms** |
| Present P95 / P99 | 30.181 / 38.824 ms | 30.536 / 39.496 ms |
| Present intervals ≥25 ms | 445 | 469 |
| Committed heap at frame 3,000 | 416 MiB | 416 MiB |

The mean snapshot monitor hold fell about 86%, and the maximum allocation waits fell in this replay. The first cycle still takes about 16 ms because the active free-range index must be seeded by the full scan. The small differences in frame percentiles and spike counts do not establish a frame-rate improvement. The control and candidate logs are in `build/reference/controls_render_replay/gc_index_clean/` and `gc_deferred_64k/` respectively.

Five alternating runs of `benchmarks/concurrent_gc_reuse.ml` gave median wall times of 1,226.3 ms for the indexed control and 1,262.7 ms for deferred coalescing, about 3% slower for the candidate. Both retained the fixed live graph and completed 64 concurrent allocations. The extra bitmap copy, private-list bookkeeping, and monitor acquisitions trade throughput for lower worst-case allocation waiting. A truly pause-free collector is still not implemented: root handshakes and the initial index seed can stop managed threads.

This is a latency-oriented experimental result, not a basis for a stable release without longer fragmentation runs and repeated A/B frame measurements.
