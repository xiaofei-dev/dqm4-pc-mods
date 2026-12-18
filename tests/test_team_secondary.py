"""Check curated lineage priorities from the reviewed input to the usable presets."""
from copy import deepcopy
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import synthesis_teams as compiler
sys.path.pop(0)


class TeamSecondaryTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            teams=require("team_catalog")
            peak=require("build_peak")
            dual=require("build_dual")
            limits=require("build_limits")
        """)

    def test_reviewed_targets_are_on_one_pedigree_per_slot(self):
        doc = (ROOT / "docs/secondary-lineage.md").read_text("utf8")
        rows = re.findall(r"^\| \[.*?\]\((https?://[^)]+)\) \(`([a-z]+)`\) \| ([^|]+) \|", doc, re.M)
        reviewed = {key: (url, targets) for url, key, targets in rows}
        self.assertEqual(len(rows), len(reviewed))
        source = compiler.read(compiler.DEFAULT_CONFIG)
        self.assertEqual(set(reviewed), {team["id"] for team in source["teams"]})
        calc = self.lua.eval("""
            function(b)
                local t=assert(limits.dual(b))
                local family={}
                for _,s in pairs(require("species_recipes").species) do
                    family[peak.family(nil,s[1])]=s[1]
                end
                local child={parents={t.a,t.b},
                    grandparents={family[t.left[1]],family[t.left[2]],family[t.right[1]],family[t.right[2]]}}
                local primary=peak.score(b.focus,child.parents,child.grandparents)
                assert(primary==peak.goalScore(b))
                local secondary=dual.score(b,child)
                assert(secondary==dual.target(b) and dual.met(b,child))
                return {primary,secondary}
            end
        """)
        catalog = self.lua.globals().teams
        names = self.lua.eval('require("local_names_en").species')
        for team in source["teams"]:
            key = team["id"]
            url, targets = reviewed[key]
            self.assertEqual(url, team["guide"])
            actual = []
            for slot, member in enumerate(team["members"], 1):
                spec = catalog[key].members[slot]
                self.assertEqual(spec.focus, compiler.FOCUS.index(member["focus"]) + 1)
                self.assertEqual(spec.secondary, compiler.FOCUS.index(member["secondary"]) + 1)
                scores = calc(spec)
                name = names[member["species"]]
                self.assertTrue(name, member["species"])
                actual.append(f'#{slot} **{name}** ({member["size"]}) '
                              f'{member["focus"].upper()}{scores[1]} / {member["secondary"].upper()}{scores[2]}')
            self.assertEqual("<br>".join(actual), targets, key)

    def test_import_rejects_incomplete_unknown_duplicate_and_opposing_priorities(self):
        doc = compiler.read(compiler.DEFAULT_CONFIG)
        for bad in (None, 1, "luck", "mp", "wis"):
            team = deepcopy(next(t for t in doc["teams"] if t["id"] == "daily"))
            member = team["members"][0]
            self.assertEqual(member["focus"], "mp")
            if bad is None:
                del member["secondary"]
            else:
                member["secondary"] = bad
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "secondary"):
                compiler.validate({"version": 1, "teams": [team]})

    def test_favorite_whole_team_and_single_drop_preserve_secondary_with_native_ids(self):
        with TemporaryDirectory() as directory:
            self.lua.globals().path = (Path(directory) / "teams").as_posix()
            self.lua.execute("""
                local fav=require('team_favorites')
                local browser=require('build_teams')
                local db={species={},skills={}}
                for _,team in ipairs(teams) do
                    for _,spec in ipairs(team.members) do
                        db.species["native-"..spec.species]={rank="A",catalogId=spec.species}
                        for _,key in ipairs(spec.skills) do db.skills[key]={} end
                    end
                end
                assert(fav.toggle(path,"team-daily")["team-daily"])
                local builds=browser.apply("team-daily",db)
                for _,team in ipairs(teams) do
                    local id="team-"..team.id
                    local items=assert(browser.apply(id,db))
                    for i,spec in ipairs(team.members) do
                        local which={team=id,slot=4,member=i}
                        local result,copy=browser.member({},which,builds,db)
                        assert(result=="save" and copy[4].species=="native-"..spec.species)
                        assert(copy[4].secondary==spec.secondary and items[i].secondary==spec.secondary)
                        for j=1,3 do assert(copy[j].secondary==builds[j].secondary) end
                        copy[4].secondary=nil
                        assert(spec.secondary and items[i].secondary==spec.secondary)
                    end
                end
                assert(fav.read(path)["team-daily"] and not fav.read(path)["team-twincast"])
            """)

    def test_distinguish_same_primary_score_and_different_combat_roles(self):
        self.lua.execute("""
            local function check(b,parents,grands,expected,met)
                local m={parents=parents,grandparents=grands}
                assert(peak.score(b.focus,parents,grands)==peak.goalScore(b))
                assert(dual.score(b,m)==expected and dual.met(b,m)==met)
            end
            local function family(name)
                for _,s in pairs(require("species_recipes").species) do
                    if s[2]==name then return s[1] end
                end
                error(name)
            end
            local dragon,demon,beast=family("dragon"),family("demon"),family("beast")
            local attack=teams.rush.members[1]
            local grands={attack.species,dragon,demon,family("material")}
            check(attack,{attack.species,demon},grands,6,false)
            check(attack,{attack.species,dragon},grands,8,true)
            assert(teams.fast.members[1].focus==5 and teams.fast.members[1].secondary==1)
            local daily=teams.daily.members[3]
            local passive=teams.twincast.members[3]
            local slime=daily.species
            -- A Dragon and a slime can hit the MP goal and miss the Agility target.
            check(daily,{dragon,slime},{demon,dragon,beast,slime},6,false)
            local quartet={slime,dragon,beast,family("undead")}
            check(daily,{slime,beast},quartet,9,true)
            check(passive,{slime,beast},quartet,7,false)
            check(passive,{slime,dragon},quartet,9,true)
            assert(teams.sustain.members[3].secondary==daily.secondary)
        """)


if __name__ == "__main__":
    unittest.main()
