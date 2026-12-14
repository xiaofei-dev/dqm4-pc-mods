"""Parent cap advice for real multi-generation routes in the final preview."""
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class TrainingWindowTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            facts=require('species_recipes').species
            graph=require('species_route_graph')
            feasibility=require('species_feasibility')
            routes=require('species_routes')
            db={species={}}
            for _,s in pairs(facts) do db.species[s[1]]={rank=s[3]} end
            function prepare(level,cap)
                local c={g=graph.build(db),level=level,cap=cap,scan={db=db},live={},ancestry={},owned={}}
                for j,i in ipairs(pool) do
                    c.live[j]={id=j,kind=facts[i][1],level=50,plus=0}
                end
                local proof={}
                target=facts[576][1]
                f=feasibility.analyze(c,{target},proof)[target]
                d={ready=1,remaining=25,missing=0,feasibility=f}
                info={goals={[target]=d},trainingWindow=proof.trainingWindow}
                rows={{a=1,b=2,wantedTarget=target,species=facts[307][1]}}
                assert(not f.latestTrainingLevel)
            end
        """)
        data = self.lua.globals().facts
        pool = random.Random(66943301 + 100000).choices(
            sorted(i for i, s in data.items() if s[3] != "X"), k=200
        )
        self.lua.globals().pool = self.lua.table_from(pool)

    def test_uniform_child_training_estimate_and_unchanged_pair(self):
        self.lua.execute("""
            prepare(30,50)
            assert(f.minimumCap==60 and f.forecastLevel==50 and info.trainingWindow)
            routes.finalize(info,rows)
            assert(f.latestTrainingLevel==39 and f.minimumCap==60 and not f.impossible)
            assert(not info.trainingWindow and info.rows[1]==rows[1] and d.ready==1)
            assert(not d.manual and not d.rejected and d.state=='ready')
            prepare(40,50)
            routes.finalize(info,rows)
            assert(not f.latestTrainingLevel and not d.manual)
        """)

    def test_no_hint_for_rejected_shared_stopped_final_or_unrestricted_plans(self):
        self.lua.execute("""
            prepare(30,50)
            routes.finalize(info,{})
            assert(d.rejected and not f.latestTrainingLevel)
            for _,flag in ipairs({'manual','shared'}) do
                prepare(30,50)
                d[flag]=true
                routes.finalize(info,rows)
                assert(not f.latestTrainingLevel)
            end
            prepare(30,50)
            d.remaining=1
            routes.finalize(info,rows)
            assert(not f.latestTrainingLevel)
            for _,cap in ipairs({60,100,false}) do
                prepare(30,cap or nil)
                routes.finalize(info,rows)
                assert(not f.latestTrainingLevel)
            end
        """)
