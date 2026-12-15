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
            package.loaded.catalog={speciesOnly=function() return db end}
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
            tracker.invalidate()
            refresh()
            tracker.useDefault(true)
            update(true)
            expect(display,d,1)
            assert(snapshots==1)
            raw.pairSession="new-session"
            add("done",d,30)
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
