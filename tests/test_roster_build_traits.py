"""Game-thread roster extension, including old DLL and partial ancestry."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS


class RosterBuildTraitsTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            print=function() end
            local base="ROSTER2\nM\t9\t78\t0\t0\t0\t0\t0\t0\t\t10\nS\t1\nI\t9\t2\n"
            local wire
            package.loadlib=function(_,symbol)
                assert(symbol=="roster_snapshot")
                return function(option) assert(option=="accessories") return wire end
            end
            local roster=require("roster")
            function read(suffix)
                wire=base..suffix
                local raw=roster.snapshot()
                return raw and raw.monsters[1]
            end
        """)

    def test_missing_founder_and_unavailable_are_distinct(self):
        self.vm.execute(r"""
            local old=assert(read(""))
            assert(old.pairIdentity=="2" and not old.buildIdentity and not old.baseStats)
            assert(not old.parents and not old.grandparents and not old.size and not old.personality)
            local wild=assert(read("B\t9\tS\t0\t0\n"))
            assert(wild.size=="S" and wild.personality=="普通")
            assert(not next(wild.parents) and not next(wild.grandparents))
            local failed=assert(read("B\t9\tL\t-\t-\n"))
            assert(not failed.parents and not failed.grandparents and not failed.personality and failed.size=="L")
        """)

    def test_unmodified_base_values_are_optional_uid_bound_and_complete(self):
        self.vm.execute(r"""
            local row="V\t9\t312\t410\t277\t235\t529\t1362\n"
            local m=assert(read(row.."B\t9\tS\t6\t0\n"))
            assert(table.concat(m.baseStats,",")=="312,410,277,235,529,1362")
            assert(m.personality=="冷静" and m.size=="S")
            assert(not read(row..row) and not read(row:gsub("V\t9", "V\t8")))
            for _,bad in ipairs({"", "0", "-4", "9.8", "10000", "1\t2"}) do
                assert(not read(row:gsub("1362",bad)))
            end
        """)

    def test_real_keys_and_sparse_pedigree(self):
        self.vm.execute(r"""
            local m=assert(read("B\t9\tS\t6\t6\te382b9e383a9e382a4e383a0\t62\t\t64\t65\t\n"))
            assert(m.parents[1]=="スライム" and m.parents[2]=="b")
            assert(m.personality=="冷静" and m.buildIdentity and m.size=="S")
            assert(not m.grandparents[1] and m.grandparents[2]=="d")
            assert(m.grandparents[3]=="e" and not m.grandparents[4])
            assert(read("B\t9\tL\t12\t0\n").personality=="高飛車")
        """)

    def test_equipment_is_optional_per_individual_and_uses_native_trait_ids(self):
        self.vm.execute(r"""
            assert(read("").accessory==nil)
            assert(read("E\t9\tnone\n").accessory==false)
            local base=read("E\t9\t0\n").accessory
            assert(base.id==0 and base.crown==false and base.plus==0 and #base.traits==0)
            local one=read("E\t9\t13\t37\n").accessory
            assert(one.crown=="magic" and one.plus==1 and one.traits[1]==203)
            local two=read("E\t9\t13\t38\t7\n").accessory
            assert(two.id==13 and two.crown=="magic" and two.plus==2)
            assert(two.traits[1]==225 and two.traits[2]==121)
            assert(read("E\t9\t13\t38\t120\n").accessory.traits==false)
            for _,bad in ipairs({"8\t13","9\t13\t37\t37","9\tnone\t37","9\t66","9\t-1",
                "9\t13\t7\t121","9\t13\t38\t7\t37","9\t13\t1.0","9\tnone\nE\t9\t13"}) do
                assert(not read("E\t"..bad.."\n"))
            end
        """)

    def test_gold_run_traits_use_native_equipment_numbers(self):
        self.vm.execute(r"""
            local rec=require("team_accessories")
            local check=require("team_equipment").check
            local function gear(a,b)
                return assert(read("E\t9\t14\t"..a.."\t"..b.."\n"))
            end
            local killer,heal=gear(41,46),gear(46,53)
            assert(check(killer,rec.get("goldboss",1)) and not check(killer,rec.get("goldboss",2)))
            assert(check(heal,rec.get("goldboss",2)) and not check(heal,rec.get("goldboss",1)))
            assert(gear(78,41).accessory.traits[1]==245)
            assert(gear(77,41).accessory.traits==false)
        """)

    def test_equipment_mappings_cover_every_recommendation(self):
        self.vm.execute(r"""
            local crowns,traits={},{}
            for i=0,65 do
                local g=read("E\t9\t"..i.."\n").accessory
                if g.crown then crowns[g.crown]=i end
            end
            for i=0,120 do
                local g=read("E\t9\t13\t"..i.."\n").accessory
                if g.traits then traits[g.traits[1]]=i end
            end
            local teams=require("team_catalog")
            assert(#teams>0)
            local recommendations=require("team_accessories")
            local check=require("team_equipment").check
            for _,lang in ipairs({"en","fr","it","de","es","zh-Hans","zh-Hant","ja","ko"}) do
                require("synth_locale").set(lang)
                for _,team in ipairs(teams) do
                    for slot,m in ipairs(team.members) do
                        local crown=assert(crowns[m.crown],m.crown)
                        local a,b=assert(traits[m.traits[1]]),assert(traits[m.traits[2]])
                        local target=assert(recommendations.get(team.id,slot))
                        local wire="E\t9\t"..crown.."\t"..b
                        assert(check(read(wire.."\t"..a.."\n"),target))
                        assert(not check(read(wire.."\n"),target))
                    end
                end
            end
        """)

    def test_rejects_malformed_extension_rows(self):
        self.vm.execute(r"""
            for _,row in ipairs({"9\tS\t6\t6\t61","2\tL\t1\t0","9\tL\t13\t0",
                "9\tX\t1\t0","9\tS\t1\t6\t00\t\t\t\t\t","9\tS\t1\t6\tff\t\t\t\t\t",
                "9\tS\t1\t0\nB\t9\tS\t1\t0"}) do
                assert(not read("B\t"..row.."\n"))
            end
        """)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_read_only_native_reader(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "roster_build_traits.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "roster_build_traits.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
