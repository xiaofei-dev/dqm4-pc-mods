"""Regression checks for arbitrary goals, including difficult two-generation stat fits."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class CustomSeedRoutes(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            solver=require('build_seed_custom')
            replay=require('build_seed_replay')
            floor=require('build_seed_floor')
            function solve(kind,size,x,y)
                local ticks=0
                local function pulse() ticks=ticks+1 end
                local r=assert(solver.solve(kind,size,x,y,pulse))
                local id=table.concat({kind,size,x,y or 0},'/')
                local before=ticks
                local lo,hi=replay.range(id,r,nil,nil,pulse)
                assert(ticks>before and before>0)
                assert(lo==r.low and hi==r.high and replay.verify(id,r,pulse))
                local lower=floor.model(kind,size,x,y)
                assert(lower<=lo and (r.provisional==true)==(lo>0 and lower==0))
                assert((r.conditional==true)==(lo==0 and hi>0))
                return r
            end
        """)

    def test_cross_rank_training_and_joint_pedigree(self):
        self.vm.execute("""
            assert(solve('モーモン','S',5,1).high<=24)
            assert(solve('いばらドラゴン','L',4,5).high<=53)
            assert(solve('スライム','S',2,6).high==0)
            assert(solve('メラゴースト','S',5).high==0)
            assert(solve('スライムカルゴ','S',4,5).high==0)
            assert(solve('ゴールドマン','L',4,1).low>0)
            local r=solve('ダックカイト','L',5,6)
            assert(r.low==0 and r.high<=3)
            assert(not solver.solve('unknown','S',4))
            assert(not solver.solve('スライム','M',2))
            assert(not solver.solve('スライム','S',2,2))
        """)

    def test_recover_natural_finishes_before_fallback(self):
        self.vm.execute("""
            local function natural(k,s,x,y,ceiling)
                local r=solve(k,s,x,y)
                assert(r.low==0 and r.high<=ceiling and not r.provisional,k)
            end
            natural('メソコボルト','S',5,1,1)
            natural('スライムカルゴ','S',4,nil,0)
            natural('フォンデュ','L',6,1,0)
            natural('リリパット','S',1,2,1)
            natural('ホイミスライム','S',3,2,1)
            natural('ウィングスネーク','L',2,1,3)
        """)

    def test_unproved_positive_range_survives_yield_and_replay(self):
        self.vm.execute("""
            local ticks=0
            local function pulse()
                ticks=ticks+1
                if ticks%40==0 then coroutine.yield() end
            end
            local worker=coroutine.create(function()
                return solver.solve('おばけヒトデ','L',4,1,pulse)
            end)
            local r
            repeat
                local ok,result=coroutine.resume(worker)
                assert(ok,result)
                r=result
                if coroutine.status(worker)=='suspended' then assert(not r) end
            until coroutine.status(worker)=='dead'
            assert(ticks>40 and r and r.high<=8)
            local lo,hi=replay.range('おばけヒトデ/L/4/1',r)
            assert(lo==r.low and hi==r.high and floor.model('おばけヒトデ','L',4,1)==0)
            assert((r.provisional==true)==(lo>0))
            assert((r.conditional==true)==(lo==0 and hi>0))
            assert(not (r.provisional and r.conditional))
            assert(replay.verify('おばけヒトデ/L/4/1',r))
            r.high=r.high+1
            assert(not replay.verify('おばけヒトデ/L/4/1',r))
        """)

    def test_intermediate_training_matches_exhaustive_birth_pricing(self):
        self.vm.execute("""
            local profiles=require('build_seed_profiles')
            local species=require('species_recipes').species
            local ids={}
            for id in pairs(species) do ids[#ids+1]=id end
            table.sort(ids)
            local function founder(j)
                local id=ids[(j-1)%#ids+1]
                return replay.founder(species[id][1],'L')
            end
            for i=1,#ids,19 do
                local a,b=founder(i),founder(i*37)
                local v=profiles(a,b,nil,'頑張り屋')[1]
                for _,t in ipairs(profiles(v,b,founder(i*17).kind)) do
                    local expected=assert(replay.cross(v,b,t,false))
                    for j=1,6 do
                        assert(t.caps[j]==expected.caps[j])
                        assert(t.low[j]==expected.low[j] and t.high[j]==expected.high[j])
                    end
                end
            end
        """)
