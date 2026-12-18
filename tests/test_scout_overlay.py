"""Exercise the passive scouting HUD without a live player or a save."""
import os
from pathlib import Path
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


HOST = r"""
package.path=scripts..'/?.lua;'..package.path
L=require('synth_locale')
L.set('zh-Hans')
local props,serial={},0
function make(kind)
    serial=serial+1
    return setmetatable({kind=kind,id=serial,name=kind..'_'..serial,children={},Font={OutlineSettings={}},
                         Background={OutlineSettings={}}},{__index=props})
end
function props:IsValid()
    if self.expired then stale=stale+1; error('expired wrapper') end
    return not self.dead
end
function props:GetAddress() return self.id end
function props:GetFullName() return self.name end
function props:GetWorld() return self.world end
function props:GetViewportSize() return {X=vw,Y=vh} end
function props:GetViewportScale() return dpi end
function props:ForEachRow() end
function props:SetBrushFromTexture(texture,match)
    assert(self.kind=='Image' and not match and texture:IsValid())
    self.texture=texture
end
function props:AddChild(child)
    local slot=make('slot')
    self.children[#self.children+1]=child
    child.Slot=slot
    return slot
end
function props:GetChildrenCount() return #self.children end
function props:GetChildAt(index) return self.children[index+1] end
props.SetContent,props.AddChildToCanvas=props.AddChild,props.AddChild
for _,key in ipairs({'Visibility','IsFocusable','BrushColor','Brush','ColorAndOpacity','Text','Font',
                     'Stretch','StretchDirection','HorizontalAlignment','Size','WidthOverride','HeightOverride',
                     'Padding','Anchors','Alignment','Position','ShadowColorAndOpacity','ShadowOffset'}) do
    props['Set'..key]=function(self,v) self[key]=v end
end
function props:Create(pc,cls,owner)
    assert(cls.kind=='UserWidget' and owner==pc)
    created=created+1
    local w=make('UserWidget')
    if created%2==0 then w.WidgetTree=make('WidgetTree') end
    return w
end
function props:AddToViewport(order)
    assert(order<5200 and self.Visibility==3 and self.IsFocusable==false)
    self.visible=true; live[#live+1]=self
    if reject then error('viewport handoff') end
end
function props:IsInViewport() return self.visible end
function props:RemoveFromParent()
    assert(not self.expired)
    self.visible=false
end
function props:GetAllWidgetsOfClass(context,out,cls,top)
    assert(context:IsValid() and cls.kind=='UserWidget' and top)
    for i,w in ipairs(live) do
        if w.visible then
            out[#out+1]=i%2==1 and {get=function() return w end} or w
        end
    end
end
function StaticConstructObject(cls,outer)
    if cls.kind==failOn then error('mock failure') end
    assert(cls.kind~='Button' and cls.kind~='CheckBox')
    assert(outer.kind==(cls.kind=='WidgetTree' and 'UserWidget' or 'WidgetTree'))
    return make(cls.kind)
end
function StaticFindObject(path) return make(path:match('%.(.*)$')) end
function FText(s) return s end
if hub_source then
    U=assert(load(hub_source,'@mh/ui.lua'))()
else
    U={HIT_TEST_INVISIBLE=3,obj=StaticFindObject}
    function U.valid(o) return o and o:IsValid() end
    function U.construct(cls) return StaticConstructObject({kind=cls},U.tree) end
    function U.text(value,size)
        local w=U.construct('TextBlock'); w:SetText(value); w.Font.Size=size
        return {w=w}
    end
    function U.sized(child,width,height)
        local w=U.construct('SizeBox')
        w.WidthOverride,w.HeightOverride=width,height
        w:SetContent(child)
        return w
    end
    function U.fill(slot) slot:SetSize({SizeRule=1,Value=1}); return slot end
    function U.pad(slot,l,t,r,b) slot:SetPadding({Left=l,Top=t,Right=r,Bottom=b}); return slot end
    function U.border() return U.construct('Border') end
end
package.loaded['mh.ui']=U
original=make('WidgetTree'); U.tree=original
pc=make('PC'); pc.world=make('World'); pc.bShowMouseCursor=false
package.loaded['UEHelpers']={GetPlayerController=function() return pc end}
hud=require('scout_overlay')
vw,vh,dpi=1280,720,1
live,stale,created={},0,0
second=100
os.time=function() return second end
function shown()
    local result
    for _,w in ipairs(live) do
        if w.visible and not w.foreign then assert(not result,'stacked HUDs'); result=w end
    end
    assert(U.tree==original and stale==0 and not pc.bShowMouseCursor)
    return result
end
function texts(position)
    local root=shown().WidgetTree.RootWidget
    local slot=root.children[1].Slot
    local edge=position=='left' and 0 or 1
    assert(root.Visibility==3 and slot.Anchors.Minimum.X==edge and slot.Anchors.Maximum.X==edge)
    assert(slot.Alignment.X==edge and slot.Alignment.Y==0)
    local inset=slot.Position.X*(edge==0 and 1 or -1)
    assert(inset>0 and inset+slot.Size.X<=.34*vw/dpi)
    assert(slot.Position.Y>=.13*vh/dpi and slot.Position.Y<=.15*vh/dpi)
    assert(slot.Position.Y+slot.Size.Y<=.70*vh/dpi)
    local strings={}
    local function walk(n,parent)
        assert(n.kind~='Border' and n.kind~='BackgroundBlur')
        if n.kind=='Image' then
            assert(n.texture and parent.kind=='SizeBox' and parent.Visibility==3)
            assert(parent.WidthOverride==20 and parent.HeightOverride==20)
        end
        if n.kind=='TextBlock' then
            assert(parent.kind=='ScaleBox' and parent.Stretch==2 and parent.StretchDirection==1)
            assert(n.Font.Size<=13 and n.Font.Size>=10)
            assert(n.ShadowOffset.X==1 and n.ShadowOffset.Y==1 and n.ShadowColorAndOpacity.A==1)
            assert(n.Font.OutlineSettings.OutlineSize==1 and n.Font.OutlineSettings.OutlineColor.A==1)
            assert(not n.Text:find('[\r\n]'))
            strings[#strings+1]=n.Text
        end
        for _,child in ipairs(n.children) do walk(child,n) end
    end
    walk(root)
    return table.concat(strings,'|')
end
data={items={{name='杀戮机器2',count=2,location='真回忆的鼹鼠迷宫（DLC）· 选 A 级 · 物质系'}},note='捕获后重新扫描'}
"""


class ScoutOverlayTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        hub = os.environ.get("DQM4_HUB_SCRIPTS")
        if hub and (path := Path(hub, "mh/ui.lua")).is_file():
            self.vm.globals().hub_source = path.read_text("utf-8-sig")
        self.vm.execute(HOST)

    def test_change_detection_empty_rows_and_unmount(self):
        self.vm.execute("""
            assert(hud.show(pc,data))
            local first=shown()
            local s=texts()
            for _,word in ipairs({'任务清单','◎ 捕获','杀戮机器2','× 2','选 A 级','物质系',data.note}) do
                assert(s:find(word,1,true),s)
            end
            for i=1,30 do assert(hud.show(pc,{items=data.items,note=data.note})) end
            assert(created==1 and shown()==first)
            data.items[1].count=1
            assert(hud.show(pc,data) and created==2 and texts():find('× 1') and not first.visible)
            data.items[1].count=0
            assert(hud.show(pc,data) and not shown())
            assert(hud.close(pc) and hud.close() and not shown())
        """)

    def test_replacement_location_action_and_lineage_fit_before_and_after_turning_pages(self):
        self.vm.execute("""
            local item={uid="anchor",kind="body",portraitKind="catch",count=1,mode="build",
                replacement=true,name="抓 骸骨",location="枯木地区 · 荒地洞窟 · 进战斗找随从",
                action="合成 · 赛尔盖纳斯 → 金属史莱姆",reason="恶魔 × 不死 · MP ≈ 616"}
            local list={item}
            for i=2,50 do list[i]={uid=i,order=i,kind="other",name="Other",count=1,mode="training"} end
            local function clean(s) return (s:gsub("[ |]",""):gsub("·","")) end
            for _,size in ipairs({{960,540,1},{1280,720,1},{3840,2160,2}}) do
                vw,vh,dpi=table.unpack(size)
                assert(hud.show(pc,{items=list}))
                for i=1,2 do
                    local text=clean(texts())
                    for _,key in ipairs({"name","location","action","reason"}) do
                        assert(text:find(clean(item[key]),1,true),text)
                    end
                    assert(hud.page(1) and hud.show(pc,{items=list}))
                    assert(not texts():find("骸骨"))
                    assert(hud.page(-1) and hud.show(pc,{items=list}))
                end
            end
        """)

    def test_family_action_appears_once_on_hud_and_in_task_report(self):
        self.vm.execute("""
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local action=L.t('按系别捕获','Scout by family')
                local report={items={{name='Dragon',count=1,family=true,mode='required',
                    action=action,location=action,reason='Goal 7/7'}}}
                assert(hud.show(pc,report))
                local shown=texts()
                local first=assert(shown:find(action,1,true),shown)
                assert(not shown:find(action,first+1,true) and shown:find('Goal 7/7',1,true),shown)
                local tasks=require('field_planner').status(report)
                assert(tasks.sections[1].text==action..' · Goal 7/7',tasks.sections[1].text)
            end
        """)

    def test_field_scan_status_is_passive_and_never_becomes_a_monster_row(self):
        self.vm.execute("""
            local portraits=require('monster_portraits')
            local page=portraits.page
            portraits.page=function() error('a status must not look up portraits') end
            local m={status='正在刷新抓怪任务…'}
            assert(hud.show(pc,m,'left'))
            local first=shown()
            assert(texts('left')=='任务清单|正在刷新抓怪任务…' and not hud.page(1))
            assert(hud.show(pc,m,'left') and shown()==first)
            m.status='暂无抓怪任务'
            m.items=data.items
            assert(hud.show(pc,m,'right') and not first.visible)
            assert(texts()=='任务清单|暂无抓怪任务')
            m.status='A long localized notification about the current scouting tasks'
            assert(hud.show(pc,m) and texts():find('notification') and texts():find('tasks'))
            portraits.page=page
            m.status=nil
            assert(hud.show(pc,m) and texts():find('杀戮机器2|× 2'))
            assert(hud.show(pc,{status='完成'}) and texts()=='任务清单|完成')
            assert(hud.show(pc,{status=' '}) and not shown())
        """)

    def test_long_labels_counts_and_viewport_changes(self):
        self.vm.execute("""
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local place=L.t('真回忆的鼹鼠迷宫（DLC）· 选 %s 级 · %s',
                    'The Mega Mole Hole (DLC) · Select rank %s · %s'):format('A',L.t('物质系','Material family'))
                local m={items={{name='gone',count=0}},note='A'..string.char(10)..'B'}
                for i=1,55 do
                    m.items[i+1]={name='Monster '..i,count=i,location=place}
                end
                for _,size in ipairs({{3840,2160,2},{1280,720,1},{640,360,1.25},{3440,1440,1.5}}) do
                    vw,vh,dpi=table.unpack(size)
                    assert(hud.close())
                    hud.forget()
                    assert(hud.show(pc,m))
                    local s=texts()
                    assert(s:find(require('field_planner').title(),1,true))
                    local pages=assert(tonumber(s:match('|1 / (%d+)|')),s)
                    local n,first=0,shown().WidgetTree.RootWidget.children[1].Slot
                    for page=1,pages do
                        assert(s:find('|'..page..' / '..pages..'|',1,true),s)
                        assert(s:find('A B') and not s:find('gone'))
                        local slot=shown().WidgetTree.RootWidget.children[1].Slot
                        assert(first.Position.Y==slot.Position.Y and first.Size.X==slot.Size.X)
                        for id,count in s:gmatch('Monster (%d+)|× (%d+)') do
                            n=n+1
                            assert(n==tonumber(id) and id==count,s)
                        end
                        second=second+600
                        assert(hud.page(1)==(page<pages))
                        assert(hud.show(pc,m))
                        s=texts()
                    end
                    assert(n==55 and s:find('Monster 55|× 55',1,true),s)
                end
            end
            assert(hud.close() and not shown())
        """)

    def test_any_family_short_rows_and_empty_sources(self):
        self.vm.execute("""
            local m={items={{name='B 级 · 恶魔系',count=4},{name='任意龙系',location='',count=2}}}
            assert(hud.show(pc,m))
            assert(texts()=='任务清单|◎ 捕获|B 级 · 恶魔系|× 4|任意龙系|× 2',texts())
            local first=shown()
            local small=first.WidgetTree.RootWidget.children[1].Slot.Size.Y
            second=second+5000
            assert(hud.show(pc,m) and shown()==first)
            m.items[2].location='草原 · 夜晚'
            assert(hud.show(pc,m) and shown()~=first)
            assert(shown().WidgetTree.RootWidget.children[1].Slot.Size.Y>small)
            m.items[1].count=0
            assert(hud.show(pc,m) and not texts():find('恶魔系'))
            m.items[2].count=1
            assert(hud.show(pc,m) and texts():find('草原 · 夜晚|任意龙系|× 1'))
            m.items[2].count=0
            assert(hud.show(pc,m) and not shown())
        """)

    def test_tracker_updates_quantities_and_removes_all_layers_on_completion(self):
        self.vm.execute("""
            local tracker=require('scout_tracker')
            local k='キラーマシン2'
            local raw={pairSession='field',registered={[k]=true},monsters={}}
            local settings={wantedEnabled=true,wantedSpecies={'goal'}}
            local route={goals={goal={manual=true}},rows={},held={}}
            local sample={search={wantedRoute=route,raw=raw,db={},policy=settings}}
            local model={routeNotice={scouting=true,sections={{portraitKind='goal',members=data.items}}}}
            data.items[1].kind=k
            tracker.remember(sample,model,true)
            local liveStock={pairSession='field',registered=raw.registered,monsters={}}
            local inField,covered=true,false
            package.loaded.game_language={inField=function() return inField end}
            package.loaded.roster={scoutSnapshot=function() return liveStock end}
            local function tick()
                second=second+1
                tracker.tick(true,true,function() return covered end,error)
            end
            tick()
            assert(texts():find('杀戮机器2|× 2') and texts():find('选 A 级 · 物质系',1,true))
            covered=true; tick(); assert(not shown())
            covered=false; tick(); assert(shown())
            inField=false; tick(); assert(not shown())
            inField=true
            liveStock.monsters={{id='1',kind=k}}
            tick(); assert(texts():find('杀戮机器2|× 1'))
            local stable=shown()
            tick(); assert(shown()==stable)
            liveStock.monsters[2]={id='2',kind=k}
            tick(); assert(not shown())
            tick(); assert(not shown())
        """)

    def test_paging_does_not_flicker_or_leave_pending_work(self):
        self.vm.execute("""
            local m={items={}}
            assert(not hud.page(1))
            for i=1,46 do
                m.items[i]={name='怪物 '..i,count=i,location='真回忆的鼹鼠迷宫（DLC）· 选 B 级 · 物质系'}
            end
            assert(hud.show(pc,m))
            local first=shown()
            assert(texts():find('PgUp / PgDn') and not hud.page(-1))
            for i=1,60 do
                second=second+60
                assert(hud.show(pc,m) and shown()==first)
            end
            assert(hud.page(1) and shown()==first and created==1)
            assert(hud.show(pc,m) and texts():find('|2 / ') and not first.visible and created==2)
            local before=shown()
            second=second-50
            assert(hud.show(pc,m) and shown()==before)
            m.items[1].count=0
            assert(hud.show(pc,m) and texts():find('|2 / '))
            assert(hud.page(-1) and hud.show(pc,m) and texts():find('怪物 2|× 2',1,true))
            assert(hud.page(100) and hud.show(pc,m) and not hud.page(1))
            for i=4,46 do m.items[i].count=0 end
            assert(hud.show(pc,m) and texts():find('怪物 2|× 2',1,true))
            assert(not texts():find('PgDn') and not hud.page(1) and not hud.page(-1))
            assert(hud.close() and not shown())
            assert(hud.show(pc,m) and not texts():find('PgUp'))
            assert(hud.show(pc,{items={}}) and not shown())
        """)

    def test_individual_goals_show_current_and_target_level_without_a_counter(self):
        self.vm.execute("""
            local m={items={
                {name='小丑史莱姆',kind='k1',uid='32cc9',mode='build',location='毕业要求',count=1,
                    action='练到 100 级',reason='Lv.38'},
                {name='金属史莱姆',kind='k2',uid='32a1a',mode='training',count=1,
                    action='练到 100 级',reason='Lv.90'},
                {name='金属史莱姆',kind='k2',uid='42c00',mode='training',count=1,
                    action='≈ Lv.87',reason='Lv.41'}}}
            for _,size in ipairs({{1280,720,1},{1920,1080,1},{3840,2160,2}}) do
                vw,vh,dpi=table.unpack(size)
                for _,level in ipairs({38,39}) do
                    m.items[1].reason="Lv."..level
                    assert(hud.show(pc,m))
                    local s=texts()
                    assert(s:find("小丑史莱姆 · ID 32cc9|练到 100 级 · Lv."..level,1,true),s)
                    assert(s:find("金属史莱姆 · ID 32a1a|练到 100 级 · Lv.90",1,true),s)
                    assert(s:find("金属史莱姆 · ID 42c00|≈ Lv.87 · Lv.41",1,true),s)
                    assert(not s:find("× 1") and not s:find("PgDn"),s)
                end
            end
        """)

    def test_group_by_rank_area_training_and_keep_action_and_reason(self):
        self.vm.execute("""
            local m={items={
                {name='杀戮机器2',mole=true,grade='A',familyName='物质系',count=1,location='long legacy text',
                    action='建议再抓',reason='技能预留',mode='optional'},
                {name='史莱姆',location='枯木平原',count=2,action='必须抓',reason='已收藏',mode='required'},
                {name='黄金巨像',mole=true,grade='B',familyName='物质系',count=3},
                {name='贝利亚',mole=true,grade='A',familyName='恶魔系',count=4,
                    action='队伍保护1只',reason='另抓',mode='required'},
                {name='巨龙',mode='training',count=1,action='练到 30 级',reason='Lv.5'},
                {name='大木锤',location='枯木平原',count=3,action='必须抓',mode='required'},
                {name='B 级以上 · 恶魔系',family='demon',count=2,action='必须抓',mode='required'},
                {name='烈焰怪',mode='training',count=2,action='练到 10 级',reason='Lv.2'}}}
            assert(hud.show(pc,m))
            local s=texts()
            assert(not s:find('long legacy text') and not s:find('PgDn'),s)
            for _,word in ipairs({'鼹鼠迷宫 · A 级','鼹鼠迷宫 · B 级','枯木平原','需要练级','建议再抓 · 技能预留',
                '队伍保护1只 · 另抓','必须抓 · 已收藏','练到 30 级 · Lv.5','练到 10 级 · Lv.2','B 级以上 · 恶魔系'}) do
                local a,b=s:find(word,1,true)
                assert(a and not s:find(word,b+1,true),s)
            end
            assert(s:find('杀戮机器2|物质系') and s:find('贝利亚|恶魔系') and s:find('贝利亚')<s:find('枯木平原'))
            assert(s:find('鼹鼠迷宫 · B 级')<s:find('枯木平原') and s:find('大木锤')<s:find('需要练级'))
            assert(s:find('按系别捕获|B 级以上 · 恶魔系',1,true),s)
            local same=shown()
            m.items[1].reason='已收藏'
            assert(hud.show(pc,m) and shown()~=same and texts():find('建议再抓 · 已收藏'))
        """)

    def test_sides_keep_manual_page_and_bottom_clearance(self):
        self.vm.execute("""
            local m={items={},note='进度保留'}
            for i=1,72 do m.items[i]={name='目标 '..i,location='高原',count=i} end
            for _,size in ipairs({{640,360,1.25},{1280,720,1},{1920,1080,1.5},{3840,2160,2},{3440,1440,1.5}}) do
                vw,vh,dpi=table.unpack(size)
                assert(hud.show(pc,m) and texts():find('|1 / '))
                local first=shown()
                assert(hud.show(pc,m,'right') and shown()==first)
                assert(hud.show(pc,m,'unknown') and shown()==first)
                assert(hud.page(1) and hud.show(pc,m))
                local second=shown()
                assert(texts():find('|2 / '))
                assert(hud.show(pc,m,'left') and not second.visible)
                local left=shown()
                assert(texts('left'):find('|2 / ') and hud.show(pc,m,'left') and shown()==left)
                assert(hud.show(pc,m,'right') and texts():find('|2 / ') and not left.visible)
                assert(hud.close())
                hud.forget()
            end
        """)

    def test_native_portraits_keep_names_and_only_refresh_visible_kinds(self):
        self.vm.execute("""
            local base=StaticFindObject
            local scans,loads=0,0
            function StaticFindObject(path)
                if path:find('DataTable') then
                    local t=make('table')
                    function t:ForEachRow(fn)
                        scans=scans+1
                        for i=1,3 do
                            if path:find('MonsterKind') then fn(i,{id='k'..i,model_id='m'..i})
                            else fn(i,{id='m'..i,model_major_id=i,model_minor_id=1,model_name='Test'}) end
                        end
                    end
                    return t
                end
                if path:find('IconMonster') then
                    loads=loads+1
                    local image=make('Texture')
                    image.path=path
                    return image
                end
                return base(path)
            end
            local function icons()
                local ids={}
                local function walk(n)
                    if n.texture then ids[#ids+1]=n.texture.path:match('IconMons_M(%d+)_') end
                    for _,c in ipairs(n.children) do walk(c) end
                end
                walk(shown().WidgetTree.RootWidget)
                return table.concat(ids,',')
            end
            local m={items={
                {name='机器',kind='k1',location='高原',count=1},
                {name='缺图',kind='missing',location='高原',count=2},
                {name='任意物质系',kind='k2',family='material',count=3},
                {name='练习',kind='k1',mode='training',action='练到 30 级',count=1}}}
            assert(hud.show(pc,m) and icons()=='001,001')
            local original=shown()
            -- A late texture must not shift the task name or action column.
            local indents={}
            local function offsets(node,row)
                if node.kind=='HorizontalBox' then row=node end
                if node.kind=='TextBlock' and row and row.Slot.Padding then
                    indents[node.Text]=row.Slot.Padding.Left
                end
                for _,child in ipairs(node.children) do offsets(child,row) end
            end
            offsets(original.WidgetTree.RootWidget)
            assert(indents['机器']==0 and indents['缺图']==24 and indents['任意物质系']==8)
            local size=original.WidgetTree.RootWidget.children[1].Slot.Size
            local labels=texts()
            assert(labels:find('机器|× 1') and labels:find('缺图|× 2') and labels:find('任意物质系|× 3'))
            assert(labels:find('练习|练到 30 级|× 1') and scans==2 and loads==1)
            for i=1,60 do assert(hud.show(pc,m) and shown()==original) end
            assert(scans==2 and loads==1)
            m.items[1].kind='k2'
            assert(hud.show(pc,m) and shown()~=original and texts()==labels and icons()=='002,001')
            assert(scans==2 and loads==3)
            m.items[1].kind=nil
            m.items[4].kind=nil
            assert(hud.show(pc,m) and icons()=='' and texts()==labels)
            local noIcons=shown().WidgetTree.RootWidget.children[1].Slot.Size
            assert(size.X==noIcons.X and size.Y==noIcons.Y)
            m.items={}
            for i=1,24 do
                m.items[i]={name='怪物 '..i,kind=i==24 and 'k3' or 'k1',location='高原',count=1}
            end
            assert(hud.show(pc,m) and texts():find('1 / 2') and loads==4)
            assert(not icons():find('003') and hud.page(1))
            assert(hud.show(pc,m) and icons():find('003') and scans==2)
        """)

    def cold_page(self):
        self.vm.execute("""
            local base=StaticFindObject
            hot,loaded,lookups={},{},0
            local function tableFor(path)
                local t=make('table')
                function t:ForEachRow(fn)
                    for i=1,32 do
                        if path:find('MonsterKind') then fn(i,{id='k'..i,model_id='m'..i})
                        else fn(i,{id='m'..i,model_major_id=i,model_minor_id=1,model_name='Test'}) end
                    end
                end
                return t
            end
            function StaticFindObject(path)
                if path:find('DataTable') then
                    if coldTables then return hot[path] end
                    return tableFor(path)
                end
                if path:find('IconMonster') then lookups=lookups+1;return hot[path] end
                return base(path)
            end
            function LoadAsset(path)
                local key=path:match('IconMons_M(%d+)_') or path:match('DT_Monster(%a+)')
                loaded[#loaded+1]=assert(key)
                if key==failed then error('missing texture') end
                local t=path:find('DataTable') and tableFor(path) or make('Texture')
                t.key=key
                hot[path]=t
                return t
            end
            function icons()
                local keys={}
                local function walk(n)
                    if n.texture then keys[#keys+1]=n.texture.key end
                    for _,child in ipairs(n.children) do walk(child) end
                end
                walk(shown().WidgetTree.RootWidget)
                return table.concat(keys,',')
            end
            function pump(calls)
                for i=1,calls do
                    local before=#loaded
                    hud.tick()
                    assert(#loaded<=before+1 and U.tree==original and stale==0)
                end
            end
            m={items={}}
            for i=1,9 do
                m.items[i]={name='Monster '..i,kind='k'..i,location='Meadow',count=1}
            end
        """)

    def test_field_portraits_fill_in_place_without_a_cold_burst(self):
        self.cold_page()
        self.vm.execute("""
            m.items[10]={name='Repeated',kind='k1',location='Lake',count=2}
            assert(hud.show(pc,m) and #loaded==0 and icons()=='')
            local first,labels=shown(),texts()
            assert(labels:find('Repeated') and labels:find('Monster 9'))
            for i=1,9 do
                pump(3)
                assert(#loaded==i-1)
                pump(1)
                assert(#loaded==i and first==shown() and labels==texts())
                if i==1 then assert(icons()=='001,001') end
                assert(hud.show(pc,m) and first==shown())
            end
            assert(icons()=='001,002,003,004,005,006,007,008,009,001')
            local warm=lookups
            pump(200)
            assert(lookups==warm and #loaded==9 and created==1)
            assert(hud.close(pc) and hud.show(pc,m) and icons():find('009,001') and #loaded==9)
            hot={}
            assert(hud.close(pc) and hud.show(pc,m) and #loaded==9)
            pump(4)
            assert(#loaded==10 and icons()=='001,001')
        """)

    def test_cold_lookup_tables_and_missing_texture_do_not_block_other_rows(self):
        self.cold_page()
        self.vm.execute("""
            coldTables,failed=true,'002'
            assert(hud.show(pc,m) and #loaded==0)
            local labels=texts()
            pump(8)
            assert(table.concat(loaded,',')=='Model,Kind' and icons()=='')
            pump(40)
            assert(#loaded==11 and icons()=='001,003,004,005,006,007,008,009')
            assert(texts()==labels and created==1)
        """)

    def test_only_pump_the_current_visible_page_on_the_same_world_and_owner(self):
        self.cold_page()
        self.vm.execute("""
            for i=10,24 do
                m.items[i]={name='Monster '..i,kind='k'..i,location='Meadow',count=1}
            end
            assert(hud.show(pc,m) and hud.page(1))
            pump(100)
            assert(#loaded==0 and hud.show(pc,m))
            pump(4)
            assert(#loaded==1 and tonumber(loaded[1])>9)
            assert(hud.close(pc))
            pump(100)
            assert(#loaded==1)
            assert(hud.show(pc,m))
            local old=shown()
            old.visible=false
            old.expired=true
            pump(100)
            assert(#loaded==1 and hud.show(pc,m) and shown()~=old)
            pc.world=make('World')
            pump(100)
            assert(#loaded==1 and hud.show(pc,m))
            local owner=pc
            pc=make('PC')
            pc.world=owner.world
            pump(100)
            assert(#loaded==1 and hud.show(pc,m))
            assert(hud.show(pc,{status='Refresh'}))
            pump(100)
            assert(#loaded==1 and texts():find('Refresh'))
        """)

    def test_maze_ranks_descend_across_pages_before_field_and_training(self):
        self.vm.execute("""
            local m={items={
                {name='练级',mode='training',count=1,action='练到 30 级'},
                {name='山地怪',location='山地',count=1,grade='X'},
                {name='海边怪',location='海滩',count=1}}}
            for rank in ('GDACFBEXSA'):gmatch('.') do
                table.insert(m.items,{name='迷宫怪'..rank,count=1,mole=true,grade=rank,familyName='龙系'})
            end
            for _,lang in ipairs(L.option('').values) do
                L.set(lang)
                local result=''
                repeat
                    assert(hud.show(pc,m))
                    result=result..texts()..'|'
                until not hud.page(1)
                local order={}
                for rank in result:gmatch('迷宫怪([A-Z])') do order[#order+1]=rank end
                assert(table.concat(order)=='XSAABCDEFG',result)
                assert(result:find('迷宫怪G')<result:find('山地怪') and result:find('山地怪')<result:find('海边怪'))
                assert(result:find('海边怪')<result:find('练到 30 级'))
                assert(hud.close())
                hud.forget()
            end
        """)

    def test_party_reason_keeps_the_entire_maze_list_on_single_rows(self):
        self.vm.execute("""
            local list={}
            for i,r in ipairs({
                {'S','极龙王','龙系'},{'A','白龙王','龙系'},{'A','死亡机器','物质系',2},
                {'A','古拉柯斯','恶魔系'},{'A','巴尔巴洛','？？？系',2},{'A','蓬莱大王','恶魔系',2},
                {'A','超级杀戮机器','物质系',1,true},{'A','神兽卡夏尔','自然系'},
                {'B','假太后','恶魔系'},{'C','时间至尊','恶魔系',2},
                {'C','暴雪巨人','物质系'},{'C','火焰战士','物质系'}}) do
                list[i]={kind="k"..i,grade=r[1],mole=true,name=r[2],familyName=r[3],count=r[4] or 1,
                    mode='required',action=r[5] and '队伍保护1只' or '必须抓',reason=r[5] and '另抓' or nil}
            end
            for _,size in ipairs({{1280,720,1},{1920,1080,1.5},{3840,2160,2}}) do
                vw,vh,dpi=table.unpack(size)
                assert(hud.show(pc,{items=list}))
                local t=texts()
                assert(not t:find('PgUp') and not hud.page(1),t)
                for _,r in ipairs(list) do
                    local label=r.action..(r.reason and ' · '..r.reason or '')
                    assert(t:find(r.name..'|'..r.familyName..'|'..label..'|× '..r.count,1,true),t)
                end
                local slot=shown().WidgetTree.RootWidget.children[1].Slot
                -- Each of the four headings and twelve rows is paid for just once.
                assert(math.abs(slot.Size.Y/slot.Size.X - (24+4*25+12*21)/316)<.001)
                assert(hud.close())
            end
        """)

    def test_one_oversized_translation_does_not_wrap_its_neighbors(self):
        self.vm.execute("""
            for _,lang in ipairs(L.option('').values) do
                L.set(lang)
                local required=L.t('必须抓','Required')
                local task={kind='k1',name='Short',count=2,mole=true,grade='A',familyName='ABC',action=required}
                local other={kind='k2',name='Long',count=1,mole=true,grade='A',familyName='ABC',
                    action=string.rep('W',40),reason=string.rep('Y',40)}
                assert(hud.show(pc,{items={task,other,task}}))
                local t=texts()
                local inline='Short|ABC|'..required..'|× 2'
                local _,after=t:find(inline,1,true)
                assert(after and t:find(inline,after+1,true),t)
                assert(t:find('Long|ABC|× 1|',1,true) and t:find('WWWW',1,true) and t:find('YYYY',1,true),t)
                assert(hud.close())
            end
        """)

    def test_sixteen_field_tasks_keep_the_item_bar_clear(self):
        self.vm.execute(r"""
            local base=StaticFindObject
            function StaticFindObject(path)
                if path:find('DataTable') then
                    local t=make('table')
                    function t:ForEachRow(fn)
                        for i=1,16 do
                            if path:find('MonsterKind') then fn(i,{id='k'..i,model_id='m'..i})
                            else fn(i,{id='m'..i,model_major_id=i,model_minor_id=1,model_name='Test'}) end
                        end
                    end
                    return t
                end
                if path:find('IconMonster') then return make('Texture') end
                return base(path)
            end
            local function run(width,height,d)
                vw,vh,dpi=width,height,d
                local list={}
                for i,r in ipairs({
                    {'A','库莎拉米','？？？系'},{'B','鬼王','僵尸系',1},{'F','神秘人偶','物质系'},
                    {'A','古拉柯斯','恶魔系',1,2},{'B','宇宙魅影','恶魔系',1,2},{'B','假太后','恶魔系'},
                    {'C','暴雪巨人','物质系'},{'A','盖蒙','恶魔系',0},{'A','凤凰','自然系',0}}) do
                    local team,optional=r[4]==1,r[4]==0
                    list[i]={kind="k"..i,grade=r[1],mole=true,name=r[2],familyName=r[3],count=r[5] or 1,
                        mode=optional and 'optional' or 'required',action=team and '队伍保护1只' or optional and '建议再抓' or '必须抓',
                        reason=team and '另抓' or optional and '技能预留' or nil}
                end
                for i,name in ipairs({'死亡机器','时间至尊','白龙王','阴影豹','机械龙','食火鸟','阴影'}) do
                    list[#list+1]={name=name,mode="training",action="练到 10 级",reason="Lv.1",kind="k"..(9+i),count=1}
                end
                local function check(position)
                    assert(hud.show(pc,{items=list},position))
                    local txt=texts(position)
                    local icons=0
                    local function walk(node)
                        if node.texture then icons=icons+1 end
                        for _,child in ipairs(node.children) do walk(child) end
                    end
                    local root=shown().WidgetTree.RootWidget
                    walk(root)
                    local slot=root.children[1].Slot
                    assert(txt:find('A 级')<txt:find('B 级') and txt:find('B 级')<txt:find('C 级') and txt:find('C 级')<txt:find('F 级'))
                    assert(txt:find('古拉柯斯|恶魔系|队伍保护1只 · 另抓|× 2',1,true))
                    if width==1280 then assert(icons==#list-7 and txt:find('1 / 2')) end
                    if width>=1920 then assert(icons==#list and not txt:find("PgUp")) end
                end
                check("right")
                check("left")
                table.remove(list,1)
                check("left")
                assert(hud.close())
            end
            run(3840,2160,2)
            run(1920,1080,1)
            run(1280,720,1)
        """)

    def test_first_catch_does_not_reorder_remaining_areas_or_maze_floors(self):
        self.vm.execute("""
            local m={items={
                {name='山地一',location='山地',count=1,groupOrder=1},
                {name='海边一',location='海边',count=1,groupOrder=2},
                {name='山地二',location='山地',count=1,groupOrder=1},
                {name='山地三',location='山地',count=1,groupOrder=1}}}
            for i,rank in ipairs({'A','B','F','C','A'}) do
                table.insert(m.items,{name='怪物'..rank..i,mole=true,grade=rank,count=1,groupOrder=10-i})
            end
            local function check()
                assert(hud.show(pc,m))
                local s=texts()
                local cursor=0
                for _,label in ipairs({'鼹鼠迷宫 · A 级','怪物A5','鼹鼠迷宫 · B 级',
                    '鼹鼠迷宫 · C 级','鼹鼠迷宫 · F 级','· 山地|','山地二','山地三','· 海边|'}) do
                    cursor=assert(s:find(label,cursor+1,true),s)
                end
                return s
            end
            local first=check()
            assert(first:find('怪物A1')<first:find('怪物A5') and first:find('山地一')<first:find('山地二'))
            table.remove(m.items,5)
            table.remove(m.items,1)
            local after=check()
            assert(not after:find('怪物A1') and not after:find('山地一'))
        """)

    def test_intact_groups_when_possible_repeat_header_only_when_needed(self):
        self.vm.execute("""
            local m={items={}}
            for i=1,30 do
                m.items[i]={name='目标 '..i,count=1,location=i<=10 and '高原' or i<=20 and '海岸' or '大树'}
            end
            assert(hud.show(pc,m))
            assert(texts():find('高原') and not texts():find('海岸') and texts():find('1 / 3'))
            assert(hud.page(1) and hud.show(pc,m) and texts():find('海岸') and not texts():find('大树'))
            for i=1,30 do m.items[i].location='高原' end
            assert(hud.show(pc,m) and texts():find('高原') and texts():find('2 / 2'))
        """)

    def test_catches_and_party_changes_keep_the_selected_floor_in_view(self):
        self.vm.execute("""
            local m={items={}}
            for i=1,24 do
                m.items[i]={name='目标 '..i,order=i,count=1,mole=true,grade=i<=9 and 'A' or i<=15 and 'B' or 'C'}
            end
            assert(hud.show(pc,m) and texts():find('1 / 3'))
            assert(hud.page(1) and hud.show(pc,m) and texts():find('2 / 3') and texts():find('B 级'))
            m.items[1].count=0
            assert(hud.show(pc,m) and texts():find('1 / 2') and texts():find('B 级'))
            -- Returning A to the party splits the floors again. Keep B,
            -- even though the temporarily adjacent A has more rows.
            m.items[1].count=1
            assert(hud.show(pc,m) and texts():find('2 / 3') and texts():find('B 级'))
            assert(hud.page(1) and hud.show(pc,m) and texts():find('C 级'))
            m.items[1].count=0
            assert(hud.show(pc,m) and texts():find('2 / 2') and texts():find('C 级'))
            assert(hud.close() and not hud.page(-1))
            assert(hud.show(pc,{status='正在扫描'}) and not hud.page(1))
            assert(hud.show(pc,m) and texts():find('2 / 2') and texts():find('C 级'))
            hud.close()
            hud.forget()
            assert(hud.show(pc,m) and texts():find('1 / 2') and texts():find('A 级'))
        """)

    def test_tracker_manual_page_is_immediate_and_cannot_resurrect_a_hidden_hud(self):
        self.vm.execute("""
            local tracker=require('scout_tracker')
            local raw={pairSession='field',registered={},monsters={}}
            local sample={search={wantedRoute={goals={goal={manual=true}},rows={},held={}},db={},
                raw=raw,policy={wantedEnabled=true,wantedSpecies={'goal'}}}}
            local members={}
            for i=1,24 do
                members[i]={name='目标 '..i,kind='test'..i,location='高原',count=1,action='必须抓',mode='required'}
            end
            local model={routeNotice={scouting=true,sections={{portraitKind='goal',members=members}}}}
            tracker.remember(sample,model,true)
            package.loaded.game_language={inField=function() return true end}
            package.loaded.roster={scoutSnapshot=function() return raw end}
            local covered=false
            local function tick(enabled) tracker.tick(enabled,true,function() return covered end,error) end
            tick(true)
            local first=shown()
            assert(first and texts():find('1 / 2') and tracker.page(1))
            assert(shown()==first)
            tick(true)
            assert(texts():find('2 / 2') and shown()~=first)
            covered=true
            second=second+1
            tick(true)
            assert(not shown() and not tracker.page(-1))
            covered=false
            second=second+1
            tick(true)
            assert(texts():find('2 / 2'))
            tick(false)
            assert(not shown() and not tracker.page(-1))
            tick(true)
            assert(texts():find('2 / 2'))
            tracker.reset()
            assert(not shown() and not tracker.page(1))
            tracker.remember(sample,model,true)
            tick(true)
            assert(texts():find('1 / 2'))
        """)

    def test_outline_or_shadow_can_be_missing_independently(self):
        self.vm.execute("""
            local construct=U.construct
            for _,missing in ipairs({'outline','shadow'}) do
                U.construct=function(kind)
                    local w=construct(kind)
                    if kind=='TextBlock' then
                        if missing=='outline' then w.Font.OutlineSettings=nil else w.SetShadowOffset=false end
                    end
                    return w
                end
                assert(hud.show(pc,data))
                local function check(n)
                    if n.kind=='TextBlock' then
                        if missing=='outline' then assert(n.ShadowOffset.Y==1)
                        else assert(n.Font.OutlineSettings.OutlineSize==1) end
                    end
                    for _,w in ipairs(n.children) do check(w) end
                end
                check(shown().WidgetTree.RootWidget)
                assert(hud.close() and not shown())
            end
        """)

    def test_world_change_destroyed_widget_reused_address_and_unrelated_view(self):
        self.vm.execute("""
            assert(hud.show(pc,data))
            local old=shown()
            old.visible=false; old.expired=true
            local other=make('UserWidget')
            other.id,other.name=old.id,old.name
            other.WidgetTree=make('WidgetTree'); other.WidgetTree.RootWidget=make('CanvasPanel')
            other.visible=true; other.foreign=true; live[#live+1]=other
            pc.expired=true
            pc=make('PC'); pc.world=make('World')
            assert(hud.show(pc,data) and shown()~=old and created==2)
            local second=shown()
            pc.world=make('World')
            assert(hud.show(pc,data) and shown()~=second and created==3)
            shown().visible=false
            assert(hud.show(pc,data) and shown() and created==4)
            assert(hud.close() and not shown() and other.visible)
        """)

    def test_build_failure_does_not_leak_tree_or_viewport_layer(self):
        self.vm.execute("""
            failOn='TextBlock'
            assert(not hud.show(pc,data) and not shown())
            failOn=nil
            assert(hud.show(pc,data))
            local initial=shown()
            reject=true; data.note='Updated'
            assert(not hud.show(pc,data) and shown()==initial)
            reject=false
            assert(hud.show(pc,data) and texts():find('Updated'))
            assert(hud.show(pc,nil) and not shown())
        """)
