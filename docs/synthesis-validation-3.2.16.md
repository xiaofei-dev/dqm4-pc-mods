# Synthesis Assist 3.2.16 verification

This maintenance build changes field preparation and the version label. Keep 3.2.15 as the baseline for the tests below. Matching priorities, candidate limits and the F9 execution path are unchanged.

## Field preparation

- After a normal field search and a completed background scan, leave the field. Return in a different save session while the full roster read is unavailable. The lightweight session check must release the old regular and speculative indexes.
- Open Mod Hub between reading the roster and querying pairs. Repeat after the last search step. Neither run may publish a prepared plan.
- Change the session or level during a suspended job. Long jobs recheck their inputs every 60 slices. Any foreground search starts from a fresh roster.
- Simulate a temporary read exception and a persistent query failure. Retry delays for unchanged inputs grow from three seconds to one minute. A tracked roster change or F6 bypasses the delay.

These cases are covered by `tests/test_idle_planner.py`. Automatic attempts never grant permission to spend points, use items or submit a pair.

## Repeat the stress checks

Use the environment in [Building](building.md). Run from the repository root with new report paths.

```powershell
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.16.zip --sizes 497 747 996 --seed 807931 --repeats 50 --churn --report build/stress120.jsonl
python -B tools/compare_synthesis.py --baseline packages/Synthesis-Assist-3.2.15.zip --candidate packages/Synthesis-Assist-3.2.16.zip --cases 0 --sizes 497 747 996 --scan-seeds 441 9061 --churn --report build/compare120.jsonl
python -B tools/soak_synthesis.py --scripts mods/SynthesisAssist/Scripts --hub-scripts $env:DQM4_HUB_SCRIPTS --entry 8192 --widgets 4096 --report build/menu120.json
```

The standard fixture adds three protected monsters, then recruits one more. The last case therefore reaches 1,000 monsters. Compare selected pairs and point spending as well as query counts. Check retained Lua memory after collection separately from temporary peak allocations.

## Live acceptance

Try a crowded ranch after recruiting or leveling a parent. Check field responsiveness, open and close Mod Hub during preparation, then use F6 and inspect F9. Watch for a long frame on the first large scan. Offline Lua measurements cannot establish live engine frame times or native memory usage. Keep public release pending until gameplay has been checked.
