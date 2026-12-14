"""Validate the lightweight field roster without a running game."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS


class ScoutRosterTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            print=function() end
            package.loadlib=function(_,symbol)
                assert(symbol=="roster_scout_snapshot")
                if missing then return nil,"missing old export" end
                return function(...)
                    assert(select('#',...)==(expected and 1 or 0) and (...)==expected)
                    return wire
                end
            end
            roster=require('roster')
        """)

    def test_exact_species_registration_and_distinct_instances(self):
        self.vm.execute(r"""
            local records={"SCOUT1","M\tf123456789abcdef\t6162"}
            for i=1,999 do records[#records+1]=("M\t%x\t61"):format(i) end
            wire=table.concat(records,"\n").."\nK\t61\nS\t1a\n"
            local field=assert(roster.scoutSnapshot())
            assert(#field.monsters==1000 and field.pairSession=="1a")
            assert(field.registered.a and not field.registered.ab)
            assert(field.monsters[1].id=="f123456789abcdef" and field.monsters[1].kind=="ab")
            assert(field.monsters[1].party==nil and field.monsters[1].reserve==nil and field.monsters[1].favorite==nil)
            assert(field.monsters[1000].id=="3e7" and field.monsters[1000].kind=="a")
            assert(not field.nativeRoster and not field.monsters[1].skills)
            wire="SCOUT1\nM\t1\t61\nS\t1b\n"
            local changed=assert(roster.scoutSnapshot())
            assert(changed.pairSession=="1b" and #changed.monsters==1 and not changed.registered.a)
        """)

    def test_uid_bound_levels_are_optional_and_legacy_rows_have_no_level(self):
        self.vm.execute(r"""
            local watch={f123456789abcdef=true,["1"]=true,["2"]=true,["3"]=false,["4,5"]=true}
            expected="1,2,f123456789abcdef"
            wire="SCOUT2\nM\tf123456789abcdef\t61\t100\nM\t1\t61\t1\nM\t2\t62\t-\nM\t3\t61\t-\nK\t61\nS\t1\n"
            local field=assert(roster.scoutSnapshot(watch))
            assert(field.monsters[1].level==100 and field.monsters[2].level==1)
            assert(field.monsters[1].party==nil and field.monsters[1].reserve==nil and field.monsters[1].favorite==nil)
            assert(not field.monsters[3].level and not field.monsters[4].level and field.registered.a)
            for _,value in ipairs({"","0","01","101","1.2","+5","1e1","1\t2"}) do
                wire="SCOUT2\nM\t1\t61\t"..value.."\nS\t1\n"
                assert(not roster.scoutSnapshot(watch))
            end
            wire="SCOUT1\nM\t1\t61\nS\t1\n"
            assert(not assert(roster.scoutSnapshot(watch)).monsters[1].level)
            expected=nil
            assert(roster.scoutSnapshot({}))
        """)

    def test_scout3_team_and_favorite_follow_uid_without_changing_session(self):
        self.vm.execute(r"""
            local function read(flags,watch)
                expected=watch and "2" or nil
                wire="SCOUT3\nM\t1\t61\t-\t"..flags.."\nM\t2\t61\t"..(watch and "53" or "-").."\t1\t0\t1\nK\t61\nS\tff\n"
                local field=assert(roster.scoutSnapshot(watch))
                assert(#field.monsters==2 and field.pairSession=="ff" and field.registered.a)
                local a,b=table.unpack(field.monsters)
                assert(a.id=="1" and a.kind==b.kind and b.id=="2")
                assert(a.level==nil and b.level==(watch and 53 or nil))
                assert(b.favorite==true and b.party==false and b.reserve==true)
                return a
            end
            local a=read("0\t0\t0")
            assert(a.party==false and a.reserve==false and a.favorite==false)
            a=read("1\t1\t0",{["2"]=true})
            assert(a.party==true and a.reserve==false and a.favorite==true)
            a=read("0\t0\t1")
            assert(a.party==false and a.reserve==true and a.favorite==false)
            a=read("1\t0\t0")
            assert(a.party==false and a.reserve==false and a.favorite==true)
        """)

    def test_scout3_rejects_ambiguous_or_incomplete_flags(self):
        self.vm.execute(r"""
            for _,flags in ipairs({"1\t1\t1","0\t1\t1","0\t0","2\t0\t0","0\t2\t0","0\t0\t2",
                                   "0\t0\t-","0\t00\t0","0\tfalse\t1","0\t0\t1\t0"}) do
                wire="SCOUT3\nM\t1\t61\t-\t0\t0\t0\nM\t2\t61\t-\t"..flags.."\nS\t1\n"
                assert(not roster.scoutSnapshot())
            end
        """)

    def test_missing_export_or_incomplete_read_never_runs_full_scan(self):
        self.vm.execute(r"""
            missing=true
            local result,err=roster.scoutSnapshot()
            assert(result==nil and err)
            missing=false
            assert(not roster.scoutSnapshot())
            local valid="SCOUT1\nM\t1\t61\nS\t1\n"
            for _,s in ipairs({
                "", valid:sub(1,-2), "ROSTER2\nM\t1\t61\nS\t1\n", "SCOUT1\nK\t61\nS\t1\n",
                "SCOUT1\nM\t1\t61\n", "SCOUT1\nM\t1\t61\nS\t0\n", valid.."\n"
            }) do
                wire=s
                assert(not roster.scoutSnapshot())
            end
            for _,s in ipairs({"", "M\t0\t61","M\t1\t61", "M\t2\t6", "M\t2\t00", "K\t61\nK\t61",
                               "M\tffffffffffffffff1\t61", "S\t2", "M\t2\t61\t3"}) do
                wire="SCOUT1\nM\t1\t61\n"..s.."\nS\t1\n"
                assert(not roster.scoutSnapshot())
            end
            wire=valid
            assert(roster.scoutSnapshot())
        """)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_field_reader_shares_full_session_and_preserves_cached_proofs(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "scout_roster.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "scout_roster.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
