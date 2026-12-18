"""Locked-parent controls across filters, paging, keyboard and controller."""
import unittest

import test_mouse_panel


class LockLayoutTests(unittest.TestCase):
    def widget_case(self, scenario):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local L=require('synth_locale')
            local W=require('workshop_ui')
            local G=require('glass_workshop')
            local C=require('reserve_controls')
            local window=P.window
            local function run(test)
                for _,code in ipairs(L.option('').values) do
                    L.set(code)
                    for _,size in ipairs({{760,440},{920,560},{1190,675}}) do
                        P.window=function(state,_,...)
                            return window(state,{width=size[1],height=size[2]},...)
                        end
                        for _,dark in ipairs({false,true}) do
                            G.dark=dark
                            test(code..' '..size[1]..' '..tostring(dark))
                            V.close(true)
                        end
                    end
                end
            end
            local raw={monsters={}}
            local db={species={s={name='Species'}},skills={A={name='Forest'},B={name='Ocean'}}}
            local locks={targets={'A','B'},byTarget={A={uid01=true},B={uid01=true}}}
            for i=1,40 do
                raw.monsters[i]={id=('uid%02d'):format(i),kind='s',nickname=string.rep('Long name ',5),
                    level=100,plus=98,skills={},favorite=true,party=i==1}
            end
        """ + scenario)

    def test_full_row_hit_targets_fitted_cells_and_empty_search(self):
        self.widget_case("""
            run(function(tag)
                local m=W.workspace(W.materials(raw,db,locks))
                assert(P.adaptive(m) and P.fixedPager(m))
                assert(V.panel(pc,m,cb))
                local ui=V.padOwner()
                local width=ui.width-54-ui.detailBox.width
                for i=2,#m.columns do width=width-m.columns[i].width-2 end
                assert(width>=170,tag..' name and portrait')
                local function inspect(row)
                    assert(V.selectedId()==row.id,tag)
                    local b=ui.visibleRows[row.id]
                    assert(b.padHint.text==row.sections[1].text,tag)
                    assert(find(ui.detailBox,'TextBlock',row.lockIdentity),tag)
                    assert(find(ui.detailBox,'TextBlock',row.sections[1].text),tag)
                    assert(b.label.w.parent.kind=='ScaleBox',tag)
                    for i,cell in ipairs(row.cells) do
                        local text=assert(find(b.w,'TextBlock',tostring(cell.text)),tag)
                        assert(text.parent.kind=='ScaleBox' and text.parent.parent.width==m.columns[i+1].width,tag)
                    end
                end
                inspect(m.rows[1])
                if ui.visibleRows.uid02 then
                    click('#uid02')
                    assert(ui==V.padOwner(),tag)
                    inspect(m.rows[2])
                end
                local function search(q)
                    ui.query.w:SetText(q)
                    click(L.t('搜索','Search'))
                    ui=V.padOwner()
                    assert(ui.hasPager and ui.nav.keys.pager,tag)
                end
                search('Ocean')
                inspect(m.rows[1])
                assert(m.rows[1].cells[3].text:find('+3',1,true))
                search('missing')
                assert(not V.selectedId() and not ui.nav.keys['unlock:A'],tag)
                assert(find(ui.detailBox,'TextBlock',L.t('没有匹配项','No matches')),tag)
                assert(not pick('TextBlock',m.emptyText) and not V.reviewRelease(),tag)
                click(L.t('清空','Clear'))
                ui=V.padOwner()
                inspect(m.rows[1])
            end)
        """)

    def test_controller_can_open_second_release_without_changing_parent(self):
        self.widget_case("""
            run(function(tag)
                local m=W.workspace(W.materials(raw,db,locks))
                assert(V.panel(pc,m,cb))
                local ui=V.padOwner()
                assert(V.selectedId()=='uid01' and ui.nav.focus==ui.visibleRows.uid01,tag)
                V.handlePad('right')
                assert(ui.nav.focus.lockRelease.targetId=='A',tag)
                V.handlePad('down')
                assert(ui.nav.focus.lockRelease.targetId=='B' and V.selectedId()=='uid01',tag)
                V.handlePad('left')
                assert(ui.nav.focus==ui.visibleRows.uid01,tag)
                V.handlePad('right')
                V.handlePad('down')
                assert(V.reviewRelease() and V.padOwner().state.confirm.rowId=='B',tag)
                assert(V.backFromConfirmation() and #events==0,tag)
            end)
        """)

    def test_parent_filters_and_paused_lock_hints(self):
        self.widget_case("""
            run(function(tag)
                local settings={onlyTwoSkills=true,quotasPaused=true,protectFavorite=false,protectTeam=false}
                local m=W.workspace(W.settings(settings))
                assert(V.panel(pc,m,cb))
                local ui=V.padOwner()
                assert(ui.nav.keys.locks[1].enabled,tag)
                for i=4,6 do
                    local f=m.fields[i]
                    assert(pick('TextBlock',f.help),tag..' '..f.id)
                    assert(ui.nav.keys['field:'..f.id][1].enabled,tag)
                end
                if ui.splitRules then
                    local box=assert(pick('TextBlock',m.fields[2].checkboxAtMax.help))
                    assert(box.parent==pick('TextBlock',m.fields[2].label).parent.parent,tag)
                end
                click(m.lockedParents.label)
                assert(events[#events][1]=='locks',tag)
                local empty=W.workspace(W.materials({monsters={}},{species={}},{targets={}},nil,settings))
                C.disableRoutes(empty)
                assert(V.panel(pc,empty,cb))
                assert(pick('TextBlock',empty.emptyText),tag)
                assert(pick('TextBlock',C.twoTreeCaption()),tag)
                assert(pick('TextBlock',L.t('预留已暂停。','Reserves are paused.')),tag)
                assert(not V.padOwner().nav.keys.subtabs[1].enabled,tag)
                click(empty.actions[1].label)
                assert(events[#events][1]=='settings',tag)
            end)
        """)
