"""Live profile repricing is advisory and must fail closed."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedFrontier(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            frontier=require("build_seed_frontier")
            inherit=require("build_inheritance")
            inherit.cost=function() error("selection must not recurse into the admission policy") end
            goal={species="さまようよろい",size="S",focus=6,skills={"A","B","C"}}
            p={builds={goal},buildCaps={{key=goal.species,rank=2,cap=5}},
                buildMaxPlus=true,buildSeedMode="best",minLevel=60,maxPlus=99}
            function adult(id,kind,other,plus,size,nature,stats)
                local a=id=="a"
                return {id=id,kind=kind,size=size,level=100,plus=plus,personality=nature,
                    parents={kind,other},grandparents={kind,a and "ゴールデンスライム" or "メタルスライム",other,"ドラキー"},
                    protected=false,unspent=20,skills={{id="A",points=0},{id=a and "B" or "C",points=0}},
                    baseStats=stats}
            end
            a=adult("a","スライムナイト","ナスビナーラ",5,"L","冷静",{1702,567,574,586,378,748})
            d=adult("d","たけやりへい","わたぼう",3,"S","人情家",{1405,210,483,601,510,512})
            function price() return frontier.select(p,1,{a,d}) end
            function check(low,high,minimum)
                local v=assert(price())
                assert(v.low==low and v.high==high and v.floor==minimum)
                assert(v.optimisticLow==low and v.optimisticHigh==high)
                assert(v.a=="a" and v.b=="d" and v.assumesAdjustments)
            end
        """)

    def test_planner_binds_the_best_supported_range_per_template(self):
        self.vm.execute("""
            local band=require("build_seed_band")
            local policy=require("parent_policy")
            assert(not band.ceiling(p,1))
            policy.bindBuilds(p,{a,d})
            assert(band.target(p,1).low==9 and band.ceiling(p,1)==11)
            assert(band.accepts(p,1,9) and band.accepts(p,1,11) and not band.accepts(p,1,12))
            -- A new scan consumes the parents but must not move the goal.
            policy.bindBuilds(p,{})
            assert(band.ceiling(p,1)==11 and band.rank(p,1,9)==band.rank(p,1,11))
            assert(band.rank(p,1,0)<band.rank(p,1,9))
            goal.size="L"
            assert(not band.ceiling(p,1))
            goal.size="S"
            goal.species,goal.focus="スキッパー",4
            p.buildCaps[1]={key=goal.species,rank=1,cap=3}
            a=adult("a","いっかくうさぎ","ナスビナーラ",3,"L","負けず嫌い",{1562,457,402,615,592,315})
            d=adult("d","おおめだま","からくりエッグ",3,"L","負けず嫌い",{1620,529,394,659,457,323})
            policy.bindBuilds(p,{a,d})
            assert(band.target(p,1).low==51 and band.ceiling(p,1)==53)
            assert(band.accepts(p,1,53) and not band.accepts(p,1,54))
            p.buildSeedMode="strict"
            assert(not band.ceiling(p,1) and not band.accepts(p,1,1,1,1))
        """)

    def test_nonmetal_fixed_recipes_and_retention(self):
        self.vm.execute("""
            check(9,11,8)
            goal.species,goal.focus="スキッパー",4
            p.buildCaps[1]={key=goal.species,rank=1,cap=3}
            assert(not price())
            a=adult("a","いっかくうさぎ","ナスビナーラ",3,"L","負けず嫌い",{1562,457,402,615,592,315})
            d=adult("d","おおめだま","からくりエッグ",3,"L","負けず嫌い",{1620,529,394,659,457,323})
            check(51,53,47)
            goal.species,goal.focus="ドラキー",5
            p.buildCaps[1].key=goal.species
            a=adult("a","ドラキー","メタルスライム",3,"L","猪突猛進",{1515,489,423,288,888,449})
            d=adult("d","ワンワンダック","ナスビナーラ",3,"L","猪突猛進",{1646,285,520,360,686,353})
            check(55,57,3)
        """)

    def test_the_same_parents_must_be_in_their_own_efficient_range(self):
        self.vm.execute("""
            a.baseStats[4]=582
            local v=assert(price())
            assert(v.low==10 and v.high==11 and v.optimisticLow==9 and v.optimisticHigh==11)
            a.baseStats[6]=1
            local bad=inherit.project(goal,a,d,p,1)
            assert(bad.seedTotal>11 and not price())
            assert(a.baseStats[4]==582 and a.baseStats[6]==1)
            a.baseStats[6]=748
            assert(price().low==10)
        """)

    def test_policy_and_inventory_are_not_mutated(self):
        self.vm.execute("""
            p.reworkItems={[1]={observed=true,nature=false,size=false}}
            p.buildAutoSize,p.buildAutoNature=false,false
            goal.fresh="saved"
            check(9,11,8)
            assert(not p.buildAutoSize and not p.buildAutoNature and not p.reworkItems[1].nature)
            assert(goal.fresh=="saved" and goal.skills[3]=="C")
            p.buildSeedMode="strict"
            assert(not price())
            p.buildSeedMode="best"
            goal.focus=3
            assert(not price())
        """)

    def test_stale_or_protected_individuals_do_not_price_a_band(self):
        self.vm.execute("""
            for _,field in ipairs({"buildUnavailable","buildAncestry","materialClaims","bridgeHolds",
                "buildLocks","buildAnchors","blockedParents"}) do
                p[field]={a=2}
                assert(not price(),field)
                p[field]=nil
            end
            for _,field in ipairs({"completed","completionUnverified","protected","stale"}) do
                a[field]=true
                assert(not price(),field)
                a[field]=false
            end
            p.protectTeam,a.party=true,true
            assert(not price())
            a.party=false
            p.protectFavorite,d.favorite=true,true
            assert(not price())
            d.favorite=false
            a.level=99
            assert(not price())
            a.level=100
            p.maxPointGap,d.unspent=0,21
            assert(not price())
            d.unspent=20
            p.thresholds={A=2}
            assert(not price())
            p.thresholds=nil
            assert(not frontier.select(p,1,{a,d,d}))
            check(9,11,8)
            d.skills[2].id="other"
            assert(not price())
            d.skills[2].id="C"
            d.parents[2]=a.kind
            assert(not price())
        """)

    def test_better_cheaper_or_narrower_is_order_independent(self):
        self.vm.execute("""
            local c=setmetatable({id="c",baseStats={table.unpack(a.baseStats)}},{__index=a})
            c.baseStats[4]=582
            for _,pool in ipairs({{d,c,a},{a,d,c},{c,a,d}}) do
                local v=assert(frontier.select(p,1,pool))
                assert(v.low==9 and v.high==11 and v.a=="a" and v.b=="d")
            end
            assert(frontier.better({low=8,high=10},{low=8,high=11}))
            assert(not frontier.better({low=8,high=11},{low=8,high=10}))
            assert(not frontier.better({low=8,high=11},{low=8,high=11}))
        """)

    def test_duplicate_profile_reuse_and_bounded_search(self):
        self.vm.execute("""
            local pool={a,d}
            local calls,project=0,inherit.project
            inherit.project=function(...) calls=calls+1;return project(...) end
            for i=1,200 do pool[#pool+1]=setmetatable({id="z"..i},{__index=d}) end
            assert(frontier.select(p,1,pool).low==9 and calls==2)
            for i=3,#pool do
                pool[i].baseStats={table.unpack(d.baseStats)}
                pool[i].baseStats[1]=1405-i
            end
            local ticks=0
            assert(not frontier.select(p,1,pool,function() ticks=ticks+1 end))
            assert(ticks>1)
        """)
