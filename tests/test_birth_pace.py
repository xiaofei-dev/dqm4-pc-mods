"""Exercise the short, actor-local fade window without a running game."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class BirthPaceTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            pace=require('birth_pace')
            function object(id,parent)
                local o={id=id,world=parent}
                function o:IsValid() return not self.stale end
                function o:GetAddress() return self.id end
                function o:GetWorld() return self.world end
                return o
            end
            function fade(id,parent,base)
                local actor=object(id,parent)
                actor.path='/Game/Test.Map:PersistentLevel.UIFadeActor_'..id
                actor.rate=base or 1
                actor.writes=0
                function actor:HasAnyFlags(mask)
                    assert(mask==0x30)
                    return self.template==true
                end
                function actor:GetFullName() return (self.class or 'UIFadeActor')..' '..self.path end
                return setmetatable(actor,{
                    __index=function(t,key)
                        if key=='CustomTimeDilation' then return t.rate end
                    end,
                    __newindex=function(t,key,value)
                        if key~='CustomTimeDilation' then rawset(t,key,value);return end
                        t.rate=value
                        t.writes=t.writes+1
                        if value>1 and t.errorOnWrite then error('setter failed') end
                    end})
            end
            world=object(12)
            world.TimeDilation,world.CustomTimeDilation=1,1
            pc=object(3,world)
            pc.CustomTimeDilation=1
            own,other=fade(4,world),fade(5,object(14))
            actors={other,own}
            finds,paths=0,0
            function FindAllOf(name)
                assert(name=='UIFadeActor')
                finds=finds+1
                return actors
            end
            function StaticFindObject(path)
                paths=paths+1
                for _,a in ipairs(actors) do if a.path==path then return a end end
            end
        """)

    def test_one_local_actor_and_no_global_or_repeated_lookups(self):
        self.vm.execute("""
            assert(not pace.tick(pc,12,0) and finds==0)
            assert(pace.begin(pc,12,1) and own.rate==3 and own.writes==1)
            for i=1,200 do assert(pace.tick(pc,12,1+i*0.016)) end
            assert(pace.begin(pc,12,4.4) and own.rate==3)
            assert(finds==1 and paths==1 and own.writes==1)
            assert(not pace.tick(pc,12,4.5))
            assert(own.rate==1 and own.writes==2 and paths==2)
            assert(other.rate==1 and other.writes==0)
            assert(world.TimeDilation==1 and world.CustomTimeDilation==1 and pc.CustomTimeDilation==1)
            pace.reset()
            assert(own.writes==2 and finds==1)
        """)

    def test_decline_other_owners_unknown_types_and_ambiguous_actors(self):
        self.vm.execute("""
            for _,rate in ipairs({0,0.5,2,3,math.huge,0/0}) do
                own.rate=rate
                assert(not pace.begin(pc,12,0) and own.writes==0)
            end
            own.rate=1
            actors[3]=fade(6,world)
            assert(not pace.begin(pc,12,0) and actors[3].writes==0)
            actors[3]=nil
            own.template=true
            assert(not pace.begin(pc,12,0))
            own.template=false
            own.class='MatingDirectionRoot'
            assert(not pace.begin(pc,12,0))
            own.class=nil
            world.NetDriver=object(17)
            assert(not pace.begin(pc,12,0))
            world.NetDriver=nil
            assert(not pace.begin(pc,14,0) and other.writes==0)
            StaticFindObject=function() return nil end
            assert(not pace.begin(pc,12,0) and own.writes==0)
        """)

    def test_cleanup_on_cancel_owner_change_or_unexpected_timer(self):
        self.vm.execute("""
            assert(pace.begin(pc,12,0))
            pace.reset()
            assert(own.rate==1)
            assert(pace.begin(pc,12,0))
            pc.world=object(14)
            assert(not pace.tick(pc,12,1) and own.rate==1)
            pc.world=world
            assert(pace.begin(pc,12,0))
            assert(not pace.tick(object(8,world),12,0.5) and own.rate==1)
            assert(pace.begin(pc,12,0))
            world.NetDriver=object(18)
            assert(not pace.tick(pc,12,1) and own.rate==1)
            world.NetDriver=nil
            assert(pace.begin(pc,12,10))
            assert(not pace.tick(pc,12,9.5) and own.rate==1)
            assert(pace.begin(pc,12,0))
            pc.GetWorld=function() error('teardown') end
            assert(not pace.tick(pc,12,1) and own.rate==1)
        """)

    def test_does_not_overwrite_another_rate_or_recycled_path(self):
        self.vm.execute("""
            assert(pace.begin(pc,12,0))
            own.rate=0.9
            pace.reset()
            assert(own.rate==0.9 and own.writes==1)
            own.rate=1
            assert(pace.begin(pc,12,0))
            local replacement=fade(90,world,3)
            replacement.path=own.path
            actors={replacement}
            local weak=setmetatable({own},{__mode="v"})
            own=nil
            collectgarbage('collect')
            assert(not weak[1])
            pace.reset()
            assert(replacement.rate==3 and replacement.writes==0)
        """)

    def test_failures_leave_the_normal_batch_path_available(self):
        self.vm.execute("""
            own.errorOnWrite=true
            assert(not pace.begin(pc,12,0) and own.rate==1)
            own.errorOnWrite=false
            assert(pace.begin(pc,12,0))
            StaticFindObject=function() error('path unavailable') end
            pace.reset()
            assert(own.rate==1 and finds==3)
            assert(not pace.begin(pc,12,0))
            FindAllOf=nil
            assert(not pace.begin(pc,12,0))
            assert(not pace.tick(pc,12,0))
        """)
