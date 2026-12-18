"""Portable custom builds. No player identifiers or saved monsters."""
import json
from pathlib import Path
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class CustomRegression(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute('package.path=scripts.."/?.lua;"..package.path')

    def test_replay_incident_profiles_and_verify_the_recovered_targets(self):
        cases = json.loads(Path(__file__).with_name("custom_team_cases.json").read_text("utf8"))
        self.assertEqual((len(cases), sum(len(c["slots"]) for c in cases.values())), (150, 435))
        self.assertEqual(sum(bool(c["failed"]) for c in cases.values()), 60)
        self.assertEqual(sum(len(c["failed"]) for c in cases.values()), 79)
        self.vm.globals().tools = (Path(__file__).resolve().parents[1] / "tools").as_posix()
        self.vm.execute('package.path=package.path..";"..tools.."/?.lua"')
        run = self.vm.eval("""
          function(kind,size,focus,second,skills)
            local band=require("build_seed_band")
            local rank=assert(require("build_limits").rank(kind))
            local goal={species=kind,size=size,focus=focus,secondary=second,skills=skills}
            local p={buildMaxPlus=true,buildSeedMode="best",builds={goal},
                buildCaps={{key=kind,rank=rank,cap=require("synthesis_priorities").cap(rank)}}}
            local s={input={parentContext={policy=p}},raw={nativeRoster=true,pairSession="test"}}
            assert(band.prepare(s,math.huge))
            local row,key=band.reference(p,1)
            assert(row,kind)
            local lo,hi=require("build_seed_replay").range(key,row)
            assert(lo==row.low and hi==row.high)
            require("seed_routes").check(goal,row)
            assert(band.accepts(p,1,0) and band.accepts(p,1,hi) and not band.accepts(p,1,hi+1))
            p.buildSeedMode="strict"
            assert(band.accepts(p,1,0,0,0) and not band.accepts(p,1,1,1,1))
          end
        """)
        for key, case in cases.items():
            self.assertTrue(case["seed"] > 0)
            for slot in case["failed"] + case.get("extra", []):
                k, size, focus, second, skills = case["slots"][slot - 1]
                with self.subTest(team=key, slot=slot, species=k):
                    self.assertTrue(1 <= len(skills) <= 3 and len(set(skills)) == len(skills))
                    run(k, size, focus, second or None, self.vm.table_from(skills))

    def test_ordinary_intermediate_must_improve_only_after_verified_birth(self):
        self.vm.execute("""
            local cost,fits=23,false
            package.loaded.build_peak={family=function() return 1 end}
            package.loaded.build_dual={predict=function() return 7 end}
            package.loaded.build_inheritance={material=function()
                return {seedTotal=cost,plus=10,score=7}
            end}
            package.loaded.build_rework={freshFits=function() return fits end}
            local c=require('build_cycle')
            local a,b,m={id="a",kind="k"},{id="b",kind="x"},{id="c",kind="k"}
            local s={saveKey="save"}
            local g={species="k",focus=1,skills={"a"}}
            local p={builds={g,g},buildMaxPlus=true,buildSeedMode="best"}
            local r={buildSlot=1,buildTarget="k",buildFinal=true,intermediate=true}
            r.cycleReview=assert(c.review(s,p,r,a,b))
            assert(not c.repeats(s,p,1,m,b))
            c.birth(r,{id="c",kind="other"})
            assert(not c.repeats(s,p,1,m,b))
            c.birth(r,m)
            assert(c.repeats(s,p,1,b,m) and not c.repeats(s,p,1,a,b))
            assert(not c.repeats(s,p,2,m,b) and not c.repeats({saveKey="alt"},p,1,m,b))
            g.secondary=2
            assert(not c.repeats(s,p,1,m,b))
            g.secondary=nil
            fits=true
            assert(not c.repeats(s,p,1,m,b))
            fits=false
            cost=22
            assert(not c.repeats(s,p,1,m,b))
            r.seedStep=1
            assert(not c.review(s,p,r,a,b))
        """)

    def test_item_order_avoids_discarding_live_stats(self):
        self.vm.execute("""
            local g=require("build_growth")
            local p=require("build_peak")
            local hit
            p.families=function() return {} end
            p.score=function() return 0 end
            p.limit=function(k,i,size,plus,score,nature)
                return size..nature==hit and 50 or 100
            end
            local db={species={k={rank="A"}}}
            local m={size="S",kind="k",personality="old",baseStats={100,90,80,70,60,50},level=100,plus=1}
            hit="Snew"
            assert(g.itemOrder(m,db,"L","new")=="L")
            hit="Lold"
            assert(g.itemOrder(m,db,"L","new")=="new")
            m.baseStats[6]=nil
            assert(not g.itemOrder(m,db,"L","new"))
        """)

    def test_one_nature_per_birth_bounds_all_six_stats_together(self):
        self.vm.globals().tools = (Path(__file__).resolve().parents[1] / "tools").as_posix()
        self.vm.execute("""
            package.path=package.path..";"..tools.."/?.lua"
            for _,t in ipairs({{"おどるほうせき","L",5,4,55,65},{"チンチロむし","S",3,5,24,30}}) do
                local k,s,x,y=table.unpack(t)
                local r=assert(require("build_seed_custom").solve(k,s,x,y))
                assert(r.low==t[5] and r.high==t[6])
                require("seed_routes").check({species=k,size=s,focus=x,secondary=y},r)
            end
        """)

    def test_distribution_is_conditional_and_uses_catalog_ids(self):
        self.vm.execute("""
            local path=require("scout_path")
            for _,event in ipairs({"Vジャンキーマ","ファミリナイト","コロコロゴン","てれびあん",
                "ギルティバブル","やみつきサタン","よくぼうキャット"}) do
                local db={species={x={catalogId=event,name="test"}}}
                local title,action=path.giftHint(db,"x")
                assert(title and action and path.gift({db=db},"x"))
                assert(not path.giftHint(db,"missing"))
            end
        """)


    def test_randomized_temporary_caps_against_both_orders(self):
        self.vm.execute("""
            math.randomseed(140257)
            local g=require("build_growth")
            local peak=require("build_peak")
            local natures=require("build_birth").natures
            local catalog={}
            for _,s in pairs(require("species_recipes").species) do catalog[#catalog+1]=s end
            table.sort(catalog,function(x,y) return x[1]<y[1] end)
            local db={species={}}
            for _,s in ipairs(catalog) do db.species[s[1]]={rank=s[3]} end
            local a,b,n=0,0,0
            local function ancestor() return catalog[math.random(#catalog)][1] end
            for _,s in ipairs(catalog) do
                local rank=assert(require("build_limits").rank(s[1]))
                for pass=1,12 do
                    local size=pass%2==0 and "S" or "L"
                    local nature=natures[math.random(#natures)]
                    local old
                    repeat old=natures[math.random(#natures)] until nature~=old
                    local m={kind=s[1],baseStats={},plus=math.random(0,require("synthesis_priorities").cap(rank)),
                        size=size=="S" and "L" or "S",personality=old,level=pass%3==0 and 1 or 100,
                        parents={ancestor(),ancestor()},grandparents={ancestor(),ancestor(),ancestor(),ancestor()}}
                    local function limit(i,z,t)
                        local score=peak.score(i,m.parents,m.grandparents)
                        return assert(peak.limit(s[1],i,z,m.plus,score,t))
                    end
                    for i=1,6 do m.baseStats[i]=math.random(1,limit(i,m.size,old)) end
                    local function outcome(z,t)
                        local seeds,gap=0,0
                        for i=1,6 do
                            local cap=limit(i,size,nature)
                            local v=math.min(m.baseStats[i],limit(i,z,t),cap)
                            local grown=0
                            if m.level==1 then grown=cap*(50+3*(rank-1))*(i==1 and 4 or 5)//500 end
                            local need=math.max(0,cap-v-grown)
                            seeds,gap=seeds+math.ceil(need/3),gap+need
                        end
                        return seeds,gap
                    end
                    local s1,g1=outcome(size,old)
                    local s2,g2=outcome(m.size,nature)
                    local first=g.itemOrder(m,db,size,nature)
                    if s1<s2 or s1==s2 and g1<g2 then a=a+1;assert(first==size)
                    elseif s2<s1 or s1==s2 and g2<g1 then b=b+1;assert(first==nature)
                    else assert(first==nil) end
                    n=n+1
                end
            end
            assert(n==6960 and a>0 and b>0)
        """)
