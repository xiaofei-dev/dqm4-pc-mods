"""Count first-pass offers independently of later, authorized route exceptions."""
import unittest

import test_monster_builds
import test_species_routes


class PairCounts(unittest.TestCase):
    def build_fixture(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            -- Enable the same breakdown the workshop requests on real searches.
            local begin=Search.begin
            Search.begin=function(...)
                local s=assert(begin(...))
                s.filterCounts=require('parent_policy').explain(s.raw.monsters,s.input.parentContext.policy)
                return s
            end
            -- The parents hold four distinct reserved talents. Ordinary
            -- inheritance has three slots and cannot preserve all four.
            rules={thresholds={a=1,b=1,extra=1,other=1},maxPointGap=10}
            cache={}
        """)

    def test_build_can_use_the_only_blocked_pair_without_counting_it_twice(self):
        self.build_fixture()
        self.vm.execute("""
            local ordinary,s=scan({a,b},{},rules)
            assert(#ordinary==0 and s.filterCounts.pairStats.reserve==1)
            for _,cached in ipairs({false,true}) do
                local rows,search=scan({a,b},{goalD},rules)
                assert(hit==cached and #rows==1 and rows[1].buildFinal and rows[1].buildSlot==1)
                assert(rows[1].species=='D' and rows[1].a==a.id and rows[1].b==b.id)
                local p=search.filterCounts.pairStats
                assert(p.checked==1 and p.gap==0 and p.reserve==1 and p.planned==1)
                assert(p.checked>=p.gap+p.reserve+p.offers and p.offers==0)
            end
        """)

    def test_ordinary_offer_and_no_offer_pairs_remain_distinct_in_mixed_batch(self):
        self.build_fixture()
        self.vm.execute("""
            local roster={a,b}
            for i=3,6 do roster[i]=mon(tostring(i),'Q','plain','rare') end
            roster[5].unspent=100
            offer=function(x,y)
                if x=='1' and y=='2' then return {'D','P'} end
                if x=='3' and y=='4' then return {'P','Q'} end
                return {}
            end
            local rows,s=scan(roster,{goalD},rules)
            assert(#rows==2 and count(rows)==1)
            local normal=rows[1].buildSlot and rows[2] or rows[1]
            assert(normal.a=='3' and normal.b=='4')
            local p=s.filterCounts.pairStats
            assert(p.checked==15 and p.gap==5 and p.reserve==1 and p.planned==2)
            -- Clamping the final remainder to zero would miss this overcount.
            assert(p.offers==1 and p.checked-p.gap-p.reserve-p.offers==8)
        """)

    def test_first_x_unlock_keeps_the_reserved_pair_out_of_ordinary_offers(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            local s=source({mon('a','A'),mon('b','B')},{X={{'A','B'}}},{ab={'X'}},
                {'X'},{X='X'},nil,nil,{t=2,u=2})
            s.filterCounts=require('parent_policy').explain(s.raw.monsters,s.input.parentContext.policy)
            local rows=run(s)
            assert(#rows==1 and rows[1].wantedTarget=='X' and rows[1].species=='X')
            assert(rows[1].xReserveLoss.t==1 and rows[1].xReserveLoss.u==1)
            local p=s.filterCounts.pairStats
            assert(p.checked==1 and p.reserve==1 and p.planned==1)
            assert(p.checked>=p.gap+p.reserve+p.offers and p.offers==0)
        """)
