"""Route evidence for prior stalls. The private gate separately requires 90 ranch replays."""
import json
from pathlib import Path
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedGapCases(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime(unpack_returned_tuples=True)
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
          package.path=scripts.."/?.lua;"..package.path
          band=require("build_seed_band")
          replay=require("build_seed_replay")
          function prepare(k,size,f,s,skills)
            local rank=assert(require("build_limits").rank(k))
            local goal={species=k,size=size,focus=f,secondary=s,skills=skills}
            local p={builds={goal},buildMaxPlus=true,buildSeedMode="best",
              buildCaps={{rank=rank,cap=require("synthesis_priorities").cap(rank),key=k}}}
            local scan={input={parentContext={policy=p}},raw={nativeRoster=true,pairSession="qa"}}
            assert(band.prepare(scan,math.huge))
            return p,band.reference(p,1)
          end
        """)

    def test_both_profiles_have_consistent_executable_step_roles(self):
        data = Path(__file__).parent
        gaps = json.loads((data / "seed_gap_cases.json").read_text("utf8"))
        samples = json.loads((data / "seed_samples.json").read_text("utf8"))
        self.assertEqual(len(gaps), 45)
        verify = self.vm.eval("""
          function(k,size,f,s,skills)
            local p,r,key=prepare(k,size,f,s,skills)
            assert(r and replay.verify(key,r))
            assert(band.accepts(p,1,r.high) and not band.accepts(p,1,r.high+1))
            local plan=assert(require("build_seed_route").plan(p,1,{species={}},{},nil,nil))
            assert(#plan.sections==#r.steps+1)
            local dest={}
            for i,t in ipairs(r.steps) do
                for _,v in ipairs({t.left,t.right}) do
                    if type(v)=="number" then
                        assert(not dest[v] and v<i)
                        dest[v]=i
                    end
                end
            end
            for i=1,#r.steps-1 do
                local line=plan.sections[i+1]
                assert(line.text:find("#"..dest[i],1,true))
            end
            p.buildSeedMode="strict"
            assert(band.accepts(p,1,0,0,0) and not band.accepts(p,1,1,1,1))
            assert((band.reference(p,1)~=nil)==(r.high==0))
          end
        """)
        for index, (k, size, focus, second, seed, profiles) in gaps.items():
            self.assertEqual(samples[int(index)-1][:4], [k, size, focus, second])
            self.assertGreater(seed, 0)
            self.assertEqual([len(set(x)) for x in profiles], [1, 3])
            for skills in profiles:
                with self.subTest(case=index, skills=skills):
                    verify(k, size, focus, second or None, self.vm.table_from(skills))

    def test_provisional_label_and_forged_ceiling(self):
        self.vm.execute("""
          local p,r,id=prepare("おばけヒトデ","L",4,1,{})
          assert(r and r.provisional and r.low>0)
          local text=require("build_seed_band_text")
          local locale=require("synth_locale")
          for _,lang in ipairs({"zh-Hans","zh-Hant","en","ko","ja","de","it","es","fr"}) do
              locale.set(lang)
              local title=text.target(p,1)
              assert(title:find(tostring(r.high),1,true))
              if lang=="en" then assert(title:find("minimum unverified",1,true)) end
              if lang=="zh-Hans" then assert(title:find("最低用量未确定",1,true)) end
          end
          local forged=setmetatable({high=r.high+1},{__index=r})
          assert(not replay.verify(id,forged))
          local bad={table.unpack(r.steps)}
          bad[#bad]=setmetatable({right=bad[#bad].left},{__index=r.steps[#bad]})
          assert(not replay.verify(id,setmetatable({steps=bad},{__index=r})))
          require("seed_route_data")[id]=forged
          assert(not band.reference(p,1))
        """)
