-- Read-only scene checks for the start and end of a hold. No native writes.
local helpers=require("UEHelpers")
local M={}

local function valid(o) return o and o:IsValid() end
local function name(o) return o:GetClass():GetFName():ToString() end
local function id(o) return valid(o) and o:GetAddress() or 0 end
local function same(a,b)
    local address=id(a)
    return address~=0 and address==id(b)
end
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

function M.current(shop,swapEnabled,shopEnabled,watching)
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
    local stateName=name(state)
    local mode=modes[stateName]
    if not mode then return nil,"state "..stateName end
    local other=valid(root) and not same(root,world) and pawn or nil
    local allowed,blocked=window(pc,other,mode)
    if not allowed then return nil,blocked end
    local owner=data.field_ui_manager
    if not valid(owner) then return nil,"no UI owner for "..stateName end
    return {mode=mode,owner=id(owner),data=id(data),state=id(state),manager=mgr,
        pawn=id(pawn),controllerWorld=id(world),playerWorld=id(root)}
end

-- Read the game's state only. There is no retry, fallback menu or second
-- roster mutation if the world is destroyed or an event takes over.
function M.observe(w,now,log)
    local pc=helpers.GetPlayerController()
    if not valid(pc) or id(pc:GetWorld())~=w.world or not valid(w.manager)
        or now-w.started>=8000 then
        return -10
    end
    local current=w.manager._level_field_state
    if not valid(current) then return end
    local state=name(current)
    if state=="LevelFieldState_ChangeCharacter" and not w.entered then
        w.entered=true
        log("Field entered ChangeCharacter.")
    elseif state=="LevelFieldState_Playable" and (w.entered or id(current)~=w.previous) then
        log(("Field returned to Playable in %d ms, animation state observed=%s."):format(
            now-w.started,tostring(w.entered==true)))
        return 2
    elseif state~="LevelFieldState_ChangeCharacter" and state~="LevelFieldState_Playable" then
        log("Field refresh interrupted by "..state)
        return -10
    end
end

return M
