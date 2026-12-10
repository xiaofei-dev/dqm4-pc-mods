"""Check the shipped planner's species policy with full batches of independent pairs."""
from collections import Counter
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


def plan(offers, owned, priorities=None):
    vm = LuaRuntime()
    vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
    planner = vm.execute("package.path=scripts..'/?.lua;'..package.path; return (require('planner'))")
    roster, pairs = [], []
    for index, choices in enumerate(offers):
        a, b = 2 * index + 1, 2 * index + 2
        for parent in (a, b):
            roster.append(dict(id=parent, species="parent", level=10, plus=0,
                               protected=False, skills=["heal", "ward"]))
        children = [dict(species=name, name=name, rank=rank, slots=1,
                         skills=[dict(id="heal", upgradeable=False)]) for name, rank in choices]
        pairs.append(dict(a=a, b=b, children=children))
    snapshot = dict(roster=roster, pairs=pairs, ownedSpecies={name: True for name in owned})
    if priorities is not None:
        snapshot["priorities"] = priorities
    rows = planner.plan(vm.table_from(snapshot, recursive=True))
    return Counter(row.species for row in rows.values())


class OffspringDistributionTests(unittest.TestCase):
    def test_hundred_pairs_balance_the_total_after_discovering_one_new_species(self):
        options = [("common", 9), ("specialist", 8), ("rare", 5), ("other", 3), ("undiscovered", 1)]
        counts = plan([options] * 100, {"common", "specialist", "rare", "other"})
        self.assertEqual(counts, {name: 20 for name, _ in options})

    def test_flexible_pair_leaves_a_discovery_to_its_only_other_source(self):
        counts = plan([[("a", 9), ("b", 1)], [("a", 9)]], set())
        self.assertEqual(counts, {"a": 1, "b": 1})

    def test_rank_breaks_a_tie_after_catalog_and_distribution(self):
        counts = plan([[("high", 9), ("low", 1)]] * 3, {"high", "low"})
        self.assertEqual(counts, {"high": 2, "low": 1})

    def test_rank_first_allows_a_different_hundred_pair_distribution(self):
        options = [("catalogued", 9), ("new", 1)]
        order = ["rank", "discovery", "diversity", "talents"]
        self.assertEqual(plan([options] * 100, {"catalogued"}, order), {"catalogued": 100})
        order = ["discovery", "rank", "diversity", "talents"]
        self.assertEqual(plan([options] * 100, {"catalogued"}, order), {"catalogued": 99, "new": 1})
