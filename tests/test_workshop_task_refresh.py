"""An enabled HUD follows saved changes, even when the player skips F6."""
import unittest

import test_scout_builds


class WorkshopTaskRefresh(unittest.TestCase):
    def setUp(self):
        test_scout_builds.BuildScouting.setUp(self)
        self.vm.execute("""
            local owner={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return field end}
            package.loaded.catalog={speciesOnly=function() return db end,
                skillKey=require("catalog").skillKey}
            package.loaded.scout_overlay={
                show=function(_,model) display=model;return true end,
                close=function() display=nil end}
            local now=1
            os.time=function() return now end
            function update(on,hub)
                now=now+1
                tracker.tick(on,true,function() return hub end,error,"right",prefs,locks,locks)
            end
            build(1,d,"t")
            field=true
        """)

    def test_edits_wait_for_the_field_and_coalesce_then_removal_stops_reads(self):
        self.vm.execute("""
            tracker.invalidate()
            update(false)
            field=false
            update(true)
            build(2,d,"t")
            tracker.invalidate()
            field=true
            update(true,true)
            assert(snapshots==0 and not display)
            update(true)
            expect(display,d,2)
            update(true)
            assert(snapshots==1)
            settings.builds={}
            tracker.invalidate()
            update(true);update(true)
            assert(snapshots==1 and not display and not tracker.remaining(raw,true))
        """)

    def test_preview_supersedes_reload_and_a_new_save_does_not_reuse_old_counts(self):
        self.vm.execute("""
            settings.builds[1].focus,settings.builds[1].size=3,'S'
            tracker.invalidate()
            refresh()
            tracker.useDefault(true)
            update(true)
            expect(display,d,1)
            assert(snapshots==1)
            raw.pairSession="new-session"
            local done=add("done",d,30)
            done.plus,done.size,done.personality=70,'S','勇敢'
            done.parents={d,'ドラゴンキッズ'}
            done.grandparents={d,'ドラゴンキッズ','ドラキー','ゾーマ'}
            update(true)
            assert(not display)
            update(true);update(true)
            assert(not display and snapshots==2)
        """)

    def test_enabling_overlay_restores_goals_without_showing_a_hidden_guide(self):
        self.vm.execute("""
            tracker.useDefault(true)
            update(false)
            assert(not display and snapshots==0)
            update(true)
            expect(display,d,1)
            assert(snapshots==1)
        """)

    def test_caught_secondary_talent_and_duplicate_carriers_are_repriced_once(self):
        self.vm.execute("""
            build(1,d,"donor")
            build(2,d,"donor")
            add("body1",d,40)
            add("body2",d,40)
            tracker.useDefault(true)
            update(true)
            expect(display,k,2)
            local a=add("a",s,14)
            a.skills={{id="other"},{id="donor"}}
            update(true);update(true)
            expect(display,k,1)
            expect(display,s,1,"a")
            assert(snapshots==2)
            local b=add("b",s,40)
            b.skills={{id="donor"}}
            update(true);update(true)
            assert(#display.items==1 and snapshots==3)
            expect(display,s,1,"a")
            a.level=29
            update(true)
            assert(not display and snapshots==3)
            -- A release and capture can keep the same species and total count.
            b.id,b.skills="c",{{id="other"}}
            update(true);update(true)
            expect(display,k,1)
            assert(#display.items==1 and snapshots==4)
            tracker.command("refresh",true,prefs,locks,locks,db,true,function() end,{raw=raw})
            update(true)
            expect(display,k,1)
        """)

    def test_protected_alternate_donor_rechecked_after_return_to_paddock(self):
        self.vm.execute("""
            build(1,d,"donor")
            add("body",d,40)
            tracker.useDefault(true)
            update(true)
            local m=add("picked",s,40,true)
            m.skills={{id="donor"}}
            update(true)
            expect(display,k,1)
            m.protected,m.party=false,false
            update(true);update(true)
            assert(not display and snapshots==3)
            m.favorite,m.protected=true,true
            update(true);update(true)
            expect(display,k,1)
            assert(snapshots==4)
        """)

    def test_hidden_field_refresh_does_not_keep_the_previous_talent_quantity(self):
        self.vm.execute("""
            settings.builds={}
            local function choose(target,count)
                local goal={target=target,copies=count,session=raw.pairSession}
                assert(tracker.command("refresh",false,prefs,locks,locks,db,true,function() end,
                    {raw=raw,setGoal=true,goal=goal}))
                update(false)
                assert(not display)
                return tracker.remaining(raw,true)
            end
            expect(choose("donor",1),k,1)
            expect(choose("donor",3),k,3)
            expect(choose("body",1),d,1)
            tracker.command("toggle",true,prefs,locks,locks,db,true,error)
            update(true)
            expect(display,d,1)
        """)

    def test_replacement_targets_follow_both_individuals_and_clear_when_ready(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            settings.generation=7
            local body=attackBody(add("body",d,40),67)
            local left,right=add("left",k,31),add("right",k,32)
            tracker.useDefault(true)
            update(true)
            local pair={a="left",b="right"}
            local r={replacement=pair,training={left=50,right=52}}
            local function sync(report)
                assert(tracker.seedTasks({raw=raw,prefsGeneration=7,buildReport={report}}))
                update(true)
            end
            sync(r)
            assert(#display.items==2)
            local levels={}
            for _,row in ipairs(display.items) do levels[row.uid]=row.threshold end
            assert(levels.left==50 and levels.right==52 and not levels.body)
            left.level=50
            update(true)
            assert(#display.items==1 and display.items[1].uid=="right")
            sync({pair=pair})
            for _,row in ipairs(display and display.items or {}) do assert(row.threshold~=52) end
        """)

    def test_checked_training_rechecks_once_at_the_estimate_and_drops_expired_holds(self):
        self.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t")
            settings.buildMaxPlus=true
            settings.generation=4
            local body=attackBody(add("body",d,40),67)
            local mate=add("mate",k,40)
            mate.parents={"ドラキー","ゾーマ"}
            tracker.useDefault(true)
            update(true)
            local function sync(generation,level)
                local r={condition={a=body.id,b=mate.id,estimated=true},training={[mate.id]=level}}
                tracker.seedTasks({raw=raw,prefsGeneration=generation,buildReport={r}})
                update(true)
            end
            sync(4,58)
            assert(display.items[1].uid=="mate" and display.items[1].threshold==58)
            sync(3,77)
            assert(display.items[1].threshold==58)
            mate.level=57
            update(true);update(true)
            assert(display.items[1].reason=="Lv.57" and snapshots==1)
            -- A checkpoint calls for one fresh stat read, even well below Lv.100.
            mate.level=58
            update(true);update(true)
            assert(not display and snapshots==2)
            sync(4,64)
            assert(display.items[1].threshold==64 and display.items[1].reason=="Lv.58")
            mate.id="replacement"
            update(true);update(true)
            assert(not display and snapshots==3)
        """)
