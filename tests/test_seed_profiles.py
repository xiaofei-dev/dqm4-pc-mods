"""Exercise stat targets across recommendations, custom goals and rescans."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedProfiles(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            band=require('build_seed_band')
            floor=require('build_seed_floor')
            replay=require('build_seed_replay')
            function policy(k,size,focus,secondary)
                local rank=require('build_limits').rank(k)
                return {buildMaxPlus=true,buildSeedMode='best',
                    builds={{species=k,size=size,focus=focus,secondary=secondary}},
                    buildCaps={{key=k,rank=rank,cap=require('synthesis_priorities').cap(rank)}}}
            end
            function scan(p)
                return {raw={nativeRoster=true,pairSession='test'},input={parentContext={policy=p}}}
            end
        """)

    def test_all_catalog_goals_bind_to_their_exact_stat_profile(self):
        self.vm.execute("""
            local total,zero,distinct=0,0,{}
            for _,team in ipairs(require('team_catalog')) do
                for _,m in ipairs(team.members) do
                    local p=policy(m.species,m.size,m.focus,m.secondary)
                    local row,key=band.reference(p,1)
                    assert(row,m.species)
                    assert(row.high==band.ceiling(p,1))
                    assert(band.accepts(p,1,0) and band.accepts(p,1,row.high))
                    assert(not band.accepts(p,1,row.high+1))
                    local lower=floor.minimum(p,1)
                    assert(lower<=row.low)
                    if row.high==0 then zero=zero+1 else assert(lower>0) end
                    p.buildSeedMode='strict'
                    assert((band.reference(p,1)~=nil)==(row.high==0))
                    p.buildSeedMode='ignore'
                    assert(not band.reference(p,1))
                    total=total+1
                    distinct[key]=true
                end
            end
            local count=0
            for _ in pairs(distinct) do count=count+1 end
            assert(total==87 and zero==83 and count==53)
        """)

    def test_an_ancestry_bound_alone_cannot_authorize_spending(self):
        self.vm.execute("""
            local p=policy('アイアンタートル','S',4,5)
            local row,key=band.reference(p,1)
            assert(row.low==41 and row.high==43 and floor.minimum(p,1)>0)
            require('seed_route_data')[key]=nil
            assert(not band.reference(p,1) and not band.accepts(p,1,41))
            require('seed_route_data')[key]=row
            p.buildCaps[1].key='ドラキー'
            assert(not band.reference(p,1))
            p=policy('メタルスライム','S',2,1)
            assert(band.ceiling(p,1)==18 and band.target(p,1).low==15)
            p.builds[1].secondary=5
            assert(band.ceiling(p,1)==16 and band.target(p,1).low==13)
            p.builds[1].bridgeKind='メタルスライム'
            assert(not band.reference(p,1))
        """)

    def test_lazy_custom_search_can_yield_and_reuses_only_complete_results(self):
        self.vm.execute("""
            local p=policy('キングスライム','S',3,4)
            local s=scan(p)
            assert(not band.reference(p,1))
            s.idleIndex=true
            assert(band.prepare(s,0) and not band.reference(p,1))
            s.idleIndex=false
            assert(not band.prepare(s,0))
            assert(s.seedWorker and not band.reference(p,1))
            assert(band.prepare(s,math.huge) and not s.seedWorker)
            local row,key=band.reference(p,1)
            assert(row.high==0 and not require('seed_route_data')[key])
            local lo,hi=replay.range(key,row)
            assert(lo==0 and hi==0 and #row.steps>2)
            p.buildSeedMode='strict'
            assert(band.reference(p,1)==row)
            require('build_seed_custom').solve=function() error('duplicate search') end
            assert(band.prepare(scan(p),0))
            p.builds[1].focus=1
            assert(not band.reference(p,1))
        """)

    def test_custom_positive_primary_only_and_failed_search_are_separate(self):
        self.vm.execute("""
            local p=policy('モーモン','S',5,6)
            assert(band.prepare(scan(p),math.huge))
            local row,key=band.reference(p,1)
            assert(row.low>0 and row.high>=row.low and floor.minimum(p,1)>0)
            local lo,hi=replay.range(key,row)
            assert(lo==row.low and hi==row.high)
            p.buildSeedMode='strict'
            assert(not band.reference(p,1))
            p=policy('ゴールデンスライム','S',6)
            assert(band.prepare(scan(p),math.huge))
            row,key=band.reference(p,1)
            assert(row.high==0 and replay.range(key,row)==0 and not row.secondary)
            local unresolved=policy('スライム','S',2,1)
            require('build_seed_custom').solve=function() return nil end
            assert(band.prepare(scan(unresolved),math.huge))
            assert(not band.target(unresolved,1) and not band.accepts(unresolved,1,1))
        """)
