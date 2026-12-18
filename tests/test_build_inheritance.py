"""Conservative inheritance estimates, kept separate from build eligibility."""
import unittest

import test_build_peak


class InheritanceTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            I=require('build_inheritance')
            G=require('build_growth')
            p=goldPolicy()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            body.personality='普通'
            body.baseStats[6],matter.baseStats[6]=700,501
            function birth() return I.project(goalD,body,matter,p) end
        """)

    def test_two_new_generations_and_growth_agree_with_living_child(self):
        self.vm.execute("""
            local result=birth()
            assert(result.nature=='冷静' and result.size=='S' and result.focus==6)
            assert(result.score==10 and result.plus==70 and result.rows[2].score==2)
            local r=result.rows[6]
            assert(r.bonus==(70*(1077+850))//(2*1362) and r.bonus==49)
            assert(r.now==349 and r.cap==1362 and r.predicted==1275 and r.gap==87 and r.seeds==29)
            local m=known(mon('09','D','a','b','c'),{'D','Q'},{'D','P','Q','Z'})
            m.level,m.plus=1,result.plus
            for i,row in ipairs(result.rows) do m.baseStats[i]=row.now end
            local live=G.project(m,db)
            for i,row in ipairs(live.rows) do
                for _,key in ipairs({'score','cap','now','predicted','gap','seeds'}) do
                    assert(row[key]==result.rows[i][key],i..'/'..key)
                end
            end
            assert(live.seedTotal==result.seedTotal and live.capped==result.capped)
            assert(result.seedTotal==I.cost(goalD,body,matter,p,1))
            assert(result.seedTotal==I.cost(goalD,matter,body,p))
            assert(body.baseStats[6]==700 and body.personality=='普通' and matter.baseStats[6]==501)
        """)

    def test_target_size_book_current_plus_and_ancestry(self):
        self.vm.execute("""
            body.plus=0
            local r=birth()
            assert(r.score==10 and r.plus==5 and r.rows[6].cap==1230)
            body.level,matter.level=100,100
            assert(birth().plus==20)
            body.plus=70
            goalD.size='L'
            assert(birth().rows[6].cap==1095)
            goalD.focus=2
            assert(birth().nature=='情熱家' and birth().score==2)
            goalD.focus=6
            matter.parents[2]='Q'
            assert(birth().score==8)
            body.parents,matter.parents={},{}
            assert(birth().score==4)
        """)

    def test_better_secondary_stats_even_with_same_wisdom(self):
        self.vm.execute("""
            local old=birth()
            matter.equipment,matter.talentBonus=200,500
            assert(I.cost(goalD,body,matter,p)==old.seedTotal)
            for i=1,5 do matter.baseStats[i]=555 end
            local next=birth()
            assert(next.rows[6].seeds==old.rows[6].seeds and next.seedTotal<old.seedTotal)
            assert(I.cost(goalD,body,matter,p)==next.seedTotal)
            assert(I.cost(goalD,body,matter,p)~=nil and not next.full)
        """)

    def test_capped_values_and_rescan_invalidation(self):
        self.vm.execute("""
            local map=p.buildFamilies
            body.baseStats[6]=9999
            local function stat() return I.base(body,map)[6] end
            assert(stat()==G.project(body,db).rows[6].cap)
            assert(I.base(body,map)==I.base(body,map))
            local original=stat()
            body.personality='冷静'
            assert(stat()==original+200)
            body.grandparents[1]='P'
            assert(stat()>original+200)
            body.plus=0
            assert(stat()==1220)
            body.size='L'
            assert(stat()==G.project(body,db).rows[6].cap)
            body.baseStats[6]=30
            assert(stat()==30)
            body.baseStats[6]=9999
            local r=birth().rows[6]
            assert(r.bonus==3 and r.now==(stat()+501)//4+3)
        """)

    def test_missing_data_is_never_an_offer_of_zero_seeds(self):
        self.vm.execute("""
            local function absent()
                assert(not birth() and not I.cost(goalD,body,matter,p,1))
            end
            assert(birth())
            for _,k in ipairs({'parents','grandparents','size','kind','personality','level','plus','baseStats'}) do
                local old=matter[k]
                matter[k]=nil
                absent()
                matter[k]=old
            end
            matter.parents[2]='unknown'
            absent()
            matter.parents[2]='Z'
            for _,v in ipairs({0,-1,10000,'?',0.1}) do
                matter.baseStats[5]=v
                absent()
            end
            matter.baseStats[5]=100
            assert(birth())
            assert(not I.project(goalD,body,body,p))
            p.buildCaps=nil
            absent()
        """)

    def test_cached_thresholds_with_changing_families_and_builds(self):
        self.vm.execute("""
            -- More pedigrees than cache buckets, including sparse ancestry.
            local names={'D','P','Q','Z'}
            for n=0,624 do
                local a,b,c,d=names[n%5],names[(n//5)%5],names[(n//25)%5],names[(n//125)%5]
                body.parents,matter.parents={a,b},{c,d}
                goalD.focus,goalD.size=1+n%6,n%7<4 and 'S' or 'L'
                local r=birth()
                local total=0
                for i,row in ipairs(r.rows) do
                    local score=P.score(i,{'D','Q'},{a,b,c,d},p.buildFamilies)
                    local cap=P.limit('ゴールデンスライム',i,goalD.size,70,score,P.targetNature(goalD.focus))
                    assert(row.score==score and row.cap==cap)
                    assert(row.predicted==G.forecast(row.now,cap,i,7,1))
                    total=total+(cap-row.predicted+2)//3
                end
                assert(total==r.seedTotal and total==I.cost(goalD,matter,body,p))
            end
        """)


if __name__ == "__main__":
    unittest.main()
