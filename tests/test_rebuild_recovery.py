"""A verified native receipt can protect a child, never authorize a retry."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import test_build_rework


class RebuildRecoveryTests(unittest.TestCase):
    def setUp(self):
        test_build_rework.ReworkTests.setUp(self)
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "resume"
        self.vm.globals().path = self.path.as_posix()
        self.vm.execute("""
            J=require('resume_journal')
            j=J.open(path)
            job=plan()
            row=job.rows[1]
            raw.nativeRoster,raw.pairSession=true,'local'
            raw.saveKey=nil
            child=known(mon('ab','D'),{'Q','D'},{'P','Z','D','Q'})
            child.pairIdentity,child.plus,child.reserve='child',70,true
            for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
            copy=known(mon('bc','D'),child.parents,child.grandparents)
            copy.pairIdentity,copy.plus,copy.skills='other',70,child.skills
            live={nativeRoster=true,pairSession='new',registered=raw.registered,monsters={child,copy}}
            function begin(phase)
                assert(j:begin(job,raw))
                assert(j:event(1,'submitting'))
                assert(j:event(1,'submitted',child.id))
                if phase=='born' then assert(j:event(1,'born',child.id,child)) end
            end
            function check()
                return assert(J.open(path):inspect(live,p))
            end
            function held()
                local report=check()
                assert(report.completed==1 and #report.pairs==0 and report.held[child.id])
                for id in pairs(report.held) do assert(id==child.id) end
                assert(not child.completed and not child.favorite and not child.completionToken)
                assert(p.builds[1].rework==body.completionToken)
            end
            function archive(legacy)
                local function identity(m)
                    local fields={'S','0','6'}
                    local function hex(s)
                        return ((s or ""):gsub(".",function(c) return ("%02x"):format(c:byte()) end))
                    end
                    for i=1,2 do fields[#fields+1]=hex(m.parents[i]) end
                    for i=1,4 do fields[#fields+1]=hex(m.grandparents[i]) end
                    m.buildIdentity=table.concat(fields,"\\t")
                end
                body.nickname="AA:11\\t5:q"
                identity(body)
                identity(matter)
                store=assert(require("completed_store").open(path))
                assert(store:bind(raw))
                assert(store:add(body,p.builds[1]))
                for _,b in ipairs({p.builds[1],job.policy.builds[1]}) do
                    b.rework=body.completionToken
                    b.redo={[b.rework]=true}
                end
                job.expected[body.id]=B.fingerprint(body)
                job.expected[matter.id]=B.fingerprint(matter)
                if legacy then raw.nativeRoster=nil end
            end
            function migrate()
                local prefs=require('synthesis_settings').open(path..'prefs')
                assert(prefs:setBuilds(p.builds,prefs:read().generation,db))
                p.builds=prefs:read().builds
                assert(not p.builds[1].rework and p.builds[1].fresh==body.completionToken)
                assert(store:bind(live))
                j.store=store
            end
        """)

    def test_migrated_receipt_keeps_only_the_child_and_accepts_new_work_in_the_same_slot(self):
        self.vm.execute("""
            archive(false)
            begin()
            migrate()
            local held=j:inspect(live,p)
            assert(held.held[child.id] and not next(held.rebuilds) and not next(held.pairs))
            assert(not held.held[copy.id] and not child.completed and not held.enabled)
            assert(held.text:find('#'..child.id,1,true))
            local other=known(mon('cd','P','a','c'))
            table.insert(live.monsters,other)
            local function nextJob(m)
                return {policy=assert(S.copy(p)),rows={{a=m.id,b=other.id,policy={},buildSlot=1,
                    buildFinal=false,buildRequired={a=true},species='P',skills={'a','b'},skillPoints={0,0}}},
                    expected={[m.id]=B.fingerprint(m),[other.id]=B.fingerprint(other)}}
            end
            assert(not j:begin(nextJob(child),live))
            assert(j:begin(nextJob(copy),live))
            local reopened=J.open(path)
            reopened.store=store
            local later=assert(reopened:inspect(live,p))
            assert(later.total==1 and later.completed==0 and later.held[child.id])
            assert(not next(later.rebuilds) and not later.held[copy.id] and not later.held[other.id])
            assert(not reopened:begin(nextJob(child),live))
            assert(reopened:discard())
            assert(not reopened:inspect(live,p).held[child.id])
        """)

    def test_migration_honors_archive_and_removal_even_before_a_snapshot_is_bound(self):
        self.vm.execute("""
            archive(false)
            begin('born')
            migrate()
            local other=known(mon(child.id,child.kind),child.parents,child.grandparents)
            other.plus,other.skills,other.pairIdentity=child.plus,child.skills,'reread'
            live.monsters[1]=other
            assert(j:inspect(live,p).held[child.id])
            assert(store:add(child))
            assert(not j:inspect(live,p).held[child.id] and store:verified(child))
            assert(store:remove(child))
            assert(not j:inspect(live,p).held[child.id] and child.completionRemoved)
            live.monsters[1]=child
            assert(not j:inspect(live,p).held[child.id])
        """)

    def test_migrated_child_needs_exact_evidence_and_cannot_revive_a_pending_receipt(self):
        self.vm.execute("""
            archive(false)
            begin()
            migrate()
            assert(j:inspect(live,p).held[child.id])
            local b=p.builds[1]
            local token=b.fresh
            b.fresh='1111222233334444'
            b.redo[b.fresh]=true
            assert(not j:inspect(live,p).held[child.id])
            b.fresh=token
            live.saveKey='another-profile'
            assert(not j:inspect(live,p).held[child.id])
            live.saveKey=nil
            child.grandparents[1]='Z'
            assert(not j:inspect(live,p).held[child.id])
            child.grandparents[1]='P'
            child.plus=69
            assert(not j:inspect(live,p).held[child.id])
            child.plus=70
            assert(j:inspect(live,p).held[child.id])
            table.insert(live.monsters,body)
            assert(not j:inspect(live,p).held[child.id])
            assert(not next(j:inspect(raw,p).pairs))
        """)

    def test_native_placement_stop_protects_only_receipt_without_writes(self):
        self.vm.execute("begin()")
        snapshot = self.path.with_suffix(".2").read_bytes()
        self.vm.execute("""
            held()
            live.nativeRoster,live.itemRoster=nil,true
            held()
            live.itemRoster=nil
            assert(not check().held[child.id])
            live.nativeRoster=true
            child.skills[1].points=child.skills[1].points+1
            assert(not check().held[child.id] and check().uncertain==1)
        """)
        self.assertEqual(snapshot, self.path.with_suffix(".2").read_bytes())

    def test_releases_changed_target_archive_foreign_or_unverified_identity(self):
        self.vm.execute("""
            raw.saveKey,live.saveKey='slot','slot'
            begin('born')
            held()
            child.level,child.skills[1].points=99,100
            held()
            child.completed=true
            assert(not check().held[child.id])
            child.completed=nil
            local goal=p.builds[1]
            goal.rework=nil
            assert(not check().held[child.id])
            goal.rework='fedcba9876543210'
            goal.redo={[goal.rework]=true}
            assert(not check().held[child.id])
            goal.rework=body.completionToken
            goal.redo={[goal.rework]=true}
            goal.size='L'
            assert(not check().held[child.id])
            goal.size='S'
            child.grandparents[1]='D'
            assert(not check().held[child.id])
            child.grandparents[1]='P'
            child.plus=69
            assert(not check().held[child.id])
            child.plus=70
            live.saveKey='foreign'
            assert(not check().held[child.id])
            live.saveKey='slot'
            table.insert(live.monsters,body)
            assert(not check().held[child.id])
            table.remove(live.monsters)
            held()
        """)

    def test_fresh_confirmation_cannot_spend_child_or_replay_completed_parents(self):
        self.vm.execute("""
            begin()
            local other=known(mon('cd','P','a','c'))
            table.insert(live.monsters,other)
            local function nextJob(m)
                return {policy=assert(S.copy(p)),rows={{a=m.id,b=other.id,policy={},
                    species='P',skills={'a','b'},skillPoints={0,0}}},
                    expected={[m.id]=B.fingerprint(m),[other.id]=B.fingerprint(other)}}
            end
            local journal=J.open(path)
            assert(not journal:begin(nextJob(child),live))
            assert(journal:begin(nextJob(copy),live))
            local report=check()
            assert(report.total==1 and report.completed==0)
            assert(report.held[child.id] and not report.held[copy.id])
            for _,pair in ipairs(report.pairs) do assert(pair.a==copy.id and pair.b==other.id) end
            assert(not journal:begin(nextJob(child),live))
            assert(journal:discard())
            assert(not check().held[child.id])
        """)

    def test_legacy_build_receipt_has_no_implicit_permission_or_hold(self):
        self.vm.execute("""
            raw.nativeRoster=nil
            begin('born')
            local report=check()
            assert(report.completed==1 and #report.pairs==0 and not next(report.held))
        """)

    def test_legacy_born_receipt_requires_unambiguous_matching_archive_and_lineage(self):
        self.vm.execute("""
            archive(true)
            begin('born')
            assert(not check().rebuilds[1])
            local report=assert(J.open(path):inspect(live,p,store))
            local proof=assert(report.rebuilds[1])
            assert(proof.id==child.id and proof.parent==body.id and proof.slot==1)
            assert(proof.token==body.completionToken and report.held[child.id])
            assert(not child.completed and not child.favorite)
            local journal=J.open(path)
            journal.store=store
            assert(journal:inspect(live,p).rebuilds[1])
            local rows=store.rows[body.id]
            rows[2]=rows[1]
            assert(not journal:inspect(live,p).rebuilds[1])
            rows[2]=nil
            rows[1].blood=rows[1].blood.."X"
            local rejected=journal:inspect(live,p)
            assert(not rejected.rebuilds[1] and not rejected.held[child.id])
        """)

    def test_legacy_submitted_receipt_cannot_infer_the_missing_token(self):
        self.vm.execute("""
            archive(true)
            begin()
            local report=assert(j:inspect(live,p,store))
            assert(report.completed==1 and not next(report.rebuilds) and not next(report.held))
        """)

    def test_manual_recovery_reopens_the_real_legacy_journal_and_archives_only_the_verified_child(self):
        self.vm.execute("""
            archive(true)
            assert(store:choose(body,'custom'))
            begin('born')
            local journal=J.open(path)
            journal.store=assert(require('completed_store').open(path))
            local prefs=require('synthesis_settings').open(path..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            local settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            local proof=assert(journal:inspect(live,p).rebuilds[1])
            local function repair()
                return require('build_rework').recover(1,proof,live,p,journal,journal.store,prefs,settings,db)
            end
            child.plus=69
            assert(not repair() and not child.completed)
            child.plus=70
            assert(repair())
            local saved=assert(require('completed_store').open(path))
            local records=assert(saved:bind(live))
            assert(records[child.id].choice=='custom' and not records[copy.id])
            assert(saved.rows[body.id] and not saved.live[body.id])
            assert(not repair() and not journal:inspect(live,p).rebuilds[1])
        """)

    def test_current_receipt_requires_expected_rework_authority_and_unchanged_anchors(self):
        self.vm.execute("""
            archive(false)
            table.insert(raw.monsters,copy)
            begin()
            j.store=store
            local proof=assert(j:inspect(live,p).rebuilds[1])
            assert(proof.id==child.id and proof.token==body.completionToken)
            copy.plus=69
            local report=assert(j:inspect(live,p))
            assert(report.foreign and not next(report.rebuilds) and not next(report.held))
            copy.plus=70
            child.parents[1]='Z'
            assert(not j:inspect(live,p).rebuilds[1])
        """)
