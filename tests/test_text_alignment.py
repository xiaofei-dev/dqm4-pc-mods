"""Exercise actual Mod Hub slot properties across translations and data widths."""
import unittest

import test_mouse_panel


class TextAlignmentTests(unittest.TestCase):
    def setUp(self):
        self.panel = test_mouse_panel.MousePanelTests()
        self.panel.setUp()

    def test_goal_notes_profile_growth_and_unlocks_keep_columns(self):
        self.panel._run_widget_case("""
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetSize(n) self.weight=n.Value end
            local locale=require('synth_locale')
            local window=P.window
            local function check(label,align,root)
                local t=assert(root and find(root,'TextBlock',label) or pick('TextBlock',label),label)
                assert(t.parent.kind=='ScaleBox' and t.Slot.align==align,label)
                return t.parent.parent
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local labels=require('build_peak_text')()[1]
                for _,width in ipairs({760,1140}) do
                    P.window=function(s,_,...) return window(s,{width=width,height=640},...) end
                    local list={screen='wanted',queryable=true,rows={},defaultFacet='selected',
                        facets={{id='selected',label='Selected'}},description='test'}
                    local profile={label='Profile',caption='Ranking',stats={},
                        sum={label='Sum',value=5500,peak=6000,rank=101,total=573}}
                    local growth={label='Growth',headers={'Stat','Bloodline','Now','Lv.100','Cap','Gap','Seeds'},
                        growth={rows={}}}
                    for j=1,6 do
                        profile.stats[j]={label=labels[j],value=600+j,peak=2000,rank=j,total=573}
                        growth.growth.rows[j]={label='Row '..j,now=j,predicted=910+j,cap=1200+j,
                            gap=290,score=j,goal=10,seeds=97}
                    end
                    for j,count in ipairs({1,19}) do
                        list.rows[j]={id=j,portraitKind='P'..j,grade=8,rank='S',label='Monster '..j,
                            facets={selected=true},remaining=count,estimate='Estimate '..j,scanned=true,
                            sections={{label='Action',text='Next step'},profile,growth,
                                {label='Traits',traits={{name='Alpha',level=1,effect='Effect A'},
                                    {name='Beta',level=60,effect='Effect B'}}}}}
                    end
                    assert(V.panel(pc,require('workshop_ui').workspace(list),cb))
                    local widths={}
                    for j,row in ipairs(list.rows) do
                        local root=V.padOwner().visibleRows[j].w
                        local short=require('synthesis_count').short(row)
                        widths[j]=check(short,1,root).width
                    end
                    assert(widths[1] and widths[1]==widths[2],code)
                    check('Monster 1',1)
                    check('Sum',1)
                    assert(check('5500',3).width==40 and check('#101 / 573',3).width==74)
                    for j=1,6 do
                        check(labels[j],1)
                        check(tostring(600+j),3)
                        check('Row '..j,1)
                        check(tostring(910+j),3)
                        check(tostring(1200+j),3)
                    end
                    check('Stat',1)
                    for _,name in ipairs({'Bloodline','Now','Lv.100','Cap','Gap','Seeds'}) do check(name,3) end
                    assert(check('Lv.1',3).width==check('Lv.60',3).width)
                    assert(pick('TextBlock','Alpha') and pick('TextBlock','Effect B'))
                    assert(#events==0)
                    V.close()
                end
            end
        """)

    def test_preview_text_reserves_the_same_width_without_a_texture(self):
        self.panel._run_widget_case("""
            local portraits=require('monster_portraits')
            portraits.page=function(U)
                return function(id,size)
                    if id=='A' then return U.sized(U.construct('Image'),size,size) end
                end
            end
            function props:SetJustification(n) self.justify=n end
            local rows={}
            for i,id in ipairs({'A','B'}) do
                rows[i]={id=id,label='Preview '..id,name='Name '..id,portraitKind=id,
                    parents='Parent 1 × Parent 2',grade='S',plus=10,sections={{label='Info',text='Sample'}}}
            end
            local m=require('workshop_ui').workspace({screen='preview',rows=rows,title='Preview',
                description='Test',queryable=true,roomyPairs=true})
            assert(V.panel(pc,m,cb))
            local function layout(id)
                local row=assert(V.padOwner().visibleRows[id])
                local strip=row.w.children[1]
                local pic=strip.children[1]
                assert(row.label.w.justify==0)
                return pic.width,pic.height
            end
            local aw,ah=layout('A')
            local bw,bh=layout('B')
            assert(aw and aw==bw and ah==bh)
            V.close()
        """)
