"""Exercise the fixed switches through the real controller, widget and planner."""
import unittest

import test_mouse_panel
import test_wanted_entry


class ReserveNavigationTests(unittest.TestCase):
    entry_vm = test_wanted_entry.WantedEntryTests.entry_vm

    def setUp(self):
        test_wanted_entry.WantedEntryTests.setUp(self)
        self.vm.execute("""
            P.confirm(ui,false)
            function rules()
                if ui.model.screen~='settings' then P.action(ui,tab('settings')) end
                assert(ui.model.screen=='settings' and #ui.model.prioritySwitches==3)
                assert(#ui.priorityOrder==5 and #ui.model.tabs==5 and ui.model.tabs[5].id=='reserves')
                return ui.model.prioritySwitches
            end
            function flip(i,consent)
                local switches=rules()
                local selected=switches[i]
                local before=table.concat(ui.priorityOrder,',')
                ui.rulePage='priorities'
                P.action(ui,selected)
                if consent then
                    assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
                    P.confirm(ui,true)
                end
                assert(not ui.confirm and ui.model.screen=='settings' and ui.rulePage=='priorities')
                assert(ui.returnFocus.row=='reserveOrder' and ui.returnFocus.col==i)
                assert(table.concat(ui.priorityOrder,',')==before)
                assert(ui.model.prioritySwitches[i].on~=selected.on)
                return store:read()
            end
        """)

    def test_dex_consent_and_cancel_are_independent(self):
        self.vm.execute("""
            local first=rules()
            assert(not first[1].on and not first[2].on and first[3].on)
            P.action(ui,first[1])
            P.confirm(ui,false)
            assert(not store:read().monsterConsent)
            local s=flip(1,true)
            assert(s.monsterConsent and s.wantedEnabled and not s.buildsEnabled)
            P.action(ui,tab('monsters'))
            P.action(ui,tab('monsterSettings'))
            assert(ui.model.fields[1].value and not field('buildsEnabled').value)
            P.action(ui,ui.model.fields[1].onToggle)
            assert(not rules()[1].on)
        """)

    def test_build_switch_round_trip_from_monster_settings(self):
        self.vm.execute("""
            local s=flip(2,true)
            assert(s.monsterConsent and not s.wantedEnabled and s.buildsEnabled)
            P.action(ui,tab('monsters'))
            P.action(ui,tab('monsterSettings'))
            assert(field('buildsEnabled').value)
            P.action(ui,field('buildsEnabled').onToggle)
            assert(not field('buildsEnabled').value and not rules()[2].on)
            s=flip(2)
            assert(s.buildsEnabled and not s.wantedEnabled)
            P.action(ui,tab('reserves'))
            assert(ui.model.screen=='routeReserves' and tab('reserves').active and tab('routeReserves').active)
            assert(#ui.model.subtabs==3 and tab('locks') and tab('quotas'))
            P.action(ui,tab('quotas'))
            assert(tab('reserves').active and tab('quotas').active)
            P.action(ui,tab('skills'))
            assert(tab('skills').active and #ui.model.subtabs==2)
        """)

    def test_talent_minimums_without_spoilers(self):
        self.vm.execute("""
            local s=flip(3)
            assert(s.quotasPaused and not s.monsterConsent)
            P.action(ui,tab('reserves'))
            assert(ui.model.screen=='quotas' and tab('reserves').active and tab('quotas').active)
            assert(not ui.confirm and not store:read().monsterConsent)
            P.action(ui,modelAction('toggleQuotas'))
            assert(not store:read().quotasPaused and rules()[3].on)
        """)


class ReserveStripTests(unittest.TestCase):
    def test_one_shared_parent_opens_the_filtered_target_and_restores_the_filter(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            require('synth_locale').set('zh-Hans')
            local W=require('workshop_ui')
            local m=W.workspace({screen='routeReserves',title='预留',reserveCards=true,queryable=true,
                rows={{id='shared',label='亲本',level=20,reserveGoalId='X',reserveBuildSlot=3,
                    reserveAction='viewReserveGoal',facets={dex=true,builds=true},reserveTarget='X / #3'}},
                facets={{id='all',label='全部 1'},{id='dex',label='图鉴预留 1'},{id='builds',label='怪物预留 1'}}})
            local hits={}
            assert(V.panel(pc,m,function(action,id) hits[#hits+1]={action,id} end))
            for _,pick in ipairs({{'怪物预留 1','viewReserveBuild',3,'builds','builds'},
                                  {'图鉴预留 1','viewReserveGoal','X','wanted','dex'}}) do
                click(pick[1])
                assert(V.selectedId()=='shared')
                click('查看目标')
                local hit=hits[#hits]
                assert(hit[1]==pick[2] and hit[2]==pick[3])
                local s=P.bind(V.padOwner().state,{screen=pick[4],queryable=true,rows={}},function() end)
                local back=P.bind(s,m,function() end)
                assert(back.facet==pick[5] and back.selected=='shared')
            end
        """)

    def test_nine_languages_three_fixed_actions_and_five_movable_rules(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            local L=require('synth_locale')
            local W=require('workshop_ui')
            local C=require('reserve_controls')
            local oldWindow=P.window
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for _,size in ipairs({{760,440},{1050,580}}) do
                    P.window=function(state,rect,...)
                        return oldWindow(state,{width=size[1],height=size[2]},...)
                    end
                    local actions={}
                    local model=W.workspace(W.settings({minLevel=12,maxPlus=50,monsterConsent=true,
                        wantedEnabled=true,buildsEnabled=false,quotasPaused=false}))
                    model.returnPriority=2
                    assert(V.panel(pc,model,function(id) actions[#actions+1]=id end))
                    local owner=V.padOwner()
                    local bar=assert(owner.nav.keys.reserveOrder,code)
                    assert(#bar==3 and #owner.state.priorityOrder==5)
                    for i,a in ipairs(model.prioritySwitches) do
                        assert(bar[i].label.w.text==C.caption(i,a))
                        assert(pick('Button',C.caption(i,a)),code)
                    end
                    assert(owner.nav.focus==bar[2],code..' restore focus')
                    click(C.caption(2,model.prioritySwitches[2]))
                    assert(#actions==1 and actions[1]=='reserveBuild',code..' dispatch')
                    V.close()
                end
            end
            P.window=oldWindow
        """)
