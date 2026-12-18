"""Check shared talent floors through the controller and through live widget handlers."""
import unittest

import test_batch_review_entry
import test_mouse_panel


class InlineMinimumTests(unittest.TestCase):
    def test_lower_tier_edit_roundtrip_pause_and_replan(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("""
            local store=require('synthesis_settings').open()
            local function find(id)
                for _,row in ipairs(ui.model.rows) do if row.id==id then return row end end
                error(id)
            end
            local function act(row,i) P.action(ui,row.actions[i],row.id) end
            ui.dispatch('skills')
            assert(ui.model.inlineQuotas and not ui.model.subtabs)
            assert(not ui.model.fields and not ui.model.metrics and ui.model.rows[1].id~='@cleanup')
            P.filter(ui,'HP')
            ui.minSkillCost=100
            local wind=find('wind').quota
            assert(find('hp1').quota==0)
            act(find('hp1'),1)
            assert(store:read().overrides.hp3==0)
            act(find('hp1'),3)
            assert(ui.selected=='hp1' and not ui.draft.copies and ui.minSkillCost==100 and ui.query~='')
            local settings=store:read()
            assert(settings.overrides.hp3==1 and not settings.overrides.hp1)
            for i=1,3 do
                local row=find('hp'..i)
                assert(row.quota==1 and row.shared and row.held==1 and not row.facets.reserved)
                local sections=ui.model.goalSections(row)
                assert(sections[1].text:find('3') and sections[2].text:find('HP提升1') and sections[2].text:find('HP提升3'))
            end
            assert(find('wind').quota==wind and not find('wind').shared)
            act(find('hp2'),2)
            assert(ui.model.screen=='quota-hp3' and ui.draft.copies==1)
            ui.dispatch('applyQuota',nil,{copies=99})
            assert(ui.selected=='hp2' and not ui.draft.copies and ui.minSkillCost==100 and ui.query~='')
            local generation=store:read().generation
            act(find('hp1'),3)
            assert(store:read().generation==generation and find('hp1').quota==99)
            P.action(ui,action('toggleQuotas'),ui.selected)
            assert(ui.model.reservesPaused and find('hp2').quota==99 and store:read().quotasPaused)
            act(find('hp2'),1)
            assert(find('hp3').quota==98 and store:read().quotasPaused)
            act(find('hp2'),2)
            ui.dispatch('defaultQuota')
            assert(not store:read().overrides.hp3)
            assert(find('hp2').quota==find('hp3').quota and find('hp2').quota<98)
            assert(ui.selected=='hp2' and not ui.draft.copies)
            assert(started==0 and backupGates==0 and consumed==nil)
            local before=snapshots
            keys[8]();retrieve()
            assert(snapshots>before and not ui.confirm and started==0)
        """)

    def test_inline_widget_clicks_in_every_language(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local L=require('synth_locale')
            local W=require('workshop_ui')
            local trees={{id='a',name='Boost I'},{id='b',name='Boost II'},{id='c',name='Fusion'}}
            local raw={monsters={{skills={{id='a'}}}}}
            local idx={caps={a=100,b=150,c=200},recipes={nextSkills={a={'b'}},groups={c={{'a'},{'b'}}}}}
            local db={skills={a=trees[1],b=trees[2],c=trees[3]}}
            local prefs={configuredThresholds={b=2},thresholds={b=2},family={a='b',b='b'},families={b={'a','b'}}}
            local window=P.window
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for _,width in ipairs({760,899,900,901,1140}) do
                    P.window=function(state,_,...) return window(state,{width=width,height=560},...) end
                    local m=require('goal_view').reserves(trees,raw,db,idx,prefs)
                    local sent={}
                    local function dispatch(a,id) sent[#sent+1]={a,id} end
                    assert(V.panel(pc,W.workspace(m),dispatch))
                    local nav=V.padOwner().nav.keys
                    assert(not nav.subtabs and #m.rows==3 and V.selectedId()=='a')
                    assert(m.title==L.t('技能预留','Talent reserves') and #m.facets==4 and #nav.facets==4)
                    local line
                    for i,key in ipairs({'all','owned','missing','fusion'}) do
                        assert(m.facets[i].id==key)
                        local stack=nav.facets[i].w
                        while stack.parent.kind~='HorizontalBox' do stack=stack.parent end
                        line=line or stack.parent
                        assert(stack.parent==line and stack.Slot.size.SizeRule==1 and stack.Slot.size.Value==1)
                    end
                    for _,row in ipairs(m.rows) do
                        assert(#row.actions==3 and not row.detailActions and not row.editCopies)
                        assert(not row.facets.lineStock and not row.facets.reserved)
                    end
                    assert(m.rows[1].facets.owned and m.rows[2].facets.missing and not m.rows[2].facets.owned)
                    assert(m.rows[1].shared and m.rows[2].quota==2 and m.rows[3].facets.fusion)
                    assert(pick('TextBlock',L.t('持有','Owned')) and pick('TextBlock',L.t('预留','Minimum')))
                    assert(find(pageRow('Boost I'),'TextBlock','1') and find(pageRow('Boost II'),'TextBlock','0'))
                    local grid=V.padOwner().talentGrid
                    assert(grid.group==grid.step*2+grid.count+6 and grid.count>=50 and grid.step>=26)
                    local function check(label,expected)
                        local n=#sent
                        click(label)
                        assert(#sent==n+1 and sent[#sent][1]==expected and sent[#sent][2]=='a',code..' '..label)
                    end
                    check('+','moreQuota')
                    check('−','lessQuota')
                    check('2','editQuota')
                    V.close(true)
                    P.window=function(state,_,...) return window(state,{width=width,height=440},...) end
                    assert(V.panel(pc,W.workspace(m),dispatch))
                    assert(not V.padOwner().nav.keys.subtabs and pick('TextBlock','100 SP'))
                    assert(not m.stepAction and not m.activeTalent and not V.padOwner().edits.copies)
                    assert(pick('Button',L.t('查看完整技能','View talent details')))
                    V.close(true)
                end
            end
        """)

    def test_reserve_card_scrolls_as_one_and_keeps_recipe_bound_to_selected_tier(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local trees={{id='a',name='Alpha'},{id='b',name='Beta'},{id='c',name='Gamma'}}
            local raw={monsters={{skills={{id='a'},{id='a'}}}}}
            local idx={caps={a=100,b=150,c=200},recipes={nextSkills={a={'b'},b={'c'}}}}
            local db={skills={a=trees[1],b=trees[2],c=trees[3]}}
            local prefs={configuredThresholds={c=2},family={a='c',b='c',c='c'},families={c={'a','b','c'}}}
            local model=require('goal_view').reserves(trees,raw,db,idx,prefs,'b')
            assert(V.panel(pc,require('workshop_ui').workspace(model),cb))
            local owner=V.padOwner()
            local count=#owner.group.buttons
            for _,i in ipairs({2,3,1,2,1}) do
                click(trees[i].name)
                local row=model.rows[i]
                assert(V.selectedId()==row.id and V.padOwner()==owner)
                local scroll=owner.detailScroll
                assert(scroll and #scroll.children==1 and scroll.children[1].kind=='VerticalBox')
                assert(find(scroll,'TextBlock',row.label) and find(scroll,'TextBlock',row.cap..' SP'))
                local sections=model.goalSections(row)
                assert(#sections==(i==1 and 3 or 4))
                for _,section in ipairs(sections) do
                    assert(find(scroll,'TextBlock',section.label) and find(scroll,'TextBlock',section.text),section.label)
                end
                if i>1 then assert(sections[#sections].text:find(trees[i-1].name)) end
                assert(not owner.edits.copies and not owner.nav.keys['field:copies'])
                assert(not pick('TextBlock','当前方案') and not pick('Button','按此目标预览'))
                assert(#owner.group.buttons==count)
            end
            click('查看完整技能')
            assert(V.padOwner().state.model.screen=='eligibility')
            assert(V.guideKey(nil,true) and V.selectedId()=='a')
            assert(V.padOwner().state.model.inlineQuotas and not V.confirming())
            V.close(true)
        """)
