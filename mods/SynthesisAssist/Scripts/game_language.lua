-- The game's language menu applies its nine language tags through UE's current culture.
-- Read its text language on the game thread, including at the title screen.
local M={}
local languages={en=true,fr=true,it=true,de=true,es=true,ja=true,ko=true}
local chinese={
    hans="zh-Hans",hant="zh-Hant",
    cn="zh-Hans",sg="zh-Hans",tw="zh-Hant",hk="zh-Hant",mo="zh-Hant",
}

function M.normalize(tag)
    if type(tag)~="string" then return nil end
    local normalized=tag:lower():gsub("_","-")
    local language,suffix=normalized:match("^(%a%a)(.*)$")
    if not language or (suffix~="" and not suffix:match("^%-[%w%-]+$"))
        or suffix:find("--",1,true) or suffix:sub(-1)=="-" then return nil end
    if languages[language] then return language end
    if language~="zh" then return nil end
    -- A neutral zh tag does not distinguish the two supported Chinese scripts.
    local first=suffix:match("^%-([a-z]+)")
    return chinese[first]
end

local function read()
    local library=StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
    if not library or not library:IsValid() then return nil end
    local value=library:GetCurrentLanguage()
    if value and type(value)~="string" then value=value:ToString() end
    return M.normalize(value)
end

function M.current()
    local ok,code=pcall(read)
    if ok then return code end
end

local function valid(object)
    return object and object:IsValid()
end

local function fieldPlayerReady(helpers,viewport)
    local gameplay=helpers.GetGameplayStatics()
    if not valid(gameplay) then return false end
    local pawn=gameplay:GetPlayerPawn(viewport,0)
    if not valid(pawn) then return false end
    -- Title and startup can already own a display pawn. Accept known field
    -- worlds here; the widget path handles the title and other menu scenes.
    local world=pawn:GetWorld()
    if not valid(world) then return false end
    local name=world:GetFName():ToString()
    if name~="L_Field" and not name:match("^PL_wm%d+_") then return false end
    local movement=StaticFindObject("/Script/Blossom.FieldPlayerMovementComponent")
    return valid(movement) and valid(pawn:GetComponentByClass(movement))
end

function M.inField(helpers,owner)
    local ok,ready=pcall(fieldPlayerReady,helpers,owner)
    return ok and ready==true
end

local function painted(widget,slate)
    if not valid(widget) or widget:HasAnyFlags(0x30) or not widget:IsVisible()
        or widget:GetRenderOpacity()<=0.01 then return false end
    if widget:IsInViewport() then return true end
    -- The title's nested widgets do not own a viewport entry. A positive
    -- allotted size distinguishes a laid-out child from an unshown instance.
    if not valid(slate) then return false end
    local size=slate:GetLocalSize(widget:GetCachedGeometry())
    return size.X>0 and size.Y>0
end

local screens={"UITitleScreenWidget","UITitleSelectLanguageWidget","UIMonsterMating_SelectParentAndChildWidget"}
local function gameScreenReady(viewport)
    local library=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not valid(library) then return false end
    local slate=StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
    for _,name in ipairs(screens) do
        local class=StaticFindObject("/Script/Blossom."..name)
        if valid(class) then
            local out,widgets={},{}
            library:GetAllWidgetsOfClass(viewport,out,class,false)
            -- Unwrap all RemoteUnrealParams before any further reflected call.
            for _,ref in ipairs(out) do
                widgets[#widgets+1]=ref.get and ref:get() or ref
            end
            for _,widget in ipairs(widgets) do
                local ok,shown=pcall(painted,widget,slate)
                if ok and shown then return true end
            end
        end
    end
    return false
end

-- Only used while deciding whether startup has applied the saved game
-- language. A viewport or a player controller alone can exist on the splash.
local function ready()
    local helpers=require("UEHelpers")
    local viewport=helpers.GetGameViewportClient()
    if not valid(viewport) then return false end
    local ok,found=pcall(fieldPlayerReady,helpers,viewport)
    return (ok and found) or gameScreenReady(viewport)
end

function M.ready()
    local ok,found=pcall(ready)
    return ok and found==true
end

return M
