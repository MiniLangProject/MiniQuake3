# Concurrent-GC snapshot follow-up (2026-12-01)

This follows the [MiniLang 1.3.18 Q3DM4 lock profile](2026-12-01-minilang-1318-gc-lock-profile.md) and the MiniQuake3 investigation's proposed compiler experiments. Both MiniLangCompilerPy and MiniLangCompilerML were tested from clean 1.3.18 worktrees. The production compiler and game settings remain at 1.3.18 and 128 MiB GC limit.

## Measurement

An opt-in `gc_lock_stat` extension measures three nested phases of `fn_gc_reuse_snapshot`: bitmap allocation/clear, protection of free ranges, and bitmap scan/coalescing. Existing indices 0-190 retain their meanings; indices 191-304 provide the new counters and recent slow-event rings. `scripts/test_ingame_controls_render.py --gc-snapshot-phases` reads these only when using an explicit experimental compiler. The measurements below are single Q3DM4 runs with three bots, 3,200 frames, fixed 20 ms simulation steps, 2560x1440 presentation, and no `gc_stat` diagnostics in the replay. The full command follows the earlier report, adding `--gc-snapshot-phases --compiler-root <experimental-toolchain>`.

| Variant | Snapshot mean | Protect mean | Coalesce mean | Present P95 | Intervals >=25 ms | Heap committed at frame 3,000 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1.3.18 baseline | 20.470 ms | not measured | not measured | 27.360 ms | 239 | 416 MiB |
| Phase-instrumented 64 KiB TLAB | 20.819 ms | 15.403 ms | 5.284 ms | 27.489 ms | 252 | 416 MiB |
| Preserve free bins, skip coalescing | 41.167 ms | not separately retained | skipped | 37.209 ms | 546 | 496 MiB |
| Prefetch next free node, cache minimum | 21.212 ms | 15.811 ms | not separately retained | 27.865 ms | 281 | 416 MiB |
| 128 KiB concurrent TLAB | 20.712 ms | 15.420 ms | 5.163 ms | 27.664 ms | 257 | 416 MiB |

Each instrumented run completed 64 snapshots. The 64 KiB setup/clear phase averaged only 0.131 ms. Free-range protection consumed roughly 74% of the snapshot time, while bitmap coalescing consumed roughly 25%. A direct SIMD rewrite of bitmap clearing or scanning therefore has limited upside for this workload; the protection phase traverses pointer-linked, cache-cold free blocks. The attempted prefetch did not measurably improve it. Doubling TLAB capacity cut refills only from 91,339 to 88,779 in the comparable runs and did not shorten the protection phase. These one-run frame differences should be treated as measurement noise; the large preserve-bins regression is nevertheless clear in both frame time and heap growth.

## Correctness checks

The opt-in phase profile passed the full concurrent-GC matrix with the self-hosted compiler and Python reference compiler, and the profile test verifies the new index ranges and boundaries in both implementations. The 128 KiB candidate passed a partial matrix, but changed a size-bin fixture's expected free-block count from 129 to 127. That candidate and its temporary fixture change were reverted after the game measurement. The preserve-bins candidate was also reverted. A trial that released `heap_monitor` between snapshot protection and coalescing produced 16 failures in 100 `tlab_shared_heap` runs, versus 0 in 100 on the baseline, including corrupted live chains; it was reverted. Releasing the existing monitor mid-snapshot is therefore unsafe.

## Next compiler design

The expensive operation is repeatedly rebuilding the free-range exclusion bitmap from every free-list node under one monitor hold. The next prototype should maintain an allocation-aware free-range index as blocks enter and leave the central free lists and when TLAB tails return. Its snapshot must be immutable for the collector, while allocation and free can proceed in a separate active epoch. The transition must establish a coherent frontier and root handshake; a detached free list alone is insufficient. A bounded mutation log or epoch scheme can reconcile updates that occur while a bitmap copy is prepared outside the monitor. Verify each epoch against a heap walk: no live object may be classified free, every free range must be represented once, and allocated ranges must not overlap. Then run the full concurrent-GC matrix, repeated thread stress tests, and the same game replay with committed-heap and frame-time comparisons.

The target is to reduce the long monitor hold to a short metadata publication step. A concurrent collector cannot honestly promise that no thread ever waits: root handshakes, allocation synchronization, operating-system scheduling, and finite memory still impose latency. The present compiler does **not** have a validated pause-free snapshot path, so no experimental algorithm was enabled in production.

## Free-range index prototype

The next step above has now been implemented on experimental branches in both compilers. A second bitmap tracks central free bytes: `fn_gc_free_push` sets a range, and `fn_gc_free_take` clears it while the heap monitor is held. A GC cycle copies that active bitmap into the immutable exclusion bitmap, clears the central bins, and coalesces the copied ranges. Index updates are suspended during this coalescing because the union of free bytes does not change. The first cycle seeds the index from the original full scan. If the heap exceeds index capacity, the next cycle falls back to the full scan and reseeds a larger bitmap. A metadata-allocation failure invalidates the index. The index is private to the experimental compiler builds; the released 1.3.18 toolchain is unchanged.

The same Q3DM4 3,200-frame replay completed on the final prototype. All rows below are single runs; frame percentiles can vary with GPU and OS scheduling.

| Measure | Phase-instrumented 1.3.18 | Final free-range index |
| --- | ---: | ---: |
| Snapshot monitor hold, mean / max | 20.819 / 27.187 ms | **6.407 / 13.883 ms** |
| Free-list protection, total over 64 cycles | 985.784 ms | **9.695 ms** |
| TLAB acquisition wait, maximum | 27.612 ms | **11.742 ms** |
| Direct allocation acquisition wait, maximum | 25.365 ms | **7.904 ms** |
| Present P50 / P95 / P99 | 16.833 / 27.489 / 42.450 ms | 16.970 / 27.878 / 36.680 ms |
| Present intervals at least 25 ms | 252 | 315 |
| Heap committed at frame 3,000 | 416 MiB | 416 MiB |

The snapshot hold fell about 69% and the maximum allocation waits fell substantially. P99 presentation improved in this run, while P95 and the count of intervals at least 25 ms did not. The latter differences do not establish an overall frame-rate improvement. Coalescing remains under the monitor for about 5.95 ms per cycle, so the prototype does **not** eliminate pauses.

Both compilers passed the full Windows concurrent-GC matrix with identical output images across their normal/object pipelines and across native/Python compilers. The final native image passed 100 additional `tlab_shared_heap` runs without failure. In five alternating runs of `benchmarks/concurrent_gc_reuse.ml`, median wall time was 1.195 s before and 1.192 s with the index; both had zero heap growth. Peak RSS increased from 212.30 to 215.31 MB, about 3 MB of additional bitmap metadata for that smaller workload. The untracked measurement files remain under `build/` in the respective worktrees.

To shorten the remaining hold, coalescing would need collector-private bins and a safe publication protocol that handles TLAB retirement, new frees, and the root handshake. The previous trial that simply released the monitor during coalescing failed 16 of 100 TLAB stress runs. That path must not be enabled without a redesigned handoff and repeated correctness checks.
