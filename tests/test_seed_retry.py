"""A forecast miss belongs only to the verified talent carrier and goal."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RetryEvidence(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts.."/?.lua;"..package.path
            reference={high=17}
            package.loaded.build_seed_band={reference=function() return reference end}
            package.loaded.build_peak={check=function(_,_,m) return {met=m.met} end}
            package.loaded.build_growth={reworkTarget=function(m)
                return {immediateSeedTotal=m.immediate,seedTotal=m.cost}
            end}
            cycle=require("build_cycle")
            goal={species="target",size="L",focus=2,secondary=1,skills={"a","b","c"}}
            policy={buildSeedMode="best",buildMaxPlus=true,builds={goal,goal}}
            raw={saveKey="file"}
            function born(a,id,cost,immediate,met)
                local m={id=id,kind="target",level=1,cost=cost,immediate=immediate,met=met~=false}
                local row={a=a,b="mate",species=m.kind,buildSlot=1,buildFinal=true}
                cycle.observe(raw,policy,row,m)
                return m
            end
            function retry(m)
                m.level=100
                return cycle.retryNotice(raw,policy,1,m)
            end
        """)

    def test_same_chain_across_batches_requires_two_bad_final_results(self):
        self.vm.execute("""
            local a=born("start","a",45)
            assert(not retry(a) and not retry(a))
            local transfer={a="another",b="a",buildSlot=1,seedStep=1,
                            buildRequired={a=true},species="intermediate"}
            cycle.observe(raw,policy,transfer,{id="middle",kind="intermediate"})
            local b=born("middle","b",45)
            assert(not cycle.retryNotice(raw,policy,1,b))
            local r=assert(retry(b))
            assert(r.retryNotice and r.body=="b" and r.detail:find("45 > 17",1,true))
            assert(not retry(a) and not cycle.retryNotice(raw,policy,2,b))
            assert(not cycle.retryNotice({saveKey="other"},policy,1,b))
            goal.fresh="retry"
            assert(not retry(b))
            goal.fresh=nil
            goal.secondary=3
            assert(not retry(b))
            goal.secondary=1
            b.completed=true
            assert(not retry(b))
            b.completed=nil
            b.cost=17
            assert(not retry(b))
        """)

    def test_improvement_siblings_items_and_changed_threshold(self):
        self.vm.execute("""
            born("start","a",45)
            assert(not retry(born("a","b",40)))
            assert(not retry(born("other","c",50)))
            assert(not retry(born("c","d",48,16)))
            assert(not retry(born("d","e",45)))
            assert(not retry(born("e","f",45,nil,false)))
            assert(not retry(born("f","g",45)))
            reference.high=18
            local h=born("g","h",45)
            assert(not retry(h))
            local j=born("h","j",46)
            assert(retry(j))
            reference.high=20
            assert(not retry(j))
        """)
