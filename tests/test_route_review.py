"""A checked route and a field estimate have different refresh guarantees."""
import unittest

import test_scout_tasks


class DeepRouteRefresh(unittest.TestCase):
    def setUp(self):
        test_scout_tasks.FieldTasks.setUp(self)
        self.vm.execute("""
            tracker=require("scout_tracker")
            local owner={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.scout_overlay={
                show=function(_,model) display=model;return true end,
                close=function() display=nil end}
            local now=0
            os.time=function() return now end
            snapshots=0
            local locks={inspect=function() return {held={}} end}
            local prefs={read=function() return settings end}
            package.loaded.roster={
                taskSnapshot=function() snapshots=snapshots+1;return raw end,
                scoutSnapshot=function(watch)
                    local light={monsters={},registered=raw.registered,pairSession=raw.pairSession}
                    for i,m in ipairs(raw.monsters) do
                        light.monsters[i]={id=m.id,kind=m.kind,party=m.party,reserve=m.reserve,
                            favorite=m.favorite,level=watch[m.id] and m.level}
                    end
                    return light
                end}
            function update()
                now=now+1
                tracker.tick(true,false,function() return false end,error,"right",prefs,locks,locks)
            end
            function start()
                assert(tracker.command("refresh",true,prefs,locks,locks,db,false,function() end))
                update()
                assert(snapshots==1 and display and #display.items>1)
                for _,item in ipairs(display.items) do assert(item.kind~=d) end
            end
        """)

    def test_new_adult_supersedes_whole_descendant_list_once(self):
        self.vm.execute("""
            start()
            -- With Mole DLC disabled Dragon Machine is an intermediate
            -- inside Cheiron's four-grandparent branch, not a shopping row.
            add("5",d,25)
            assert(#plan(false)==0)
            update()
            assert(not display and snapshots==2)
            for _=1,6 do update() end
            assert(not display and snapshots==2)
        """)

    def test_returned_juvenile_becomes_single_training_task_at_real_level(self):
        self.vm.execute("""
            local returned=add("5",d,2,true)
            start()
            returned.favorite=true
            returned.party=false
            update()
            assert(snapshots==1 and display)
            returned.protected,returned.favorite=false,false
            returned.level=8
            update()
            assert(snapshots==2 and #display.items==1)
            local item=display.items[1]
            assert(item.mode=="training" and item.uid=="5" and item.threshold==10 and item.reason=="Lv.8")
            returned.level=10
            update()
            assert(not display and snapshots==2)
        """)

    def test_equal_cost_preserves_order_and_does_not_replan_every_tick(self):
        self.vm.execute("""
            start()
            local original=tasks.read
            local first=display.items[1].kind
            local count=0
            for _,item in ipairs(display.items) do count=count+item.count end
            -- The existing route can also use this catch as a generic
            -- Material parent. Simulate an alternate recipe at that price.
            function tasks.read(...)
                local p,model=original(...)
                local item={kind="スライム",name="slime",mode="required",count=count-1,location=""}
                model.routeNotice.sections={{portraitKind=goal,members={item}}}
                model.scoutClaims.fullSections=nil
                return p,model
            end
            add("5",d,15)
            for _=1,5 do update() end
            assert(snapshots==2 and display.items[1].kind==first)
            local remaining=0
            for _,item in ipairs(display.items) do remaining=remaining+item.count end
            assert(remaining==count-1)
            tasks.read=original
            add("6",d,25)
            update()
            assert(snapshots==3 and not display)
        """)

    def test_no_rescan_for_ordinary_leaf_or_unrelated_copy_and_blocked_cap(self):
        self.vm.execute("""
            settings.wantedIgnoreLimits=false
            local blocked=add("5",d,30,true)
            blocked.plus=100
            start()
            local leaf=display.items[1].kind
            blocked.party,blocked.protected=false,false
            add("6",leaf,20)
            add("7","スライム",20)
            for _=1,4 do update() end
            assert(snapshots==1 and display)
        """)
