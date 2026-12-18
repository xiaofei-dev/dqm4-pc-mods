"""Compare synthesis plans on identical inputs across two versions.

python -B tools/compare_synthesis.py --seed 31 --cases 8 --report build/mixed-compare.jsonl
python -B tools/compare_synthesis.py --candidate packages/Synthesis-Assist-3.2.15.zip \
    --cases 0 --sizes 130 240 241 --scan-seeds 41 73 --report build/dense-compare.jsonl

Each side runs in a fresh Lua VM. The comparison preserves order within each
plan, including parents, offspring, talents, SP allocation and reservations.
Derived from public synthetic fixtures only. Use bench_synthesis_scan.py for
timings as the observer adds work to each scan.
"""
import argparse
from collections import Counter
from hashlib import sha256
from itertools import zip_longest
import json
import locale
import os
from pathlib import Path
from random import Random
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

from lupa.lua54 import LuaRuntime

from bench_synthesis_scan import ROOT, stage

sys.path.insert(0, str(ROOT / "tests"))
import test_monster_builds  # noqa: E402
import test_shared_skill_floor  # noqa: E402

FIXTURES = ROOT / "tests" / "fixtures"
GROUPS = ("routes", "fieldplay", "parity", "talents", "batches", "competing")
FIXTURE_TYPES = {
    "parity": (test_monster_builds, test_monster_builds.MonsterBuildTests),
    "talents": (test_shared_skill_floor, test_shared_skill_floor.SharedSkillFloorTests),
}
EXPECTED = {
    "routes": {"plan", "reservations", "hud"},
    "fieldplay": {"hud"},
    "parity": {"plan", "confirmed", "edit", "selected"},
    "talents": {"plan", "selected"},
    "batches": {"confirmed", "history"},
    "competing": {"plan"},
    "scan": {"plan", "confirmed", "selected"},
}


def prepare(source, temp):
    if source.is_file():
        return temp, stage(source, temp)
    if not (source / "main.lua").is_file():
        raise ValueError(f"Expected a Synthesis Assist ZIP or Scripts folder at {source}")
    h = sha256()
    for path in sorted(source.rglob("*.lua")):
        # Freeze a work in progress for the duration of the campaign.
        relative = path.relative_to(source)
        copy = temp / relative
        copy.parent.mkdir(parents=True, exist_ok=True)
        data = path.read_bytes()
        copy.write_bytes(data)
        h.update(relative.as_posix().encode() + b"\x00")
        h.update(sha256(data).digest())
    return temp, h.hexdigest()


def execute(scripts, group, seed, size, churn):
    fixture = None
    if group in FIXTURE_TYPES:
        # Keep the simulated native talent offers and team catalog unchanged.
        module, builder = FIXTURE_TYPES[group]
        fixture = builder()
        old = module.SYNTH_SCRIPTS
        try:
            module.SYNTH_SCRIPTS = scripts
            fixture.setUp()
        finally:
            module.SYNTH_SCRIPTS = old
        vm = fixture.vm
    else:
        vm = LuaRuntime()
    g = vm.globals()
    g.scripts = scripts.as_posix()
    g.group = group
    g.seed = g.scenarioSeed = seed
    g.roll = Random(seed).randint
    trace = []
    g.trace = g.step = trace.append
    g.elapsedMs = lambda: perf_counter() * 1000
    g.size = size
    events = []
    g.capture = lambda kind, data, count=0: events.append((kind, data, count))

    def load(name):
        return vm.execute((FIXTURES / name).read_text(encoding="utf8"), name="@" + name)

    try:
        load("compare_synthesis.lua")
        if group == "scan":
            run = load("bench_synthesis_scan.lua")
            actions = ["cold", "travel", "repeat"]
            if churn:
                actions.extend(("threshold", "restore", "catch", "party", "replacement", "level", "repeat"))
            for action in actions:
                trace.append(action)
                run(action)
        elif group == "competing":
            load("compare_competing.lua")
        elif group == "batches":
            with TemporaryDirectory() as directory:
                g.file = (Path(directory) / "resume").as_posix()
                g.trace = vm.table()
                load("random_batches.lua")
                trace.extend(g.trace.values())
                events.append(("history", json.dumps(trace), 0))
        else:
            load(f"random_{group}.lua")
        seen = {kind for kind, _, _ in events}
        if missing := EXPECTED[group] - seen:
            raise AssertionError(f"Missing observations {missing}")
    except Exception as exc:
        raise AssertionError(f"{group} seed={seed} size={size} steps={trace}") from exc
    finally:
        if fixture:
            fixture.doCleanups()
    return events


def compare(left, right, label):
    for number, (a, b) in enumerate(zip_longest(left, right), start=1):
        if a == b:
            continue
        if a is None or b is None or a[0] != b[0]:
            raise AssertionError(f"{label} observation {number} changed types or length")
        start = next((i for i, pair in enumerate(zip_longest(a[1], b[1]))
                      if pair[0] != pair[1]), 0)
        window = slice(max(0, start - 75), start + 125)
        raise AssertionError(f"{label} observation {number} {a[0]} at offset {start}\n"
                             f"baseline {a[1][window]}\ncandidate {b[1][window]}")


def scenarios(args):
    for seed in range(args.seed, args.seed + args.cases):
        for group in GROUPS:
            yield group, seed, None
    for size in args.sizes:
        for seed in args.scan_seeds:
            yield "scan", seed, size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, default=ROOT / "packages/Synthesis-Assist-3.2.14.zip")
    parser.add_argument("--candidate", type=Path, default=ROOT / "mods/SynthesisAssist/Scripts")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--cases", type=int, default=4)
    parser.add_argument("--sizes", type=int, nargs="+", default=[])
    parser.add_argument("--scan-seeds", type=int, nargs="+", default=[41])
    parser.add_argument("--churn", action="store_true")
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    if args.cases < 0 or (not args.cases and not args.sizes):
        parser.error("Request at least one mixed scenario seed or a scan size.")
    if args.seed < 0 or args.seed + args.cases > 2**31 or any(
            not 0 <= seed < 2**31 for seed in args.scan_seeds):
        parser.error("Use seeds in 0..2147483647.")
    if any(not 4 <= n <= 996 for n in args.sizes):
        parser.error("Use 4..996 eligible parents.")
    if os.name == "nt":
        locale.setlocale(locale.LC_CTYPE, ".UTF8")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as tmp, args.report.open("x", encoding="utf8") as out:
        old, old_hash = prepare(args.baseline, Path(tmp) / "baseline")
        new, new_hash = prepare(args.candidate, Path(tmp) / "candidate")
        print(json.dumps(dict(baseline=args.baseline.name, candidate=args.candidate.name,
                              baseline_sha256=old_hash, candidate_sha256=new_hash,
                              churn=args.churn)), file=out, flush=True)
        totals = Counter()
        for n, (group, seed, size) in enumerate(scenarios(args), start=1):
            label = f"{group} seed={seed} size={size}"
            left = execute(old, group, seed, size, args.churn)
            right = execute(new, group, seed, size, args.churn)
            compare(left, right, label)
            counts = Counter(kind for kind, _, _ in left)
            counts["plan_rows"] = sum(k for kind, _, k in left if kind == "plan")
            counts["confirmed_rows"] = sum(k for kind, _, k in left if kind == "confirmed")
            totals.update(counts)
            digest = sha256(json.dumps(left, separators=(",", ":")).encode()).hexdigest()
            print(json.dumps(dict(group=group, seed=seed, size=size, observed=counts,
                                  trace_sha256=digest), sort_keys=True), file=out, flush=True)
            print(f"Matched {label}, {len(left)} observations", flush=True)
        print(json.dumps(dict(passed=n, totals=totals), sort_keys=True), file=out)
        print(f"Matched {n} scenarios, {dict(totals)}")


if __name__ == "__main__":
    main()
