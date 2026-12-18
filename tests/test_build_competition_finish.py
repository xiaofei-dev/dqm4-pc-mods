"""A talent upgrade must not divert another slot's ready finishing donor."""
import unittest

import test_build_fallback


class FinishCompetitionTests(unittest.TestCase):
    def setUp(self):
        test_build_fallback.BuildFallbackTests.setUp(self)
        self.vm.execute("""
            local body,donor,rival,spare=party[1],party[2],party[4],party[5]
            -- The same adult finishes Gold at zero seeds or evolves low
            -- into high for D, which would still need more enhancement.
            donor.skills[1]={id='low',points=100}
            spare.skills[1]={id='low',points=100}
            rival.kind,rival.level,rival.skills[1].id='D',100,'other'
            db.species.D.rank='X'
            grow=goal('D','other','high','c')
            require('roster').items=function()
                return {S=1,[require('build_peak').targetNature(b.focus)]=1}
            end
            function offer(a,b)
                local k=a<b and a..b or b..a
                if k=='12' and not noFinish then return {gold} end
                if k=='24' or k=='45' then return {'D'} end
                return {}
            end
            function room(goals,withSpare)
                local team={body,donor,rival}
                if withSpare then team[#team+1]=spare end
                p.builds,p.reworkItems=goals,{}
                for slot,spec in pairs(goals) do
                    if spec.focus then p.reworkItems[slot]={nature=true,size=true,observed=true} end
                end
                require('build_roster').setCaps(p,db)
                local rows,s=scan(team,goals,p)
                for slot,spec in pairs(goals) do
                    if spec==b then
                        local fits,cost=require('build_rework').freshFits(s.policy,slot,body,donor)
                        assert(fits and cost==0)
                    end
                end
                review(s,rows,true)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and job.state=='ready')
                local bySlot={}
                for _,row in ipairs(rows) do
                    if row.buildSlot then bySlot[row.buildSlot]=row end
                end
                return bySlot
            end
            function pair(row,a,b)
                return row and (row.a==a and row.b==b or row.a==b and row.b==a)
            end
        """)

    def test_finisher_precedes_incomplete_talent_upgrade_in_either_slot_order(self):
        self.vm.execute("""
            local alone=room({grow})[1]
            assert(pair(alone,'2','4') and alone.buildRequired.high and alone.buildNeedsEnhancement)
            for _,order in ipairs({{grow,b},{b,grow}}) do
                local finish=order[1]==b and 1 or 2
                cache={}
                for pass=1,2 do
                    local chosen=room(order)
                    assert(hit==(pass==2))
                    local row=chosen[finish]
                    assert(pair(row,'1','2'),'finishing donor diverted to talent preparation')
                    assert(row.buildFinal and not row.buildNeedsEnhancement and not chosen[3-finish])
                end
            end
        """)

    def test_independent_talent_mate_keeps_both_builds_moving(self):
        self.vm.execute("""
            local chosen=room({grow,b},true)
            assert(pair(chosen[2],'1','2') and chosen[2].buildFinal)
            assert(pair(chosen[1],'4','5') and chosen[1].buildRequired.high)
        """)

    def test_without_native_finishing_offer_the_donor_remains_available(self):
        self.vm.execute("""
            noFinish=true
            local chosen=room({grow,b})
            assert(pair(chosen[1],'2','4') and chosen[1].buildRequired.high)
            assert(not chosen[2])
        """)

    def test_missing_native_talent_does_not_strand_the_donor(self):
        self.vm.execute("""
            -- The species and seed projection still fit. Only the game's
            -- inheritance preview rejects one required Gold talent.
            omit='a'
            for pass=1,2 do
                local chosen=room({b,grow})
                assert(hit==(pass==2))
                assert(not chosen[1] and pair(chosen[2],'2','4'))
                assert(chosen[2].buildRequired.high)
            end
        """)
