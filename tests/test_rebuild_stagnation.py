"""Replay native rounding at the boundary between two rebuild generations."""
import unittest

import test_auto_rebuild


class RebuildStagnation(unittest.TestCase):
    def setUp(self):
        test_auto_rebuild.RepeatedProgress.setUp(self)
        self.vm.execute("""
            G,I,RW=require('build_growth'),require('build_inheritance'),require('build_rework')
            store=assert(require('completed_store').open(root))
            assert(store:bind({monsters={body,matter},saveKey='replay'}))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            local goal=p.builds[1]
            goal.rework,goal.redo=body.completionToken,{[body.completionToken]=true}
            settings=require('synthesis_settings')
            prefs=settings.open(root..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            saved=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            p.reworkItems={{nature=false,size=false,observed=true}}
            body.baseStats={174,678,531,1293,1038,1362}
            -- Defence starts at (1293 + 183) // 4 + 41 = 410, six
            -- short of the 416 threshold. A one-point miss costs a seed.
            matter.baseStats={644,274,252,183,319,476}
            function breed(delta)
                local job=plan()
                job.pairSession,raw.pairSession='live','live'
                local row=job.rows[1]
                assert(row.reworkProgress.before==3 and row.reworkProgress.after==2)
                assert(cond.intermediate(p,1,body,matter))
                local child=known(mon('ab','D','a','b','c'),{'D','Q'},{'D','Q','P','Z'})
                child.plus,child.level=70,1
                for i,r in ipairs(I.project(p.builds[1],body,matter,p,1).rows) do
                    child.baseStats[i]=r.now
                end
                child.baseStats[4]=child.baseStats[4]+delta
                child.skills={}
                for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
                assert(B.advance(job,raw,'room',0,function()return true,nil,'ab' end))
                result={nativeRoster=true,pairSession='live',saveKey='replay',monsters={child}}
                assert(B.advance(job,result,'room',1,function()error('duplicate submit')end))
                assert(RW.transfer(result,job,store,prefs,saved,db))
                prefs=settings.open(root..'prefs')
                p.builds=prefs:readLegacy().builds
                local live=G.current(child,p,1)
                for i,r in ipairs(live.rows) do child.baseStats[i]=r.predicted end
                child.level=100
                store=assert(require('completed_store').open(root))
                assert(store:bind(result))
                body=child
                body.favorite=true
                matter.id='another'
                b=p.builds[1]
                assert(b.rework==body.completionToken and b.reworkChild and body.completed)
            end
        """)

    def test_equal_failed_forecast_blocked_but_better_or_final_allowed(self):
        self.vm.execute("""
            breed(-1)
            assert(b.reworkBest==3 and b.reworkMiss==2)
            assert(not store.records[body.id].build.reworkMiss)
            assert(I.cost(b,body,matter,p,1)==2)
            assert(cond.assess(p,1,body,matter).condition.blocked)
            assert(not cond.progress(p,1,body,matter))
            local rows=scan({body,matter},p.builds,p)
            assert(count(rows)==0)
            p.buildSeedMode='best'
            assert(cond.intermediate(p,1,body,matter) and cond.assess(p,1,body,matter).condition.blocked)
            p.buildSeedMode='ignore'
            assert(not cond.intermediate(p,1,body,matter))
            p.buildSeedMode='strict'
            local better,final=false,false
            for v=183,236 do
                matter.baseStats[4]=v
                local cost=I.cost(b,body,matter,p,1)
                if cost==1 then
                    local step=assert(cond.progress(p,1,body,matter))
                    assert(step.before==3 and step.after==1)
                    better=true
                elseif cost==0 then
                    assert(not cond.intermediate(p,1,body,matter) and not cond.assess(p,1,body,matter))
                    final=true
                end
            end
            assert(better and final)
        """)

    def test_migration_drops_history_without_unlocking_the_child(self):
        self.vm.execute("""
            breed(-1)
            assert(b.reworkMiss and b.reworkBest and b.reworkChild)
            local migrated=prefs:read().builds[1]
            assert(not migrated.rework and not migrated.reworkChild)
            assert(not migrated.reworkBest and not migrated.reworkMiss)
            assert(migrated.fresh==body.completionToken and migrated.redo[body.completionToken])
            assert(body.completed and body.favorite and store:verified(body))
        """)

    def test_forecast_realized_does_not_create_a_miss(self):
        self.vm.execute("""
            breed(0)
            assert(b.reworkBest==2 and not b.reworkMiss)
            assert(cond.assess(p,1,body,matter).condition.blocked)
        """)
