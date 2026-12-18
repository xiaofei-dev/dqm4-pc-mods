"""Forecast one real pair as 13 coupled outcomes, before any adjustment."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SeedProjectionTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            metal,dracky,gold,donor,duck='メタルスライム','ドラキー','ゴールデンスライム','メルトア','ワンワンダック'
            I=require('build_inheritance')
            P=require('build_peak')
            birth=require('build_birth')
            a={id='a',kind=metal,personality='積極的',size='L',level=100,plus=10,parents={metal,dracky},
               grandparents={metal,gold,dracky,gold},baseStats={150,837,388,1190,1311,606}}
            d={id='d',kind=donor,personality='積極的',size='S',level=100,plus=50,parents={donor,duck},
               grandparents={donor,gold,duck,dracky},baseStats={1092,655,528,731,546,782}}
            b={species=metal,size='S',focus=2,secondary=5}
            p={builds={b},buildMaxPlus=true,buildCaps={{rank=3,cap=10}},buildSeedMode='best'}
            function project() return assert(I.project(b,a,d,p,1)) end
        """)

    def test_joint_range_and_maximum_are_consistent_for_a_real_pair(self):
        self.vm.execute("""
            local r=project()
            assert(r.birthSize=='S' and r.nature=='情熱家' and not r.adjustmentPending)
            local expected={15,13,16,16,16,15,14,15,14,13,15,15,15}
            assert(#r.profiles==#expected and r.seedLow==13 and r.seedTotal==16)
            for j,profile in ipairs(r.profiles) do
                assert(profile.birthNature==birth.natures[j])
                local total=0
                for i,row in ipairs(profile) do
                    local denominator=P.limit(metal,i,'S',10,row.score,profile.birthNature)
                    assert(row.bonus==5*(I.caps(a)[i]+I.caps(d)[i])//denominator)
                    total=total+row.seeds
                end
                assert(total==expected[j])
            end
            assert(r.profiles[2][2].now==385 and r.profiles[3][2].now==381)
            assert(r.profiles[2][2].predicted==894 and r.profiles[2][5].predicted==1105)
            assert(r.profiles[3][2].predicted==890 and r.profiles[3][5].predicted==1104)
            local high,count,largest,_,low=I.cost(b,d,a,p,1)
            assert(high==16 and count==3 and largest==9 and low==13)
            b.fresh='new'
            local total,_,_,fit=I.cost(b,a,d,p,1)
            assert(total==16 and fit==nil)
            a.baseStats[2]=600
            local material=I.material(b,a,d,p,1)
            local cost,_,_,tie=I.cost(b,a,d,p,1)
            assert(cost==material.seedTotal and tie==I.fit(material.profiles,I.base(a),I.base(d)))
        """)

    def test_missing_items_retain_the_birth_profile_and_cache_isolated(self):
        self.vm.execute("""
            b.fresh='new'
            p.reworkItems={{nature=true,size=false,observed=true}}
            assert(project().seedTotal==16 and not project().adjustmentPending)
            p.reworkItems[1].nature=false
            local noBook=project()
            assert(noBook.adjustmentPending and noBook.seedLow==16 and noBook.seedTotal>100)
            assert(noBook.profiles[2][2].floor==300 and noBook.profiles[3][2].floor==0)
            p.reworkItems[1].nature=true
            assert(project().seedTotal==16)
            local unadjusted=I.material(b,a,d,p,1)
            assert(unadjusted.seedTotal==noBook.seedTotal)
            b.size='L'
            local noSize=project()
            assert(noSize.birthSize=='S' and noSize.adjustmentPending)
            p.reworkItems[1].size=true
            assert(noSize.seedTotal>project().seedTotal and not project().adjustmentPending)
            b.size='S'
            assert(project().seedTotal==16)
        """)

    def test_native_large_birth_and_catalog_coverage(self):
        self.vm.execute("""
            local total,large=0,0
            for _,s in pairs(require('species_recipes').species) do
                total=total+1
                if birth.size(s[1])=='L' then large=large+1 else assert(birth.size(s[1])=='S') end
            end
            assert(total==580 and large==112 and not birth.size('missing'))
            b.species=donor
            p.buildCaps[1]={rank=6,cap=50}
            local r=project()
            assert(r.birthSize=='L' and r.size=='S')
            for _,profile in ipairs(r.profiles) do
                for i,row in ipairs(profile) do
                    local denominator=P.limit(donor,i,'L',50,row.score,profile.birthNature)
                    assert(row.bonus==25*(I.caps(a)[i]+I.caps(d)[i])//denominator)
                end
            end
        """)

    def test_recheck_after_training_or_setting_change_and_missing_records(self):
        self.vm.execute("""
            assert(project().seedTotal==16)
            for _,legacy in ipairs({'strict','ignore'}) do
                p.buildSeedMode=legacy
                assert(project().seedTotal==18 and not project().seedLow)
            end
            p.buildSeedMode='best'
            a.baseStats[2]=600
            assert(project().seedLow>16)
            a.baseStats[2]=837
            assert(project().seedLow==13)
            d.baseStats[3]=nil
            assert(I.project(b,a,d,p,1)==nil and I.cost(b,a,d,p,1)==nil)
        """)


if __name__ == "__main__":
    unittest.main()
