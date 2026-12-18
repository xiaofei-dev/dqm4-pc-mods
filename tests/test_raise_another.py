"""New copy preserves completed IDs and can also replace an unfinished candidate."""
import unittest
import test_completed_view
import test_build_teams


class RaiseAnotherTests(unittest.TestCase):
    def test_manual_lock_starts_separate_build_from_completed(self):
        vm=test_completed_view.CompletedViewTests.room(self)
        vm.execute("""
            press()
            local row=P.selected(ui)
            local link=assert(row.anotherLink)
            assert(link.slot==1 and link.reworkToken==first.completionToken and not link.disabled)
            local store=require('synthesis_settings').open()
            local generation=store:read().generation
            ui.dispatch('archiveAnother',first.id,{anotherSlot=1,reworkToken='ffffffffffffffff'})
            assert(store:read().generation==generation)
            P.action(ui,link,row.id)
            local b=assert(store:read().builds[1])
            assert(b.species==first.kind and #b.skills==#first.skills and b.fresh==first.completionToken)
            assert(b.redo[b.fresh] and not b.rework and first.completed and first.favorite and started==0)
            retrieve()
            ui.dispatch('completed')
            assert(#P.page(ui)==1)
            local original=P.selected(ui)
            assert(original.rebuildLink.slot==1 and original.anotherLink.slot==1)
            assert(not store:read().builds[2])
            assert(not original.detailActions[1].disabled)
            press()
            assert(ui.confirm and ui.confirm.action.id=='completedRemove')
            P.confirm(ui,true)
            assert(not first.completed and first.favorite and started==0)
            assert(store:read().builds[1].fresh==b.fresh)
        """)

    def setUp(self):
        test_build_teams.BuildTeamTests.setUp(self)
        self.vm.execute("""
            v=require('completed_view')
            R=require('build_roster')
            points=require('completed_points')
            b=teams.apply('team-daily',db)[1]
            function mon(uid)
                return {id=uid,kind=b.species,completionToken=uid:rep(16),completed=true,
                    level=50,plus=10,skills=b.skills,size=b.size,archivedBuild=b}
            end
            a,c=mon('a'),mon('c')
            raw={monsters={a,c}}
            policy={buildsEnabled=true,buildMaxPlus=true}
        """)

    def test_edit_reload_and_repeated_requests_keep_earlier_copies_out(self):
        self.vm.execute("""
            local own={b}
            local function request(m)
                local state={}
                local _,updated=editor.optimize(state,'freshBuild',1,own,raw,{{finished=true,body=m.id}},
                    {reworkToken=m.completionToken})
                own=assert(updated)
                assert(not R.match(own,raw.monsters)[1])
                assert(not own[1].rework and own[1].fresh==m.completionToken)
                assert(editor.action(state,'buildEdit',1,nil,own,db)=='refresh')
                local ok,saved=editor.action(state,'buildSave',1,nil,own,db)
                assert(ok=='save' and not R.match(saved,raw.monsters)[1])
                own=saved
            end
            request(a)
            assert(own[1].redo[c.completionToken])
            local born=mon('b')
            raw.monsters[3]=born
            assert(R.match(own,raw.monsters)[1]==born.id)
            request(born)
            assert(own[1].redo[a.completionToken] and own[1].redo[c.completionToken])
            assert(not editor.optimize({},'optimizeBuild',1,own,raw,{}))
            assert(not editor.optimize({},'cancelOptimizeBuild',1,own,raw,{}))
            local status,repeated=editor.optimize({},'freshBuild',1,own,raw,{},nil,db)
            assert(status=='save' and not repeated[1].rework and not repeated[1].redo[('d'):rep(16)])
            assert(not R.match(repeated,raw.monsters)[1])
            local state={slot=1}
            local code,noBody=editor.optimize(state,'freshBuild',2,{nil,b},{monsters={}},nil,nil,db)
            assert(code=='save' and state.slot==2 and noBody[2].species==b.species and not noBody[2].rework)
            assert(not editor.optimize(state,'freshBuild',2,noBody,raw,{}, {bodyId='missing'},db))
        """)

    def test_unfinished_body_exclusion_uses_its_identity_and_does_not_hide_tasks(self):
        self.vm.execute("""
            local candidate=mon('u')
            candidate.completed,candidate.completionToken,candidate.archivedBuild=nil,nil,nil
            candidate.buildSaveKey='current'
            local ranch={monsters={candidate},saveKey='current'}
            local old=require('completed_store').identityToken(ranch,candidate)
            local report={{body=candidate.id,status='Train this parent',short='Train',detail='Train to Lv.60'}}
            local state={slot=1}
            local ok,goals=editor.optimize(state,'freshBuild',1,{b},ranch,report,{bodyId=candidate.id},db)
            assert(ok=='save' and goals[1].fresh==old and goals[1].redo[old] and not goals[1].rework)
            assert(not candidate.completed and not candidate.completionToken and not R.match(goals,ranch.monsters)[1])
            candidate.level=100
            assert(not R.match(goals,ranch.monsters)[1])
            candidate.id='new'
            assert(R.match(goals,ranch.monsters)[1]=='new')
            report[1].body=candidate.id
            local slot=editor.projectSlots(ranch,db,{},goals,report,policy)[1]
            assert(slot.canStartFresh and slot.cells[1].short=='Train' and slot.overview.text=='Train to Lv.60')
            report[1].condition={blocked=true,cost=152}
            report[1].status,report[1].short='Scout the named ingredient','Scout'
            local blocked=editor.projectSlots(ranch,db,{},goals,report,policy)[1]
            assert(blocked.cells[1].short=='Scout' and blocked.overview.label==report[1].status)
        """)

    def test_other_slot_training_and_locks_are_independent(self):
        self.vm.execute("""
            local second=R.copy({b})[1]
            second.size=b.size=='S' and 'L' or 'S'
            c.archivedBuild,c.size=second,second.size
            local _,targets=editor.another({},1,{b,second},b,a,raw,db)
            assert(targets[1].redo[c.completionToken] and targets[1].redo[a.completionToken])
            assert(points.keptOriginal(targets,a) and not points.keptOriginal(targets,c))
            local locks=R.match(targets,raw.monsters,function(m,i)
                if m.size==targets[i].size then return 0 end
            end)
            assert(not locks[1] and locks[2]==c.id)
            local slot,item=v.anotherTarget(raw,{},db,targets,policy,a)
            assert(slot==1 and item==targets[1])
        """)

    def test_unbound_lock_never_truncates_or_overwrites(self):
        self.vm.execute("""
            local function resolve(builds,records)
                return v.anotherTarget(raw,records or {},db,builds,policy,a)
            end
            local slot,goal=resolve({})
            assert(slot==1 and #goal.skills==#b.skills)
            local other=teams.apply('team-goldboss',db)[1]
            assert(resolve({other,other,other,other})==false)
            assert(resolve({other,nil,other,other})==2)
            assert(not resolve({},{a={build=other}}))
            a.skills={b.skills[1],'undefined-skill'}
            assert(not resolve({}))
            a.skills=b.skills
            a.completionUnverified=true
            assert(not resolve({}))
            a.completionUnverified=nil
            policy.onlyTwoSkills=true
            assert(not resolve({}))
        """)
