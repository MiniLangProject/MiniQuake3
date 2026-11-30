# Packed QVM polygon experiment — 1 December 2026

## Question and candidate

Q3DM4 CGame calls `CG_R_ADDPOLYTOSCENE` about 141 times per frame. The
existing QVM bridge creates an array and a `PolyVert` with XYZ, UV and color
arrays for each vertex before the scene queue takes ownership. An isolated
probe of 14,100 real bridge calls measured 558 requested bytes per three-vertex
polygon and 725 per four-vertex polygon.

The candidate copied each QVM `polyVert_t` into an owned packed byte block at
trap time, then decoded corners directly into retained triangle arrays during
scene expansion. It handled the common single-polygon path; multi-polygon,
RagePro and fog submissions retained the existing path. Completed views kept
their byte blocks across queue resets so later QVM writes or new frames could
not alter a submitted polygon. The candidate was a packed **managed** buffer,
not a native-memory arena.

The same probe measured 196 requested bytes per candidate trap for both vertex
counts, a 65–73% reduction in that bridge/queue section. Twelve alternating
process runs also reduced its median elapsed time from 35.03 to 19.37 ms for
14,100 three-vertex calls and from 40.32 to 19.62 ms for four-vertex calls.
Those microtimes include process start and exclude subsequent triangulation.

## Productive replay

Frozen baseline and candidate source trees ran the same productive Windows
OpenGL Q3DM4 replay: 3 Retail bots, 3,200 fixed 20 ms game steps, requested
2,560×1,440 mode, VSync on, CPU and QPC present profiling. Each row excludes
the first 50 intervals, leaving 3,150 presentation intervals. Runs were
serial in baseline/candidate/baseline/candidate order.

| Variant | Present P95 | Present P99 | Intervals ≥25 ms | Intervals with GC pause ≥5 ms | Main-view requested bytes/frame |
| --- | ---: | ---: | ---: | ---: | ---: |
| Baseline 1 | 28.573 ms | 41.793 ms | 203 | 116 | 691,814 |
| Candidate 1 | 26.169 ms | 40.394 ms | 188 | 112 | 701,025 |
| Baseline 2 | 26.878 ms | 39.397 ms | 188 | 116 | 691,568 |
| Candidate 2 | 26.112 ms | 41.533 ms | 179 | 112 | 701,157 |

The candidate improved P95 in both pairs, but P99 improved by 1.399 ms in the
first and worsened by 2.136 ms in the second. Its GC-pause interval count
changed only from 116 to 112. Committed heap at frame 3,000 was 400 MiB for
both candidate runs versus 416 MiB for both baselines. The main-view requested
byte counter starts after CGame, so its increase cannot be used as a whole-frame
allocation comparison with the trap probe. All four replays passed; their
reported end-state view, texture, HUD, sound and triangle counts matched.

The candidate also passed 18 focused packed-polygon contracts, 45 scene-queue
contracts, 23 CGame extended-renderer contracts, 62 geometry contracts, two
portal-clip contracts and 30 scene-batch contracts with MiniLang 1.3.9.

## Decision

The local allocation saving did not establish a repeatable P99 improvement.
The polymorphic `Poly.verts` representation, additional triangle ownership
state and packed-block lifetime add maintenance and parity risk. The candidate
was therefore **not retained in the productive source**. The baseline and
candidate source snapshots, exact patch, focused probe, test and replay logs
remain in ignored local `build/reference/poly_nativearray_ab/` and
`build/reference/poly_alloc_measure/` for follow-up experiments.

The playable release already compiles with `--gc-concurrent` on MiniLang 1.3.9.
That switch overlaps collector work with gameplay but does not eliminate the
measured short cooperative pauses. A future native arena should first measure
requested bytes by active trap and then test a packed polygon ABI together
with downstream triangle preparation. Repeated identical replays must show
lower GC pauses and Present P99 while preserving fog, portal, multi-view and
snapshot behavior.
