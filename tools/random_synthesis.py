"""Run and replay generated scenarios against the shipped Synthesis Assist code."""
import argparse
from hashlib import sha256
import json
import locale
import os
from pathlib import Path
import secrets
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[1]
REQUIRED = {
    "routes": "completed_chains automatic_replans duplicate_carriers deferred_batches mid_rank_S mid_rank_X "
              "target_edits excluded_favorite excluded_party excluded_reserve training_tasks catch_tasks",
    "builds": "rebuild_continue rebuild_finish identity_rechecks stale_rebuild_rejections optimal_bindings "
              "budget_pass budget_train budget_block automatic_items points_spent",
    "batches": "terminal_none terminal_identity terminal_after_allocate terminal_incomplete terminal_stale_submit "
               "terminal_identity_submit terminal_options terminal_timeout terminal_refused terminal_stop_after "
               "terminal_wrong_child terminal_survivor placed_party placed_reserve placed_ranch paid_resume "
               "history_done history_ready history_held ui_mouse ui_keyboard",
    "ui": "compact wide light dark locale_en locale_zh-Hans locale_zh-Hant locale_ja locale_ko locale_it "
          "locale_fr locale_es locale_de single_click facet_switch guide hub cancel switch reopen "
          "pad_up pad_down pad_left pad_right key_page",
    "talents": "allow deny capture complete favorite floor replace train rescan reuse subset confirmed",
    "drags": "swap portrait team same gap row_gap outside stale held_outside focus superseded deferred "
             "unmoved hub guide next_click immediate_select immediate_stale immediate_hub immediate_focus immediate_action",
    "fieldplay": "mixed_goals hud_comparisons cold_checks captures trained team_swaps protected_returns "
                 "held_inputs goal_edits save_changes bursts lineage_swaps equal_count_swaps",
    "aftercare": "archived_twins comparison_change manual_item changed_stock stale_identity save_switch "
                 "interrupted_auto retry_without_replay rework_hold protected_rescan queue_revalidation "
                 "stale_receipt manual_adjustment uninterrupted_queue",
    "resumption": "initial_pairs excluded_pairs births_before_restart restarts manual_locks changed_rules "
                  "resumed_pairs verified_births protected_pairs stale_confirmations trained_parents rejected_spend "
                  "interrupted_paid interrupted_wait interrupted_unknown interrupted_receipt interrupted_edited",
    "parity": "comparisons reused recomputed edited interrupted confirmed stale_rejected routed built",
    "workflow": "click hotkey preserved hub_return talent_back reserves nested_back stale_review unload "
                "session_change settings_race backup_busy submit_one",
}


def script_digest(root):
    digest = sha256()
    for path in sorted(root.rglob("*.lua"), key=lambda p: p.relative_to(root).as_posix()):
        digest.update(path.relative_to(root).as_posix().encode("utf-8") + b"\0")
        digest.update(sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def main():
    # Lupa passes UTF-8 file names to the Windows C runtime. Steam's
    # default game folder contains a full-width digit (U+FF14).
    if os.name == "nt":
        locale.setlocale(locale.LC_CTYPE, ".UTF8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cases", type=int, default=64, help="number of seeds per group")
    parser.add_argument("--seed", type=int, help="first seed, random if omitted")
    parser.add_argument("--group", choices=REQUIRED, action="append", help="repeat to select several groups")
    parser.add_argument("--require-coverage", action="store_true", help="fail if any required outcome was not exercised")
    parser.add_argument("--hub-scripts", type=Path, help="ModHub/Scripts folder for offline widget tests")
    parser.add_argument("--scripts", type=Path, help="SynthesisAssist/Scripts from an extracted build")
    parser.add_argument("--report", type=Path, help="write a new JSON report, including replay commands on failure")
    args = parser.parse_args()
    groups = list(dict.fromkeys(args.group or REQUIRED))
    if args.cases < 1 or args.cases > 2**31:
        parser.error("Use a positive number of cases up to 2**31.")
    start = args.seed if args.seed is not None else secrets.randbelow(2**31 - args.cases + 1)
    if start < 0 or start + args.cases > 2**31:
        parser.error("The requested seed range must fit in 0..2147483647.")
    if args.report and (args.report.suffix.lower() != ".json" or args.report.exists()):
        parser.error("Use a new .json file for --report.")
    if args.hub_scripts:
        os.environ["DQM4_HUB_SCRIPTS"] = str(args.hub_scripts.resolve())
    widgets = {"ui", "drags"}.intersection(groups)
    widget_path = Path(os.getenv("DQM4_HUB_SCRIPTS", "")) / "mh/ui.lua"
    if widgets and not widget_path.is_file():
        parser.error("The ui and drags groups need --hub-scripts or DQM4_HUB_SCRIPTS.")
    print(f"Seeds {start} to {start + args.cases - 1} inclusive, {args.cases} per group", flush=True)
    sys.path.insert(0, str(ROOT / "tests"))
    import mod_paths
    if args.scripts:
        mod_paths.SYNTH_SCRIPTS = args.scripts.resolve()
        if not (mod_paths.SYNTH_SCRIPTS / "main.lua").is_file():
            parser.error("--scripts must point to SynthesisAssist/Scripts with main.lua.")
    summary = {"first_seed": start, "cases_per_group": args.cases, "groups": {}}
    summary["scripts_sha256"] = script_digest(mod_paths.SYNTH_SCRIPTS)
    if widgets:
        summary["hub_ui_sha256"] = sha256(widget_path.read_bytes()).hexdigest()
    passed = True
    with TemporaryDirectory() as temp:
        os.environ.update(SYNTH_SEED=str(start), SYNTH_CASES=str(args.cases), SYNTH_REPORT=temp)
        for group in groups:
            suite = unittest.defaultTestLoader.loadTestsFromName("test_random_" + group)
            result = unittest.TextTestRunner(verbosity=1).run(suite)
            data = Path(temp) / f"{group}.json"
            ok = result.wasSuccessful() and not result.skipped and data.is_file()
            record = json.loads(data.read_text("utf-8")) if data.is_file() else {}
            ok = bool(ok and record.get("passed") == args.cases)
            if result.skipped:
                record["skipped"] = [str(case) for case, _ in result.skipped]
            if not ok and not record.get("failures"):
                record["errors"] = [msg for _, msg in result.failures + result.errors]
            missing = [k for k in REQUIRED[group].split() if not record.get("counts", {}).get(k)]
            record["missing_outcomes"] = missing
            if args.require_coverage and missing:
                print(f"{group} missing {', '.join(missing)}", file=sys.stderr)
                ok = False
            passed &= ok
            record["ok"] = ok
            summary["groups"][group] = record
            status = "OK" if ok else "INCOMPLETE" if not result.failures and not result.errors else "FAILED"
            print(f"{group}: {record.get('passed', 0)}/{args.cases} scenarios passed ({status})", flush=True)
    if script_digest(mod_paths.SYNTH_SCRIPTS) != summary["scripts_sha256"] or (
            widgets and sha256(widget_path.read_bytes()).hexdigest() != summary["hub_ui_sha256"]):
        summary["inputs_changed"] = True
        print("Test inputs changed during the run. Repeat against a stable copy.", file=sys.stderr)
        passed = False
    summary["ok"] = passed
    if args.report:
        args.report.parent.mkdir(exist_ok=True, parents=True)
        with args.report.open("x", encoding="utf-8") as out:
            json.dump(summary, out, sort_keys=True, ensure_ascii=False, indent=2)
            out.write("\n")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
