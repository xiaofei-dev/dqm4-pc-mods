local version="1.1.12"
-- UE4SS can resolve require() with a custom searcher even when Lua's
-- package.searchpath cannot find the file. Use the game's relative paths.
local roots={"ue4ss/Mods/","Mods/","DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/"}
for i=#roots,1,-1 do
    package.path=roots[i].."PartySwap/Scripts/?.lua;"..roots[i].."ModHub/Scripts/?.lua;"..package.path
end
local locale=require("ui_locale")
local t=locale.t
local logic=require("party_logic")
local shop=require("party_shop")
local settings=require("party_settings")
local helpers=require("UEHelpers")

local function log(msg)
    print("[PartySwap] "..tostring(msg).."\n")
end
local delay=math.max(1000,math.min(5000,settings.hold_ms))
local keyName=settings.key==0x79 and "F10" or ("VK 0x%X"):format(settings.key)
local padName="A / ×"
local padStatus
local hub,hasOnlineGuard,refreshSchema
-- Registered clients wait for the first active payload, including on reload
-- with the online shop already open. Standalone mode is selected below.
local enabled,keyboard,gamepad,feedback=false,true,true,true
local swapEnabled,shopEnabled=true,true
local Marathon,Vip,Ring=1,2,4
local dlcMask,requested,nextCheck,lastBonus=-1,0,0,nil
local rewardFactor,ringMinutes,vipMinutes=3,0,0
local function cooldownMinutes(value)
    local m=tonumber(value)
    return (m==10 or m==5 or m==1) and m or 0
end
local preferencesLoaded=false
local function launcherPresent()
    -- UE4SS normally runs from Binaries/Win64. Relative paths work with a
    -- full-width ４ in the game directory even on a non-Japanese Windows locale.
    local paths={"../../../DQM4Launcher.exe","DQM4Launcher.exe"}
    local appdata=os and os.getenv and os.getenv("LOCALAPPDATA")
    if appdata then paths[#paths+1]=appdata.."/DQM4Launcher/DQM4Launcher.exe" end
    for _,path in ipairs(paths) do
        local f=io.open(path,"rb")
        if f then f:close();return true end
    end
    return false
end
-- Mod Hub drops unregistered values when it saves a schema. Keep an existing
-- preference if the game was started directly, e.g. during an upgrade.
local function previousSettings()
    -- Match the Hub's entry point before reading any preferences. In a
    -- dual install an empty active directory means first launch. Only
    -- scripts-only SDK layouts need to search all settings paths.
    local candidates=roots
    for _,root in ipairs(roots) do
        local entry=io.open(root.."ModHub/Scripts/main.lua","r")
        if entry then
            entry:close()
            candidates={root}
            break
        end
    end
    for _,root in ipairs(candidates) do
        for _,file in ipairs({"settings/PartySwap.lua","PartySwap.settings.lua"}) do
            local f=io.open(root.."ModHub/"..file,"r")
            if f then
                local text=f:read(512*1024) or ""
                f:close()
                return text
            end
        end
    end
    return ""
end
-- Rebuilding translated labels must not attach extra callbacks or change settings.
local linked=os and os.getenv and os.getenv("DQM4_LAUNCHER_ACTIVE")=="1"
local found=not linked and launcherPresent()
local saved=previousSettings()
-- Mod Hub persists tabs by their translated title. Register in the saved
-- language immediately so the first schema doesn't reset a localized tab.
locale.follow(saved:match('\n        language = "([%a%-%/]+)",'))
local keepToggle=linked or saved:find("\n        showLauncher = ",1,true)~=nil or (found and not (os and os.getenv))
-- Old switches are invalid list values. Migrate each enabled switch on
-- first registration only. Reset then uses the original game settings.
local migrated={}
for id,value in pairs({bonus="10",ring="5",vip="5"}) do
    if saved:find("\n        "..id.." = true,",1,true) then migrated[id]=value end
end
local function guide() return t(found and "notLinked" or "missing") end
local function command() return '"'..t("path")..'" --steam %command%' end
local function hint()
    hub.notice(table.concat({guide(),t("options"),command(),t("quote")},"\n"),10)
end
local function launcherOption(tab)
    local opt={tab=tab,label=t("picker"),global=true}
    local warning=t("risk").."\n"..t("penalty")
    if keepToggle then
        opt.id,opt.kind,opt.default="showLauncher","bool",true
        opt.startupOnly=linked==true
        if not linked then
            local note=t(found and "pending" or "absent")
            opt.onText=note
            opt.offText=t("off").." · "..note
        end
    else
        opt.id,opt.kind="setupLauncher","action"
        opt.button=t(found and "setup" or "install")
    end
    opt.help=(linked and t("pickerHelp") or (guide().."\n"..command())).."\n"..warning
    return opt
end
local function schema()
    local features,controls=t("features"),t("controls")
    local function toggle(tab,id,suffix)
        local opt={tab=tab,id=id,kind="bool",label=t(id)..(suffix or ""),default=true,help=t(id.."Help")}
        if id=="shop" and hasOnlineGuard then
            opt.help=opt.help.."\n"..t("shopGuard")
        elseif id=="keyboard" or id=="gamepad" then
            -- Either action can use the shortcut. Older Hub versions ignore
            -- the list form, so the runtime check remains authoritative.
            opt.disabledBy={{all={{by="field",is=false},{by="shop",is=false}},text=t("noAction")}}
        elseif id=="feedback" then
            opt.disabledBy={
                {by="field",is=false,text=t("disabled")},
                {all={{by="keyboard",is=false},{by="gamepad",is=false}},text=t("noInput")},
            }
        end
        return opt
    end
    local function dlcOption(id,bit)
        local opt={tab="DLC",id=id,kind="list",label=t(id),help=t(id.."Help")}
        if bit==Marathon then
            opt.default=migrated[id] or "3"
            opt.values={"3","5","10","20"}
            opt.names={["3"]=t("baseReward"),["5"]="×5",["10"]="×10",["20"]="×20"}
        else
            opt.default=migrated[id] or "original"
            opt.values={"original","10","5","1"}
            opt.names={original=t("originalWait")}
            for _,n in ipairs({10,5,1}) do opt.names[tostring(n)]=t("minutes",n) end
        end
        if dlcMask<0 or (dlcMask & bit)==0 then
            -- Mod Hub's disabledBy compares a setting with a literal. This
            -- menu is rebuilt on every language or availability change.
            -- Keep the actual option so returning owners retain their preference.
            opt.disabledBy,opt.disabledIf="language",locale.token()
            opt.disabledText=t(dlcMask<0 and "dlcPending" or "dlcNeeded")
            opt.help=opt.disabledText.." · "..opt.help
        end
        return opt
    end
    return locale.withLanguage({
        protocol=1,id="PartySwap",name="Party Swap",version=version,noPresets=true,
        description=t("desc",keyName,padName,delay/1000),tabs={features,"DLC",controls},
        options={
            toggle(features,"field"),toggle(features,"shop"),launcherOption(features),
            dlcOption("ring",Ring),dlcOption("vip",Vip),dlcOption("bonus",Marathon),
            toggle(controls,"keyboard"," · "..keyName),toggle(controls,"gamepad"," · "..padName),
            toggle(controls,"feedback"),
        }
    })
end
local function register()
    local client=require("modhub.client")
    hasOnlineGuard=type(client.online)=="function"
    client.register(schema())
    hub=client
    if not keepToggle then
        client.onAction(function(id) if id=="setupLauncher" then hint() end end)
    end
end
local registered,reason=pcall(register)
if not registered then
    hub=nil
    enabled=tostring(reason):find("module 'modhub.client' not found",1,true)~=nil
    log(enabled and "Standalone mode (no Mod Hub)." or "Mod Hub unavailable, Party Swap stopped: "..tostring(reason))
end

local function loadNative()
    local paths={}
    for _,root in ipairs(roots) do paths[#paths+1]=root.."PartySwap/Scripts/party_swap_117.dll" end
    local file=package.searchpath and package.searchpath("party_logic",package.path)
    if file then paths[#paths+1]=file:gsub("[^/\\]+$","party_swap_117.dll") end
    local tried={}
    for _,path in ipairs(paths) do
        if not tried[path] then
            tried[path]=true
            local ok,open,err=pcall(package.loadlib,path,"luaopen_party_swap")
            if ok and type(open)=="function" then
                local api=open()
                assert(type(api)=="table" and type(api.dlc)=="function" and type(api.poll)=="function" and type(api.action)=="function"
                    and type(api.supported)=="function" and type(api.decide)=="function","Invalid PartySwap DLL")
                log("DLL loaded: "..path)
                return api
            end
            log("Load failed: "..path.." / "..tostring(err or open))
        end
    end
    error("party_swap_117.dll unavailable")
end
local loaded,api=pcall(loadNative)
local failure
if not loaded then
    log(api)
    failure="loadError"
    api=nil
else
    local ok,supported=pcall(api.supported)
    if not ok or not supported then
        log("Unsupported game version: "..tostring(supported))
        failure="unsupported"
        api=nil
    end
end
local function status(msg,level,notify)
    if not hub then return end
    msg=t(msg)
    hub.status(msg,level)
    if notify and feedback and swapEnabled then hub.notice("Party Swap · "..msg,3) end
end
local keyReserved=false
local function ready()
    if failure then status(failure,"warn")
    elseif hub and not preferencesLoaded then status("waitingHub","info")
    elseif not enabled then status("off","info")
    elseif not (swapEnabled or shopEnabled) then status("noAction","info")
    elseif keyboard and keyReserved then status("hubKey","warn")
    elseif not ((keyboard and settings.key~=0) or (gamepad and settings.pad~=0)) then
        status("noInput","warn")
    elseif gamepad and settings.pad~=0 and padStatus~=1 then
        status(padStatus==-1 and "padError"
            or "waiting",padStatus==-1 and "warn" or "info")
    else status("ready","ok") end
end

-- Mod Hub can take F10 while the mod is running. Check the persisted
-- binding at both ends of a hold. Never read files in the per-frame path.
local function hubClaimsKey()
    if not hub or not keyboard or settings.key==0 then return false end
    local root=require("language_follow").hubRoot()
    if not root then return false end
    local store=require("mh.store")
    local data=store.loadFile(root.."settings/ModHub.lua") or store.loadFile(root.."ModHub.settings.lua")
    local name=data and data.values and data.values["menu.key"] or "F4"
    return name==keyName or (Key and Key[name]==settings.key) or false
end
local function checkBinding()
    local ok,claimed=pcall(hubClaimsKey)
    local reserved=not ok or claimed
    if reserved~=keyReserved then keyReserved=reserved;ready() end
    return keyReserved
end

local function valid(o) return o and o:IsValid() end
local function name(o) return o:GetClass():GetFName():ToString() end
local function id(o) return valid(o) and o:GetAddress() or 0 end
local function same(a,b) return id(a)~=0 and id(a)==id(b) end
local modes={LevelFieldState_Playable=1}

-- The physical floor (PL_*) and the persistent player world (L_Field)
-- may have different controllers. Use the actual viewport player as anchor.
local function player(pc)
    local viewport=helpers.GetGameViewportClient()
    local gameplay=helpers.GetGameplayStatics()
    if valid(viewport) and valid(gameplay) then
        local pawn=gameplay:GetPlayerPawn(viewport,0)
        if valid(pawn) then return pawn end
    end
    if valid(pc.Pawn) then return pc.Pawn end
end
local function fieldScore(f,world,pawn,root)
    if not valid(f) then return 0 end
    local data=f._level_field_data
    if not valid(data) or not valid(data.level_field_state_manager) then return 0 end
    if same(pawn,data.player) then return 3 end
    local fw=f:GetWorld()
    if same(root,fw) then return 2 end
    if same(world,fw) then return 1 end
    return 0
end
local function fieldIn(world,pawn,root)
    local selected,best,tied=nil,0,false
    local function consider(f)
        local score=fieldScore(f,world,pawn,root)
        if score>best then selected,best,tied=f,score,false
        elseif score>0 and score==best and not same(f._level_field_data,selected._level_field_data) then
            tied=true
        end
    end
    local cls=StaticFindObject("/Script/Blossom.LevelField")
    local function inspect(w)
        if not valid(cls) or not valid(w) then return end
        local level=w.PersistentLevel
        local script=valid(level) and level.LevelScriptActor or nil
        if valid(script) and script:IsA(cls) then consider(script) end
    end
    inspect(root)
    if not same(root,world) then inspect(world) end
    for _,f in ipairs(FindAllOf("LevelField") or {}) do consider(f) end
    if tied then return nil,"ambiguous field" end
    if not selected then return nil,"no active field" end
    return selected
end
local function window(pc,other,mode)
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local cls=StaticFindObject("/Script/UMG.UserWidget")
    if not valid(lib) or not valid(cls) then return false,"UI unavailable" end
    local widgets={}
    local function collect(context)
        local list={}
        lib:GetAllWidgetsOfClass(context,list,cls,true)
        -- Resolve the entire borrowed array before calling another UFunction.
        for _,ref in ipairs(list) do
            local widget=ref
            if ref.get then widget=ref:get() end
            if widget then widgets[#widgets+1]=widget end
        end
    end
    collect(pc)
    if other then collect(other) end
    for _,w in ipairs(widgets) do
        if valid(w) and w:IsVisible() then
            local n=name(w)
            -- Mod Hub and other interactive overlays. Ignore the transparent
            -- noninteractive guidance widgets created by the other mods.
            if n=="UserWidget" and w:GetVisibility()==0 then return false,"overlay" end
            if n=="W_MonsterSwap_C" then return false,"swap already open" end
            if mode==1 and (n=="W_BattleTop_C" or n=="W_MainMenu_C" or n=="W_ItemShop_C") then
                return false,"menu"
            end
        end
    end
    return true
end

local watching,frameTime
local function scene()
    local pc=helpers.GetPlayerController()
    if not valid(pc) then return nil,"no controller" end
    if shopEnabled then
        local s=shop.current()
        if s then
            local ok,why=window(pc,nil,4)
            if ok then return s end
            return nil,why
        end
    end
    if not swapEnabled then return nil,"field disabled" end
    if watching then return nil,"refreshing" end
    local world=pc:GetWorld()
    if not valid(world) then return nil,"no world" end
    local pawn=player(pc)
    local root=valid(pawn) and pawn:GetWorld() or nil
    local f,why=fieldIn(world,pawn,root)
    if not f then return nil,why end
    local data=f._level_field_data
    if not valid(data) then return end
    local mgr=data.level_field_state_manager
    if not valid(mgr) then return end
    local state=mgr._level_field_state
    if not valid(state) then return end
    local mode=modes[name(state)]
    if not mode then return nil,"state "..name(state) end
    local other=valid(root) and not same(root,world) and pawn or nil
    local allowed,blocked=window(pc,other,mode)
    if not allowed then return nil,blocked end
    local owner=data.field_ui_manager
    if not valid(owner) then return nil,"no UI owner for "..name(state) end
    return {mode=mode,owner=id(owner),data=id(data),state=id(state),manager=mgr,
        pawn=id(pawn),controllerWorld=id(world),playerWorld=id(root)}
end

local messages={
    [2]="Roster verified. ChangeCharacter queued.",
    [-1]="The game rejected this formation.",[-2]="This screen is not ready.",
    [-3]="Formation or screen changed. Cancelled.",[-4]="A row is empty.",
    [-5]="Invalid formation.",[-6]="Unsupported game version.",
    [-7]="Swap editor is busy.",[-8]="Roster changed after sync. Check both rows.",
    [-9]="Native call failed. Disabled until reload.",
    [-10]="Roster changed but field refresh not confirmed. No second swap."
}
local function route(s,source)
    if source==1 and checkBinding() then return "hubKey" end
    if s.mode==4 then shop.press(s);return "shop" end
    if not swapEnabled or s.mode~=1 then return -2 end
    local result=api.action(1,s.mode,s.owner,s.data)
    if result==2 then
        watching={manager=s.manager,world=s.controllerWorld,previous=s.state,started=frameTime}
    end
    log(("Direct swap field, splitWorld=%s, result=%s"):format(
        tostring(s.playerWorld~=s.controllerWorld),tostring(result)))
    return result
end
local results={
    [2]="swapped",[-1]="noReserve",[-2]="busy",[-3]="changed",[-4]="empty",
    [-5]="invalid",[-6]="unsupported",[-7]="editor",[-8]="verify",[-9]="fault",[-10]="refresh",
    ["Blocked: refreshing"]="swapping",["other input"]="interrupted",["screen changed"]="retry",
    ["Blocked: overlay"]="overlay",["Blocked: field disabled"]="disabled",
    ["Blocked: swap already open"]="editor",["Blocked: no active field"]="scene",
    ["Blocked: ambiguous field"]="moving"
}
local function report(code)
    if code=="shop" or code=="hubKey" then return end
    log(messages[code] or code)
    if code==2 and watching then return end
    if code==-9 then failure=results[code];api=nil end
    status(results[code] or "fieldOnly",
        code==2 and "ok" or "warn",true)
end
-- Read the game's state only. There is no retry, fallback menu or second
-- roster mutation if the world is destroyed or an event takes over.
local function observeRefresh(now)
    local w=watching
    if not w then return end
    local pc=helpers.GetPlayerController()
    if not valid(pc) or id(pc:GetWorld())~=w.world or not valid(w.manager)
        or now-w.started>=8000 then
        watching=nil
        report(-10)
        return
    end
    local current=w.manager._level_field_state
    if not valid(current) then return end
    local state=name(current)
    if state=="LevelFieldState_ChangeCharacter" and not w.entered then
        w.entered=true
        log("Field entered ChangeCharacter.")
    elseif state=="LevelFieldState_Playable" and (w.entered or id(current)~=w.previous) then
        watching=nil
        log(("Field returned to Playable in %d ms, animation state observed=%s."):format(
            now-w.started,tostring(w.entered==true)))
        status(results[2],"ok",true)
    elseif state~="LevelFieldState_ChangeCharacter" and state~="LevelFieldState_Playable" then
        watching=nil
        log("Field refresh interrupted by "..state)
        report(-10)
    end
end
local lastRefusal
local function decide(ticket,s,reason)
    local accepted=api.decide(ticket,s and s.mode or 0,s and s.owner or 0,s and s.data or 0)
    local why=not accepted and (reason or (s and "native not ready, mode="..s.mode or "not armed")) or nil
    if why and why~=lastRefusal then log("A passed through: "..why) end
    lastRefusal=why
    return accepted
end
local step,reset=logic.new(scene,route,report,delay,decide)
shop.init(api,helpers,log)
local previous=0
local function clearInput()
    watching,lastRefusal,previous=nil,nil,0
    reset()
    shop.reset()
end
-- The native module survives Lua reloads. Drop any pending controller hold
-- and restore only the reward row this DLL owns. Do not touch saved timers.
local parked=false
local function park()
    if parked or not api then return end
    clearInput()
    api.poll(0,0,delay)
    api.dlc(0,3,0,0)
    parked=true
    nextCheck,lastBonus,padStatus=0,nil,nil
end
if hub then
    hub.onApply(function(values,active,changed,first)
        local wasEnabled=enabled
        enabled=false
        clearInput()
        if locale.apply(values.language,changed,first) or next(migrated) then
            migrated={}
            refreshSchema=true
        end
        if not linked and not first and values.showLauncher==true then
            for _,key in ipairs(changed) do if key=="showLauncher" then hint();break end end
        end
        keyboard,gamepad,feedback=values.keyboard~=false,values.gamepad~=false,values.feedback~=false
        swapEnabled,shopEnabled=values.field~=false,values.shop~=false
        local choice=tonumber(values.bonus)
        local factor=(choice==5 or choice==10 or choice==20) and choice or 3
        if factor~=rewardFactor then lastBonus=nil end
        rewardFactor=factor
        ringMinutes,vipMinutes=cooldownMinutes(values.ring),cooldownMinutes(values.vip)
        requested=(rewardFactor~=3 and Marathon or 0) | (vipMinutes>0 and Vip or 0) |
            (ringMinutes>0 and Ring or 0)
        preferencesLoaded=true
        nextCheck=0
        enabled=active==true
        if first or enabled~=wasEnabled then
            log(enabled and "Mod Hub active." or (hasOnlineGuard and hub.online() and
                "Paused by Mod Hub online guard." or "Disabled in Mod Hub."))
        end
        ready()
    end)
end
-- Without a saved Mod Hub choice, DLC options stay at game defaults.
local function update()
    if not api then return end
    if not enabled then park();return end
    parked=false
    local hotkeys=swapEnabled or shopEnabled
    local now,source,ticket,fire,connected=api.poll(hotkeys and keyboard and settings.key or 0,
        hotkeys and gamepad and settings.pad or 0,delay)
    local newPress=source==1 and previous~=1
    if newPress then checkBinding() end
    if now>=nextCheck then
        if not newPress and (nextCheck==0 or keyReserved or shop.current()) then checkBinding() end
        nextCheck=now+1000
        local wanted=preferencesLoaded and requested or 0
        local mask,result,distance,changed=api.dlc(wanted,rewardFactor,ringMinutes,vipMinutes)
        if mask~=dlcMask then
            dlcMask=mask
            log("DLC availability mask: "..mask)
            refreshSchema=true
        end
        if changed~=0 then log("Shortened active timers: "..changed) end
        if result~=lastBonus then
            log(("Expedition: status=%s, top distance=%s, selected=x%d"):format(result,distance,rewardFactor))
            lastBonus=result
        end
    end
    frameTime=now
    if watching then observeRefresh(now) end
    local keys={}
    if keyboard and not keyReserved and settings.key~=0 then keys[#keys+1]=keyName end
    if gamepad and connected==1 and settings.pad~=0 then keys[#keys+1]=padName end
    shop.update(now,shopEnabled and source~=-1,table.concat(keys," / "))
    if connected~=padStatus then
        padStatus=connected
        log("A input adapter: "..tostring(connected))
        ready()
    end
    if source==1 and not keyReserved and source~=previous then log("Hold detected: "..keyName) end
    if fire then log("Long A detected, controller "..(source-1)) end
    previous=source
    step(now,source==1 and keyReserved and -2 or source,ticket,fire)
end
local function syncHub()
    -- A new schema revision invalidates the previous revision's payload.
    -- Read pending pause/settings changes before sending a replacement, then
    -- send it in this same turn so no incoming message is skipped next frame.
    hub.tick()
    if refreshSchema then
        refreshSchema=false
        hub.register(schema())
        hub.tick()
    end
end
local function tick()
    if hub then
        local ok,err=pcall(syncHub)
        if not ok then
            enabled,hub=false,nil
            log("Mod Hub error, Party Swap stopped until reload: "..tostring(err))
        end
    end
    if locale.poll() then
        refreshSchema=true
        clearInput()
        ready()
    end
    local ok,why=pcall(update)
    if not ok then
        clearInput()
        log(why)
        status("swapError","warn",true)
    end
    return false
end
ready()
if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1,tick)
else
    LoopInGameThreadWithDelay(20,tick)
end
log("1.1.12 build 122 "..(api and ("ready, keyboard 0x%X, XInput 0x%X."):format(settings.key,settings.pad) or failure))
