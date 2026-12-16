"""Exercise saved parent levels and live route changes with no game files."""
import unittest

import test_max_plus_toggle
import test_scout_tasks
import test_scout_tracker


class LevelAuditTests(unittest.TestCase):
    def test_saved_minimum_applies_to_both_max_plus_modes_and_x_steps(self):
        test_max_plus_toggle.MaxPlusProtectionTests.setUp(self)
        self.vm.execute("""
            local store=settings.open(stem)
            local ui=require('workshop_ui')
            for n=10,100 do
                local input=assert(store:read())
                input.minLevel=n
                input.allowMaxPlus=n%2==0
                input.maxPlus=99
                assert(store:filters(input))
                local cfg=assert(settings.open(stem):read())
                assert(cfg.minLevel==n and cfg.maxPlus==(input.allowMaxPlus and 100 or 99))
                local fields=ui.settings(cfg).fields
                assert(fields[1].value==n and fields[2].checkboxAtMax.value==input.allowMaxPlus)
                cfg.wantedSpecies,cfg.xGoals,cfg.wantedIgnoreLimits={'X'},{X=true},true
                local p=assert(safety.copy(cfg))
                local step=safety.forRow(p,{wantedTarget='X',xRouteGoal='X'})
                assert(step.xUnlock and step.minLevel==n)
                a.level,b.level=n-1,n-1
                assert(not safety.eligible(a,step) and not safety.eligible(b,p))
                a.level,b.level=n,n
                assert(safety.eligible(a,step) and safety.eligible(b,p))
                assert(safety.eligible(a,p)==input.allowMaxPlus)
            end
            local old=assert(store:read())
            for _,v in ipairs({9,101,10.5,'30',false}) do
                local input=assert(store:read())
                input.minLevel=v
                assert(not store:filters(input))
                assert(not safety.copy(input))
            end
            assert(store:read().generation==old.generation)
        """)

    def test_paddock_spare_is_trainable_after_parent_moves_to_party(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute("""
            local a,b=member('a1'),member('b2')
            a.level,b.level=30,3
            raw.monsters={a,b}
            settings.minLevel=25
            route.goals[first]={state='materials',held={a1=k}}
            route.held.a1=true
            scan(false)
            local current={pairSession='a',registered=raw.registered,monsters={member('a1','party'),member('b2')}}
            for _,level in ipairs({false,3,24,25,45}) do
                current.monsters[2].level=level or nil
                local result=tracker.remaining(current,false)
                if not level or level<25 then
                    assert(result and #result.items==1)
                    local row=result.items[1]
                    assert(row.mode=='training' and row.uid=='b2' and row.threshold==25)
                else assert(not result) end
            end
            current.monsters[2].favorite=true
            assert(tracker.remaining(current,false).items[1].mode=='required')
            current.monsters[1].party=false
            assert(not tracker.remaining(current,false))
        """)

    def test_one_young_spare_cannot_fill_two_vacated_slots(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute("""
            raw.monsters={member('a1'),member('a2'),member('b1')}
            raw.monsters[1].level,raw.monsters[2].level,raw.monsters[3].level=40,40,3
            settings.minLevel=35
            route.goals[first]={state='materials',held={a1=k}}
            route.goals[second]={state='materials',held={a2=k}}
            route.held.a1,route.held.a2=true,true
            scan(true)
            local s={pairSession='a',registered=raw.registered,
                monsters={member('a1','party'),member('a2','reserve'),member('b1')}}
            for _,level in ipairs({3,35,40}) do
                s.monsters[3].level=level
                local rows=tracker.remaining(s,true).items
                local got={}
                for _,row in ipairs(rows) do
                    assert(row.kind==k and row.count==1 and not got[row.mode])
                    got[row.mode]=row
                end
                assert(got.required)
                if level<35 then assert(got.training.uid=='b1' and got.training.threshold==35)
                else assert(not got.training) end
            end
        """)

    def test_young_pedigree_replaces_carrier_without_rebuilding_ancestors(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute("""
            local function slime(uid,level,flag)
                local m=member(uid,flag)
                m.kind,m.level='スライム',level
                return m
            end
            settings.minLevel=40
            raw.registered={[k]=true,['Sキラーマシン']=true,['ドラゴンマシン']=true,['スライム']=true}
            raw.pedigree={a1={k,'Sキラーマシン'},b2={'Sキラーマシン',k}}
            need(first,'サージタウス',1)
            for _,flag in ipairs({'reserve',false}) do
                raw.monsters={slime('a1',55),slime('b2',7,flag)}
                scan(true)
                local spare=slime('b2',7)
                local live={pairSession='a',registered=raw.registered,monsters={slime('a1',55,'party'),spare}}
                local function check(level)
                    spare.level=level
                    local rows=tracker.remaining(live,true).items
                    local trained=0
                    for _,row in ipairs(rows) do
                        assert(row.kind~=k and row.kind~='Sキラーマシン')
                        if row.mode=='training' then
                            assert(row.uid=='b2' and row.threshold==40 and row.count==1)
                            trained=trained+1
                        end
                    end
                    assert(trained==(level<40 and 1 or 0))
                end
                check(7); check(39); check(40)
            end
        """)

    def test_vanished_assignment_rebases_once_even_without_a_batch_receipt(self):
        test_scout_tasks.FieldShortcuts.setUp(self)
        self.vm.execute("""
            keys[6]();nextTick()
            assert(reads==1 and not displayed)
            keys[2]();nextTick()
            assert(reads==1 and #displayed.items==1 and displayed.items[1].kind==d)
            inField=false
            assert(table.remove(raw.monsters,1).kind==k)
            nextTick()
            assert(reads==1 and not displayed)
            inField=true
            for _=1,3 do
                nextTick()
                assert(reads==2 and #displayed.items==2)
                local got={}
                for _,row in ipairs(displayed.items) do got[row.kind]=row.count end
                assert(got[k]==1 and got[d]==1)
            end
        """)
