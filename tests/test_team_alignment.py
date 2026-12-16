"""Fixed team-list columns must also preserve the actual hit and focus targets."""
import unittest

import test_mouse_panel


class TeamAlignmentTest(unittest.TestCase):
    def test_team_columns_do_not_depend_on_size_stars_or_progress(self):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local lang=require('synth_locale')
            local editor=require('build_view')
            local workshop=require('workshop_ui')
            local names=require('local_names')
            local db={species={},skills={},maxPoints={}}
            for id,n in pairs(names.species) do db.species[id]={name=n,rank='S'} end
            for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
            local window=P.window
            function props:SetPadding(p) self.padding=p end
            function props:SetHorizontalAlignment(a) self.align=a end
            function props:SetJustification(a) self.justification=a end
            local function verify(code,width,height)
                lang.set(code)
                P.window=function(state,pref,...) return window(state,{width=width,height=height},...) end
                local builds=require('build_teams').apply('team-scout',db)
                builds[4]=nil
                local model=editor.model({slot=1},{monsters={}},db,{},builds)
                model.rows[1].remaining=1
                model.rows[2].remaining=132
                model.rows[3].remaining=nil
                model.rows[5].facets.stars=true
                assert(V.panel(pc,workshop.workspace(model),function() error('unexpected action') end))
                local ui=V.padOwner()
                local counts,total={},0
                local columns,estimateWidth,statusWidth
                for _,r in ipairs(model.rows) do
                    local button=assert(ui.visibleRows[r.id],r.id)
                    local strip=button.w.children[1]
                    local name=button.label.w
                    assert(name.Slot.align==1 and name.justification==0,code..' '..r.id)
                    if r.team then
                        counts[#r.team]=true
                        total=total+#r.team
                        assert(#strip.children==3 and strip.children[2]==name.parent)
                        local marker=strip.children[1]
                        assert(marker.width==14 and marker.Slot.padding.Right==1)
                        local box=strip.children[3]
                        assert(box.width==(ui.width>=920 and 72 or 50))
                        local sizes=box.children[1].children
                        local line=button.w.parent.parent.children
                        assert(#line==6 and #sizes==4)
                        local nav=assert(ui.nav.keys['row:'..r.id])
                        assert(#nav==#r.team+1,'empty portrait gained focus')
                        local metrics={}
                        for j=1,4 do
                            assert(sizes[j].Slot.size.SizeRule==1 and sizes[j].Slot.size.Value==1)
                            local slot=line[j+2]
                            assert(slot.width==(ui.width>=920 and 32 or 28))
                            table.insert(metrics,slot.width+slot.Slot.padding.Right)
                            if j<=#r.team then
                                local text=sizes[j].children[1]
                                assert(text.Slot.align==2 and text.text==r.cells[1].sizes[j])
                                assert(nav[j+1].teamMember.portrait==r.team[j])
                            else
                                assert(slot.children[1].kind=='Spacer' and sizes[j].kind=='Spacer')
                                assert(not find(slot,'Button') and not find(slot,'CheckBox'))
                            end
                        end
                        local widths=table.concat(metrics,',')
                        assert(not columns or columns==widths)
                        columns=widths
                    else
                        local header=ui.memberTargets[r.id].children[1].children
                        local first,caption,badge=header[1],header[#header-1],header[#header]
                        assert(first.width==16 and first.children[1].children[1].Slot.align==1)
                        assert(#header==(ui.width>=920 and 4 or 3))
                        assert(caption.children[1].children[1].Slot.align==1)
                        if r.remaining then assert(badge.children[1].children[1].Slot.align==3)
                        else assert(badge.children[1].kind=='Spacer') end
                        assert(badge.width==(ui.width>=1100 and 26 or 22))
                        assert(strip.children[1].width==24)
                        assert(#strip.children==4)
                        local counter,progress=strip.children[3],strip.children[4]
                        assert(not estimateWidth or estimateWidth==counter.width)
                        assert(not statusWidth or statusWidth==progress.width)
                        estimateWidth,statusWidth=counter.width,progress.width
                    end
                end
                assert(counts[2] and counts[3] and counts[4] and #ui.memberButtons==total)
                V.close(true)
            end
            for _,code in ipairs(lang.option('').values) do
                verify(code,760,440)
                verify(code,920,560)
                verify(code,1140,670)
            end
        """)
