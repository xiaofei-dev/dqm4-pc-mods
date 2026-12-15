"""Only the selected monster build may spend its reserved talent copies."""
from pathlib import Path
import tempfile
import unittest

import test_monster_builds


class BuildHoldBatchTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vm.globals().file = (Path(tmp.name) / "build").as_posix()
        self.vm.execute("""
            D,J=require('batch_driver'),require('resume_journal')
            a,b=mon('1','P','rare','extra'),mon('2','Q','rare','b')
            raw={monsters={a,b},registered={P=true,Q=true,D=true,Z=true},saveKey='replay'}
            build=goal('D','rare','b','c')
            p={builds={[2]=build},thresholds={rare=50,extra=1},coopRare={rare=true}}
            function row(left,right)
                return {a=left.id,b=right.id,species='D',skills={'rare','b','c'},skillPoints={0,0,0}}
            end
            function step()
                local r=row(a,b)
                r.buildTarget,r.buildSlot,r.buildFinal='D',2,true
                r.buildRequired={rare=true,b=true,c=true}
                return r
            end
            function prepare(...)
                return B.prepare({...},raw,'room',p)
            end
        """)

    def test_review_and_dispatch_merge_two_rare_copies_without_unlocking_cleanup(self):
        self.vm.execute("""
            assert(not prepare(row(a,b)))
            local job=assert(prepare(step()))
            local r=job.rows[1]
            assert(r.buildReserveLoss.rare==1 and r.buildReserveLoss.extra==1)
            assert(not r.xReserveLoss and not r.policy.xUnlock)
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            local sent=0
            assert(B.advance(job,raw,'room',1,function(chosen)
                assert(chosen.buildSlot==2 and chosen.skills[1]=='rare')
                sent=sent+1
                return true,nil,'child'
            end))
            raw.monsters={mon('child','D','rare','b','c')}
            assert(B.advance(job,raw,'room',2))
            assert(job.state=='done' and sent==1 and job.policy.buildLocks.child==2)
            assert(job.quota.rare==0 and job.quota.extra==0 and p.thresholds.rare==50)
        """)

    def test_recovery_rebinds_build_before_replaying_same_parents_and_talents(self):
        self.vm.execute("""
            assert(D.start(assert(prepare(step())),raw,'room',0,J.open(file),{}))
            local function inspect() return assert(J.open(file):inspect(raw,p)) end
            local report=inspect()
            assert(#report.pairs==1)
            local old=report.pairs[1]
            assert(old.buildSlot==2 and old.buildTarget=='D' and old.buildRequired.rare)
            p.builds[2]=goal('D','rare','other','c')
            assert(#inspect().pairs==0)
            p.builds[2]=build
            resume=inspect().pairs
            local rows,s=scan({a,b},p.builds,p)
            assert(#rows==1 and rows[1].buildSlot==2 and rows[1].buildFinal)
            local selected=assert(Search.subset(s,rows))
            assert(selected[1].buildReserveLoss.rare==1 and not selected[1].xReserveLoss)
            local retry=assert(B.prepare(selected,raw,'room',s.policy,report.remainingOriginalStock))
            assert(D.start(retry,raw,'room',1,J.open(file),{resuming=true}))
            assert(B.recheck(retry,raw))
        """)

    def test_only_an_active_build_can_override_evolution_material_claims(self):
        self.vm.execute("""
            p.thresholds={high=1}
            p.materialClaims={[a.id]={units={high=1},items={{id='extra',path={'high'},unit=1}}}}
            assert(not prepare(row(a,b)))
            local job=assert(prepare(step()))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            job.rows[1].skills[1]='extra'
            assert(not B.recheck(job,raw))
            local sent=false
            assert(not B.advance(job,raw,'room',1,function() sent=true;return true end))
            assert(not sent)
        """)

    def test_invalid_build_tag_or_protected_parent_does_not_gain_a_waiver(self):
        self.vm.execute("""
            for _,key in ipairs({'buildTarget','buildSlot','buildRequired'}) do
                local r=step()
                r[key]=nil
                assert(not prepare(r),key)
            end
            for _,key in ipairs({'goalSkill','materialParent'}) do
                local r=step()
                r[key]='other'
                assert(not prepare(r),key)
            end
            local wrong=step()
            wrong.buildTarget='P'
            assert(not prepare(wrong))
            wrong=step()
            wrong.skills[2]='extra'
            assert(not prepare(wrong))
            a.level=1
            assert(not prepare(step()))
            a.level,a.favorite=30,true
            assert(not prepare(step()))
            a.favorite=false
            raw.monsters[3]=mon('done','D','rare','b','c')
            assert(not prepare(step()))
        """)

    def test_two_intermediate_steps_warn_and_can_spend_the_last_online_copy_together(self):
        self.vm.execute("""
            local c,d=mon('3','P','rare','extra'),mon('4','Q','other','b')
            b.skills[1].id='other'
            raw.monsters={a,b,c,d}
            p.builds[1]=goal('Z','a')
            local function middle(left,right,slot)
                local r=row(left,right)
                r.skills={'extra','b','c'}
                r.buildSlot,r.buildTarget=slot,p.builds[slot].species
                r.buildFinal,r.buildRequired=false,{}
                return r
            end
            local left,right=middle(a,b,1),middle(c,d,2)
            local job=assert(prepare(left,right))
            local search={raw=raw,db=db,index=index,policy=job.policy,byId={}}
            for _,m in ipairs(raw.monsters) do search.byId[m.id]=m end
            require('synth_locale').set('zh-Hans')
            local review=require('workshop_ui').batchConfirmation
            local single=assert(review(search,assert(prepare(left)).rows))
            assert(single.onlineWarning:find('份数减少',1,true))
            assert(not single.onlineWarning:find('最后一份',1,true))
            for _,r in ipairs(job.rows) do
                assert(r.buildReserveLoss.rare==1 and not r.xReserveLoss)
                assert(r.buildOnlineLoss.rare==1 and not r.buildOnlineLoss.extra)
            end
            local both=assert(review(search,job.rows))
            assert(not both.xReserveWarning and both.onlineWarning:find('最后一份',1,true))
            assert(both.onlineWarning:find('rare',1,true))
            assert(both.confirmText:find(both.onlineWarning,1,true)==1)
            assert(B.confirm(job,raw,'room'))
            for i=1,2 do
                assert(B.recheck(job,raw))
                local child='middle'..i
                assert(B.advance(job,raw,'room',2*i,function(r)
                    assert(r.buildSlot==i and not r.buildFinal)
                    return true,nil,child
                end))
                local newborn=mon(child,'D','extra','b','c')
                if i==1 then raw.monsters={newborn,c,d}
                else raw.monsters={raw.monsters[1],newborn} end
                assert(B.advance(job,raw,'room',2*i+1))
            end
            assert(job.state=='done' and not require('parent_policy').stock(raw.monsters).rare)
        """)

    def test_mixed_batch_charges_the_same_surplus_only_once(self):
        self.vm.execute("""
            local c,d=mon('3','P','rare','extra'),mon('4','Q','rare','b')
            raw.monsters={a,b,c,d}
            p.thresholds={rare=3}
            local ordinary=row(c,d)
            assert(prepare(ordinary))
            assert(not prepare(step(),ordinary))
            p.thresholds.rare=2
            local job=assert(prepare(step(),ordinary))
            assert(B.confirm(job,raw,'room') and job.quota.rare==2)
            for i=1,2 do
                assert(B.recheck(job,raw))
                local newborn='child'..i
                assert(B.advance(job,raw,'room',2*i,function() return true,nil,newborn end))
                assert(job.quota.rare==2-i)
                local r,kept=job.rows[i],{}
                for _,m in ipairs(raw.monsters) do
                    if m.id~=r.a and m.id~=r.b then kept[#kept+1]=m end
                end
                kept[#kept+1]=mon(newborn,'D','rare','b','c')
                raw.monsters=kept
                assert(B.advance(job,raw,'room',2*i+1))
            end
            assert(job.state=='done')
        """)


if __name__ == '__main__':
    unittest.main()
