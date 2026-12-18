"""Exercise the verified Metal Slime seed band through preview, review and live rebinds."""
import unittest

import test_monster_builds


class SeedBandFlowTests(unittest.TestCase):
    def setUp(self):
        # The shared harness checks the real F6 search, F9 subset and batch
        # preparation. Only the native offer and talent panel are simulated.
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            G=require('build_growth')
            I=require('build_inheritance')
            K=require('build_peak')
            band=require('build_seed_band')
            condition=require('build_condition')
            rework=require('build_rework')
            metal,donor='メタルスライム','メルトア'
            dracky,gold,duck='ドラキー','ゴールデンスライム','ワンワンダック'
            db.species[metal]={name='Metal',rank='E',innate='c'}
            db.species[donor]={name='Donor',rank='B',innate='plain'}
            function offer() return {metal} end
            -- The two adults at steps 8 and 12 of the reference route.
            a,d=mon('a',metal,'a','extra'),mon('d',donor,'b','other')
            a.level,a.plus,a.size,a.personality=100,10,'L','積極的'
            a.parents,a.grandparents={metal,dracky},{metal,gold,dracky,gold}
            a.baseStats={150,837,388,1190,1311,606}
            d.level,d.plus,d.size,d.personality=100,50,'S','積極的'
            d.parents,d.grandparents={donor,duck},{donor,gold,duck,dracky}
            d.baseStats={1092,655,528,731,546,782}
            b=goal(metal,'a','b','c')
            b.size,b.focus,b.secondary='S',2,5
            p={builds={b},buildMaxPlus=true,buildCaps={{key=metal,rank=3,cap=10}},
               minLevel=10,maxPlus=99,buildSeedMode='best',
               reworkItems={{nature=true,size=true,observed=true}}}
            function child(id,level,stats)
                local m=mon(id,metal,'a','b','c')
                m.plus,m.size,m.personality=10,'S','情熱家'
                m.parents,m.grandparents={metal,donor},{metal,dracky,donor,duck}
                m.level,m.baseStats=level,stats
                m.pairIdentity,m.buildIdentity='pair'..id,'traits'..id
                m.completionToken='1234567890abcd'..id
                return m
            end
            function read(m,session)
                G.observe({pairSession=session or 'live',monsters={m}})
                return G.reworkTarget(m,p,1)
            end
            function rescan(...)
                local rows,s=scan({...},{b},p)
                return s.policy.buildLocks,s,rows
            end
        """)

    def test_reference_pair_through_adjustment_and_all_thirteen_birth_natures(self):
        self.vm.execute("""
            local ref=assert(band.reference(p,1))
            assert(ref.low==13 and ref.high==16 and ref.primary==7 and ref.secondary==9)
            local ok,total=rework.freshFits(p,1,a,d)
            assert(ok and total==16 and not condition.assess(p,1,a,d))
            assert(not condition.progress(p,1,a,d))
            local _,s,rows=rescan(a,d)
            assert(count(rows)==1 and rows[1].buildFinal and rows[1].buildSlot==1)
            local projected=assert(I.project(b,a,d,s.policy,1))
            assert(projected.seedLow==13 and projected.seedTotal==16)
            local costs={15,13,16,16,16,15,14,15,14,13,15,15,15}
            assert(#projected.profiles==#costs)
            for i,profile in ipairs(projected.profiles) do
                local first,last={},{}
                for j,row in ipairs(profile) do first[j],last[j]=row.now,row.predicted end
                local m=child(string.format('%02d',i),1,first)
                m.personality,m.buildIdentity=profile.birthNature,profile.birthNature
                local initial=read(m)
                if profile.birthNature~=projected.nature then
                    assert(initial.needsBook and initial.immediateSeedTotal==costs[i])
                    -- A book used at birth changes traits, not the initial bonus.
                    m.personality,m.buildIdentity=projected.nature,projected.nature
                end
                local t=read(m)
                assert(t.seedTotal==costs[i] and not t.needsBook and not t.needsSize)
                assert(rescan(m)[m.id]==1)
                m.level,m.baseStats=100,last
                assert(read(m).seedTotal==costs[i] and rescan(m)[m.id]==1)
                assert(require('team_status').individual(m,b,db).kind=='training')
            end
        """)

    def test_uneven_growth_does_not_drop_a_verified_birth_or_mask_level_100(self):
        self.vm.execute("""
            for _,fresh in ipairs({false,'0123456789abcdef'}) do
                if fresh then b.fresh,b.redo=fresh,{[fresh]=true} end
                local m=child('03',1,{240,381,237,489,472,355})
                assert(read(m).seedTotal==16 and rescan(m)[m.id]==1)
                -- A linear extrapolation incorrectly returns 19 and 37 at
                -- levels 2 and 50, then 14 at 99, despite a witnessed start.
                for _,step in ipairs({
                    {2,{240,384,239,493,476,357}},
                    {50,{240,615,381,765,787,555}},
                    {99,{240,887,532,1104,1100,784}},
                }) do
                    m=child('03',step[1],step[2])
                    local t,approx=read(m)
                    assert(approx and t.seedTotal==16 and rescan(m)[m.id]==1)
                end
                m=child('03',100,{240,887,533,1109,1104,787})
                local t,approx=read(m)
                assert(not approx and t.seedTotal==17 and not rescan(m)[m.id])
                m.baseStats[2]=890
                assert(read(m).seedTotal==16 and rescan(m)[m.id]==1)
            end
        """)

    def test_never_reuse_a_stale_or_different_training_profile(self):
        self.vm.execute("""
            for _,change in ipairs({'pairIdentity','buildIdentity','session','stats','nature','size'}) do
                local m=child('03',1,{240,381,237,489,472,355})
                if change=='nature' then m.personality='普通' end
                if change=='size' then m.size='L' end
                read(m)
                m.level,m.baseStats=50,{240,615,381,765,787,555}
                if change=='pairIdentity' or change=='buildIdentity' then m[change]='different' end
                local t=read(m,change=='session' and 'other' or 'live')
                if change=='stats' then
                    assert(t.seedTotal==16)
                    m.baseStats[2]=614
                    t=G.reworkTarget(m,p,1)
                end
                if change=='nature' or change=='size' then assert(t.adjustmentPending) end
                assert(t.seedTotal>16 and not rescan(m)[m.id],change)
            end
        """)

    def test_reject_high_roll_17_strict_and_wrong_secondary(self):
        self.vm.execute("""
            a.baseStats[2]=832
            local r=I.project(b,a,d,p,1)
            assert(r.seedLow==14 and r.seedTotal==17 and not rework.freshFits(p,1,a,d))
            local _,_,rows=rescan(a,d)
            assert(count(rows)==0)
            a.baseStats[2]=837
            local m=child('03',100,{240,890,533,1109,1104,787})
            p.buildSeedMode='strict'
            assert(not band.reference(p,1) and not rework.freshFits(p,1,a,d))
            local _,s,strict=rescan(a,d)
            assert(count(strict)==0 and s.buildReport[1].seedLimit and not rescan(m)[m.id])
            p.buildSeedMode='best'
            m.grandparents[4]='アンドレアル'
            local c=K.check(p,1,m)
            assert(c.score==7 and c.secondaryScore==8 and not c.met and not rescan(m)[m.id])
            assert(require('team_status').individual(m,b,db).secondaryPending)
            m.grandparents[4]=duck
            b.secondary=6
            assert(K.check(p,1,m).met and not band.reference(p,1) and not rescan(m)[m.id])
        """)

    def test_equal_band_siblings_keep_stable_order_and_zero_wins(self):
        self.vm.execute("""
            local high=child('03',100,{240,890,533,1109,1104,787})
            local low=child('04',100,{240,894,533,1109,1105,787})
            local full=child('05',100,{240,909,533,1109,1129,787})
            assert(G.trainingCost(high,p,1)==16 and G.trainingCost(low,p,1)==13)
            assert(G.trainingCost(full,p,1)==0 and require('team_status').individual(full,b,db).kind=='full')
            assert(rescan(high,low)[high.id]==1 and rescan(low,high)[high.id]==1)
            local locks=rescan(low,full,high)
            assert(locks[full.id]==1 and not locks[high.id] and not locks[low.id])
            p.buildSeedMode='strict'
            assert(rescan(full,high)[full.id]==1)
        """)


if __name__ == "__main__":
    unittest.main()
