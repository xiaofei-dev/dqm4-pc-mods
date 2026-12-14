"""Ordinary inheritance must not silently displace an approved route step."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RoutePinTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            apply=require('species_routes').apply
            local roster={}
            snapshot={pairs={},parentContext={originalById=roster}}
            info={held={},rows={}}
            function offer(a,child,skill,target)
                local b=a..'2'
                roster[a]={skills={skill}}
                roster[b]={skills={}}
                table.insert(snapshot.pairs,{a=a,b=b,children={{species=child}}})
                if target then
                    table.insert(info.rows,{a=a,b=b,species=child,wantedTarget=target})
                end
            end
            offer('pin','Flame',{id='Wind'},'Slime')
            offer('second','Machine','Steel','Chiron')
            offer('competing','Knight','Wind')
            offer('free','Dragon','Water')
            planner={plan=function(rest)
                assert(#rest.pairs==2 and rest.previousParents.pin and rest.previousParents.second)
                local rows={}
                for _,e in ipairs(rest.pairs) do
                    rows[#rows+1]={a=e.a,b=e.b,species=e.children[1].species}
                end
                return rows
            end}
            -- Simulate the final-talent guard dropping just one approved pin
            -- when an ordinary pair competes to inherit the same talent.
            calls=0
            function planner.subset(context,rows)
                assert(context==snapshot)
                calls=calls+1
                local competing=false
                for _,r in ipairs(rows) do
                    if r.a=='competing' then competing=true end
                end
                if calls>1 and failRetry then return nil,'preview failed' end
                local verified={}
                for _,r in ipairs(rows) do
                    if r.a~='pin' or (not competing and not rejectPin) then
                        verified[#verified+1]={a=r.a,b=r.b,species=r.species,
                            wantedTarget=r.wantedTarget,skills={'review-'..calls}}
                    end
                end
                return verified,#rows-#verified
            end
        """)

    def test_conflict_rechecks_both_pins_and_keeps_unrelated_pair(self):
        self.vm.execute("""
            local rows=assert(apply(snapshot,info,planner))
            assert(calls==2 and #rows==3 and snapshot.withheld==1)
            assert(rows[1].wantedTarget=='Slime' and rows[1].species=='Flame')
            assert(rows[2].wantedTarget=='Chiron' and rows[2].species=='Machine')
            assert(rows[3].a=='free' and not rows[3].wantedTarget)
            for _,r in ipairs(rows) do assert(r.skills[1]=='review-2') end
        """)

    def test_recheck_error_aborts_the_batch(self):
        self.vm.execute("""
            failRetry=true
            local rows,why=apply(snapshot,info,planner)
            assert(not rows and why=='preview failed' and calls==2)
        """)

    def test_failed_pin_cannot_bypass_final_talent_guard(self):
        self.vm.execute("""
            rejectPin=true
            local rows=assert(apply(snapshot,info,planner))
            assert(calls>1 and #rows==1 and rows[1].wantedTarget=='Chiron')
            assert(rows[1].skills[1]=='review-'..calls and snapshot.withheld==3)
        """)
