"""A completed UID remains protected independently of plans and favourites."""
import unittest

import test_build_peak
import test_resume_journal
import test_scan_reuse
import test_scout_talents


class CompletedProtectionTests(unittest.TestCase):
    def test_book_pending_counts_but_switching_focus_cannot_reuse_the_body(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            perfect()
            body.completed,body.personality=true,'気まぐれ'
            local p=goldPolicy()
            p.protectFavorite,p.protectTeam,p.protectMaxPlus,p.maxPlus=false,false,false,100
            assert(S.bindBuilds(p,{body})[1]==body.id)
            assert(p.buildAdjustments[body.id]==1 and not S.eligible(body,p))
            -- The same three talents, two incompatible lineage targets.
            local mp=goal('D','a','b','c')
            mp.focus,mp.size=2,'S'
            p.builds={mp,goalD}
            R.setCaps(p,db)
            local matched=S.bindBuilds(p,{body})
            assert(not matched[1] and matched[2]==body.id and not p.buildAnchors)
            p.builds={mp}
            assert(not next(S.bindBuilds(p,{body})))
            assert(not p.buildAnchors and not p.buildBodies)
            local spare=known(mon('05','D','a','b','c'))
            spare.plus=70
            S.bindBuilds(p,{body,spare})
            assert(p.buildAnchors[spare.id]==1 and not p.buildAnchors[body.id])
            local result=bp.report(p.builds,{monsters={body},pedigree={}},db,nil,p)
            assert(not result[1] or result[1].body~=body.id)
            p.builds={}
            S.bindBuilds(p,{body,spare})
            assert(not S.eligible(body,p) and S.eligible(spare,p))
            assert(S.explain({body,spare},p).locked==1)
        """)

    def test_locked_donor_does_not_unlock_a_missing_talent_or_another_build(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local p=goldPolicy()
            body.completed=true
            p.protectFavorite,p.protectTeam=false,false
            local list={body,nature,mystery}
            local raw={monsters=list,registered={},pedigree={},pairSession='s'}
            local missing=require('build_skill_gate').check(goalD,db,index,raw)
            assert(#missing==1 and missing[1]=='b')
            local forecast=require('scout_tasks').forecast(raw,db,p,{})
            assert(forecast.wantedRoute.blocked[body.id])
            local rows,s=scan(list,p.builds,p)
            assert(not s.policy.buildAnchors and not s.policy.buildLocks[body.id])
            for _,row in ipairs(rows) do assert(row.a~=body.id and row.b~=body.id) end
            for _,m in ipairs(s.eligible) do assert(m.id~=body.id) end
            body.completed=nil
            assert(not require('build_skill_gate').check(goalD,db,index,raw))
            S.bindBuilds(p,list)
            assert(p.buildAnchors[body.id])
        """)

    def test_a_strict_spare_cannot_displace_an_already_locked_book_task(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            perfect()
            body.completed,body.personality=true,'気まぐれ'
            local spare=known(mon('05','D','a','b','c'),body.parents,body.grandparents)
            spare.plus=70
            for _,list in ipairs({{spare,body},{body,spare}}) do
                local p=goldPolicy()
                assert(S.bindBuilds(p,list)[1]==body.id)
                assert(p.buildAdjustments[body.id] and not p.buildLocks[spare.id])
                p.builds[2]=goalD
                R.setCaps(p,db)
                S.bindBuilds(p,list)
                assert(p.buildLocks[body.id] and p.buildLocks[spare.id])
            end
        """)

    def test_a_completed_egg_talent_counts_as_owned_but_not_as_another_donor(self):
        test_scout_talents.TalentTasks.setUp(self)
        self.vm.execute("""
            local m=carry('keeper',novice)
            m.completed=true
            local sections={}
            guide.append(raw,db,{}, {target=novice,copies=1},{},sections,true)
            assert(not sections[1] and not guide.detail(raw,db,novice,1))
            local donor=guide.detail(raw,db,novice,1,nil,true)
            assert(donor and donor.missing==1 and donor.reason)
            local missing=require('build_donors').missing({skills={novice}},db,nil,raw)
            assert(missing[1]==novice)
            carry('spare',novice)
            assert(not guide.detail(raw,db,novice,1,nil,true))
        """)

    def test_legacy_enhancement_anchors_do_not_claim_locked_monsters(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local p={builds={goal('D','a')},buildMaxPlus=true,buildCaps={{rank=7,cap=70}}}
            body.completed=true
            body.plus=69
            assert(not next(S.bindBuilds(p,{body})))
            assert(not p.buildAnchors and not p.buildLocks[body.id])
            body.plus=70
            assert(S.bindBuilds(p,{body})[1]==body.id)
        """)

    def test_a_book_pending_build_does_not_ask_for_its_own_locked_talents(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            perfect()
            body.completed,body.personality=true,'気まぐれ'
            local p=goldPolicy()
            local raw={monsters={body},registered={},pedigree={},pairSession='s'}
            S.bindBuilds(p,raw.monsters)
            local sections,claims={},{}
            require('scout_builds').append(raw,db,p,{}, {},claims,sections,false,nil,index)
            assert(#sections==1 and not claims.buildTalentCounts)
            local step=sections[1].members[1]
            assert(step.uid==body.id and step.action==P.book(6))
            local tree=require('build_tree').project(raw,db,index,goalD,1,nil,p)
            assert(not tree.waiting)
        """)

    def test_favourite_override_x_unlock_f9_and_final_dispatch(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            local p={maxPlus=0,protectTeam=false,protectFavorite=false,
                wantedSpecies={'birth'},xGoals={birth=true},wantedIgnoreLimits=true}
            local rare=row(a,b)
            rare.wantedTarget,rare.wantedFinal='birth',true
            a.favorite,a.protected,a.plus=true,true,100
            local job=assert(B.prepare({rare},raw,'room',p))
            a.completed=true
            assert(not B.prepare({rare},raw,'room',p))
            assert(not B.confirm(job,raw,'room'))
            a.completed=nil
            job=assert(B.prepare({rare},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            a.completed=true
            assert(not B.recheck(job,raw))
            local calls=0
            assert(not B.advance(job,raw,'room',1,function() calls=calls+1;return true end))
            assert(calls==0 and job.state=='stopped')
        """)

    def test_recovery_drops_only_the_completed_pair(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            assert(start({row(a,b),row(c,d)}))
            b.completed=true
            local report=see()
            assert(not report.foreign and #report.pairs==1 and report.pairs[1].a==c.id)
            assert(#report.skippedPairs==1 and report.skippedPairs[1].b==b.id)
            b.completed=nil
            assert(#see().pairs==2)
        """)

    def test_a_new_lock_blocks_point_allocation_verification(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            local job=assert(B.prepare({spend()},raw,'room'))
            assert(B.confirm(job,raw,'room'))
            assert(api.allocate())
            a.completed=true
            assert(not B.acceptAllocation(job,raw))
            a.completed=nil
            assert(B.acceptAllocation(job,raw))
        """)

    def test_completion_changes_invalidate_cached_search_even_below_level_floor(self):
        test_scan_reuse.RepeatScanTests.setUp(self)
        self.vm.execute("""
            run(false)
            run(true)
            raw.monsters[5].completed=true
            run(false)
            run(true)
            raw.monsters[2].completed=true
            local s,rows=run(false)
            for _,r in ipairs(rows) do assert(r.a~='b' and r.b~='b') end
            for _,m in ipairs(s.eligible) do assert(m.id~='b') end
            run(true)
        """)
