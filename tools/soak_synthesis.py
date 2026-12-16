"""Repeat F6 and widget sessions without resetting Lua, using offline engine fixtures."""
import argparse
from hashlib import sha256
import json
import locale
import os
from pathlib import Path
import statistics
import sys
from time import perf_counter

from random_synthesis import ROOT, script_digest


# Track released panels through weak keys. Drop our deliberately stale click
# before taking a retained-heap sample so the probe cannot keep a widget alive.
PROBE = """
local refs=setmetatable({},{__mode='k'})
function watch(value) refs[value]=true end
function sample()
    if dropProbe then dropProbe() end
    local before=collectgarbage("count")
    collectgarbage()
    collectgarbage()
    local live=0
    for _ in pairs(refs) do live=live+1 end
    return before,collectgarbage("count"),live
end
"""


def measure(vm, kind, cycles):
    vm.execute(PROBE)
    cycle, sample = vm.globals().cycle, vm.globals().sample
    samples, timings = [], []
    for i in range(1, cycles + 1):
        start = perf_counter()
        try:
            cycle(i)
        except Exception as error:
            raise AssertionError(f"{kind} cycle {i}: {error}") from error
        timings.append((perf_counter() - start) * 1000)
        if i % 128 == 0 or i == cycles:
            before, after, live = sample()
            samples.append(dict(cycle=i, before_kib=round(before, 2), after_kib=round(after, 2),
                                retained_panels_or_models=live))
            print(f"{kind} {i}/{cycles}, collected heap {after:.1f} KiB, retained objects {live}", flush=True)
            if live:
                raise AssertionError(f"{kind} retained {live} watched objects after cycle {i}")
    window = min(256, cycles // 2)
    return dict(cycles=cycles, counts=dict(vm.globals().counts.items()), samples=samples,
                heap_change_kib=round(samples[-1]["after_kib"] - samples[0]["after_kib"], 2),
                timing_ms=dict(median=round(statistics.median(timings), 3),
                               p95=round(sorted(timings)[(95 * cycles - 1) // 100], 3),
                               window=window,
                               first_median=round(statistics.median(timings[:window]), 3),
                               last_median=round(statistics.median(timings[-window:]), 3)))


def main():
    if os.name == "nt":
        locale.setlocale(locale.LC_CTYPE, ".UTF8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scripts", type=Path, default=ROOT / "mods/SynthesisAssist/Scripts")
    parser.add_argument("--hub-scripts", type=Path, default=os.environ.get("DQM4_HUB_SCRIPTS"))
    parser.add_argument("--entry", type=int, default=4096, help="F6 sessions, in multiples of eight")
    parser.add_argument("--widgets", type=int, default=2048, help="panel sessions, in multiples of eight")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    if not args.hub_scripts or not (args.hub_scripts / "mh/ui.lua").is_file():
        parser.error("Pass a trusted Mod Hub Scripts folder or set DQM4_HUB_SCRIPTS.")
    if any(n < 16 or n % 8 for n in (args.entry, args.widgets)):
        parser.error("Both counts must be multiples of eight, at least 16.")
    if args.report and args.report.exists():
        parser.error("Use a new report path.")
    os.environ["DQM4_HUB_SCRIPTS"] = str(args.hub_scripts.resolve())
    sys.path.insert(0, str(ROOT / "tests"))
    import mod_paths
    mod_paths.SYNTH_SCRIPTS = args.scripts.resolve()
    import test_entry
    import test_mouse_panel
    import test_training_ui

    def fingerprints():
        return dict(scripts_sha256=script_digest(mod_paths.SYNTH_SCRIPTS),
                    hub_ui_sha256=sha256((args.hub_scripts / "mh/ui.lua").read_bytes()).hexdigest())

    def entry():
        case = test_entry.EntryTest()
        try:
            vm = case.hotkey_vm()
            code = (mod_paths.FIXTURES / "soak_entry.lua").read_text("utf-8")
            vm.execute(code, name="@soak_entry.lua")
            return measure(vm, "entry", args.entry)
        finally:
            case.doCleanups()

    def widgets():
        case = test_mouse_panel.MousePanelTests()
        try:
            case.setUp()
            code = (mod_paths.FIXTURES / "soak_widgets.lua").read_text("utf-8")
            case._run_widget_case(test_training_ui.WIDGETS + code)
            return measure(case.vm, "widgets", args.widgets)
        finally:
            case.doCleanups()

    start = fingerprints()
    report = {**start, "entry": entry(), "widgets": widgets()}
    if fingerprints() != start:
        raise RuntimeError("Test inputs changed during the run.")
    for name in ("entry", "widgets"):
        print(name, report[name]["timing_ms"])
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        with args.report.open("x", encoding="utf-8") as out:
            json.dump(report, out, indent=2, sort_keys=True)
            out.write("\n")


if __name__ == "__main__":
    main()
