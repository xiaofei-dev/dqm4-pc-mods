"""Continue incomplete fresh pedigrees against a comparable six-stat baseline."""
import unittest

import test_new_copy


class FreshProgress(unittest.TestCase):
    def setUp(self):
        test_new_copy.NewCopyTests.loose(self, True)
        self.vm.execute("""
            release()
            db.species.Z.catalogId="ゲリュオン"
            db=setmetatable({},{__index=db})
            R.setCaps(p,db)
            p.materialItems={["情熱家"]=2,S=2}
            p.reworkItems.materialItems=p.materialItems
            b=p.builds[1]
            G=require("build_growth")
            I=require("build_inheritance")
            body.id,body.personality="base","情熱家"
            body.parents={"ゆうれいせんちょう","D"}
            body.grandparents={"ゆうれいせんちょう","ぴぴぼう","D","ハデスナイト"}
            body.baseStats={241,805,535,982,986,773}
            high.personality,high.plus="普通",47
            high.parents={"タイムマスター","モヒカント"}
            high.grandparents={"ムーンフェイス","エビルマスター"}
            high.baseStats={1080,369,600,483,555,530}
        """)

    def test_incomplete_primary_and_secondary_compare_at_target(self):
        self.vm.execute("""
            local c=P.check(p,1,body)
            assert(not c.met and c.score==6 and c.goal==7 and c.secondaryScore==8 and c.secondaryGoal==9)
            assert(G.current(body,p,1).seedTotal==129 and not G.reworkTarget(body,p,1))
            assert(G.progressCost(body,p,1)==130)
            assert(I.project(b,body,high,p,1,true).seedTotal==135)
            local child=I.material(b,body,high,p,1)
            assert(child.seedTotal==116 and child.score==7 and child.rows[5].score==9)
            local step=assert(cond.progress(p,1,body,high))
            assert(step.before==130 and step.after==116 and cond.intermediate(p,1,body,high))
            assert(not require("build_rework").freshFits(p,1,body,high))
            assert(not cond.assess(p,1,body,high,db))
            assert(not G.project(body,db,b).target)
        """)

    def test_no_fictitious_book_or_missing_data_can_authorize_progress(self):
        self.vm.execute("""
            p.materialItems={}
            assert(I.material(b,body,high,p,1).seedTotal==135)
            assert(not cond.progress(p,1,body,high))
            local r=cond.assess(p,1,body,high,db)
            assert(r.condition.blocked and r.condition.original==130 and r.condition.cost==135)
            p.materialItems=nil
            assert(not cond.progress(p,1,body,high))
            p.materialItems={["情熱家"]=1}
            assert(cond.progress(p,1,body,high))
            p.builds[2]={focus=2,size="S",species="D"}
            assert(not cond.progress(p,1,body,high))
            p.builds[2]=nil
            body.completionUnverified=true
            assert(not G.progressCost(body,p,1) and not cond.progress(p,1,body,high))
            body.completionUnverified=nil
            body.completed=true
            assert(not G.progressCost(body,p,1))
            body.completed=nil
            body.baseStats[5]=nil
            assert(not G.progressCost(body,p,1) and not cond.progress(p,1,body,high))
        """)

    def test_next_scan_reprices_actual_child_and_stops_on_plateau(self):
        self.vm.execute("""
            assert(cond.progress(p,1,body,high))
            local nextBody=known(mon("next","D","a","b","c"),{"Z","D"},
                {"タイムマスター","モヒカント","ゆうれいせんちょう","D"})
            nextBody.level,nextBody.plus,nextBody.personality=100,10,"情熱家"
            nextBody.baseStats={239,811,533,995,1024,773}
            assert(G.progressCost(nextBody,p,1)==113)
            local d=known(mon("donor","フェイスボール","other","extra"),
                {"フェイスボール","ポイズンリザード"},{"フェイスボール","ぴぴぼう"})
            d.level,d.plus,d.personality=100,50,"情熱家"
            d.baseStats={1190,681,342,590,556,696}
            local step=assert(cond.progress(p,1,nextBody,d))
            assert(step.before==113 and step.after>0 and step.after<step.before)
            assert(cond.intermediate(p,1,nextBody,d))
            d.baseStats=stats(20)
            assert(not cond.progress(p,1,nextBody,d))
            assert(cond.assess(p,1,nextBody,d,db).condition.blocked)
        """)

    def test_midlevel_estimate_cannot_release_current_body(self):
        self.vm.execute("""
            body.level=99
            local cost,estimated=G.progressCost(body,p,1)
            assert(cost and estimated and not cond.progress(p,1,body,high))
            local r=cond.assess(p,1,body,high,db)
            assert(r and r.training[body.id]==100 and r.condition.improving)
        """)

    def test_f9_rechecks_the_priced_material_profile(self):
        self.vm.execute("""
            -- Deliberately isolate live candidate pricing from the global
            -- feasibility filter tested with the real species catalogue.
            package.loaded.seed_certificates={}
            assert(p.buildSeedMode=="strict")
            local r,rows,s=checkScan({body,high},{"D"})
            assert(r.progress and r.progress.after==116 and #rows==1)
            local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,"room",s.policy))
            assert(job.rows[1].intermediate and not job.rows[1].reworkToken)
            assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
            job.policy.materialItems={}
            assert(not B.recheck(job,raw))
        """)

    def test_cross_species_spare_is_evidence_not_a_lock_or_permission(self):
        self.vm.execute("""
            package.loaded.seed_certificates={}
            assert(p.buildSeedMode=="strict")
            high.plus,high.personality,high.parents=85,"情熱家",{"ジャミ","ゴースト"}
            high.baseStats=stats(1500)
            local r,rows,s=checkScan({body,high,spare},{"Z"})
            assert(r.cross and r.cross.before==130 and r.cross.after>0 and r.cross.after<130)
            local chosen=assert(Search.subset(s,rows))
            local job=assert(B.prepare(chosen,raw,"room",s.policy))
            assert(job.rows[1].copyBefore==130 and job.rows[1].copyReturn==spare.id)
            assert(not job.rows[1].reworkToken and not job.rows[1].bridge and not job.policy.bridgeHolds)
            assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
            spare.completed=true
            assert(not B.recheck(job,raw) and not B.prepare(chosen,raw,"room",s.policy))
            spare.completed=nil
            assert(B.recheck(job,raw))
            spare.pairIdentity="different"
            assert(not B.prepare(chosen,raw,"room",s.policy))
            spare.pairIdentity="key-"..spare.id
            assert(B.recheck(job,raw))
            job.policy.bridgeOffers[1]=nil
            assert(not B.recheck(job,raw))
        """)


if __name__ == "__main__":
    unittest.main()
