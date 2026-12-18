"""Verified material losses must become payable talent tasks in F6 and the field."""
import unittest

import test_seed_step_tasks
import test_workshop_task_refresh


class SeedReserveTests(unittest.TestCase):
    def setUp(self):
        test_workshop_task_refresh.WorkshopTaskRefresh.setUp(self)
        self.vm.execute("""
            supply=require("build_seed_reserve")
            settings.generation=9
            raw.monsters[1].skills={{id="donor"}}
            raw.monsters[2].skills={{id="donor"}}
            for _,m in ipairs(raw.monsters) do m.level=100 end
            function demand(id,n)
                local task=supply.task({[id]=n},settings,db,raw,true,3,"1","2")
                local search={raw=raw,policy=tasks.forecast(raw,db,settings,{}).policy,
                    prefsGeneration=9,buildReport={{seedTask=task}}}
                return task,search
            end
            function due()
                for _,row in ipairs((tracker.remaining(raw,true,true) or {}).items or {}) do
                    if row.mode=="talent" then return row end
                end
            end
            function rescan()
                assert(tracker.command("refresh",false,prefs,locks,locks,db,true,function() end,{raw=raw}))
            end
        """)

    def test_optional_step_waits_then_uses_its_validated_pair_without_spending_reserves(self):
        test_seed_step_tasks.SeedStepTasks.setUp(self)
        self.vm.execute("""
            a.parents,a.grandparents={metal,'ミリエラ'},{metal,metal}
            local left,right=young('v',gold,{}, {},'L'),young('w',cat)
            left.level,right.level=100,100
            left.baseStats={450,450,450,450,450,450}
            right.baseStats={500,500,500,500,500,500}
            left.skills=mon('x','x','rare','extra').skills
            right.skills=mon('y','y','rare','other').skills
            db.species['ギズモ']={name='Gizmo',rank='G',innate='rare'}
            function offer() return {gold} end
            p.thresholds={rare=2}
            local report,rows=live(left,right)
            assert(#rows==0 and report.seedTask.seedLoss and report.seedTask.count==1)
            assert(report.seedTask.portraitKind=='ギズモ' and report.detail:find('Gizmo'))
            local extra=mon('extra','ギズモ','rare','plain')
            extra.level=1
            local r,ready=live(left,right,extra)
            assert(#ready==1 and ready[1].seedStep==3 and not ready[1].buildReserveLoss)
            assert(ready[1].a~=extra.id and ready[1].b~=extra.id and p.thresholds.rare==2)
        """)

    def test_checked_conflict_survives_wrong_catch_and_retires_on_actual_extra_talent(self):
        self.vm.execute("""
            refresh()
            local task,search=demand("donor",1)
            assert(task.portraitKind==k and task.action:find(db.species[k].name,1,true))
            assert(tracker.seedTasks(search))
            assert(due().portraitKind==k and due().count==1)
            local wrong=add("wrong",k,1)
            rescan()
            assert(due().count==1)
            local right=add("right",s,1)
            right.skills={{id="donor"}}
            rescan()
            assert(not due())
        """)

    def test_rules_locks_and_fresh_verified_results_invalidate_old_requests(self):
        self.vm.execute("""
            refresh()
            local _,search=demand("donor",1)
            assert(tracker.seedTasks(search) and due())
            search.buildReport={{}}
            assert(tracker.seedTasks(search) and not due())
            _,search=demand("donor",1)
            assert(tracker.seedTasks(search) and due())
            locks.inspect=function() return {held={["1"]=true}} end
            rescan()
            assert(not due())
            settings.generation=10
            refresh()
            assert(not tracker.seedTasks(search) and not due())
        """)

    def test_random_booster_pays_verified_family_only_and_must_cover_existing_deficit(self):
        self.vm.execute("""
            local one,two,last="すばやさアップ１","すばやさアップ２","すばやさアップ４"
            settings.family={[one]=last,[two]=last,[last]=last}
            settings.families={[last]={one,two,last}}
            settings.thresholds={[last]=4}
            raw.monsters[1].skills={{id=two}}
            raw.monsters[2].skills={{id=last}}
            local task=demand(two,1)
            assert(task.portraitKind=="ギズモ" and task.count==3)
            assert(task.seedAlternate and task.seedLoss.needs[1].impact==1)
            local function outstanding()
                return supply.remaining(task.seedLoss,db,raw,true)[1]
            end
            add("wrong","ギズモ",1)
            assert(outstanding().count==3)
            add("right","ギズモ",1).skills={{id=one}}
            assert(outstanding().count==2)
            add("tiers",s,1).skills={{id=two},{id=last}}
            assert(not outstanding())
        """)

    def test_second_conflict_can_require_a_new_branch(self):
        self.vm.execute("""
            local task=supply.task({donor=1,unknown=1},settings,db,raw,true,3,"1","2")
            assert(task.portraitKind==k and task.seedAlternate and task.text:find("unknown"))
            local need=task.seedLoss
            add("new",k,1).skills={{id="donor"}}
            local waiting=supply.remaining(need,db,raw,true)
            assert(#waiting==1 and waiting[1].seedAlternate and not waiting[1].portraitKind)
        """)

    def test_missing_egg_is_a_real_ingredient_not_the_final_fusion(self):
        self.vm.execute("""
            raw.monsters[1].skills={{id="混沌術士"}}
            raw.monsters[2].skills={{id="竜の片鱗"}}
            local task=demand("覚醒術士",1)
            assert(not task.portraitKind and #task.eggTalents==1 and task.eggTalents[1]=="ダークファイター")
        """)

    def test_verified_alternate_input_and_training_replace_generic_forecast(self):
        self.vm.execute("""
            local young=raw.monsters[2]
            young.level=26
            refresh()
            local _,search=demand("donor",1)
            local step={name="Alternate",mode="required",count=1,kind=s,seedInput=s,seedSize="L",
                seedNature="積極的",action="Scout",location="Field",seedRoute=true}
            search.buildReport={{seedTask=step}}
            assert(tracker.seedTasks(search))
            local row=tracker.remaining(raw,true,true).items[1]
            assert(row.kind==s and row.seedInput==s and row.seedNature=="積極的" and row.seedSize=="L")
            step={name="Trainee",mode="training",count=1,kind=s,uid=young.id,seedTrainingStep=5,
                threshold=100,action="Train",location="Step 5",seedRoute=true,reviewOnReady=true}
            search.buildReport={{seedTask=step}}
            assert(tracker.seedTasks(search))
            row=tracker.remaining(raw,true,true).items[1]
            assert(row.uid==young.id and row.seedTrainingStep==5 and row.threshold==100)
            young.level=100
            assert(not tracker.remaining(raw,true,true))
        """)

    def test_distinct_training_profiles_do_not_collapse_into_one_scout_row(self):
        self.vm.execute("""
            local rows={}
            for i,size in ipairs({"S","L"}) do
                rows[i]={kind=s,mode="required",name="Test",count=1,
                    seedInput=s,seedSize=size,seedNature="積極的"}
            end
            rows[3]={kind=s,mode="required",count=1}
            local output=require("scout_limit").combined({{members=rows}},{})[1].members
            assert(#output==3 and output[1].seedSize=="S" and output[2].seedSize=="L")
        """)


if __name__ == "__main__":
    unittest.main()
