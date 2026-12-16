"""Comparison changes must repaint both portraits without changing ownership."""
import unittest

import test_mouse_panel


class CompletedBadgeTests(unittest.TestCase):
    def test_completed_pager_switches_colors_and_custom_without_stealing_focus(self):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local locale=require('synth_locale')
            local view=require('completed_view')
            local workspace=require('workshop_ui').workspace
            local U=require('mh.ui')
            local names=require('local_names')
            local db={species={},skills={},maxPoints={}}
            for id,n in pairs(names.species) do db.species[id]={name=n,rank='A'} end
            for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
            local b=require('build_teams').apply('team-scout',db)[1]
            local raw={monsters={}}
            local records={}
            for i=1,35 do
                local id=tostring(i)
                raw.monsters[i]={id=id,kind=b.species,skills=b.skills,level=100,plus=70,
                    completed=true,favorite=true,accessory={crown='wisdom',plus=2,traits={98,249}},
                    baseStats={174,678,517,1300,1067,1362},size='S',personality='冷静',
                    parents={'スライム','ピッキー'},grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'}}
                records[id]={}
            end
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            require('monster_portraits').page=function()
                return function(_,size) return U.sized(w('Image'),size,size) end
            end
            local window=P.window
            local m=raw.monsters[35]
            local function check(code,width,height)
                locale.set(code)
                local copy=view.words()
                P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
                local store={choose=function(_,member,choice)
                    assert(member==m and member.completed)
                    records[member.id].choice=choice
                    return true
                end}
                local builds={}
                local dispatch
                local function redraw()
                    assert(V.panel(pc,workspace(view.model(raw,records,db,builds,m.id)),dispatch))
                end
                dispatch=function(action,id)
                    if action=='select' then return end
                    assert(id==m.id)
                    assert(view.change(store,raw,records,m,action,db,builds))
                    redraw()
                end
                m.level,records[m.id].choice=100,nil
                redraw()
                local page=V.padOwner().state.page
                assert(page>1)
                local function portrait(node,size)
                    local child=node.children[1]
                    if node.kind=='Overlay' and child and child.width==size and child.height==size then return node end
                    for _,part in ipairs(node.children) do
                        local match=portrait(part,size)
                        if match then return match end
                    end
                end
                local function verify(kind,mark,gear)
                    local ui=V.padOwner()
                    local row=P.selected(ui.state)
                    assert(row.id==m.id and ui.state.page==page)
                    assert(ui.nav.keys.completionLock[1].padHint=='openItems')
                    assert(ui.nav.keys.completionLock[2].enabled)
                    local left=ui.visibleRows[m.id]
                    local a,b=portrait(left.w,26),portrait(ui.detailBox,42)
                    if not kind then
                        assert(row.reference.custom and not row.teamStatus and not a and not b,
                            row.comparison..' / '..tostring(a)..' / '..tostring(b))
                        assert(pick('TextBlock',row.comparison))
                        return
                    end
                    assert(row.teamStatus.kind==kind and row.teamStatus.uid==m.id,row.comparison..row.teamStatus.kind)
                    for _,slot in ipairs({a,b}) do
                        assert(slot.visibility==U.HIT_TEST_INVISIBLE)
                        assert(find(slot.children[2],'TextBlock',mark))
                        assert(slot.children[2].Slot.align==1)
                        assert(find(slot.children[3],'TextBlock',gear))
                        assert(slot.children[3].Slot.align==3)
                    end
                    local color=a.children[1].children[1].brushColor
                    assert(color==b.children[1].children[1].brushColor)
                    return color
                end
                local function tap(i)
                    local latch=assert(V.padOwner().nav.keys.details[i].latch)
                    latch.hover,latch.checked=true,true
                    V.tick()
                end
                local full=verify('full','✓','◆')
                tap(1)
                verify(nil)
                tap(2)
                assert(verify('full','✓','◆')==full)
                m.level=99
                redraw()
                local training=verify('training','✓','◆')
                assert(training~=full)
                V.startPad()
                for _=1,20 do
                    if V.padOwner().nav.focus.padRow.key=='details' then break end
                    V.handlePad('down')
                end
                local nav=V.padOwner().nav
                assert(nav.focus.padRow.key=='details')
                V.handlePad('right')
                V.handlePad('right')
                V.handlePad('accept')
                local owned=verify('owned','+','×')
                assert(owned~=full and owned~=training)
                nav=V.padOwner().nav
                assert(nav.focus==nav.keys.details[3] and records[m.id].choice)
                m.completionToken='abcdef0123456789'
                builds[1]={species=b.species,skills=b.skills,focus=b.focus,size=b.size,rework=m.completionToken}
                redraw()
                local r=V.padOwner()
                local item=P.selected(r.state)
                assert(item.reworkLabel and find(r.visibleRows[m.id].w,'TextBlock',item.reworkLabel))
                assert(not r.nav.keys.completionLock[2].enabled and r.nav.keys.completionLock[1].enabled)
                assert(r.nav.keys.details[1].enabled and r.nav.keys.details[3].enabled)
                assert(pick('TextBlock',copy[4]))
                V.close()
            end
            for _,code in ipairs(locale.option('').values) do
                check(code,760,440)
                check(code,1190,720)
            end
        """)
