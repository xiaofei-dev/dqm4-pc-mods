"""Exercise Party Swap with Mod Hub 1.3.2. Simulate UE, the clock and the native DLL.

Pass the Hub Scripts directory as argv[1]. No files in the game tree are touched.
"""
import os
from pathlib import Path
import shutil
import sys
import tempfile

from lupa.lua54 import LuaRuntime


def run(hub, scripts):
    old = Path.cwd()
    with tempfile.TemporaryDirectory() as tmp:
        mods = Path(tmp) / "ue4ss/Mods"
        shutil.copytree(hub, mods / "ModHub/Scripts")
        (mods / "ModHub/settings").mkdir()
        shutil.copytree(scripts, mods / "PartySwap/Scripts", ignore=shutil.ignore_patterns("*.dll"))
        try:
            os.chdir(tmp)
            LuaRuntime().execute(SCENARIO)
        finally:
            os.chdir(old)


SCENARIO = r"""
package.path="ue4ss/Mods/ModHub/Scripts/?.lua"
package.cpath=""
local shared,logs={},{}
ModRef={GetSharedVariable=function(_,k) return shared[k] end,
        SetSharedVariable=function(_,k,v) shared[k]=v end}
local out=print
function print(s) logs[#logs+1]=s end
os.getenv=function(k) if k=="DQM4_LAUNCHER_ACTIVE" then return "1" end end
local tick
function LoopInGameThreadWithDelay(_,fn) tick=fn end
local ms,press,source,guardVisible,available=100,false,0,false,7
local key,pad,mask,multiplier,ring,vip
local polls,dlcCalls,shopCalls,quotes,cancels,orders,removed=0,0,0,0,0,0,0
local function noop() end
local function obj(address)
    return setmetatable({
        IsValid=function() return true end, GetAddress=function() return address end,
        IsVisible=function() return true end, IsInViewport=function() return true end,
        IsPressed=function() return press end, IsHovered=function() return true end,
        RemoveFromParent=function() removed=removed+1 end,
    },{__index=function() return noop end})
end
local owner,view,controller=obj(1),obj(2),obj(3)
package.preload.UEHelpers=function() return {GetPlayerController=function() return controller end} end
package.preload.game_language=function() return {ready=function() return false end} end
function FindAllOf(name)
    if name=="W_OnlineShop_ItemMenu_List_C" and guardVisible then return {view} end
    if name=="UIItemShop" then return {owner} end
    if name=="W_ItemShop_C" then return {view} end
end
function StaticFindObject()
    local u=obj(4)
    function u:Create() local w=obj(5);w.WidgetTree=obj(6);return w end
    return u
end
function StaticConstructObject()
    local w=obj(7)
    function w:AddChildToCanvas() return obj(8) end
    function w:SetContent() return obj(9) end
    return w
end
FText=function(t) return t end
local api={supported=function() return true end,
    poll=function(k,p)
        key,pad=k,p
        polls=polls+1
        return ms,source,0,false,1
    end,
    dlc=function(m,f,r,v)
        dlcCalls=dlcCalls+1
        mask,multiplier,ring,vip=m,f,r,v
        return available,m&1,1000,0
    end,
    action=function() error("unexpected field swap") end,
    decide=function() return false end,
    shop=function(op,owner,view,token)
        shopCalls=shopCalls+1
        if op==3 then cancels=cancels+1;return 9 end
        assert(owner==1 and view==2)
        if op==0 then return 1 end
        if op==1 then
            quotes=quotes+1
            return 1,3,9,100,123,quotes
        end
        assert(op==2 and token==quotes)
        orders=orders+1
        return 2,3,9,100,123,0
    end,
}
package.loadlib=function() return function() return api end end
local reg,guard=require("mh.registry"),require("mh.online")
guard.clock=function() return ms/1000 end
dofile("ue4ss/Mods/PartySwap/Scripts/main.lua")
local client,shop,locale=require("modhub.client"),require("party_shop"),require("ui_locale")
local function frames(n)
    for i=1,n do
        ms=ms+20
        reg.tick()
        tick()
    end
end
local function order()
    press=true;frames(1)
    press=false;frames(1)
end
local function offline()
    assert(key==0 and pad==0 and mask==0 and multiplier==3 and ring==0 and vip==0)
    assert(not client.isActive() and not shop.current())
end
for i=1,32 do tick() end
offline()
assert(polls==1 and dlcCalls==1 and shopCalls==0)
-- A cold start inside a guarded screen must stay idle.
reg.setOnline("W_NetworkMenu_C")
frames(5)
local e=assert(reg.entries.PartySwap)
assert(e.version=="1.1.12")
assert(reg.stateOf(e)=="paused" and e.model.state.active and not e.schema.onlineSafe)
assert(polls==1 and dlcCalls==1 and shopCalls==0)
assert(e.model:get("showLauncher") and e.model.byId.showLauncher.startupOnly)
local function settings(values)
    for k,v in pairs(values) do e.model:set(k,v) end
    reg.changed(e)
    frames(3)
end
-- Test all combinations against the Hub's real disabledWhen logic.
for flags=0,15 do
    local f,s,k,p=flags&1~=0,flags&2~=0,flags&4~=0,flags&8~=0
    settings({field=f,shop=s,keyboard=k,gamepad=p})
    for _,id in ipairs({"keyboard","gamepad"}) do
        local locked,why=e.model:isDisabled(id)
        assert(locked==(not f and not s))
        if locked then assert(why==locale.t("noAction")) end
    end
    local locked,why=e.model:isDisabled("feedback")
    assert(locked==(not f or not k and not p))
    if locked then assert(why==locale.t(f and "noInput" or "disabled")) end
end
assert(polls==1 and dlcCalls==1)
settings({bonus="20",ring="1",vip="5",showLauncher=false})
reg.setOnline(nil)
frames(4)
assert(client.isActive() and shop.current() and key==0x79 and pad==0x1000)
assert(mask==7 and multiplier==20 and ring==1 and vip==5)
order()
assert(quotes==1 and orders==0)
-- Queue both a partial hold and a schema refresh before the guard fires.
source=1
frames(35)
available=6
local previousChecks=dlcCalls
for i=1,50 do frames(1);if dlcCalls~=previousChecks then break end end
assert(dlcCalls==previousChecks+1 and quotes==1 and orders==0)
local oldRev=e.schemaRev
guardVisible=true
for i=1,guard.STEP*#guard.CLASSES do if guard.tick() then break end end
assert(guard.reason()=="W_OnlineShop_ItemMenu_List_C")
reg.setOnline(guard.reason())
frames(1)
offline()
assert(cancels==1 and orders==0 and removed>=1 and client.online())
local p,d,c=polls,dlcCalls,shopCalls
reg.setPauseAll(false)
frames(720)
assert(e.schemaRev>oldRev and not e.stale and reg.stateOf(e)=="paused")
for _,lang in ipairs({"en","fr","it","de","es","zh-Hant","ja","ko","zh-Hans"}) do
    settings({language=lang})
    assert(e.model.byId.shop.help:find(locale.t("shopGuard"),1,true))
    assert(e.model:get("bonus")=="20" and not e.model:get("showLauncher"))
end
assert(polls==p and dlcCalls==d and shopCalls==c and orders==0)
-- Turning off the guard immediately permits a new quote, never the old one.
assert(guard.reset())
reg.setOnline(nil)
available=7
frames(65)
assert(client.isActive() and not client.online() and shop.current())
assert(quotes==1 and orders==0,"a held key crossed the guard")
source=0;frames(1)
order()
assert(quotes==2 and orders==0)
-- Even with an already eligible quote, pausing on mouse-down cancels it.
frames(30)
press=true;frames(1)
reg.setOnline("W_NetworkMenu_C")
frames(1);offline()
press=false;frames(1)
assert(cancels==2 and orders==0)
e.model:setActive(false);reg.changed(e)
reg.setOnline(nil)
frames(4);offline()
assert(not reg.loadData("PartySwap").active and not e.model:get("showLauncher"))
e.model:setActive(true);reg.changed(e)
frames(5)
assert(client.isActive() and shop.current() and mask==7 and multiplier==20 and ring==1 and vip==5)
assert(orders==0 and quotes==2)
settings({keyboard=false,gamepad=false})
assert(key==0 and pad==0 and shop.current())
order();frames(30);order()
assert(orders==1 and quotes==3)
-- Remapping the Hub in the same session reserves that key immediately.
-- Opening/closing the Hub via long F10 must neither quote nor confirm.
settings({keyboard=true,gamepad=true})
local store=require("mh.store")
local function menu(key)
    assert(store.saveFile("ue4ss/Mods/ModHub/settings/ModHub.lua","",{values={["menu.key"]=key}}))
end
frames(200)
menu("F10")
source=1;frames(60)
assert(quotes==3 and orders==1,"Hub F10 created a quote")
menu("F4")
frames(60)
assert(quotes==3,"rebinding during hold must not arm the same press")
source=0;frames(2)
source=1;frames(60)
assert(quotes==4 and orders==1,"fresh F10 after rebinding must work")
source=0;frames(2)
source=1;frames(20)
menu("F10")
frames(40)
assert(orders==1,"Hub took F10 during hold but a purchase was made")
source=0;frames(2)
order()
assert(orders==2,"mouse confirmation must still work")
-- Hub failure must never promote a managed mod to standalone mode.
client.tick=function() error("simulated Hub failure") end
frames(1)
assert(mask==0 and key==0 and pad==0 and not shop.current())
local before=polls
frames(10)
assert(before==polls and not table.concat(logs):find("failed",1,true),table.concat(logs))
out("PASS: Party Swap real Hub client, registry, online shop guard, 16 dependency combinations, 9 languages, quote and hold cancellation, resume, disabled state and Hub failure")
"""

if __name__ == "__main__":
    default = Path(__file__).resolve().parents[2] / "mods/PartySwap/Scripts"
    run(Path(sys.argv[1]).resolve(), Path(os.getenv("PARTY_SWAP_TEST_SCRIPTS", default)).resolve())
