"""Check the real batch entry and cleanup with a simulated local world."""
import unittest

import test_synthesis_handoff


CLOCK = r"""
    function obj(id)
        return {id=id,IsValid=function(self) return not self.stale end,
            GetAddress=function(self) return self.id end}
    end
    pc=require('UEHelpers').GetPlayerController()
    pc.IsValid=function(self) return not self.stale end
    pc.GetAddress=function() return 10 end
    world=obj(1)
    pc.GetWorld=function() return world end
    world.PersistentLevel=obj(2)
    settings=obj(3)
    world.PersistentLevel.WorldSettings=settings
    settings.GetFullName=function() return 'WorldSettings /Game/World.World:PersistentLevel.WorldSettings' end
    settings.TimeDilation=1
    function StaticFindObject(path)
        assert(path=='/Game/World.World:PersistentLevel.WorldSettings')
        return settings
    end
    speed,writes=1,0
    setmetatable(settings,{
        __index=function(_,k)
            if k=='DemoPlayTimeDilation' then return speed end
        end,
        __newindex=function(t,k,v)
            if k~='DemoPlayTimeDilation' then rawset(t,k,v);return end
            writes=writes+1
            speed=v
            if writeError then writeError=false;error('lost acknowledgment') end
        end
    })
    function restored()
        assert(not require('batch_clock').active())
        assert(speed==1 and settings.TimeDilation==1)
    end
"""


class BatchClockTests(unittest.TestCase):
    def setUp(self):
        self.handoff=test_synthesis_handoff.SynthesisHandoffTests()
        self.addCleanup(self.handoff.doCleanups)

    def birth(self):
        return self.handoff.birth_fixture(True, CLOCK)

    def test_normal_completion_one_clock_for_all_pairs(self):
        self.birth().execute(r"""
            assert(speed==5 and writes==1 and text:find("5×",1,true),text)
            local post=boundController.postBirth
            local fade=require('birth_pace')
            local fadeCalls=0
            fade.begin=function() fadeCalls=fadeCalls+1 end
            boundController.postBirth=function(...)
                boundController.postBirth=post
                return 'cinematic_skipped'
            end
            for i=1,2 do tick() end
            assert(speed==5 and writes==1 and fadeCalls==0)
            for i=1,40 do
                if commits==2 then break end
                tick()
            end
            assert(commits==2 and births==1 and writes==1 and speed==5,text)
            advance(2)
            assert(commits==births and births==2 and writes==2,text)
            restored()
        """)

    def test_no_speed_change_while_reviewing_or_waiting_for_input(self):
        vm=self.handoff.fixture()
        vm.execute(CLOCK)
        vm.execute(r"""
            setFast(true,true)
            held=true; begin(); advance(0); advance(4)
            assert(writes==0 and steps==0)
            advance(6)
            assert(writes==0 and commits==nil)
            restored()
        """)

    def test_stop_or_manual_prompt_releases_before_verification(self):
        for action in ("keys[8]()", "setFast(true,false)", "setFast(false,true)",
                       "now=9; tick()", "boundController.postBirth=function() return 'need_player' end; tick(); tick()"):
            with self.subTest(action=action):
                vm=self.birth()
                vm.execute("post=boundController.postBirth; assert(speed==5)")
                vm.execute(action)
                vm.execute(r"""
                    restored()
                    boundController.postBirth=post
                    for i=1,10 do advance(now+0.1) end
                    assert(commits==births and births>=1 and writes==2,text)
                    restored()
                """)

    def test_abort_cannot_leave_the_world_running_at_5x(self):
        for action in ("unload()", "setFast(true,true,false)",
                       "world.NetDriver=obj(4); tick()",
                       "pc.GetWorld=function() return obj(20) end; tick()",
                       "require('modhub.client').tick=function() error('hub failure') end; tick()",
                       "boundController.postBirth=function() error('driver failure') end; tick(); tick()"):
            with self.subTest(action=action):
                vm=self.birth()
                vm.execute("assert(speed==5)")
                vm.execute(action)
                vm.execute("restored(); assert(writes==2)")

    def test_ignores_connected_world_and_other_speed_owners(self):
        vm=self.handoff.fixture()
        vm.execute(CLOCK)
        vm.execute(r"""
            local clock=require('batch_clock')
            world.NetDriver=obj(11)
            assert(not clock.begin(pc,1))
            world.NetDriver=nil
            settings.TimeDilation=2
            assert(not clock.begin(pc,1))
            settings.TimeDilation=1
            speed=1.5
            assert(not clock.begin(pc,1))
            assert(speed==1.5 and writes==0)
            speed=1
            assert(clock.begin(pc,1))
            speed=2
            assert(not clock.tick(pc,1))
            assert(speed==2 and writes==1)
            speed=1
            assert(clock.begin(pc,1))
            settings.TimeDilation=2
            assert(not clock.tick(pc,1))
            assert(settings.TimeDilation==2 and speed==1)
        """)

    def test_write_failure_and_disappearing_controller_use_safe_restore(self):
        vm=self.handoff.fixture()
        vm.execute(CLOCK)
        vm.execute(r"""
            local clock=require('batch_clock')
            writeError=true
            assert(not clock.begin(pc,1))
            restored()
            assert(clock.begin(pc,1))
            pc.stale=true
            local find=StaticFindObject
            StaticFindObject=function() return obj(200) end
            assert(not clock.tick(pc,1))
            assert(not clock.active() and speed==5)
            StaticFindObject=find
            clock.tick(nil,nil)
            restored()
        """)
