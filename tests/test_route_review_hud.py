"""A field task list can survive hotkey edits, including behind a guide."""
import unittest

import test_mouse_panel


class TaskHotkeys(unittest.TestCase):
    def test_catalog_and_tree_rebind_without_rewriting_roster_or_rebuilding_advice(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            local locale=require('synth_locale')
            local view=require('wanted_view')
            local workspace=require('workshop_ui').workspace
            local db={species={T={name='F6 · Alpha',rank='X',catalogId='ケイローン'},
                A={name='Alice',rank='G'},B={name='Bob',rank='G'},C={name='Carol',rank='G'}},
                wantedGraph={rules={T={{'A','B'}},A={{'B','C'}}},carriers={},rank={T=9,A=1,B=1,C=1}}}
            local raw={registered={},monsters={}}
            local prefix,reads='F6 · Rose / Num 2',0
            require('route_advice').preview=function()
                reads=reads+1
                return {text=prefix}
            end
            local function changeKeys(key,history)
                assert(V.coverForHub(true))
                locale.setKeys(key,history)
                assert(V.coverForHub(false))
                V.tick()
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for _,selected in ipairs({true,false}) do
                    locale.setKeys('F6','F5')
                    local settings={wantedEnabled=true,wantedSpecies=selected and {'T'} or {}}
                    local model=workspace(view.model(raw,db,settings))
                    assert(V.panel(pc,model,cb))
                    local row=P.selected(V.padOwner().state)
                    local detail=row.sections[1].text
                    assert(row.id=='T' and detail:sub(1,#prefix)==prefix and pick('TextBlock',detail))
                    local count=reads
                    local function verify(key)
                        local expected=prefix..detail:sub(#prefix+1):gsub('F6',key)
                        assert(pick('TextBlock',expected),code..' '..expected)
                        assert(reads==count and row.label=='F6 · Alpha')
                    end
                    changeKeys('Num 2','F1')
                    verify('Num 2')
                    if selected then
                        local tree=assert(model.planTree(row))
                        assert(V.openGuide(tree))
                        local before=tree.description
                        assert(before:find('Num 2',1,true) and pick('TextBlock',before))
                        changeKeys('F5','F6')
                        assert(pick('TextBlock',(before:gsub('Num 2','F5'))) and not pick('TextBlock',before))
                        assert(V.guideKey(nil,true))
                        verify('F5')
                    end
                    changeKeys('F6','F5')
                    verify('F6')
                    V.close(true)
                end
            end
        """)

    def test_remap_redraws_only_the_instruction_and_preserves_live_tasks(self):
        h = test_mouse_panel.MousePanelTests()
        h.setUp()
        h._run_widget_case("""
            local locale=require('synth_locale')
            local planner=require('field_planner')
            local workspace=require('workshop_ui').workspace
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                locale.setKeys('F6','F5')
                V.beginPlanSession()
                local window=planner.status({items={{name='F6 · Alpha',count=2}}})
                workspace(window)
                planner.decorate(window)
                assert(V.panel(pc,window,cb))
                local tasks=window.sections
                for i,keys in ipairs({{'Num 2','F1'}, {'F5','F6'}, {'F6','F5'}}) do
                    local previous=window.description
                    assert(pick('TextBlock',previous))
                    if i==2 then assert(V.openGuide()) end
                    assert(V.coverForHub(true))
                    locale.setKeys(keys[1],keys[2])
                    assert(V.coverForHub(false))
                    if i==2 then assert(V.guideKey(nil,true)) end
                    V.tick()
                    local expected=planner.status(nil).description
                    assert(expected:find(keys[1],1,true) and pick('TextBlock',expected),code..' '..keys[1])
                    assert(not pick('TextBlock',previous))
                    assert(window.sections==tasks and pick('TextBlock',planner.task({}).header..' · F6 · Alpha × 2'))
                end
                V.close(true)
            end
        """)
