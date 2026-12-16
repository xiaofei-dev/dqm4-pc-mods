"""Exercise the real build widget assembly with mock Slate and input."""
import unittest

import test_mouse_panel


class BuildDetailTests(unittest.TestCase):
    def test_reorder_without_drag_and_read_growth_at_all_widths(self):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local lang=require('synth_locale')
            local editor=require('build_view')
            local workshop=require('workshop_ui')
            local browser=require('build_browser')
            local window=P.window
            function props:SetWrapTextAt(v) self.limit=v end
            local db={species={gem={name='Gem',rank='X'},other={name='Other',rank='S'}},
                skills={a={name='Talent'}},maxPoints={a=100}}
            local function tour(code,size)
                lang.set(code)
                P.window=function(state,_,...) return window(state,{width=size[1],height=size[2]},...) end
                local state={slot=1}
                local builds={{species='gem',skills={'a'}},{species='other',skills={'a'}}}
                local events=0
                local headers=require('build_growth_text')().headers
                local function action(id,arg,values)
                    assert(id=='buildSwap' and arg.from==state.slot,code)
                    local result,new=editor.action(state,id,arg,values,builds,db,{})
                    assert(result=='save',code)
                    builds=new
                    events=events+1
                end
                local function render()
                    local model=editor.model(state,{monsters={}},db,{},builds)
                    local card=model.rows[state.slot].card
                    local rows={}
                    for i,name in ipairs(require('build_peak_text')()[1]) do
                        rows[i]={label=name,score=i,goal=10,now=100+i,predicted=600+i,
                            cap=700+i,gap=100,seeds=34}
                    end
                    card.growth={label='Lv.100',role='hint',growth={rows=rows,level=100,capped=0},
                        headers=headers}
                    assert(V.panel(pc,workshop.workspace(model),action),code)
                    local ui=V.padOwner()
                    local swap=assert(ui.nav.keys.buildSwap,code)
                    assert(#swap==4 and swap.owner==state.slot,code)
                    for n,key in ipairs(swap) do
                        assert((key.enabled~=false)==(n~=state.slot),code)
                        assert(key.padScroll==ui.detailScroll and key.padHint.text==model.rows[n].label,code)
                        assert(key.label.w.limit>0 and key.label.w.text:find('#'..n,1,true),code)
                    end
                    return ui,swap
                end
                local ui,swap=render()
                click(browser.words()[2])
                assert(not ui.nav.keys.buildSwap and events==0,code)
                local function rowOf(name)
                    local node=assert(pick('TextBlock',name),name)
                    while node.kind~='HorizontalBox' do node=assert(node.parent) end
                    return node
                end
                local split=size[1]==760
                assert((rowOf(headers[2])~=rowOf(headers[7]))==split,code)
                for n=1,6 do
                    assert((rowOf(tostring(100+n))~=rowOf(tostring(700+n)))==split,code)
                    assert(pick('TextBlock',n..'/10') and pick('TextBlock',tostring(600+n)),code)
                end
                click(browser.words()[1])
                click(ui.nav.keys.buildSwap[2].label.w.text)
                assert(events==1 and builds[1].species=='other' and builds[2].species=='gem',code)
                V.close()
                ui,swap=render()
                ui.nav.focus=ui.nav.keys.teamSkills1[1]
                assert(V.handlePad('down') and ui.nav.focus==swap[1],code)
                assert(V.handlePad('right') and ui.nav.focus==swap[3],code)
                assert(V.handlePad('accept') and events==2,code)
                assert(not builds[2] and builds[3].species=='gem' and state.slot==3,code)
                V.close()
            end
            for _,code in ipairs(lang.option('').values) do
                for _,size in ipairs({{760,440},{920,560},{1140,670}}) do tour(code,size) end
            end
        """)
