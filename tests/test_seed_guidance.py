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
            -- Synthetic stats recreate the 7/7 and +10 screenshot, including
            -- all four gaps and the 152 - 71 = 81 seed forecast.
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
            assert(claims.owners[mate.id] and claims.owners[body.id])
            local row=sections[1].members[1]
            assert(#sections[1].members==1 and row.uid==body.id and row.mode=="build" and not row.threshold)
            assert(row.text:find("152") and row.text:find("71") and row.text:find("81"))
            assert(row.text:find(db.species[body.kind].name,1,true) and row.text:find(db.species[mate.kind].name,1,true))
            search.wantedRoute.field=nil
            tracker.remember({search=search,rows={}},{scoutClaims=claims,routeNotice={scouting=true,sections=sections}},true)
            for _,lang in ipairs(locale.option("").values) do
                locale.set(lang)
                local item=only(tracker.remaining(raw,true))
                assert(item.uid==body.id and item.reason=="Lv.100" and item.action==cond.blockedAction(c),lang)
                assert(item.action:find("81") and not item.threshold and not item.location:find("152"),lang)
                local hud=tracker.remaining(raw,true,true)
                local section=require("field_planner").status(hud).sections[1]
                assert(section.text:find(cond.blockedDetail(c),1,true),lang)
            end
        """)

    def test_cold_field_forecast_and_invalidated_snapshot_do_not_send_a_blocked_mate_to_train(self):
        self.vm.execute("""
            mate.level=2
            local hud,p,model=refresh()
            local c=cond.assess(p.search.policy,3,body,mate,db).condition
            assert(c.blocked and c.score==7 and c.minimum>0 and c.saving>0)
            assert(c.cost==152 and c.saving==71 and c.minimum==81)
            local item=only(hud)
            assert(item.uid==body.id and item.action==cond.blockedAction(c) and not item.threshold)
            assert(model.scoutClaims.owners[body.id] and model.scoutClaims.owners[mate.id])
            update(true);update(true)
            assert(snapshots==1 and only(display).action==item.action)
            -- An unchanged UID can have a new stat snapshot after training.
            local original=body.baseStats
            body.baseStats={9999,9999,9999,9999,9999,9999}
            local fresh=only(scan())
            assert(fresh.action~=item.action and fresh.action==cond.blockedAction(cond.assess(p.search.policy,3,body,mate,db).condition))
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
            -- Same child forecast, but this particular body needs 98 seeds.
            -- Raising the mate can now improve the next generation.
            body.baseStats[3]=324
            local hud,p,model=refresh()
            local policy=p.search.policy
            local b=policy.builds[3]
            local g=require("build_growth").project(body,db,b)
            assert(g.capped==1 and g.seedTotal==98)
            local report=cond.assess(policy,3,mate,body,db)
            local c=report.condition
            assert(c.score==7 and c.improving and not c.blocked)
            assert(c.cost==152 and c.saving==71 and c.minimum==81)
            local expected={0,54,0,38,41,19}
            for i,row in ipairs(require("build_inheritance").project(b,body,mate,policy,3).rows) do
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
            assert(progress.before==98 and progress.after==81)
        """)

    def test_f6_checked_pair_replaces_forecast_and_releases_obsolete_tasks(self):
        self.vm.execute("""
            local c={a=mate.id,b=body.id,blocked=true,cost=152,saving=71,mode="strict"}
            local r={condition=c,body=body.id,training={}}
            local function current() return only(tracker.remaining(raw,true)) end
            local older=only(scan())
            assert(not sync(r,7) and current().action==older.action)
            assert(sync(r) and current().action==cond.blockedAction(c))
            assert(sync({condition={a=body.id,b=mate.id,estimated=true},training={[mate.id]=75}}))
            mate.level=50
            local task=current()
            assert(task.mode=="training" and task.uid==mate.id and task.reason=="Lv.50" and task.threshold==75)
            assert(sync(r) and current().uid==body.id)
            assert(sync({pair={a=body.id,b=mate.id,final=true}}))
            assert(not tracker.remaining(raw,true))
            locale.set("zh-Hans")
            assert(not tracker.remaining(raw,true))
            assert(sync(r) and current().action==cond.blockedAction(c))
            mate.id="different"
            assert(not tracker.remaining(raw,true))
        """)

    def test_trainable_mate_shows_real_checkpoint_then_stops_when_stats_fit(self):
        self.vm.execute("""
            raw.monsters,settings.builds={},{}
            attackBuild(1,"t")
            settings.buildSeedMode="light"
            local parent=attackBody(add("body",d,100),67)
            parent.baseStats={9999,9999,9999,9999,9999,9999}
            local other=add("young",k,30)
            other.parents={"ドラキー","ゾーマ"}
            other.grandparents={}
            other.personality,other.size="勇敢","S"
            other.baseStats={200,150,110,200,250,300}
            local first=only(scan())
            assert(first.mode=="training" and first.uid==other.id and first.estimated and first.threshold>other.level)
            other.level=first.threshold-1
            assert(only(tracker.remaining(raw,true)).reason=="Lv."..other.level)
            other.baseStats=parent.baseStats
            assert(not scan())
        """)
