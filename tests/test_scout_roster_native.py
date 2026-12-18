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
                    calls=(calls or 0)+1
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

    def test_one_callback_projects_two_level_watches_but_never_shares_mutable_state(self):
        self.vm.execute(r"""
            local tracking={a=true,b=false,c=true,["1,2"]=true}
            local idle={b={},c=true}
            local frame={watch=idle}
            expected="a,b,c"
            wire="SCOUT3\nM\ta\t61\t1\t1\t1\t0\nM\tb\t61\t44\t1\t0\t1\nM\tc\t25\t100\t0\t0\t0\nK\t61\nS\t3\n"
            local a=assert(roster.scoutSnapshot(tracking,frame))
            assert(a.pairSession=="3" and a.monsters[1].level==1 and not a.monsters[2].level)
            assert(a.monsters[3].level==100 and a.monsters[3].kind=="%")
            a.monsters[2].favorite=false
            a.registered.a=nil
            local b=assert(roster.scoutSnapshot(idle,frame))
            assert(calls==1 and b.registered.a and not b.monsters[1].level)
            assert(b.monsters[2].favorite and b.monsters[2].reserve and b.monsters[2].level==44)
            assert(b.monsters[3].level==100 and b.monsters[1].party)
            -- A watch added after the combined read needs another native read.
            expected="d"
            wire="SCOUT3\nM\td\t62\t12\t0\t0\t0\nS\t4\n"
            assert(roster.scoutSnapshot({d=true},frame).monsters[1].level==12 and calls==2)
            -- Only decoded names may survive to a new callback.
            wire="SCOUT3\nM\tb\t61\t45\t0\t1\t0\nK\t62\nS\t5\n"
            expected="b,c"
            local c=assert(roster.scoutSnapshot(idle,{watch=idle}))
            assert(calls==3 and c.pairSession=="5" and c.monsters[1].level==45)
            assert(not c.registered.a and c.registered.b and not c.monsters[1].favorite)
        """)

    def test_joint_read_retries_invalid_data_and_does_not_overflow_native_watch_limit(self):
        self.vm.execute(r"""
            local idle={b=true}
            local frame={watch=idle}
            expected="a,b"
            wire="SCOUT3\nM\ta\t61\t1\t0\t0\t0\nK\t00\nS\t3\n"
            assert(not roster.scoutSnapshot({a=true},frame))
            expected="b"
            wire="SCOUT3\nM\tb\t61\t2\t0\t0\t0\nS\t3\n"
            assert(roster.scoutSnapshot(idle,frame).monsters[1].level==2 and calls==2)
            local ids={}
            for i=1,8192 do ids[("f%x"):format(i)]=true end
            assert(roster.scoutSnapshot(idle,{watch=ids}).monsters[1].level==2 and calls==3)
        """)

    def test_coroutine_inventory_validates_again_before_publication(self):
        self.vm.execute(r"""
            local short,full={"SCOUT3"},{"ROSTER2"}
            for i=1,24 do
                short[#short+1]=("M\t%x\t61\t-\t0\t0\t0"):format(i)
                full[#full+1]=("M\t%x\t61\t30\t1\t2\t0\t0\t0\t0025ff\t3\t62:5"):format(i)
            end
            for i=1,64 do
                local entry=("K\t%02x"):format(i)
                short[#short+1]=entry
                full[#full+1]=entry
            end
            local small=table.concat(short,"\n").."\nS\t1\n"
            local original=table.concat(full,"\n").."\nS\t1\nI\t1\t2\nB\t1\tS\t6\t0\nE\t1\tnone\n"
            local payload=original
            local partial,complete,bindings=0,0,0
            package.loadlib=function(_,name)
                if name=="roster_scout_snapshot" then
                    return function(...) assert(select('#',...)==0); partial=partial+1;return small end
                end
                assert(name=="roster_snapshot")
                return function(mode) assert(mode=="accessories");complete=complete+1;return payload end
            end
            roster.bindCompleted(function(_,preview)
                assert(preview)
                bindings=bindings+1
                return true
            end)
            local co=coroutine.create(function()
                return roster.taskSnapshot(true,function() coroutine.yield("sliced") end)
            end)
            -- Full read, 24 individuals, 64 rows, fresh final roster proof.
            for i=1,4 do
                local ok,status=coroutine.resume(co)
                assert(ok and status=="sliced" and partial==1 and complete==1)
            end
            local ok,raw,proof=coroutine.resume(co)
            assert(ok and raw and proof==original and partial==2 and complete==1 and bindings==1)
            assert(raw.itemRoster and not raw.nativeRoster and raw.monsters[1].nickname==string.char(0,37,255))
            assert(raw.monsters[1].skills[1].id=='b' and raw.monsters[1].accessory==false)
            assert(roster.taskCurrent(proof) and complete==2 and bindings==1)
            for _,change in ipairs({{"62:5","62:6"},{"S\t1","S\t3"},{"I\t1\t2","I\t1\t7"},
                                    {"E\t1\tnone","E\t1\t12"},{"B\t1\tS","B\t1\tL"}}) do
                payload=original:gsub(change[1],change[2],1)
                assert(not roster.taskCurrent(proof))
            end
            payload=nil
            assert(not roster.taskCurrent(proof) and not roster.taskCurrent(nil))
            assert(bindings==1 and partial==2)
            -- The tail proof must be fresh even if the session changed while suspended.
            payload=original
            assert(not roster.taskSnapshot(true,function() small=small:gsub("S\t1","S\t3") end))
            assert(partial==4)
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
