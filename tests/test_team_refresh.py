"""Regression checks for role-specific equipment in duplicate-species lineups."""
import unittest

import test_build_teams as fixture


class TeamRefreshTests(unittest.TestCase):
    def setUp(self):
        fixture.BuildTeamTests.setUp(self)

    def test_two_slots_keep_distinct_gear_without_saving_gear_on_the_build(self):
        self.vm.execute("""
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                for _,id in ipairs({'team-goldboss','team-goldrush'}) do
                    local slots=assert(teams.apply(id,db))
                    assert(#slots==2 and slots[1].species==slots[2].species)
                    local model=editor.model({},{monsters={}},db,{},slots)
                    local a,b=model.rows[1].sections[3],model.rows[2].sections[3]
                    assert(a.accessory and b.accessory and a.accessory.traits~=b.accessory.traits)
                    assert(not slots[1].accessory and not slots[2].accessory)
                    local first=a.accessory.traits
                    local again=editor.model({},{monsters={}},db,{},slots)
                    assert(again.rows[1].sections[3].accessory.traits==first)
                end
            end
        """)

    def test_one_monster_cannot_fill_both_slots(self):
        self.vm.execute("""
            local status=require('team_status')
            for _,id in ipairs({'team-goldboss','team-goldrush'}) do
                local b=assert(teams.apply(id,db))
                local pool={one={id="one",kind=b[1].species,skills={}}}
                local s=status.match({builds=b},pool,{},true)
                assert(s[1].uid=="one" and s[2].kind=="missing" and not s[2].uid)
                pool.two={id="two",kind=b[2].species,skills={}}
                s=status.match({builds=b},pool,{},true)
                assert(s[1].uid and s[2].uid and s[1].uid~=s[2].uid)
            end
        """)
