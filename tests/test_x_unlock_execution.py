"""Reserve exceptions must stay tied to a selected, unregistered X route."""
import unittest

import test_resume_journal


class XUnlockExecutionTests(unittest.TestCase):
    def setUp(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            policy={wantedSpecies={'outer','dragon','lower'},xGoals={outer=true,dragon=true},
                thresholds={x=5,y=5}}
            function unlock(first,second,child)
                local r=row(first,second)
                r.species,r.wantedTarget,r.wantedFinal=child or 'dragon','outer',true
                return r
            end
            function ingredient(first,second,child)
                local r=row(first,second)
                r.species,r.wantedTarget,r.xRouteGoal=child or 'carrier','outer','outer'
                return r
            end
            function prepare(...)
                return B.prepare({...},raw,'room',policy)
            end
        """)

    def test_rare_floor_survives_review_execution_and_old_resume_records(self):
        self.vm.execute("""
            raw.registered.carrier=true
            local r=ingredient(a,b)
            assert(D.start(assert(prepare(r)),raw,'room',0,j,{}))
            policy.coopRare={x=true}
            policy.thresholds.x=99
            assert(not prepare(r) and not prepare(unlock(a,b)))
            assert(#assert(J.open(file):inspect(raw,policy)).pairs==0)
            -- Leave one rare talent on a. It must appear in the confirmed
            -- child, even if an older preview selected a different talent.
            b.skills[1].id='plain'
            local job=assert(prepare(r))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            r.skills[1]='plain'
            assert(not prepare(r))
            job.rows[1].skills[1]='plain'
            assert(not B.recheck(job,raw))
        """)

    def test_only_one_exact_birth_gets_the_override(self):
        self.vm.execute("""
            local r=unlock(a,b)
            assert(prepare(r))
            assert(not prepare(r,unlock(c,d)))
            assert(prepare(r,unlock(c,d,'outer')))
            assert(not prepare(r,row(c,d)))
            assert(not prepare(unlock(a,b,'lower')))
            r.wantedFinal=nil
            assert(not prepare(r))
            r.wantedTarget=nil
            assert(not prepare(r))
            r=unlock(a,b)
            raw.registered.dragon=true
            assert(not prepare(r))
            raw.registered.dragon=nil
            a.favorite=true
            assert(not prepare(r))
            a.favorite=false
            b.level=1
            assert(not prepare(r))
            b.level,b.plus=20,20
            assert(not prepare(r))
        """)

    def test_same_registered_carrier_can_be_born_on_both_pedigree_branches(self):
        self.vm.execute("""
            raw.registered.carrier=true
            local job=assert(prepare(ingredient(a,b),ingredient(c,d)))
            assert(B.confirm(job,raw,'room'))
            for i,r in ipairs(job.rows) do
                assert(r.xRouteGoal=='outer' and r.policy.xUnlock and not r.wantedFinal)
                assert(r.xReserveLoss.x==1 and r.xReserveLoss.y==1)
                assert(B.recheck(job,raw))
                local id=tostring(i+5)
                assert(B.advance(job,raw,'room',i*2,function()
                    return true,nil,id
                end))
                local kept={}
                for _,m in ipairs(raw.monsters) do
                    if m.id~=r.a and m.id~=r.b then kept[#kept+1]=m end
                end
                kept[#kept+1]=mon(id,'carrier')
                raw.monsters=kept
                assert(B.advance(job,raw,'room',i*2+1))
            end
            assert(job.state=='done' and job.quota.x==0 and job.quota.y==0)
        """)

    def test_ingredient_must_still_belong_to_an_open_x_before_native_dispatch(self):
        self.vm.execute("""
            local r=ingredient(a,b)
            assert(not prepare(r,row(c,d)))
            r.xRouteGoal=nil
            assert(not prepare(r))
            r.xRouteGoal='dragon'
            assert(not prepare(r))
            r.wantedTarget,r.xRouteGoal='lower','lower'
            assert(not prepare(r))
            assert(not prepare(ingredient(a,b,'outer')))
            assert(not prepare(ingredient(a,b,'dragon')))
            r=ingredient(a,b)
            b.level=1
            assert(not prepare(r))
            b.level=20
            b.party,b.protected=true,true
            assert(not prepare(r))
            b.party,b.protected=false,false
            local job=assert(prepare(r))
            local driver=assert(D.start(job,raw,'room',0))
            assert(D.tick(driver,api,1,'room','parents_and_child',1)=='child_submitted')
            assert(D.tick(driver,api,1,'room','skills',2)=='skills_selected')
            raw.registered.outer=true
            local submitted=false
            api.confirm=function() submitted=true;return true end
            assert(D.tick(driver,api,1,'room','final_confirm',3)=='stopped')
            assert(not submitted and driver.commits==0 and job.state=='stopped')
            assert(not prepare(r))
        """)

    def test_resume_uses_the_same_ingredient_for_the_same_active_route_only(self):
        self.vm.execute("""
            raw.registered.carrier=true
            local left,right=ingredient(a,b),ingredient(c,d)
            assert(D.start(assert(prepare(left,right)),raw,'room',0,j,{}))
            local function read() return assert(J.open(file):inspect(raw,policy)).pairs end
            local pairs=read()
            assert(#pairs==2 and not pairs[1].wantedFinal)
            for _,r in ipairs(pairs) do
                assert(r.xRouteGoal=='outer' and r.wantedTarget=='outer' and r.species=='carrier')
            end
            local function resume(r)
                return D.start(assert(prepare(r)),raw,'room',1,J.open(file),{resuming=true})
            end
            local wrong=ingredient(a,b)
            wrong.wantedTarget,wrong.xRouteGoal='dragon','dragon'
            assert(not resume(wrong))
            assert(not resume(ingredient(a,b,'other')))
            assert(resume(left))
            assert(#read()==2)
            policy.thresholds={}
            assert(not resume(row(a,b)))
            raw.registered.outer=true
            assert(#read()==0 and not prepare(left))
            raw.registered.outer=nil
            policy.xGoals.outer=nil
            assert(#read()==0 and not prepare(left))
        """)

    def test_an_incidental_s_goal_on_an_x_path_is_recorded_as_a_final_birth(self):
        self.vm.execute("""
            local target=ingredient(a,b,'lower')
            target.wantedFinal=true
            assert(D.start(assert(prepare(target)),raw,'room',0,j,{}))
            local report=assert(J.open(file):inspect(raw,policy))
            assert(#report.pairs==1 and report.pairs[1].wantedFinal and report.pairs[1].xRouteGoal=='outer')
            local different=prepare(ingredient(a,b,'lower'))
            if different then
                assert(not D.start(different,raw,'room',1,J.open(file),{resuming=true}))
            end
            raw.registered.lower=true
            assert(#assert(J.open(file):inspect(raw,policy)).pairs==0)
            assert(not prepare(target))
        """)

    def test_final_birth_can_use_reserved_material_but_does_not_recycle_surplus(self):
        self.vm.execute("""
            policy.thresholds={x=4}
            policy.materialClaims={
                ['1']={units={future=1},items={}},
                ['2']={units={future=2},items={}}}
            assert(not prepare(row(a,b)))
            local r=unlock(a,b)
            assert(not prepare(r,row(c,d)))
            assert(not prepare(row(c,d),r))
            local job=assert(prepare(r))
            assert(B.confirm(job,raw,'room'))
            assert(B.recheck(job,raw))
            assert(B.advance(job,raw,'room',1,function(entry)
                assert(entry.a==a.id and entry.b==b.id and entry.species=='dragon')
                return true,nil,'9'
            end))
            assert(job.quota.x==0)
            raw.monsters={c,d,e,mon('9','dragon')}
            raw.registered.dragon=true
            assert(B.advance(job,raw,'room',2) and job.state=='done')
            assert(not prepare(row(c,d)))
        """)

    def test_native_submit_rechecks_registration_and_receipt(self):
        self.vm.execute("""
            local job=assert(prepare(unlock(a,b)))
            local driver=assert(D.start(job,raw,'room',0))
            assert(D.tick(driver,api,1,'room','parents_and_child',1)=='child_submitted')
            assert(D.tick(driver,api,1,'room','skills',2)=='skills_selected')
            raw.registered.dragon=true
            local submitted=false
            api.confirm=function() submitted=true;return true end
            assert(D.tick(driver,api,1,'room','final_confirm',3)=='stopped')
            assert(not submitted and driver.commits==0 and job.state=='stopped')
            raw.registered.dragon=nil
            local again=assert(prepare(unlock(a,b)))
            assert(B.confirm(again,raw,'room'))
            assert(B.advance(again,raw,'room',1,function() return true,nil,'9' end))
            raw.monsters={c,d,e,mon('9','other')}
            assert(not B.advance(again,raw,'room',2) and again.state=='stopped')
        """)

    def test_conflicting_six_talents_do_not_authorize_a_changed_native_inheritance(self):
        self.vm.execute("""
            a.skills={{id='L',points=1},{id='M',points=2},{id='N',points=3}}
            b.skills={{id='P',points=1},{id='Q',points=2},{id='R',points=3}}
            policy.thresholds={L=2,M=2,N=2,P=2,Q=2,R=2}
            local pair=unlock(a,b)
            pair.skills,pair.skillPoints={'L','Q','N'},{1,2,3}
            local job=assert(prepare(pair))
            assert(B.confirm(job,raw,'room'))
            assert(B.advance(job,raw,'room',1,function() return true,nil,'9' end))
            local born=mon('9','dragon')
            born.skills={{id='L',points=1},{id='Q',points=2},{id='R',points=3}}
            raw.monsters={c,d,e,born}
            raw.registered.dragon=true
            assert(not B.advance(job,raw,'room',2) and job.state=='stopped')
        """)

    def test_recovery_reprices_exact_child_and_rejects_a_different_selected_x(self):
        self.vm.execute("""
            local r=unlock(a,b)
            local job=assert(prepare(r))
            assert(D.start(job,raw,'room',0,j,{}))
            local report=assert(J.open(file):inspect(raw,policy))
            assert(#report.pairs==1 and report.pairs[1].wantedTarget=='outer')
            assert(report.pairs[1].wantedFinal and report.pairs[1].species=='dragon')
            local wrong=assert(prepare(unlock(a,b,'outer')))
            assert(not D.start(wrong,raw,'room',1,J.open(file),{resuming=true}))
            local thresholds=policy.thresholds
            policy.thresholds={}
            local changed=assert(prepare(row(a,b)))
            assert(not D.start(changed,raw,'room',1,J.open(file),{resuming=true}))
            policy.thresholds=thresholds
            local same=assert(prepare(r))
            assert(D.start(same,raw,'room',2,J.open(file),{resuming=true}))
            raw.registered.dragon=true
            assert(#assert(J.open(file):inspect(raw,policy)).pairs==0)
            raw.registered.dragon=nil
            policy.xGoals.dragon=nil
            assert(#assert(J.open(file):inspect(raw,policy)).pairs==0)
        """)

    def test_f5_does_not_downgrade_a_finished_shared_x_to_an_ordinary_pair(self):
        self.vm.execute("""
            policy.thresholds={}
            assert(D.start(assert(prepare(unlock(a,b),row(c,d))),raw,'room',0,j,{}))
            local reopened=J.open(file)
            local state=assert(reopened:load())
            assert(state.rows[1].xFinal)
            -- Real policies remove registered X species before F5 inspection.
            policy.xGoals.dragon=nil
            policy.wantedSpecies={'outer','lower'}
            raw.registered.dragon=true
            for _,legacy in ipairs({false,true}) do
                if legacy then
                    state.rows[1].xFinal,state.rows[1].wantedFinal=nil,nil
                    reopened.load=function() return state end
                end
                local report=assert(reopened:inspect(raw,policy))
                assert(#report.pairs==1 and report.pairs[1].a==c.id)
                assert(not next(report.held) and #report.skippedPairs==1)
                local model,text=require('recovery_view').build(report,raw,{species={}})
                assert(not model.freshPreview and text:find('F6',1,true) and report.routeNotice)
            end
        """)

    def test_verified_shared_birth_closes_only_that_goal_even_before_registration_refresh(self):
        self.vm.execute("""
            for _,owner in ipairs({'dragon','outer'}) do
                local second=ingredient(c,d)
                second.wantedTarget,second.xRouteGoal=owner,owner
                local job=assert(prepare(unlock(a,b),second))
                assert(B.confirm(job,raw,'room'))
                assert(B.advance(job,raw,'room',1,function() return true,nil,'9' end))
                raw.monsters={c,d,e,mon('9','dragon')}
                assert(B.advance(job,raw,'room',2) and job.state=='ready')
                assert(not raw.registered.dragon)
                local submitted=false
                B.advance(job,raw,'room',3,function() submitted=true;return true,nil,'10' end)
                assert(submitted==(owner=='outer'))
                raw.monsters={a,b,c,d,e}
            end
        """)

    def test_f5_counts_matching_receipt_before_replaying_leftover_route(self):
        self.vm.execute("""
            local nextStep=ingredient(c,d)
            nextStep.wantedTarget,nextStep.xRouteGoal='dragon','dragon'
            assert(D.start(assert(prepare(unlock(a,b),nextStep)),raw,'room',0,j,{}))
            assert(j:event(1,'submitted','9'))
            raw.monsters={c,d,e,mon('9','dragon')}
            for _,phase in ipairs({'submitted','born'}) do
                if phase=='born' then assert(j:event(1,'born','9',raw.monsters[4])) end
                local report=assert(J.open(file):inspect(raw,policy))
                assert(report.completed==1 and #report.pairs==0 and #report.skippedPairs==1)
                assert(not next(report.held) and report.routeNotice)
                local model=require('recovery_view').build(report,raw,{species={}})
                assert(model.freshPreview and model.actions[#model.actions].id=='freshPreview')
            end
        """)
