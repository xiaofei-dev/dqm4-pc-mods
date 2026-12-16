"""Geometry and action anchors shared by all states of the right-hand build browser."""
import unittest

import test_build_teams


class BuildCardLayoutTests(unittest.TestCase):
    def test_empty_saved_team_and_individual_share_the_same_frame(self):
        fixture = test_build_teams.BuildTeamTests()
        fixture.setUp()
        fixture.vm.execute("""
            local browser=require('build_browser')
            local overview=require('build_overview')
            local pf=require('pad_focus')
            local props={}
            local function make(kind)
                return setmetatable({kind=kind},{__index=props})
            end
            function props:AddChild(w,gap)
                assert(w.kind,'expected a widget')
                self[#self+1]=w
                w.gap=gap or 0
                return w
            end
            function props:SetSize(size) self.weight=size.Value end
            props.AddChildToHorizontalBox=props.AddChild
            props.SetContent=props.AddChild
            local function same(w) return w end
            local function sized(w,width,height)
                local s=make('SizeBox')
                s.width,s.height=width,height
                s:AddChild(w)
                return s
            end
            local function fill(w) w.weight=1;return w end
            package.loaded['mh.ui']={construct=make,sized=sized,fill=fill,vcenter=same,pad=same}
            local art={glyph=make,surface=make,strong=same}
            function art.label(text)
                local w=make('TextBlock')
                w.text=assert(text)
                return {w=w}
            end
            local kit={attach=props.AddChild,horizontal=props.AddChild,fit=same,
                wrap=function(label) return label.w end,action=function() return function() end end}
            function kit.nav(ui,label,fn,role,disabled,height,hint)
                local w=make('Button')
                w.enabled,w.height,w.label=not disabled,height,label
                return pf.add(ui,w,hint)
            end
            function kit.skill(ui,w,part,group)
                assert(group)
                pf.row(ui,group,ui.detailScroll)
                return pf.add(ui,w,part.text)
            end
            for _,code in ipairs(locale.option('').values) do
                loadNames(code)
                local builds=teams.apply('team-daily',db)
                builds[2]=nil
                local model=editor.model({},{monsters={}},db,{},builds)
                local team=model.rows[5]
                for _,size in ipairs({{760,440},{920,560},{1140,670}}) do
                    local short=size[2]<510
                    local function render(draw,row,section)
                        local ui={art=art,width=size[1],height=size[2],detailBase=439,
                            state={model=model,selected=row and row.id,buildSection=section,facet='stars',query=''}}
                        local host=make('Border')
                        draw(ui,host,row,art,kit)
                        local f=host[1]
                        assert(#f==4)
                        assert(f[1].height==(short and 41 or 43))
                        assert(f[1][1][1].width==(short and 35 or 43))
                        assert(#f[2]==3)
                        for _,button in ipairs(f[2]) do
                            assert(button.height==(short and 23 or 26) and button.weight==1)
                        end
                        assert(f[3]==ui.detailScroll and f[3].weight==1)
                        assert(f[4][1].weight==2 and f[4][2].weight==1 and f[4][2].height==28)
                        assert(f[4][2].padScroll==nil)
                        assert(f[4][2].enabled==(draw~=browser.empty))
                        return ui.nav.keys
                    end
                    local empty=render(browser.empty,model.rows[2])
                    assert(empty.details[1].padHint=='buildEdit' and empty.details[1].enabled)
                    assert(not empty.buildSections[1].enabled)
                    local filtered=render(browser.empty,nil)
                    assert(not filtered.details[1].enabled and not filtered.buildSections[1].enabled)
                    for _,present in ipairs({true,false}) do
                        function art.icon(parent)
                            if present then return parent:AddChild(make('Image')) end
                        end
                        local group=render(browser.team,team)
                        assert(group.details[1].padHint=='buildApplyTeam' and #group.teamSkills1==3)
                        local member=browser.member(team,1,db)
                        member.heading=('_'):rep(100)..member.heading
                        for tab=1,3 do
                            local personal=render(overview.mount,member,tab)
                            local saved=render(overview.mount,model.rows[1],tab)
                            assert(personal.details[1].padHint=='teamBack' and #personal.details==6)
                            assert(saved.details[#saved.details].padHint=='monsterSheet')
                            if tab~=2 then
                                for _,cell in ipairs(personal.teamSkills1) do assert(cell.weight==1) end
                            end
                        end
                    end
                end
            end
        """)
