"""A blocked comparison is not a global impossibility proof."""
import unittest
from pathlib import Path

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS
import test_new_copy


class SeedLimits(unittest.TestCase):
    def test_recompute_bounds_against_current_catalog(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.globals().tool = (Path(__file__).resolve().parents[1] / 'tools/seed_bounds.lua').as_posix()
        actual = vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local solver=dofile(tool)
            local bounds=require('seed_certificates')
            local v=bounds['メタルスライム/S/2/5']
            assert(v.routes==12 and v.pairs==636792 and v.primary==7 and v.secondary==9)
            assert(not solver.audit{species='メタルスライム',focus=2,size='S'})
            return solver.generate()
        """)
        self.assertEqual((SYNTH_SCRIPTS/'seed_certificates.lua').read_text('utf-8'), actual)

    def setUpPolicy(self):
        test_new_copy.NewCopyTests.loose(self, True)
        self.vm.execute("""
            release()
            seed=require("build_seed_mode")
            b=p.builds[1]
            assert(seed.bound(p,1))
        """)

    def test_goal_bound_expires_on_any_relevant_change(self):
        self.setUpPolicy()
        self.vm.execute("""
            for _,key in ipairs({"focus","secondary","size","species"}) do
                local old=b[key]
                b[key]=({focus=1,secondary=1,size="L",species="Z"})[key]
                assert(not seed.bound(p,1),key)
                b[key]=old
            end
            for _,mode in ipairs({"ignore","best"}) do
                p.buildSeedMode=mode
                assert(not seed.bound(p,1))
            end
            p.buildSeedMode="strict"
            p.buildMaxPlus=false
            assert(not seed.bound(p,1))
            p.buildMaxPlus=true
            assert(seed.bound(p,1))
            p.buildCaps[1].cap=20
            assert(not seed.bound(p,1))
        """)

    def test_infeasible_plan_does_not_consume_or_request_materials(self):
        self.setUpPolicy()
        self.vm.execute("""
            local r,rows,s=checkScan()
            assert(r.seedLimit and not r.finished and not r.body and not r.pair)
            for _,row in ipairs(rows) do assert(not row.buildSlot) end
            assert(not next(r.held or {}))
            local plan=require("build_tree").project(raw,db,index,b,1,r,s.policy)
            assert(plan.waiting.seedLimit and #plan.hints==0 and not plan.remaining)
            assert(#plan.rows==1 and plan.rows[1].sections[1].role=="warn")
            local t=require("scout_builds")
            local claims,sections={},{}
            local route={goals={},held={},blocked={},rows={}}
            t.append(raw,db,s.policy,route,{},claims,sections,false,nil,index)
            local found=0
            for _,section in ipairs(sections) do
                for _,row in ipairs(section.members) do
                    assert(row.mode=="build" and row.seedLimit and not row.replacement and not row.uid)
                    assert(row.action==r.status and not row.threshold)
                    found=found+1
                end
            end
            assert(found==1 and not next(claims.owners))
            assert(p.buildSeedMode=="strict" and b.fresh)
        """)

    def test_translation_distinguishes_pair_and_entire_goal(self):
        self.setUpPolicy()
        self.vm.execute("""
            for _,lang in ipairs({"zh-Hans","zh-Hant","en","es","fr","it","de","ko","ja"}) do
                require("synth_locale").current=function()return lang end
                local message=seed.terminal()
                assert(message.seedLimit and message.status~=seed.blocked())
                assert(message.detail:find("100") and message.short~="")
                if lang=="zh-Hans" then
                    assert(message.status:find("超出种子限制") and message.status:find("无法完成"))
                    assert(seed.blocked():find("这组亲本"))
                elseif lang~="en" then assert(message.short~="Cannot finish") end
            end
        """)
