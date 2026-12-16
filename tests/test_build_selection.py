"""One selection rail per build, even when Slate retains its first brush."""
import unittest

import test_mouse_panel


class BuildSelectionTests(unittest.TestCase):
    def test_rows_keep_one_brush_through_selection_hover_pad_and_swap(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local editor=require('build_view')
            local workshop=require('workshop_ui')
            local names=require('local_names')
            local db={species={},skills={},maxPoints={}}
            for id,n in pairs(names.species) do db.species[id]={name=n,rank='S'} end
            for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            local textures
            function props:ImportFileAsTexture2D(_,path) if textures then return w(path) end end
            local setStyle=props.SetStyle
            function props:SetStyle(style)
                self.writes=(self.writes or 0)+1
                self.first=self.first or (style.Normal and style.Normal.ResourceObject)
                setStyle(self,style)
            end
            local state,builds,model
            local function show()
                model=workshop.workspace(editor.model(state,{monsters={}},db,{},builds))
                assert(V.panel(pc,model,cb))
                V.tick()
                return assert(V.padOwner())
            end
            local function verify(ui,id)
                assert(V.selectedId()==id)
                local item=ui.visibleRows[id]
                assert(ui.focusRow==item.w and ui.nav.focus.padRow==item.padRow)
                assert(find(ui.detailBox,'TextBlock',model.rows[id].heading))
                for key,b in pairs(ui.visibleRows) do
                    assert((b.padRole=='rowSelected')==(key==id))
                    assert((b.rail.brushColor.A==1)==(key==id),'wrong rail '..key)
                    if textures then
                        assert(b.w.first and b.w.first.kind:match('glass_row.png$'),
                            'a second rail can survive in the old brush on '..key)
                        assert(b.w.WidgetStyle.Normal.ResourceObject==b.w.first)
                    end
                    assert(b.w.writes==b.initialWrites,'row restyled on input')
                end
            end
            local function record(ui)
                for _,b in pairs(ui.visibleRows) do b.initialWrites=b.w.writes end
                return ui
            end
            for _,enabled in ipairs({true,false}) do
                textures=enabled
                state={slot=3}
                builds=require('build_teams').apply('team-scout',db)
                local ui=record(show())
                local rows=ui.visibleRows
                local active,inactive=rows[3].w.bg,rows[1].w.bg
                rows[1].onClick()
                verify(ui,1)
                assert(active~=inactive)
                assert(rows[1].w.bg==active and rows[3].w.bg==inactive)
                rows[3].latch.hover=true
                V.tick()
                verify(ui,1)
                assert(rows[3].w.bg~=active and rows[3].w.bg~=inactive)
                assert(V.handlePad('accept'))
                verify(ui,1)
                assert(rows[3].w.bg==inactive)
                assert(V.handlePad('down'))
                verify(ui,2)
                V.resetPad()
                rows[3].latch.hover=false
                V.tick()
                verify(ui,2)
                local members=require('team_members')
                local colors={rail=rows[1].rail.brushColor,accent=rows[2].rail.brushColor,
                              gold={},green={},groupTitle={}}
                members.highlight(ui,4,colors)
                assert(rows[2].rowLook=='normal' and rows[2].rail.brushColor==colors.rail)
                assert(rows[4].rowLook=='drop' and rows[4].rail.brushColor==colors.gold)
                members.highlight(ui,1,colors)
                assert(rows[4].rowLook=='normal' and rows[4].rail.brushColor==colors.rail)
                assert(rows[1].rowLook=='drop' and rows[1].rail.brushColor==colors.gold)
                members.highlight(ui,nil,colors)
                assert(rows[2].rowLook=='selected' and rows[2].w.bg==active)
                verify(ui,2)
                local op,updated=editor.action(state,'buildSwap',{from=2,slot=4},{},builds,db)
                assert(op=='save' and state.slot==4)
                builds=updated
                ui=record(show())
                verify(ui,4)
                ui.visibleRows[4].onClick()
                verify(ui,4)
                V.close(true)
            end
        """)

    def test_shared_state_redraw_does_not_restore_another_slots_edit(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case.vm.execute("""
            local P=require('pad_focus')
            local state={model={screen='builds',key='builds',teamBrowser=true,selectedId=3},selected=3}
            local function build(old)
                local ui={state=state,padActive=true}
                for n=1,4 do
                    P.row(ui,'row:'..n)
                    P.add(ui,{listItem=true,w={}})
                    P.add(ui,{w={}},'buildEdit')
                end
                P.bind(ui,old)
                return ui
            end
            local old=build()
            old.nav.focus=old.nav.keys['row:3'][2]
            local same=build(old)
            assert(same.nav.focus==same.nav.keys['row:3'][2])
            state.selected=1
            local after=build(same)
            assert(after.nav.focus==after.nav.keys['row:1'][1])
            state.returnFocus={row='row:3',col=2}
            local back=build(after)
            assert(back.nav.focus==back.nav.keys['row:1'][1])
        """)
