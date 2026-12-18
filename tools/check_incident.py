"""Run the latest portable incident cases before the general Windows suite."""
import hashlib
from itertools import permutations
import json
import os
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
CASES = ("test_seed_step_dispatch", "test_batch_before_write",
         "test_task_diagnostics", "test_item_diagnostics", "test_decision_log",
         "test_material_entry", "test_material_display", "test_recruited_parent_training", "test_workshop_material_receipts",
         "test_build_fallback", "test_build_material_priority", "test_build_competition", "test_hud_progress_135",
         "test_copy_migration", "test_reserve_live_refresh", "test_build_mate_followup",
         "test_scout_random_boosters", "test_new_copy", "test_post_batch_refresh",
         "test_material_training", "test_inheritance_bonus", "test_seed_bounds",
         "test_fresh_progress", "test_fresh_donor_chain", "test_seed_band_flow",
         "test_seed_band_replay", "test_seed_step_training", "test_seed_frontier",
         "test_seed_profiles", "test_seed_route_catalog", "test_seed_reserve",
         "test_seed_step_tasks", "test_seed_carrier", "test_custom_regression",
         "test_checked_donor_hud", "test_pending_reserve_hud", "test_seed_step_safety",
         "test_seed_recipe", "test_seed_custom", "test_seed_gap_cases",
         "test_seed_branch_ownership", "test_copy_authority", "test_assessment_facts",
         "test_route_claim_policy", "test_synthesis_boundaries", "test_birth_adjustment",
         "test_seed_retry", "test_cold_workshop", "test_seed_sibling_150",
         "test_task_ownership", "test_task_presentation",
         "test_seed_ranch_rescan.SeedRanchRescan.test_finished_field_slot_cannot_restart_from_a_matching_spare")


def digest(paths):
    h = hashlib.sha256()
    for path in sorted(paths, key=lambda p: p.name):
        h.update(path.name.encode("utf-8") + b"\0")
        h.update(hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def candidate():
    return digest((ROOT / "mods/SynthesisAssist/Scripts").glob("*.lua"))


def check_local():
    override = os.environ.get("DQM4_INCIDENT_REPORT")
    report = Path(override) if override else ROOT.parent / "work/synthesis-qa/latest.json"
    if not override and not report.parent.exists():
        print("Portable replay only. Private incident data unavailable.", flush=True)
        return
    evidence = json.loads(report.read_text(encoding="utf-8"))
    if evidence.get("candidate") != candidate() or evidence.get("passed") is not True:
        raise SystemExit("Rerun the latest incident on these scripts before QA.")
    gaps = json.loads((ROOT / "tests/seed_gap_cases.json").read_text(encoding="utf-8"))
    required = {prefix + key for key in gaps for prefix in ("base", "trio")}
    logs = {Path(name).stem for name in evidence["logs"]}
    if not required.issubset(logs.intersection(evidence.get("cases", []))):
        raise SystemExit("Replay each previous gap with innate and three explicit talents.")
    # A solved end state alone does not exercise the entry points, stock
    # reads, item refusals or a restored batch before its first birth.
    required_arrivals = {"both", "noGold", "empty", "refusal", "reverse", "paused", "noGoldat60"}
    def recorded(folder):
        return {Path(name).stem for name in evidence["logs"] if Path(name).parent.name == folder}

    if not {"control", "recovered", "added1", "added40", "added50", "added100"}.issubset(recorded("dispatch")):
        raise SystemExit("Replay the interrupted intermediate pair and its remaining batch through birth and recovery.")
    if not required_arrivals.issubset(recorded("bridge")) or "journal" not in logs:
        raise SystemExit("Replay the recruitment and pre-birth recovery scenarios on this candidate.")
    if not {"liveWarm", "contestedWarm", "currentWarm"}.issubset(recorded("claims")):
        raise SystemExit("Replay the training partner across the level cutoff with competing talent claims.")
    if not {"".join(order) for order in permutations("1234")}.issubset(recorded("permutations")):
        raise SystemExit("Recheck the four build slots in every order, including mixed selections and batch review.")
    if not required_arrivals.issubset(recorded("overlay")) or not {
        "noseed", "noseednobookseedfirst", "noGoldnoseednobook", "noGoldnobookpausebuy"
    }.issubset(recorded("shop")):
        raise SystemExit("Verify the field HUD and the return from buying missing training items.")
    for group in ("inputs", "logs"):
        files = [report.parent / name for name in evidence[group]]
        if not files or digest(files) != evidence[group + "_digest"]:
            raise SystemExit("Incident evidence changed. Repeat the offline replay.")
    print("Verified local incident replay for this candidate.", flush=True)


if __name__ == "__main__":
    check_local()
    sys.path.insert(0, str(ROOT / "tests"))
    suite = unittest.defaultTestLoader.loadTestsFromNames(CASES)
    result = unittest.TextTestRunner().run(suite)
    if not result.testsRun or result.skipped or not result.wasSuccessful():
        raise SystemExit("Latest incident regression failed or incomplete.")
