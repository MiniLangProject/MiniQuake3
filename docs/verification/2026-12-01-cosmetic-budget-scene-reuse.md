# Frame-distributed impact marks and scene reuse (2026-12-01)

## Scope and correctness

The original BaseQ3 CGame QVM still calculates shotgun traces, mark fragments,
gameplay events, and particle submissions synchronously. Its mark-fragment trap
returns data consumed immediately by the QVM. Deferring that call would change
the original game's behavior.

The renderer now admits at most 12 **new persistent impact-mark fragments** per
displayed frame. Fragments still pending after two frames are admitted
regardless of the remaining budget. The filter recognizes only BaseQ3's
`bullet_mrk`, `burn_med_mrk`, and `hole_lg_mrk` shaders. Existing marks, temporary
player shadows, other polygons, sprites, models, lights, and all VM calls pass
through immediately. A bounded 512-entry index shares admission decisions
between main and portal views; overflow falls back to the original rendering
path. BaseQ3 resubmits these three persistent mark types every frame. This
policy does not change hit detection or the order of admitted polygons.

The scene geometry path fills retained inline BSP-model triangle records
directly. The dynamic-light batch shares the converted regular-pass vertex
records while keeping independent triangle metadata. MD3 frame and transform
caches already existed; this change does not stagger model animation or
collision. The Q3DM4 combat burst contains far more new model triangles than
new mark polygons, so the cosmetic budget cannot remove the whole spike.

## Verification

- MiniLang 1.3.9: 64 QVM scene geometry, 33 scene batch, and 22 cosmetic budget
  contracts pass. The latter covers two-frame deadlines, fade colors,
  multi-view decisions, one-shot passthrough, capacity overflow, fog identity,
  and expiry.
- The complete 1.3.9 `MiniQuake3.exe` builds and exits successfully from a
  16-frame Q3DM4 `--play-qvm-smoke` run with hardware OpenGL.
- A 120-frame and multiple 3,200-frame productive Q3DM4 replays with the
  unchanged original QVMs, three bots, fixed 20 ms input steps, 2560×1440,
  and VSync 1 pass. Movement, attack, ammo, bot-route, and interpolation
  counters match the frozen source baseline.
- The shipped 1.3.9 compiler also passes a 3,200-frame Q3DM4 replay: 52.78
  loop FPS, 46.69 ms presentation P99, and 344 intervals ≥25 ms. Its frame
  2779 still reached 74.56 ms, including a 20.98 ms GC pause. The scene and
  cosmetic changes do not eliminate collector or worker spikes.
- A synthetic 1.3.9 steady-state benchmark of 250 retained mark polygons over
  10,000 frames measured 1,578 ms with filtering and 16 ms for the empty-frame
  control: about **0.16 ms additional work per frame**. It is an isolated CPU
  cost, not a game-frame or GPU measurement.

The following MiniLang 1.3.16 replays use identical source inputs except for
this change and byte-identical native DLLs. Values exclude frames 1–50. The
combat P95 uses frames 2700–2900; "slow" means presentation interval ≥25 ms.
Concurrent desktop load varied, including one conspicuously slow candidate run.

| Run | Overall P99 | Slow frames | Combat P95 | Frame 2779 |
| --- | ---: | ---: | ---: | ---: |
| Frozen source 1 | 51.23 ms | 461 | 54.88 ms | 54.54 ms |
| Candidate 1 | 59.59 ms | 730 | 52.60 ms | 51.13 ms |
| Frozen source 2 | 50.51 ms | 414 | 54.81 ms | 54.70 ms |
| Candidate 2 | 46.35 ms | 375 | 50.80 ms | 50.80 ms |

The known impact interval and combat-window P95 improved in both candidate
runs, by roughly 3–4 ms. Overall P99 and FPS are **not reliably improved** across
these runs. The active renderer, CGame traces, model expansion, worker waits,
and desktop load still create long intervals; this change is not a full
smoothness fix.

Reproduce the isolated checks with `scripts/build_release.py --source
tests/<name>.ml --output <name>.exe` and run the resulting EXE from `build/`.
Use `cosmetic_poly_budget_contracts.ml`, `qvm_scene_geometry_contracts.ml`,
`qvm_scene_batch_contracts.ml`, and `cosmetic_poly_budget_benchmark.ml` for the
four entrypoints. The productive replay is `scripts/test_ingame_controls_render.py
--data-root build/reference/retail-root --mode moving --map q3dm4 --bots 3
--width 2560 --height 1440 --frames 3200 --fixed-step-ms 20
--present-profile --swap-interval 1 --compiler-root <MiniLang-1.3.16-root>`.
Retail assets are local and are not included in the repository.
