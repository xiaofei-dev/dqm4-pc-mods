"""Live UMG rows must keep their original brush as the selected object moves."""
import unittest

import test_mouse_panel


TRACK_BRUSH = """
    local textures
    function props:ImportFileAsTexture2D(_,path) if textures then return w(path) end end
    local setStyle=props.SetStyle
    function props:SetStyle(style)
        self.writes=(self.writes or 0)+1
        self.first=self.first or (style.Normal and style.Normal.ResourceObject)
        setStyle(self,style)
    end
"""


class ListSelectionTests(unittest.TestCase):
    def test_guide_from_builds_to_monsterpedia_keeps_only_one_highlight(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case(TRACK_BRUSH + """
            local L=require('synth_locale')
            local W=require('workshop_ui')
            Key={PAGE_UP=33,PAGE_DOWN=34,F7=7}
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for _,enabled in ipairs({true,false}) do
                    textures=enabled
                    assert(V.panel(pc,W.workspace({screen='builds',rows={}}),cb))
                    assert(V.openGuide())
                    V.tick()
                    local ui=V.padOwner()
                    local rows=P.page(ui.state)
                    local writes={}
                    for _,r in ipairs(rows) do
                        local b=ui.visibleRows[r.id]
                        writes[b]=b.w.writes
                    end
                    local function check(id)
                        local row=P.selected(ui.state)
                        local active=ui.visibleRows[id]
                        assert(V.padOwner()==ui and V.selectedId()==id and row.id==id,code..' '..id)
                        assert(find(ui.detailBox,'TextBlock',row.heading),code..' heading '..id)
                        assert(find(ui.detailBox,'TextBlock',row.sections[1].label),code..' body '..id)
                        assert(ui.nav.focus==active and ui.focusRow==active.w)
                        for _,r in ipairs(rows) do
                            local b=ui.visibleRows[r.id]
                            assert((b.rowLook=='selected' or b.rowLook=='pad')==(id==r.id))
                            assert((b.w.bg==active.w.bg)==(id==r.id))
                            assert((b.rail.brushColor.A==1)==(id==r.id))
                            assert(b.w.writes==writes[b],'the original brush may be cached by Slate')
                            if enabled then
                                assert(b.w.first.kind:match('glass_row.png$'))
                                assert(b.w.first==b.w.WidgetStyle.Normal.ResourceObject)
                            end
                        end
                    end
                    check('builds')
                    assert(ui.listScroll.lastFocus==ui.focusRow,'initial topic may be off screen')
                    ui.listScroll:SetScrollOffset(32)
                    ui.detailScroll:SetScrollOffset(120)
                    local latch=ui.visibleRows.monsters.latch
                    latch.hover,latch.checked=true,true
                    V.tick()
                    check('monsters')
                    assert(ui.detailScroll:GetScrollOffset()==0 and ui.listScroll:GetScrollOffset()==32)
                    assert(V.handlePad('scrollDown') and ui.detailScroll:GetScrollOffset()==72)
                    assert(V.handlePad('up'))
                    check('reserves')
                    assert(ui.detailScroll:GetScrollOffset()==0)
                    assert(V.guideKey(Key.PAGE_DOWN))
                    check('monsters')
                    assert(ui.listScroll.lastFocus==ui.visibleRows.monsters.w)
                    latch.hover=false
                    for i=6,#rows+5 do
                        local id=rows[1+(i-1)%#rows].id
                        assert(V.guideKey(Key.PAGE_DOWN))
                        check(id)
                    end
                    assert(V.guideKey(nil,true) and V.padOwner().state.model.screen=='builds')
                    V.close(true)
                end
            end
        """)

    def test_priorities_move_the_highlight_and_explanation_together(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case(TRACK_BRUSH + """
            local W=require('workshop_ui')
            local L=require('synth_locale')
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for _,enabled in ipairs({true,false}) do
                    textures=enabled
                    local glass=require('glass_workshop')
                    glass.dark=not enabled
                    local m=W.workspace(W.settings({minLevel=30,maxPlus=10,maxPointGap=50}))
                    assert(V.panel(pc,m,cb))
                    click(L.t('合成优先级','Synthesis priorities'))
                    local ui=V.padOwner()
                    local function priority(id) return ui.nav.keys['priority:'..id][1] end
                    local writes={}
                    local function check(index,col)
                        local order=ui.state.priorityOrder
                        local selected=priority(order[index])
                        assert(ui.state.priorityCursor==index and ui.focusRow==selected.w)
                        assert(ui.nav.focus==selected.padRow[col or 1],code..' '..index)
                        for i,id in ipairs(order) do
                            local entry=priority(id)
                            assert((entry.rowLook=='selected' or entry.rowLook=='pad')==(i==index))
                            assert((entry.w.bg==selected.w.bg)==(i==index))
                            if ui.splitRules then
                                local note=assert(pick('TextBlock',m.priorityOptions[id].help))
                                while note.kind~='Border' do note=note.parent end
                                local palette=ui.art.details(not glass.dark)
                                assert((note.brushColor==palette.color('groupSafe'))==(i==index),code..' '..id)
                            end
                            writes[entry]=writes[entry] or entry.w.writes
                            assert(writes[entry]==entry.w.writes)
                            if enabled then
                                assert(entry.w.first.kind:match('glass_row.png$'))
                                assert(entry.w.first==entry.w.WidgetStyle.Normal.ResourceObject)
                            end
                        end
                    end
                    check(1)
                    priority('rank').onClick()
                    check(5)
                    assert(V.handlePad('up'))
                    check(4)
                    assert(V.handlePad('right'))
                    check(4,2)
                    assert(V.handlePad('up'))
                    check(3,2)
                    assert(V.editPriorities('down'))
                    check(4)
                    assert(V.editPriorities('raise'))
                    ui=V.padOwner()
                    check(3)
                    assert(V.handlePad('down'))
                    check(4)
                    V.close(true)
                end
            end
        """)

    def test_draft_talent_and_lineage_marks_do_not_pin_the_detail_rail(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local W=require('workshop_ui')
            for _,key in ipairs({'buildSkills','buildPeak'}) do
                local m=W.workspace({screen='builds',key=key,buildSkills=key=='buildSkills',
                    rows={},columns={{label='方案'}},selectedId=1})
                for i=1,3 do
                    m.rows[i]={id=i,label='Option '..i,heading='Detail '..i,cells={},
                        facets={selected=i==1 or (i==2 and m.buildSkills)}}
                end
                assert(V.panel(pc,m,cb))
                local ui=V.padOwner()
                local function check(id)
                    assert(V.selectedId()==id and find(ui.detailBox,'TextBlock',m.rows[id].heading))
                    for i,r in ipairs(m.rows) do
                        local b=ui.visibleRows[i]
                        assert((b.rail.brushColor.A==1)==(id==i))
                        assert((b.padRole=='rowSelected')==(id==i))
                        assert((not not find(b.w,'TextBlock','✓'))==r.facets.selected)
                    end
                end
                check(1)
                ui.visibleRows[3].onClick()
                check(3)
                assert(V.handlePad('up'))
                check(2)
                V.close(true)
            end
        """)

    def test_completed_and_paddock_keep_single_selection_across_input_changes(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case(TRACK_BRUSH + """
            local workshop=require('workshop_ui')
            local completed=require('completed_view')
            local db={species={gold={name='黄金史莱姆',catalogId='ゴールデンスライム',rank='A'},
                joker={name='小丑史莱姆',catalogId='スライムジョーカー',rank='C'}},skills={}}
            local raw={monsters={}}
            local records={}
            for i,id in ipairs({'32a00','32cc9','other','spare'}) do
                local done=i<=2
                local m={id=id,kind=i%2==1 and 'gold' or 'joker',level=100,plus=35,size='S',
                    completed=done,favorite=done,skills={},personality='普通',baseStats={100,100,100,100,100,100}}
                raw.monsters[i]=m
                if done then records[id]={} end
            end
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            for _,enabled in ipairs({true,false}) do
                textures=enabled
                for _,list in ipairs({'done','add'}) do
                    local model=workshop.workspace(completed.model(raw,records,db,{}))
                    model.defaultFacet=list
                    assert(V.panel(pc,model,cb))
                    V.tick()
                    local ui=V.padOwner()
                    local a,b=table.unpack(P.page(ui.state))
                    local one,two=ui.visibleRows[a.id],ui.visibleRows[b.id]
                    for _,v in ipairs({{one,a},{two,b}}) do
                        local widget,row=v[1],v[2]
                        assert(widget.label.w.text==db.species[row.member.kind].name)
                        assert(find(widget.w,'TextBlock','Lv.100').parent.parent.width==54)
                        assert(find(widget.w,'TextBlock','#'..row.id).parent.parent.width==76)
                        assert(widget.padHint.text==row.heading)
                    end
                    local selected=one.w.bg
                    local writes1,writes2=one.w.writes,two.w.writes
                    local function verify(row,button,other)
                        assert(V.selectedId()==row.id and P.selected(ui.state)==row)
                        assert(ui.focusRow==button.w and ui.nav.focus.padRow==button.padRow)
                        assert(button.rail.brushColor.A==1 and other.rail.brushColor.A<1)
                        assert(button.padRole=='rowSelected' and other.padRole~='rowSelected')
                        assert(button.w.bg~=other.w.bg and other.w.bg~=selected)
                        assert(button.rowLook==(ui.padActive and 'pad' or 'selected'))
                        assert(one.w.writes==writes1 and two.w.writes==writes2,'stale Slate resource risk')
                        if enabled then
                            for _,v in ipairs({one,two}) do
                                assert(v.w.first.kind:match('glass_row.png$'))
                                assert(v.w.first==v.w.WidgetStyle.Normal.ResourceObject)
                            end
                        end
                    end
                    two.onClick()
                    verify(b,two,one)
                    one.latch.hover=true
                    V.tick()
                    verify(b,two,one)
                    assert(V.handlePad('up'))
                    verify(a,one,two)
                    assert(V.handlePad('down'))
                    verify(b,two,one)
                    V.resetPad()
                    one.latch.hover=false
                    V.tick()
                    verify(b,two,one)
                    one.onClick()
                    verify(a,one,two)
                    assert(V.handlePad('accept'))
                    model.selectedId=b.id
                    assert(V.panel(pc,model,cb))
                    ui=V.padOwner()
                    assert(V.selectedId()==b.id and ui.nav.focus==ui.visibleRows[b.id])
                    V.close(true)
                end
            end
        """)

    def test_equal_width_nav_stays_in_order_in_every_locale(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local L=require('synth_locale')
            local W=require('workshop_ui')
            local F=require('pad_focus')
            local primary={'tabPreview','settings','skills','monsters','reserves'}
            local groups={{'preview'},{'settings'},{'goals'},
                {'wanted','builds','completed','monsterSettings'},{'routeReserves','locks'}}
            local function check(band,expected)
                local line
                assert(#band==expected)
                for _,button in ipairs(band) do
                    local stack=button.w
                    while stack.parent.kind~='HorizontalBox' do stack=stack.parent end
                    line=line or stack.parent
                    assert(stack.parent==line and stack.Slot.size.SizeRule==1 and stack.Slot.size.Value==1)
                    assert(stack.Slot.inset.Left==2 and stack.Slot.inset.Right==2)
                end
            end
            function props:SetPadding(inset) self.inset=inset end
            local window=P.window
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for _,width in ipairs({760,920,1140}) do
                    P.window=function(state,_,...) return window(state,{width=width,height=560},...) end
                    local function audit(ui,name,expected,active)
                        local band=ui.nav.keys[name]
                        local main=name=='tabs'
                        local count=#expected
                        check(band,count)
                        assert(band.active==active,code..' '..name..' active')
                        for j,tab in ipairs(ui.state.model[name]) do
                            assert(tab.id==expected[j] and (not not tab.active)==(j==active))
                            local text=band[j].label.w.text
                            assert(text==tab.label or (text==tab.shortLabel and band[j].padHint.title==tab.label))
                            local icon=width>=(main and 840 or 920) and (main and 24 or 21) or 0
                            local needed=(P.buttonWidth(text)-20)*(main and 1 or 13/14)+12+icon
                            assert(needed<=(width-44)/count-4,code..' '..width..' '..name..' '..text..' '..needed)
                        end
                        local suffix=main and 'Tab' or 'Sub'
                        assert(F.tab(ui.nav,'next'..suffix)==band[active%count+1])
                        assert(F.tab(ui.nav,'prev'..suffix)==band[(active+count-2)%count+1])
                    end
                    for i,ids in ipairs(groups) do
                        for j,id in ipairs(ids) do
                            local m=W.workspace({screen=id,rows={},facets=id=='completed' and {
                                {id='done',label='2'},{id='add',label='156'}} or nil},true)
                            assert(V.panel(pc,m,cb))
                            local ui=V.padOwner()
                            audit(ui,'tabs',primary,i)
                            if id=='goals' then assert(not ui.nav.keys.subtabs)
                            elseif i>=3 then audit(ui,'subtabs',ids,j) end
                            if id=='completed' then check(ui.nav.keys.facets,2) end
                            V.close(true)
                        end
                    end
                    local quota=W.workspace({screen='quota-42'})
                    assert(quota.tabs[3].active and not quota.subtabs)
                    if code=='en' then assert(quota.tabs[5].label=='Reserves' and quota.tabs[3].label=='Talent reserves') end
                    local field=W.workspace({screen='routeReserves',rows={}})
                    require('field_planner').decorate(field)
                    assert(V.panel(pc,field,cb))
                    local nav=V.padOwner().nav
                    local band=nav.keys.subtabs
                    assert(field.subtabs[2].id=='locks' and not field.subtabs[2].disabled and band[2].enabled~=false)
                    assert(F.tab(nav,'nextSub')==band[2] and F.tab(nav,'prevSub')==band[2])
                    V.close(true)
                end
                for _,origin in ipairs({'completed','builds'}) do
                    local model=W.workspace({screen='trainingItems',itemOrigin=origin})
                    for _,a in ipairs(model.subtabs) do
                        assert(a.active==(origin==a.id) and not a.disabled)
                    end
                end
            end
        """)
