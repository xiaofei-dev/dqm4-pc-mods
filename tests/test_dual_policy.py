"""Exercise dual targets, archive round trips and native field callback boundaries."""
from pathlib import Path
import tempfile
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS
import test_build_peak
import test_completed_store
import test_scout_refresh


class DualPolicyTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)

    def test_missing_secondary_is_not_green_or_complete_even_with_max_stats(self):
        self.vm.execute("""
            goalD.secondary=5
            local p=goldPolicy()
            perfect()
            body.level=100
            for i=1,6 do body.baseStats[i]=9999 end
            local c=P.check(p,1,body)
            assert(c.score==10 and c.secondaryScore==6 and c.secondaryGoal==8 and c.secondaryMet==false)
            assert(c.known and c.breed and not c.strict and not c.met)
            assert(require('team_status').individual(body,goalD,db).kind=='training')
            body.parents={'D','P'}
            c=P.check(p,1,body)
            assert(c.secondaryMet and c.met and c.strict)
            assert(require('team_status').individual(body,goalD,db).kind=='full')
            body.parents={'D','Q'}
            goalD.secondary=nil
            assert(P.check(goldPolicy(),1,body).met)
        """)

    def test_body_and_partner_agree_on_final_family_and_keep_primary(self):
        self.vm.execute("""
            goalD.secondary=5
            local p=goldPolicy()
            body.parents={'D','Q'}
            nature.parents,mystery.parents={'P','Z'},{'P','Z'}
            local map=p.buildFamilies
            assert(P.predict(goalD,body,nature,map)==10 and P.predict(goalD,body,mystery,map)==10)
            assert(P.gain(p,1,body,nature,70))
            assert(not P.gain(p,1,body,mystery,70))
            local held,missing,ready=P.sources(goalD,body,map,{mystery,nature},p,1,db)
            assert(ready and #missing==0 and held[1]==nature)
            assert(P.partner(p,1,body,nature,mystery,nature.kind))
            assert(not P.partner(p,1,body,nature,mystery,mystery.kind))
            nature.parents={'P','D'}
            assert(not P.gain(p,1,body,nature,70))
        """)

    def test_no_founder_and_no_regression_for_a_dual_rebuild(self):
        self.vm.execute("""
            local p=goldPolicy()
            p.builds[1]={species='ピッキー',focus=2,secondary=3,size='S'}
            local m={id='01',kind='ピッキー',parents={},grandparents={},size='S',personality='普通',plus=3,level=100,skills={}}
            local c=P.check(p,1,m)
            assert(c.breed and not c.direct)
            goalD.secondary,goalD.rework=5,'0123456789abcdef'
            goalD.redo={[goalD.rework]=true}
            body.completed,body.completionToken=true,goalD.rework
            perfect()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            p=goldPolicy()
            c=P.check(p,1,body)
            assert(c.reworking and c.score==10 and c.secondaryMet)
            assert(not P.gain(p,1,body,matter,70))
        """)

    def test_last_cross_between_different_families_requires_rank_cap(self):
        self.vm.execute("""
            goalD.secondary=5
            local p=goldPolicy()
            p.minLevel=60
            body.parents,nature.parents={'D','Q'},{'P','Z'}
            body.plus,nature.plus,body.level,nature.level=54,20,60,60
            local x,y=P.partnerLevels(p,1,body,nature)
            assert(x==80 and y==80,tostring(x)..'/'..tostring(y))
            assert(not P.gain(p,1,body,nature,66) and P.gain(p,1,body,nature,70))
            local held,_,ready,_,levels=P.sources(goalD,body,p.buildFamilies,{nature},p,1,db)
            assert(ready and held[1]==nature and levels[1]==80 and levels[2]==80)
        """)

    def test_metal_slime_retains_the_logged_dragon_branch(self):
        self.vm.execute("""
            local d=require('build_dual')
            local s={species='メタルスライム',focus=2,secondary=5,size='S',skills={'mp'}}
            local m={kind=s.species,parents={'アンドレアル',s.species},
                grandparents={'ギガデーモン','アンドレアル','ジャミ',s.species}}
            local map=setmetatable({['アンドレアル']=2,['ギガデーモン']=6,['ジャミ']=4,undead=7,beast=4},{__index=P.families()})
            assert(P.score(2,m.parents,m.grandparents,map)==7 and d.score(s,m,map)==6)
            assert(d.target(s,map)==9 and not d.met(s,m,map))
            local mate={kind='beast',parents={'beast','undead'}}
            assert(P.predict(s,m,mate,map)==7 and d.predict(s,m,mate,map)==9)
            assert(P.complement(s,m,map)&(1<<4|1<<7)==(1<<4|1<<7))
            local z={species='ゾーマ',focus=2,secondary=1}
            assert(P.goalScore(z)==8 and d.target(z)==8)
        """)


class DualArchiveTests(unittest.TestCase):
    def setUp(self):
        test_completed_store.CompletedStoreTests.setUp(self)

    def test_archive_reopen_keeps_token_and_exact_build(self):
        self.vm.execute("""
            perfect()
            goalD.secondary=5
            body.parents={'D','P'}
            assert(F.refresh(raw,goldPolicy(),db,log,ledger))
            local token=assert(body.completionToken)
            local r=restart()[body.id]
            assert(r.build.secondary==5 and body.archivedBuild.secondary==5 and body.completionToken==token)
            assert(r.build.focus==6 and ledger:verified(body))
        """)


class DualSettingsTests(unittest.TestCase):
    def test_legacy_primary_only_custom_opt_out_and_persisted_cost(self):
        with tempfile.TemporaryDirectory() as tmp:
            vm=LuaRuntime()
            vm.globals().file=(Path(tmp)/'prefs').as_posix()
            vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
            vm.execute(r"""
                package.path=scripts..'/?.lua;'..package.path
                local s=require('synthesis_settings').open(file)
                local lines={'DQMSET1 1 50 150 1 1','2\t@settings.peak.3','1\t@settings.build.3.0.メタルスライム',
                    '1\t@settings.build.3.1.インテリ','1\t@settings.build.3.2.MPアップ３','1\t@settings.build.3.3.MPアップ４'}
                local data=table.concat(lines,'\n')..'\n'
                local hash=2166136261
                for i=1,#data do hash=((hash~data:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(file..'.1','wb'))
                assert(f:write(data..('%08x\n'):format(hash)));f:close()
                local saved=assert(s:read())
                local b=saved.builds[3]
                assert(b.secondary==5 and not b.rework)
                local db={species={[b.species]={rank='E'}},skills={}}
                for _,k in ipairs(b.skills) do db.skills[k]={} end
                b.secondary=2
                assert(not s:setBuilds(saved.builds,1,db))
                b.secondary=nil
                assert(s:setBuilds(saved.builds,1,db))
                saved=assert(s:read());b=saved.builds[3]
                assert(not b.secondary and not b.rework)
                b.secondary,b.rework,b.reworkBest=1,'0123456789abcdef',152
                b.redo={[b.rework]=true}
                local previous=require('synthesis_settings').open(file)
                previous.read=previous.readLegacy  -- pre-migration receipt
                assert(previous:setBuilds(saved.builds,saved.generation,db))
                saved=assert(s:read());b=saved.builds[3]
                assert(b.secondary==1 and b.fresh=="0123456789abcdef" and b.redo[b.fresh])
                assert(not b.rework and not b.reworkBest and s:readLegacy().builds[3].reworkBest==152)
                assert(not s:quota('@settings.secondary.3',1))
                b.fresh,b.redo=nil,nil
                assert(s:setBuilds(saved.builds,saved.generation,db))
                assert(not s:read().builds[3].reworkBest)
            """)


class NativeStateTests(unittest.TestCase):
    def setUp(self):
        test_scout_refresh.ScoutRefreshTests.setUp(self)

    def test_callback_owns_native_catalog_and_log_calls(self):
        self.vm.execute("""
            local catalog,logs=0,0
            local function mustBeMain()
                local _,main=coroutine.running()
                assert(main,'The game does not register Lua coroutine states')
            end
            package.loaded.catalog={speciesOnly=function()
                mustBeMain();catalog=catalog+1;return {species={m=true}}
            end}
            local feedback=require('native_feedback')
            print=function() mustBeMain();logs=logs+1 end
            package.loaded.scout_tasks.read=function(_,_,_,db,_,_,_,_,pulse,load)
                local t=db or load()
                assert(t.species.m)
                feedback.report('temporary missing roster','roster')
                pulse()
                return {search={raw={}}},{},'snapshot',stamp
            end
            begin();finish()
            assert(catalog==1 and logs==0 and shown==1 and errors==0)
            feedback.flush();feedback.flush()
            assert(logs==1)
        """)
