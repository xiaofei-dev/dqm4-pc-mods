"""Replay seed gates through the workshop checklist, field overlay and F6."""
import unittest

import test_workshop_task_refresh


class SeedGuidanceTests(unittest.TestCase):
    def setUp(self):
        test_workshop_task_refresh.WorkshopTaskRefresh.setUp(self)
        self.vm.execute("""
            cond=require("build_condition")
            locale=require("synth_locale")
            settings.generation=8
            settings.buildMaxPlus=true
            settings.buildTrain=true
            settings.buildSeedMode="strict"
            raw.monsters={}
            settings.builds={}
            local metal="メタルスライム"
            build(3,metal,"t")
            local b=settings.builds[3]
            b.focus,b.size=2,"S"
            body=add("32a1a",metal,100)
            body.plus,body.personality,body.size=10,"情熱家","S"
            body.parents={metal,"ドラゴン"}
            body.grandparents={metal,"ドラゴン","ももんじゃ","ゴースト"}
            -- Untouched parents reproduce the original 152 - 71 = 81
            -- forecast only if the child takes a book immediately.
            -- An intermediate must also cover the ordinary nature.
            body.baseStats={240,885,510,1083,1101,780}
            body.completed,body.favorite,body.protected=true,true,true
            body.completionToken="1234567890abcdef"
            b.rework,b.redo=body.completionToken,{[body.completionToken]=true}
            mate=add("partner","ほうらい大王",38)
            mate.parents={"ももんじゃ","ゴースト"}
            mate.grandparents={"ドラゴン","ももんじゃ","ドラキー","ゴースト"}
            mate.personality,mate.size,mate.plus="普通","S",70
            mate.baseStats={880,75,620,425,390,384}
            function sync(report,generation)
                return tracker.seedTasks({raw=raw,prefsGeneration=generation or settings.generation,
                    buildReport={[3]=report}})
            end
            function only(list)
                assert(list and #list.items==1)
                return list.items[1]
            end
            function guidance(item,c)
                assert(item.mode=="build" and item.uid==body.id and item.replacement and not item.threshold)
                assert(item.mateUid==mate.id and item.action:find(db.species[body.kind].name,1,true))
                assert(item.reason:find("×",1,true) and item.reason:find("≈",1,true))
                assert(item.name~="" and item.location~="" and db.species[item.portraitKind])
                local report=require("field_planner").status(tracker.remaining(raw,true,true)).sections[1]
                assert(report.text:find(cond.blockedDetail(c),1,true))
                assert(report.text:find(item.location,1,true))
                assert(report.text:find(item.reason,1,true))
            end
            function scan()
                assert(tracker.command("refresh",false,prefs,locks,locks,db,true,function() end,{raw=raw}))
                return tracker.remaining(raw,true)
            end
        """)

    def test_workshop_replay_keeps_body_when_offer_is_reversed_and_localizes_each_refresh(self):
        self.vm.execute("""
            -- Replay a saved report using the screenshot's original cost and saving.
            local c={a=mate.id,b=body.id,blocked=true,cost=152,saving=71,mode="strict"}
            local report={[3]={condition=c,body=body.id,training={}}}
            local search=tasks.forecast(raw,db,settings,{})
            local claims,sections={},{}
            require("scout_builds").append(raw,db,search.policy,{}, {},claims,sections,true,report)
            assert(not claims.owners[mate.id] and claims.owners[body.id])
            local row=sections[1].members[1]
            assert(#sections[1].members==1 and row.uid==body.id and row.mode=="build" and not row.threshold)
            assert(row.text:find("152") and row.text:find("71") and row.text:find("81"))
            assert(row.text:find(db.species[body.kind].name,1,true) and row.text:find(db.species[mate.kind].name,1,true))
            search.wantedRoute.field=nil
            tracker.remember({search=search,rows={}},{scoutClaims=claims,routeNotice={scouting=true,sections=sections}},true)
            for _,lang in ipairs(locale.option("").values) do
                locale.set(lang)
                local item=only(tracker.remaining(raw,true))
                guidance(item,c)
                assert(not item.location:find("152"),lang)
            end
        """)

    def test_cold_field_forecast_and_invalidated_snapshot_do_not_send_a_blocked_mate_to_train(self):
        self.vm.execute("""
            mate.level=2
            local hud,p,model=refresh()
            local c=cond.assess(p.search.policy,3,body,mate,db).condition
            assert(c.blocked and c.score==7 and c.minimum>0 and c.saving>0)
            assert(c.cost==164 and c.saving==58 and c.minimum==106 and c.adjustmentPending)
            local item=only(hud)
            guidance(item,c)
            assert(model.scoutClaims.owners[body.id] and not model.scoutClaims.owners[mate.id])
            update(true);update(true)
            assert(snapshots==1 and only(display).action==item.action)
            -- An unchanged UID can have a new stat snapshot after training.
            local original=body.baseStats
            body.baseStats={9999,9999,9999,9999,9999,9999}
            local fresh=only(scan())
            local updated=cond.assess(p.search.policy,3,body,mate,db).condition
            assert(updated.minimum==102 and updated.minimum~=c.minimum)
            guidance(fresh,updated)
            body.baseStats=nil
            local unknown=only(scan())
            assert(unknown.action==require('build_peak_text')()[11] and unknown.mode=="build" and not unknown.threshold)
            body.baseStats=original
            settings.generation=settings.generation+1
            settings.buildSeedMode="ignore"
            expect(scan(),mate.kind,1,mate.id)
            mate.level=29
            assert(not scan())
        """)

    def test_metal_slime_rework_with_real_progress_trains_only_the_selected_partner(self):
        self.vm.execute("""
            -- No book for an intermediate. Even after training the partner,
            -- 106 seeds is a regression for the stronger individual.
            body.baseStats[3]=324
            local cold=tasks.forecast(raw,db,settings,{})
            local blocked=cond.assess(cold.policy,3,body,mate,db)
            assert(blocked.condition.blocked and blocked.condition.minimum==106)
            assert(not next(blocked.training))
            body.baseStats[3]=220
            local hud,p,model=refresh()
            local policy=p.search.policy
            local b=policy.builds[3]
            local g=require("build_growth").project(body,db,b)
            assert(g.capped==1 and g.seedTotal==133)
            local report=cond.assess(policy,3,mate,body,db)
            local c=report.condition
            assert(c.score==7 and c.improving and not c.blocked)
            assert(c.cost==164 and c.saving==58 and c.minimum==106 and c.adjustmentPending)
            local expected={0,89,0,18,40,17}
            for i,row in ipairs(require("build_inheritance").project(b,body,mate,policy,3,true).rows) do
                assert(row.seeds==expected[i])
            end
            local function check(list)
                local item=only(list)
                assert(item.uid==mate.id and item.mode=="training" and item.estimated)
                assert(item.threshold==report.training[mate.id] and item.threshold>38 and item.threshold<=100)
                assert(item.reason=="Lv."..mate.level)
            end
            check(hud)
            assert(model.scoutClaims.owners[body.id] and model.scoutClaims.owners[mate.id])
            assert(sync(report))
            check(tracker.remaining(raw,true,true))
            mate.level=report.training[mate.id]-1
            update(true);update(true)
            check(display)
            assert(snapshots==1)
            mate.level=100
            mate.baseStats={1452,467,623,498,544,627}
            update(true);update(true)
            assert(snapshots==2 and not display and not scan())
            local progress=assert(cond.progress(policy,3,mate,body))
            assert(progress.before==133 and progress.after==106)
        """)

    def test_f6_checked_pair_replaces_forecast_and_releases_obsolete_tasks(self):
        self.vm.execute("""
            local c={a=mate.id,b=body.id,blocked=true,cost=152,saving=71,mode="strict"}
            local r={condition=c,body=body.id,training={}}
            local function current() return only(tracker.remaining(raw,true)) end
            local older=only(scan())
            assert(not sync(r,7) and current().action==older.action)
            assert(sync(r))
            guidance(current(),c)
            assert(sync({condition={a=body.id,b=mate.id,estimated=true},training={[mate.id]=75}}))
            mate.level=50
            local task=current()
            assert(task.mode=="training" and task.uid==mate.id and task.reason=="Lv.50" and task.threshold==75)
            assert(sync(r) and current().uid==body.id)
            assert(sync({pair={a=body.id,b=mate.id,final=true}}))
            assert(not tracker.remaining(raw,true))
            locale.set("zh-Hans")
            assert(not tracker.remaining(raw,true))
            assert(sync(r))
            guidance(current(),c)
            mate.id="different"
            assert(not tracker.remaining(raw,true))
        """)

    def test_one_catch_and_rejected_mate_complete_the_preparation_pair(self):
        self.vm.execute("""
            locale.set("zh-Hans")
            body.baseStats[3]=324
            raw.registered["メルトア"]=true
            local step=only(refresh())
            assert(step.portraitKind=="メルトア")
            local m=add("caught",step.portraitKind,2)
            m.parents,m.grandparents,m.personality,m.size={},{},"普通","S"
            m.baseStats={20,20,20,20,20,20}
            update(true);update(true)
            assert(snapshots==2 and #display.items==2)
            local plan={}
            for _,item in ipairs(display.items) do plan[item.uid]=item end
            assert(plan.caught.mode=="training" and plan.caught.threshold==29)
            assert(plan[body.id].action:find("先练亲本") and not plan[mate.id])
            m.level=29
            update(true);update(true)
            local ready=only(display)
            assert(ready.uid==body.id and ready.location:find(db.species[mate.kind].name,1,true))
            assert(ready.action:find("合成",1,true) and #raw.monsters==3)
        """)

    def test_capture_reprices_the_remaining_recipe_then_trains_the_real_copies(self):
        self.vm.execute("""
            locale.set("zh-Hans")
            body.baseStats[3]=324
            -- The final donor isn't registered. Its two recipe inputs
            -- must be acquired before retaining the rejected mate.
            raw.registered["メイデンドール"]=true
            local step=only(refresh())
            local originals={body,mate}
            for i=1,2 do
                assert(step.replacement and step.uid==body.id and step.location~="")
                local m=add("caught"..i,step.portraitKind,2)
                m.parents,m.grandparents,m.personality,m.size={},{},"普通","S"
                m.baseStats={20,20,20,20,20,20}
                update(true);update(true)
                assert(snapshots==i+1)
                if i==1 then
                    local nextStep=only(display)
                    assert(nextStep.portraitKind~=step.portraitKind and nextStep.name~=step.name)
                    assert(nextStep.action==step.action)
                    step=nextStep
                end
            end
            assert(#display.items==3)
            local pending={}
            for _,item in ipairs(display.items) do
                pending[item.uid]=item
                if item.mode=="training" then assert(item.threshold==29 and item.reason=="Lv.2") end
            end
            assert(pending.caught1 and pending.caught2 and pending[body.id].action:find("先练亲本"))
            for _,m in ipairs(raw.monsters) do
                if m.id:find("caught") then m.level,m.party,m.protected=29,true,true end
            end
            update(true);update(true)
            assert(snapshots==3 and #display.items==3)
            for _,m in ipairs(display.items) do assert(m.action:find("放回牧场")) end
            for _,m in ipairs(raw.monsters) do
                if m.id:find("caught") then m.party,m.protected=false,false end
            end
            update(true);update(true)
            local recipe=only(display)
            assert(recipe.uid==body.id and recipe.location:find("→",1,true))
            assert(recipe.portraitKind~=body.kind and recipe.action:find("合成",1,true))
            assert(#raw.monsters==4 and body.completed and body.favorite)
            assert(originals[1]==body and originals[2]==mate and snapshots==4)
        """)

    def test_blocked_offer_is_replaced_on_arrival_and_reviewed_after_training(self):
        self.vm.execute("""
            body.baseStats[3]=324
            local first,p=refresh()
            assert(only(first).replacement)
            local rejected=cond.assess(p.search.policy,3,body,mate,db)
            assert(sync(rejected))
            local alt=add("alt","フェイスボール",10)
            alt.parents,alt.grandparents,alt.plus=mate.parents,mate.grandparents,70
            alt.personality,alt.size,alt.baseStats="普通","S",{300,300,300,300,300,300}
            update(true);update(true)
            local train=only(display)
            assert(train.uid==alt.id and train.mode=="training" and train.threshold>29 and snapshots==2)
            alt.level,alt.baseStats=99,{9999,9999,9999,9999,9999,9999}
            update(true);update(true)
            local check=only(display)
            assert(check.uid==body.id and check.mateUid==alt.id and check.location:find("F6"))
            assert(check.action:find(db.species[alt.kind].name,1,true) and snapshots==3)
            assert(#raw.monsters==3 and body.completed and body.favorite and mate.level==38)
        """)

    def test_same_count_ranch_changes_cannot_retain_an_old_blocker(self):
        self.vm.execute("""
            body.baseStats[3]=324
            local alt=add("alt","フェイスボール",99)
            alt.parents,alt.grandparents,alt.plus=mate.parents,mate.grandparents,70
            alt.personality,alt.size,alt.baseStats="普通","S",{300,300,300,300,300,300}
            assert(only(refresh()).replacement)
            for i=1,20 do update(true) end
            assert(snapshots==1)
            alt.level=100
            update(true);update(true)
            assert(snapshots==2 and only(display).replacement)
            alt.parents={"ドラキー","ドラキー"}
            update(true);update(true)
            assert(snapshots==3 and only(display).replacement)
            alt.parents=mate.parents
            alt.favorite,alt.protected=true,true
            alt.baseStats={9999,9999,9999,9999,9999,9999}
            update(true);update(true)
            assert(snapshots==4 and only(display).replacement)
            alt.favorite,alt.protected=false,false
            update(true);update(true)
            assert(snapshots==5 and only(display).mateUid==alt.id and only(display).location:find("F6"))
        """)

    def test_repricing_failed_slot_preserves_unaffected_verified_training(self):
        self.vm.execute("""
            attackBuild(1,"t")
            attackBody(add("second",d,40),67)
            local a,b=add("left",k,30),add("right",k,35)
            local first,p=refresh()
            local rejected=cond.assess(p.search.policy,3,body,mate,db)
            local hold={replacement={a=a.id,b=b.id},training={left=50,right=52}}
            assert(tracker.seedTasks({raw=raw,prefsGeneration=settings.generation,
                buildReport={[1]=hold,[3]=rejected}}))
            local function verify(list)
                local by={}
                for _,row in ipairs(list.items) do by[row.uid]=row end
                assert(by.left.threshold==50 and by.right.threshold==52)
                assert(by[body.id].replacement and not by[mate.id])
            end
            verify(tracker.remaining(raw,true))
            local extra=add("extra",s,18)
            extra.skills={}
            update(true);update(true)
            verify(display)
            assert(snapshots==2)
        """)

    def test_trainable_mate_shows_real_checkpoint_then_stops_when_stats_fit(self):
        self.vm.execute("""
            raw.monsters,settings.builds={},{}
            attackBuild(1,"t")
            settings.buildSeedMode="best"
            local parent=attackBody(add("body",d,100),67)
            parent.baseStats={9999,9999,9999,9999,9999,9999}
            local other=add("young",k,30)
            other.parents={"ドラキー","ゾーマ"}
            other.grandparents={}
            other.personality,other.size="勇敢","S"
            other.baseStats={650,150,110,200,250,300}
            -- Without a book the other possible rolls cannot be fixed by
            -- training the donor. A verified book makes the level useful.
            assert(not only(scan()).threshold)
            settings.monsterConsent,settings.buildAutoNature=true,true
            raw.itemRoster,raw.pairSession,parent.pairIdentity=true,"session","body"
            package.loaded.roster.items=function() return {["勇敢"]=1} end
            local first=only(scan())
            assert(first.mode=="training" and first.uid==other.id and first.estimated and first.threshold==64)
            other.level=first.threshold-1
            assert(only(tracker.remaining(raw,true)).reason=="Lv."..other.level)
            other.baseStats=parent.baseStats
            assert(not scan())
        """)
