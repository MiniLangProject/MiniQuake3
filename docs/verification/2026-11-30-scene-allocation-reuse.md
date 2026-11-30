# Q3DM4 scene allocation reuse — 30 November 2026

## Change

The productive scene path now reuses decoded `refEntity_t` records and their
owned vector/color arrays within the same view slot. The 140-byte decoder
updates every field and validates the payload before changing a retained
record. This avoids creating a record and several small arrays for every
entity on every frame.

When the exact triangle count changes, the new scene array also retains
existing triangle records up to the shorter length. The output array remains
exactly sized to the planned scene, so the material catalog, portal and draw
paths keep their established `len(triangles)` semantics. The copy is local to
the previous geometry of that view; independent views do not share the
decoder scratch. Fresh geometry is still built where no prior view exists.

## Controlled replay

The baseline is the published `9de5b621` build. Both variants ran the same
productive hardware OpenGL Q3DM4 replay twice: Retail QVMs, three bots,
3,200 fixed 20 ms game steps, requested 2,560×1,440 mode, VSync off and
`--cpu-profile --profile-min-ms 1`. The baseline and candidate executables
were kept separate for the repeated runs. All four complete runs reported
identical gameplay counters: 707 position changes, 1,650 attacks, 136 ammo
decreases, 33 bot route builds, 9 route fallbacks and 3,200 interpolated
frames.

| Variant/run | Mean frame work | P95 | P99 | Frames >=25 ms | Main-view requested bytes/frame | Frames with GC pause ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline 1 | 13.715 ms | 28 ms | 41 ms | 203 | 1,008,782 | 193 |
| Reuse 1 | 14.045 ms | 27 ms | 41 ms | 195 | 691,491 | 173 |
| Baseline 2 | 14.004 ms | 27 ms | 42 ms | 201 | 1,008,847 | 190 |
| Reuse 2 | 14.136 ms | 28 ms | 41 ms | 211 | 691,963 | 173 |

The main view requested about **31% fewer bytes** in both paired comparisons.
At frame 3,000 the baseline had completed 68 GC cycles and reuse had
completed 62 cycles in both runs. Committed heap was 436 MiB in both baseline
and reuse runs, so these figures do not demonstrate lower committed memory.
The central requested-byte counter is a proxy for allocation traffic, not
live memory. GC pause ticks are process-wide. The FPS and frame-time results
do **not** establish a performance improvement: mean frame work was slightly
higher with reuse, and P95/P99 and slow-frame counts varied between runs.

The decoder-only intermediate variant requested about 1.7% fewer main-view
bytes than baseline, but its two frame-time runs also varied substantially;
it is retained only as part of the larger allocation reduction.

## Verification

- `python scripts/build_release.py` builds the complete application with
  MiniLang 1.3.9.
- `MQ3_BUILD_TOOLCHAIN=release python scripts/test_scene_queue.py` checks the
  original scene ABI and all 45 scene-queue contracts, including every field
  of the reused decoder and malformed-input behavior.
- The release-toolchain scene geometry, scene batch, reuse ownership and
  portal render tests cover exact and changing scene sizes, MD3/inline
  transitions, shadow policy and view ownership.
- The replay logs are in ignored local
  `build/reference/controls_render_replay/alloc_baseline/` and
  `alloc_retained/` directories.

This change reduces GC traffic but does not resolve Q3DM4's frame-time tail.
The next larger CPU target is avoiding repeated model/material expansion and
per-triangle draw preparation, with parity coverage for fog, lights, shader
stages and shadows. The packed-MD3 GPU proof in the previous experiment is
still separate from the productive renderer.
