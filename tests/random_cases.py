"""Shared seed runner for offline Synthesis Assist simulations."""
from collections import Counter
from pathlib import Path
import json
import os
import time
import unittest


def run_cases(group, check, default=8):
    """Invoke each case independently. Keep deterministic smoke seeds in discovery."""
    start = int(os.environ.get("SYNTH_SEED", "1"))
    count = int(os.environ.get("SYNTH_CASES", default))
    if start < 0 or count <= 0 or start + count > 2**31:
        raise ValueError("Use a positive case count and seeds in 0..2147483647")
    report = os.environ.get("SYNTH_REPORT")
    totals = Counter()
    examples = {}
    failures = []
    started = time.monotonic()
    passed = 0
    for seed in range(start, start + count):
        try:
            observed = check(seed)
            if not isinstance(observed, dict) or not observed or not all(
                isinstance(key, str) and isinstance(value, int) and value >= 0
                for key, value in observed.items()
            ):
                raise ValueError("Missing or invalid scenario counters")
            totals.update(observed)
            for key, value in observed.items():
                if value:
                    examples.setdefault(key, seed)
            passed += 1
        except unittest.SkipTest:
            raise
        except Exception as error:
            hint = f"python -B tools/random_synthesis.py --group {group} --seed {seed} --cases 1"
            failures.append({"seed": seed, "replay": hint, "error": str(error)})
            if not report:
                raise AssertionError(f"Failed {group}, seed {seed}. Replay with {hint}\n{error}") from error
            if len(failures) >= 10:
                break
    if report:
        result = dict(group=group, first_seed=start, requested=count, passed=passed,
                      failures=failures, counts=dict(totals), example_seeds=examples,
                      seconds=round(time.monotonic() - started, 3))
        with (Path(report) / (group + ".json")).open("w", encoding="utf-8") as out:
            json.dump(result, out, ensure_ascii=False, indent=2, sort_keys=True)
        if failures:
            first = failures[0]
            raise AssertionError(f"{len(failures)} failures. Replay with {first['replay']}\n{first['error']}")
