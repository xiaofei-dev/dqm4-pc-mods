"""Replay a changing ranch with a long-lived planner and a cold planner at every edit."""
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_monster_builds


SCENARIO = (FIXTURES / "random_parity.lua").read_text(encoding="utf-8")


class RandomParityTests(unittest.TestCase):
    def test_live_preview_matches_reopening_the_same_ranch(self):
        run_cases("parity", self.scenario)

    @staticmethod
    def scenario(seed):
        base = test_monster_builds.MonsterBuildTests()
        try:
            base.setUp()
            base.vm.globals().scenarioSeed = seed
            return dict(base.vm.execute(SCENARIO, name="@random_parity.lua").items())
        finally:
            base.doCleanups()
