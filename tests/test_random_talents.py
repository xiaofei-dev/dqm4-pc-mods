"""Cross-check random talent budgets and F6 results against independent counts."""
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_shared_skill_floor

SCENARIO = (FIXTURES / "random_talents.lua").read_text(encoding="utf-8")


class RandomTalentTests(unittest.TestCase):
    def test_reused_member_rebinds_talents_and_points(self):
        base = test_shared_skill_floor.SharedSkillFloorTests()
        self.addCleanup(base.doCleanups)
        base.setUp()
        base.vm.execute("""
            local _,idx=rules(1)
            local a,b=mon('a','m1'),mon('b','extra')
            local old=assert(idx:options(a,b))
            assert(idx:options(a,b)==old)
            a.skills[1].id='m3'
            local changed=assert(idx:plan(a,b,{'m3'}))
            assert(changed.projected.m3==0 and not changed.projected.m1)
            a.unspent=8
            assert(idx:plan(a,b,{'m3'}).projected.m3==4)
            a.skills[1].points=50
            assert(idx:plan(a,b,{'m3'}).projected.m3==29)
            a.skills[1].points=201
            assert(not idx:options(a,b))
            a.unspent,a.skills[1].id,a.skills[1].points=0,'m1',0
            assert(idx:options(a,b)==old)
        """)

    def test_floors_and_rescans(self):
        run_cases("talents", self.scenario)

    @staticmethod
    def scenario(seed):
        base = test_shared_skill_floor.SharedSkillFloorTests()
        try:
            base.setUp()
            base.vm.globals().scenarioSeed = seed
            base.vm.execute(SCENARIO)
            return dict(base.vm.globals().qaCounts.items())
        finally:
            base.doCleanups()
