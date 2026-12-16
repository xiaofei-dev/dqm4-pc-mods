# Synthesis Assist 3.2.14 validation

Build **118** passed the offline release checks. Run the [in-game checklist](release-audit.md#in-game-checks) before treating controller input, rendering, native calls or a real save transition as verified. The [player guide](synthesis-assist.md) covers setup and recovery.

## What changed for players

- **Scouting and training.** The field guide checks whether a spare parent has reached the level needed or an adult is available again. A replacement still has to satisfy ancestry and reservation rules for the remaining goals.
- **Item use.** Automatic training checks the next individual again after using an item. If the assistant cannot verify a seed on its intended recipient, inspect the monster and inventory before retrying.
- **Batch safety.** The assistant rechecks parent identity before spending points and submitting a pair. It verifies the newborn before placement. A verified size or personality change during training lets the next pair continue. An unexpected roster change stops the batch. Use **F5** to check what finished before making a new plan.

## Dense pairing and repeated scans

The benchmark provides two possible children per eligible pair and three extra protected monsters. It runs the packaged planner and validates each result through F9. Measurements include active computation and sampling overhead. Frame waits, rendering and the game's native queries are outside these measurements.

| Eligible parents | First scan, seconds | Cached scan, median ms | Peak sampled Lua heap, MiB |
| ---: | ---: | ---: | ---: |
| 130 | 2.66–3.01 | 3.60–3.80 | 67.3 |
| 240 | 13.35–15.76 | 6.50–6.70 | 188.2 |
| 241 | 0.65–0.83 | 6.66–7.04 | 39.8 |
| 400 | 1.43–1.53 | 11.24–11.43 | 77.9 |
| 700 | 4.04–4.10 | 19.47–20.29 | 196.7 |
| 996 | 7.01 | 28.30 | 356.9 |

These are the ranges across the runs below, including the first scan in each roster change test. The last row uses a single seed. Peak memory is the largest sampled value at each size.

**The slowest first scan was at 240 eligible parents.** At this boundary the planner still uses exact weighted matching. Above it the planner limits the candidate set. The same jump was present in 3.2.12. In the densest 240-parent test a single callback took up to 71.8 ms. This remains a performance risk. A future optimization should compare which pairs win as well as how long the scan takes.

All 1,315 searches on 3.2.14 and 870 on 3.2.12 passed review. Build 118 included 1,255 unchanged repeats, 15 first scans, 15 returns after travel and 30 changes. Unchanged scans made no new offspring queries. Across blocks of 50 to 120 repeats the Lua heap after garbage collection changed by less than 0.001 MiB. At 996 eligible parents the initial scan checked 495,510 pairs. Recruiting the 1,000th monster added only 996 pair queries.

## Repeated menu use

Two long-lived Lua sessions exercised the entry point and the Hub widget code with simulated engine objects.

- 4,096 F6 and F9 cycles included hidden slots, Hub pauses, history, exclusions, travel and roster changes.
- 2,048 panel cycles covered nine languages, two themes and two sizes. All first clicks worked. The harness rejected 2,032 stale input events. No unintended item use or batch submission occurred.
- All 48 collection checkpoints released the watched objects. After collection, the observed Lua heap ranged from 4,694.47 to 4,695.97 KiB for entry cycles and 5,260.84 to 5,260.98 KiB for panel cycles. A deliberate retention fault in an isolated copy failed the check.

These observations cover Lua references in the fixtures. Native widget lifetime, input timing with a physical controller and total game memory still need live observation.

## Replay of local history

The replay used 52 recorded batches. All 1,428 planned pairs passed preflight under the reconstructed conditions. The records confirmed 1,260 births, including 816 rows with 113,563 SP of planned spending. Another 166 pairs had never started. Two submissions lacked a recorded result and stayed unresolved. The replay never retried them.

Two consecutive journals provided three roster states with 158, 145 and 141 monsters. Six F6 to F9 runs covered those states plus training, protection and Monsterpedia variants. They checked 56,938 candidates and validated 37 selected pairs. F5 recognized all four finished pairs in the last batch. A protection test excluded all six marked individuals. Across 22 team presets, toggling Monsterpedia and DLC independently produced 88 task views with 297 rows.

The offline recipe lookup offered all 17 recorded offspring and reproduced each enhancement value. All 48 stale preview attempts and 42 stale execution checks were rejected after changes to parent data, identity, session or availability.

The replay used recorded identities, enhancement, talents and available pedigree. Missing levels, SP, flags and native offers were modeled. One talent lacked a catalog entry and used a 200-point cap in the fixture. Neither journal had a profile key, so these records cannot verify cross-profile recovery. Private journals, settings and saves are excluded from the repository and release.

## Repeat the public tests

Follow [Windows setup](building.md) and extract the [player ZIP](../packages/Synthesis-Assist-3.2.14.zip). Substitute the two script directories in the last command. Use a new report name for each run.

```powershell
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.14.zip --sizes 130 240 241 400 700 --seed 41 --repeats 50 --report build/scan41.jsonl
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.14.zip --sizes 130 240 241 400 700 --seed 73 --repeats 120 --report build/scan73.jsonl
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.14.zip --sizes 130 241 400 240 --churn --seed 122 --repeats 75 --report build/changes.jsonl
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.14.zip --sizes 996 --churn --seed 20261216 --repeats 100 --report build/limit.jsonl
python -B tools/soak_synthesis.py --scripts "C:\extracted\SynthesisAssist\Scripts" --hub-scripts "C:\mods\ModHub\Scripts" --entry 4096 --widgets 2048 --report build/menu-soak.json
```

For the baseline, rerun the first two commands with the [3.2.12 archive](../packages/Synthesis-Assist-3.2.12.zip) and different output names. See the separate [mixed scenario campaign](synthesis-random-tests.md#build-118-results) for randomized fault and workflow coverage.
