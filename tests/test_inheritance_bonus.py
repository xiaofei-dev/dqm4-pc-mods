"""Check the enhancement term separately from the parent's trained stats."""
import unittest

import test_build_peak


class InheritanceBonus(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            I=require("build_inheritance")
            p=goldPolicy()
            map=p.buildFamilies
            body.parents,matter.parents={"D","P"},{"Q","Z"}
            key=P.catalogKey(goalD.species,map)
            function project()
                return assert(I.project(goalD,body,matter,p,1))
            end
        """)

    def test_separate_integer_terms_stat_floor_and_invalid_inputs(self):
        self.vm.execute("""
            body.personality="普通"
            body.baseStats[6],matter.baseStats[6]=702,501
            local t=project()
            local r=t.rows[6]
            -- A single combined floor would give 350 instead of 349.
            assert(((702+501)/4+70*(1077+850)/(2*1362))//1==350)
            assert(r.now==349 and r.bonus==49)
            body.baseStats[6],matter.baseStats[6]=1,1
            assert(project().rows[6].now==59)
            assert(I.born(200,203,0)==100)
            assert(I.bonus(key,6,70,10,1077,850)==49)
            assert(I.bonus(key,6,0,10,1077,850)==0)
            for _,bad in ipairs({false,"?",-1,0.5,10000}) do
                assert(I.bonus(key,bad,70,10,1077,850)==0)
                assert(I.bonus(key,6,bad,10,1077,850)==0)
                assert(I.bonus(key,6,70,bad,1077,850)==0)
                assert(I.bonus(key,6,70,10,bad,850)==0)
                assert(I.bonus(key,6,70,10,1077,bad)==0)
            end
            assert(I.bonus("unknown",6,70,10,1077,850)==0)
            assert(I.bonus(key,6,70,10,1077,nil)==0)
            body.grandparents[1]="unknown"
            assert(not I.caps(body,map) and not I.project(goalD,body,matter,p,1))
        """)

    def test_bound_against_every_birth_nature_and_size(self):
        self.vm.execute("""
            local natures={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
                "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
            for _,id in ipairs({key,"メタルスライム","タイムマスター","ダークドレアム","ドラゴン"}) do
                for i=1,6 do
                    for score=0,10 do
                        for _,plus in ipairs({1,10,70,100}) do
                            local low=math.huge
                            for _,nature in ipairs(natures) do
                                for _,size in ipairs({"S","L"}) do
                                    local cap=assert(P.limit(id,i,size,plus,score,nature))
                                    low=math.min(low,(plus*(1123+437))//(2*cap))
                                end
                            end
                            assert(I.bonus(id,i,plus,score,1123,437)==low)
                        end
                    end
                end
            end
        """)

    def test_same_child_lineage_different_parent_caps_and_inventory(self):
        self.vm.execute("""
            goalD.fresh="0123456789abcdef"
            p.reworkItems={}
            local function check()
                local t=project()
                local a,b=I.caps(body,map),I.caps(matter,map)
                local v,w=I.base(body,map),I.base(matter,map)
                local rows=t.profiles or {t.rows}
                for _,profile in ipairs(rows) do
                    for i,row in ipairs(profile) do
                        local n=P.targetNature(i)
                        local top=math.max(P.limit(key,i,"S",70,row.score,n),P.limit(key,i,"L",70,row.score,n))
                        local expected=(70*(a[i]+b[i]))//(2*top)
                        assert(row.bonus==expected)
                        assert(row.now==math.min(row.cap,math.max(10,(v[i]+w[i])//4)+expected))
                    end
                end
                local total,count,largest,fit=I.cost(goalD,matter,body,p,1)
                assert(total==t.seedTotal and count==t.count and largest==t.largest)
                assert(fit==I.fit(rows,v,w))
                return t
            end
            local old=check()
            local caps=I.caps(body,map)
            -- The child's lineage and plus stay the same. The parent's
            -- own grandparents nevertheless change the bonus numerator.
            body.grandparents={"D","P","Q","Z"}
            local next=check()
            assert(next.score==old.score and next.plus==old.plus)
            assert(next.rows[6].bonus>old.rows[6].bonus and I.caps(body,map)~=caps)
            body.size,body.personality="L","普通"
            local pending=check()
            assert(pending.adjustmentPending and #pending.profiles==2)
            p.reworkItems[1]={nature=true,size=true}
            local ready=check()
            assert(not ready.adjustmentPending and not ready.profiles)
            assert(ready.seedTotal<=pending.seedTotal)
            for i,row in ipairs(ready.rows) do assert(row.bonus==pending.rows[i].bonus) end
        """)

    def test_living_stats_and_last_level_take_precedence(self):
        self.vm.execute("""
            p.buildSeedMode="strict"
            body.baseStats,matter.baseStats={9999,9999,9999,9999,9999,900},{9999,9999,9999,9999,9999,528}
            local C=require("build_condition")
            local r=assert(C.assess(p,1,body,matter,db))
            assert(r.condition.cost==9 and r.training[body.id]==38 and r.training[matter.id]==37)
            body.level,matter.level=100,100
            local blocked=assert(C.assess(p,1,body,matter,db))
            assert(blocked.condition.blocked and blocked.condition.saving==0)
            assert(blocked.condition.minimum==9 and not next(blocked.training))
            body.baseStats[6]=1000
            local t=project()
            assert(t.full and t.seedTotal==0 and not C.assess(p,1,body,matter,db))
            local m=known(mon("09","D","a","b","c"),{"D","Q"},{"D","P","Q","Z"})
            m.level,m.plus=1,t.plus
            for i,row in ipairs(t.rows) do m.baseStats[i]=row.now end
            m.baseStats[6]=400
            local g=require("build_growth").project(m,db)
            assert(g.rows[6].now==400 and g.rows[6].seeds==12 and not g.full)
            assert(I.base(m,map)[6]==400)
            assert(require("build_rework").freshFits(p,1,body,matter))
            p.builds[1].secondary=5
            assert(t.rows[5].score==6 and require("build_dual").target(p.builds[1],map)==8)
            assert(not require("build_rework").freshFits(p,1,body,matter))
        """)


if __name__ == "__main__":
    unittest.main()
