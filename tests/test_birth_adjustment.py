"""The Lv.1 route, policy, live item order and observed readbacks must agree."""
import json
from pathlib import Path
import unittest

import test_monster_builds


class BirthAdjustmentTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)

    def test_immediate_item_paths_keep_the_inherited_start(self):
        cases = json.loads(Path(__file__).with_name("seed_gap_cases.json").read_text("utf8"))
        check = self.vm.execute("""
            local birth=require("build_birth")
            local band=require("build_seed_band")
            local growth=require("build_growth")
            local peak=require("build_peak")
            local replay=require("build_seed_replay")
            return function(kind,size,focus,secondary)
                local rank=require("build_limits").rank(kind)
                db.species[kind]={name=kind,rank=("GFEDCBASX"):sub(rank,rank),innate="c"}
                local b=goal(kind,"a","b","c")
                b.size,b.focus,b.secondary=size,focus,secondary
                local p={builds={b},buildMaxPlus=true,buildSeedMode="best",
                    reworkItems={{nature=true,size=true,observed=true}}}
                require("build_roster").setCaps(p,db)
                local query={input={parentContext={policy=p}},raw={nativeRoster=true,pairSession="qa"}}
                assert(band.prepare(query,math.huge))
                local ref,key=band.reference(p,1)
                local tree={}
                assert(replay.range(key,ref,nil,tree)==ref.low)
                local last=tree.nodes[#ref.steps]
                local a,d=last.a,last.b
                local wanted=peak.targetNature(focus)
                local tests,hidden,preferBook=0,0,0
                for _,nature in ipairs(birth.natures) do
                    for _,side in ipairs({"high","low"}) do
                        local m=mon("child",kind,"a","b","c")
                        m.level,m.plus,m.size,m.personality=1,last.m.plus,birth.size(kind),nature
                        m.parents={a.kind,d.kind}
                        m.grandparents={a.parents[1],a.parents[2],d.parents[1],d.parents[2]}
                        local function limit(i)
                            return peak.limit(kind,i,m.size,m.plus,last.m.scores[i],m.personality)
                        end
                        local cost=0
                        m.baseStats={}
                        for i=1,6 do
                            local bonus=m.plus*(a.caps[i]+d.caps[i])//(2*limit(i))
                            local v=math.max(10,(a[side][i]+d[side][i])//4)+bonus
                            m.baseStats[i]=v
                            local final=last.m.caps[i]
                            local gain=final*(50+3*(rank-1))*(i==1 and 4 or 5)//500
                            cost=cost+(math.max(0,final-v-gain)+2)//3
                        end
                        local function read()
                            local before=table.concat(m.baseStats,",")
                            local g=assert(growth.project(m,db,b))
                            for i,r in ipairs(g.rows) do
                                assert(r.now==math.min(limit(i),m.baseStats[i]))
                                if r.now<m.baseStats[i] then hidden=hidden+1 end
                            end
                            assert(g.target.seedTotal==cost,nature)
                            local live=assert(growth.reworkTarget(m,p,1))
                            assert((live.immediateSeedTotal or live.seedTotal)==cost,nature)
                            assert(growth.trainingCost(m,p,1)==cost)
                            assert(table.concat(m.baseStats,",")==before)
                        end
                        read()
                        -- Over-cap starts are only useful for immediate
                        -- adjustments. Later reviews cannot recover them.
                        if m.baseStats[focus]>limit(focus) then
                            local raw=m.baseStats[focus]
                            for _,level in ipairs({2,100}) do
                                m.level=level
                                assert(growth.project(m,db,b).target.rows[focus].now<=limit(focus))
                            end
                            m.level=1
                            -- Model a different readback. No cached initial
                            -- value or route may overwrite measured losses.
                            m.baseStats[focus]=1
                            assert(growth.trainingCost(m,p,1)>cost)
                            m.baseStats[focus]=raw
                        end
                        local first=growth.itemOrder(m,db,size,wanted)
                        if first==wanted then preferBook=preferBook+1 end
                        local function apply(key)
                            if key==m.size or key==m.personality then return end
                            if key==size then m.size=key else m.personality=key end
                            for i=1,6 do m.baseStats[i]=math.min(m.baseStats[i],limit(i)) end
                            read()
                        end
                        apply(first==wanted and wanted or size)
                        apply(first==wanted and size or wanted)
                        assert(m.size==size and m.personality==wanted)
                        tests=tests+1
                    end
                end
                return tests,hidden,preferBook
            end
        """)
        for profile in ("166", "1176", "1383"):
            with self.subTest(profile=profile):
                count, hidden, books = check(*cases[profile][:4])
                self.assertEqual(count, 26)
                self.assertGreater(hidden, 0)
                if profile in ("166", "1176"):
                    self.assertGreater(books, 0)
