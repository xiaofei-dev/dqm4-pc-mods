"""The two-tree filter pauses route work, never independent protection."""
import unittest

import test_field_planner
import test_mouse_panel
import test_wanted_entry


class TwoTreeNavigation(unittest.TestCase):
    entry_vm = test_wanted_entry.WantedEntryTests.entry_vm

    def test_field_f6_opens_tasks_not_a_disabled_build_page(self):
        test_field_planner.FieldPlannerTests.workspace(self, True).execute("""
            local store=require('synthesis_settings').open()
            local s=store:read()
            s.onlyTwoSkills=true
            assert(store:filters(s))
            keys[6]();advance()
            assert(planning and ui and ui.model.screen=='status',trace())
            assert(ui.model.sections[1].text==require('reserve_controls').twoTreeCaption(),trace())
            assert(ui.model.actions[1].id=='builds' and ui.model.actions[1].disabled)
            fire('builds')
            assert(ui.model.screen=='status')
            fire('monsters')
            assert(ui.model.screen=='monsterSettings')
            fire('reserves')
            assert(ui.model.screen=='locks')
            assert(started==0 and backupGates==0 and flagsRead==0)
        """)

    def test_room_toggle_rejects_stale_actions_then_restores_selected_goal(self):
        test_wanted_entry.WantedEntryTests.setUp(self)
        self.vm.execute("""
            toggle(true)
            clickGoal('t9')
            P.action(ui,tab('settings'))
            assert(not field('onlyTwoSkills').disabled)
            ui.draft.onlyTwoSkills=true
            assert(P.saveRules(ui,1,true))
            local fixed=ui.model.prioritySwitches
            assert(fixed[1].disabled and fixed[2].disabled and not fixed[3].disabled)
            local generation=store:read().generation
            for _,id in ipairs({'reserveBuild','reserveDex','builds','wanted','routeReserves'}) do
                ui.dispatch(id)
                assert(ui.model.screen=='settings' and not ui.confirm,id)
            end
            P.action(ui,tab('monsters'))
            planning('monsterSettings')
            assert(tab('wanted').disabled and tab('builds').disabled and not tab('completed').disabled)
            for _,id in ipairs({'setSeedMode','toggleBuildTrain','toggleBuildMaxPlus','enableWanted',
                               'disableWanted','toggleWantedLimits','reserveBuild','viewReserveBuild',
                               'viewReserveGoal','archiveAnother','freshBuild','buildSave'}) do
                ui.dispatch(id,'ignore')
                assert(ui.model.screen=='monsterSettings' and store:read().generation==generation,id)
            end
            P.action(ui,tab('reserves'))
            assert(ui.model.screen=='locks' and not ui.confirm and tab('routeReserves').disabled)
            P.action(ui,tab('settings'))
            assert(ui.draft.onlyTwoSkills and not field('onlyTwoSkills').disabled)
            ui.draft.onlyTwoSkills=false
            assert(P.saveRules(ui,2,true))
            assert(ui.model.prioritySwitches[1].on and ui.model.prioritySwitches[2].on)
            P.action(ui,tab('monsters'))
            planning('wanted')
            assert(not tab('builds').disabled and row('t9').actions[1].id=='removeWanted')
        """)

    def test_widget_disables_every_seed_choice_and_skips_route_switches(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            local W=require('workshop_ui')
            local C=require('reserve_controls')
            local L=require('synth_locale')
            local settings={onlyTwoSkills=true,monsterConsent=true,wantedEnabled=true,buildsEnabled=true,
                buildSeedMode='best',minLevel=20,maxPlus=40}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local model=W.workspace(require('wanted_view').controls(settings))
                C.disableRoutes(model)
                local hits={}
                local function cb(id) hits[#hits+1]=id end
                assert(V.panel(pc,model,cb))
                local fields=V.padOwner().nav.keys
                for _,id in ipairs({'wantedEnabled','wantedIgnoreLimits','buildsEnabled','buildMaxPlus',
                                   'buildTrain','buildSeedMode'}) do
                    local row=assert(fields['field:'..id],id)
                    assert(#row==(id=='buildSeedMode' and 2 or 1))
                    for _,button in ipairs(row) do
                        assert(not button.enabled and not button.w:GetIsEnabled(),id)
                        button.onClick()
                    end
                end
                assert(#hits==0)
                for _,id in ipairs({'monsterConsent','buildAutoNature','buildAutoSize','buildAutoPoints'}) do
                    assert(fields['field:'..id][1].enabled,id)
                end
                V.close()
                local model=W.workspace(W.settings(settings))
                model.returnPriority=3
                assert(V.panel(pc,model,cb))
                local fixed=V.padOwner().nav.keys.reserveOrder
                assert(not fixed[1].enabled and not fixed[2].enabled and fixed[3].enabled)
                fixed[1].onClick()
                fixed[2].onClick()
                assert(#hits==0)
                fixed[3].onClick()
                assert(#hits==1 and hits[1]=='reserveTalent')
                V.close()
            end
        """)
