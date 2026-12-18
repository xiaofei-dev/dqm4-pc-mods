"""Field progress after actions which leave a monster's species unchanged."""
import unittest

import test_bridge_flow
import test_workshop_task_refresh


class FieldProgress(unittest.TestCase):
    def setUp(self):
        test_workshop_task_refresh.WorkshopTaskRefresh.setUp(self)
        self.vm.execute("""
            settings.generation=31
            -- SCOUT3 only supplies the requested levels and the team flags.
            package.loaded.roster.scoutSnapshot=function(watch)
                local live={monsters={},pairSession=raw.pairSession,registered=raw.registered}
                for _,m in ipairs(raw.monsters) do
                    table.insert(live.monsters,{id=m.id,kind=m.kind,level=watch[m.id] and m.level,
                        reserve=m.reserve,party=m.party,favorite=m.favorite})
                end
                return live
            end
            function stable(n)
                for i=1,15 do update(true) end
                assert(snapshots==n,"unstable reads: "..snapshots.." expected "..n)
            end
            function waitForPair()
                raw.monsters={}
                attackBuild(1,"t")
                settings.buildMaxPlus=true
                body=attackBody(add("body",d,40),67)
                mate=add("mate",k,40)
                mate.parents={"ドラキー","ゾーマ"}
                tracker.useDefault(true)
                update(true)
                report={condition={a=body.id,b=mate.id},training={mate=58}}
                search={raw=raw,prefsGeneration=31,buildReport={report}}
            end
        """)

    def test_item_advice_precedes_training_and_keeps_other_recruits(self):
        self.vm.execute("""
            raw.monsters={}
            local child=add("child",d,1)
            build(1,d,"body")
            build(2,d,"body")
            local checks=0
            local hint="restock a size seed"
            require("training_items").advice=function(source,m,p)
                assert(source==raw and p.builds[1] and p.builds[2])
                if m~=child then return end
                checks=checks+1
                return hint,"full shop directions"
            end
            tracker.useDefault(true)
            stable(1)
            local function inspect(n,action)
                expect(display,d,1)
                assert(#display.items==n)
                for _,row in ipairs(display.items) do
                    if row.mode=="build" then
                        assert(row.uid=="child" and row.count==1 and row.action==action)
                        return
                    end
                end
                error("missing item advice")
            end
            inspect(2,hint)
            for _,row in ipairs(display.items) do assert(row.mode~="training") end
            assert(checks==1)
            child.level=30
            stable(1)
            inspect(2,hint)
            -- Relabelling this same inventory must not ask the bag a second time.
            local other=tracker.remaining(raw,false).items
            assert(other[#other].action==hint and #tracker.remaining(raw,true).items==2)
            assert(checks==1)
            hint="use the size seed"
            assert(tracker.command("refresh",true,prefs,locks,locks,db,true,function() end,{raw=raw}))
            stable(1)
            inspect(2,hint)
            assert(checks==2)
            update(true,true)
            hint=nil
            stable(2)
            expect(display,d,1)
            assert(checks==3 and #display.items==1)
        """)

    def test_item_receipt_replaces_generic_prompt_once_and_expires_with_the_uid(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            local m=attackBody(add("born",d,100))
            m.personality,m.size="普通","L"
            require("training_items").advice=function(source,v,p)
                if v.id==m.id then return "restock a book", "use a seed and restock a book" end
            end
            local list,p,model=refresh()
            assert(#list.items==1 and list.items[1].count==1 and list.items[1].action=="restock a book")
            local row=model.routeNotice.sections[1].members[1]
            assert(row.adjustment and row.uid==m.id and row.text:find("use a seed and restock a book",1,true))
            tracker.useDefault(true)
            raw.monsters={}
            attackBody(add("other",d,100))
            update(true)
            assert(not display)
            assert(not refresh())
        """)

    def test_menu_adjustments_retire_each_finished_instruction_without_polling_stats(self):
        self.vm.execute("""
            attackBuild(1,"t")
            local body=attackBody(add("body",d,100))
            body.personality,body.size="普通","L"
            tracker.useDefault(true)
            update(true)
            assert(display and display.items[1].uid=="body")
            local a=display.items[1].action
            stable(1)
            field=false
            update(true)
            body.personality="勇敢"
            field=true
            update(true)
            assert(display and display.items[1].action~=a)
            stable(2)
            update(true,true)
            body.size="S"
            stable(3)
            assert(not display)
        """)

    def test_exact_training_rechecks_on_arrival_once_even_with_no_other_tasks(self):
        self.vm.execute("""
            waitForPair()
            assert(tracker.seedTasks(search))
            mate.level=57
            stable(1)
            assert(display.items[1].threshold==58)
            mate.level=58
            stable(2)
            assert(not display)
        """)

    def test_paused_field_without_a_map_change_accepts_the_item_result(self):
        self.vm.execute("""
            attackBuild(1,"t")
            local body=attackBody(add("body",d,100))
            body.size="L"
            local paused=false
            package.loaded.UEHelpers.GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return paused end}
            end
            tracker.useDefault(true)
            stable(1)
            assert(display and display.items[1].uid=="body")
            paused=true
            stable(1)
            body.size="S"
            paused=false
            stable(2)
            assert(not display)
        """)

    def test_field_inventory_rechecks_the_last_book_once_and_never_spends_it(self):
        self.vm.execute("""
            attackBuild(1,"t")
            local b=settings.builds[1]
            b.fresh="1234567890abcdef"
            b.redo={[b.fresh]=true}
            settings.monsterConsent=true
            raw.itemRoster=true
            raw.monsters[1].pairIdentity="11"
            local key=require("build_peak").targetNature(b.focus)
            local stock,reads={[key]=1,S=1},0
            package.loaded.roster.items=function() reads=reads+1;return stock end
            package.loaded.roster.useItem=function() error("field reads must never spend items") end
            local _,p=refresh()
            local first=p.search.policy.reworkItems
            assert(first[1].nature and first[1].size and reads==1 and stock[key]==1)
            stable(1)
            stock[key]=0
            local _,q=refresh()
            local second=q.search.policy.reworkItems
            assert(not second[1].nature and second[1].size and reads==2)
            assert(first[1].nature)
            stable(2)
            assert(reads==2)
        """)

    def test_held_copy_and_a_new_catch_pay_only_their_available_quantity(self):
        self.vm.execute("""
            build(1,d,"body")
            build(2,d,"body")
            local held=add("held",d,50)
            held.favorite,held.protected=true,true
            tracker.useDefault(true)
            stable(1)
            expect(display,d,2)
            local caught=add("caught",d,50)
            stable(2)
            expect(display,d,1)
            assert(held.favorite and not caught.favorite)
            held.favorite,held.protected=false,false
            stable(3)
            assert(not display)
        """)

    def test_verified_targets_survive_unrelated_capture_and_expire_on_change(self):
        self.vm.execute("""
            waitForPair()
            assert(tracker.seedTasks(search))
            add("extra",g,10)
            stable(2)
            assert(display and display.items[1].threshold==58)
            mate.id="new"
            stable(3)
            assert(not display)
        """)

    def test_completed_idle_search_replaces_stale_field_estimate_but_not_a_newer_save(self):
        self.vm.execute("""
            waitForPair()
            local idle=require("idle_planner")
            local function publish()
                local cache={idle={due=0,frames=1,job=coroutine.create(function()
                    return {},search
                end)}}
                idle.tick(cache,db,{},prefs,nil,true,package.loaded.roster,
                    function(a,b) return a.pairSession==b.pairSession end,
                    function() return "controller","world" end,function() end)
            end
            search.prefsGeneration=30
            publish()
            stable(1)
            assert(not display)
            search.prefsGeneration=31
            publish()
            stable(2)
            assert(display and display.items[1].threshold==58)
            report.training.mate=88
            search.raw={pairSession="another",monsters=raw.monsters}
            publish()
            stable(2)
            assert(display.items[1].threshold==58)
        """)

    def test_idle_results_recheck_locks_and_roster_before_showing_new_training(self):
        self.vm.execute("""
            waitForPair()
            assert(tracker.seedTasks(search,function() return true end))
            locks.inspect=function() return {held={mate=true}} end
            stable(2)
            for _,row in ipairs(display and display.items or {}) do assert(row.threshold~=58) end
            locks.inspect=function() return {held={}} end
            local verified=false
            assert(tracker.seedTasks(search,function() verified=true;return false end))
            stable(3)
            assert(verified)
            for _,row in ipairs(display and display.items or {}) do assert(row.threshold~=58) end
        """)


class NewCopyTasks(unittest.TestCase):
    def setUp(self):
        test_bridge_flow.BridgeFlow.setUp(self)
        self.vm.execute("""
            p.builds[1]=require("build_rework").restart(goal,body,{monsters=roster,saveKey="replay"},db)
            -- Isolate continuation on this synthetic family map. Real
            -- catalog bounds are checked in test_seed_bounds.
            package.loaded.seed_certificates={}
            assert(p.buildSeedMode=="strict")
            body.favorite,body.protected,body.completed,body.completionToken=false,false,nil,nil
            body.completionRemoved=true
            tracker=require("scout_tracker")
            function startField(s)
                s.prefsGeneration=7
                local route={goals={},rows={},field=true,generation=7,scoutPolicy=s.policy,blocked={}}
                local first={db=db,policy=s.policy,prefsGeneration=7,raw=raw,wanted={},wantedRoute=route}
                tracker.remember({search=first,rows={}}, {}, false)
            end
            function both(s,rows,check)
                startField(s)
                assert(tracker.seedTasks(s))
                check(assert(tracker.remaining(raw,false,true)).items[1])
                tracker.remember({search=s,rows=rows},{},false)
                check(assert(tracker.remaining(raw,false,true)).items[1])
                assert(not (s.policy.buildAnchors or {})[body.id] and not (s.policy.buildLocks or {})[body.id])
                assert(not body.completed and not body.favorite)
            end
            function tasksFor(s,rows)
                local claims,sections={},{}
                require("scout_builds").append(raw,db,s.policy,{},rows,claims,sections,false,s.buildReport,index)
                return claims.checkedBuilds and claims.checkedBuilds[1],sections
            end
        """)

    def test_verified_direct_and_detour_show_next_pair_with_or_without_inventory(self):
        self.vm.execute("""
            for _,held in ipairs({true,false}) do
                p.reworkItems={{nature=held,size=held,observed=true}}
                local function ready(row)
                    assert(row.mode=="build" and row.uid==body.id and row.mateUid==high.id)
                    assert(row.action:find("F6") and row.reason:find("#"..high.id))
                end
                local r,rows,s=checkScan()
                assert(r.cross and r.cross.ready and r.cross.after<r.cross.before)
                both(s,rows,ready)
                r,rows,s=checkScan({body,high},{"D"})
                assert(r.progress and r.progress.after<r.progress.before)
                both(s,rows,ready)
                r,rows,s=checkScan({body},{})
                startField(s)
                tracker.seedTasks(s)
                for _,row in ipairs((tracker.remaining(raw,false,true) or {}).items or {}) do
                    assert(not row.nextPair and row.uid~=high.id)
                end
            end
        """)

    def test_training_then_new_scan_replaces_old_level_instruction(self):
        self.vm.execute("""
            high.level=15
            high.baseStats=stats(400)
            local r,rows,s=checkScan(roster,{"Z"})
            assert(r.cross and not r.cross.ready and r.training[high.id]==60)
            both(s,rows,function(row)
                assert(row.mode=="training" and row.uid==high.id and row.threshold==60)
            end)
            high.level,high.baseStats=100,stats(1800)
            local now,nextRows,checked=checkScan()
            assert(now.cross and now.cross.ready)
            both(checked,nextRows,function(row)
                assert(row.mode=="build" and row.uid==body.id and row.action:find("F6"))
            end)
        """)

    def test_only_live_unprotected_materials_can_appear_in_a_new_copy_step(self):
        self.vm.execute("""
            local r,rows,s=checkScan()
            assert(r.cross and tasksFor(s,rows).request==goal.fresh)
            local function rejected()
                local kept,sections=tasksFor(s,rows)
                assert(not (kept and kept.request))
                for _,section in ipairs(sections) do
                    for _,row in ipairs(section.members) do assert(not row.nextPair) end
                end
            end
            body.completed=true
            rejected()
            body.completed=nil
            spare.favorite,s.policy.protectFavorite=true,true
            rejected()
            spare.favorite=false
            s.policy.blockedParents={[high.id]=true}
            rejected()
            s.policy.blockedParents=nil
            local third=table.remove(raw.monsters)
            rejected()
            table.insert(raw.monsters,third)
            assert(tasksFor(s,rows).request)
            r.cross.after=r.cross.before
            rejected()
        """)

    def test_prior_slot_report_and_replaced_target_cannot_overwrite_current_tasks(self):
        self.vm.execute("""
            local r,rows,s=checkScan()
            startField(s)
            local function late(slot,b)
                local builds={[slot]=b}
                return tracker.seedTasks({raw=raw,prefsGeneration=7,policy={builds=builds},buildReport={[slot]=r}})
            end
            assert(not late(2,goal))
            local other={}
            for k,v in pairs(goal) do other[k]=v end
            other.fresh="aaaaaaaaaaaaaaaa"
            assert(not late(1,other))
            other.fresh,other.secondary=goal.fresh,nil
            assert(not late(1,other))
            assert(late(1,goal))
            assert(tracker.remaining(raw,false,true).items[1].nextPair)
        """)
