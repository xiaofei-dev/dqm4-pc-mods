"""Integration checks for the optional +100 parent protection."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class MaxPlusProtectionTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().stem = (Path(tmp.name) / 'synth').as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            settings=require('synthesis_settings')
            search=require('pair_search')
            safety=require('parent_policy')
            batch=require('batch')
            function parent(id,plus)
                return {id=id,kind='p',nickname='',level=100,plus=plus,unspent=0,
                        protected=false,skills={{id='T',points=0}}}
            end
            a,b=parent('a',100),parent('b',0)
            raw={monsters={a,b},registered={p=true},saveKey='slot1'}
            row={a='a',b='b',species='q',rank=9,skills={'T'},skillPoints={0}}
            db={species={p={name='P',rank='X',innate='T'},q={name='Q',rank='X',innate='T'}},
                skills={T={name='T'}},maxPoints={T=100},evolutions={},recipeGroups={}}
            allow={maxPlus=100,protectMaxPlus=false}
        """)

    def test_fresh_and_legacy_preferences_are_safe_then_remember_opt_out(self):
        self.vm.execute(r"""
            local store=settings.open(stem)
            assert(store:read().protectMaxPlus==true)
            local body='DQMSET1 1 100 150 1 1\n3\tlegacy-tree\n20\t@settings.levelAbove10\n'
            local n=2166136261
            for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
            local f=assert(io.open(stem..'.1','wb'))
            assert(f:write(body..('%08x\n'):format(n))); f:close()
            local old=assert(store:read())
            assert(old.protectMaxPlus and old.minLevel==30 and old.maxPointGap==150)
            assert(old.maxPlus==99 and safety.effectiveMax(old)==99)
            old.allowMaxPlus=true
            assert(store:filters(old))
            assert(store:quota('another-tree',2))
            local saved=assert(settings.open(stem):read())
            assert(saved.protectMaxPlus==false and saved.protectFavorite and saved.protectTeam)
            assert(saved.overrides['legacy-tree']==3 and saved.overrides['another-tree']==2)
            assert(saved.overrides['@settings.allowMaxPlus']==nil)
            local policy=settings.policy(saved,db,{})
            assert(policy.protectMaxPlus==false and safety.effectiveMax(policy)==100)
            saved.maxPlus,saved.allowMaxPlus=99,false
            assert(store:filters(saved))
            local back=assert(settings.open(stem):read())
            assert(back.protectMaxPlus and back.maxPlus==99 and safety.effectiveMax(back)==99)
            assert(not store:quota('@settings.allowMaxPlus',1))
            back.protectMaxPlus=0
            assert(not store:filters(back) and not safety.copy(back))
            assert(settings.open(stem):read().protectMaxPlus)
        """)

    def test_old_slider_and_protection_combinations_preserve_eligible_parents(self):
        self.vm.execute(r"""
            for _,cap in ipairs({0,50,98,99,100}) do
                for _,marker in ipairs({false,true}) do
                    local path=stem..'-'..cap..'-'..tostring(marker)
                    local body=('DQMSET1 1 %d 150 1 1\n'):format(cap)
                    if marker then body=body..'1\t@settings.allowMaxPlus\n' end
                    local hash=2166136261
                    for i=1,#body do hash=((hash~body:byte(i))*16777619)&0xffffffff end
                    local f=assert(io.open(path..'.1','wb'))
                    assert(f:write(body..('%08x\n'):format(hash))); f:close()
                    local store=settings.open(path)
                    local effective=marker and cap or math.min(cap,99)
                    for _,saved in ipairs({assert(store:read()),assert(store:quota('preserved',2)),assert(settings.open(path):read())}) do
                        assert(saved.maxPlus==effective and saved.protectMaxPlus==(effective<100))
                        assert(safety.effectiveMax(settings.policy(saved,db,{}))==effective)
                    end
                end
            end
        """)

    def test_lowering_cap_clears_permission_through_save_search_and_resume(self):
        self.vm.execute("""
            local store=settings.open(stem)
            local job=assert(batch.prepare({row},raw,'room',allow))
            assert(batch.confirm(job,raw,'room'))
            local journal=require('resume_journal').open(stem..'-job')
            assert(journal:begin(job,raw))
            local input={protectFavorite=true,protectTeam=true,maxPointGap=50}
            for _,step in ipairs({{99,false,99},{99,true,100},{98,true,98},{99,false,99},{99,true,100},{0,false,0}}) do
                input.maxPlus,input.allowMaxPlus=step[1],step[2]
                local saved=assert(store:filters(input))
                local reopened=assert(settings.open(stem):read())
                assert(saved.maxPlus==step[3] and reopened.maxPlus==step[3])
                assert(reopened.protectMaxPlus==(step[3]<100))
                local p=settings.policy(reopened,db,{})
                assert(#search.prepare(raw,p).eligible==(step[3]==100 and 2 or 1))
                assert(#assert(journal:inspect(raw,p)).pairs==(step[3]==100 and 1 or 0))
            end
            input.maxPlus=100
            assert(not store:filters(input))
            input.maxPlus,input.allowMaxPlus=99,1
            assert(not store:filters(input))
            assert(store:read().maxPlus==0)
        """)

    def test_opt_out_reaches_real_planner_subset_and_batch(self):
        self.vm.execute("""
            local index=assert(require('upgrade_plan').new(db))
            local filter=assert(search.prepare(raw,allow))
            assert(#filter.eligible==2 and filter.policy.protectMaxPlus==false)
            local calls=0
            local function choices(x,y)
                assert(x=='a' and y=='b')
                calls=calls+1
                return {'q'}
            end
            local function skills() return {slots=1,skills={{id='T',points=0}}} end
            local s=assert(search.begin(raw,db,index,choices,skills,nil,filter))
            local done,rows
            repeat done,rows=search.step(s,32,0.1); assert(done~=nil,rows) until done
            assert(calls==1 and #rows==1 and rows[1].a=='a' and rows[1].species=='q')
            local chosen=assert(search.subset(s,rows))
            assert(#chosen==1)
            local job=assert(batch.prepare(chosen,raw,'room',filter.policy))
            assert(batch.confirm(job,raw,'room') and batch.recheck(job,raw))
            assert(job.policy.protectMaxPlus==false)
            assert(not batch.prepare(chosen,raw,'room',{maxPlus=100,protectMaxPlus=true}))
            assert(not batch.prepare(chosen,raw,'room',{maxPlus=99,protectMaxPlus=false}))
        """)

    def test_max_plus_opt_out_never_overrides_other_filters_or_reserves(self):
        self.vm.execute("""
            for _,p in ipairs({{maxPlus=100},{maxPlus=100,protectMaxPlus=true},
                                {maxPlus=99,protectMaxPlus=false},{maxPlus=28,protectMaxPlus=false}}) do
                assert(#search.prepare(raw,p).eligible==1 and not batch.prepare({row},raw,'room',p))
            end
            for _,flag in ipairs({'favorite','party','reserve'}) do
                a[flag],a.protected=true,true
                assert(#search.prepare(raw,allow).eligible==1 and not batch.prepare({row},raw,'room',allow))
                a[flag],a.protected=nil,false
            end
            local quota={maxPlus=100,protectMaxPlus=false,thresholds={T=1}}
            assert(batch.prepare({row},raw,'room',quota))
            quota.thresholds.T=2
            assert(#search.prepare(raw,quota).eligible==2 and not batch.prepare({row},raw,'room',quota))
            assert(batch.prepare({row},raw,'room',{maxPlus=100,protectMaxPlus=false,keptSpecies={p=true,q=true}}))
            a.plus=99
            assert(#search.prepare(raw,{maxPlus=99,protectMaxPlus=true}).eligible==2)
        """)

    def test_resuming_rechecks_the_current_toggle(self):
        self.vm.execute("""
            local journal=require('resume_journal')
            local job=assert(batch.prepare({row},raw,'room',allow))
            assert(batch.confirm(job,raw,'room'))
            assert(journal.open(stem):begin(job,raw))
            local function count(p) return #assert(journal.open(stem):inspect(raw,p)).pairs end
            assert(count(allow)==1)
            assert(count({maxPlus=100,protectMaxPlus=true})==0)
            assert(count({maxPlus=99,protectMaxPlus=false})==0)
            assert(count(allow)==1)
        """)

    def test_native_confirmation_gets_the_effective_limit(self):
        self.vm.execute(r"""
            package.loaded.room_view={stageForRoot=function() return 'final_confirm' end}
            local root={GetFullName=function() return 'Fixture' end}
            local cap
            package.loadlib=function(_,symbol)
                assert(symbol=='mating_confirm')
                return function(wire)
                    cap=tonumber(wire:match('^Fixture\n@(%d+):'))
                    return 'submitted'
                end
            end
            local controller=require('mating_controller')
            for _,case in ipairs({{100,true,99},{100,false,100},{99,false,99},{28,false,28}}) do
                row.policy=assert(safety.copy({maxPlus=case[1],protectMaxPlus=case[2]}))
                assert(controller.confirm(root,row) and cap==case[3])
            end
        """)
