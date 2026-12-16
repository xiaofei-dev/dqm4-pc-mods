local M = {}
local postgameAreas={}
do
    local known={}
    for _,area in pairs(require("field_map_names")) do known[area]=true end
    for area in pairs(known) do
        local base=area:match("^(.+)_クリア後$")
        if base and known[base] then postgameAreas[area]=base end
    end
end
local okHelpers, helpers=pcall(require,"UEHelpers")
local cache, hooks, reports = {}, {}, {}
local lastWorld
local function valid(obj) return obj ~= nil and obj:IsValid() end

function M.reset()
    cache, lastWorld = {}, nil
end

-- FindAllOf returns independently constructed UObject handles. In contrast,
-- values in a reflected UFunction's output TArray are RemoteUnrealParams
-- borrowed from its argument storage and cannot be retained as actors.
local function nameOf(obj)
    if not valid(obj) then return "" end
    return obj:GetFName():ToString()
end

local function fullName(obj)
    if not valid(obj) then return "-" end
    return obj:GetFullName()
end

local function onSheet(path,sheet)
    if not sheet or not path then return false end
    for token in path:lower():gmatch("[^%s%./:]+") do
        if token==sheet or token=="pl_"..sheet then return true end
    end
    return false
end

local function namedSheet(path)
    for token in path:lower():gmatch("[^%s%./:]+") do
        local name=token:match("^pl_(wm%d+_[%w_]+)$")
        if name then return name end
    end
end

function M.scope(world,ctx,area)
    local physical=ctx and ctx.fieldWorld
    if not valid(physical) and okHelpers then
        local pc=helpers.GetPlayerController()
        if valid(pc) then physical=pc:GetWorld() end
    end
    local sheet=ctx and (ctx.physicalSheetKey or ctx.sheetKey or ctx.sheetBaseKey)
    local scope={world=world, physical=valid(physical) and physical or world, area=area,
        sheet=sheet and sheet:lower()}
    -- Only pair known pre/post-story areas. Never rewrite the loot key.
    if scope.sheet and area then
        scope.baseArea=postgameAreas[area]
        scope.baseSheet=scope.baseArea and scope.sheet:match("^(.+)_after$")
        -- Hub interiors share the town's physical world.
        if area:match("^拠点_") and scope.sheet:match("^wm000_town_") then
            scope.parent=scope.baseSheet and "wm000_town_after" or "wm000_town"
        end
    end
    scope.key=table.concat({world:GetAddress(),scope.physical:GetAddress(),scope.sheet or "",area or ""},"|")
    return scope
end

local function placement(obj,name)
    local value
    if name=="FieldSpawner" then value=obj.ExplorerSpawnerPlacementId
    elseif name=="FieldTresureBoxObject" or name=="FieldExamineBase" or name=="FieldPotObject"
            or name=="FieldContactGetObject" then
        value=obj.MinimapExplorerPlacementId or obj.ExplorerChestPlacementId
    end
    if type(value)=="userdata" or type(value)=="table" then value=value:ToString() end
    return type(value)=="string" and value or ""
end

local function sourceKey(obj,name)
    return placement(obj,name):match("^([^!]+)!.+$")
end

local function belongs(scope,obj,name)
    if name=="FieldSpawner" and obj._spawn_type~=3 and obj._spawn_type~=4 then return false end
    local area=scope.area and sourceKey(obj,name)
    local sharedPot=name=="FieldPotObject" and (scope.parent or scope.baseArea)
    if area and area~=scope.area and not (sharedPot and area==scope.baseArea) then return false end
    local owner=obj:GetWorld()
    local level=obj:GetLevel()
    if not valid(level) and not valid(owner) then return false end
    local a,b=scope.world:GetAddress(),scope.physical:GetAddress()
    local function direct(w)
        return valid(w) and (w:GetAddress()==a or w:GetAddress()==b)
    end
    local attached=direct(owner) or (valid(level) and direct(level.OwningWorld))
    if sharedPot then
        -- A room level is more specific than its shared town world. Never
        -- accept a neighbouring room, even for a keyless actor in overlap.
        local sub=namedSheet(fullName(level))
        local parent=namedSheet(nameOf(owner))
        local function shared(key)
            return scope.parent and (key==scope.parent or key=="wm000_town")
        end
        local declared=(not shared(sub) and sub) or (not shared(parent) and parent)
        if declared and declared~=scope.sheet and declared~=scope.baseSheet then return false end
        if area~=scope.area then return attached or
            (valid(level) and scope.loaded and scope.loaded[level:GetAddress()]) or false end
    elseif scope.sheet and not area then
        local declared=namedSheet(nameOf(owner)) or namedSheet(fullName(level))
        if declared and declared~=scope.sheet then return false end
    end
    if attached then return true end
    -- A streaming package can own the UObject wrapper while its actors are
    -- attached to the controller's field. An exact package or a native map
    -- prefix on a live actor identifies the selected floor across worlds.
    if scope.sheet and (onSheet(nameOf(owner),scope.sheet) or onSheet(fullName(obj),scope.sheet) or
            onSheet(fullName(level),scope.sheet)) then return true end
    return area~=nil and valid(level) and (level.bIsVisible or obj:WasRecentlyRendered(0.35))
end

function M.matches(scene,obj,name)
    return belongs(scene.scope,obj,name)
end

function M.actors(world, name, scope)
    scope=scope or M.scope(world)
    -- The minimap can be owned by a proxy, while the area map is owned
    -- by the physical field. Their global object scan is identical. Keep
    -- filtering by the full scope, including the owner and selected sheet.
    local id = scope.physical:GetAddress()
    if lastWorld ~= id then cache, lastWorld = {}, id end
    local c = cache[name]
    if not c then c = {items={},nextScan=0,nextFilter=0,revision=0}; cache[name]=c end
    if hooks[name] == nil then
        hooks[name] = pcall(NotifyOnNewObject, "/Script/Blossom." .. name, function(obj)
            local current = cache[name]
            if current then
                current.items[#current.items+1] = obj
                current.total=(current.total or 0)+1
                current.nextFilter=0
                current.revision=current.revision+1
            end
        end)
    end
    local now = os.time()
    if now >= c.nextScan then
        c.items = FindAllOf(name) or {}
        c.total = #c.items
        c.nextScan = now + (hooks[name] and 45 or 8)
        c.nextFilter=0
        c.revision=c.revision+1
    end
    if now<c.nextFilter and c.scope==scope.key then return c.filtered,c.revision,c.total end
    local result, keep, seen = {}, {}, {}
    for _, obj in ipairs(c.items) do
        if valid(obj) then
            local addr = obj:GetAddress()
            if not seen[addr] then
                seen[addr] = true
                keep[#keep+1] = obj
                local matched=belongs(scope,obj,name)
                if matched then result[#result+1] = obj end
                if name=="FieldPotObject" and #keep<=3 and (scope.parent or scope.baseArea) then
                    local level=obj:GetLevel()
                    M.report("pot-scope/"..#keep,string.format(
                        "sheet=%s source=%s owner=%s level=%s visible=%s matched=%s",
                        scope.sheet,sourceKey(obj,name) or "-",nameOf(obj:GetWorld()),
                        namedSheet(fullName(level)) or "-",tostring(valid(level) and level.bIsVisible),tostring(matched)))
                end
            end
        end
    end
    c.items,c.filtered,c.nextFilter,c.scope = keep,result,now+(name=="FieldSpawner" and 12 or 3),scope.key
    return result,c.revision,c.total
end

local function attach(scene, level, script)
    if valid(level) then scene.visible[level:GetAddress()] = true end
    if not valid(script) then return end
    local id = script:GetAddress()
    if scene.seen[id] then return end
    scene.seen[id] = true
    if script:IsA(scene.mapClass) then
        scene.maps[#scene.maps+1] = script
    elseif scene.fieldClass and script:IsA(scene.fieldClass) then
        scene.field = script._level_field_data
    end
end

function M.scene(world, mapClass, fieldClass, scope)
    scope=scope or M.scope(world)
    local scene = {world=world,scope=scope,maps={},visible={},seen={},mapClass=mapClass,fieldClass=fieldClass,
        levelCount=0,streamCount=0,objectMaps=0}
    local function inspect(w)
    local persistent = w.PersistentLevel
    if valid(persistent) then attach(scene,persistent,persistent.LevelScriptActor) end
    w.Levels:ForEach(function(_, ref)
        local level=ref:get()
        if not valid(level) then return end
        scene.levelCount=scene.levelCount+1
        if level.bIsVisible then attach(scene,level,level.LevelScriptActor) end
    end)
    -- This is the same accessor the game's SubLevelLoader uses to recover
    -- AFieldMapLevel from its ULevelStreaming object.
    if w.StreamingLevels then
        w.StreamingLevels:ForEach(function(_, ref)
            local stream=ref:get()
            if valid(stream) and stream:IsLevelLoaded() and stream:IsLevelVisible() then
                scene.streamCount=scene.streamCount+1
                attach(scene,stream:GetLoadedLevel(),stream:GetLevelScriptActor())
            end
        end)
    end
    end
    inspect(world)
    if scope.physical:GetAddress()~=world:GetAddress() then inspect(scope.physical) end
    scope.loaded=scene.visible
    if #scene.maps==0 then
        for _, map in ipairs(M.actors(world,"FieldMapLevel",scope)) do
            local level=map:GetLevel()
            if valid(level) and (level.bIsVisible or scene.visible[level:GetAddress()]) then
                attach(scene,level,map)
                scene.objectMaps=scene.objectMaps+1
            end
        end
    end
    return scene
end

function M.visible(scene,actor)
    if not valid(actor) then return false end
    local level=actor:GetLevel()
    if valid(level) and (level.bIsVisible or scene.visible[level:GetAddress()]) then return true end
    -- A recently drawn actor is positive evidence from this world even when
    -- a streaming level has not yet been exposed as visible to the wrapper.
    return actor.bHidden==false and actor:WasRecentlyRendered(0.35)
end

function M.report(tag,message)
    local prev=reports[tag]
    local now=os.time()
    if prev and (prev.message==message or now<prev.time+8) then return end
    reports[tag]={message=message,time=now}
    print("[MinimapExplorer] " .. tag .. " " .. message .. "\n")
end

return M
