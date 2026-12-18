"""Dual-lineage editor, comparison identity, and explicit rebuild consent."""
import unittest

import test_build_peak_editor
import test_completed_compare
import test_mouse_panel


class SecondaryEditorTests(unittest.TestCase):
    def setUp(self):
        test_build_peak_editor.PeakEditorTests.setUp(self)

    def test_every_preset_has_consistent_card_and_picker_in_all_languages(self):
        self.vm.execute("""
            local ui=require('build_secondary')
            local dual=require('build_dual')
            local map=peak.families(db)
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local count=0
                local catalog=model()
                for _,row in ipairs(catalog.rows) do
                    if row.team then
                        local items=assert(teams.apply(row.id,db))
                        for slot,b in ipairs(items) do
                            local card=row.sections[slot+1].card
                            count=count+1
                            assert(b.secondary and card.secondary==b.secondary)
                            assert(card.secondaryGoal and card.secondaryGoal==dual.target(b,map))
                            assert(card.secondaryLine:find(ui.words()[1],1,true))
                            assert(card.lineageGoal:find(card.secondaryLine,1,true))
                            assert(not card.secondaryScore and not card.secondaryMet)
                            builds={[slot]=b}
                            assert(press('buildEdit',slot) and press('buildSecondary'))
                            local picker=model()
                            assert(#picker.rows==6 and picker.selectedId==b.secondary)
                            local seen={}
                            for _,r in ipairs(picker.rows) do
                                assert(not seen[r.id] and r.id~=b.focus)
                                assert(r.actions[1].id=='buildSetSecondary' and not r.actions[1].disabled)
                                seen[r.id]=true
                                if r.id==b.secondary then
                                    assert(r.facets.selected and r.label:find(tostring(card.secondaryGoal),1,true))
                                    assert(r.sections[2].text:find(card.secondaryLine,1,true))
                                end
                            end
                            assert(seen[b.secondary] and seen[7] and press('buildBack'))
                            assert(not state.pickPeak and state.draft.secondary==b.secondary)
                            assert(press('buildBack') and not state.draft)
                        end
                    end
                end
                assert(count==87,code)
                builds={}
            end
        """)

    def test_changes_are_drafts_until_saved_and_can_be_removed(self):
        self.vm.execute("""
            builds=from('scout')
            local old=builds[1].secondary
            assert(press('buildEdit',1) and press('buildSecondary'))
            for _,bad in ipairs({0,6,8,'1',2.5}) do assert(not press('buildSetSecondary',bad)) end
            assert(not press('buildSave') and not press('buildSetPeak',3))
            assert(press('buildSetSecondary',1) and state.draft.secondary==1)
            assert(model().buildHeader.secondary:find('HP') and builds[1].secondary==old)
            assert(press('buildBack') and builds[1].secondary==old)
            assert(press('buildEdit',1) and press('buildSecondary') and press('buildSetSecondary',1))
            assert(press('buildSave')=='save' and builds[1].secondary==1)
            assert(press('buildLineage',1) and press('buildSetPeak',7))
            assert(state.draft.focus==1 and state.draft.size=='L' and not state.draft.secondary)
            assert(press('buildSecondary') and press('buildSetSecondary',2))
            assert(press('buildPeak') and press('buildSetPeak',3) and state.draft.secondary==2)
            assert(press('buildSecondary') and press('buildSetSecondary',7))
            assert(press('buildSave')=='save' and builds[1].focus==3 and not builds[1].secondary)
            assert(builds[2].secondary==old)
        """)

    def test_locked_legacy_monster_waits_for_manual_rebuild(self):
        self.vm.execute("""
            local item=from('scout')[1]
            builds={item}
            local m={kind=item.species,id='one',plus=70,level=100,personality='冷静',size='S',
                completed=true,completionToken='0123456789abcdef',skills=item.skills,
                parents={'スライム','おどるほうせき'},
                grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'},
                baseStats={9999,9999,9999,9999,9999,9999}}
            local raw={monsters={m}}
            local report={{finished=true,body=m.id,secondaryPending=true,status='locked',detail='saved'}}
            local slot=editor.model(state,raw,db,{},builds,report).rows[1]
            assert(slot.card.secondaryScore==6 and slot.card.secondaryGoal==8)
            assert(slot.canStartFresh and not slot.optimizing and slot.overview.secondaryPending)
            assert(slot.cells[1].role=='gold' and not slot.card.trained and slot.overview.locked)
            assert(not item.rework and m.completed)
            local result,nextBuilds=editor.optimize(state,'freshBuild',1,builds,raw,report)
            assert(result=='save' and nextBuilds[1].fresh==m.completionToken and not nextBuilds[1].rework)
            assert(not item.rework and m.completed and nextBuilds[1].secondary==item.secondary)
            nextBuilds[1].reworkBest=100
            assert(not editor.optimize(state,'cancelOptimizeBuild',1,nextBuilds,raw,{}))
            for _,action in ipairs({'freshBuild'}) do
                local ok,updated=editor.optimize(state,action,1,nextBuilds,raw,{})
                assert(ok=='save' and not updated[1].reworkBest and not updated[1].rework and updated[1].redo[m.completionToken])
                nextBuilds=updated
            end
            builds=nextBuilds
            assert(press('buildCopy',1)=='save' and not builds[2].reworkBest)
            assert(press('buildEdit',1) and not state.draft.reworkBest and not state.draft.rework)
        """)


class SecondaryComparisonTests(unittest.TestCase):
    def test_same_talents_same_primary_different_secondaries_and_retained_archive(self):
        test_completed_compare.CompletedCompareTests.setUp(self)
        self.vm.execute("""
            scout()
            local function build(stat)
                return {species='gold',focus=6,size='S',secondary=stat,
                    skills={'かしこさアップ2','かしこさアップ4','かしこさアップ3'}}
            end
            local archived=build(nil)
            local builds={build(3),build(5)}
            m.completed=true
            local o=C.options(m,db,builds,archived)
            assert(o[1].team=='scout' and o[1].build.secondary==5)
            local archive,other
            for _,v in ipairs(o) do
                if v.saved then archive=v end
                if v.slot==1 and not v.team then other=v end
            end
            assert(archive and not archive.build.secondary and archive.id:find('build-6S/',1,true))
            assert(other and other.id~=archive.id and other.build.secondary==3)
            assert(details(o[1]):find('副血统 · 敏捷 8/8',1,true))
            m.parents={'gold','matter'}
            m.baseStats={9999,9999,9999,9999,9999,9999}
            m.personality='冷静'
            local t,s=details(o[1])
            assert(t:find('副血统 · 敏捷 6/8',1,true) and not t:find('完美毕业') and not s.growth.target)
            assert(C.status(m,o[1],db).kind=='training')
            local refs,i,manual=C.reference(m,db,builds,{build=archived,choice=archive.id},'Custom')
            assert(manual and refs[i].saved and not refs[i].build.secondary and m.completed)
            assert(not archived.secondary and not archived.rework)
        """)


class SecondaryWidgetTests(unittest.TestCase):
    def test_header_and_picker_by_click_and_gamepad(self):
        harness=test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            local locale=require('synth_locale')
            local db={species={gem={name='Gem',rank='A',catalogId='ゴールデンスライム'}},
                skills={a={name='Gem talent'}},maxPoints={a=100}}
            local original=P.window
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for _,width in ipairs({764,1152}) do
                    P.window=function(state,_,...) return original(state,{width=width,height=560},...) end
                    local builds={{species='gem',skills={'a'},focus=6,size='S'}}
                    local state={}
                    local function dispatch(action,id,values)
                        local result,updated=editor.action(state,action,id,values,builds,db)
                        if result=='save' then builds=updated end
                        if result=='refresh' or result=='save' then
                            local screen=editor.model(state,{monsters={}},db,{},builds)
                            assert(V.panel(pc,require('workshop_ui').workspace(screen),dispatch))
                        end
                    end
                    dispatch('buildEdit',1)
                    local ui=V.padOwner()
                    click(ui.state.model.buildHeader.secondary)
                    assert(state.pickPeak=='secondary' and V.selectedId()==7)
                    local picker=V.padOwner().state.model
                    click(picker.rows[2].label)
                    assert(V.selectedId()==1 and state.pickPeak=='secondary')
                    local choose=V.padOwner().nav.keys['row:1'][2].w
                    choose.hover,choose.pressed=true,true
                    V.tick()
                    choose.pressed=false
                    V.tick()
                    ui=V.padOwner()
                    assert(not state.pickPeak and state.draft.secondary==1 and not builds[1].secondary)
                    ui.nav.focus=ui.nav.keys.buildChoices[1]
                    assert(V.handlePad('right') and ui.nav.focus==ui.nav.keys.buildChoices[2])
                    assert(V.handlePad('accept') and state.pickPeak=='secondary' and V.selectedId()==1)
                    ui=V.padOwner()
                    ui.nav.focus=ui.nav.keys['row:1'][1]
                    assert(V.handlePad('down') and V.selectedId()==2)
                    assert(V.handlePad('toggle') and not state.pickPeak and state.draft.secondary==2)
                    V.resetPad()
                    click(locale.t('保存方案','Save build'))
                    assert(builds[1].secondary==2 and not state.draft,code)
                    V.close(true)
                end
            end
        """)


if __name__ == '__main__':
    unittest.main()
