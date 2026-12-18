"""A positive floor can exclude a cheaper result, never approve a cost."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedFloor(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            floor=require("build_seed_floor")
            peak=require("build_peak")
        """)

    def test_all_species_both_sizes_and_each_primary(self):
        self.vm.execute("""
            local n,positive,affected=0,0,0
            for _,s in pairs(require('species_recipes').species) do
                local found=false
                for _,size in ipairs({'S','L'}) do
                    for stat=1,6 do
                        local price=floor.model(s[1],size,stat)
                        n=n+1
                        assert(math.type(price)=='integer' and price>=0)
                        assert(price==floor.model(s[1],size,stat))
                        if price>0 then positive=positive+1; found=true end
                    end
                end
                if found then affected=affected+1 end
            end
            assert(n==6960 and positive>affected and affected>100)
        """)

    def test_each_goal_has_an_independent_floor(self):
        self.vm.execute("""
            local kind="メタルスライム"
            assert(floor.model(kind,"S",2)==1)
            assert(floor.model(kind,"S",2,5)==8)
            assert(floor.model(kind,"S",4,5)==20)
            assert(floor.model(kind,"S",5)==0)
            assert(floor.model("ゴールデンスライム","S",6)==0)
            assert(floor.model("ドラキー","S",5)==3)
            assert(floor.model("スキッパー","L",4)==74)
            assert(floor.model("スキッパー","S",4)==47)
            assert(floor.model("スキッパー","S",4,4)==0)
            assert(floor.model("unknown","S",4)==0)
            assert(floor.model(kind,"S",7)==0)
            assert(floor.model(kind,nil,2)==0)
        """)

    def test_live_binding_and_incomplete_policy(self):
        self.vm.execute("""
            local k="メタルスライム"
            local spec={species="alias",focus=2,size="S",secondary=5}
            local cap={key=k,rank=3,cap=10}
            local p={builds={spec},buildMaxPlus=true,buildCaps={cap}}
            assert(floor.minimum(p,1)==0)
            p.buildFamilies=peak.families({species={alias={catalogId=k}}})
            assert(floor.minimum(p,1)==8 and floor.minimum(p,2)==0)
            p.buildMaxPlus=false
            assert(floor.minimum(p,1)==0)
            p.buildMaxPlus=true
            cap.cap=9
            assert(floor.minimum(p,1)==0)
            cap.cap=10
            cap.key="ドラキー"
            assert(floor.minimum(p,1)==0)
            cap.key=k
            spec.bridgeKind=k
            assert(floor.minimum(p,1)==0)
        """)
