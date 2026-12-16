"""The saved build must match before any real favorite action is requested."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS
import test_build_enhancement


class BuildFavoriteTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            F=require('build_favorites')
            R=require('roster')
            B=require('batch')
            notes={}
            function log(line) notes[#notes+1]=line end
            db={species={A={rank='X'},D={rank='G'}},skills={a={},b={},c={}}}
            goal={species='A',skills={'a','b','c'}}
            function policy(builds,boost)
                local p={builds=builds or {goal},buildMaxPlus=boost~=false,minLevel=10,maxPlus=50,
                    protectTeam=true,protectFavorite=true}
                require('build_roster').setCaps(p,db)
                return p
            end
            requests={}
            function snapshot()
                local wire='ROSTER2\nM\ta1\t41\t0\t100\t25\t0\t0\t0\te29885\t1\t61:20\t62:0\t63:40\n'
                return wire..'M\ta2\t41\t0\t100\t0\t0\t0\t0\t\t1\t63:0\t62:0\t61:0\nS\t1\nI\ta1\t2\nI\ta2\t3\n'
            end
            package.loadlib=function(path,entry)
                assert(path:match('synthesis_roster%.dll$'))
                if entry=='roster_snapshot' then return snapshot end
                assert(entry=='roster_favorite_build')
                return function(request)
                    requests[#requests+1]=request
                    if failed then return nil,'bad proof' end
                    return true
                end
            end
            raw=assert(R.snapshot())
            a,b=table.unpack(raw.monsters)
        """)

    def test_full_active_build_starred_once_not_every_copy(self):
        self.vm.execute(r"""
            local p=policy()
            F.refresh(raw,p,db,log)
            assert(a.favorite and a.protected and not b.favorite)
            assert(requests[1]=='1\t2\t'..snapshot():match('(M[^\n]+\n)'))
            F.refresh(raw,p,db,log)
            assert(#requests==1)
            F.refresh(raw,policy({goal,goal}),db,log)
            assert(#requests==2 and b.favorite)
            F.refresh(raw,policy({}),db,log)
            assert(#requests==2 and a.favorite and b.favorite)
        """)

    def test_existing_favorite_meets_one_slot_without_starring_a_lower_id_twin(self):
        self.vm.execute(r"""
            b.favorite,b.protected=true,true
            F.refresh(raw,policy(),db,log)
            assert(#requests==0 and not a.favorite and b.favorite)
            F.refresh(raw,policy({goal,goal}),db,log)
            assert(#requests==1 and a.favorite and b.favorite)
        """)

    def test_cap_only_when_enabled_and_no_unverified_mutation(self):
        self.vm.execute(r"""
            a.plus=99
            b.skills[2].id='other'
            F.refresh(raw,policy(),db,log)
            assert(#requests==0)
            raw.nativeRoster=nil
            F.refresh(raw,policy(nil,false),db,log)
            assert(#requests==0)
            raw.nativeRoster=true
            failed=true
            F.refresh(raw,policy(nil,false),db,log)
            assert(#requests==1 and not a.favorite and not a.protected)
            failed=nil
            F.refresh(raw,policy(nil,false),db,log)
            assert(#requests==2 and a.favorite and not b.favorite)
            a.kind,a.favorite,a.plus='D',false,2
            local p=policy({{species='D',skills=goal.skills}})
            F.refresh(raw,p,db,log)
            assert(#requests==2)
            a.plus=3
            F.refresh(raw,p,db,log)
            assert(#requests==3 and a.favorite)
        """)

    def test_verified_birth_updates_only_its_batch_fingerprint(self):
        self.vm.execute(r"""
            local p=policy()
            local job={policy=p,lastBornId=a.id,expected={[a.id]=B.fingerprint(a),[b.id]='unrelated'}}
            require('parent_policy').bindBuilds(p,raw.monsters)
            F.newborn(raw,job,db,log)
            assert(#requests==0)
            job.pairSession=raw.pairSession
            a.unspent=2
            F.newborn(raw,job,db,log)
            assert(#requests==0)
            a.unspent=25
            F.newborn(raw,job,db,log)
            assert(#requests==1 and a.favorite and a.protected)
            assert(job.expected[a.id]==B.fingerprint(a) and job.expected[b.id]=='unrelated')
            F.newborn(raw,job,db,log)
            assert(#requests==1)
        """)

    def test_missing_proof_or_unknown_cap_never_stars(self):
        self.vm.execute(r"""
            local p=policy()
            a.pairIdentity=nil
            F.refresh(raw,p,db,log)
            assert(#requests==0)
            a.pairIdentity='2'
            p.buildCaps=nil
            F.refresh(raw,p,db,log)
            assert(#requests==0)
        """)

    def test_shipped_bridge(self):
        self.assertIn(b'roster_favorite_build\0', (SYNTH_SCRIPTS / 'synthesis_roster.dll').read_bytes())

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_native_checks_current_roster_unchanged_and_marks_only_one_byte(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "build_favorites.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "build_favorites.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)


class FavoriteBatchTests(unittest.TestCase):
    def test_favorite_between_duplicate_builds_keeps_f9_checks_live(self):
        test_build_enhancement.BuildEnhancementTests.setUp(self)
        self.vm.execute("""
            local p=policy({goalD,goalD})
            local sibling=mon('sibling','D','a','b','c')
            body.plus,sibling.plus=95,95
            local rows,s=scan({body,a,sibling,b},p.builds,p)
            assert(count(rows)==2)
            raw.nativeRoster,raw.pairSession=true,'1'
            for i,m in ipairs(raw.monsters) do m.pairIdentity=tostring(i+1) end
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            assert(B.advance(job,raw,'room',0,function() return true,nil,'new' end))
            local born=mon('new','D','b','a','c')
            born.pairIdentity='6'
            born.level,born.plus,born.favorite=1,100,false
            raw.monsters={born,lookup[rows[2].a],lookup[rows[2].b]}
            assert(B.advance(job,raw,'room',1,nil,false,'ranch'))
            assert(job.index==2 and job.lastBornId==born.id and job.policy.buildLocks.new)
            local calls=0
            require('roster').favoriteBuild=function(_,m)
                assert(m==born)
                calls=calls+1
                return true
            end
            require('build_favorites').newborn(raw,job,db,function() end)
            assert(calls==1 and born.favorite and B.recheck(job,raw))
            raw.monsters[2].level=31
            assert(not B.recheck(job,raw))
        """)
