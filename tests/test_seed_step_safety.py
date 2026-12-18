"""Material steps keep their six-stat evidence and use current reserves on recovery."""
from pathlib import Path
import tempfile
import unittest

import test_seed_step_tasks


class SeedStepSafety(unittest.TestCase):
    def setUp(self):
        test_seed_step_tasks.SeedStepTasks.setUp(self)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vm.globals().path = (Path(tmp.name) / "steps").as_posix()
        self.vm.execute("""
            a.parents,a.grandparents={metal,'ミリエラ'},{metal,metal}
            left,right=young('ab',gold,{}, {},'L'),young('ac',cat)
            left.level,right.level=100,100
            left.baseStats={450,450,450,450,450,450}
            right.baseStats={500,500,500,500,500,500}
            left.skills=mon('x','x','rare','extra').skills
            right.skills=mon('y','y','rare','other').skills
            function offer(u,v)
                if lookup[u].kind==gold and lookup[v].kind==cat
                    or lookup[v].kind==gold and lookup[u].kind==cat then return {gold} end
                return {}
            end
            raw={monsters={a,left,right},nativeRoster=true,pairSession='1',saveKey='slot',registered={}}
            function plan(recovery)
                for _,m in ipairs(raw.monsters) do m.pairIdentity='g'..m.id end
                local f=assert(Search.prepare(raw,p,recovery and recovery.remainingOriginalStock))
                lookup=f.byId
                local s=assert(Search.begin(raw,db,index,offer,native,nil,f))
                s.policy,s.preparePreview=f.policy,require('selection_scope').new
                if recovery then
                    assert(Search.restrict(s,recovery.pairs))
                    s.resume=true
                end
                local done,rows
                repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
                local selected=assert(Search.subset(s,rows))
                assert(#selected==#rows)
                return selected,f
            end
            function preview()
                rows,filter=plan()
                assert(#rows==1 and rows[1].seedStep==3 and not next(rows[1].buildRequired))
                job=assert(B.prepare(rows,raw,'room',filter.policy,filter.stock))
            end
            function pending()
                journal=require('resume_journal').open(path)
                assert(B.confirm(job,raw,'room'))
                assert(journal:begin(job,raw))
            end
            function has(row,key)
                for _,id in ipairs(row.skills) do if id==key then return true end end
                return false
            end
            preview()
        """)

    def test_f5_reselects_filler_or_skips_unaffordable_material(self):
        self.vm.execute("""
            assert(not has(rows[1],'rare'))
            pending()
            p.thresholds={rare=1}
            local request=assert(journal:inspect(raw,p))
            assert(#request.pairs==1 and not next(request.pairs[1].buildRequired))
            local resumed,f=plan(request)
            local fresh=plan()
            assert(#resumed==1 and #fresh==1 and has(resumed[1],'rare') and has(fresh[1],'rare'))
            assert(not resumed[1].buildReserveLoss)
            assert(not B.prepare(rows,raw,'room',f.policy,f.stock))
            local retry=assert(B.prepare(resumed,raw,'room',f.policy,f.stock))
            assert(B.confirm(retry,raw,'room') and B.recheck(retry,raw))
            assert(journal:begin(retry,raw,{resuming=true}))
            p.thresholds.rare=2
            local blocked=assert(journal:inspect(raw,p))
            assert(#blocked.pairs==0 and blocked.routeNotice and #plan()==0)
        """)

    def test_two_slots_cannot_both_claim_the_last_surplus_on_recovery(self):
        self.vm.execute("""
            local function copy(t)
                if type(t)~='table' then return t end
                local x={}
                for k,v in pairs(t) do x[k]=copy(v) end
                return x
            end
            for _,list in ipairs({p.builds,p.reworkItems,p.buildCaps}) do list[2]=copy(list[1]) end
            for i=1,3 do
                local m=copy(raw.monsters[i])
                m.id='b'..i
                raw.monsters[3+i]=m
            end
            rows,filter=plan()
            assert(#rows==2 and rows[1].seedStep==3 and rows[2].seedStep==3)
            job=assert(B.prepare(rows,raw,'room',filter.policy,filter.stock))
            pending()
            for n=0,4 do
                p.thresholds={rare=n}
                local report=assert(journal:inspect(raw,p))
                local resumed,f=plan(report)
                assert(#resumed==math.min(2,4-n) and #resumed==#plan())
                for _,row in ipairs(resumed) do assert(not row.buildReserveLoss) end
                if #resumed>0 then
                    local retry=assert(B.prepare(resumed,raw,'room',f.policy,f.stock))
                    assert(B.confirm(retry,raw,'room') and B.recheck(retry,raw))
                end
            end
            p.thresholds=nil
            raw.monsters[6].baseStats=nil
            local report=assert(journal:inspect(raw,p))
            local remaining=plan(report)
            assert(#remaining==1 and remaining[1].a~='b3' and remaining[1].b~='b3')
        """)

    def test_f5_rejects_missing_and_changed_measurements(self):
        self.vm.execute("""
            pending()
            local original=right.baseStats
            right.baseStats=nil
            assert(#assert(journal:inspect(raw,p)).pairs==0 and #plan()==0)
            right.baseStats={1,1,1,1,1,1}
            assert(#assert(journal:inspect(raw,p)).pairs==0 and #plan()==0)
            right.baseStats=original
            assert(#assert(journal:inspect(raw,p)).pairs==1)
        """)

    def test_donor_only_step_cannot_gain_carrier_permissions_after_review(self):
        self.vm.execute("""
            job.rows[1].buildRequired[job.rows[1].skills[1]]=true
            assert(not B.confirm(job,raw,'room'))
            preview()
            job.policy.thresholds.rare=2
            assert(not B.confirm(job,raw,'room'))
            preview()
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            job.policy.thresholds.rare=2
            local called=false
            assert(not B.advance(job,raw,'room',1,function()called=true;return true end))
            assert(not called)
        """)

    def test_incomplete_legacy_record_is_readable_but_needs_f6(self):
        self.vm.execute("""
            assert(B.confirm(job,raw,'room'))
            job.rows[1].seedStats=nil -- serialize the old ST1 shape
            journal=require('resume_journal').open(path)
            assert(journal:begin(job,raw))
            local report=assert(journal:inspect(raw,p))
            assert(report.enabled and report.routeNotice and not report.damaged and #report.pairs==0)
            assert(#plan()==1)
        """)

    def test_changes_before_f9_after_f9_and_at_submission_never_reach_native_commit(self):
        self.vm.execute("""
            for _,m in ipairs({left,right}) do
                local original=m.baseStats
                for i=0,6 do
                    for _,phase in ipairs({'confirm','recheck','submit'}) do
                        preview()
                        if phase~='confirm' then assert(B.confirm(job,raw,'room')) end
                        if phase=='submit' then assert(B.recheck(job,raw)) end
                        if i==0 then m.baseStats=nil
                        else m.baseStats={table.unpack(original)}; m.baseStats[i]=m.baseStats[i]+1 end
                        if phase=='confirm' then assert(not B.confirm(job,raw,'room'))
                        elseif phase=='recheck' then assert(not B.recheck(job,raw))
                        else
                            local called=false
                            assert(not B.advance(job,raw,'room',1,function()called=true;return true end))
                            assert(not called)
                        end
                        m.baseStats=original
                    end
                end
            end
            left.baseStats=nil
            assert(not B.prepare(rows,raw,'room',filter.policy,filter.stock))
        """)


if __name__ == "__main__":
    unittest.main()
