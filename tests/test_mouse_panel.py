from pathlib import Path
import os
import unittest
from tempfile import TemporaryDirectory

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class MousePanelTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("package.path=scripts..'/?.lua;'..package.path; require('synth_locale').set('zh-Hans'); P=require('mouse_panel')")

    def test_catalog_layout_depends_on_viewport_not_filter_or_count(self):
        self.vm.execute("""
            local m={screen="wanted",queryable=true,facets={},subtabs={}}
            for _,height in ipairs({440,479,480,560,599,600,720,1000}) do
                local pitch,n=P.goalPitch(m,height)
                if height==560 then assert(n==5 and pitch==34) end
                for _,facet in ipairs({"selected","unselected","collected"}) do
                    local p,k=P.goalPitch(m,height,facet)
                    assert(p==pitch and k==n and p>=34 and p<=40)
                end
            end
            local empty=require('workshop_ui').workspace({
                screen="routeReserves",reserveCards=true,description="No active plan"})
            assert(not empty.rows and P.goalPitch(empty,560))
            for _,model in ipairs({m,empty}) do
                local count=0
                for height=440,1080 do
                    local p,n=P.goalPitch(model,height)
                    assert(n>=count,model.screen.." lost a row at "..height)
                    local overhead=(height>=600 and 364 or 356)
                        + ((model==m and P.goalHint(model,height)) and 32 or 0)
                    assert(p*n<=height-overhead,model.screen.." overflow at "..height)
                    count=n
                end
            end
        """)

    def test_grade_filters_count_search_hits_and_restore_per_facet(self):
        self.vm.execute("""
            local materialized={}
            local m={screen='wanted',queryable=true,defaultFacet='unselected',rows={},subtabs={},
                facets={{id='unselected'},{id='collected'}},ensureDetails=function(row)
                    if not row.detail then
                        materialized[#materialized+1]=row.id
                        row.detail=row.label
                    end
                end}
            for i=1,580 do
                local collected=i>500
                m.rows[i]={id=i,grade=1+(i-1)%9,label=i%2==0 and 'Red' or 'Blue',
                    facets={unselected=not collected,collected=collected}}
            end
            local s=P.bind(nil,m,function() end)
            P.fitRows(s,440,760)
            local rows,pages,count,counts=P.page(s,nil,true)
            assert(count==500 and counts.all==500 and counts[9]==55 and counts[1]==56)
            assert(pages==250 and #rows==2 and s.selected==1 and #materialized==0)
            assert(P.selected(s).detail=='Blue' and #materialized==1)
            P.toggleRank(s,9)
            assert(s.rank==9 and select(3,P.page(s))==55)
            P.turnPage(s,1)
            P.toggleRank(s,1)
            assert(s.page==1 and P.rankSelected(s.rank,9) and P.rankSelected(s.rank,1))
            assert(select(3,P.page(s))==111)
            P.filter(s,'Red')
            rows,pages,count,counts=P.page(s,nil,true)
            assert(counts.all==250 and counts[1]==28 and counts[9]==27 and count==55)
            assert(rows[1].id==10 and rows[2].id==18)
            P.select(s,rows[2])
            assert(P.selected(s).detail=='Red' and #materialized==2)
            P.facet(s,'collected')
            assert(s.rank=='all' and select(3,P.page(s))==80)
            P.toggleRank(s,2)
            P.facet(s,'unselected')
            assert(s.selected==18 and s.query=='Red' and select(3,P.page(s))==55)
            P.toggleRank(s,9)
            assert(s.rank==1 and select(3,P.page(s))==28)
            P.toggleRank(s,1)
            assert(s.rank=='all' and select(3,P.page(s))==250)
            for i=1,9 do P.toggleRank(s,i) end
            assert(s.rank=='all' and s.query=='Red')
            P.toggleRank(s,3); P.toggleRank(s,4); P.toggleRank(s,'all')
            assert(s.rank=='all' and select(3,P.page(s))==250)
        """)

    def test_goal_lists_remember_selection_after_add_remove_and_visit_to_reserves(self):
        self.vm.execute("""
            local function goals(added)
                local m={screen='wanted',key='enabled',queryable=true,rows={},defaultFacet='unselected',
                    facets={{id='selected'},{id='unselected'},{id='collected'}},subtabs={},
                    fields={{id='wantedEnabled',onToggle={}},{id='wantedIgnoreLimits',onToggle={}}}}
                for i=1,22 do
                    local selected=i==1 or i==added
                    m.rows[i]={id=i,label='Monster '..i,grade=8,
                        facets={selected=selected,unselected=not selected and i~=22,collected=i==22}}
                end
                return m
            end
            local noop=function() end
            for _,layout in ipairs({{760,440},{920,560},{1050,680}}) do
                local s=P.bind(nil,goals(),noop)
                local width,height=table.unpack(layout)
                P.fitRows(s,height,width)
                local capacity=s.pageCapacity
                assert(capacity>=2)
                s.rank=8
                P.filter(s,'Monster')
                P.turnPage(s,1)
                local chosen=P.page(s)[2]
                P.select(s,chosen)
                s=P.bind(s,goals(chosen.id),noop)
                P.fitRows(s,height,width)
                assert(s.page==2 and s.facet=='unselected' and s.selected==chosen.id+1)
                P.facet(s,'collected')
                assert(s.selected==22 and s.query=='' and s.rank=='all')
                P.facet(s,'selected')
                assert(s.selected==1 and #P.page(s)==2)
                P.select(s,P.page(s)[2])
                s=P.bind(s,goals(),noop)
                assert(s.facet=='selected' and s.selected==1)
                P.facet(s,'unselected')
                local keep=s.selected
                assert(s.rank==8 and s.query=='Monster' and keep==chosen.id+1)
                s=P.bind(s,{screen='routeReserves'},noop)
                s=P.bind(s,goals(),noop)
                assert(s.rank==8 and s.query=='Monster' and s.selected==keep and s.pageCapacity==capacity)
                local reserves={screen='routeReserves',rows={{id='x',label='held 1'},{id='y',label='held 2'}},
                    reserveCards=true,queryable=true,fields=goals().fields,subtabs={}}
                s=P.bind(s,reserves,noop)
                P.filter(s,'held')
                P.select(s,reserves.rows[2])
                local target=goals()
                target.focusGoal=1
                s=P.bind(s,target,noop)
                assert(s.facet=='selected' and s.selected==1 and s.query=='' and s.rank=='all')
                s=P.bind(s,reserves,noop)
                assert(s.query=='held' and s.selected=='y')
                s=P.bind(s,goals(),noop)
                P.facet(s,'unselected')
                assert(s.selected==keep and s.rank==8 and s.query=='Monster')
                P.filter(s,'nonexistent')
                assert(#P.page(s)==0 and not s.selected)
                P.facet(s,'selected')
                assert(s.selected==1 and s.query=='')
                s=P.bind(s,{screen='wanted',key='disabled'},noop)
                assert(not s.goalMarks and not s.goalReturn)
            end
        """)

    def test_reserve_card_resize_and_filter_keep_the_individual(self):
        self.vm.execute("""
            local m={screen="routeReserves",queryable=true,reserveCards=true,rows={},pageSize=8,
                columns={{label="Monster"},{label="Target",width=120}}}
            for i=1,24 do
                m.rows[i]={id="id-"..i,label="Dragon",reserveTarget="Chiron",level=30,
                    keywords="Chiron "..i,displayLabel="Dragon #"..i,cells={{text="Chiron"}}}
            end
            local s=P.bind(nil,m,function(cmd,id) assert(cmd=="select" and id=="id-12") end)
            P.page(s); P.select(s,m.rows[12])
            for _,case in ipairs({{1024,680,6},{780,570,11},{950,605,6}}) do
                local w,h,n=table.unpack(case)
                P.fitRows(s,h,w)
                P.measurePairs(s,h,w,350,true)
                local rows=P.page(s)
                local visible=false
                for _,r in ipairs(rows) do if r.id=="id-12" then visible=true end end
                assert(visible and #rows==n and s.selected=="id-12")
            end
            P.filter(s,"Chiron 12")
            local r,p,c=P.page(s)
            assert(c==1 and #r==1 and s.selected=="id-12" and p==1)
        """)

    def test_filter_paging_and_rebind_preserve_named_row_and_draft(self):
        self.vm.execute("""
            local rows={}
            for i=1,318 do rows[i]={id='TREE_'..i,label='技能 '..i} end
            rows[289].label='攻击力提升4'
            local model={screen='goals',pageSize=7,rows=rows,
                fields={{id='copies',type='number',value=1,min=1,max=99}}}
            local function cb() end
            local s=P.bind(nil,model,cb)
            local r,p,count=P.page(s)
            assert(count==318 and p==46 and r[1].id=='TREE_1')
            s.page=46; r=P.page(s); assert(#r==3 and r[3].id=='TREE_318')
            P.filter(s,' 攻击力 '); r=P.page(s)
            assert(#r==1 and s.selected=='TREE_289')
            s.draft.copies='17'
            s=P.bind(s,model,cb); r=P.page(s)
            assert(s.query=='攻击力' and s.draft.copies=='17' and s.selected=='TREE_289')
            P.filter(s,'tree_318'); r=P.page(s); assert(r[1].id=='TREE_318')
            P.filter(s,'不存在'); r,p,count=P.page(s); assert(count==0 and s.selected==nil)
            model.fieldContext='other-tree'; s=P.bind(s,model,cb); assert(s.draft.copies==1)
        """)

    def test_full_tree_sp_filter_composes_with_search_and_survives_quota_edit(self):
        self.vm.execute("""
            local items,skills,caps={},{},{}
            for i,cost in ipairs({99,100,149,150,200}) do
                local id='t'..i
                caps[id]=cost
                skills[id]={name='技能'..i}
                items[i]={id=id,name=skills[id].name}
            end
            local raw={monsters={}}
            local idx={caps=caps}
            local quota=require('reserve_view').list(items,raw,{thresholds={}},idx)
            table.insert(items,1,{name='清理牧场'})
            local goal=require('goal_view').build({items=items,copies=1,cursor=1},raw,{skills=skills},idx)
            local function cb() error('filter dispatched an action') end
            for _,model in ipairs({quota,goal}) do
                local s=P.bind(nil,model,cb)
                s.minSkillCost=100
                local rows,_,n=P.page(s)
                assert(n==4 and rows[1].cap==100)
                s.minSkillCost=150
                rows,_,n=P.page(s)
                assert(n==2 and rows[1].cap==150 and rows[2].cap==200)
                P.filter(s,'技能4')
                rows,_,n=P.page(s)
                assert(n==1 and rows[1].cap==150 and s.selected=='t4')
                if model.screen=='quotas' then
                    local edit=P.bind(s,{screen='quota-t4'},cb)
                    local back=P.bind(edit,model,cb)
                    assert(back.minSkillCost==150 and back.query=='技能4' and back.selected=='t4')
                end
            end
        """)

    def test_accented_and_fullwidth_talent_names_match_keyboard_queries(self):
        self.vm.execute("""
            local model={screen='goals',queryable=true,rows={
                {id='sword',label='Épée'},{id='fire',label='Großbrand'},
                {id='hp',label='ＨＰアップ４'},{id='lightning',label='Relámpago'}}}
            local s=P.bind(nil,model,function() end)
            for _,case in ipairs({{'epee','sword'},{'ÉPÉE','sword'},{'GROSSBRAND','fire'},
                {'Hpアップ4','hp'},{'RELAMPAGO','lightning'}}) do
                P.filter(s,case[1]); local rows,_,count=P.page(s)
                assert(count==1 and rows[1].id==case[2],case[1])
            end
            assert(P.searchText('E'..utf8.char(0x301)..'pe'..utf8.char(0x301)..'e')=='epee')
        """)

    def test_costly_actions_require_fresh_confirmation_and_numeric_fields(self):
        self.vm.execute("""
            local model={screen='settings',fields={
                {id='gap',type='number',value=50,min=0,max=9999,allowUnlimited=true},
                {id='fav',type='toggle',value=false}}}
            local calls={}
            local function cb(event,id,fields) calls[#calls+1]={event,id,fields} end
            local s=P.bind(nil,model,cb)
            local action={id='all',destructive=true}
            s.draft.gap='1e5'; P.action(s,action,'a')
            assert(s.error and not s.confirm and #calls==0)
            s.draft.gap='不限'; P.action(s,action,'a'); assert(s.confirm)
            P.confirm(s,false); P.confirm(s,true); assert(#calls==0)
            P.action(s,action,'a'); s=P.bind(s,model,cb); P.confirm(s,true); assert(#calls==0)
            P.action(s,action,'a'); P.confirm(s,true); P.confirm(s,true)
            assert(#calls==1 and calls[1][1]=='all' and calls[1][2]=='a')
            assert(calls[1][3].gap==-1 and calls[1][3].fav==false)
            s.draft.gap=''
            P.action(s,{id='applySettings'}); assert(s.error and #calls==1)
            P.action(s,{id='back'}); assert(not s.error and #calls==2 and calls[2][1]=='back')
            P.action(s,{id='quotas',discardEdits=true}); assert(calls[3][1]=='quotas')
        """)

    def test_quota_editor_returns_to_filtered_tree_after_resort(self):
        self.vm.execute("""
        local cb=function() end
        local function tree(k) return {id=k,label='恢复 '..k} end
        local list={screen='quotas',pageSize=2,rows={tree('A'),tree('B'),tree('C'),tree('D'),tree('E')}}
        local s=P.bind(nil,list,cb)
        P.filter(s,'恢复'); s.page=2; P.page(s); assert(s.selected=='C')
        -- The player clicks D's row action while C is selected.
        local editor=P.bind(s,{screen='quota-D',fields={{id='copies',value=1}}},cb)
        editor.draft.copies=5
        list.rows={tree('D'),tree('A'),tree('B'),tree('C'),tree('E')}
        local result=P.bind(editor,list,cb); local shown=P.page(result)
        assert(result.page==1 and result.query=='恢复' and result.selected=='D' and shown[1].id=='D')
        assert(result.draft.copies==nil and not result.confirm)
        P.filter(result,'只筛一条'); P.page(result)
        local manual=P.bind(result,{screen='quota-D'},cb)
        local empty=P.bind(manual,list,cb); local rows,p,count=P.page(empty)
        assert(count==0 and #rows==0 and p==1 and empty.selected==nil and empty.query=='只筛一条')
        local fresh=P.bind(nil,list,cb); assert(fresh.query=='' and fresh.page==1)
        list.selectedId='E'; local keyboard=P.bind(fresh,list,cb); assert(keyboard.page==3 and keyboard.selected=='E')
        """)

    def test_editing_saved_intermediate_quota_returns_to_its_route(self):
        self.vm.execute("""
            local legacy={id='editQuota',targetId='I2'}
            local row={id='I4',label='智力提升4',keywords='智力提升2',facets={owned=true},detailActions={legacy}}
            local list={screen='quotas',facets={{id='owned'}},rows={row}}
            local edited
            local function cb(action,id) if action=='editQuota' then edited=id end end
            local s=P.bind(nil,list,cb)
            P.filter(s,'智力提升2'); P.facet(s,'owned'); P.page(s)
            P.action(s,legacy,s.selected); assert(edited=='I2')
            local editor=P.bind(s,{screen='quota-'..edited},cb)
            row.detailActions={} -- The old reserve was cleared.
            local back=P.bind(editor,list,cb)
            assert(back.selected=='I4' and back.facet=='owned' and back.query=='智力提升2')
            P.action(back,{id='editQuota'},back.selected); assert(edited=='I4')
        """)

    def test_window_geometry_is_stable_across_views_and_scales_with_viewport_dpi(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            local settings=P.bind(nil,ui.workspace(ui.settings({
                maxPlus=0,maxPointGap=50,protectFavorite=true,protectTeam=true})),function() end)
            local sw,sh=P.size(settings)
            local pw,ph=P.size({model={screen='preview',rows={{id='a'}}}})
            assert(sw==pw and sh==ph)
            for _,v in ipairs({{1280,720,.75},{1920,1080,1},{3840,2160,2},{3440,1440,1.33}}) do
                local w,h=P.slotSize(sw,sh,v[1],v[2],v[3])
                local fx,fy=w*v[3]/v[1],h*v[3]/v[2]
                assert(fx>.35 and fx<.8 and fy>.50 and fy<.8)
                local otherW,otherH=P.slotSize(sw,sh,v[1],v[2],v[3]*1.4)
                assert(math.abs(otherW*1.4-w)<1e-5 and math.abs(otherH*1.4-h)<1e-5)
                for _,state in ipairs({settings,{model={screen='status'}},{model={screen='wanted'}},
                    {model={},confirm={action={}}},{model={},confirm={action={skillChanges={decreases={},increases={}}},skill='HP'}}}) do
                    local r=P.window(state,nil,table.unpack(v))
                    assert(r.width==sw and r.height==sh and math.abs(w-r.width*r.unit)<.001)
                    assert(r.x==0 and r.y<0 and r.y-r.height/2>=-r.maxH/2)
                    local pinned=P.window(state,{width=860,height=480,x=20,y=-18},table.unpack(v))
                    assert(pinned.width==860 and pinned.height==480 and pinned.x==20 and pinned.y==-18)
                end
            end
            local smallW,smallH=P.slotSize(pw,ph,640,360,1)
            assert(smallW<640 and smallH<360)
            assert(P.buttonWidth('返回')<P.buttonWidth('保存并重算'))
            assert(P.buttonWidth('保存并重算')<sw/3)
        """)

    def test_each_window_edge_preserves_the_opposite_edge_and_stays_on_screen(self):
        self.vm.execute("""
            local state=P.bind(nil,{screen='preview',rows={{id='1'}},pageSize=4},function() end)
            for _,screen in ipairs({{1280,720,.75},{1920,1080,1},{3840,2160,2},{640,360,1},{3440,1440,1.33}}) do
                local r=P.window(state,nil,table.unpack(screen))
                for x=-1,1 do for y=-1,1 do
                    if x~=0 or y~=0 then
                        for _,distance in ipairs({-5000,-30,60,5000}) do
                            local d=P.dragWindow(r,x*distance,y*distance,x,y)
                            assert(math.abs((d.x-x*d.width/2)-(r.x-x*r.width/2))<.001)
                            assert(math.abs((d.y-y*d.height/2)-(r.y-y*r.height/2))<.001)
                            assert(d.width>=r.minW-.001 and d.height>=r.minH-.001)
                            assert(math.abs(d.x)+d.width/2<=r.maxW/2+.001)
                            assert(math.abs(d.y)+d.height/2<=r.maxH/2+.001)
                        end
                    end
                end end
            end
            local larger=P.window(state,{width=1390,height=800,x=120,y=40},1920,1080,1)
            local small=P.window(state,larger,640,360,1)
            assert(math.abs(small.x)+small.width/2<=small.maxW/2+.001)
            assert(math.abs(small.y)+small.height/2<=small.maxH/2+.001)
            local rows={}
            for i=1,55 do rows[i]={id=tostring(i),label=tostring(i)} end
            local page=P.bind(nil,{screen='preview',rows=rows,pageSize=4,selectedId='23'},function() end)
            for _,h in ipairs({522,682,482,522}) do
                P.fitRows(page,h)
                local selected=false
                for _,row in ipairs(P.page(page)) do selected=selected or row.id=='23' end
                assert(selected and page.selected=='23')
            end
        """)

    def test_rebinding_same_list_keeps_measurement_only_while_geometry_matches(self):
        self.vm.execute("""
            local plan={}
            local function rebind(old,summary,notice)
                return P.bind(old,{screen='preview',fitPairs=true,roomyPairs=true,planKey=plan,
                    facets={{id='all'}},filters={{},{},{}},description=summary,previewNotice=notice,rows={}},function() end)
            end
            local state=rebind(nil,'a')
            state.measuredList={width=1050,height=670,count=6}
            local next=rebind(state,'b')
            assert(next.measuredList==state.measuredList)
            assert(not rebind(next,'b',true).measuredList)
            next.pairOptions=true
            local open=rebind(next,'b')
            assert(open.pairOptions and open.measuredList==next.measuredList)
            -- A long translated paragraph now scrolls inside the same slot.
            assert(rebind(open,string.rep('long ',90)).measuredList==open.measuredList)
            assert(not rebind(open,'').measuredList)
            assert(P.pairSummaryHeight(open.model,true,560)==42)
            assert(not P.pairSummaryHeight(open.model,false,560))
            open.model.previewNotice=true
            assert(P.pairSummaryHeight(open.model,false,660)==58)
            open.model.routeNotice={}
            assert(not P.pairSummaryHeight(open.model,false,660))
            assert(P.pairSummaryHeight(open.model,true,660)==58)
            P.fitRows(open,670,920)
            assert(not open.measuredList)
            local m={screen='builds',key='buildSkills',queryable=true,buildSkills=true,rows={}}
            local skills=P.bind(nil,m,function() end)
            skills.measuredList={width=920,height=620,count=8}
            assert(P.bind(skills,m,function() end).measuredList==skills.measuredList)
        """)

    def test_pair_filters_fit_the_left_card_in_all_languages(self):
        self.vm.execute("""
            local locale=require('synth_locale')
            local tr=locale.t
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local all=tr('全选','Select all')
                local facets={{label=tr('全部','All')},{label=tr('毕业制作','Monster builds')},
                    {label=tr('怪物路线','Monster routes')},{label=tr('路线材料','Ingredient')},
                    {label=tr('新图鉴','New entry')},{label=tr('进化','Evolution')}}
                for count=6,5,-1 do
                    if count==5 then table.remove(facets,2) end
                    for width=900,1800 do
                        local plan=P.pairFilterLayout(width,all,facets)
                        local list=width-32-14-12-math.floor(383+(width-920)*.5)
                        local used=plan.selectWidth+1+plan.menuWidth+1
                        assert(#plan.weights==count)
                        for i,w in ipairs(plan.weights) do
                            if i==plan.wrapBefore then used=0 end
                            used=used+w
                            assert(used<=list,code..' '..width..' '..count..' '..i)
                            used=used+plan.gap
                        end
                        if width==1800 then assert(not plan.wrapBefore,code) end
                    end
                end
            end
        """)

    def test_preview_measures_local_list_space_and_preserves_selection(self):
        self.vm.execute("""
            local rows={}
            for i=1,83 do rows[i]={id=i} end
            local s=P.bind(nil,{screen='preview',rows=rows,fitPairs=true,selectedId=35},function() end)
            P.fitRows(s,560,920)
            assert(s.pageCapacity==9 and s.selected==35)
            assert(not P.measurePairs(s,560,920,0,true))
            assert(P.measurePairs(s,560,920,326,true))
            assert(#P.page(s)==8 and s.selected==35 and s.page==5)
            assert(not P.measurePairs(s,560,920,240,true))
            P.fitRows(s,800,920)
            assert(P.measurePairs(s,800,920,562,true))
            assert(#P.page(s)==14 and s.selected==35 and s.page==3)
            P.fitRows(s,800,760)
            assert(P.measurePairs(s,800,760,504,true) and s.pageCapacity==12)
            s.confirm={}
            P.fitRows(s,460,760)
            assert(s.pageCapacity==12 and s.selected==35)
            s.confirm=nil
            P.fitRows(s,440,760); assert(s.pageCapacity==6)
            assert(P.measurePairs(s,440,760,109,true) and s.pageCapacity==2)
            for n=1,83 do
                P.page(s,n)
                local found=false
                for _,item in ipairs(P.page(s)) do if item.id==n then found=true end end
                assert(found)
            end
        """)

    def test_window_preferences_survive_restart_and_partial_write(self):
        with TemporaryDirectory() as directory:
            self.vm.globals().geometry_path = Path(directory, 'window').as_posix()
            self.vm.execute("""
                local geometry=require('window_geometry')
                local first=geometry.open(geometry_path)
                assert(first.rect==nil)
                assert(first:save({width=1130.5,height=670.25,x=64.75,y=-12.25}))
                local second=geometry.open(geometry_path)
                assert(second.rect.width==1130.5 and second.rect.y==-12.25)
                assert(second:save({width=1280,height=720,x=0,y=0}))
                assert(geometry.open(geometry_path).rect.width==1280)
                local f=assert(io.open(geometry_path..'.0','wb')); f:write('2 123'); f:close()
                local restored=geometry.open(geometry_path)
                assert(restored.rect.width==1130.5 and restored.rect.height==670.25)
                assert(restored:save({width=950,height=700,x=0,y=0}))
                assert(geometry.open(geometry_path).rect.width==950)
            """)

    def test_latched_stepper_repeats_once_and_discards_stale_clicks(self):
        self.vm.execute("""
            local P=require('mouse_panel')
            local function yes(fn) return fn()==true end
            local hit={hover=true,pressed=true,checked=false}
            function hit:IsHovered() return self.hover end
            function hit:IsPressed() return self.pressed end
            function hit:IsChecked() return self.checked end
            function hit:SetIsChecked(v) self.checked=v end
            local clicks,states=0,{}
            local b={latch=hit,enabled=true,repeatable=true,
                onClick=function() clicks=clicks+1 end,
                mouseLook=function(look) states[#states+1]=look end}
            local group={buttons={b}}
            local function tick(t)
                local fn=P.release(group,yes,t)
                if fn then fn() end
            end
            tick(0); tick(.39); tick(.40); tick(.52)
            assert(clicks==2 and #states==1 and states[1]=='pressed')
            hit.pressed,hit.checked=false,true; tick(.54); tick(.56)
            assert(clicks==2 and not hit.checked and states[2]=='hovered')
            hit.hover=false; hit.checked=true; tick(.6); tick(.7)
            assert(clicks==3 and states[3]=='normal','completed click lost after pointer moved')
            b.enabled=false; hit.checked=true; tick(.8)
            b.enabled=true; tick(.9)
            assert(clicks==3 and not hit.checked)
            hit.pressed=true
            local replacement={buttons=group.buttons}
            P.transferPress(group,replacement,yes)
            group=replacement
            assert(group.waitForRelease)
            tick(1); hit.pressed,hit.checked=false,true; tick(1.1); tick(1.2)
            assert(not group.waitForRelease and clicks==3 and not hit.checked)
            hit.checked=true; tick(1.3); tick(1.4)
            assert(clicks==4)
            function hit:SetIsChecked() end
            hit.checked=true; tick(1.5); tick(1.6)
            assert(clicks==4,'a failed reset replayed an action')
        """)

    def test_completed_click_with_a_stale_pressed_frame_does_not_eat_the_next_page_click(self):
        self.vm.execute("""
            local function yes(f) return f()==true end
            local function page()
                local h={checked=true,pressed=true}
                function h:IsHovered() return true end
                function h:IsPressed() return self.pressed end
                function h:IsChecked() return self.checked end
                function h:SetIsChecked(v) self.checked=v end
                return {buttons={{latch=h,enabled=true,onClick=function() end}}},h
            end
            local first=page()
            local nextPage,h=page()
            assert(P.release(first,yes,1))
            P.transferPress(first,nextPage,yes)
            h.pressed=false
            assert(not nextPage.waitForRelease and P.release(nextPage,yes,1.02))
            assert(not P.release(nextPage,yes,1.03))
            local held=page()
            assert(P.release(held,yes,2,nil,1))
            P.transferPress(held,nextPage,yes)
            assert(nextPage.waitForRelease,'physical press crossed widget replacement')
        """)

    def test_physical_release_unblocks_other_controls_without_replaying_a_stuck_confirm(self):
        self.vm.execute("""
            local function yes(f) return f()==true end
            local function button()
                local h={pressed=false,checked=false}
                function h:IsHovered() return true end
                function h:IsPressed() return self.pressed end
                function h:IsChecked() return self.checked end
                function h:SetIsChecked(v) self.checked=v end
                return {latch=h,enabled=true,onClick=function() end}
            end
            local confirm,tab=button(),button()
            local g={buttons={confirm,tab},waitForRelease=true}
            confirm.latch.pressed=true
            assert(not P.release(g,yes,1,nil,1) and g.waitForRelease)
            assert(not P.release(g,yes,2) and g.waitForRelease)
            assert(not P.release(g,yes,3,nil,0) and g.waitForRelease)
            assert(not P.release(g,yes,3.1,nil,0) and not g.waitForRelease)
            assert(not P.hasPress(g,yes))
            tab.latch.checked=true
            assert(P.release(g,yes,4,nil,0)==tab.onClick)
            confirm.latch.pressed,confirm.latch.checked=false,true
            assert(not P.release(g,yes,5,nil,0) and not confirm.latch.checked)
            assert(not P.release(g,yes,6,nil,0))
            confirm.latch.checked=true
            assert(P.release(g,yes,7,nil,0)==confirm.onClick)
        """)

    def test_pointer_repair_requires_a_full_foreground_gesture_and_never_confirms(self):
        self.vm.execute("""
            local function yes(f) return f()==true end
            local function button(safe)
                local h={hover=true,checked=false}
                function h:IsHovered() return self.hover end
                function h:IsPressed() return false end
                function h:IsChecked() return self.checked end
                function h:SetIsChecked(v) self.checked=v end
                return {latch=h,enabled=true,pointerSafe=safe,onClick=function() end}
            end
            local b,c=button(true),button(false)
            local g={buttons={b,c}}
            local t=1
            local function tick(physical)
                t=t+.016
                return P.release(g,yes,t,nil,physical)
            end
            assert(not tick(1) and not tick(0) and not tick(0)) -- opened while down
            assert(not tick(1) and not tick(1) and not tick(0))
            assert(tick(0)==b.onClick)
            b.latch.checked=true
            assert(not tick(0) and not b.latch.checked,'late duplicate')
            assert(not tick(1) and not tick(0))
            b.latch.checked=true
            assert(tick(0)==b.onClick and not tick(0),'Slate and fallback both fired')
            assert(not tick(1) and not tick(-1) and not tick(0) and not tick(0))
            assert(not tick(1))
            b.latch.hover=false
            assert(not tick(1) and not tick(0) and not tick(0))
            assert(not tick(1) and not tick(0) and not tick(0),'confirmation inferred')
            b.latch.hover=true
            assert(not tick(1))
            P.cancelPointer(g)
            assert(not tick(0) and not tick(0),'drag / controller handoff')
            assert(not tick(1) and not tick(0))
            b.enabled=false
            assert(not tick(0))
            b.enabled=true
            assert(not tick(0))
            assert(not tick(1) and not tick(0))
            local replacement={buttons={b,c}}
            P.transferPress(g,replacement,yes)
            g=replacement
            assert(not tick(0) and not tick(0),'release crossed pages')
            c.latch.checked=true
            assert(not tick(-1) and not c.latch.checked and not tick(0),'confirmed outside the game')
            assert(not tick(1) and not tick(0))
            function b.latch:IsPressed() return true end
            assert(not tick(0) and not tick(0))
            function b.latch:IsPressed() return false end
            assert(tick(0)==b.onClick and not tick(0),'lost late button release')
            g.waitForRelease=true
            c.latch.checked=true
            assert(not tick(-1) and not g.waitForRelease and not c.latch.checked,
                'a parked cursor blocked controller use after Hub handoff')
        """)

    def _run_widget_case(self, scenario):
        hub = os.environ.get("DQM4_HUB_SCRIPTS")
        shipped = Path(hub, "mh/ui.lua") if hub else None
        if not shipped or not shipped.is_file():
            self.skipTest("installed Mod Hub UI fixture unavailable")
        self.vm.globals().hub_widget_source = shipped.read_text(encoding="utf-8-sig")
        self.vm.execute("""
            local props={}
            for _,name in ipairs({'SetBackgroundColor','SetBrushColor','SetPadding','SetSize','SetAnchors',
                'SetAlignment','SetPosition','SetOffsets','SetAutoSize','SetStretch','SetWidthOverride',
                'SetHeightOverride','SetMaxDesiredHeight','SetMaxDesiredWidth','SetVerticalAlignment','SetAutoWrapText','SetColorAndOpacity',
                'SetFont','SetJustification','SetHintText','SetIsEnabled','SetVisibility'}) do
                props[name]=function() end
            end
            local current
            local function w(kind)
                return setmetatable({kind=kind,children={},Font={TypefaceFontName='Bold'},alive=true},
                    {__index=props})
            end
            function props:IsValid() return self.alive end
            function props:GetAddress() return self end
            function props:IsInViewport() return current==self and not self.detached end
            function props:IsVisible() return self.visibility~=1 and self.visibility~=2 end
            function props:SetContent(child)
                assert(child.kind,'UMG widget expected')
                self.children={child}; child.Slot=w('slot'); child.parent=self; return child.Slot
            end
            function props:AddChild(child)
                assert(child.kind,'UMG widget expected')
                self.children[#self.children+1]=child; child.Slot=w('slot'); child.parent=self; return child.Slot
            end
            props.AddChildToVerticalBox=props.AddChild
            props.AddChildToHorizontalBox=props.AddChild
            props.AddChildToCanvas=props.AddChild
            function props:AddToViewport() current=self end
            function props:SetVisibility(value) self.visibility=value end
            function props:SetStretch(value) self.stretch=value end
            function props:SetAnchors(value) self.anchors=value end
            function props:SetAlignment(value) self.alignment=value end
            function props:SetPosition(value) self.position=value end
            function props:SetSize(value) self.size=value end
            function props:SetVerticalAlignment(value) self.verticalAlignment=value end
            function props:SetWidthOverride(value) self.width=value end
            function props:SetHeightOverride(value) self.height=value end
            function props:SetClipping(value) self.clip=value end
            function props:SetAutoWrapText(value) self.wrap=value end
            function props:SetBackgroundColor(value) self.bg=value end
            function props:SetBrushColor(value) self.brushColor=value end
            function props:SetBrush(value) self.Background=value end
            function props:GetScrollOffset() return self.scrollOffset or 0 end
            function props:SetScrollOffset(value) self.scrollOffset=value end
            function props:ScrollWidgetIntoView(widget,animate,destination)
                self.lastFocus,self.destination=widget,destination
            end
            function props:SetToolTip(value) self.tooltip=value end
            function props:SetStyle(value) self.WidgetStyle=value end
            function props:SetColorAndOpacity(value) self.fg=value.SpecifiedColor end
            local vw,vh,dpi=1920,1080,1.0
            function props:GetViewportSize() return {X=vw,Y=vh} end
            function props:GetViewportScale() return dpi end
            function props:RemoveFromParent() self.alive=false; if current==self then current=nil end end
            function props:Create() local v=w('user'); v.WidgetTree=w('tree'); return v end
            function props:SetText(t) self.text=t end
            function props:GetText() return self.text end
            function props:GetValue() return self.value or 0 end
            function props:SetValue(n)
                self.requested=n; self.writes=(self.writes or 0)+1
                if not self.defer then self.value=n end
            end
            function props:SetIsChecked(on) self.checked=on end
            function props:IsChecked() return self.checked==true end
            function props:HasKeyboardFocus() return self.focus==true end
            local nativePage,nativeGrid,nativeParent=w('user'),w('grid'),w('favorite-button')
            nativePage.WidgetTree={RootWidget=nativeGrid}
            nativeGrid:AddChild(nativeParent)
            local inputMode,focus,unflushed='both',nativeParent,{}
            local paused,modeWrites,pauseChanges,standalone=false,0,0,true
            local level,background,root=w('mating-level'),nativePage,w('room')
            level.tickEnabled=true
            local ready=true
            package.loaded.room_view={inputTargets=function() return level,background,root end}
            package.loaded.mating_controller={current=function()
                return {screen='parents_and_child',ready=ready}
            end}
            function props:IsStandalone(context) return standalone end
            function props:IsGamePaused(pc) return paused end
            function props:SetGamePaused(pc,value) paused=value; pauseChanges=pauseChanges+1; return true end
            function props:IsActorTickEnabled() return self.tickEnabled end
            function props:SetActorTickEnabled(on) self.tickEnabled=on end
            function props:GetIsEnabled() return self.enabled~=false end
            function props:SetIsEnabled(on) self.enabled=on end
            function props:GetAllWidgetsOfClass(pc,out)
                out[1]={get=function() return nativePage end}
                if current then out[2]={get=function() return current end} end
            end
            function props:GetChildrenCount() return #self.children end
            function props:GetChildAt(i) return self.children[i+1] end
            function props:HasUserFocus() return focus==self end
            function props:HasUserFocusedDescendants()
                local node=focus
                while node do
                    if node==self or (self.WidgetTree and node==self.WidgetTree.RootWidget) then return true end
                    node=node.parent
                end
                return false
            end
            local function setRoute(mode,pc,w,flush)
                assert(pc and pc:IsValid())
                modeWrites=modeWrites+1
                inputMode,focus=mode,w
                if flush then unflushed={} end
            end
            function props:SetInputMode_UIOnlyEx(pc,w,lock,flush) setRoute('ui',pc,w,flush) end
            function props:SetInputMode_GameOnly(pc,flush) setRoute('game',pc,nil,flush) end
            function props:SetInputMode_GameAndUIEx(pc,w,lock,hide,flush) setRoute('both',pc,w,flush) end
            function props:FlushInput() unflushed={} end
            props.FlushPressedKeys=props.FlushInput
            props.FlushPlayerInput=props.FlushInput
            function props:SetIsFocusable(on) self.bIsFocusable=on end
            function props:SetUserFocus(pc) focus=self end
            function props:SetKeyboardFocus() focus=self end
            function props:SetAllNavigationRules(rule) self.navigationRule=rule end
            function props:IsPressed() return self.pressed==true end
            function props:IsHovered() return self.hover==true end
            function FText(x) return x end
            function FName(x) return x end
            function StaticFindObject(path) return w(path:match('%.(.*)$')) end
            function StaticConstructObject(cls)
                local o=w(cls.kind)
                local function brush() return {OutlineSettings={}} end
                if cls.kind=='Border' then o.Background=brush() end
                if cls.kind=='Button' then o.WidgetStyle={Normal=brush(),Hovered=brush(),Pressed=brush(),Disabled=brush()} end
                if cls.kind=='EditableTextBox' then
                    o.WidgetStyle={TextStyle={Font={}},BackgroundImageNormal={},BackgroundImageHovered={},BackgroundImageFocused={}}
                end
                return o
            end
            package.loaded['mh.ui']=assert(load(hub_widget_source,'@mh/ui.lua'))()
            local V=require('search_view')
            local pc=w('pc'); pc.bShowMouseCursor=false
            local world=w('World')
            function pc:GetWorld() return world end
            local model={screen='preview',title='配对预览',description='审阅亲本',queryable=true,
                tabs={{id='home',label='配对预览',active=true,disabled=true},{id='settings',label='亲本设置',discardEdits=true}},
                metrics={{label='可用亲本',value='4 只'},{label='已勾选',value='2 对'}},
                filters={{id='filter_all',label='全部方案',active=true},{id='filter_upgrades',label='本代进化'}},
                fields={{id='copies',label='份数',type='number',min=0,max=99,value=1}},
                rows={{id='pairA',label='第一对',detail='甲 × 乙',actions={{id='toggle',label='排除'}}},
                      {id='pairB',label='第二对',displayLabel='第二对 · S',detail='丙 × 丁',heading='史莱姆骑士',
                        sections={{label='亲本一',text='丙'},{label='继承',text='超恢复SP',role='ok'}}}},
                actions={{id='sampleConfirm',label='确认操作',confirmText='消费两只',destructive=true}}}
            local events={}
            local function cb(a,id,values,reviewRows)
                events[#events+1]={a,id,values,reviewRows}
                if a=='close' then V.close() end
            end
            local function find(root,kind,label)
                if root.kind==kind and (not label or root.text==label or
                    (root.children[1] and root.children[1].text==label) or
                    (kind=='Button' and find(root,'TextBlock',label))) then return root end
                for _,node in ipairs(root.children) do
                    local match=find(node,kind,label); if match then return match end
                end
            end
            local function pick(kind,label) return find(current.WidgetTree.RootWidget,kind,label) end
            local function pageRow(label)
                local row=assert(pick('Button',label),label)
                local parent=row.parent
                while parent do
                    assert(parent.kind~='ScrollBox','paged list also scrolls: '..label)
                    parent=parent.parent
                end
                return row
            end
            local function click(label,dragOut)
                local b=assert(pick('Button',label),label)
                b.hover,b.pressed=true,true; V.tick()
                b.hover,b.pressed=not dragOut,false; V.tick()
            end
        """ + scenario)

    def test_catalog_layout_contract(self):
        scenario = Path(__file__).parent / "fixtures" / "synthesis_layout.lua"
        self._run_widget_case(scenario.read_text(encoding="utf-8"))

    def test_stable_workspace_layouts(self):
        scenario = Path(__file__).parent / "fixtures" / "workspace_layout.lua"
        self._run_widget_case(scenario.read_text(encoding="utf-8"))

    def test_native_widget_buttons_fields_and_cancel_then_confirm(self):
        self._run_widget_case("""
            -- The background already contains an intentional parent and a favorite.
            local ranch={parent='manual',favorite=true,cursor=1}
            local function rawNativeInput(key)
                if key=='mouse' then
                    local root=current and current.WidgetTree.RootWidget
                    local shield=root and root.children[1]
                    local a=shield and shield.Slot and shield.Slot.anchors
                    if current and (current.visibility==0 or current.visibility==4)
                        and a and a.Minimum.X==0 and a.Maximum.X==1 and a.Minimum.Y==0 and a.Maximum.Y==1
                        and shield.kind=='Button' then return end
                elseif key=='favorite' then
                    if paused or (level and not level.tickEnabled) or inputMode=='ui' then return end
                elseif current and current:HasUserFocusedDescendants() and focus.alive then
                    local rule=current and current.navigationRule or focus.navigationRule
                    if key~='gamepad' or rule==2 or rule==3 then return end -- Wrap or Stop at boundary.
                end
                if key=='mouse' or key=='enter' then ranch.parent='other'
                elseif key=='favorite' then ranch.favorite=not ranch.favorite
                elseif key=='gamepad' then ranch.cursor=ranch.cursor+1 end
            end
            local function assertBackgroundBlocked()
                for _,k in ipairs({'mouse','enter','favorite','gamepad'}) do
                    rawNativeInput(k)
                    assert(ranch.parent=='manual' and ranch.favorite and ranch.cursor==1,
                        k..' modified a native parent, favorite or cursor behind the assistant')
                end
            end
            local function assertBackgroundRestored()
                assert(not paused,'assistant left the game paused')
                assert(inputMode=='both','assistant left the native menu in the wrong input mode')
                assert(focus==nativeParent,'original selection page lost the focused widget')
                assert(not next(unflushed),'a held key reached the background during handoff')
                for _,k in ipairs({'mouse','favorite','gamepad'}) do rawNativeInput(k) end
                assert(ranch.parent=='other' and not ranch.favorite and ranch.cursor==2,'original controls were not restored')
                ranch.parent,ranch.favorite,ranch.cursor='manual',true,1
            end
            local makeWidget=StaticConstructObject
            StaticConstructObject=function(cls,...)
                if cls.kind=='VerticalBox' then error('first panel build interrupted') end
                return makeWidget(cls,...)
            end
            assert(not V.panel(pc,model,cb))
            assert(not V.isPanelOpen() and not pc.bShowMouseCursor)
            assertBackgroundRestored()
            StaticConstructObject=makeWidget
            ready=false
            assert(not V.panel(pc,model,cb) and level.tickEnabled and background:GetIsEnabled())
            assertBackgroundRestored()
            ready=true
            local setFocus=props.SetUserFocus
            function props:SetUserFocus(pc)
                setFocus(self,pc)
                if self~=nativeParent then error('new focused control disappeared') end
            end
            assert(not V.panel(pc,model,cb))
            assert(not V.isPanelOpen() and not pc.bShowMouseCursor)
            assertBackgroundRestored()
            props.SetUserFocus=setFocus
            paused=true
            local priorPauseChanges=pauseChanges
            assert(V.panel(pc,model,cb))
            assertBackgroundBlocked(); V.close()
            assert(paused and focus==nativeParent,'assistant released a pre-existing pause or lost focus')
            assert(pauseChanges==priorPauseChanges,'assistant took ownership of a pre-existing pause')
            paused=false
            level,background=w('mating-level'),nativePage
            level.tickEnabled=true
            assert(V.panel(pc,model,cb))
            assert(not paused and not level.tickEnabled and not background:GetIsEnabled())
            assertBackgroundBlocked()
            local hubFocus=w('hub')
            local routed=modeWrites
            V.tick(); V.tick()
            assert(routed>0 and modeWrites==routed and inputMode=='both','cursor routed on every frame')
            focus=hubFocus
            assert(V.modalLostFocus() and V.coverForHub(true))
            assert(not current:IsVisible() and not V.padOwner() and not V.canConfirm(pc))
            assert(not level.tickEnabled and not background:GetIsEnabled() and focus==hubFocus)
            pc.bShowMouseCursor=false
            inputMode='game'
            assert(V.coverForHub(false) and current:IsVisible() and pc.bShowMouseCursor)
            assert(inputMode=='both' and modeWrites==routed+1,'first click would recapture the viewport')
            assert(not V.modalLostFocus() and not V.padOwner())
            V.tick()
            assert(V.padOwner() and V.canConfirm(pc))
            V.close()
            assert(level.tickEnabled and background:GetIsEnabled())
            assertBackgroundRestored()
            assert(V.panel(pc,model,cb))
            local rejectOnce=true
            function level:SetActorTickEnabled(on)
                if on and rejectOnce then rejectOnce=false; return end
                self.tickEnabled=on
            end
            V.close()
            assert(level.tickEnabled or V.hasModal(),'room release failure lost the pending restore')
            V.tick()
            assert(level.tickEnabled and not V.hasModal())
            assertBackgroundRestored()
            level.tickEnabled,background.enabled=false,false
            assert(V.panel(pc,model,cb)); V.close()
            assert(not level.tickEnabled and not background:GetIsEnabled(),'assistant enabled a previously disabled room')
            level,background=nil,nil
            nativePage.enabled=true
            standalone=false; background=nativePage
            assert(not V.panel(pc,model,cb),'ambiguous online selection page was allowed to take input')
            assert(not paused and not V.isPanelOpen() and nativePage:GetIsEnabled())
            assertBackgroundRestored()
            background=nil
            local beforeOnline=pauseChanges
            assert(not V.panel(pc,model,cb) and not paused)
            V.close(); assert(pauseChanges==beforeOnline)
            assertBackgroundRestored()
            standalone=true
            local atExit=pauseChanges
            assert(not V.panel(pc,model,cb) and pauseChanges==atExit)
            V.show(pc,{'Batch complete'},nil,true)
            assert(not V.hasModal() and not paused and focus==nativeParent and pauseChanges==atExit)
            V.close(true)
            function root:GetAddress() return 518 end
            background=nativePage
            assert(not V.panel(pc,model,cb) and not paused,'no explicit F6 request')
            V.beginParentSession(root)
            ready=false
            assert(not V.panel(pc,model,cb) and not paused,'parent fade was frozen')
            ready=true
            assert(V.panel(pc,model,cb) and paused and not nativePage:GetIsEnabled())
            assertBackgroundBlocked()
            assert(not V.panel(pc,{screen='status',title='Result',actions={}},cb))
            assert(not paused and nativePage:GetIsEnabled(),'root-only fallback leaked into a report')
            V.close(true)
            assert(not V.panel(pc,model,cb) and not paused,'F8 left the root armed')
            level,background=w('mating-level'),nativePage
            level.tickEnabled=true
            V.show(pc,{'原有预览'})
            assert(V.canConfirm(pc))
            current.detached=true
            assert(not V.canConfirm(pc) and V.tick()==false and not V.hasModal())
            assertBackgroundRestored()
            V.show(pc,{'原有预览'})
            local legacy=current
            assertBackgroundBlocked()
            local constructor=StaticConstructObject
            StaticConstructObject=function(cls,...)
                if cls.kind=='ScaleBox' then error('mock unavailable') end
                return constructor(cls,...)
            end
            assert(not V.panel(pc,model,cb) and legacy.alive and current==legacy)
            assertBackgroundBlocked()
            StaticConstructObject=constructor
            local ok,err=V.panel(pc,model,cb); assert(ok,err)
            assert(not legacy.alive and pc.bShowMouseCursor and V.isPanelOpen())
            assertBackgroundBlocked()
            local function checkFonts(node)
                if node.kind=='TextBlock' or node.kind=='EditableTextBox' then
                    local font=node.kind=='TextBlock' and node.Font or node.WidgetStyle.TextStyle.Font
                    assert(font.FontObject.kind=='Roboto')
                    assert(font.TypefaceFontName=='Regular' or
                        (node.kind=='TextBlock' and font.TypefaceFontName=='Bold'))
                    assert(font.Size>0)
                end
                for _,child in ipairs(node.children) do checkFonts(child) end
            end
            checkFonts(current.WidgetTree.RootWidget)
            do
                local original=StaticConstructObject
                local composite=w('CJK')
                StaticConstructObject=function(cls,...)
                    local node=original(cls,...)
                    local font=cls.kind=='TextBlock' and node.Font or
                        (cls.kind=='EditableTextBox' and node.WidgetStyle.TextStyle.Font)
                    if font then font.FontObject=composite; font.TypefaceFontName='CJKFace' end
                    return node
                end
                assert(V.panel(pc,model,cb))
                local title=pick('TextBlock',model.title).Font
                local field=pick('EditableTextBox').WidgetStyle.TextStyle.Font
                for _,font in ipairs({title,field}) do
                    assert(font.FontObject==composite and font.TypefaceFontName=='CJKFace' and font.Size>0)
                end
                StaticConstructObject=original
                assert(V.panel(pc,model,cb))
            end
            local fit=pick('ScaleBox')
            local shell=current
            local shield=shell.WidgetTree.RootWidget.children[1]
            local firstPage=fit.children[1]
            StaticConstructObject=function(cls,...)
                if cls.kind=='VerticalBox' then error('mock page build failure') end
                return constructor(cls,...)
            end
            assert(not V.panel(pc,model,cb))
            assert(current==shell and shell.alive and fit.children[1]==firstPage and pc.bShowMouseCursor)
            assertBackgroundBlocked()
            StaticConstructObject=constructor
            focus=nativeParent -- Replacing an editable page can return Slate focus to the game.
            assert(V.panel(pc,model,cb) and current==shell)
            assertBackgroundBlocked()
            assert(fit.stretch==2 and fit.children[1].width==P.size())
            assert(fit.Slot.anchors.Minimum.X==.5 and fit.Slot.anchors.Maximum.X==.5)
            local initialWidth=fit.Slot.size.X
            vw,vh,dpi=3840,2160,2
            for _=1,42 do V.tick() end
            assert(math.abs(initialWidth-fit.Slot.size.X)<.01)
            assert(pick('TextBlock','可用亲本') and pick('TextBlock','4 只'))
            assert(pick('Button','配对预览').bg.G>pick('Button','亲本设置').bg.G)
            do
                -- Drive the native latch on a real view, then restore the
                -- older UButton-only fixture to exercise its fallback too.
                props.AddChildToOverlay=props.AddChild
                function props:SetHorizontalAlignment(n) self.align=n end
                function props:SetClickMethod(n) self.method=n end
                function props:SetRenderOpacity(n) self.opacity=n end
                assert(V.panel(pc,model,cb))
                local function target(label)
                    local face=assert(pick('Button',label),label)
                    local layer=face.parent.parent
                    assert(layer.kind=='Overlay' and #layer.children==2)
                    local hit=layer.children[2]
                    assert(hit.kind=='CheckBox' and hit.IsFocusable==false and hit.method==0)
                    assert(hit.opacity==.01 and hit.Slot.align==0 and face.IsFocusable==false)
                    return hit
                end
                local function tap(label)
                    local hit=target(label)
                    hit.checked=true -- A complete click between two Lua ticks.
                    V.tick(); V.tick()
                    assert(not hit.checked)
                end
                local measures=0
                function props:GetCachedGeometry() return {Y=174} end
                function props:GetLocalSize(geo) measures=measures+1; return geo end
                tap('配对预览'); assert(#events==0)
                local hit=target('本代进化')
                hit.pressed,hit.hover=true,false; V.tick() -- Slate hover is one frame late.
                assert(measures==0,'measurement detached a held control')
                hit.pressed,hit.hover,hit.checked=false,true,true; V.tick()
                assert(#events==1 and events[1][1]=='filter_upgrades' and measures==0)
                local released=target('本代进化')
                V.tick(); V.tick(); V.tick()
                assert(measures==0 and #events==1 and target('本代进化')==released,'idle tick rebuilt the filter')
                props.GetCachedGeometry,props.GetLocalSize=nil,nil
                tap('本代进化'); assert(#events==2 and events[2][1]=='filter_upgrades')
                tap('第二对 · S'); assert(#events==3 and events[3][2]=='pairB')
                tap('亲本设置'); assert(#events==4 and events[4][1]=='settings')
                V.startPad(); assert(V.panel(pc,model,cb) and V.padOwner().padActive)
                tap('确认操作'); assert(V.confirming() and not V.padOwner().padActive)
                local accept=target('确认并开始合成')
                accept.hover,accept.pressed=true,true; V.tick()
                accept.hover,accept.pressed=false,false; V.tick()
                accept.hover=true; V.tick() -- Move back after releasing elsewhere.
                assert(V.confirming() and #events==4)
                accept.checked=true
                assert(V.coverForHub(true) and V.coverForHub(false))
                V.tick(); V.tick()
                assert(V.confirming() and #events==4 and not accept.checked)
                tap('确认并开始合成')
                assert(#events==5 and events[5][1]=='sampleConfirm' and not V.confirming())
                assertBackgroundBlocked()
                local device=require('pad_input')
                local savedReader=device.pointer
                local physical=0
                device.pointer=function() return physical end
                assert(V.panel(pc,model,cb))
                local tab=target('亲本设置')
                tab.checked=true
                assert(V.coverForHub(true) and V.coverForHub(false))
                assert(not tab.checked and #events==5)
                tap('亲本设置')
                assert(#events==6 and events[6][1]=='settings','Hub swallowed first click')
                tab=target('亲本设置')
                tab.hover=true
                physical=1; V.tick()
                physical=0; V.tick(); V.tick()
                assert(#events==7 and events[7][1]=='settings','missing tab recovery')
                tab.hover=false
                tap('确认操作')
                local final=target('确认并开始合成')
                final.hover=true
                physical=1; V.tick()
                physical=0; V.tick(); V.tick()
                assert(#events==7 and V.confirming(),'native confirmation bypassed')
                final.checked=true; physical=-1; V.tick()
                physical=0; V.tick()
                assert(#events==7 and V.confirming() and not final.checked)
                assert(V.backFromConfirmation())
                do
                    -- Type before Slate has measured the new list, keep typing while
                    -- the viewport changes, then click Search to commit the draft.
                    local rows={}
                    for i=1,27 do rows[i]={id=i,label=('Tree %02d'):format(i)} end
                    local changed={}
                    local treePage={screen='goals',queryable=true,skillCostFilter=true,rows=rows}
                    local oldW,oldH,oldDpi=vw,vh,dpi
                    -- A previously enlarged workshop fits at 4K but must
                    -- re-wrap its buttons when the viewport becomes smaller.
                    local window=P.window
                    P.window=function(state,preferred,...)
                        if state.model==treePage then preferred={width=1500,height=650} end
                        return window(state,preferred,...)
                    end
                    function props:GetCachedGeometry() return {Y=83} end
                    function props:GetLocalSize(geo) return geo end
                    assert(V.panel(pc,treePage,function(a,id) changed[#changed+1]={a,id} end))
                    local entry=assert(pick('EditableTextBox',''))
                    entry:SetUserFocus(pc); entry:SetText('Tree 2')
                    for i=1,8 do V.tick() end
                    assert(V.typing() and pick('EditableTextBox','Tree 2')==entry,
                        'list measurement interrupted a draft search')
                    vw,vh,dpi=1280,720,1
                    for i=1,45 do V.tick() end
                    assert(V.typing() and pick('EditableTextBox','Tree 2')==entry,
                        'viewport reflow interrupted a draft search')
                    entry:SetText('Tree 27')
                    assert(V.navigate('down') and #changed==0)
                    assert(V.coverForHub(true) and V.coverForHub(false))
                    for i=1,8 do V.tick() end
                    local settled=assert(V.padOwner())
                    assert(settled.state.measuredList and settled.state.pageCapacity==2)
                    assert(not V.typing() and pick('EditableTextBox','Tree 27'),
                        'measuring after the Hub closed discarded the draft')
                    tap('搜索')
                    assert(pageRow('Tree 27') and not pick('Button','Tree 26') and V.selectedId()==27)
                    tap('Tree 27')
                    assert(#changed==1 and changed[1][1]=='select' and changed[1][2]==27)
                    assert(V.padOwner().width<1500,'new viewport layout was never applied')
                    P.window=window
                    props.GetCachedGeometry,props.GetLocalSize=nil,nil
                    vw,vh,dpi=oldW,oldH,oldDpi
                end
                do
                    -- A real filter switch went from 319 talents to 237. Check
                    -- the first frame too, before the delayed measurement tick.
                    local page={screen='goals',key='stable-talents',rows={},queryable=true,skillCostFilter=true,
                        facets={{id='all',label='全部'},{id='owned',label='已持有'},{id='none',label='空列表'}}}
                    for i=1,319 do
                        page.rows[i]={id='skill'..i,label='技能 '..i,cap=i%2==0 and 200 or 100,
                            facets={owned=i<=237}}
                    end
                    local measured=0
                    function props:GetCachedGeometry() return {Y=474} end
                    function props:GetLocalSize(geo) measured=measured+1; return geo end
                    assert(V.panel(pc,page,function() error('filter dispatched a command') end))
                    local first=V.padOwner()
                    assert(first.state.pageCapacity==11,'talents were first displayed with an estimated height')
                    for i=1,8 do V.tick() end
                    assert(V.padOwner()==first,'skill list jumped after opening')
                    local function stable(n,pages)
                        local ui=assert(V.padOwner())
                        local _,total,count=P.page(ui.state)
                        assert(count==n and total==pages and ui.hasPager)
                        assert(ui.state.pageCapacity==11,'talent filter briefly changed row count')
                        for i=1,6 do V.tick() end
                        assert(V.padOwner()==ui and measured==1,'filter triggered a late list rebuild')
                    end
                    stable(319,29)
                    local style=pick('Button','已持有').WidgetStyle
                    for _,side in ipairs({'Left','Right','Top','Bottom'}) do
                        assert(style.NormalPadding[side]==style.PressedPadding[side],'pressed caption moved')
                    end
                    tap('已持有'); stable(237,22)
                    tap('200 SP 起'); stable(118,11)
                    tap('空列表'); stable(0,1)
                    tap('全部'); stable(159,15)
                    pick('EditableTextBox',''):SetText('技能 318'); tap('搜索'); stable(1,1)
                    tap('清空'); stable(319,29)
                    props.GetCachedGeometry,props.GetLocalSize=nil,nil
                end
                local function showScan(stage,n)
                    local ok,err=V.background(pc,"",{
                        heading=stage,clock="00:12",count=n.." / 73",fraction=n/73,
                        summary="12246 / 12246",cancel="F8 / L3"})
                    assert(ok,err)
                end
                showScan("匹配亲本",11)
                local strip=current
                assert(not V.padOwner() and not V.hasModal() and not V.isPanelOpen())
                assert(strip.visibility==3 and strip.WidgetTree.RootWidget.visibility==3)
                local progressSlot=strip.WidgetTree.RootWidget.children[1].Slot
                assert(progressSlot.anchors.Minimum.X==.5 and progressSlot.anchors.Maximum.X==.5)
                assert(progressSlot.alignment.X==.5 and progressSlot.position.X==0 and progressSlot.position.Y==12)
                physical=-1; assert(not V.canAutoOpen(pc))
                physical=1; assert(not V.canAutoOpen(pc))
                physical=0; assert(V.canAutoOpen(pc))
                assert(not pick("Button") and not pick("CheckBox") and not pc.bShowMouseCursor)
                assertBackgroundRestored()
                V.tick()
                showScan("核对技能继承",36)
                assert(current==strip and pick('TextBlock').text:find('36 / 73',1,true))
                assert(pick('TextBlock').text:find('核对技能继承',1,true))
                assert(V.background(pc,"",{heading="规划怪物路线",clock="00:36",
                    count="第 2 轮 · 累计检查 1580000 次",indeterminate=true,cancel="F8 / L3"}))
                assert(current==strip and pick('TextBlock').text:find('1580000',1,true))
                assert(not pick('TextBlock').text:find('36 / 73',1,true))
                showScan("核对技能点",1)
                assert(current==strip and pick('TextBlock').text:find('1 / 73',1,true))
                assert(V.background(pc,"F6 / L3"))
                V.tick()
                assert(current==strip and pick('TextBlock','F6 / L3') and #events==7)
                assertBackgroundRestored()
                V.close()
                -- The real renderer retains a previous ResourceObject even
                -- when a later brush changes DrawAs and the background tint.
                do
                    local skin=require('panel_skin')
                    local workshop=require('workshop_ui')
                    function props:ImportFileAsTexture2D(_,path) return w(path) end
                    skin.reset()
                    local ids={'onlyTwoSkills','protectFavorite','protectTeam'}
                    local function openRules()
                        local settings=workshop.settings({maxPlus=100,protectFavorite=true,protectTeam=true,
                            protectMaxPlus=true,onlyTwoSkills=true})
                        assert(V.panel(pc,workshop.workspace(settings),function() error('unexpected dispatch') end))
                        V.tick(); V.tick()
                        local owner=assert(V.padOwner())
                        assert(owner.nav.keys['field:minLevel'][1].w.WidgetStyle.Normal.ResourceObject,
                            'glass must be active in this test')
                        return owner
                    end
                    local function check(b,on)
                        assert(b.w.bg.G>b.w.bg.R and (b.w.bg.G>b.w.bg.B)==on)
                        assert(b.label.w.text==(on and '已开启' or '已关闭'))
                        assert(b.label.w.fg.R>.9 and b.label.w.fg.B>.9,b.padRow.key..' caption')
                        assert(b.label.w.parent.kind=='ScaleBox' and not b.textured)
                        for _,state in ipairs({'Normal','Hovered','Pressed','Disabled'}) do
                            local brush=b.w.WidgetStyle[state]
                            assert(brush.DrawAs==4 and not brush.ResourceObject and not brush.Margin,
                                state..' retained a texture on '..b.padRow.key)
                        end
                    end
                    for reopen=1,2 do
                        local owner=openRules()
                        for _,id in ipairs(ids) do
                            local b=owner.nav.keys['field:'..id][1]
                            check(b,true)
                            local hit=assert(b.latch)
                            for cycle=1,6 do
                                hit.hover=true; V.tick()
                                hit.pressed=true; V.tick()
                                hit.pressed=false; hit.checked=true; V.tick()
                                hit.hover=false; V.tick()
                                assert(owner.state.draft[id]==(cycle%2==0))
                                check(b,cycle%2==0)
                            end
                        end
                        V.close()
                    end
                    V.startPad()
                    local owner=openRules()
                    for _=1,3 do assert(V.handlePad('down')) end
                    for _,id in ipairs(ids) do
                        local b=owner.nav.focus
                        assert(b.padRow.key=='field:'..id,b.padRow.key)
                        assert(b.w.WidgetStyle.Normal.OutlineSettings.Width==2)
                        check(b,true)
                        assert(V.handlePad('accept') and not owner.state.draft[id])
                        check(b,false)
                        assert(V.handlePad('accept') and owner.state.draft[id])
                        if id==ids[#ids] then V.resetPad() else assert(V.handlePad('down')) end
                        check(b,true)
                        assert(b.w.WidgetStyle.Normal.OutlineSettings.Width<1)
                    end
                    V.close()
                    -- The final switch belongs to a differently colored section.
                    -- Its on/off state still uses exactly the same native brush.
                    local controls=require('wanted_view').controls
                    for _,on in ipairs({true,false}) do
                        local model=controls({monsterConsent=true,wantedEnabled=on,wantedIgnoreLimits=on,buildMaxPlus=on})
                        assert(V.panel(pc,workshop.workspace(model),function() error('unexpected dispatch') end))
                        local fields=V.padOwner().nav.keys
                        for _,id in ipairs({'wantedEnabled','wantedIgnoreLimits','buildMaxPlus'}) do
                            local b=fields['field:'..id][1]
                            check(b,on)
                            assert(b.enabled==(id~='wantedIgnoreLimits' or on),id)
                        end
                        V.close()
                    end
                    props.ImportFileAsTexture2D=nil
                    skin.reset()
                end
                device.pointer=savedReader
                props.AddChildToOverlay,props.SetHorizontalAlignment,props.SetClickMethod=nil,nil,nil
                props.SetRenderOpacity=nil
                events={}
                assert(V.panel(pc,model,cb))
                assert(current~=shell and not shell.alive)
                shell,fit=current,pick('ScaleBox')
                firstPage,shield=fit.children[1],shell.WidgetTree.RootWidget.children[1]
            end
            click('配对预览'); assert(#events==0)
            click('本代进化'); assert(events[1][1]=='filter_upgrades'); events={}
            click('第二对 · S',true); assert(#events==0)
            click('第二对 · S'); assert(#events==1 and events[1][2]=='pairB')
            assert(current==shell and pick('ScaleBox')==fit and fit.children[1]==firstPage)
            assert(shell.WidgetTree.RootWidget.children[1]==shield and pc.bShowMouseCursor)
            assert(pick('TextBlock','史莱姆骑士') and pick('TextBlock','超恢复SP') and not pick('TextBlock','丙 × 丁'))
            local edit=assert(pick('EditableTextBox','1')); edit.focus=true
            assert(V.typing()); edit:SetText('7'); edit.focus=false
            click('排除'); assert(events[2][1]=='toggle' and events[2][2]=='pairA' and events[2][3].copies==7)
            click('确认操作'); assert(V.confirming() and #events==2)
            assertBackgroundBlocked()
            assert(not pick('Button','亲本设置') and not pick('Button','本代进化'))
            click('返回检查'); assert(not V.confirming() and #events==2)
            click('确认操作'); click('确认并开始合成'); V.tick()
            assert(#events==3 and events[3][1]=='sampleConfirm' and events[3][3].copies==7)
            local search=pick('EditableTextBox',''); search:SetText('第二')
            click('搜索'); assert(not pick('Button','第一对') and pick('Button','第二对 · S'))
            do
                local before=#events
                assert(not V.reviewBatch())
                local selectedRows={{a='A',b='B'}}
                local batch={id='all',label='核对所选配对',destructive=true,confirmTitle='核对批量合成',
                    confirmLabel='确定并开始合成',confirmText='勾选 1 对，消耗 2 只亲本，投入 0 点。',
                    reviewRows=selectedRows,
                    skillChanges={decreases={{name='HP提升1',count=2}},increases={{name='HP提升2',count=1}}}}
                for i=1,31 do table.insert(batch.skillChanges.decreases,{name='减少技能'..i,count=i}) end
                model.actions[2]=batch
                assert(V.panel(pc,model,cb))
                click('核对所选配对')
                assert(V.confirming() and #events==before and V.reviewBatch())
                local body=assert(pick('TextBlock',batch.confirmText))
                assert(pick('TextBlock','核对批量合成') and pick('TextBlock','32 种') and pick('TextBlock','1 种'))
                local function scrollParent(node)
                    while node and node.kind~='ScrollBox' do node=node.parent end
                    return node
                end
                local left=assert(scrollParent(assert(pick('TextBlock','减少技能31'))))
                local right=assert(scrollParent(assert(pick('TextBlock','HP提升2'))))
                assert(left~=right and find(left,'TextBlock','HP提升1') and find(left,'TextBlock','2 份'))
                assert(find(right,'TextBlock','1 份'))
                for _,caption in ipairs({'返回检查','确定并开始合成','减少','新增'}) do
                    assert(not scrollParent(assert(pick('TextBlock',caption))))
                end
                local summary=assert(scrollParent(body))
                assert(summary~=left and summary~=right)
                click('返回检查'); assert(not V.confirming() and #events==before)
                batch.offspring={total=3,newKinds=1,unidentified=0,kinds={
                    {name='子代甲',count=2,new=true},{name='子代乙',count=1}}}
                local online='在线技能 · 将失去最后一份  '..string.rep('觉醒术士、',14)..'天舞'
                batch.reviewSummary={onlineWarning=online,favoriteWarning='将消耗 1 只喜欢的怪物',highlights='制作 #1',points=0,
                    training='毕业制作',warning='备份',autoBackup=true}
                assert(V.reviewBatch()); assert(V.confirming() and #events==before)
                local warning=assert(pick('TextBlock',online))
                assert(warning.wrap and scrollParent(warning).children[1]==warning)
                assert(scrollParent(assert(pick('TextBlock',batch.reviewSummary.favoriteWarning)))==scrollParent(warning))
                assert(not scrollParent(assert(pick('TextBlock','确定并开始合成'))))
                click('150 SP 起')
                click('子代种族明细')
                assert(scrollParent(assert(pick('TextBlock',online)))~=scrollParent(pick('TextBlock','子代甲')))
                assert(scrollParent(assert(pick('TextBlock','子代甲'))) and pick('TextBlock','子代乙'))
                assert(pick('TextBlock','2 只') and pick('TextBlock','1 只') and pick('TextBlock','新图鉴'))
                assert(not pick('Button','150 SP 起') and #events==before)
                click('技能变化'); assert(pick('TextBlock','此档位没有变化的技能。'))
                click('全部')
                click('确定并开始合成'); V.tick()
                assert(#events==before+1 and events[#events][1]=='all' and events[#events][4]==selectedRows)
                batch.reviewSummary=nil
                batch.skillChanges.increases={}
                assert(V.panel(pc,model,cb)); assert(V.reviewBatch())
                assert(pick('TextBlock','减少') and pick('TextBlock','新增'))
                assert(pick('TextBlock','本批没有净新增的技能。'))
                click('返回检查')
                batch.skillChanges.decreases={}
                assert(V.panel(pc,model,cb)); assert(V.reviewBatch())
                assert(pick('TextBlock','本批没有净减少的技能。') and pick('TextBlock','本批没有净新增的技能。'))
                assert(pick('TextBlock','新增') and pick('TextBlock','减少') and pick('Button','200 SP 起'))
                click('子代种族明细'); assert(pick('TextBlock','子代乙'))
                click('返回检查')
                assert(#events==before+1)
                local changed={id='Wis3',name='智力提升3',cap=150,count=1,added=4,removed=5,
                    stockBefore=7,stockAfter=6,contributions={}}
                local checked={}
                for i=1,9 do
                    checked[i]={a='a'..i,b='b'..i}
                    changed.contributions[i]={pairId=checked[i].a,pairIndex=i,delta=i<=4 and 1 or -1,
                        parents='双亲'..i,child='子代'..i,reason='变动原因'..i,inherited='继承方案'..i}
                end
                batch.reviewRows=checked
                local guard={id='guard64',name='MP吸收防护',cap=150,count=1,added=0,removed=1,
                    stockBefore=21,stockAfter=20,contributions={changed.contributions[5]}}
                model.hintData={db={skills={guard64={catalogId='MP吸収ガード'}},maxPoints={guard64=150}}}
                batch.skillChanges.decreases={changed,guard,{id='low',name='低消耗',count=1,cap=99,stockAfter=0}}
                batch.skillChanges.increases={{id='edge',name='中消耗',count=1,cap=100,stockAfter=1},
                    {id='high',name='高消耗',count=1,cap=200,stockAfter=13},
                    {id='almost',name='未满两百',count=1,cap=199},
                    {id='unknown',name='消耗未知',count=1}}
                assert(V.panel(pc,model,cb)); assert(V.reviewBatch())
                assert(find(assert(pick('Button','低消耗')),'TextBlock','剩 0 份'))
                assert(find(assert(pick('Button','智力提升3')),'TextBlock','剩 6 份'))
                assert(find(assert(pick('Button','MP吸收防护')),'TextBlock','剩 20 份'))
                assert(find(assert(pick('Button','中消耗')),'TextBlock','共 1 份'))
                assert(find(assert(pick('Button','高消耗')),'TextBlock','共 13 份'))
                assert(not find(assert(pick('Button','消耗未知')),'TextBlock','共 0 份'))
                click('100 SP 起')
                assert(pick('Button','智力提升3') and pick('Button','中消耗'))
                assert(not pick('Button','低消耗') and not pick('Button','消耗未知'))
                click('200 SP 起')
                assert(pick('Button','高消耗') and not pick('Button','未满两百'))
                assert(pick('TextBlock','共 13 份') and not pick('TextBlock','剩 6 份'))
                assert(not pick('Button','智力提升3') and not pick('Button','消耗未知'))
                click('150 SP 起')
                assert(not pick('Button','中消耗'))
                click('MP吸收防护')
                local detail=assert(scrollParent(assert(pick('TextBlock','减少的配对'))))
                assert(pick('TextBlock','持有 21 → 20 份') and pick('Button','排除此对'))
                assert(not scrollParent(assert(pick('Button','技能预览'))))
                local report=require('talent_report').get(model.hintData.db,guard.id)
                assert(#report.sections==8)
                local function sameLine(root,title,sp)
                    if root.kind=='TextBlock' and root.text==title then
                        local line=root.parent
                        while line and line.kind~='HorizontalBox' do line=line.parent end
                        if line and find(line,'TextBlock',sp..' SP') then return true end
                    end
                    for _,c in ipairs(root.children) do if sameLine(c,title,sp) then return true end end
                    return false
                end
                for _,node in ipairs(report.sections) do
                    assert(sameLine(detail,node.label,node.unlockSP) and find(detail,'TextBlock',node.text),node.label)
                end
                assert(sameLine(detail,'MP吸收防护大',60) and find(detail,'TextBlock','MP吸收 抗性 +25'))
                assert(sameLine(detail,'MP自动恢复',150) and find(detail,'TextBlock','行动后少量回复 MP'))
                click('技能预览')
                assert(detail.destination==1 and find(detail.lastFocus,'TextBlock','技能预览'))
                assert(V.confirming() and not pick('Button','确定并开始合成') and #events==before+1)
                assert(V.backFromConfirmation() and pick('Button','MP吸收防护') and not pick('Button','中消耗'))
                scrollParent(assert(pick('Button','智力提升3'))):SetScrollOffset(120)
                local ledger=V.padOwner()
                ledger.summaryScroll:SetScrollOffset(44)
                click('150 SP 起')
                assert(V.padOwner()==ledger and ledger.summaryScroll:GetScrollOffset()==44
                    and ledger.reviewScrolls.decreases:GetScrollOffset()==120)
                click('智力提升3')
                assert(pick('TextBlock','暂无该技能的学习明细。'))
                click('技能预览')
                assert(pick('TextBlock','增加 4 份') and pick('TextBlock','减少 5 份') and pick('TextBlock','净减 1 份'))
                assert(pick('TextBlock','持有 7 → 6 份') and pick('TextBlock','满树 150 SP'))
                for i=1,9 do
                    assert(pick('TextBlock','亲本　双亲'..i) and pick('TextBlock','变动原因'..i))
                    assert(pick('TextBlock','子代继承　继承方案'..i))
                end
                assert(not pick('Button','确定并开始合成') and #events==before+1)
                click('返回变化汇总'); assert(not pick('Button','中消耗') and pick('Button','智力提升3'))
                assert(scrollParent(assert(pick('Button','智力提升3'))):GetScrollOffset()==120)
                assert(V.padOwner().summaryScroll:GetScrollOffset()==44)
                click('全部'); assert(pick('Button','低消耗') and pick('Button','消耗未知'))
                assert(V.padOwner().summaryScroll:GetScrollOffset()==44)
                assert(scrollParent(assert(pick('Button','智力提升3'))):GetScrollOffset()==0)
                click('智力提升3'); click('技能预览'); click('排除此对')
                assert(events[#events][1]=='excludeReviewPair' and events[#events][2]=='a5' and events[#events][4]==checked)
                assert(not V.confirming() and not pick('Button','确定并开始合成') and #events==before+2)
                model.hintData=nil
                model.actions[2]=nil
            end
            unflushed.favorite=true
            click('关闭'); assert(not pc.bShowMouseCursor and not V.isPanelOpen())
            assertBackgroundRestored()
            assert(V.panel(pc,model,cb))
            local stops=0
            local function stop() stops=stops+1 end
            unflushed.enter=true
            assert(V.progress(pc,'已完成 2 / 9',stop))
            assert(not V.isPanelOpen() and pc.bShowMouseCursor)
            assertBackgroundRestored()
            local strip=current
            assert(current.visibility==4 and current.WidgetTree.RootWidget.visibility==4)
            assert(pick('Border').visibility==4 and pick('HorizontalBox').visibility==4)
            assert(pick('TextBlock','已完成 2 / 9').visibility==3)
            assert(V.progress(pc,'已完成 3 / 9',stop) and current==strip)
            assert(pick('TextBlock','已完成 3 / 9'))
            click('停止合成',true); assert(stops==0)
            click('停止合成'); click('正在停止'); assert(stops==1)
            V.dismissProgress(); assert(not strip.alive and not pc.bShowMouseCursor)
            local settings={screen='settings',title='亲本设置',description='审阅亲本限制',fields={
                {id='maxPointGap',label='最大点差',type='number',section='候选亲本',value=50,max=9999,step=10,allowUnlimited=true},
                {id='protectFavorite',label='喜欢的怪物',type='toggle',section='保护名单',sectionRole='green',value=true,help='保护已标记为喜欢的亲本。'}},
                actions={{id='applySettings',label='保存并重算'},{id='back',label='返回'}}}
            ok,err=V.panel(pc,settings,cb); assert(ok,err)
            assert(pick('TextBlock','候选亲本') and pick('TextBlock','保护名单'))
            fit=pick('ScaleBox'); assert(fit.children[1].width==P.size())
            local title=pick('TextBlock','亲本设置'); assert(title.fg.R>.9 and title.fg.G>.9 and title.fg.B>.9)
            local n=pick('TextBlock','最大点差'); assert(n.Slot.size.SizeRule==1)
            local save=pick('Button','保存并重算')
            assert(save.parent.width==P.buttonWidth('保存并重算') and not save.parent.Slot.size)
            assert(save.bg.R<save.bg.B and find(save,'TextBlock','保存并重算').fg.R>.9)
            assert(save.WidgetStyle.Hovered.TintColor.SpecifiedColor.R>save.WidgetStyle.Normal.TintColor.SpecifiedColor.R)
            local band=pick('TextBlock','喜欢的怪物').parent.parent
            do
                local clock,time=os.clock,1
                os.clock=function() return time end
                function props:GetMousePositionOnViewport() return {X=235,Y=175} end
                local message='保护已标记为喜欢的亲本。'
                band.hover=true
                V.tick()
                assert(not pick('TextBlock',message))
                time=1.60; V.tick()
                local body=assert(pick('TextBlock',message))
                local bg=body.parent.parent
                local popup=bg.parent
                assert(popup.visibility==3 and bg.brushColor.A<1 and body.fg.A==1)
                V.setHints(false)
                assert(popup.visibility==1)
                time=2.2; V.tick(); assert(popup.visibility==1)
                V.setHints(true); V.tick()
                time=2.8; V.tick(); assert(popup.visibility==3)
                band.hover=false; V.tick()
                assert(popup.visibility==1)
                props.GetMousePositionOnViewport=nil
                os.clock=clock
            end
            local toggle=pick('Button','已开启'); assert(toggle.bg.G>toggle.bg.R)
            local gapEdit=assert(pick('EditableTextBox','50'))
            checkFonts(current.WidgetTree.RootWidget)
            assert(gapEdit.WidgetStyle.TextStyle.Font.Size==pick('TextBlock','+10').Font.Size)
            local gapPlus=assert(pick('Button','+10'))
            click('+10'); assert(pick('EditableTextBox','60')==gapEdit and pick('Button','+10')==gapPlus)
            click('不限'); assert(pick('EditableTextBox','不限')==gapEdit)
            click('-10'); assert(pick('EditableTextBox','50')==gapEdit)
            do
                local clock,t=os.clock,0
                os.clock=function() return t end
                gapPlus.hover,gapPlus.pressed=true,true; V.tick()
                t=.39; V.tick(); assert(gapEdit.text=='60')
                t=.52; V.tick(); assert(gapEdit.text=='70')
                gapPlus.pressed=false; V.tick(); assert(gapEdit.text=='70')
                os.clock=clock
            end
            gapEdit:SetText('9998'); click('+10'); assert(gapEdit.text=='9999')
            click('+10'); assert(gapEdit.text=='9999')
            click('-10'); assert(gapEdit.text=='9989')
            click('已开启'); click('保存并重算'); assert(events[#events][3].protectFavorite==false)
            assert(events[#events][3].maxPointGap==9989)
            assert(fit.children[1].children[1].Background.OutlineSettings.CornerRadii.X==19)
            assert(package.loaded['mh.ui'].C.buttonNormal.R==1 and package.loaded['mh.ui'].C.buttonNormal.B==1)
            do
                local physical=false
                function FName(s) return s end
                function pc:IsInputKeyDown(key) return key.KeyName=='LeftMouseButton' and physical end
                for _,heldOnOpen in ipairs({true,false}) do
                    local old=assert(pick('Button','+10')); old.hover,old.pressed=true,true
                    physical=true; V.tick(); V.close()
                    physical=heldOnOpen
                    assert(V.panel(pc,settings,cb))
                    local plus=assert(pick('Button','+10'))
                    if heldOnOpen then
                        V.tick() -- newly mounted Slate buttons initially report up
                        plus.hover,plus.pressed=true,true; V.tick()
                        plus.pressed,physical=false,false; V.tick()
                        assert(pick('EditableTextBox','50'),'old held press fired on reopened page')
                    end
                    click('+10'); assert(pick('EditableTextBox','60'),'first fresh tap lost on reopen')
                end
            end
            do
                V.close()
                local actual=require('workshop_ui').settings({
                    minLevel=30,maxPlus=10,maxPointGap=50,protectFavorite=true,protectTeam=true})
                assert(V.panel(pc,actual,cb))
                local sliders,buttons={},{}
                local function visit(node)
                    if node.kind=='Slider' then sliders[#sliders+1]=node end
                    if node.kind=='Button' and node.children[1] then
                        local t=node.children[1].text
                        if t then buttons[t]=(buttons[t] or 0)+1 end
                    end
                    for _,child in ipairs(node.children) do visit(child) end
                end
                visit(current.WidgetTree.RootWidget)
                assert(#sliders==2 and math.abs(sliders[1]:GetValue()-20/90)<1e-6)
                assert(buttons['-10']==3 and buttons['+10']==3)
                assert(not buttons['+'] and not buttons['-'])
                local level,plus=sliders[1],sliders[2]
                local edit=assert(pick('EditableTextBox','30'))
                local writes=level.writes
                level.value=1; V.tick(); assert(edit.text=='100')
                level.value=.5; V.tick(); V.tick(); assert(edit.text=='55' and level:GetValue()==.5)
                level.value=0; V.tick()
                local minus=assert(pick('Button','-10'))
                assert(edit.text=='10' and level.writes==writes)
                local muted=minus.children[1].fg.G
                edit:SetText('37'); V.tick(); assert(math.abs(level:GetValue()-.3)<1e-6)
                assert(minus.children[1].fg.G>muted)
                click('+10'); assert(edit.text=='47' and math.abs(level:GetValue()-37/90)<1e-6)
                click('-10'); assert(edit.text=='37' and math.abs(level:GetValue()-.3)<1e-6)
                -- If GetValue still reads the old thumb after SetValue, keep the typed draft.
                level.defer=true; edit:SetText('76'); V.tick(); V.tick()
                assert(edit.text=='76')
                edit:SetText(''); V.tick(); level.value=level.requested; V.tick()
                assert(edit.text=='')
                level.value=.8; V.tick(); assert(edit.text=='82')
                plus.value=1; V.tick(); local plusEdit=assert(pick('EditableTextBox','99'))
                plusEdit:SetText('1'); click('重新搜索')
                local saved=events[#events]
                assert(saved[1]=='applySettings' and saved[3].minLevel==82 and saved[3].maxPlus==1)
                assert(saved[3].maxPointGap==50)
            end
            local quotaItems={{id='a',label='恢复A'},{id='b',label='恢复B',actions={{id='editQuota',label='设置份数'}}},
                {id='c',label='恢复C'}}
            local list={screen='quotas',queryable=true,pageSize=1,rows=quotaItems}
            local detail={screen='quota-b',title='恢复B',tabs={{id='quotas',label='技能预留',active=true,disabled=false,discardEdits=true}}}
            function cb(a,id)
                if a=='editQuota' then assert(id=='b'); assert(V.panel(pc,detail,cb))
                elseif a=='quotas' then list.rows={quotaItems[2],quotaItems[3],quotaItems[1]}; assert(V.panel(pc,list,cb)) end
            end
            assert(V.panel(pc,list,cb))
            pick('EditableTextBox',''):SetText('恢复'); click('搜索'); click('下一页'); click('设置份数')
            assert(pick('Button','技能预留') and not pick('Button','下一页')); click('技能预留')
            assert(pick('EditableTextBox','恢复') and pick('Button','恢复B') and pick('TextBlock','1 / 3 页　共 3 项'))
            V.close()
            do
                local reserves=require('reserve_view')
                local trees={{id='HPアップ1',name='HP提升1'},{id='HPアップ4',name='HP提升4'},
                    {id='かしこさアップ4',name='智力提升4'}}
                local quotaRules={thresholds={['HPアップ4']=1,['かしこさアップ4']=2}}
                local function listModel() return reserves.list(trees,{monsters={}},quotaRules) end
                local editing
                local function quotaEvent(a,id,values)
                    if a=='editQuota' then
                        editing=id
                        assert(id=='かしこさアップ4')
                        assert(V.panel(pc,reserves.editor(id,'智力提升4',quotaRules.thresholds[id],2),quotaEvent))
                    elseif a=='applyQuota' then
                        quotaRules.thresholds[editing]=values.copies
                        assert(V.panel(pc,listModel(),quotaEvent))
                    end
                end
                assert(V.panel(pc,listModel(),quotaEvent))
                assert(pick('TextBlock','持有') and pick('TextBlock','预留'))
                click('已设预留')
                assert(not pick('Button','HP提升1') and pick('Button','HP提升4'))
                local quotaRow=pick('Button','智力提升4')
                assert(find(quotaRow,'TextBlock','2'),'reserve count must share the row hit target')
                click('智力提升4'); assert(V.selectedId()=='かしこさアップ4')
                pick('EditableTextBox',''):SetText('智力'); click('搜索')
                click('调整预留份数')
                assert(not pick('Button','+10')); click('+'); assert(pick('EditableTextBox','3'))
                click('-'); pick('EditableTextBox','2'):SetText('3'); click('保存预留')
                assert(quotaRules.thresholds['かしこさアップ4']==3)
                assert(V.selectedId()=='かしこさアップ4' and pick('EditableTextBox','智力'))
                click('清空'); assert(pageRow('HP提升1') and pageRow('HP提升4'))
                click('已设预留'); assert(not pick('Button','HP提升1') and pageRow('智力提升4'))
                click('全部'); assert(pageRow('HP提升1'))
            end
            local goalRows={}
            for i=1,7 do goalRows[i]={id='g'..i,label=(i==2 and '别的' or '火焰')..i,
                actions={{id='target',label='选为目标'}}} end
            local goals={screen='goals',queryable=true,pageSize=2,rows=goalRows,
                fields={{id='copies',type='number',label='份数',value=1,min=1,max=99}}}
            events={}
            local function goalEvent(a,id,values) events[#events+1]={a,id,values} end
            assert(V.panel(pc,goals,goalEvent))
            pick('EditableTextBox',''):SetText('火焰');click('搜索'); assert(V.selectedId()=='g1')
            assert(V.navigate('down') and V.selectedId()=='g3' and pick('Button','火焰3'))
            assert(V.navigate('down') and V.selectedId()=='g4' and pick('TextBlock','2 / 3 页　共 6 项'))
            assert(V.navigate('page') and V.selectedId()=='g6')
            assert(V.navigate('page') and V.selectedId()=='g1')
            assert(V.navigate('up') and V.selectedId()=='g7')
            pick('EditableTextBox','1'):SetText('8'); assert(V.acceptTarget())
            assert(events[#events][1]=='target' and events[#events][2]=='g7' and events[#events][3].copies==8)
            pick('EditableTextBox','火焰'):SetText('不存在'); click('搜索')
            local nEvents=#events
            assert(V.selectedId()==nil and V.navigate('page') and V.acceptTarget() and #events==nEvents)
            V.close()
            assert(not V.navigate('up') and not V.acceptTarget() and not V.selectedId())
            local names={w1={name='智力提升1'},w2={name='智力提升2'},w3={name='智力提升3'},w4={name='智力提升4'}}
            local index={caps={w1=100,w2=120,w3=150,w4=200},recipes={nextSkills={w1={'w2'},w2={'w3'},w3={'w4'}}}}
            local items={}
            for i=1,4 do items[i]={id='w'..i,name=names['w'..i].name} end
            local applied={target='w4',copies=3}
            local picker=require('target_picker').new(items,applied)
            local actual=require('goal_view').build(picker,{monsters={{skills={{id='w3'},{id='w3'}}}}},{skills=names},index,applied)
            assert(V.panel(pc,actual,goalEvent))
            assert(V.selectedId()=='w4' and pick('TextBlock','智力提升 1 → 2 → 3 → 4'))
            assert(pick('TextBlock','智力提升3　150 点 · 持有 1 份') and pick('Button','按此目标预览'))
            pick('EditableTextBox',''):SetText('智力提升3'); click('搜索')
            assert(V.selectedId()=='w3' and pick('TextBlock','智力提升4') and applied.target=='w4')
            assert(V.adjustGoalCopies(1) and pick('EditableTextBox','4'))
            assert(V.acceptTarget() and events[#events][1]=='target' and events[#events][2]=='w3' and events[#events][3].copies==4)
            click('按此目标预览'); assert(events[#events][1]=='target' and not V.confirming())
            click('查看清理方案')
            assert(V.selectedId()=='@cleanup' and events[#events][1]=='select' and not pick('EditableTextBox','4'))
            assert(pick('Button','预览清理方案') and V.acceptTarget() and events[#events][1]=='cleanup')
            assert(applied.target=='w4' and applied.copies==3)
            V.close()

            do
                local workshop=require('workshop_ui')
                local raw={monsters={{skills={{id='b'}}}}}
                local trees={{id='a',name='火焰 099'},{id='b',name='火焰 100'},
                    {id='c',name='火焰 149'},{id='d',name='火焰 150'},{id='e',name='冰霜 200'}}
                local idx={caps={a=99,b=100,c=149,d=150,e=200},
                    recipes={nextSkills={},groups={d={{'a'},{'b'}}}}}
                local db={skills={}}
                for _,tree in ipairs(trees) do db.skills[tree.id]=tree end
                local goals=require('goal_view').build(require('target_picker').new(trees),raw,db,idx)
                local quotas=require('reserve_view').list(trees,raw,{thresholds={d=1}},idx)
                do
                    local window=P.window
                    P.window=function(state,preferred,...) return window(state,{width=1118.47,height=812.63},...) end
                    function props:GetCachedGeometry() return {Y=474} end
                    function props:GetLocalSize(geo) return geo end
                    for _,model in ipairs({goals,quotas}) do
                        assert(V.panel(pc,workshop.workspace(model),goalEvent))
                        local ui=V.padOwner()
                        local query,list,slot=ui.query,ui.listViewport,ui.slot
                        local fields=#ui.group.fields
                        local initial=ui.detailScroll
                        for i=1,8 do V.tick() end
                        click('火焰 099')
                        assert(V.selectedId()=='a' and ui==V.padOwner(),model.screen..' replaced the list on click')
                        if model==goals then
                            assert(ui.edits.copies and ui.numbers.copies and #ui.group.fields==fields+1)
                            assert(V.adjustGoalCopies(1))
                        end
                        V.resetPad()
                        V.handlePad('down')
                        V.handlePad('down')
                        assert(V.selectedId()~='a' and V.padOwner()==ui,model.screen..' replaced the list on pad move')
                        V.resetPad()
                        if model==goals then
                            assert(ui.nav.keys['field:copies'] and tonumber(ui.state.draft.copies)==2)
                            click(model.rows[1].displayLabel)
                            assert(not ui.edits.copies and not ui.numbers.copies and not ui.nav.keys['field:copies'])
                        end
                        assert(ui==V.padOwner() and ui.query==query and ui.listViewport==list and ui.slot==slot)
                        assert(#ui.group.fields==fields and ui.detailScroll~=initial)
                        V.close()
                    end
                    props.GetCachedGeometry,props.GetLocalSize=nil,nil
                    P.window=window
                end
                for _,model in ipairs({goals,quotas}) do
                    assert(V.panel(pc,workshop.workspace(model),goalEvent))
                    pick('EditableTextBox',''):SetText('火焰'); click('搜索')
                    click('100 SP 起')
                    assert(not pick('Button','火焰 099') and pageRow('火焰 100') and pageRow('火焰 149'))
                    assert(pageRow('火焰 150') and not pick('Button','冰霜 200'))
                    click(model==goals and '已持有' or '路线有库存')
                    assert(pageRow('火焰 100') and not pick('Button','火焰 149'))
                    click('150 SP 起'); assert(not V.selectedId())
                    click('未持有'); assert(pageRow('火焰 150') and not pick('Button','火焰 149'))
                    click('双材料'); assert(V.selectedId()=='d' and pageRow('火焰 150'))
                    if model.screen=='quotas' then click('已设预留'); assert(pageRow('火焰 150')) end
                    click('清空'); assert(pick('EditableTextBox','') and pageRow('火焰 099'))
                    click('200 SP 起'); assert(pageRow('冰霜 200') and not pick('Button','火焰 150'))
                    V.close()
                end
                -- Short windows must keep the action and quantity in the
                -- same scrollable card, with or without a matching talent.
                local window,detailWidth=P.window
                P.window=function(state,preferred,...) return window(state,{width=760,height=440},...) end
                for _,model in ipairs({goals,quotas}) do
                    assert(V.panel(pc,model,goalEvent))
                    pick('EditableTextBox',''):SetText('火焰 099'); click('搜索')
                    local ui=assert(V.padOwner())
                    assert(ui.height==440 and ui.detailBox and ui.detailScroll and V.selectedId()=='a')
                    detailWidth=detailWidth or ui.detailBase
                    assert(ui.detailBase==detailWidth)
                    local function inDetails(key)
                        local button=assert(ui.nav.keys[key][1])
                        assert(button.padScroll==ui.detailScroll)
                        local node=button.w
                        while node and node~=ui.detailScroll do node=node.parent end
                        assert(node,key..' escaped the talent scroll box')
                    end
                    inDetails('details')
                    if model==goals then inDetails('field:copies'); assert(V.adjustGoalCopies(1)) end
                    pick('EditableTextBox','火焰 099'):SetText('无匹配'); click('搜索')
                    ui=assert(V.padOwner())
                    assert(not V.selectedId() and ui.detailBox and ui.detailScroll and ui.detailBase==detailWidth)
                    assert(not ui.nav.keys['field:copies'] and #ui.nav.keys.details==2)
                    for _,item in ipairs(ui.nav.keys.details) do
                        assert(item.enabled==false and item~=ui.nav.focus,"empty talent action must be inert")
                    end
                    V.close()
                end
                P.window=window
            end

            do
                local goals=require('wanted_view')
                local workshop=require('workshop_ui')
                local raw={registered={completed=true}}
                local db={species={completed={name='已完成的目标',rank='X'},
                    other={name='AAA',rank='S'},x={name='晨星 X',rank='X'}}}
                for i=1,36 do db.species['s'..i]={name=('晨星 %02d'):format(i),rank='S'} end
                local keys={S={},X={}}
                for _,s in pairs(require('species_recipes').species) do
                    if keys[s[3]] then table.insert(keys[s[3]],s[1]) end
                end
                for _,s in pairs(db.species) do s.catalogId=assert(table.remove(keys[s.rank])) end
                local settings={monsterConsent=true,wantedEnabled=true,wantedSpecies={'completed','x','s1'}}
                local function model() return workshop.workspace(goals.model(raw,db,settings)) end
                local function dispatch(id,row)
                    assert(row~='completed' or id=='select','collected entry exposed a mutating action: '..id)
                end
                assert(V.panel(pc,model(),dispatch))
                assert(pageRow('晨星 X') and pageRow('晨星 01') and not pick('Button','已完成的目标'))
                local firstPitch,firstCount
                local function verifyGoalPane(name)
                    local ui=V.padOwner()
                    local pitch,n=P.goalPitch(ui.state.model,ui.height,ui.state.facet)
                    firstPitch,firstCount=firstPitch or pitch,firstCount or n
                    assert(ui.state.pageCapacity==n and pitch==firstPitch and n==firstCount)
                    local commands=ui.nav.keys.footer
                    assert(#commands==4 and commands[1].padHint=="lineagePreview" and commands[4].padHint=="search")
                    assert(pick('Button','筛选名称') and pick('Button','重置筛选'))
                    assert(pick('Button','上一页') and pick('Button','下一页'))
                    local node=assert(pick('TextBlock',name))
                    -- Find the fixed-width detail container in the same deck.
                    while node and (node.kind~='SizeBox' or (node.width or 0)<300) do node=node.parent end
                    return assert(node and node.width)
                end
                local initial=verifyGoalPane('下一步')
                assert(pick('Button','扫描牧场') and pick('TextBlock','待扫描'))
                click('未选取'); pick('EditableTextBox',''):SetText('晨星'); click('筛选名称'); click('S')
                assert(not pick('Button','晨星 01') and pageRow('晨星 02') and not pick('Button','晨星 X') and not pick('Button','AAA'))
                click('下一页'); assert(not pick('Button','晨星 02'))
                local last=V.selectedId()
                assert(verifyGoalPane('下一步')==initial)
                click('已选取'); assert(pick('EditableTextBox','') and pageRow('晨星 X'))
                click('未选取'); assert(pick('EditableTextBox','晨星') and V.selectedId()==last)
                click('重置筛选'); assert(pageRow('AAA') and not pick('Button','晨星 X') and not pick('Button','已完成的目标'))
                click('已获得'); assert(pageRow('已完成的目标') and not pick('Button','晨星 01'))
                click('已完成的目标')
                assert(not pick('Button','移除目标') and not pick('Button','加入目标') and pick('TextBlock','已登记图鉴。'))
                assert(pick('TextBlock','持有 0'))
                assert(verifyGoalPane('已登记图鉴。')==initial)
                click('重置筛选'); assert(pageRow('已完成的目标') and not pick('Button','晨星 X'))
                click('已选取'); click('X'); assert(pageRow('晨星 X') and not pick('Button','晨星 01'))
                click('S'); assert(pageRow('晨星 01') and pageRow('晨星 X'))
                click('X'); assert(pageRow('晨星 01') and not pick('Button','晨星 X'))
                click('S'); assert(pageRow('晨星 01') and pageRow('晨星 X'))
                click('G'); assert(not V.selectedId() and pick('Button','A') and pick('Button','F'))
                click('全部评级'); assert(pageRow('晨星 01') and pageRow('晨星 X'))
                click('S'); assert(pageRow('晨星 01') and not pick('Button','晨星 X'))
                V.close()
                local toggled={}
                local function modify(id,row)
                    if id=='select' then return end
                    assert(row~='completed' and (id=='addWanted' or id=='removeWanted'))
                    toggled[#toggled+1]={id,row}
                    if id=='addWanted' then table.insert(settings.wantedSpecies,row)
                    else
                        for i,v in ipairs(settings.wantedSpecies) do
                            if v==row then table.remove(settings.wantedSpecies,i); break end
                        end
                    end
                    assert(V.panel(pc,model(),modify))
                end
                V.startPad()
                assert(V.panel(pc,model(),modify))
                assert(V.padOwner().nav.focus.listItem)
                assert(V.handlePad('toggle') and #toggled==1 and toggled[1][1]=='removeWanted' and toggled[1][2]=='x')
                assert(V.handlePad('toggle') and #toggled==2 and toggled[2][2]=='s1')
                assert(not V.selectedId() and V.padOwner().nav.focus.padRow.key=='facets')
                assert(V.handlePad('toggle') and #toggled==2)
                assert(V.handlePad('right') and V.handlePad('accept') and V.selectedId()=='x')
                assert(V.handlePad('toggle') and #toggled==3 and toggled[3][1]=='addWanted')
                V.resetPad()
                click('加入目标'); click('加入目标'); click('加入目标')
                assert(#toggled==6 and pick('Button','目标已满'))
                click('目标已满'); assert(#toggled==6)
                click('已获得'); assert(V.handlePad('toggle') and V.handlePad('toggle') and #toggled==6)
                V.close()
            end

            do
                local workshop=require('workshop_ui')
                local prompt=require('wanted_view').spoilerPrompt()
                local allowed
                local function enter(id,origin)
                    if id=='monsters' then
                        assert(V.requestConfirmation(prompt,'monsters'))
                    elseif id=='allowMonsters' then
                        allowed=origin
                    else error(id) end
                end
                V.startPad()
                assert(V.panel(pc,workshop.workspace({screen='quotas',rows={{id='one',label='Talent'}}}),enter))
                local before=V.padOwner().nav.focus
                assert(V.handlePad('prevTab') and V.confirming() and pick('TextBlock',prompt.confirmText))
                assert(not V.requestConfirmation(prompt,'builds') and not allowed)
                assert(V.handlePad('back') and not V.confirming() and not allowed)
                assert(V.padOwner().nav.focus.padRow.key==before.padRow.key)
                click('怪物')
                assert(V.confirming() and not allowed)
                click(prompt.confirmLabel)
                assert(allowed=='monsters' and not V.confirming())
                V.close()
            end
            do
                local workshop=require('workshop_ui')
                local screen={screen='wanted',queryable=true,rows={},defaultFacet='unselected',
                    facets={{id='selected',label='已选取'},{id='unselected',label='未选取'}},
                    description='test',planTree=function() error('advisory tree') end,
                    ensureDetails=function(r)
                        r.detail='detail '..r.label
                        r.actions={{id='addWanted'}}
                    end}
                for i=1,9 do
                    local grade=('GFEDCBASX'):sub(i,i)
                    screen.rows[i]={id=i,grade=i,rank=grade,label='kind '..grade,advisory=i==1,brief=i==1 and 'Event gift',
                        facets={unselected=true}}
                end
                local old=P.window
                P.window=function(s,p,...) return old(s,{width=760,height=440},...) end
                V.startPad()
                assert(V.panel(pc,workshop.workspace(screen),function(a) assert(a=='select',a) end))
                local function rankPage()
                    local owner=V.padOwner()
                    assert(owner.goalDeck and #owner.nav.keys.rank==10)
                    return owner
                end
                assert(rankPage().state.pageCapacity==2 and not rankPage().goalAction)
                assert(pick('TextBlock','Event gift'))
                assert(pick('TextBlock','detail kind G') and screen.rows[2].detail==nil)
                assert(not rankPage().nav.keys.footer[1].enabled and not rankPage().nav.keys.footer[2].enabled)
                assert(V.handlePad('toggle'))
                assert(V.handlePad('down') and V.selectedId()==2 and rankPage().goalAction)
                assert(pick('TextBlock','detail kind F'))
                click('下一页'); assert(V.selectedId()==3)
                local owner=rankPage()
                owner.nav.focus=owner.nav.keys.rank[2]
                V.handlePad('accept')
                if owner==V.padOwner() then V.handlePad('accept') end
                assert(V.selectedId()==9 and rankPage().nav.focus==rankPage().nav.keys.rank[2])
                assert(V.handlePad('right') and V.handlePad('accept') and V.selectedId()==8)
                assert(pageRow('kind X') and pageRow('kind S'))
                V.resetPad(); V.close()
                P.window=old
            end
            -- Dragging an actual corner must reflow the app while that same
            -- Button still owns the press, then preserve the chosen size.
            do
                local many={screen='preview',rows={},pageSize=4}
                for i=1,32 do
                    many.rows[i]={id='r'..i,label='配对 '..i,heading='继承明细 '..i,detail='亲本与技能 '..i}
                end
                local mouseX,mouseY=510,520
                function props:GetMousePositionOnViewport() return {X=mouseX,Y=mouseY} end
                assert(V.panel(pc,many,cb))
                local shell=current.WidgetTree.RootWidget
                local fit=pick('ScaleBox')
                local gripFrame=shell.children[3]
                local grip=gripFrame.children[8]
                local originalWidth,originalHeight=fit.children[1].width,fit.children[1].height
                local function detailWidth()
                    local node=assert(pick('TextBlock','继承明细 1'))
                    while node and node.kind~='SizeBox' do node=node.parent end
                    return assert(node and node.width)
                end
                local originalDetails=detailWidth()
                local initialCount=#events
                assert(pick('TextBlock','配对 4') and not pick('TextBlock','配对 5'))
                grip.pressed=true; V.tick()
                mouseX,mouseY=mouseX+100,mouseY+110; V.tick()
                assert(fit.children[1].width>originalWidth and fit.children[1].height>originalHeight)
                assert(detailWidth()>originalDetails)
                assert(pick('TextBlock','配对 6') and pick('TextBlock','配对 1').Font.Size==14)
                assert(current.WidgetTree.RootWidget==shell and gripFrame.children[8]==grip)
                assertBackgroundBlocked()
                grip.pressed=false; V.tick()
                local savedW,savedH=fit.children[1].width,fit.children[1].height
                assert(#events==initialCount)
                V.close()
                assert(V.panel(pc,many,cb))
                fit=pick('ScaleBox')
                assert(fit.children[1].width==savedW and fit.children[1].height==savedH)
                assert(pick('TextBlock','配对 6'))
                local wanted={screen='wanted',queryable=true,rows={
                    {id='one',label='目标甲'},
                    {id='two',label='目标乙',actions={{id='toggleWanted',label='选乙'}}}},
                    actions={{id='all',label='检查合成',destructive=true}}}
                local function wantedAction(id,row)
                    if id=='toggleWanted' then
                        assert(row=='two')
                        wanted.rows[2].actions[1].label='移除乙'
                        assert(V.panel(pc,wanted,wantedAction))
                    end
                end
                assert(V.panel(pc,wanted,wantedAction))
                local function checkSize()
                    local node=pick('ScaleBox').children[1]
                    assert(node.width==savedW and node.height==savedH)
                end
                checkSize()
                pageRow('目标乙')
                click('选乙')
                assert(pick('Button','移除乙') and V.selectedId()=='two' and pageRow('目标乙'))
                click('检查合成'); assert(V.confirming()); checkSize()
                click('返回检查'); checkSize()
                local stable=pick('ScaleBox').Slot.size.X
                local oldVW,oldVH,oldDPI=vw,vh,dpi
                vw,vh,dpi=0,0,0
                for _=1,42 do V.tick() end
                assert(pick('ScaleBox').Slot.size.X==stable)
                vw,vh,dpi=640,360,1
                for _=1,42 do V.tick() end
                assert(pick('ScaleBox').Slot.size.X<=640 and pick('ScaleBox').Slot.size.Y<=360)
                vw,vh,dpi=oldVW,oldVH,oldDPI
                for _=1,42 do V.tick() end
                checkSize()
                local function consentModel(enabled)
                    return {screen='wanted',rows=enabled and {{id='undiscovered',label='未登记种族'}} or nil,
                        fields={{type='toggle',id='enabled',label='查看目标',value=enabled,onToggle=enabled
                        and {id='disableWanted'} or {id='enableWanted',destructive=true,label='查看未登记种族',
                        confirmTitle='图鉴剧透提示',confirmText='列表会显示未登记种族。',confirmLabel='显示列表',
                        cancelLabel='暂不显示',confirmRole='primary'}}}}
                end
                local toggles=0
                local function consentAction(id,row,draft)
                    toggles=toggles+1
                    assert((id=='enableWanted' and draft.enabled==false) or (id=='disableWanted' and draft.enabled==true))
                    assert(V.panel(pc,consentModel(id=='enableWanted'),consentAction))
                end
                assert(V.panel(pc,consentModel(false),consentAction)); assert(not pick('TextBlock','未登记种族'))
                click('已关闭'); assert(V.confirming() and toggles==0); checkSize()
                click('暂不显示'); assert(toggles==0 and pick('Button','已关闭') and not pick('TextBlock','未登记种族'))
                click('已关闭'); click('显示列表'); assert(toggles==1 and pick('Button','未登记种族'))
                click('已开启'); assert(toggles==2 and not pick('TextBlock','未登记种族') and not V.confirming()); checkSize()
                do
                    local db={species={target={name='Alpha',rank='X',catalogId='ケイローン'},
                        other={name='Beta',rank='S',catalogId='竜王'},
                        part={name='Ingredient C',rank='A'},hidden={name='Other ingredient',rank='G'}}}
                    local settings={wantedSpecies={'target'},wantedEnabled=true}
                    local route={limited=true,goals={
                        target={ready=1,missing=2,limited=true,limitScope='branch',limitIngredient='part'},
                        other={ready=1,missing=3}},
                        rows={{wantedTarget='target',species='part'},{wantedTarget='other',species='hidden'}}}
                    local view=require('wanted_view')
                    local raw={registered={}}
                    local locale=require('synth_locale')
                    local original=locale.current()
                    for _,code in ipairs(locale.option('').values) do
                        locale.set(code)
                        local tr=locale.t
                        local heading=tr('当前进度','Current progress')
                        local text=tr('还缺 %d 只可用怪物','Eligible monsters missing: %d'):format(2)
                        local warning=require('rare_route_status').limitMessage(db,route.goals.target)
                        assert(V.panel(pc,view.model(raw,db,settings,route),cb))
                        click(tr('已选取','Selected')); click('Alpha'); assert(pick('TextBlock',text) and pick('TextBlock',heading),code)
                        assert(pick('TextBlock',warning) and V.selectedId()=='target',code)
                        assert(pick('TextBlock','Ingredient C') and not pick('TextBlock','Other ingredient'))
                        checkSize()
                        click(tr('未选取','Unselected')); click('Beta'); assert(not pick('TextBlock',text) and not pick('TextBlock',heading),code)
                        assert(not pick('TextBlock',warning) and V.selectedId()=='other',code)
                        assert(pick('TextBlock',tr('先加入目标，再按 F6 扫描牧场。','Add the goal, then press F6 to scan your paddock.')),code)
                        checkSize()
                        assert(V.panel(pc,view.model(raw,db,settings,nil),cb))
                        click(tr('已选取','Selected')); click('Alpha'); assert(not pick('TextBlock',heading),code)
                        assert(pick('TextBlock',tr('按 F6 扫描牧场，查看缺料和捕获建议。','Press F6 to scan your paddock for missing ingredients and scouting tips.')),code)
                    end
                    locale.set(original)
                end
                V.close()
            end
            do
                local locale=require('synth_locale')
                local previous=locale.current()
                locale.set('en')
                local workshop=require('workshop_ui')
                V.version='9.8.7' -- supplied by main at startup
                local parents=workshop.workspace(workshop.settings({
                    minLevel=30,maxPlus=10,maxPointGap=50,protectFavorite=true,protectTeam=true}))
                local action, values
                local writes={}
                parents.saveRules=function(v)
                    writes[#writes+1]=v
                    return {generation=#writes}
                end
                assert(V.panel(pc,parents,function(id,_,draft) action,values=id,draft end))
                assert(pick('TextBlock','Autosaved') and #writes==0)
                assert(pick('TextBlock','Synthesis Assist') and pick('TextBlock','Eligible parents'))
                assert(pick('TextBlock',V.version),'running version missing')
                assert(pick('TextBlock','Protected monsters') and pick('Button','On'))
                do
                    local checkbox=assert(pick('TextBlock','Allow +100 synthesis')).parent
                    assert(checkbox.kind=='CheckBox' and not checkbox.enabled and not checkbox:IsChecked())
                    local line=checkbox.parent
                    while line and line.kind~='HorizontalBox' do line=line.parent end
                    local typed=assert(find(line,'EditableTextBox','10'))
                    local slider=assert(find(line,'Slider'))
                    typed:SetText('99'); V.tick()
                    assert(checkbox.enabled and not checkbox:IsChecked())
                    checkbox:SetIsChecked(true); assert(V.flushRules())
                    assert(#writes==1 and writes[1].allowMaxPlus and writes[1].maxPlus==99)
                    slider.value=98/99; V.tick()
                    assert(not checkbox.enabled and not checkbox:IsChecked() and typed.text=='98')
                    slider.value=1; V.tick()
                    assert(checkbox.enabled and not checkbox:IsChecked())
                    checkbox:SetIsChecked(true); V.tick()
                    typed:SetText('100'); V.tick()
                    assert(not checkbox.enabled and not checkbox:IsChecked() and not V.flushRules())
                    typed:SetText('99'); assert(V.flushRules() and not writes[#writes].allowMaxPlus)
                    assert(checkbox.enabled and writes[1].protectFavorite and writes[1].protectTeam)
                    assert(not pick('TextBlock','Protect +100 monsters') and not pick('TextBlock','Protect rank X monsters'))
                end
                assert(not pick('Button','1. New species'))
                click('Synthesis priorities')
                assert(not pick('TextBlock','Eligible parents'))
                assert(pick('Button','1. New species') and pick('Button','2. Enhancement') and pick('Button','5. Offspring rank'))
                click('Move down')
                assert(pick('Button','1. Enhancement') and pick('Button','2. New species'))
                local priorities=V.padOwner()
                click('5. Offspring rank'); click('5. Offspring rank')
                assert(V.padOwner()==priorities and priorities.state.priorityCursor==5)
                assert(V.editPriorities('up') and priorities.state.priorityCursor==4)
                assert(V.editPriorities('down') and priorities.state.priorityCursor==5 and V.padOwner()==priorities)
                assert(V.editPriorities('raise') and pick('Button','4. Offspring rank'))
                click('Reset order')
                assert(pick('Button','5. Offspring rank') and pick('Button','1. New species'))
                click('Move down')
                click('Parent filters')
                click('Off')
                click('Any')
                local field=assert(pick('EditableTextBox','Any'))
                field:SetText('any')
                click('Search again')
                assert(action=='applySettings' and values.maxPointGap==-1 and values.onlyTwoSkills and values.allowMaxPlus==false and values.protectX==nil)
                assert(table.concat(values.priorities,',')=='enhancement,discovery,diversity,talents,rank')
                assert(V.flushRules() and writes[#writes].maxPointGap==-1 and writes[#writes].onlyTwoSkills)
                local count=#writes
                local level=assert(pick('EditableTextBox','30'))
                level:SetText('63')
                assert(V.flushRules() and #writes==count+1 and writes[#writes].minLevel==63)
                level:SetText('4')
                assert(not V.flushRules(true) and V.confirming() and pick('Button','Discard changes'))
                assert(V.backFromConfirmation() and pick('EditableTextBox','4') and #writes==count+1)
                V.close()
                locale.set(previous)
            end
            do
                local locale=require('synth_locale')
                local workshop=require('workshop_ui')
                local original=locale.current()
                vw,vh,dpi=1024,600,1.25
                do
                    local narrow=workshop.workspace({screen='wanted',rows={}})
                    for i,tab in ipairs(narrow.tabs) do tab.label=string.rep('W',31)..i end
                    assert(V.panel(pc,narrow,cb))
                    local function navRow(i)
                        local node=pick('Button',narrow.tabs[i].label)
                        while node and node.kind~='HorizontalBox' do node=node.parent end
                        return assert(node)
                    end
                    assert(#narrow.tabs==5 and navRow(1)==navRow(2) and navRow(2)==navRow(3))
                    assert(navRow(3)~=navRow(4) and navRow(4)==navRow(5))
                end
                for _,code in ipairs(locale.option('Options').values) do
                    locale.set(code)
                    local tr=locale.t
                    local catalog={species={retained={name='Gem',rank='X'},hidden={name='Unseen X',rank='X',catalogId='ケイローン'},
                        lower={name='Known A',rank='A'}}}
                    local raw={registered={retained=true,lower=true}}
                    local prefs={monsterConsent=true,wantedEnabled=false,wantedSpecies={}}
                    local lists=require('wanted_view')
                    local function monsterModel()
                        local model=workshop.workspace(lists.model(raw,catalog,prefs))
                        assert(model.screen=='wanted' and model.tabs[4].active and #model.subtabs==4,code)
                        return model
                    end
                    local function dispatchMonster(id)
                        if id=='monsterSettings' then return V.panel(pc,workshop.workspace(lists.controls(prefs)),dispatchMonster) end
                        if id=='reserves' then
                            return V.panel(pc,workshop.workspace(lists.reserves(raw,catalog,prefs)),dispatchMonster)
                        elseif id=='monsters' or id=='wanted' then return V.panel(pc,monsterModel(),dispatchMonster) end
                        assert(id=='enableWanted' or id=='disableWanted',id)
                        prefs.wantedEnabled=id=='enableWanted'
                        assert(V.panel(pc,workshop.workspace(lists.controls(prefs)),dispatchMonster))
                    end
                    assert(V.panel(pc,monsterModel(),dispatchMonster))
                    local function tabLabel(index)
                        local owner=V.padOwner()
                        local a=owner.state.model.subtabs[index]
                        local label=owner.nav.keys.subtabs[index].label.w.text
                        assert(label==a.label or label==a.shortLabel,code)
                        return label
                    end
                    local function checkGroup()
                        assert(pick('Button',tabLabel(1)),code)
                        assert(not pick('Button',tr('永久保留','Keep species')),code)
                        assert(not pick('Button','Gem') and not pick('Button','Known A'),code)
                    end
                    checkGroup()
                    click(V.padOwner().nav.keys.tabs[5].label.w.text)
                    assert(V.padOwner().state.model.screen=='routeReserves' and V.padOwner().nav.keys.tabs.active==5,code)
                    assert(not pick('TextBlock','Unseen X') and not prefs.wantedEnabled,code)
                    assert(V.navigate('page'),code)
                    click(V.padOwner().nav.keys.tabs[4].label.w.text)
                    checkGroup()
                    assert(not pick('TextBlock','Unseen X'),code)
                    assert(not pick('TextBlock',tr('显示未获得的怪物？','Reveal uncollected monsters?')),code)
                    local caption=pick('ScaleBox').children[1]
                    local width,height=caption.width,caption.height
                    assert(not pick('Button',tr('已关闭','Off')),code)
                    click(tabLabel(4))
                    local fields=V.padOwner().nav.keys
                    for _,id in ipairs({'wantedEnabled','wantedIgnoreLimits','buildMaxPlus'}) do
                        local b=fields['field:'..id][1]
                        assert(b.label.w.text==tr('已关闭','Off') and b.label.w.parent.kind=='ScaleBox',code)
                        assert(b.w.parent.width>=P.buttonWidth(tr('已关闭','Off'),82),code)
                    end
                    assert(fields['field:monsterConsent'][1].label.w.text==tr('已开启','On'),code)
                    -- Training and spoiler consent both default to On. Exercise
                    -- the intended row instead of the first matching caption.
                    assert(fields['field:buildTrain'][1].label.w.text==tr('已开启','On'),code)
                    local consentButton=fields['field:monsterConsent'][1].w
                    consentButton.hover,consentButton.pressed=true,true; V.tick()
                    consentButton.pressed=false; V.tick()
                    assert(V.confirming(),code)
                    click(tr('取消','Cancel')); checkGroup()
                    assert(not pick('TextBlock','Unseen X') and not prefs.wantedEnabled,code)
                    click(tr('已关闭','Off')); assert(not V.confirming() and prefs.wantedEnabled,code)
                    click(tabLabel(1))
                    assert(not pick('Button',tr('已开启','On')),code)
                    checkGroup(); assert(prefs.wantedEnabled and pick('Button','Unseen X'),code)
                    local ranks=assert(V.padOwner().nav.keys.rank)
                    assert(#ranks==10 and ranks[1].label.w.text==tr('全部评级','All ranks'),code)
                    for i,id in ipairs({'X','S','A','B','C','D','E','F','G'}) do
                        assert(ranks[i+1].label.w.text==id,code)
                    end
                    click('G'); assert(not V.selectedId(),code)
                    click('X'); assert(V.selectedId()=='hidden',code)
                    click(tr('重置筛选','Reset filters')); assert(V.padOwner().state.rank=='all',code)
                    caption=pick('ScaleBox').children[1]
                    assert(caption.width==width and caption.height==height,code)
                    do
                        assert(pick('Button',tabLabel(2)),code)
                        local editor=require('build_view')
                        local state,builds,events={},{},{}
                        local db={species={gem=catalog.species.retained},skills={a={name='Gem talent'}},maxPoints={a=100}}
                        local function dispatchBuild(action,id,values)
                            local result,new=editor.action(state,action,id,values,builds,db,{})
                            if result=='save' then builds=new end
                            if result=='refresh' or result=='save' then
                                local model=editor.model(state,{monsters={}},db,{},builds)
                                assert(V.panel(pc,workshop.workspace(model),dispatchBuild))
                            elseif result then events[#events+1]=result end
                        end
                        dispatchBuild('builds')
                        click(tr('新建方案','New build'))
                        assert(pick('Button','Gem') and not state.draft.species,code)
                        do
                            local ui,current=V.padOwner(),V.selectedId()
                            ui.nav.focus=ui.nav.keys['row:'..current][1]
                            assert(V.handlePad('right') and ui.nav.focus.padHint=='buildPick',code)
                            assert(V.handlePad('right') and ui.nav.focus.padHint=='monsterSheet',code)
                            assert(V.handlePad('accept') and V.padOwner().state.model.monsterSheet,code)
                            assert(V.handlePad('back') and not V.padOwner().state.model.monsterSheet,code)
                            assert(V.selectedId()==current and not state.draft.species,code..' changed draft')
                            V.resetPad()
                        end
                        click(tr('选择','Select'))
                        assert(pick('Button','Gem talent') and pick('Button',tr('查看完整技能','View talent details')),code)
                        do
                            local lineage=V.padOwner().state.model.buildHeader.lineage
                            assert(lineage:find(require('build_peak_text')()[6],1,true),code)
                            click(lineage)
                            local picker=V.padOwner().state.model
                            assert(picker.key=='buildPeak' and #picker.rows==12 and state.pickPeak,code)
                            click(tr('取消','Cancel'))
                            assert(state.draft and not state.pickPeak and not builds[1],code)
                        end
                        click(tr('添加技能','Add talent'))
                        assert(pick('Button','−  Gem talent') and not builds[1],code)
                        click('−  Gem talent')
                        assert(#state.draft.skills==0,code)
                        click(tr('添加技能','Add talent')); click(tr('保存方案','Save build'))
                        assert(builds[1] and builds[1].species=='gem',code)
                        do
                            local row=V.padOwner().state.model.rows[1]
                            local remove=row.actions[2]
                            assert(remove.id=='buildDelete' and remove.destructive and remove.shortLabel,code)
                            click(remove.shortLabel)
                            assert(V.confirming() and builds[1],code)
                            V.handlePad('back')
                            assert(not V.confirming() and builds[1],code)
                            V.resetPad()
                            click(remove.shortLabel)
                            click(remove.confirmLabel)
                            assert(not V.confirming() and not builds[1],code)
                            click(tr('新建方案','New build'))
                            click(tr('选择','Select'))
                            click(tr('添加技能','Add talent')); click(tr('保存方案','Save build'))
                        end
                        click(tr('复制方案','Duplicate'))
                        assert(builds[2] and builds[2].skills[1]=='a',code)
                        click(tr('预览制作','Preview builds'))
                        assert(#events==1 and events[1]=='search' and not V.confirming(),code)
                        V.resetPad()
                        V.handlePad('toggle')
                        assert(not state.draft and V.padOwner().nav.focus.listItem,code)
                        V.handlePad('toggle')
                        assert(state.draft.species=='gem' and #state.draft.skills==1,code)
                        V.handlePad('toggle')
                        assert(#state.draft.skills==0 and #builds[2].skills==1,code)
                        V.handlePad('toggle')
                        assert(#state.draft.skills==1 and #events==1,code)
                        V.resetPad()
                        -- Team rows below the four editable slots share one scroll view.
                        local names=require('local_names')
                        for id,n in pairs(names.species) do db.species[id]={name=n,rank='S'} end
                        for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
                        do
                            local b=require('build_teams').apply('team-scout',db)[1]
                            local m={id='01',kind=b.species,plus=85,level=100,skills={},
                                baseStats={100,100,100,100,100,200},size='S',personality='冷静',
                                parents={'スライム','ピッキー'},
                                grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'}}
                            for j,id in ipairs(b.skills) do m.skills[j]={id=id} end
                            local raw={monsters={m}}
                            local report,p=require('build_planner').report({b},raw,db,nil,{buildMaxPlus=true})
                            local model=editor.model({slot=1},raw,db,{},{b},report,p)
                            assert(V.panel(pc,workshop.workspace(model),dispatchBuild))
                            local check=model.rows[1].card.growth
                            local menus=require("build_browser").words()
                            local original=V.padOwner()
                            click(menus[2])
                            assert(V.padOwner()==original and V.padOwner().state.buildSection==2,code)
                            assert(pick('TextBlock',model.rows[1].card.lineageGoal),code..' no pedigree in growth tab')
                            assert(pick('TextBlock',model.rows[1].overview.target),code..' missing target in growth tab')
                            assert(pick('TextBlock',model.rows[1].overview.nature..' (+200)'),code..' missing nature bonus')
                            assert(pick('TextBlock',check.headers[4]),code..' missing Lv.100 comparison')
                            assert(pick('TextBlock',tostring(check.growth.rows[6].seeds)),code..' missing seed cost')
                            assert(pick('TextBlock','10/10'),code..' missing bloodline')
                            click(menus[1])
                            local counts=require('synthesis_count')
                            local done=counts.label(0,false,true)
                            local slot=model.rows[1]
                            assert(slot.remaining==0 and slot.estimate==done,code..' wrong completed count')
                            assert(find(pick('Button',slot.label),'TextBlock',counts.short(slot)),code..' missing row count')
                            assert(pick('TextBlock',done),code..' completed count not rendered')
                            local controls=V.padOwner().nav.keys.details
                            local scroll=V.padOwner().detailScroll
                            assert(slot.overview.locked and pick('TextBlock',slot.overview.target),code..' missing slot target')
                            assert(pick('TextBlock',slot.overview.text),code..' missing next step')
                            for i,id in ipairs({'buildCopy','buildDelete','openItems','buildPlan','buildLineage','monsterSheet'}) do
                                assert(controls[i].padHint==id,code..' wrong action '..id)
                                assert((i<=2 and controls[i].padScroll==scroll) or
                                    (i>2 and not controls[i].padScroll),code..' wrong scroll owner '..id)
                            end
                            assert(not pick('TextBlock',slot.card.goal),code..' duplicate goal in overview')
                            for _,t in ipairs(slot.sections[1].talents) do
                                assert(pick('Button',t.text),code..' missing talent link')
                            end
                            local tree=require('build_tree').guide(raw,db,{},b,1,report[1],p)
                            assert(V.openGuide(tree) and pick('TextBlock',done),code..' missing plan count')
                            assert(V.handlePad('back') and pick('TextBlock',done),code..' lost estimate on back')
                            -- Unknown, lower bound, and zero must be visibly distinct.
                            local wait=editor.model({slot=1},{monsters={}},db,{},{b})
                            assert(V.panel(pc,workshop.workspace(wait),dispatchBuild))
                            assert(pick('TextBlock',counts.label(nil,false,false)),code..' missing scan cue')
                            local delayed=editor.model({slot=1},raw,db,{},{b},{{pendingDex=true,status='Waiting'}},{})
                            assert(V.panel(pc,workshop.workspace(delayed),dispatchBuild))
                            assert(pick('TextBlock',counts.label(1,true,true)),code..' missing minimum count')
                        end
                        dispatchBuild('builds')
                        local title=tr('玛达恩特速刷','Magic Burst speed farm')
                        local apply=tr('套用队伍','Apply team')
                        click(title); assert(pick('Button',apply) and builds[1].species=='gem',code)
                        do
                            local copy=require('monster_effects').copy(code)
                            assert(pick('Button',copy.title),code..' sheet button')
                            local team=V.padOwner().state.model.rows[5]
                            assert(team.id=='team-daily')
                            local menus=require('build_browser').words()
                            local original=V.padOwner()
                            for i=2,5 do
                                local section=team.sections[i]
                                assert(pick('Button',section.label),code..' missing member')
                                click(section.label)
                                assert(not V.confirming() and V.padOwner()==original and V.padOwner().state.inspectMember==i-1)
                                for _,stat in ipairs(section.card.stats) do
                                    assert(pick('TextBlock',stat.label) and pick('TextBlock',tostring(stat.value)),code..' missing '..stat.label)
                                end
                                click(menus[2])
                                assert(section.buildSources[1].text==section.card.goal,code..' changed team goal')
                                assert(pick('TextBlock',section.card.lineageGoal),code..' missing lineage')
                                assert(pick('TextBlock',section.card.size),code..' missing target size')
                                click(menus[3])
                                assert(pick('TextBlock',section.accessory.traits),code..' missing gear')
                                click(copy.title)
                                assert(V.padOwner().state.model.monsterSheet and #V.padOwner().state.model.rows==1,code)
                                assert(V.padOwner().state.model.rows[1].portraitKind==section.portraitKind)
                                assert(V.guideKey(nil,true) and V.padOwner().state.buildSection==3,code)
                                click(menus[4])
                                original=V.padOwner()
                            end
                            click(copy.title)
                            local owner=V.padOwner()
                            assert(owner.state.model.monsterSheet and #owner.state.model.rows==4,code..' no report')
                            assert(pick('TextBlock',copy.caption),code..' no caption')
                            local last=owner.state.model.rows[4]
                            click(last.label)
                            local sections=last.sections
                            assert(pick('TextBlock',sections[2].traits[1].effect),code..' no trait text')
                            assert(pick('TextBlock',tostring(sections[1].sum.value)),code..' no sum')
                            assert(V.guideKey(nil,true),code)
                            assert(V.selectedId()=='team-daily' and pick('Button',apply),code..' lost focus')
                        end
                        do
                            local current=V.padOwner()
                            local b=current.memberButtons[2]
                            assert(b.teamMember.team=='team-daily' and b.teamMember.member==2)
                            b.w.hover,b.w.pressed=true,true; V.tick()
                            b.w.pressed=false; V.tick()
                            assert(not V.confirming() and V.padOwner()==current and current.state.inspectMember==2,code)
                            assert(pick('Button',require('build_browser').words()[6]..' #1'),code)
                            click(require('build_browser').words()[4])
                            assert(not V.confirming() and builds[1].species=='gem')
                            click(title)
                            V.handlePad('left')
                            assert(V.padOwner().nav.focus.teamMember.member==4,code..' pad member')
                            V.handlePad('accept')
                            assert(not V.confirming() and V.padOwner().state.inspectMember==4,code)
                            V.handlePad('back')
                            assert(not V.padOwner().state.inspectMember and pick('Button',apply),code..' did not return to team')
                            assert(V.padOwner().nav.focus.teamMember.member==4,code..' lost portrait focus')
                            V.resetPad()
                            do
                                local snapshot=builds
                                local buttons=require('build_browser').words()
                                for _,slot in ipairs({2,3}) do
                                    click(title)
                                    click(V.padOwner().state.model.rows[5].sections[2].label)
                                    assert(builds==snapshot and not V.confirming(),code..' changed on inspection')
                                    click(buttons[slot==2 and 6 or 5]..' #'..slot)
                                    assert(builds[slot].species=='ロックちょう' and builds[1].species=='gem',code)
                                    assert(not V.confirming(),code)
                                    builds=snapshot
                                    dispatchBuild('builds')
                                end
                                click(title)
                            end
                            if code=='en' then
                                -- UMG capture remains on the source, so the slot uses
                                -- painted geometry even when it never receives hover.
                                local device=require('pad_input')
                                local savedReader,physical=device.pointer,0
                                device.pointer=function() return physical end
                                local savedPos,mouseX,mouseY=props.GetMousePositionOnViewport
                                function props:GetMousePositionOnViewport() return {X=mouseX,Y=mouseY} end
                                local target=V.padOwner().memberTargets[3]
                                function props:GetCachedGeometry() return self end
                                function props:GetLocalSize(g) return {X=60,Y=26} end
                                function props:LocalToAbsolute(g,p) return {X=100+p.X*2,Y=60+p.Y*2} end
                                function props:AbsoluteToLocal(g,p)
                                    if g==target then return {X=(p.X-300)/2,Y=(p.Y-260)/2} end
                                    return {X=-1,Y=-1}
                                end
                                local face=V.padOwner().memberButtons[1].w
                                mouseX,mouseY=400,320
                                V.tick()
                                physical,face.hover,face.pressed=1,true,true
                                V.tick()
                                mouseX,mouseY=110,110
                                V.tick()
                                assert(V.padOwner().dropSlot==3,code..' wrong drag destination')
                                physical,face.hover,face.pressed=0,false,false
                                V.tick()
                                assert(not V.confirming() and builds[3] and #builds[3].skills==3)
                                assert(builds[1].species=='gem' and builds[2].species=='gem' and not builds[4])
                                local bird=builds[3].species
                                V.tick()
                                local function drag(entry,n,release)
                                    V.tick()
                                    local u=V.padOwner()
                                    target=u.memberTargets[n]
                                    local w=entry.latch or entry.w
                                    mouseX,mouseY=400,320
                                    physical,w.hover,w.pressed=1,true,true
                                    V.tick()
                                    mouseX,mouseY=110,110
                                    V.tick()
                                    assert(u.dragPreview and u.dragPreview.visible and u.dragPreview.source==entry.dragSource)
                                    assert(u.dragPreview.root.visibility==3 and (not u.card or not u.card.visible))
                                    physical,w.hover,w.pressed=release or 0,false,false
                                    V.tick()
                                    if entry.latch then w.checked=true end
                                    physical=0
                                    V.tick()
                                    if entry.dragSource.whole and n>0 and not release then
                                        assert(V.confirming() and pick('Button',apply),'team drop missing overwrite review')
                                        click(tr('取消','Cancel'))
                                        V.tick()
                                    else
                                        assert(not V.confirming(),'drag unexpectedly opened slot picker')
                                    end
                                end
                                local function header(n)
                                    for _,entry in ipairs(V.padOwner().dragSources) do
                                        if entry.dragSource.from==n then return entry end
                                    end
                                    error('missing drag source #'..n)
                                end
                                drag(header(3),1)
                                assert(builds[1].species==bird and builds[3].species=='gem')
                                local beforeTeamDrop=builds
                                drag(V.padOwner().visibleRows['team-daily'],0)
                                drag(V.padOwner().visibleRows['team-daily'],1)
                                assert(builds==beforeTeamDrop,'cancelled team drop wrote to settings')
                                drag(V.padOwner().visibleRows[1],4)
                                assert(not builds[1] and builds[4].species==bird)
                                local same=builds
                                drag(header(4),4)
                                drag(header(4),0)
                                drag(header(4),2,-1)
                                assert(builds==same,'cancelled drag wrote to settings')
                                drag(header(3),1)
                                click(tr('共斗','Co-op'))
                                V.padOwner().listScroll:SetScrollOffset(87)
                                drag(V.padOwner().memberButtons[2],4)
                                assert(builds[4].species=='スライムジョーカー' and not builds[3])
                                assert(V.padOwner().state.facet=='coop' and V.padOwner().listScroll:GetScrollOffset()==87)
                                click(tr('全部','All'))
                                assert(builds[1].species=='gem' and builds[2].species=='gem' and #events==1)
                                -- Native Slate captures on the transparent checkbox. The
                                -- filtered slots are hidden but the fixed bar stays live.
                                props.AddChildToOverlay=props.AddChild
                                function props:SetHorizontalAlignment(n) self.align=n end
                                function props:SetClickMethod(n) self.method=n end
                                function props:SetRenderOpacity(n) self.opacity=n end
                                pick('EditableTextBox',''):SetText(title)
                                click(tr('搜索','Search'))
                                local filtered=V.padOwner()
                                assert(filtered.memberButtons[1].latch and not filtered.visibleRows[1])
                                drag(filtered.memberButtons[1],0)
                                assert(filtered==V.padOwner() and not builds[3])
                                drag(filtered.memberButtons[1],3)
                                assert(builds[3].species==bird and V.padOwner().state.query==title)
                                assert(pick('EditableTextBox',title) and not V.padOwner().visibleRows[1])
                                drag(header(4),3)
                                assert(builds[4].species==bird and builds[3].species=='スライムジョーカー')
                                props.AddChildToOverlay,props.SetHorizontalAlignment,props.SetClickMethod=nil,nil,nil
                                props.SetRenderOpacity=nil
                                dispatchBuild('builds')
                                click(tr('清空','Clear'))
                                props.GetMousePositionOnViewport=savedPos
                                device.pointer=savedReader
                                props.GetCachedGeometry,props.GetLocalSize=nil,nil
                                props.LocalToAbsolute,props.AbsoluteToLocal=nil,nil
                            end
                            click(title)
                        end
                        local list=V.padOwner().listScroll
                        local detail=V.padOwner().detailScroll
                        click(title)
                        assert(V.padOwner().detailScroll==detail,code..' repeated selection rebuilt the pane')
                        local tips={}
                        for _,r in ipairs(editor.model(state,{monsters={}},db,{},builds).rows) do
                            if r.team then tips[r.id]=r.sections[1].text end
                        end
                        assert(pick('TextBlock',tips['team-daily']),code..' daily tips')
                        local crown=require('team_accessories').get('daily',1)
                        local menus=require('build_browser').words()
                        click(V.padOwner().state.model.rows[5].sections[2].label)
                        click(menus[3])
                        assert(pick('TextBlock',crown.title..'  ·  '..crown.bonus),code..' accessory')
                        assert(pick('TextBlock',crown.traits) and pick('TextBlock',crown.note),code..' accessory traits')
                        click(names.species['カンダタ'])
                        assert(not pick('TextBlock',crown.note),code..' stale accessory')
                        assert(V.padOwner().listScroll==list and V.padOwner().detailScroll~=detail,code..' unstable list')
                        assert(pick('TextBlock',tips['team-kandar']) and not pick('TextBlock',tips['team-daily']),code)
                        assert(builds[1].species=='gem' and not V.confirming(),code)
                        local guide,favorites=require('team_guide'),require('team_favorites')
                        local open,toggle=guide.open,favorites.toggle
                        local visits,marks={},{}
                        guide.open=function(url) visits[#visits+1]=url; return true end
                        favorites.toggle=function(_,id) marks[id]=not marks[id] or nil; return marks end
                        click(tr('法师','Mages'))
                        assert(not pick('Button',names.species['カンダタ']) and pick('Button',title))
                        pick('EditableTextBox',''):SetText(names.species['ゾーマ'])
                        click(tr('搜索','Search'))
                        assert(not pick('Button',title) and pick('TextBlock',tips['team-arena']),code)
                        click(tr('收藏队伍','Star team'))
                        click(tr('收藏','Favorites'))
                        assert(not visits[1] and marks['team-arena'] and pick('TextBlock',tips['team-arena']),code)
                        click(tr('日文攻略','JP guide')..' · GameWith')
                        assert(#visits==1 and visits[1]=='https://gamewith.jp/monsters4/592142',code)
                        local beforeUrl=V.padOwner()
                        beforeUrl.detailScroll:SetScrollOffset(99)
                        click('https://gamewith.jp/monsters4/592142')
                        assert(V.padOwner()==beforeUrl and beforeUrl.detailScroll:GetScrollOffset()==99,code..' guide moved panel')
                        assert(#visits==2 and visits[2]==visits[1] and builds[1].species=='gem',code)
                        V.handlePad('right'); V.handlePad('down')
                        assert(V.padOwner().nav.focus.padRow.key=='inspect1',code..' first member')
                        V.handlePad('accept')
                        assert(V.padOwner().state.inspectMember==1 and not V.confirming(),code)
                        V.handlePad('down');V.handlePad('right');V.handlePad('accept')
                        assert(V.padOwner().state.buildSection==2 and not V.confirming(),code..' lineage tab')
                        V.handlePad('back')
                        assert(V.padOwner().nav.focus.padRow.key=='inspect1' and not V.padOwner().state.inspectMember,code)
                        V.handlePad('down')
                        local talent=V.padOwner().nav.focus
                        assert(talent.padHint.skill and talent.padScroll==V.padOwner().detailScroll,code..' team talent focus')
                        V.handlePad('accept')
                        assert(V.padOwner().state.model.screen=='eligibility',code..' team talent details')
                        V.handlePad('back')
                        assert(V.padOwner().nav.focus.padHint.skill==talent.padHint.skill and builds[1].species=='gem',code)
                        for i=1,13 do
                            if V.padOwner().nav.focus.padRow.key=='teamGuideUrl' then break end
                            V.handlePad('down')
                        end
                        local guideLink=V.padOwner().nav.focus
                        assert(guideLink.padRow.key=='teamGuideUrl' and guideLink.padScroll==V.padOwner().detailScroll,code)
                        V.handlePad('accept')
                        assert(#visits==3 and visits[3]==visits[1] and marks['team-arena'],code)
                        V.resetPad()
                        click(tr('取消收藏','Unstar'))
                        assert(not pick('Button',apply) and not marks['team-arena'] and builds[1].species=='gem',code)
                        click(tr('清空','Clear'))
                        assert(pick('Button',title) and not V.confirming(),code)
                        guide.open,favorites.toggle=open,toggle
                        click(title)
                        click(apply); assert(V.confirming(),code)
                        click(tr('取消','Cancel')); assert(builds[1].species=='gem')
                        click(apply); click(apply)
                        assert(builds[1].species=='ロックちょう' and builds[4].species=='ゴールデンスライム',code)
                        do
                            local metal='#3   '..names.species['メタルスライム']
                            click(metal)
                            assert(pick('TextBlock','700') and pick('TextBlock','1110'),code..' species caps')
                            assert(pick('TextBlock',require('team_roles').reason('team-daily',3)),code..' role')
                            assert(pick('TextBlock',require('team_accessories').get('daily',3).traits),code..' slot accessory')
                            V.padOwner().detailScroll:SetScrollOffset(77)
                            assert(V.openGuide())
                            V.padOwner().state.dispatch('back')
                            assert(V.padOwner().detailScroll:GetScrollOffset()==77,code..' detail position lost')
                            click('#1   '..names.species['ロックちょう'])
                            assert(V.padOwner().detailScroll:GetScrollOffset()==0,code..' inherited detail offset')
                        end
                        assert(#events==1 and not V.confirming(),code)
                        -- Moving down selects every intermediate row. The pad must
                        -- reach Apply without passing over a different preset.
                        for i=1,4 do V.handlePad('down') end
                        assert(V.padOwner().state.selected=='team-daily',code..' first team')
                        assert(pick('TextBlock',tips['team-daily']),code..' pad tips')
                        V.handlePad('right')
                        assert(V.padOwner().nav.focus.padHint=='buildApplyTeam',code..' team details')
                        V.handlePad('right')
                        assert(V.padOwner().nav.focus.padHint=='buildTeamFavorite',code..' team star')
                        assert(V.navigate('down') and V.padOwner().state.selected=='team-sustain')
                        assert(not V.padOwner().padPainted and V.padOwner().nav.focus.listItem)
                        V.handlePad('up'); V.handlePad('right'); V.handlePad('right')
                        click(title)
                        assert(V.padOwner().nav.focus.listItem)
                        V.handlePad('right'); V.handlePad('right')
                        V.handlePad('right')
                        assert(V.padOwner().nav.focus.padHint=='buildTeamGuide',code..' team guide')
                        V.handlePad('left'); V.handlePad('left')
                        V.handlePad('left')
                        assert(V.padOwner().nav.focus.padRow.key=='row:team-daily',code..' team list')
                        V.handlePad('down'); V.handlePad('toggle')
                        assert(V.confirming() and V.padOwner().nav.focus.padCol==1,code..' safe replacement')
                        V.handlePad('accept')
                        assert(not V.confirming() and builds[2].species=='スライムジョーカー',code..' keep team')
                        V.handlePad('toggle'); V.handlePad('right'); V.handlePad('accept')
                        assert(not V.confirming() and builds[2].species=='タイムマスター',code..' apply selected team')
                        builds={}
                        dispatchBuild('builds')
                        for i=1,4 do V.handlePad('down') end
                        V.handlePad('toggle')
                        assert(builds[1].species=='ロックちょう' and not V.confirming(),code..' apply from empty')
                        assert(V.padOwner().nav.focus.padRow.key=='row:1' and V.padOwner().state.selected==1,code..' team focus')
                        V.handlePad('toggle')
                        assert(state.draft and state.draft.species=='ロックちょう',code..' edit applied team')
                        V.resetPad()
                    end
                    local selected
                    local model=workshop.workspace(workshop.settings({
                        minLevel=30,maxPlus=10,maxPointGap=50,protectFavorite=true,protectTeam=true}))
                    do
                        local oldWindow=P.window
                        for _,size in ipairs({{920,560},{1050,580},{760,440}}) do
                            P.window=function(state,rect,...)
                                return oldWindow(state,{width=size[1],height=size[2]},...)
                            end
                            assert(V.panel(pc,model,function() end))
                            local owner=V.padOwner()
                            local split=owner.width>=920 and owner.height>=535
                            local function verify()
                                local ui=V.padOwner()
                                assert(not not ui.splitRules==split,code..' rule split threshold')
                                if not split then return end
                                local content=ui.listScroll.children[1].children
                                local offset=ui.state.rulePage=='priorities' and ui.state.model.prioritySwitches and 2 or 1
                                local deck=assert(content[offset],code..' missing rule columns')
                                assert(deck.kind=='HorizontalBox' and #deck.children==2,code..' inconsistent rule layout')
                                return deck.children[1].Slot.size.Value
                            end
                            local ratio=verify()
                            click(tr('合成优先级','Synthesis priorities'))
                            assert(verify()==ratio,code..' rule divider moved')
                            click(tr('亲本筛选','Parent filters'))
                            assert(verify()==ratio,code..' parent divider moved')
                        end
                        P.window=oldWindow
                    end
                    assert(V.panel(pc,model,function(id,_,values)
                        if id=='applySettings' then selected=values end
                    end))
                    for i,tab in ipairs(model.tabs) do
                        local caption=V.padOwner().nav.keys.tabs[i].label.w.text
                        assert((caption==tab.label or caption==tab.shortLabel) and pick('Button',caption),code..' tab '..tab.id)
                    end
                    local close=tr('关闭','Close')
                    local closer=pick('Button',close)
                    assert(closer.parent.width>=32,code..' close hit target')
                    local locale=require('synth_locale')
                    local function checkHistory(key)
                        local name=tr('上次批次','Last batch')
                        local history=pick('Button',name)
                        if history then
                            assert(find(history,'TextBlock',key),code..' missing history key')
                        else
                            assert(pick('Button',key..'  '..name),code..' missing history label')
                        end
                    end
                    checkHistory('F5')
                    assert(V.coverForHub(true))
                    locale.setKeys('F1','Num 2')
                    assert(V.coverForHub(false))
                    checkHistory('Num 2')
                    assert(V.coverForHub(true))
                    locale.setKeys('F6','F5')
                    assert(V.coverForHub(false))
                    V.tick()
                    click(tr('不限','Any'))
                    click(tr('合成优先级','Synthesis priorities'))
                    assert(pick('Button','2. '..tr('强化等级','Enhancement')),code)
                    click(tr('下移','Move down'))
                    local guide=require('workshop_guide')
                    click(guide.button())
                    assert(V.selectedId()=='rules' and not V.reviewBatch() and not V.openGuide(),code)
                    assertBackgroundBlocked()
                    Key={PAGE_UP=33,PAGE_DOWN=34,F7=7}
                    assert(V.guideKey(9) and V.selectedId()=='rules' and not selected,code)
                    assert(V.guideKey(34) and V.selectedId()=='goals',code)
                    assert(V.guideKey(33) and V.selectedId()=='rules',code)
                    assert(V.guideKey(8,true) and not V.guideKey(8,true),code)
                    assert(pick('Button',tr('下移','Move down')) and not selected,code)
                    click(tr('亲本筛选','Parent filters'))
                    assert(pick('EditableTextBox',tr('不限','Any')),code)
                    click(tr('合成优先级','Synthesis priorities'))
                    click(tr('重新搜索','Search again'))
                    assert(selected and selected.maxPointGap==-1 and selected.priorities[1]=='enhancement' and selected.protectTeam and selected.protectFavorite,code)
                    local trees={{id='q',name='Q'},{id='r',name='R'},{id='s',name='S'}}
                    local picker=require('target_picker').new(trees)
                    local db,raw,index={skills={q=trees[1],r=trees[2],s=trees[3]}},{monsters={}},{caps={q=150,r=199,s=200}}
                    local goal=workshop.workspace(require('goal_view').build(picker,raw,db,index))
                    local cb=function() end
                    local function checkCostFilter()
                        local owner=V.padOwner()
                        local list,query,slot=owner.listViewport,owner.query,owner.slot
                        click('Q')
                        local fields,buttons=#owner.group.fields,#owner.group.buttons
                        for i=1,3 do
                            click('R')
                            assert(V.selectedId()=='r',code)
                            click('Q')
                            assert(V.selectedId()=='q' and V.padOwner()==owner,code..' skill list replaced')
                            assert(owner.listViewport==list and owner.query==query and owner.slot==slot,code)
                            assert(#owner.group.fields==fields and #owner.group.buttons==buttons,code..' stale detail controls')
                        end
                        click(tr('200 SP 起','200+ SP'))
                        assert(V.selectedId()=='s' and pick('Button','S') and not pick('Button','R') and not pick('Button','Q'),code)
                        click(tr('不限 SP','Any SP'))
                        assert(pick('Button','R') and pick('Button','Q'),code)
                    end
                    assert(V.panel(pc,goal,cb))
                    checkCostFilter()
                    pick('EditableTextBox',''):SetText('Q'); click(tr('搜索','Search'))
                    assert(V.selectedId()=='q' and pick('Button',tr('按此目标预览','Preview this goal')),code)
                    local reserve=workshop.workspace(require('reserve_view').list(trees,raw,{thresholds={q=1}},index))
                    assert(V.panel(pc,reserve,cb))
                    checkCostFilter()
                    local minimum=tr('预留','Minimum')
                    local head=assert(find(V.padOwner().listColumn,'TextBlock',minimum))
                    assert(head.parent.kind=='ScaleBox',code..' reserve column overflow guard')
                    assert(head.parent.parent.width>=P.buttonWidth(minimum,56),code..' reserve column width')
                    click(tr('已设预留','With reserves'))
                    assert(pick('Button','Q'),code)
                    assertBackgroundBlocked()
                    local steps=workshop.workspace(workshop.steps({lines={'Q','P1','P2','P3','P4'},
                        ownedStart=3,materialStart=4,followStart=5,reserved={a=true}},true),true)
                    assert(V.panel(pc,steps,cb))
                    for i=1,4 do assert(pick('TextBlock','P'..i),code) end
                    local scroll=pick('TextBlock','P1')
                    while scroll and scroll.kind~='ScrollBox' do scroll=scroll.parent end
                    assert(scroll)
                    assert(V.navigate('down') and scroll:GetScrollOffset()>0,code)
                    assert(V.navigate('up') and scroll:GetScrollOffset()==0,code)
                    scroll:SetScrollOffset(78)
                    assert(V.openGuide() and V.guideKey(nil,true),code)
                    assert(V.padOwner().reportScroll:GetScrollOffset()==78,code)
                    assert(pick('Button',steps.actions[1].label) and not V.reviewBatch(),code)
                    assert(V.reviewRelease() and V.confirming(),code)
                    assert(pick('Button',steps.actions[2].label) and not pick('Button',tr('确认并开始合成','Start synthesis')),code)
                    assert(V.backFromConfirmation() and not V.confirming(),code)
                    assert(V.padOwner().reportScroll:GetScrollOffset()==78,code)
                    local locked=workshop.workspace(workshop.materials(raw,db,{targets={'q','z'},byTarget={q={},z={}}}))
                    assert(V.panel(pc,locked,cb))
                    local locks=V.padOwner()
                    locks.detailScroll:SetScrollOffset(20)
                    click(locked.rows[2].label)
                    assert(V.padOwner()==locks and V.selectedId()=='z' and locks.detailScroll:GetScrollOffset()==0,code)
                    assert(V.navigate('up') and V.padOwner()==locks and V.selectedId()=='q',code)
                    click(locked.rows[2].label)
                    assert(V.reviewRelease() and V.confirming(),code)
                    assert(V.padOwner().state.confirm.rowId=='z',code)
                    assert(V.backFromConfirmation() and not V.confirming(),code)
                    local changes={increases={{id='z',name='Z',count=1,cap=200,added=1,removed=0,contributions={}}},decreases={}}
                    local batch={id='all',label=tr('核对所选配对','Review selected pairs'),confirmTitle=tr('核对批量合成','Review batch'),
                        confirmLabel=tr('确认并开始合成','Confirm and start synthesis'),cancelLabel=tr('返回预览','Back to preview'),
                        confirmText=string.rep(tr('合成优先级','Synthesis priorities')..' ',24),destructive=true,skillChanges=changes}
                    local approvals=0
                    assert(V.panel(pc,workshop.workspace({screen='preview',rows={},actions={batch}}),
                        function(id) if id=='all' then approvals=approvals+1 end end))
                    assert(V.reviewBatch() and V.confirming() and not V.openGuide())
                    local back=tr('返回预览','Back to preview')
                    assert(pick('Button',back).parent.width>=P.buttonWidth(back),code..' review back width')
                    local helper=assert(pick('TextBlock',tr('点击技能查看配对','Select a talent to see its pairs')))
                    assert(helper.wrap and helper.Slot.size.SizeRule==1,code..' wrapping hint')
                    click('Z')
                    assert(V.backFromConfirmation() and V.confirming() and approvals==0,code)
                    assert(V.backFromConfirmation() and not V.confirming() and approvals==0,code)
                    assert(V.reviewBatch()); click(tr('确认并开始合成','Confirm and start synthesis'))
                    assert(approvals==1 and not V.confirming(),code)
                    -- Use actual registered actions in each locale. The review
                    -- shortcut cannot commit, even if repeated on the modal.
                    local sampler=require('pad_input').new()
                    local time,sample=0,nil
                    sampler.adapter={poll=function() return sample end}
                    local masks={up=1,down=2,left=4,right=8,review=16,guide=32,
                        prevTab=256,nextTab=512,accept=4096,back=8192,toggle=16384,hint=32768}
                    local function padFrame(event,gap,connected)
                        time=time+(gap or 16)
                        sample={ms=time,slot=0,connected=connected~=false,foreground=true,
                            mask=masks[event] or 0,lt=event=='prevSub' and 240 or 0,
                            rt=event=='nextSub' and 240 or 0,lx=0,ly=0,rx=0,
                            ry=event=='scrollDown' and -28000 or event=='scrollUp' and 28000 or 0}
                        local action=sampler:step(sampler:poll(),'panel')
                        if action then
                            assert(V.padOwner() and V.handlePad(action,sampler),code..' '..action)
                        end
                        return action
                    end
                    local function pad(event)
                        assert(not padFrame(nil,100),code)
                        local onPress=padFrame(event)
                        local onRelease=padFrame(nil)
                        assert((onPress or onRelease)==event and not (onPress and onRelease),code..' '..event)
                    end
                    pad('review'); pad('up'); pad('up')
                    assert(V.padOwner().nav.focus.padRow.key=='reviewCost',code)
                    pad('right'); pad('right'); pad('right'); pad('accept')
                    assert(V.padOwner().state.reviewMinCost==200 and pick('Button','Z') and approvals==1,code)
                    pad('back')
                    pad('review'); pad('review'); pad('accept')
                    assert(approvals==1 and not V.confirming(),code..' safe default')
                    pad('review'); pad('up'); pad('accept')
                    assert(V.confirming() and V.padOwner().state.confirm.skill==changes.increases[1],code)
                    pad('back'); pad('right')
                    assert(not padFrame('accept',100) and not padFrame(nil,16,false))
                    V.resetPad()
                    assert(not padFrame('accept') and not padFrame(nil))
                    pad('accept')
                    assert(approvals==1 and V.confirming() and V.padOwner().nav.focus.padCol==1,code)
                    pad('accept')
                    assert(approvals==1 and not V.confirming(),code..' cancel after disconnect')
                    pad('review'); pad('right'); pad('accept')
                    assert(approvals==2 and not V.confirming(),code)
                    V.resetPad()
                    checkFonts(current.WidgetTree.RootWidget)
                    do
                        function props:GetCachedGeometry() return {Y=230} end
                        function props:GetLocalSize(g) return g end
                        local m={screen='wanted',key='pager-'..code,queryable=true,rows={},
                            columns={{label='Name'},{label='Rank',width=55}}}
                        for i=1,17 do m.rows[i]={id=i,label='monster '..i,cells={{text='S'}}} end
                        assert(V.panel(pc,workshop.workspace(m),cb))
                        for i=1,8 do V.tick() end
                        local prev,nextPage=tr('上一页','Previous'),tr('下一页','Next')
                        for _,i in ipairs({1,8,15,8,1}) do
                            if i~=V.selectedId() then click(i>V.selectedId() and nextPage or prev) end
                            for j=1,8 do V.tick() end
                            assert(V.selectedId()==i and pageRow('monster '..i),code..' pager bounced')
                            assert(not pick('Button','monster '..(i+7)),code..' overflowing row')
                            local line=pageRow('monster '..i)
                            while line and line.kind~='HorizontalBox' do line=line.parent end
                            assert(line and line.Slot.size.SizeRule==1,code..' list row overlaps the pager')
                        end
                    end
                    do
                        local measured=0
                        function props:GetCachedGeometry() return {Y=327} end
                        function props:GetLocalSize(geo) measured=measured+1; return geo end
                        local pairsModel={screen='preview',rows={},fitPairs=true,planKey={}}
                        local counts={total=225,eligible=37,level=158,team=8,favorite=6,maxed=5,
                            maxPlus=7,trees=2,locked=1,other=1,atLevel=67,minLevel=40,plusCap=90,gap=150}
                        local eligible={}
                        for i=1,37 do eligible[i]={} end
                        local sample=workshop.preview({search={filterCounts=counts,eligible=eligible},
                            scope={mode='all',base={}},rows={}})
                        pairsModel.metrics=sample.metrics
                        local report=sample.metrics[1].report
                        assert(#report.sections==3 and report.sections[1].label:find('40.*67')
                            and report.sections[1].text:find('225.*37')
                            and report.sections[3].label:find('150',1,true),code)
                        assert(select(2,report.sections[2].text:gsub(string.char(10),''))==7,code)
                        for i=1,53 do pairsModel.rows[i]={id=i,label='pair '..i,parents='A × B'} end
                        assert(V.panel(pc,workshop.workspace(pairsModel),cb))
                        local settled=V.padOwner()
                        assert(settled.state.pageCapacity==8,code..' preview capacity wrong on first paint')
                        for i=1,55 do V.tick() end
                        assert(measured==1 and pick('Button','pair 8') and not pick('Button','pair 9'),code)
                        click('pair 7')
                        assert(V.padOwner()==settled and V.selectedId()==7,code)
                        settled.detailScroll:SetScrollOffset(62)
                        assert(V.panel(pc,workshop.workspace(pairsModel),cb))
                        assert(V.padOwner().detailScroll:GetScrollOffset()==62,code)
                        click(guide.button())
                        assert(V.selectedId()=='start',code)
                        click('F8  '..tr('返回','Back'))
                        assert(V.selectedId()==7 and pick('Button','pair 8'),code)
                        assert(V.padOwner().detailScroll:GetScrollOffset()==62,code)
                        click(sample.metrics[1].value..'  '..tr('详情','Details'))
                        assert(pick('TextBlock',report.title) and pick('TextBlock',report.sections[2].text),code)
                        assert(not V.reviewBatch() and V.guideKey(34),code)
                        click('F8  '..tr('返回','Back'))
                        assert(V.selectedId()==7 and pick('Button','pair 8'),code)
                        pairsModel.rows={{id='short',label='short pair',parents='A × B'}}
                        assert(V.panel(pc,workshop.workspace(pairsModel),cb))
                        assert(pick('TextBlock','A × B'),code)
                        local calls={}
                        V.startPad()
                        local function dispatch(id,row) calls[#calls+1]={id,row} end
                        local demo={screen='preview',metrics=sample.metrics,rows={
                            {id='first',label='First',parents='A × B'},
                            {id='second',label='Second',parents='C × D',actions={{id='toggle',label='Toggle'}}}}}
                        assert(V.panel(pc,workshop.workspace(demo),dispatch))
                        assert(V.padOwner().padActive)
                        pad('up')
                        assert(V.padOwner().nav.focus.padHint=='eligibility',code)
                        pad('accept')
                        assert(V.padOwner().state.model.screen=='eligibility',code)
                        pad('scrollDown'); assert(V.padOwner().reportScroll:GetScrollOffset()>0,code)
                        pad('back')
                        assert(V.selectedId()=='first' and #calls==0,code)
                        assert(V.padOwner().nav.focus.padHint=='eligibility',code)
                        pad('down'); assert(V.selectedId()=='first',code)
                        pad('down'); assert(V.selectedId()=='second',code)
                        pad('hint'); assert(V.padOwner().padTip and V.padOwner().card.visible)
                        pad('back'); assert(not V.padOwner().padTip and not V.padOwner().card.visible)
                        pad('toggle'); assert(calls[#calls][1]=='toggle' and calls[#calls][2]=='second',code)
                        pad('guide'); assert(V.selectedId()=='start')
                        local guideOwner=V.padOwner()
                        pad('down'); assert(V.selectedId()~='start')
                        assert(V.padOwner()==guideOwner,code)
                        pad('scrollDown'); assert(V.padOwner().detailScroll:GetScrollOffset()>0)
                        pad('back'); assert(V.selectedId()=='second')
                        pad('nextTab'); assert(calls[#calls][1]=='settings')
                        assert(V.panel(pc,workshop.workspace(workshop.settings({maxPlus=98,protectFavorite=true,protectTeam=true})),dispatch))
                        pad('down')
                        local owner=V.padOwner()
                        local maxRow=assert(owner.nav.keys['field:maxPlus'])
                        local maxToggle=maxRow[4]
                        assert(maxToggle.w.kind=='CheckBox' and maxToggle.padScroll==owner.listScroll and not maxToggle.enabled,code)
                        pad('right'); pad('right'); pad('right')
                        assert(owner.nav.focus==maxRow[3],code)
                        pad('accept'); pad('right')
                        assert(owner.nav.focus==maxToggle and maxToggle.enabled and maxToggle.padScroll.lastFocus==maxToggle.w,code)
                        pad('hint'); assert(V.padOwner().padTip,code)
                        pad('back'); pad('accept')
                        local draft=V.padOwner().state.draft
                        assert(draft.allowMaxPlus and maxToggle.w:IsChecked() and draft.protectTeam and draft.protectFavorite,code)
                        pad('accept'); assert(draft.allowMaxPlus==false and not maxToggle.w:IsChecked(),code)
                        assert(not V.padOwner().nav.keys['field:protectX'] and draft.protectX==nil,code)
                        pad('nextSub'); pad('down')
                        assert(V.padOwner().nav.focus.padRow.key=='priority:enhancement',code)
                        local priorities=V.padOwner()
                        pad('accept'); pad('accept')
                        assert(V.padOwner()==priorities and priorities.state.priorityCursor==2,code)
                        pad('hint'); assert(V.padOwner().padTip,code)
                        pad('back'); pad('right'); pad('accept')
                        assert(V.padOwner().state.priorityOrder[1]=='enhancement',code)
                        assert(V.padOwner().nav.focus.padRow.key=='priority:enhancement',code)
                        for _=1,4 do pad('down') end
                        assert(V.padOwner().nav.focus.padRow.key=='priority:rank',code)
                        local fields={{id='limit',type='number',step=10,min=0,max=100,value=10,label='Test'}}
                        assert(V.panel(pc,{screen='settings',fields=fields,rows={}},dispatch))
                        pad('right'); pad('accept'); pad('right'); pad('back')
                        assert(V.padOwner().state.draft.limit=='11' or V.padOwner().state.draft.limit==11,code)
                        assert(V.panel(pc,{screen='goals',queryable=true,rows={{id='q',label='Q'}}},dispatch))
                        local keyboard=0
                        pad('up')
                        assert(V.padOwner().nav.focus.query,code)
                        sampler.adapter.showKeyboard=function() keyboard=keyboard+1; return true end
                        pad('accept')
                        assert(keyboard==1 and V.padOwner().padEdit,code)
                        pad('accept'); assert(keyboard==1 and V.padOwner().padEdit,code)
                        pad('back'); assert(not V.padOwner().padEdit)
                        assert(V.panel(pc,monsterModel(),dispatch))
                        assert(V.padOwner().state.model.screen=='wanted',code)
                        local before=#calls
                        pad('prevSub')
                        assert(#calls==before+1 and calls[#calls][1]=='monsterSettings',code)
                        local function completedPanel()
                            local model=require('completed_view').model({monsters={}}, {},catalog,{})
                            assert(V.panel(pc,workshop.workspace(model),dispatch))
                        end
                        completedPanel()
                        pad('prevSub')
                        assert(calls[#calls][1]=='builds',code)
                        pad('nextTab'); assert(calls[#calls][1]=='reserves',code)
                        assert(V.panel(pc,workshop.workspace(lists.reserves(raw,catalog,prefs)),dispatch))
                        pad('nextSub'); assert(calls[#calls][1]=='quotas',code)
                        pad('prevSub'); assert(calls[#calls][1]=='locks',code)
                        pad('prevTab'); assert(calls[#calls][1]=='monsters',code)
                        completedPanel()
                        pad('nextSub'); assert(calls[#calls][1]=='monsterSettings',code)
                        -- Use real route-reserve rows and reach the pager through the D-pad.
                        local roster={registered={lower=true},monsters={}}
                        local route={held={},goals={hidden={held={},minLevel=30}}}
                        for i=1,12 do
                            local id=('uid%02d'):format(i)
                            roster.monsters[i]={id=id,kind='lower',skills={},level=30,plus=3}
                            route.held[id],route.goals.hidden.held[id]=true,'lower'
                        end
                        local reservePage=lists.reserves(roster,catalog,
                            {wantedEnabled=true,wantedSpecies={'hidden'}},route)
                        assert(reservePage.rows and #reservePage.rows==12,reservePage.description or code)
                        do
                            local preview=workshop.preview({search={db=catalog,raw=roster,wanted={'hidden'},
                                wantedRoute=route,eligible=roster.monsters,filterCounts=counts},
                                scope={mode='all',base={}},rows={}},'Tab')
                            local shortcut=preview.actions[1]
                            assert(shortcut.id=='routeReserves' and shortcut.label:find('12',1,true),code)
                            assert(preview.actions[2].id=='goals' and preview.actions[3].id=='search' and not preview.actions[4],code)
                            assert(preview.emptyReport and preview.eligibleReserves==12,code)
                            assert(V.panel(pc,workshop.workspace(preview),dispatch))
                            assert(V.navigate('down') and pick('ScrollBox'):GetScrollOffset()>0,code)
                            local previous=#calls
                            click(preview.actions[3].label)
                            assert(#calls==previous+1 and calls[#calls][1]=='search',code)
                            local before=#calls
                            click(shortcut.label)
                            assert(#calls==before+1 and calls[#calls][1]=='routeReserves',code)
                            V.startPad()
                            for _=1,12 do
                                if V.padOwner().nav.focus.padRow.key=='footer' then break end
                                pad('down')
                            end
                            pad('left')
                            assert(V.padOwner().nav.focus.padHint=='routeReserves',code)
                            pad('accept')
                            assert(#calls==before+2 and calls[#calls][1]=='routeReserves',code)
                        end
                        local beforePaging=#calls
                        assert(V.panel(pc,workshop.workspace(reservePage),dispatch))
                        local function reachPager()
                            for _=1,32 do
                                if V.padOwner().nav.focus.padRow.key=='pager' then return end
                                pad('down')
                            end
                            error(code..' unreachable route reserve pager')
                        end
                        reachPager()
                        assert(V.padOwner().nav.focus.padCol==2 and not V.padOwner().nav.keys.pager[1].enabled,code)
                        local firstPage=P.page(V.padOwner().state)
                        local nextId=reservePage.rows[#firstPage+1].id
                        pad('accept')
                        assert(V.padOwner().state.page==2 and V.selectedId()==nextId,code..' advance to '..nextId)
                        assert(V.padOwner().nav.focus.listItem and V.padOwner().nav.focus.padRow.key=='row:'..nextId,code)
                        pad('down')
                        assert(V.selectedId()==reservePage.rows[#firstPage+2].id,code)
                        reachPager(); pad('accept')
                        assert(V.padOwner().state.page==1 and V.selectedId()=='uid01',code)
                        for i=beforePaging+1,#calls do
                            assert(calls[i][1]=='select',code..' read-only reserve page dispatched '..calls[i][1])
                        end
                        V.resetPad()
                    end
                    V.close()
                end
                locale.set(original)
            end
            -- The real Hub widget helpers run against mock UMG objects.
            -- Both missing blur features and a missing texture are cosmetic.
            do
                local locale=require("synth_locale")
                locale.set("zh-Hans")
                local function fake(path)
                    local asset=w(path)
                    function asset:ForEachRow(fn)
                        if path:find("DT_MonsterKind") then fn("0",{id="機械",model_id="model"})
                        elseif path:find("DT_MonsterModel") then
                            fn("55",{id="model",model_major_id=8,model_minor_id=2,model_name="Test"})
                        end
                    end
                    return asset
                end
                local oldFind=StaticFindObject
                StaticFindObject=function(path)
                    if path:find("/Game/") then return fake(path) end
                    return oldFind(path)
                end
                function props:ImportFileAsTexture2D(_,path) return w(path) end
                function props:SetBrushFromTexture(ref) self.image=ref end
                function props:SetBlurStrength(value) self.blur=value end
                require("panel_skin").reset()
                require("monster_portraits").reset()
                local hits={}
                local function record(action,id)
                    hits[#hits+1]={action,id}
                end
                local m={screen="preview",fitPairs=true,roomyPairs=true,rows={},
                    facets={{id="all",label="全部"},{id="material",label="路线材料"}},
                    planKey={},tabs={{id="home",label="配对预览",active=true}}}
                for i=1,10 do
                    m.rows[i]={id=i,selected=i~=2,portraitKind=i==2 and "not-mapped" or "機械",
                        parents="A × B",label="child"..i,name="child"..i,material=i==1,
                        heading="detail"..i,grade="A",plus=22,facets={material=i==1},
                        sections={{label="skills",talents={{text="HP+ 12",name="HP+",points=12}}}},
                        actions={{id="toggle",label="排除"}}}
                end
                assert(V.panel(pc,m,record))
                assert(pick('BackgroundBlur').blur==7 and pick('TextBlock','12 SP'))
                local function hasArt(node,pattern)
                    if node.visibility==1 then return false end -- exclude the collapsed texture cache
                    local t=node.image or (node.Background and node.Background.ResourceObject)
                    if t and t.kind:find(pattern,1,true) then return true end
                    for _,child in ipairs(node.children) do if hasArt(child,pattern) then return true end end
                end
                assert(hasArt(current.WidgetTree.RootWidget,'glass_cream.png'))
                assert(hasArt(current.WidgetTree.RootWidget,'glass_crest.png'))
                assert(hasArt(pick('Button','child1'),'IconMons_M008_02_Test'))
                assert(not hasArt(pick('Button','child2'),'IconMons_'))
                click('child2'); assert(V.selectedId()==2 and pick('TextBlock','detail2'))
                click('深色'); assert(V.selectedId()==2 and hasArt(current.WidgetTree.RootWidget,'glass_night.png'))
                assert(not hasArt(current.WidgetTree.RootWidget,'glass_cream.png'))
                click('浅色'); click('路线材料')
                assert(pick('Button','child1') and not pick('Button','child2') and #hits==1 and hits[1][1]=='select')
                click('✓'); assert(#hits==2 and hits[2][1]=='toggle' and hits[2][2]==1)
                click('全部'); click('–'); assert(#hits==3 and hits[3][1]=='toggle' and hits[3][2]==2)
                V.close()
                do
                    local view=require("wanted_view")
                    local db={species={T={name="目标甲",rank="X",catalogId="ケイローン"},
                        A={name="甲一",rank="G"},B={name="甲二",rank="G"},C={name="乙一",rank="G"}},
                        wantedGraph={rules={T={{"A","B"}},A={{"B","C"}}},carriers={},rank={T=9,A=1,B=1,C=1}}}
                    local settings={wantedEnabled=true,wantedSpecies={"T"}}
                    local raw={registered={},monsters={}}
                    local route={goals={T={manual=true,missing=2,needs={B=2},held={},branches={
                        {a="B",b="C",out="A"},{a="A",b="B",out="T",leftStep=1}}}},held={},rows={}}
                    local changes={}
                    local function show()
                        local m=require("workshop_ui").workspace(view.model(raw,db,settings,route))
                        assert(V.panel(pc,m,function(a,id) changes[#changes+1]={a,id} end))
                        click("方案树")
                        assert(V.selectedId()=="branch-1")
                    end
                    show()
                    assert(not pick("Button","锁定整棵树") and not pick("Button","解除整树锁定"))
                    assert(V.guideKey(nil,true) and V.selectedId()=="T" and #changes==0)
                    V.close()
                    db.species.T.rank,db.wantedGraph.rank.T="S",8
                    show()
                    click("锁定整棵树")
                    assert(#changes==1 and changes[1][1]=="treeLock" and changes[1][2]=="T")
                    V.close()
                end
                -- Real toolbar actions use a different namespace than display
                -- facets. Inspecting a parent or changing theme spends nothing.
                local oldWindow=P.window
                P.window=function(state,rect,...) return oldWindow(state,{width=1050,height=680},...) end
                local workshop=require('workshop_ui')
                m.filters={{id="filter_all",label="全选",active=true},
                    {id="filter_upgrades",label="只选有进化的配对"},{id="filter_graduates",label="只选新增毕业技能"}}
                m.description=string.rep('多语言摘要 · ',34)
                m.actions={{id="all",label="核对所选配对",destructive=true,confirmTitle="核对批次"}}
                m.rows[1].parentNames={"A","B"}
                m.rows[1].estimate=require('synthesis_count').label(3,false,true)
                m.rows[1].sections={{kind="inherited",label="继承技能",talents={
                    {name="铁壁",skill="てっぺき",text="铁壁 82 SP",points=82}}},
                    {kind="omitted",label="未继承技能",talents={{name="妖术师",skill="妖术师",text="妖术师"}}},
                    {kind="parent",label="亲本一",text="编号 0042"}}
                hits={}
                assert(V.panel(pc,workshop.workspace(m),record))
                do
                    local owner=V.padOwner()
                    local trigger=owner.nav.keys.bulk[2].w.parent
                    local index=#owner.listMiddle.parent.children
                    local count=assert(pick('TextBlock','1    /    '..select(2,P.page(owner.state))))
                    assert(count.parent.kind=='ScaleBox' and count.parent.parent.height==26)
                    assert(not owner.summaryScroll)
                    click("⋯")
                    local opened=V.padOwner()
                    local close=opened.nav.keys.bulk[2].w.parent
                    assert(close.width==trigger.width and close.height==trigger.height)
                    assert(#opened.listMiddle.parent.children==index,'summary moved toolbar down')
                    assert(opened.summaryScroll and opened.summaryScroll.parent.parent==opened.listColumn)
                    assert(find(opened.summaryScroll,'TextBlock',m.description))
                    click("−")
                    assert(not V.padOwner().summaryScroll and #hits==0)
                    m.previewNotice=true
                    assert(V.panel(pc,workshop.workspace(m),record))
                    assert(V.padOwner().summaryScroll and #V.padOwner().listMiddle.parent.children==index)
                    m.previewNotice=nil
                    assert(V.panel(pc,workshop.workspace(m),record))
                end
                assert(hasArt(current.WidgetTree.RootWidget,'glyph_pair.png'))
                assert(hasArt(current.WidgetTree.RootWidget,'glyph_skill_shield.png'))
                assert(pick("TextBlock",m.rows[1].estimate))
                click("铁壁")
                assert(find(pick("TextBlock","替身").parent,"TextBlock","100 SP") and #hits==0)
                assert(V.guideKey(nil,true) and V.selectedId()==1)
                click("妖术师")
                assert(find(pick("TextBlock","扎奥里库").parent,"TextBlock","120 SP") and #hits==0)
                assert(V.guideKey(nil,true) and V.selectedId()==1)
                click("亲本与加点明细")
                assert(pick("TextBlock",m.rows[1].estimate))
                assert(pick("TextBlock","编号 0042") and #hits==0)
                do
                    local setter=props.SetAutoWrapText
                    props.SetAutoWrapText=nil
                    click("子代详情")
                    assert(pick("TextBlock",m.rows[1].estimate).AutoWrapText and V.selectedId()==1)
                    props.SetAutoWrapText=setter
                end
                click("路线材料")
                assert(not pick("Button","child2") and #hits==0)
                do
                    local notice={screen="eligibility",title="抓怪指引",scouting=true,brief="喀戎 · 杀戮机器 × 1",
                        sections={{label="喀戎",text="真回忆的鼹鼠迷宫（DLC）· 选 B 级 · 物质系"}}}
                    m.routeNotice=notice
                    m.facets={{id="all",label="全部"},{id="builds",label="毕业制作"},{id="monsterRoute",label="怪物路线"},
                        {id="material",label="路线材料"},{id="newEntry",label="新图鉴"},{id="evolved",label="进化"}}
                    m.rows[1].facets.monsterRoute,m.rows[1].targetName=true,"神龙"
                    m.rows[2].facets.monsterRoute,m.rows[2].finalGoal,m.rows[2].targetName=true,true,"目标"
                    local regular=P.window
                    for _,w in ipairs({760,920,1120,1050}) do
                        P.window=function(state,rect,...) return oldWindow(state,{width=w,height=680},...) end
                        assert(V.panel(pc,workshop.workspace(m),record))
                        click("全部")
                        local filters=V.padOwner().nav.keys.facets
                        assert(#filters==6)
                        for i,a in ipairs(m.facets) do
                            local b=filters[i]
                            assert(b.padHint=='facet_'..a.id and b.label.w.parent.kind=='ScaleBox',a.id)
                            assert(not b.w.parent.width,a.id..' must fill its toolbar slot')
                        end
                        click("进化")
                        assert(V.padOwner().nav.keys.facets.active==6 and not V.selectedId())
                    end
                    P.window=regular
                    click("全部")
                    local width=assert(V.padOwner().detailBox.width)
                    click("怪物路线")
                    assert(pick("Button","child1") and pick("Button","child2") and not pick("Button","child3"))
                    assert(pick("TextBlock","神龙 · A × B") and #hits==0)
                    click("路线材料")
                    assert(not pick("Button","child2") and #hits==0)
                    click("新图鉴")
                    assert(not V.selectedId() and V.padOwner().detailBox.width==width and V.padOwner().hasPager)
                    assert(pick("TextBlock","本分类没有配对。切回「全部」可查看本批配对，已勾选的项目保持不变。"))
                    click("抓怪指引")
                    assert(pick("TextBlock",notice.sections[1].text))
                    assert(V.guideKey(8,true) and V.padOwner().state.facet=="newEntry")
                    assert(not V.selectedId() and V.padOwner().detailBox.width==width)
                    click("全部"); click("child2")
                    assert(V.selectedId()==2,"selection before guide "..tostring(V.selectedId()))
                    click("抓怪指引")
                    assert(V.guideKey(8,true),"guide not opened")
                    assert(V.selectedId()==2,"selection after guide "..tostring(V.selectedId()))
                    assert(#hits==1 and hits[1][1]=="select" and hits[1][2]==2)
                    hits={}
                    click("路线材料")
                end
                click("⋯"); click("只选有进化的配对")
                assert(#hits==1 and hits[1][1]=="filter_upgrades")
                click("核对所选配对"); assert(V.confirming() and #hits==1)
                assert(V.backFromConfirmation() and #hits==1)
                click("重新搜索"); assert(#hits==2 and hits[2][1]=="search")
                V.close()
                local wanted=workshop.workspace({screen="wanted",key="selected-deck",queryable=true,
                    description="已选取 4 / 4",defaultFacet="selected",
                    fields={{id="wantedEnabled",label="启用",type="toggle",value=true,onToggle={id="disableWanted"}},
                        {id="wantedIgnoreLimits",label="忽略",type="toggle",value=false,onToggle={id="toggleWantedLimits"}}},
                    actions={{id="search",label="重新搜索"}},
                    facets={{id="selected",label="已选取"},{id="unselected",label="未选取"}},rows={}})
                for i=1,4 do
                    wanted.rows[i]={id=i,label="target"..i,rank="X",facets={selected=true},
                        remaining=i+2,estimate=require("synthesis_count").label(i+2,i==2,true),lowerBound=i==2,scanned=true,
                        brief=i==1 and "需练到 40 级" or nil,
                        sections={{label="路线",role="warn",text=string.rep("怪物の素材🧩",60).." · 目标"..i}},
                        actions={{id="removeWanted",label="移除目标"}}}
                end
                wanted.rows[1].sections[1].nextStep=true
                wanted.routeCaption="最低亲本等级"
                wanted.rows[1].lineagePreview={id="lineagePreview",label="单对预览"}
                wanted.rows[3].advisory=true
                wanted.rows[4].actions[1].disabled=true
                wanted.planTree=function(row) record("planTree",row.id) end
                wanted.rows[1].routePicture={name="target1",kind="機械",
                    first={name="Parent A",kind="機械"},second={name="Parent B",kind="機械"}}
                hits={}
                local previousVW,previousVH,previousDPI=vw,vh,dpi
                vw,vh,dpi=1920,1080,1
                assert(V.panel(pc,wanted,record))
                assert(pick("EditableTextBox") and hasArt(current.WidgetTree.RootWidget,"glyph_search.png"))
                do
                    -- An actionable step is visible above the tree and wraps
                    -- independently of the shortened note in the card.
                    local body=V.padOwner().detailScroll.children[1]
                    assert(find(body.children[2],"TextBlock",wanted.rows[1].sections[1].text).wrap)
                    assert(find(body.children[3],"TextBlock","Parent A"))
                    -- Idle viewport polls must leave the current controls
                    -- and their pointer state intact.
                    local card=assert(pick("Button","target2"))
                    assert(pick("TextBlock",wanted.rows[1].estimate))
                    assert(find(card,"TextBlock",require("synthesis_count").short(wanted.rows[2])))
                    assert(pick("TextBlock","需练到 40 级").clip==1)
                    local function verifyNote(node)
                        if node.kind=="TextBlock" and node.text:find("怪物の",1,true) then
                            assert(node.clip==1 and utf8.len(node.text)<24 and node.text:sub(-3)=="…")
                            return true
                        end
                        for _,child in ipairs(node.children) do if verifyNote(child) then return true end end
                    end
                    assert(verifyNote(card))
                    assert(pick("TextBlock",wanted.rows[1].sections[1].text).wrap)
                    -- The right pane and its actions follow the highlighted
                    -- monster without replacing the list or search edit.
                    do
                        local owner=V.padOwner()
                        local query,right,legend=owner.query,owner.detailBox,owner.padLegend
                        local nButtons,nHints=#owner.group.buttons,#owner.hintTargets
                        assert(pick("Button","单对预览") and owner.goalAction)
                        click("target2")
                        assert(pick("TextBlock",wanted.rows[2].estimate) and not pick("TextBlock",wanted.rows[1].estimate))
                        assert(owner==V.padOwner() and owner.detailBox==right and owner.query==query)
                        assert(card==pick("Button","target2") and owner.padLegend==legend)
                        assert(owner.visibleRows[1].padRole=="pairRow" and owner.visibleRows[2].padRole=="rowSelected")
                        assert(pick("Button","单对预览") and not owner.nav.keys.footer[1].enabled)
                        assert(#owner.nav.keys.footer==4 and owner.goalAction==owner.nav.keys.footer[3])
                        assert(pick("TextBlock",wanted.rows[2].sections[1].text))
                        click("方案树")
                        assert(hits[#hits][1]=="planTree" and hits[#hits][2]==2)
                        V.handlePad("down")
                        assert(owner==V.padOwner() and V.selectedId()==3 and not owner.goalAction)
                        assert(pick("TextBlock",wanted.rows[3].estimate) and not pick("TextBlock",wanted.rows[2].estimate))
                        local before=#hits
                        V.handlePad("toggle")
                        assert(not owner.nav.keys.footer[1].enabled and #hits==before)
                        V.handlePad("down")
                        assert(V.selectedId()==4 and not owner.goalAction and owner.nav.keys.footer[2].enabled)
                        V.handlePad("toggle")
                        assert(hits[#hits][1]=="select" and hits[#hits][2]==4)
                        assert(V.navigate("down") and V.selectedId()==1)
                        assert(owner==V.padOwner() and card==pick("Button","target2") and pick("Button","单对预览"))
                        assert(nButtons==#owner.group.buttons and nHints==#owner.hintTargets)
                        assert(owner.nav.keys.footer[3]==owner.goalAction and owner.nav.focus==owner.visibleRows[1])
                        hits={}
                    end
                    local slot=pick("ScaleBox").Slot
                    local initialSize=slot.size.X
                    for i=1,200 do
                        if i==121 then dpi=2 end
                        V.tick()
                        assert(card==pick("Button","target2"),"idle goal deck rebuilt at tick "..i)
                    end
                    assert(slot.size.X==initialSize/2)
                    -- A real height change swaps tall cards for compact ones.
                    P.window=function(state,rect,...) return oldWindow(state,{width=1050,height=600},...) end
                    for i=1,40 do V.tick() end
                    assert(card~=assert(pick("Button","target2")))
                end
                click("target2"); click("移除目标")
                assert(#hits==2 and hits[2][1]=="removeWanted" and hits[2][2]==2)
                assert(not pick("Button","已关闭"))
                click("筛选名称"); assert(pick("EditableTextBox") and #hits==2)
                V.close()
                do
                    P.window=function(state,rect,...) return oldWindow(state,{width=850,height=440},...) end
                    local held=workshop.workspace({screen="routeReserves",title="预留",reserveCards=true,queryable=true,rows={}})
                    for i=1,3 do
                        held.rows[i]={id="p"..i,label="held"..i,reserveTarget="owner"..i,level=20,
                            reserveGoalId=i~=2 and "species"..i or nil,reserveBuildSlot=i==2 and 4 or nil,
                            reserveAction=i==2 and "viewReserveBuild" or "viewReserveGoal"}
                    end
                    assert(V.panel(pc,held,record))
                    local owner=V.padOwner()
                    assert(V.navigate("down") and owner==V.padOwner() and V.selectedId()=="p2")
                    assert(owner.goalAction.padHint=="builds")
                    V.handlePad("toggle"); V.handlePad("toggle")
                    assert(hits[#hits][1]=="viewReserveBuild" and hits[#hits][2]==4)
                    assert(V.navigate("down") and V.selectedId()=="p3" and pick("Button","held3"))
                    assert(not pick("Button","held1") and V.padOwner().goalAction.padHint=="wanted")
                    click("查看目标")
                    assert(hits[#hits][1]=="viewReserveGoal" and hits[#hits][2]=="species3")
                    V.close()
                    local blank=workshop.workspace({screen="routeReserves",title="预留",reserveCards=true,
                        description="当前没有任务",monsterCatalog={}})
                    assert(V.panel(pc,blank,record))
                    local deck=V.padOwner()
                    assert(deck.goalDeck and deck.goalEmpty=="当前没有任务" and deck.detailBox)
                    assert(pick("Button","查看目标") and not deck.goalAction)
                    assert(pick("Button","上一页") and pick("Button","下一页"))
                    V.close()
                end
                vw,vh,dpi=previousVW,previousVH,previousDPI
                P.window=oldWindow
                StaticFindObject=oldFind
            end
        """)


if __name__ == "__main__":
    unittest.main()
