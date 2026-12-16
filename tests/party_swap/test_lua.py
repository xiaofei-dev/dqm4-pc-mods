"""Exercise the packaged code with a mock UE4SS environment, without launching the game."""
import os
from pathlib import Path
from lupa.lua54 import LuaRuntime

root=Path(__file__).resolve().parents[2]
scripts=Path(os.getenv("PARTY_SWAP_TEST_SCRIPTS",root/"mods/PartySwap/Scripts")).resolve()
runtime=LuaRuntime()
runtime.globals().directory=scripts.as_posix()
runtime.execute(r"""
package.path=directory.."/?.lua"
local logic=require("party_logic")
for _,src in ipairs({1,2,3,4,5}) do
    for _,scenario in ipairs({"normal","short","lost","switch","other","startup","gap","block",
        "map","world","battle","menu","menuClose","newTicket","noFire","rejected","declined","lostAfter"}) do
        local mode=(scenario=="menu" or scenario=="menuClose") and 2 or scenario=="battle" and 3 or 1
        local root,requests,decisions,reports,ticket=1,0,0,0,src>1 and 1 or 0
        local tick=logic.new(function()
            if scenario=="block" then return nil end
            return {mode=mode,owner=mode,data=100,pawn=9,controllerWorld=root,playerWorld=1,state=mode}
        end,function(s)
            assert(s.mode==mode)
            requests=requests+1
            return scenario=="declined" and -1 or 2
        end,function(result)
            if type(result)=="number" then
                assert(result==(scenario=="declined" and -1 or 2))
                reports=reports+1
            end
        end,1000,function(serial,s)
            decisions=decisions+1
            assert(serial>0)
            return s and scenario~="rejected"
        end)
        if scenario~="startup" then tick(0,0,0,false) end
        for i=1,230 do
            local t=i*20
            local input=src
            if i==20 then
                if scenario=="lost" then input=-1 end
                if scenario=="switch" then input=src%5+1 end
                if scenario=="other" then input=-2 end
                if scenario=="gap" then tick(t+400,src,ticket,false) end
                if scenario=="menuClose" then mode=1 end
                if scenario=="map" then mode=3 end
                if scenario=="world" then root=11 end
                if scenario=="newTicket" then ticket=99 end
            end
            if scenario=="short" and i>=50 then input=0 end
            if scenario=="lostAfter" and i==52 then input=-1 end
            tick(t,input,ticket,i==51 and src>1 and scenario~="noFire")
            if i<=50 then assert(requests==0) end
        end
        local expected=scenario=="normal" or scenario=="battle" or scenario=="menu" or scenario=="declined"
            or scenario=="lostAfter" or (src==1 and (scenario=="noFire" or scenario=="rejected"))
        assert(requests==(expected and 1 or 0),scenario.."/"..src)
        assert(reports==requests)
    end
end
print("PASS: 90 keyboard and native A ticket, cancellation and strict same-screen cases.")
""")
runtime.execute(r"""
local pendingRefs=0
local function obj(n,id)
    return {IsValid=function()return true end, GetAddress=function()return id end,
        GetClass=function()return {GetFName=function()return {ToString=function()return n end}end}end,
        IsVisible=function()assert(pendingRefs==0,"out array expired");return true end,
        IsA=function(self,c)return c.type==n end,
        GetVisibility=function()return 0 end}
end
local world=obj("World",1)
local pc=obj("Controller",2)
function pc:GetWorld()return world end
local root=world
local pawn=obj("FieldPlayer",20)
function pawn:GetWorld() return root end
local gameplay,viewport=obj("GameplayStatics",21),obj("GameViewportClient",22)
function gameplay:GetPlayerPawn(v,index) assert(v==viewport and index==0);return pawn end
local f=obj("LevelField",3)
function f:GetWorld() return root end
local data=obj("LevelFieldData",4); f._level_field_data=data
data.player=pawn
local mgr=obj("LevelFieldStateManager",5);data.level_field_state_manager=mgr
data.field_ui_manager=obj("FieldUIManager",6)
local menu=obj("UIMainMenu",7)
menu._level_field_data=data
local battle=obj("BattleUIManager",8)
battle._top_select=obj("BattleUITopSelect",9)
local list={LevelField={f},UIMainMenu={menu},BattleUIManager={battle}}
local widgets={}
local menuContext=pc
local lib=obj("Library",10)
function lib:GetAllWidgetsOfClass(p,out,c,top)
    assert(pendingRefs==0)
    if p~=menuContext then return end
    pendingRefs=#widgets
    for _,w in ipairs(widgets) do
        out[#out+1]={get=function()pendingRefs=pendingRefs-1;return w end}
    end
end
function FindAllOf(n) return list[n] end
function StaticFindObject(path)
    if path:find("Library") then return lib end
    local o=obj("class",11);o.type=path:match("%.([^%.]+)$");return o
end
package.preload.UEHelpers=function()return {GetPlayerController=function()return pc end,
    GetGameViewportClient=function()return viewport end,GetGameplayStatics=function()return gameplay end}end
local source,now,actions=0,0,{}
local frame=0
local queueAt,behavior
local entered,returned,failed=0,0,0
package.preload.party_visual=function() error("no opacity adapter allowed") end
local api={supported=function() return true end,
    dlc=function() return 0,0,0,0 end,
    decide=function(ticket,mode,owner,d) return mode~=0 and ticket==39 and owner==5+mode and d==4 end,
    poll=function(k,p,ms)
        if queueAt and now>queueAt then
            if behavior=="interrupt" then
                mgr._level_field_state=obj("LevelFieldState_Encount",93)
                queueAt=nil
            elseif behavior~="stall" then
                if now-queueAt<420 then
                    mgr._level_field_state=obj("LevelFieldState_ChangeCharacter",94)
                else
                    mgr._level_field_state=obj("LevelFieldState_Playable",95)
                    queueAt=nil
                end
            end
        end
        assert(k==0x79 and p==0x1000 and ms==1000)
        frame=source>=2 and frame+1 or 0
        return now,source,frame>0 and 39 or 0,frame==51,1
    end,
    action=function(op,m,o,d)
        assert(op==1 and m==1 and o==6 and d==4)
        actions[#actions+1]=m
        queueAt=now
        return 2
    end}
package.loadlib=function(file,entry)
    assert(file:match("party_swap_117.dll$") and entry=="luaopen_party_swap")
    return function()return api end
end
EngineTickAvailable=true
local tick
function LoopInGameThreadAfterFrames(n,fn) assert(n==1);tick=fn end
local out=print
print=function(s)
    assert(not s:find("%.lua:"),s)
    if s:find("entered ChangeCharacter") then entered=entered+1 end
    if s:find("returned to Playable") then
        assert(not queueAt and s:find("observed=true"))
        returned=returned+1
    end
    if s:find("field refresh not confirmed") then failed=failed+1 end
end
dofile(directory.."/main.lua")
local function press(screen,overlay,input,change)
    mgr._level_field_state=obj("LevelFieldState_"..screen,55)
    widgets={}
    if screen=="MainMenu" then widgets={obj("W_MainMenu_C",13)} end
    if screen=="Battle" then widgets={obj("W_BattleTop_C",14)} end
    if overlay then widgets[#widgets+1]=obj(overlay,16) end
    source=0;now=now+20;tick()
    source=input or 1
    local before=#actions
    for i=1,150 do
        if change and i==20 then change() end
        now=now+20
        tick()
    end
    assert(#actions==before or #actions==before+1)
    source=0
    for i=1,12 do now=now+20;tick() end
end
press("Playable");press("MainMenu");press("Battle")
assert(table.concat(actions)=="1")
press("Loading");press("Encount");press("MonsterMating");press("Battle","UserWidget")
press("Playable","W_MonsterSwap_C");press("EventUpdate")
assert(#actions==1)
out("PASS: field swap only, menu and battle pass through, 6 additional blocked scenes.")
-- Dungeon playback: player and the main Field actor stay in L_Field,
-- while UEHelpers resolves a controller on PL_wm006_Dungeon00_14.
local physical=world
root=obj("L_Field",25)
root.PersistentLevel=obj("Level",26)
root.PersistentLevel.LevelScriptActor=f
local old=obj("LevelField",27)
old.GetWorld=pc.GetWorld
old._level_field_data=obj("LevelFieldData",28)
old._level_field_data.level_field_state_manager=mgr
old._level_field_data.player=obj("FieldPlayer",29)
list.LevelField={old,f}
menuContext=pawn
press("Playable",nil,2);press("MainMenu",nil,2);press("Battle",nil,2)
assert(table.concat(actions)=="11")
-- Without FindAllOf on L_Field, the level script itself still binds to the pawn.
list.LevelField={old}
press("Playable");menuContext=pc;press("MainMenu")
assert(#actions==3)
press("Playable",nil,2,function() world=obj("NewFloor",31) end)
world=physical
press("MainMenu",nil,2,function() pawn=obj("FieldPlayer",32);pawn.GetWorld=f.GetWorld end)
pawn=data.player
press("Playable","UserWidget",2)
press("MainMenu",nil,2,function() mgr._level_field_state=obj("LevelFieldState_Playable",99) end)
local duplicate=obj("LevelField",45)
duplicate.GetWorld=f.GetWorld
duplicate._level_field_data=old._level_field_data
duplicate._level_field_data.player=pawn
list.LevelField={duplicate,f}
press("Playable",nil,2)
assert(#actions==3)
out("PASS: split dungeon keyboard and A, viewport widgets, stale actor, level script, floor and pawn changes, ambiguous data.")
list.LevelField={f}
press("Playable",nil,2,function() widgets={obj("W_MonsterSwap_C",80)} end)
assert(#actions==3)
press("Playable",nil,2)
press("Playable",nil,2)
assert(#actions==5 and not package.loaded.party_visual)
assert(entered==5 and returned==5 and failed==0)
behavior="interrupt"
press("Playable",nil,2)
assert(failed==1 and #actions==6 and returned==5)
behavior="stall"
press("Playable")
now=now+8100;tick()
assert(failed==2 and #actions==7 and returned==5)
out("PASS: delayed animation, return to playable, encounter interrupt and timeout without retry.")
out("PASS: direct action once per hold, manual editor blocks a pending hold, no opacity adapter.")
""")
