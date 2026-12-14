"""Displayed level 100 and the parent's rank cap are distinct from +100."""
import unittest

import test_batch_combinations


class CappedPromotionTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            extra=require('enhancement_pairs')
            db.species.parent.rank='D'
            db.species.child.rank='D'
            db.species.rare.rank='C'
            function flower(id,level,plus)
                local m=mon(id,0,{{'Plain',0}})
                m.level,m.plus=level,plus
                return m
            end
            function vacant(level,plus,matePlus,settings,child,edit)
                local a,b=flower('a',level,plus),flower('b',30,matePlus)
                local scan=search({a,b},function() return {child or 'rare'} end,
                    settings or {maxPlus=99,thresholds={}})
                scan.enhancePins,scan.enhancement=nil,nil
                if edit then edit(scan) end
                return extra.extend(scan,{},Search.subset),scan
            end
            function compete(n,level,plus,edit)
                local mons={}
                for i=1,n do mons[i]=flower(('p%02d'):format(i),30,8) end
                mons[n].level,mons[n].plus=level,plus
                if edit then edit(mons[n]) end
                return search(mons,function(a,b)
                    if a=='p01' or b=='p01' then return {'rare'} end
                    return {}
                end,{maxPlus=99,thresholds={}})
            end
        """)

    def test_level_100_and_rank_capped_d_can_use_an_open_promotion_without_quotas(self):
        self.vm.execute("""
            for _,state in ipairs({{100,8},{100,15},{30,20}}) do
                local rows,scan=vacant(state[1],state[2],8)
                assert(#rows==1 and rows[1].species=='rare' and rows[1].carrySkills==nil)
                assert(scan.enhancement.added==1 and scan.enhancement.reviews==1)
                local row=assert(Search.firstOnly(scan,rows[1]))
                assert(row.species=='rare')
                local job=assert(require('batch').prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
                assert(require('batch').confirm(job,scan.raw,'room'))
            end
            assert(#vacant(99,15,8)==0)                       -- neither limit reached
            assert(#vacant(100,8,8,nil,'child')==0)          -- D stays D
            assert(#vacant(100,15,35)==0)                    -- C stops at +35
            assert(#vacant(100,15,36)==0)                    -- never lose a point
            assert(#vacant(100,15,100,{maxPlus=100,protectMaxPlus=false})==0)
            assert(#vacant(100,15,8,{maxPlus=14})==0)
        """)

    def test_capped_twin_wins_the_same_birth_in_small_and_weighted_matching(self):
        self.vm.execute("""
            local original=extra.extend
            for _,n in ipairs({3,13}) do
                extra.extend=function(s,rows) return rows end
                local _,baseline=compete(n,100,15)
                assert(#baseline==1 and baseline[1].b=='p02')
                extra.extend=original
                for _,state in ipairs({{100,8},{100,15},{30,20}}) do
                    local scan,rows=compete(n,state[1],state[2])
                    local old,row=baseline[1],rows[1]
                    assert(#rows==1 and row.a==old.a and row.b==('p%02d'):format(n))
                    assert(scan.enhancement.promoted==1 and scan.enhancement.reviews==1)
                    assert(row.species==old.species and row.spend==old.spend)
                    assert(table.concat(row.skills)==table.concat(old.skills))
                    local reviewed=assert(Search.subset(scan,rows))
                    assert(#reviewed==1 and reviewed[1].a==row.a and reviewed[1].b==row.b)
                end
            end
        """)

    def test_promotions_respect_protection_and_no_displacement_of_other_talents(self):
        self.vm.execute("""
            for _,edit in ipairs({
                function(m) m.favorite=true end,
                function(m) m.party=true end,
                function(m) m.reserve=true end,
                function(m) m.plus=100 end,
                function(m) m.kind='child' end
            }) do
                local _,rows=compete(3,100,15,edit)
                assert(#rows==1 and rows[1].b=='p02')
            end
            for _,edit in ipairs({
                function(s) s.wantedRoute={held={a=true}} end,
                function(s) s.wantedRoute={goals={rare=true}} end,
                function(s) s.input.parentContext.blocked={a=true} end,
                function(s) s.input.pairs[1].routeOnly=true end,
                function(s) s.goal={} end,
                function(s) s.onlyPairs={} end,
                function(s) s.resume={} end,
                function(s) s.readSkills=function() return nil,'stale' end end
            }) do assert(#vacant(100,15,8,nil,nil,edit)==0) end
        """)

    def test_three_protected_skills_cannot_take_a_fourth_or_sacrifice_a_copy(self):
        self.vm.execute("""
            local a=mon('a',0,{{'Left',0},{'Right',0},{'ExtraL',0}})
            a.level,a.plus=100,15
            for _,id in ipairs({'ExtraR','Left'}) do
                local b=mon('b',0,{{id,0}})
                local scan=search({a,b},function() return {'rare'} end,
                    {maxPlus=99,thresholds={Left=1,Right=1,ExtraL=1,ExtraR=1}})
                assert(#extra.extend(scan,{},Search.subset)==0)
            end
        """)
