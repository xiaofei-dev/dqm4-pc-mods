# Synthesis Assist 3.2.15 validation

The reference is 3.2.14, build 118. Compare both versions on identical inputs. A faster result with a different parent, child, inherited talent, point allocation, reservation or training task fails the comparison.

## What changed

- Recalculate material costs downstream of changed inputs, including cyclic recipes. Competing targets still share one pool of individuals.
- Reuse recipe structure and verified pair facts when their inputs match. A changed parent invalidates its edges.
- Stop exploring assignments with a proven conflict or a prefix that cannot improve the existing answer. Keep the previous tie order and account for search limits.
- Prepare a read-only field preview after F6. A fresh roster, settings, locks, prior route and game session must agree before reuse. F5 recovery and final execution keep their independent checks.
- Reduce arithmetic in the weighted matcher while retaining its exact ordering and weight operations.
- Split pair queries, graph processing and preview copies into smaller steps. Native calls can still overrun the scheduling target.

## Reproduce

Start from a checkout with both archives in `packages`. Use the test environment in [Building](building.md). Keep the 240-parent boundary unchanged and include cases on both sides.

```powershell
python -B tools/compare_synthesis.py --candidate packages/Synthesis-Assist-3.2.15.zip --seed 119 --cases 32 --sizes 32 130 240 241 400 --scan-seeds 41 73 --report build/compare-119.jsonl
python -B tools/compare_synthesis.py --candidate packages/Synthesis-Assist-3.2.15.zip --seed 120 --cases 0 --sizes 32 130 --scan-seeds 41 73 --churn --report build/churn-119.jsonl
```

Run the [mixed scenarios](synthesis-random-tests.md) against the extracted scripts with both Mod Hub configurations. Also exercise interruption during preparation, a changed favorite, an altered completion lock and a map transition. The [previous release checks](synthesis-validation-3.2.14.md) cover repeated searches and menu cleanup.

## In-game acceptance

Check field responsiveness after scouting and leveling, then open F6 before and after preparation completes. Confirm that a newly protected individual stays excluded. Compare the F9 review with the preview. Treat CPU timings from offline replays separately from actual frame times. Live gameplay acceptance remains pending.
