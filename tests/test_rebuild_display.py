"""Exercise the planner, receipt and reopen projections used by the build UI."""
import unittest

import test_auto_rebuild
import test_build_rework
import test_mouse_panel
import test_rebuild_recovery


class RebuildDisplay(unittest.TestCase):
    def setUp(self):
        test_auto_rebuild.NativeChoice.setUp(self)
        self.vm.execute("""
            editor=require('build_view')
            tree=require('build_tree')
            r,s,rows=report()
            assert(r.autoFresh and body.completed)
            p=s.policy
            index=s.index or index or {}
            function slot()
                return editor.projectSlots(raw,db,index,p.builds,{r},p)[1]
            end
            function receipt()
                p.rebuilds={[1]={slot=1,id=fresh.id,token=body.completionToken,fresh=true}}
                return p.rebuilds[1]
            end
        """)

    def test_alternative_batch_never_attributes_talents_to_the_protected_original(self):
        self.vm.execute("""
            local plan=tree.project(raw,db,index,p.builds[1],1,r,p)
            local row=slot()
            assert(row.canStartFresh and not row.optimizing and row.cells[1].text==r.status)
            assert(row.card.uid==body.id and plan.currentId==body.id)
            assert(plan.batch and plan.remaining==1 and not row.card.trainingNotice)
            local count=0
            for _,v in ipairs(plan.rows) do
                if v.id:sub(1,6)=='skill:' then
                    count=count+1
                    assert(v.sections[1].label==require('synth_locale').t('本批产出','This batch'))
                    assert(not v.sections[1].text:find('ID '..body.id,1,true))
                end
            end
            assert(count==3)
            assert(not editor.optimize({},'cancelOptimizeBuild',1,p.builds,raw,{r}))
            local result,updated=editor.optimize({},'freshBuild',1,p.builds,raw,{r},nil,db)
            assert(result=='save' and updated[1].redo[body.completionToken] and not updated[1].rework and body.completed)
        """)

    def test_fresh_and_regular_receipts_hide_old_proposal_and_stale_actions(self):
        self.vm.execute("""
            local proof=receipt()
            for _,freshMode in ipairs({true,false}) do
                r.autoFresh,proof.fresh=freshMode,freshMode
                for _,archived in ipairs({false,true}) do
                    fresh.completed,proof.archived=archived,archived
                    local row=slot()
                    assert(row.recoverId==fresh.id and not row.canStartFresh and not row.optimizing)
                    assert(not row.card.uid and not row.card.trainingNotice and not row.overview.batch)
                    assert(row.recoverLabel:find(fresh.id,1,true))
                    local plan=tree.project(raw,db,index,p.builds[1],1,r,p)
                    assert(not plan.batch and not plan.remaining and #plan.rows==1)
                    assert(not editor.optimize(p,'freshBuild',1,p.builds,raw,{}))
                end
            end
            proof.archived=false
            assert(not slot().recoverId)
            proof.archived=true
            fresh.completionUnverified=true
            assert(not slot().recoverId)
            fresh.completionUnverified=nil
            proof.token='foreign'
            assert(not slot().recoverId)
            proof.token=body.completionToken
            p.buildsEnabled=false
            assert(not slot().recoverId)
        """)

    def test_paused_slot_does_not_fall_back_to_an_unrelated_copy(self):
        self.vm.execute("""
            p.buildBodies={[1]=fresh}
            r={status='Paused',detail='Check original',reworkPaused=true}
            local row=slot()
            assert(not row.card.uid and not row.card.trainingNotice and row.canStartFresh)
        """)

    def test_stale_finished_callback_cannot_start_a_second_rebuild(self):
        self.vm.execute("""
            r={status='Completed',finished=true,body=body.id}
            assert(slot().canStartFresh)
            assert(not editor.optimize({},'optimizeBuild',1,p.builds,raw,{r}))
            assert(body.completed and p.builds[1].rework==body.completionToken)
        """)


class RebuildPreview(unittest.TestCase):
    def test_reopen_real_birth_record_and_confirm_once_with_a_similar_sibling(self):
        test_rebuild_recovery.RebuildRecoveryTests.setUp(self)
        self.vm.execute("""
            archive(true)
            begin('born')
            local journal=J.open(path)
            journal.store=assert(require('completed_store').open(path))
            local prefs=require('synthesis_settings').open(path..'prefs')
            prefs.read=prefs.readLegacy  -- emulate the original birth receipt
            local settings=assert(prefs:setBuilds(p.builds,prefs:read().generation,db))
            local editor=require('build_view')
            local proof
            for _=1,2 do
                p.rebuilds=journal:inspect(live,p).rebuilds
                proof=assert(p.rebuilds[1])
                local row=editor.projectSlots(live,db,{},p.builds,{},p)[1]
                assert(row.recoverId==child.id and not row.canStartFresh)
                assert(not child.completed and not copy.completed and not row.card.uid)
            end
            assert(require('build_rework').recover(1,proof,live,p,journal,journal.store,prefs,settings,db))
            assert(child.completed and not copy.completed)
            assert(not journal:inspect(live,p).rebuilds[1])
        """)

    def test_review_does_not_offer_training_on_the_consumable_parent(self):
        test_build_rework.ReworkTests.setUp(self)
        self.vm.execute("""
            local card=require('build_card')
            local item=p.builds[1]
            local locked=card.make(item,db,body)
            assert(not locked.growth.growth.target)
            local reset=require('build_roster').copy({item})[1]
            reset.rework,reset.redo=nil,nil
            assert(card.make(reset,db,body).growth.growth.target)
        """)

    def test_recovery_widget_replaces_fresh_control_in_both_tabs(self):
        harness=test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            local locale=require('synth_locale')
            local db={species={gem={name='Gem',rank='A'}},skills={a={name='Talent'}},maxPoints={a=100}}
            local token='0123456789abcdef'
            local builds={[3]={species='gem',skills={'a'},redo={[token]=true},rework=token}}
            local raw={monsters={{kind='gem',id='child',completed=true}}}
            local p={rebuilds={[3]={slot=3,id='child',token=token,fresh=true,archived=true}}}
            local hits=0
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local model=editor.model({slot=3},raw,db,{},builds,{},p)
                local function dispatch(action,id)
                    assert(action=='recoverBuild' and id==3)
                    hits=hits+1
                end
                assert(V.panel(pc,require('workshop_ui').workspace(model),dispatch))
                for section=1,2 do
                    if section==2 then click(require('build_browser').words()[2]) end
                    assert(not V.padOwner().nav.keys.previewFresh)
                    click(model.rows[3].recoverLabel)
                end
                V.close(true)
            end
            assert(hits==18)
        """)


if __name__=='__main__':
    unittest.main()
