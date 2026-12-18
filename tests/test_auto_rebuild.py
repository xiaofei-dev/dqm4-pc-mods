"""Exercise verified new-parent proposals and consecutive rebuild generations."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import test_build_alternative
import test_progressive_rework


class NativeChoice(unittest.TestCase):
    def setUp(self):
        test_build_alternative.FreshBirthTests.setUp(self)
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.vm.globals().root = (Path(folder.name) / "choice").as_posix()
        self.vm.execute("""
            for _,m in ipairs(list) do m.pairIdentity='uid-'..m.id end
            local original=Search.prepare
            function Search.prepare(raw,...)
                raw.pairSession,raw.nativeRoster='live',true
                return original(raw,...)
            end
        """)

    def test_unlinked_original_cannot_start_another_birth_or_hold_a_donor(self):
        self.vm.execute("""
            local prepare=Search.prepare
            function Search.prepare(...)
                local filter=assert(prepare(...))
                filter.blocked=p.blockedParents
                return filter
            end
            cache={}
            local planned,s,prior=report()
            assert(planned.autoFresh and B.prepare(prior,raw,'room',s.policy))
            p.blockedParents={[body.id]=true}
            local r,blocked,rows=report()
            assert(not hit and not r.autoFresh and not r.freshAlternative and not r.pair)
            assert(not next(r.held or {}) and count(rows)==0)
            s.policy.blockedParents=p.blockedParents
            assert(not B.prepare(prior,raw,'room',s.policy))
            -- Clearing the receipt restores the normal verified comparison.
            p.blockedParents=nil
            local ready,scan,action=report()
            assert(ready.autoFresh and B.prepare(action,raw,'room',scan.policy))
        """)

    def test_cache_review_and_exact_parents(self):
        self.vm.execute("""
            cache={}
            for i=1,2 do
                local r,s,rows=report()
                assert(hit==(i==2) or i==1 and not hit)
                assert(r.autoFresh and not r.reworkPaused and count(rows)==1)
                assert(uses(r.pair,fresh) and uses(r.pair,strong))
                assert(s.policy.buildAnchors[body.id]==1 and body.completed)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                local row=job.rows[1]
                assert(row.reworkFresh==body.id and not row.reworkParent)
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                row.reworkFresh=nil
                assert(not B.recheck(job,raw))
                for _,m in ipairs({fresh,strong,body}) do
                    local identity=m.pairIdentity
                    m.pairIdentity='another generation'
                    assert(not B.prepare(rows,raw,'room',s.policy))
                    m.pairIdentity=identity
                end
                raw.pairSession='new session'
                assert(not B.prepare(rows,raw,'room',s.policy))
                raw.pairSession='live'
                body.completionUnverified=true
                assert(not B.prepare(rows,raw,'room',s.policy))
                body.completionUnverified=nil
                s.policy.autoFresh=nil
                assert(not B.prepare(rows,raw,'room',s.policy))
            end
        """)

    def test_new_pair_must_finish_both_lineages_and_old_wins_ties(self):
        self.vm.execute("""
            cache={}
            local goal=p.builds[1]
            goal.secondary=2
            local r,s,rows=report()
            assert(r.autoFresh and not hit and B.prepare(rows,raw,'room',s.policy))
            goal.secondary=1
            local invalid,t=report()
            assert(not hit and not invalid.autoFresh and not t.policy.autoFresh)
            assert(not B.prepare(rows,raw,'room',t.policy))
            goal.secondary=2
            weak.baseStats=body.baseStats
            local tie,u=report()
            assert(tie.pair and uses(tie.pair,body) and not tie.autoFresh)
            assert(not u.policy.autoFresh)
        """)

    def test_never_borrow_a_finished_donor_or_consume_an_unrequested_archive(self):
        self.vm.execute("""
            strong.completed,strong.completionToken=true,'aaaaaaaabbbbbbbb'
            local r,s,rows=report()
            assert(not r.autoFresh)
            for _,row in ipairs(rows) do assert(not uses(row,strong)) end
            strong.completed,strong.completionToken=nil,nil
            perfect()
            local goal=p.builds[1]
            goal.rework,goal.redo,goal.secondary=nil,nil,5
            body.archivedBuild={species=goal.species,focus=goal.focus,size=goal.size,skills=goal.skills}
            local _,checked,pairs=report()
            local pending=bp.report(p.builds,raw,db,checked,p)[1]
            assert(pending.finished and pending.secondaryPending and not pending.strict and not pending.adjust)
            assert(not checked.policy.autoFresh and checked.policy.buildLocks[body.id]==1)
            for _,row in ipairs(pairs) do assert(not uses(row,body) and not row.buildSlot) end
        """)

    def test_replacement_retains_the_archived_original_and_finishes_only_the_new_copy(self):
        self.vm.execute("""
            local store=assert(require('completed_store').open(root))
            local live={monsters=list,saveKey='replay'}
            assert(store:bind(live))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            local goal=p.builds[1]
            goal.rework,goal.redo=body.completionToken,{[body.completionToken]=true}
            goal.secondary,goal.reworkBest=2,12
            local token=body.completionToken
            local r,s,rows=report()
            assert(r.autoFresh)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            local prefs=require('synthesis_settings').open(root..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            local settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            local child=known(mon('ab','D','a','b','c'),{'D','Q'},{'D','P','Q','Z'})
            child.plus,child.level,child.pairIdentity=70,1,'uid-ab'
            child.baseStats={9999,9999,9999,9999,9999,9999}
            local row=job.rows[1]
            child.skills={}
            for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
            assert(B.advance(job,raw,'room',0,function()return true,nil,'ab'end))
            local result={nativeRoster=true,pairSession='live',saveKey='replay',monsters={child,body,weak}}
            assert(B.advance(job,result,'room',1,function() error('duplicate submit') end))
            assert(require('build_rework').transfer(result,job,store,prefs,settings,db))
            local saved=prefs:readLegacy().builds[1]
            assert(body.completed and body.completionToken==token and child.completed and child.completionToken~=token)
            assert(saved.secondary==2 and saved.fresh==token and saved.redo[token])
            assert(not saved.rework and not saved.reworkBest and not job.policy.autoFresh[1])
            assert(job.policy.buildLocks[child.id]==1)
        """)


class RepeatedProgress(unittest.TestCase):
    def setUp(self):
        test_progressive_rework.Progressive.setUp(self)

    def test_strict_nonprogress_cannot_be_repeated_after_leveling(self):
        self.vm.execute("""
            cache={}
            for _,best in ipairs({90,87,80}) do
                p.builds[1].reworkBest=best
                local rows,s=scan({body,matter},p.builds,p)
                assert(not hit)
                if best>87 then
                    assert(s.buildReport[1].progress.before==best and count(rows)==1)
                    assert(B.prepare(rows,raw,'room',s.policy))
                else
                    assert(count(rows)==0 and s.buildReport[1].condition.blocked)
                    assert(not cond.progress(p,1,body,matter))
                end
            end
        """)

    def test_verified_birth_is_saved_as_the_next_limit(self):
        self.vm.execute("""
            local store=assert(require('completed_store').open(root))
            assert(store:bind({monsters={body,matter},saveKey='replay'}))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            local goal=p.builds[1]
            goal.rework,goal.redo=body.completionToken,{[body.completionToken]=true}
            local job=plan()
            job.pairSession,raw.pairSession='live','live'
            local prefs=require('synthesis_settings').open(root..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            local settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            local m=known(mon('ab','D','a','b','c'),{'D','Q'},{'D','Q','P','Z'})
            m.plus,m.level,m.baseStats=70,1,stats(310)
            local row=job.rows[1]
            m.skills={}
            for i,id in ipairs(row.skills) do m.skills[i]={id=id,points=row.skillPoints[i]} end
            assert(B.advance(job,raw,'room',0,function() return true,nil,'ab' end))
            local result={nativeRoster=true,pairSession='live',saveKey='replay',monsters={m}}
            assert(B.advance(job,result,'room',1,function() error('duplicate submit') end))
            assert(require('build_rework').transfer(result,job,store,prefs,settings,db))
            local saved=prefs:readLegacy().builds[1]
            local t=assert(require('build_growth').reworkTarget(m,job.policy,1))
            assert(saved.rework==m.completionToken and saved.reworkBest==t.seedTotal)
            assert(saved.reworkBest>0 and saved.reworkBest<row.reworkProgress.before)
        """)

    def test_metal_slime_keeps_the_unadjusted_lv1_target_need(self):
        self.vm.execute("""
            -- Reproduce the reported families and MP. Hold unrelated stats
            -- high to isolate the effect of leveling in another personality.
            local b={species='メタルスライム',skills={'a'},focus=2,secondary=5,size='S',rework='0123456789abcdef',redo={['0123456789abcdef']=true}}
            local cap={rank=3,cap=10,key=b.species}
            local p={buildMaxPlus=true,buildSeedMode='strict',builds={b},buildCaps={cap}}
            local m={kind=b.species,id='3337f',completed=true,completionToken=b.rework,parents={'アンドレアル','メタルスライム'},grandparents={'ギガデーモン','アンドレアル','ジャミ','メタルスライム'},skills={{id='a'}},level=1,plus=10,personality='普通',pairIdentity='id',buildIdentity='cfg',size='S',baseStats={500,321,500,500,500,500}}
            local a={kind='ジャミ',parents={'ジャミ','まおうのつかい'}}
            local peak,dual,growth=require('build_peak'),require('build_dual'),require('build_growth')
            local v=peak.check(p,1,m)
            local raw={pairSession='live',monsters={m}}
            growth.observe(raw)
            assert(v.score==7 and v.goal==7 and v.secondaryScore==6 and v.secondaryGoal==9)
            assert(v.breed and not v.met and not v.secondaryMet)
            assert(peak.predict(b,m,a)==7 and dual.canPair(b,m,a) and dual.predict(b,m,a)==9)
            local t,approx,n=growth.reworkTarget(m,p,1)
            assert(t.seedTotal==67 and t.immediateSeedTotal==27 and not approx and n==67)
            m.level=100
            m.baseStats={9999,709,9999,9999,9999,9999}
            growth.observe(raw)
            local atCap,estimated,best=growth.reworkTarget(m,p,1)
            assert(atCap.seedTotal==67 and not estimated and best==67)
            m.pairIdentity='different'
            growth.observe(raw)
            assert(select(3,growth.reworkTarget(m,p,1))==67)
            b.secondary=nil
            b.reworkBest=17
            assert(select(3,growth.reworkTarget(m,p,1))==17)
        """)
