"""Benchmark real F6 planning with deterministic, dense synthetic native offers.

Example from the repository root:
python -B tools/bench_synthesis_scan.py --archive packages/Synthesis-Assist-3.2.14.zip \
    --sizes 130 240 241 400 --repeats 50 --churn --report build/scan-benchmark.jsonl

Lua runs back to back, without an engine or frame delays. Timings are active work
only and include sample overhead. Sampled Lua memory excludes the Python host,
the native game and allocations reclaimed between samples. Each sample row
includes the real F9 validation time separately from the F6 measurement.
"""
import argparse
from hashlib import sha256
import json
import locale
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from time import perf_counter
from zipfile import ZipFile

from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "tests/fixtures/bench_synthesis_scan.lua"
PREFIX = "DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/SynthesisAssist/Scripts/"


def stage(archive, folder):
    with ZipFile(archive) as package:
        for entry in package.namelist():
            if not (entry.startswith(PREFIX) and entry.endswith(".lua")):
                continue
            path = folder / entry.removeprefix(PREFIX)
            if not path.resolve().is_relative_to(folder.resolve()):
                raise ValueError(entry)
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as out:
                out.write(package.read(entry))
    if not (folder / "main.lua").is_file():
        raise ValueError("Expected the Synthesis Assist release layout")
    return sha256(archive.read_bytes()).hexdigest()


def benchmark(scripts, size, args):
    lua = LuaRuntime()
    g = lua.globals()
    g.scripts = scripts.as_posix()
    g.seed = args.seed
    g.size = size
    g.elapsedMs = lambda: perf_counter() * 1000
    run = lua.execute(FIXTURE.read_text(encoding="utf8"), name="@" + FIXTURE.name)
    retained = lua.eval('function() collectgarbage("collect"); return collectgarbage("count")/1024 end')
    yield {"action": "start", "retained_lua_mib": retained()}
    for operation in ["cold", "travel"] + ["repeat"] * args.repeats:
        result = dict(run(operation).items())
        if operation != "repeat":
            result["retained_lua_mib"] = retained()
        yield result
    yield {"action": "after_repeats", "retained_lua_mib": retained()}
    if args.churn:
        for operation in ("threshold", "restore", "catch", "party", "replacement", "level", "repeat"):
            result = dict(run(operation).items())
            result["retained_lua_mib"] = retained()
            yield result
    run("reset")
    yield {"action": "reset", "retained_lua_mib": retained()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--sizes", nargs="+", type=int, default=[130, 240, 241, 400])
    parser.add_argument("--seed", type=int, default=41)
    parser.add_argument("--repeats", type=int, default=50)
    parser.add_argument("--churn", action="store_true")
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    if args.repeats < 1 or not all(4 <= size <= 996 for size in args.sizes):
        parser.error("Use one or more repeats and 4–996 eligible parents.")
    if os.name == "nt":
        locale.setlocale(locale.LC_CTYPE, ".UTF8")
    args.report.parent.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory() as tmp:
        scripts = Path(tmp)
        digest = stage(args.archive, scripts)
        with args.report.open("x", encoding="utf8") as out:
            for size in args.sizes:
                print(f"{args.archive.name}, {size} eligible parents", flush=True)
                for record in benchmark(scripts, size, args):
                    record.update(archive=args.archive.name, sha256=digest, seed=args.seed, size=size)
                    print(json.dumps(record, sort_keys=True), file=out, flush=True)
                    if record["action"] != "repeat":
                        print(record["action"], round(record.get("total_ms", 0), 2), "ms",
                              round(record["retained_lua_mib"], 2), "MiB after GC", flush=True)


if __name__ == "__main__":
    main()
