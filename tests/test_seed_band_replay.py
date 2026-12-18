"""Exercise the offline, stat-only reference against the shipping catalog."""
import unittest
from pathlib import Path

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedBandReplay(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        tool = Path(__file__).resolve().parents[1] / "tools/seed_band_replay.lua"
        self.vm.globals().tool = tool.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            key='メタルスライム/S/2/5'
            band=assert(require('seed_band_data')[key])
            assert(not rawget(band,'low') and not rawget(band,'high'))
            assert(not package.loaded.build_seed_replay)
            solver=dofile(tool)
        """)

    def test_cached_without_replaying_during_scans(self):
        self.vm.execute("""
            assert(rawget(band,'low')==13 and rawget(band,'high')==16)
            require('build_seed_replay').range=function() error('second replay') end
            for _=1,20 do
                local cached=require('seed_band_data')[key]
                assert(cached.low==13 and cached.high==16)
            end
        """)

    def test_all_birth_personalities_at_each_generation(self):
        self.vm.execute("""
            local v=solver.replay(band,10,false)
            assert(#band.steps==13 and v.founders==14 and #v.states==28)
            assert(table.concat(v.caps,',')=='240,909,533,1109,1129,787')
            assert(table.concat(v.scores,',')=='8,7,3,4,9,5')
            assert(v.low==13 and v.high==16)
            for n=v.low,v.high do assert(v.costs[n]) end
            local found=false
            for _,state in ipairs(v.states) do
                if table.concat(state,',')=='240,894,533,1109,1105,787' then found=true end
            end
            assert(found)
        """)

    def test_ceiling_cannot_be_replaced_with_a_fixed_allowance(self):
        self.vm.execute("""
            for _,other in ipairs({13,15,20}) do
                band.high=other
                assert(not pcall(solver.check,key,band))
            end
            band.high=16
            assert(not pcall(solver.check,'メタルスライム/S/2/4',band))
            local replay=require('build_seed_replay').range
            assert(not replay('メタルスライム/S/2/4',band))
            band.steps[13].nature='積極的'
            assert(not pcall(solver.check,key,band))
            assert(not replay(key,band))
        """)

    def test_shorter_route_shares_one_outcome_but_has_a_worse_range(self):
        self.vm.execute("""
            -- Replace the first same-species cross on either side of the
            -- final pair with a single founder in its training profile.
            local shorter,index={},{}
            for i,s in ipairs(band.steps) do
                if i==1 or i==9 then
                    index[i]=s.kind
                else
                    shorter[#shorter+1]={kind=s.kind,size=s.size,nature=s.nature,
                        left=index[s.left] or s.left,right=index[s.right] or s.right,
                        leftSize=s.leftSize or s.size,rightSize=s.rightSize or "S"}
                    index[i]=#shorter
                end
            end
            local v=solver.replay({steps=shorter},10,false)
            assert(#shorter==11 and v.founders==12)
            assert(v.low==16 and v.high==19 and v.low==band.high)
            band.steps=shorter
            local lo,hi=require('build_seed_replay').range(key,band)
            assert(lo==v.low and hi==v.high)
        """)

    def test_live_substitutes_replace_ancestors_and_cannot_change_the_cache(self):
        self.vm.execute("""
            local a={id="A",kind="メタルスライム",parents={"メタルスライム","ドラキー"},
                     level=100,plus=10,caps={150,839,388,1327,1333,606},low={150,837,388,1190,1311,606}}
            local d={id="D",kind="メルトア",parents={"メルトア","ワンワンダック"},
                     level=100,plus=50,caps={1225,655,528,731,546,782},low={1092,655,528,731,546,782}}
            a.high,d.high=a.low,d.low
            local replay=require('build_seed_replay').range
            -- An invalid unused ancestor should never be evaluated.
            local stock={[1]={},[8]=a,[12]=d}
            local lo,hi=replay(key,band,stock)
            assert(lo==13 and hi==16)
            a.low[2]=720
            lo,hi=replay(key,band,stock)
            assert(lo>16 and hi>=lo)
            assert(band.low==13 and band.high==16)
            a.parents[2]="メタルスライム"
            assert(not replay(key,band,stock))
            a.parents[2]="ドラキー"
            d.level=99
            assert(not replay(key,band,stock))
            d.level=100
            d.id=a.id
            assert(not replay(key,band,stock))
            d.id="D"
            a.low[2]=a.caps[2]+1
            assert(not replay(key,band,stock))
            a.low[2]=837
            stock[13]=a
            assert(not replay(key,band,stock))
        """)

    def test_no_shared_parent_or_unavailable_species_shortcut(self):
        self.vm.execute("""
            band.steps[13].right=8
            local replay=require('build_seed_replay').range
            assert(not replay(key,band))
            local ok,err=pcall(solver.replay,band,10,false)
            assert(not ok and err:find('missing or reused parent'))
            band.steps[13].right=12
            band.steps[12].kind='メタルスライム'
            assert(not replay(key,band))
            ok,err=pcall(solver.replay,band,10,false)
            assert(not ok and err:find('species retention'))
        """)
