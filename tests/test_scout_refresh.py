"""Check the field-only coroutine boundary, including overlapping roster edits."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ScoutRefreshTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            require('synth_locale').set('zh-Hans')
            tracker=require('scout_tracker')
            now,stamp,world,controller=100,42,1,2
            time,valid,calls,shown,errors=0,true,0,0,0
            os.time=function() return now end
            os.clock=function() time=time+0.002;return time end
            local alive=function() return true end
            local w={GetAddress=function() return world end,IsValid=alive}
            local owner={GetWorld=function() return w end,GetAddress=function() return controller end,IsValid=alive}
            package.loaded.UEHelpers={GetPlayerController=function() return owner end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.roster={taskCurrent=function(t) return valid and t=='snapshot' end}
            package.loaded.scout_tasks={read=function(_,_,_,_,_,_,_,_,pulse)
                calls=calls+1
                local generation=stamp
                pulse()
                if fail then error('transient') end
                pulse()
                return {search={raw={}}},{},'snapshot',generation
            end}
            tracker.remember=function() shown=shown+1 end
            local prefs={read=function() return {generation=stamp} end}
            function step(show)
                local reads={}
                tracker.tick(show~=false,true,function() return hub end,
                    function() errors=errors+1 end,1,prefs,nil,nil,reads)
                return reads.busy
            end
            function begin()
                tracker.invalidate()
                assert(step() and tracker.refreshing())
                assert(step() and tracker.refreshing())
            end
            function finish()
                for i=1,8 do if not tracker.refreshing() then return end;step() end
                error('refresh did not settle')
            end
        """)

    def test_publish_only_after_live_recheck(self):
        self.vm.execute("""
            begin()
            assert(calls==1 and shown==0)
            assert(step() and step() and shown==0)
            assert(step() and shown==1 and not tracker.refreshing() and errors==0)
        """)

    def test_changed_snapshot_or_context_is_never_published(self):
        for action in ("valid=false", "stamp=43", "world=2", "controller=3",
                       "require('synth_locale').set('en')", "hub=true", "step(false)"):
            with self.subTest(action=action):
                self.vm.execute("shown=0;begin();" + action + """;finish()
                    assert(shown==0 and errors==0)
                    hub=false;valid=true;now=now+2;step();finish()
                    assert(shown==1 and errors==0)
                """)

    def test_retry_when_roster_changes_during_read(self):
        self.vm.execute("""
            fail=true;begin();finish()
            assert(shown==0 and errors==1 and not step())
            now=now+1;step();finish()
            assert(calls==2 and errors==1 and shown==0)
            fail=false;now=now+1;step();finish()
            assert(calls==3 and errors==1 and shown==1)
        """)

    def test_birth_or_manual_request_supersedes_worker(self):
        self.vm.execute("""
            begin();tracker.born()
            assert(not tracker.refreshing())
            begin();tracker.command('toggle',false)
            assert(not tracker.refreshing())
            begin();tracker.reset()
            assert(not tracker.refreshing() and not step() and shown==0)
        """)

    def test_team_change_after_submission_directs_user_to_history(self):
        self.vm.execute("""
            local f=require('native_feedback')
            local before=f.report('parent is on a team')
            local after=f.report('unexpected team change during birth')
            assert(after~=before and after==f.report('could not read team slots during birth'))
        """)
