-- Only the online shop's active buy list is eligible. All item IDs,
-- quantities, available gold and prices come from the current game session.
local locale=require("ui_locale")
local t=locale.t
local M={}
local panel,active,prompt,api,log,helpers,hotkeys
local lastScan,now,message,untilMs,lastButton=-1000,0,nil,0,false
local ownerHint,viewHint,watching,lastUI,diagnostic

local function valid(o) return o and o:IsValid() end
local function build()
    local pc=helpers.GetPlayerController()
    local function class(k) return StaticFindObject("/Script/UMG."..k) end
    local w=class("Default__WidgetBlueprintLibrary"):Create(pc,class("UserWidget"),pc)
    assert(valid(w),"No widget")
    local tree=w.WidgetTree
    if not valid(tree) then tree=StaticConstructObject(class("WidgetTree"),w);w.WidgetTree=tree end
    local function create(k) return StaticConstructObject(class(k),tree) end
    local canvas=create("CanvasPanel")
    tree.RootWidget=canvas
    local button=create("Button")
    pcall(function() button.IsFocusable=false end)
    local text=create("TextBlock")
    pcall(function()
        local font=text.Font
        font.Size=17
        text:SetFont(font)
        text:SetJustification(2)
    end)
    text:SetColorAndOpacity({SpecifiedColor={R=1,G=1,B=1,A=1},ColorUseRule=0})
    text:SetVisibility(3)
    local pad=button:SetContent(text)
    pcall(function() pad:SetPadding({Left=20,Right=20,Top=8,Bottom=8}) end)
    local slot=canvas:AddChildToCanvas(button)
    local centered=pcall(function()
        slot:SetAnchors({Minimum={X=0.5,Y=0},Maximum={X=0.5,Y=0}})
        slot:SetAlignment({X=0.5,Y=0})
    end)
    slot:SetPosition({X=centered and 0 or 18,Y=12})
    slot:SetAutoSize(true)
    canvas:SetVisibility(4)
    w:SetVisibility(4)
    w:AddToViewport(1100) -- below F4 and Mod Hub notices
    return {root=w,button=button,text=text}
end

local function panelReady()
    return panel and valid(panel.root) and panel.root:IsInViewport() and panel.root:IsVisible()
        and valid(panel.button) and valid(panel.text)
end
local function idleLabel()
    local language=locale.current()
    if panel.keys~=hotkeys or panel.language~=language then
        local hint=hotkeys~="" and t("hold",hotkeys) or t("total")
        panel.label=t("shopButton").."  ·  "..hint
        panel.keys,panel.language=hotkeys,language
    end
    return panel.label
end
local function show()
    if not panel then panel=build() end
    local value=message or idleLabel()
    if value~=panel.value then
        panel.text:SetText(FText(value))
        panel.button:SetBackgroundColor(prompt and {R=.72,G=.32,B=.045,A=1} or {R=.05,G=.32,B=.39,A=1})
        panel.value=value
    end
end
local function reset()
    if prompt then pcall(api.shop,3,0,0,0) end
    prompt,active,lastButton,message,untilMs=nil,nil,false,nil,0
    -- A paused UI can be replaced while the game remains in the same
    -- world. Re-discover it on resume, including when no new object fired.
    ownerHint,viewHint,lastUI,diagnostic,lastScan=nil,nil,nil,nil,-1000
    if panel then
        pcall(function() if valid(panel.root) then panel.root:RemoveFromParent() end end)
        panel=nil
    end
end
M.reset=reset
function M.init(native,util,logger)
    api,helpers,log=native,util,logger
    if api and api.shop and NotifyOnNewObject then
        -- Record references only. No UObject calls inside creation callbacks.
        local a=pcall(NotifyOnNewObject,"/Script/Blossom.UIItemShop",function(o) ownerHint=o end)
        local b=pcall(NotifyOnNewObject,"/Script/Blossom.UIItemShopWidget",function(o) viewHint=o end)
        watching=a and b
    end
end

local function visible(s)
    return valid(s.object) and valid(s.view) and s.view:IsVisible() and s.view:IsInViewport()
        and s.owner==s.object:GetAddress() and s.data==s.view:GetAddress()
        and api.shop(0,s.owner,s.data,0)==1
end
local function candidate(o,view)
    if not valid(o) or not valid(view) then return end
    local s={mode=4,owner=o:GetAddress(),data=view:GetAddress(),object=o,view=view}
    if visible(s) then return s end
end
local function find()
    local match=candidate(ownerHint,viewHint)
    if match then return match end
    if watching and lastUI and now-lastUI<5000 and not (valid(viewHint) and viewHint:IsInViewport()) then return end
    lastUI=now
    local views=FindAllOf("W_ItemShop_C") or {}
    local owners
    for _,view in ipairs(views) do
        if valid(view) and view:IsInViewport() and view:IsVisible() then
            owners=owners or FindAllOf("UIItemShop") or {}
            for _,o in ipairs(owners) do
                match=candidate(o,view)
                if match then ownerHint,viewHint=o,view;return match end
            end
            if diagnostic~=view:GetAddress() then
                diagnostic=view:GetAddress()
                log("Shop UI visible, awaiting online buy list. Owners: "..#owners)
            end
        end
    end
end
function M.current()
    if active and visible(active) then return active end
end

local warnings={
    [3]="soldOut",[5]="full",[6]="recheck",[7]="unverified",[8]="stopped",[9]="left"
}
local function quoteMessage()
    local confirm=hotkeys~="" and t("confirm",hotkeys) or t("confirmClick")
    return prompt.total.."\n"..confirm
end
function M.press(s)
    if not active or active~=s or not panelReady() or not visible(s) then reset();return end
    if prompt and now-prompt.at<500 then return end
    if message and not prompt and now<untilMs then return end
    local key=prompt and prompt.key or 0
    local result,lines,units,total,gold,token=api.shop(key==0 and 1 or 2,s.owner,s.data,key)
    prompt=nil
    if result==1 and token>0 and key==0 then
        prompt={at=now,key=token,total=t("quoteTotal",lines,units,total,gold)}
        message=quoteMessage()
        untilMs=now+15000
    else
        if result==2 then message=t("bought",units,total,gold-total)
        elseif result==4 then message=t("poor",total,gold)
        else message=t(warnings[result] or warnings[7]) end
        untilMs=now+3500
    end
    log("Shop: "..message)
    -- The native action may have replaced the overlay during this press.
    if not panelReady() then reset();return end
    show()
end
function M.update(time,enabled,keys)
    now=time
    if keys~=hotkeys then
        hotkeys=keys
        if prompt then message=quoteMessage() end
    end
    if not enabled or not api or not api.shop then
        if active then reset() end
        return
    end
    -- A rebuilt HUD is a new interaction, even when the game's buy list
    -- still has the same address. Never pair a press with a different button.
    if active and (not visible(active) or not panelReady()) then reset() end
    if not active then
        if now-lastScan<350 then return end
        lastScan=now
        active=find()
        if not active then return end
        log("Online shop buy list ready.")
    end
    if message and now>=untilMs then
        if prompt then api.shop(3,0,0,0) end
        prompt,message=nil,nil
    end
    show()
    local down=panel.button:IsPressed()
    local click=lastButton and not down and panel.button:IsHovered()
    lastButton=down
    if click then M.press(active) end
end
return M
