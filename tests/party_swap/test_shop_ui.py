"""Packaged shop control and checkout confirmation tests, no UE4SS process."""
import os
from pathlib import Path
from lupa.lua54 import LuaRuntime
vm=LuaRuntime()
scripts=Path(__file__).resolve().parents[2]/"mods/PartySwap/Scripts"
vm.globals().root=Path(os.getenv("PARTY_SWAP_TEST_SCRIPTS",scripts)).resolve().as_posix()
vm.execute(r"""
package.path=root.."/?.lua"
local locale=require("ui_locale")
local t=locale.t
for _,code in ipairs({"en","fr","it","de","es","zh-Hans","zh-Hant","ja","ko"}) do
locale.set(code)
local translations=0
locale.t=function(...)
    translations=translations+1
    return t(...)
end
package.loaded.party_shop=nil
local shop=require("party_shop")
locale.t=t
local live,pressed,hover=true,false,true
local text,rootWidget,button,label
local function noop() end
local function obj(id)
    return setmetatable({
        IsValid=function() return true end, IsVisible=function() return true end,
        IsInViewport=function() return true end,GetAddress=function() return id end,
        IsPressed=function() return pressed end, IsHovered=function() return hover end,
        SetText=function(_,v) text=v end
    },{__index=function()return noop end})
end
local owner,view=obj(1),obj(2)
function FindAllOf(name)
    if name=="UIItemShop" then return {owner} end
    if name=="W_ItemShop_C" then return {view} end
end
function StaticFindObject(n)
    local u=obj(3)
    u.name=n
    function u:Create()
        rootWidget=obj(4);rootWidget.WidgetTree=obj(5)
        return rootWidget
    end
    return u
end
function StaticConstructObject(class)
    local w=obj(6)
    if class.name=="/Script/UMG.Button" then button=w end
    if class.name=="/Script/UMG.TextBlock" then label=w end
    function w:AddChildToCanvas() return obj(7) end
    function w:SetContent() return obj(8) end
    return w
end
FText=function(s) return s end
local count,checks,cancels=0,0,0
local poor,replaceOnQuote=false,false
local function native(op,own,v,key)
    if op==3 then cancels=cancels+1;return 9 end
    assert(own==1 and v==2)
    if op==0 then return live and 1 or 9 end
    if op==1 then
        checks=checks+1
        if replaceOnQuote then
            function rootWidget:IsInViewport() return false end
        end
        if poor then return 4,3,9,100,99,0 end
        return 1,3,9,100,123,40
    end
    assert(op==2 and key==40)
    count=count+1
    return 2,3,9,100,123,0
end
local ui={GetPlayerController=function() return obj(42) end}
shop.init({shop=native},ui,noop)
local function tick(t,en) shop.update(t,en~=false,"F10 / A") end
live=false
for frame=-1000,0 do tick(frame) end
assert(not shop.current() and translations==0)
live=true;tick(500);assert(shop.current() and text:find("F10 / A"))
local idle,translated=text,translations
for _=1,100 do tick(501) end
assert(translations==translated and translated==2)
locale.set(code=="en" and "zh-Hans" or "en")
tick(502);assert(text~=idle and text==t("shopButton").."  ·  "..t("hold","F10 / A"))
locale.set(code)
shop.update(503,true,"");assert(text==t("shopButton").."  ·  "..t("total"))
tick(504);assert(text==idle)
pressed=true;tick(510);tick(530);assert(checks==0)
pressed=false;tick(550);assert(checks==1 and count==0 and text==t("quoteTotal",3,9,100,123).."\n"..t("confirm","F10 / A"))
pressed=true;tick(580);pressed=false;tick(600);assert(count==0)
-- The Hub can claim F10 while a quote is visible. Keep the bill and its
-- original deadline, but never display an unavailable confirmation key.
shop.update(700,true,"A")
assert(text==t("quoteTotal",3,9,100,123).."\n"..t("confirm","A"))
shop.update(800,true,"")
assert(text==t("quoteTotal",3,9,100,123).."\n"..t("confirmClick"))
assert(checks==1 and count==0)
tick(1200);shop.press(shop.current());assert(count==1 and text==t("bought",9,100,23))
tick(1300);shop.press(shop.current());assert(count==1 and checks==1)
poor=true;tick(5000);shop.press(shop.current());assert(text==t("poor",100,99) and count==1)
poor=false;tick(9000);shop.press(shop.current());tick(24000);assert(cancels==1)
shop.press(shop.current());live=false;tick(24500);assert(not shop.current() and cancels==2)
live=true;tick(25000);shop.press(shop.current());tick(25005,false);assert(cancels==3 and not shop.current())
shop.update(26000,true,"")
shop.press(shop.current())
assert(text==t("quoteTotal",3,9,100,123).."\n"..t("confirmClick"))
shop.reset()
assert(count==1 and cancels==4)
-- A stale mouse-down must not turn into a confirmation when the same
-- shop survives replacement of the mod's own widget tree.
tick(27000);shop.press(shop.current())
pressed=true;tick(27600)
local old=rootWidget
function old:IsInViewport() return false end
pressed=false;tick(27620)
assert(count==1 and cancels==5,"checkout crossed a destroyed shop button")
assert(rootWidget~=old and shop.current())
pressed=true;tick(27640);pressed=false;tick(27660)
assert(count==1 and text:find(t("quoteTotal",3,9,100,123),1,true))
-- Losing only a child is enough to end a quote, including a hotkey
-- confirmation between frames while the parent is still in the viewport.
function button:IsValid() return false end
tick(28200)
assert(count==1 and cancels==6 and text==idle)
shop.press(shop.current())
tick(28800)
function label:IsValid() return false end
shop.press(shop.current())
assert(count==1 and cancels==7 and not shop.current())
tick(28801);assert(shop.current() and text==idle)
replaceOnQuote=true
shop.press(shop.current())
assert(count==1 and cancels==8 and not shop.current())
replaceOnQuote=false
tick(28802);assert(shop.current() and text==idle)
shop.reset()
end
print("PASS: 9 languages, click only, shop HUD, cost and balance, second press, ignored double-click, poor, expiry, exit, F4 off.")
""")
