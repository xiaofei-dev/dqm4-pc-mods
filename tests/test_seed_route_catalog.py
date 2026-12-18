"""Reconstruct prepared parents, then check every recommended stat profile."""
from pathlib import Path
import runpy
import unittest

from lupa.lua54 import LuaError, LuaRuntime
from mod_paths import SYNTH_SCRIPTS


TOOLS = Path(__file__).resolve().parents[1] / "tools"


class SeedRouteCatalog(unittest.TestCase):
    def test_rebuild_without_reading_the_generated_routes(self):
        generate = runpy.run_path(str(TOOLS / "generate_seed_routes.py"))
        rows = generate["solver"]().catalog()
        self.assertEqual(generate["generate"](rows), generate["OUTPUT"].read_text("utf-8"))

    def test_distinct_pedigrees_do_not_share_a_price(self):
        vm = self.runtime()
        vm.execute("""
            local counts={profiles=0,zero=0,placements=0}
            local seen={}
            for _,team in ipairs(require("team_catalog")) do
                for _,b in ipairs(team.members) do
                    counts.placements=counts.placements+1
                    local id=table.concat({b.species,b.size,b.focus,b.secondary},"/")
                    local r=assert(routes[id] or require("seed_band_data")[id],id)
                    if not seen[id] then
                        counts.profiles=counts.profiles+1
                        if r.high==0 then counts.zero=counts.zero+1 end
                        seen[id]=true
                    end
                end
            end
            assert(counts.placements==87 and counts.profiles==53 and counts.zero==50)
            local a=require("seed_band_data")["メタルスライム/S/2/5"]
            local b=routes["メタルスライム/S/2/1"]
            local c=routes["アイアンタートル/S/4/5"]
            assert(a.low==13 and a.high==16 and b.low==15 and b.high==18)
            assert(c.low==41 and c.high==43)
        """)

    def test_off_catalog_search_and_corrupt_witnesses(self):
        vm = self.runtime()
        vm.execute("""
            local k="バラモス"
            assert(not routes[k.."/L/3/4"])
            b={species=k,size="L",focus=3,secondary=4}
            r=assert(api.solve(b))
            assert(r.low==0 and r.high==0)
            api.check(b,r)
        """)
        for mutation in ("r.high=1", "r.primary=0", "r.steps[#r.steps].right=r.steps[#r.steps].left"):
            with self.subTest(mutation=mutation), self.assertRaises(LuaError):
                vm.execute("r=api.solve(b)\n" + mutation + "\napi.check(b,r)")

    def test_each_founder_has_a_source_even_without_the_dlc(self):
        self.runtime().execute("""
            local src=require("parent_sources")
            local db,raw={species={}},{registered={}}
            for _,s in pairs(require("species_recipes").species) do
                db.species[s[1]]={catalogId=s[1],name=s[1],rank=s[3]}
            end
            local inputs={}
            for _,catalog in ipairs({routes,(require("seed_band_data"))}) do
                for _,r in pairs(catalog) do
                    for _,s in ipairs(r.steps) do
                        for _,id in ipairs({s.left,s.right}) do
                            if type(id)=="string" then inputs[id]=true end
                        end
                    end
                end
            end
            -- A source may itself be a multi-stage recipe. This is not a
            -- claim that every input is catchable in the field or in stock.
            local field=src.context(db,raw,false)
            for id in pairs(inputs) do assert(src.lookup(field,id),id) end
            raw.registered=inputs
            local registered=src.context(db,raw,true)
            for id in pairs(inputs) do assert(src.lookup(registered,id),id) end
        """)

    @staticmethod
    def runtime():
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.globals().tools = TOOLS.as_posix()
        vm.execute("""
            package.path=tools.."/?.lua;"..scripts.."/?.lua"
            api=require("seed_routes")
            routes=require("seed_route_data")
        """)
        return vm
