"""Task changes are measured before display limits, separate from UI visibility."""
import unittest

import test_scout_tracker


class TaskDiagnostics(unittest.TestCase):
    def setUp(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute(r"""
            diagnostics=require('decision_log')
            events={}
            diagnostics.bind(function(s)
                local fields={}
                for key,value in s:gmatch('(%w[%w_]*)=([^\t]*)') do fields[key]=value end
                if fields.event=='task' then events[#events+1]=fields end
            end)
            function publish(rows,source)
                local s={wantedRoute=route,wanted=settings.wantedSpecies,db=db,raw=raw,policy=settings}
                route.field=source=='field'
                tracker.remember({search=s,rows={}},
                    {scoutClaims={},routeNotice={sections={{portraitKind=first,members=rows}},scouting=true}},true)
            end
            need(first,k,1)
            raw.saveKey='private-identifier'
        """)

    def test_uid_changes_into_a_direct_finish_without_a_birth(self):
        self.vm.execute("""
            local young={kind=k,mode='build',uid='a1',count=1,seedSlot=2,threshold=100,adjustment=true}
            publish({young},'field')
            tracker.hide()
            assert(#events==1 and events[1].phase=='item')
            tracker.invalidate()
            tracker.invalidate()
            assert(#events==2 and events[2].action=='invalidate')
            young.mode,young.adjustment='training',nil
            publish({young},'field')
            assert(events[3].action=='remove' and events[3].reason=='step_changed')
            assert(events[4].uid=='a1' and events[4].phase=='training')
            local final={uid='a2',mateUid='a3',kind=k,mode='build',nextPair=true,seedFinish=true,
                seedSlot=2,count=1,portraitKind=first}
            publish({final})
            local removed=events[5]
            assert(removed.action=='remove' and removed.reason=='checked_finish')
            assert(removed.slot=='2' and removed.uid=='a1')
            assert(removed.next_uid=='a2' and removed.next_mate=='a3')
            assert(events[6].source=='workshop' and events[6].target==first)
            assert(events[6].phase=='pair' and events[6].reason=='checked_finish')
            publish({final})
            assert(#events==6)
            raw.pairSession='changed'
            publish({young})
            assert(events[7].action=='reset' and events[7].reason=='session_changed')
            assert(events[8].reason=='initial')
        """)

    def test_level_100_then_plan_tree_hint_then_material_request_is_not_a_finish(self):
        self.vm.execute("""
            local turtle,body=member('33cb8'),member('33373')
            turtle.kind,turtle.level='アイアンタートル',92
            body.kind,body.level='タイムマスター',100
            raw.monsters={turtle,body}
            publish({{kind=turtle.kind,mode='training',uid=turtle.id,seedSlot=2,
                count=1,threshold=100,reviewOnReady=true}},'field')
            turtle.level=100
            local hint={kind=body.kind,uid=body.id,mode='build',seedSlot=2,
                nextPair=true,seedRoute=true,count=1,action='F6 · 方案树 · #1'}
            publish({hint},'field')
            assert(events[2].reason=='threshold_reached' and events[2].level=='100')
            assert(events[2].uid==turtle.id and events[2].threshold=='100')
            assert(events[3].phase=='plan_step' and events[3].reason=='plan_step')
            assert(events[3].uid==body.id and events[3].mate=='-')
            assert(tracker.remaining(raw,true).items[1].nextPair and #events==3)
            publish({{kind=turtle.kind,seedInput=turtle.kind,mode='required',
                seedSlot=2,count=1,seedSize='L',seedNature='積極的'}})
            assert(events[4].action=='remove' and events[4].phase=='plan_step')
            assert(events[5].source=='workshop' and events[5].reason=='new_requirement')
            assert(events[5].kind==turtle.kind and events[5].slot=='2')
        """)

    def test_two_parents_need_a_finish_receipt_and_a_receipt_needs_both_parents(self):
        self.vm.execute("""
            raw.monsters={member('a1'),member('a2'),member('a3')}
            local trainee={kind=k,mode='training',uid='a1',count=1,seedSlot=2,threshold=100}
            local pair={uid='a2',mateUid='a3',kind=k,mode='build',nextPair=true,seedSlot=2,count=1}
            publish({trainee},'field')
            publish({pair})
            assert(events[2].reason=='replanned' and events[3].reason=='pair_ready')
            pair.seedFinish=true
            publish({pair})
            assert(events[4].action=='change' and events[4].reason=='checked_finish')
            assert(tracker.remaining(raw,true).items[1].seedFinish and #events==4)
            pair.mateUid=nil
            publish({pair},'field')
            assert(events[5].phase=='plan_step' and events[5].reason=='plan_step')
            pair.mateUid=pair.uid
            publish({pair},'field')
            assert(events[6].phase=='plan_step' and events[6].reason~='checked_finish')
        """)

    def test_recruitment_before_hud_clipping_and_no_repeated_diagnostic_work(self):
        self.vm.execute("""
            publish({{kind=k,count=130,name='Material'}},'field')
            local function liveList(...)
                return tracker.remaining({pairSession='a',registered=raw.registered,monsters={...}},true,false,true)
            end
            local one,two=member('a1'),member('a2')
            local initial=liveList(one)
            assert(initial.items[1].count==100)
            assert(events[1].to=='130' and #events==1)
            assert(liveList(one,two).items[1].count==99)
            local e=events[2]
            assert(e.action=='change' and e.new_uid=='a2' and e.reason=='new_matching_uid')
            assert(e.from=='130' and e.to=='129')
            local trace=require('task_diagnostics')
            local called=0
            trace.publish=function() called=called+1 end
            for i=1,200 do assert(liveList(two,one).items[1].count==99) end
            assert(called==0 and #events==2)
        """)

    def test_reaching_a_level_and_losing_a_parent_are_distinct(self):
        self.vm.execute("""
            local train={kind=k,mode='training',uid='a1',count=1,threshold=100}
            local function update(m)
                return tracker.remaining({monsters={m},registered=raw.registered,pairSession='a'},true)
            end
            local m=member('a1')
            m.level=99
            publish({train},'field')
            assert(update(m).items[1].uid=='a1')
            m.level=100
            assert(not update(m))
            assert(events[2].reason=='threshold_reached' and events[2].level=='100')
            publish({train})
            assert(not update(member('other')))
            -- The cheap poll only requests a recheck of a lost owner.
            assert(#events==3)
            raw.monsters={member('other')}
            publish({},'field')
            assert(events[4].reason=='uid_no_longer_matches')
        """)

    def test_logger_failure_does_not_discard_or_block_a_task(self):
        self.vm.execute("""
            diagnostics.bind(function() error('unavailable log') end)
            publish({{kind=k,count=2,name='Material'}})
            assert(not diagnostics.enabled())
            assert(tracker.remaining(live(),true).items[1].count==2)
            assert(tracker.remaining(live({'a2'}),true).items[1].count==1)
        """)
