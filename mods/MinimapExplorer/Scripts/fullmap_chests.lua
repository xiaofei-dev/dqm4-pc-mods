-- Positions come only from game actors, spawners and previously observed coordinates.
local mapNames = require("field_map_names")
local potLoot = require("pot_loot")
local sources = require("field_sources")
local checks = require("medal_checks")
local positionCache=require("field_chest_cache").new()
local M = {}
local tables, mapClass, chestClass

local designPoints, scanned = {}, {}
local directIndex
local retryAt = 0
local slots = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten" }
local chestSymbols = { ["宝箱"]=true, ["茶宝箱"]=true, ["緑宝箱"]=true }
local medalNames = { ["ちいさなメダル"]=true, ["小さなメダル"]=true, ["Mini Medal"]=true }

local function valid(v) return v ~= nil and v:IsValid() end
local function str(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    return v:ToString()
end

local function dataTable(folder, name)
    local path = "/Game/DataTable/Parameter/Field/" .. folder .. "/" .. name .. "." .. name
    local obj = StaticFindObject(path)
    if not valid(obj) then obj = LoadAsset(path) end
    if valid(obj) then return obj end
end


local function readPlacements(target, info, data, mode)
    data:ForEachRow(function(_, row)
        local area, id = str(row.field_map_id), str(row.id)
        if area == "" or id == "" then return end
        local key = area .. "!" .. id
        if id:find("!", 1, true) then
            if id:match("^([^!]+)!") ~= area then return end
            key = id
        end
        if mode == "random" and info[key] then return end
        local bucket = target[area]
        if not bucket then bucket = { fixed={}, random={} }; target[area] = bucket end
        if mode == "fixed" then
            local symbol = str(row.symbol)
            local item=str(row.item)
            local kind=str(row.kind)
            local medal=(medalNames[item] or medalNames[kind]) and
                (not potLoot.symbol(symbol) or type(row.num)~="number" or row.num>0)
            info[key] = {symbol=symbol, item=item, dynamic=false, chest=chestSymbols[symbol], medal=medal,
                hasItem=potLoot.hasItem(kind,item,row.num)}
            if not chestSymbols[symbol] and not medal then return end
        else
            local itemCount, medalIndices, chestIndices, mimicIndices = 0, {}, {}, {}
            local itemIndices,potIndices={},{}
            local mimicTargets,mimicChests,untypedMimics={},{},{}
            local symbol,item,allChests,ordinal=nil,nil,true,0
            for _, s in ipairs(slots) do
                if (row["probability_" .. s] or 0) > 0 then
                    local thisSymbol, thisItem = str(row["symbol_" .. s]), str(row["item_" .. s])
                    local spawnKind=str(row["spawn_kind_"..s])
                    if potLoot.symbol(thisSymbol) then potIndices[ordinal]=true end
                    if symbol == nil then symbol = thisSymbol elseif symbol ~= thisSymbol then symbol = false end
                    if item == nil then item = thisItem elseif item ~= thisItem then item = false end
                    -- The game's compiled list appends only positive-weight raw
                    -- slots, including monsters.
                    if spawnKind=="擬態" then
                        mimicIndices[ordinal]=true
                        if thisItem~="" then
                            local owner=thisItem:match("^([^!]+)!.+$")
                            if not thisItem:find("!",1,true) then mimicTargets[ordinal]=area.."!"..thisItem
                            elseif owner==area then mimicTargets[ordinal]=thisItem end
                        end
                        if chestSymbols[thisSymbol] then mimicChests[ordinal]=true
                        elseif thisSymbol=="" then untypedMimics[ordinal]=true end
                    else
                        itemIndices[ordinal]=potLoot.hasItem(spawnKind,thisItem,row["max_num_"..s])
                        if chestSymbols[thisSymbol] then chestIndices[ordinal]=true else allChests=false end
                        if medalNames[thisItem] or medalNames[spawnKind] then
                            medalIndices[ordinal]=true
                        end
                        itemCount=itemCount+1
                    end
                    ordinal=ordinal+1
                end
            end
            if itemCount>0 and allChests then
                for index in pairs(untypedMimics) do mimicChests[index]=true end
            end
            info[key] = {symbol=symbol or nil, item=item or nil, dynamic=true, itemIndices=itemIndices,
                potIndices=next(potIndices) and potIndices or nil,
                chest=allChests and (itemCount>0 or next(mimicChests)~=nil),
                medalIndices=next(medalIndices) and medalIndices or nil,
                mimicIndices=next(mimicIndices) and mimicIndices or nil,
                mimicTargets=next(mimicTargets) and mimicTargets or nil,
                mimicChests=next(mimicChests) and mimicChests or nil,
                mixedChestIndices=not allChests and next(chestIndices) and chestIndices or nil}
            if not next(mimicChests) and (itemCount==0 or (not allChests and not next(medalIndices))) then return end
        end
        bucket[mode][key] = true
    end)
end

local function initialize()
    if tables then return tables end
    if os.time() < retryAt then return end
    retryAt = os.time() + 15
    local map = dataTable("FieldMap", "DT_FieldMap")
    local fixed = dataTable("FieldItemArrangement", "DT_FieldFixedItemPlacement")
    local random = dataTable("FieldItemArrangement", "DT_FieldRandomItemPlacement")
    if not map or not fixed or not random then
        sources.report("field-tables",("ready map=%s fixed=%s random=%s"):format(tostring(map~=nil),tostring(fixed~=nil),tostring(random~=nil)))
        return
    end
    local result = { sheets={}, areas={}, info={}, mimicOwners={} }
    map:ForEachRow(function(_, row)
        local area, key = str(row.id), str(row.asset_identifier)
        if area ~= "" and key ~= "" then result.sheets[area] = key end
    end)
    readPlacements(result.areas, result.info, fixed, "fixed")
    readPlacements(result.areas, result.info, random, "random")
    -- A monster placement can be shared by more than one random-item row.
    -- In that case only the live monster spawner can identify its source.
    for key, info in pairs(result.info) do
        for _, target in pairs(info.mimicTargets or {}) do
            local owner = result.mimicOwners[target]
            if owner == nil then result.mimicOwners[target] = key
            elseif owner ~= key then result.mimicOwners[target] = false end
        end
    end
    local sheets, placements, chests=0,0,0
    for _ in pairs(result.sheets) do sheets=sheets+1 end
    local fixedMedals,randomMedals=0,0
    for _,info in pairs(result.info) do
        placements=placements+1
        if info.medal then fixedMedals=fixedMedals+1 end
        if info.medalIndices then randomMedals=randomMedals+1 end
    end
    for _, area in pairs(result.areas) do for _, group in pairs(area) do
        for _ in pairs(group) do chests=chests+1 end
    end end
    sources.report("field-tables",("sheets=%d placements=%d tracked=%d fixedMedals=%d randomPools=%d"):format(sheets,placements,chests,fixedMedals,randomMedals))
    tables = result
    return tables
end

function M.collectibleInfo(key)
    local db = initialize()
    return db and db.info[key]
end

-- Use the field's own placement table, even for floors with no chests.
-- Looking up a map ID never depends on which actors have streamed in.
function M.sheetForMap(mapId)
    local area=mapNames[mapId]
    if not area then return end
    local db=initialize()
    return db and db.sheets[area]
end

function M.isMedal(key,ctx)
    local info=M.collectibleInfo(key)
    if not info then return end
    if not info.dynamic then return info.medal end
    if not info.medalIndices or not ctx then return end
    local opened,choice,raw
    if ctx.currentChestChoice then choice=ctx.currentChestChoice(key)
    elseif ctx.isOpened then opened,choice,raw=ctx.isOpened("random",key) end
    return checks.confirmed(info,opened,choice,raw)
end

function M.isMimic(key,ctx,rawChoice)
    local info=M.collectibleInfo(key)
    if not info or not info.mimicIndices then return end
    if rawChoice==nil and ctx and ctx.isOpened then
        local opened,choice
        opened,choice,rawChoice=ctx.isOpened("random",key)
    end
    if info.mimicIndices[rawChoice] then return true,info.mimicTargets and info.mimicTargets[rawChoice] end
end

function M.mimicTarget(key,rawChoice)
    local info=M.collectibleInfo(key)
    return info and info.mimicTargets and info.mimicTargets[rawChoice]
end

function M.mimicTargetUnique(key,target)
    local db = initialize()
    return db ~= nil and type(key) == "string" and db.mimicOwners[target] == key
end

local function loadPositions(db,ctx)
    if not db or db.positionsReady or not ctx.isOpened or os.time()<(db.cacheRetry or 0) then return end
    db.cacheRetry=os.time()+5
    if not db.probe then
        for _,batch in pairs(db.areas) do
            local key=next(batch.fixed)
            if key then db.probe=key;break end
        end
    end
    -- The native bridge only returns booleans for the supported executable.
    if not db.probe or type(ctx.isOpened("fixed",db.probe))~="boolean" then return end
    db.positionsReady=true
    positionCache.load(function(key,sheet)
        local area=key:match("^([^!]+)!")
        local bucket=db.areas[area]
        return bucket and (bucket.fixed[key] or bucket.random[key]) and
            (db.sheets[area] or ""):lower()==sheet
    end)
    for key,p in pairs(positionCache.byKey) do
        local area=key:match("^([^!]+)!")
        designPoints[area]=designPoints[area] or {}
        if not designPoints[area][key] then designPoints[area][key]=p end
    end
end

local function recordPosition(area,key,p,physicalSheet,fromSpawner)
    if not p or type(p.x)~="number" or type(p.y)~="number" or type(p.z)~="number" or
            not (math.abs(p.x)<10000000 and math.abs(p.y)<10000000 and math.abs(p.z)<10000000) or
            (p.x==0 and p.y==0 and p.z==0) then return end
    designPoints[area]=designPoints[area] or {}
    local prior=designPoints[area][key]
    -- An authored spawner is stationary. A live chest can be pushed or play
    -- an opening animation, and a detached actor can briefly report zero.
    if prior and (prior.placementAnchor or (not fromSpawner and not prior.cached)) then p=prior
    else
        p.placementAnchor=fromSpawner or nil
        designPoints[area][key]=p
    end
    if not tables or not tables.positionsReady or not physicalSheet or
            (tables.sheets[area] or ""):lower()~=physicalSheet then return end
    local bucket=tables.areas[area]
    if bucket and (bucket.fixed[key] or bucket.random[key]) then positionCache.observe(physicalSheet,key,p) end
end

function M.placementAnchor(key)
    local area=type(key)=="string" and key:match("^([^!]+)!.+$")
    local p=area and designPoints[area] and designPoints[area][key]
    if p and p.placementAnchor then return p end
end

function M.observeLivePickup(ctx,row)
    local key=row and row.placementId
    local area=type(key)=="string" and key:match("^([^!]+)!.+$")
    if not area or not ctx or not tables or not tables.positionsReady then return end
    local bucket=tables.areas[area]
    if not bucket or (not bucket.fixed[key] and not bucket.random[key]) then return end
    local world=ctx.fieldWorld or ctx.world
    if not valid(world) then return end
    local sheet=world:GetFName():ToString():lower():match("^pl_(wm%d+_[%w_]+)$")
    local selected=ctx.physicalSheetKey or ctx.sheetKey or ctx.sheetBaseKey
    if not selected or selected:lower()~=sheet or (tables.sheets[area] or ""):lower()~=sheet then return end
    if mapNames[ctx.mapId] and mapNames[ctx.mapId]~=area then return end
    if type(row.x)=="number" and type(row.y)=="number" and type(row.z)=="number" and
            (row.x~=0 or row.y~=0 or row.z~=0) then
        recordPosition(area,key,{x=row.x,y=row.y,z=row.z},sheet)
    end
end

local function bindClasses()
    if valid(chestClass) then return true end
    mapClass = StaticFindObject("/Script/Blossom.FieldMapLevel")
    local chest = StaticFindObject("/Script/Blossom.FieldTresureBoxObject")
    if not valid(mapClass) or not valid(chest) then return end
    local function bind(name, class, anchor, relative, property)
        RegisterCustomProperty({ Name=name, Type=property, BelongsToClass="/Script/Blossom." .. class,
            OffsetInternal={Property=anchor, RelativeOffset=relative} })
    end
    bind("ExplorerSpawnerPlacementId", "FieldSpawner", "_point_id", 16, PropertyTypes.StrProperty)
    bind("ExplorerChestPlacementId", "FieldAccessObject", "_access_actor_component", -32, PropertyTypes.StrProperty)
    bind("ExplorerLargeMapChestState", "FieldExamineBase", "_guide_type", -4, PropertyTypes.IntProperty)
    chestClass = chest
    return true
end

local function position(actor)
    local p = actor:K2_GetActorLocation()
    if p.X==0 and p.Y==0 and p.Z==0 and not valid(actor.RootComponent) then return end
    return { x=p.X, y=p.Y, z=p.Z }
end

local function indexSpawners(map, allAreas, physicalSheet)
    local manager = map._field_map_level_data.field_spawner_manager
    if not valid(manager) then return end
    local list = manager._field_spawners
    local count, address = #list, manager:GetAddress()
    if count == 0 then return end
    local prior = scanned[address]
    if prior and prior.count == count and os.time() < prior.retry then return prior.areas end
    local waiting = false
    local areas = {}
    list:ForEach(function(_, ref)
        local spawn = ref:get()
        if not valid(spawn) then return end
        local t = spawn._spawn_type
        if t ~= 3 and t ~= 4 then return end -- ESpawnType::Item and ::Random
        local key = str(spawn.ExplorerSpawnerPlacementId)
        local area = key:match("^([^!]+)!.+$")
        if not area then waiting = true; return end
        areas[area] = true
        local bucket = allAreas[area]
        local kind = t == 3 and "fixed" or "random"
        if bucket and bucket[kind][key] then
            recordPosition(area,key,position(spawn),physicalSheet,true)
        end
    end)
    -- Some non-collectible item spawners legitimately stay unnamed. Retry
    -- pending initialization twice; never repeatedly sweep an unchanged field.
    local attempts = prior and prior.count == count and prior.attempts + 1 or 1
    scanned[address] = {count=count, areas=areas, attempts=attempts,
        retry=waiting and attempts < 3 and os.time() + 3*attempts or math.huge}
    return areas
end

local function inspectChest(actor, area, active, stats)
    if not valid(actor) or not actor:IsA(chestClass) or actor:IsActorBeingDestroyed() then return end
    local key = str(actor.ExplorerChestPlacementId)
    local owner = key:match("^([^!]+)!.+$")
    if not owner then stats.noKey=stats.noKey+1; return end
    stats.sampleOwner=stats.sampleOwner or owner
    if owner ~= area then stats.other=stats.other+1; return end
    local state=actor.ExplorerLargeMapChestState
    if state==0 or state==10 then recordPosition(area,key,position(actor),stats.physicalSheet) end
    -- The registry and the streamed actor list can briefly disagree.
    -- Never replace an opening/opened observation with an older idle actor.
    if state~=nil and active[key]~=false then active[key]=state==0 end
end

local function liveActors(map, area, active, stats)
    local manager = map._field_map_level_data.field_item_manager
    if not valid(manager) or not valid(manager._registory) then return end
    manager._registory._items:ForEach(function(_, value)
        local actor = value:get().actor
        inspectChest(actor,area,active,stats)
    end)
end

local function nativePins(ctx, allAreas, area)
    local active, present = {}, {}
    local stats={maps=0, direct=0, spawners=0,noKey=0,other=0}
    ctx.explorerSourceStats=stats
    if valid(ctx.world) and bindClasses() then
        local scope=sources.scope(ctx.world,ctx,area)
        stats.physicalSheet=scope.physical:GetFName():ToString():lower():match("^pl_(wm%d+_[%w_]+)$")
        local scene=sources.scene(ctx.world,mapClass,nil,scope)
        stats.maps=#scene.maps
        for _, map in ipairs(scene.maps) do
            if allAreas then
                for name in pairs(indexSpawners(map, allAreas,stats.physicalSheet) or {}) do present[name]=true end
            end
            if area then liveActors(map,area,active,stats) end
        end
        -- A visible chest can be in the persistent field or a placement
        -- sublevel even if this session exposed no native item manager.
        local actors,_,total=sources.actors(ctx.world,"FieldTresureBoxObject",scope)
        stats.totalActors=total
        for _, actor in ipairs(actors) do
            stats.direct=stats.direct+1
            if sources.visible(scene,actor) then
                if area then inspectChest(actor,area,active,stats) end
                local key=str(actor.ExplorerChestPlacementId):match("^([^!]+)!.+$")
                if key then present[key]=true end
            end
        end
        if allAreas and (#scene.maps == 0 or not area or not present[area]) then
            local spawns, revision=sources.actors(ctx.world,"FieldSpawner",scope)
            local id=scope.key
            if not directIndex or directIndex.world~=id or directIndex.revision~=revision or os.time()>=directIndex.retry then
                directIndex={world=id,revision=revision,retry=os.time()+15,count=0,areas={}}
                for _, spawn in ipairs(spawns) do
                    local t=valid(spawn) and spawn._spawn_type
                    if t==3 or t==4 then
                        local key=str(spawn.ExplorerSpawnerPlacementId)
                        local owner=key:match("^([^!]+)!.+$")
                        if owner then
                            directIndex.areas[owner]=true
                            local bucket=allAreas[owner]
                            if bucket and bucket[t==3 and "fixed" or "random"][key] then
                                directIndex.count=directIndex.count+1
                                recordPosition(owner,key,position(spawn),stats.physicalSheet,true)
                            end
                        end
                    end
                end
            end
            stats.spawners=directIndex.count
            for name in pairs(directIndex.areas) do present[name]=true end
        end
    end
    positionCache.flush()
    return active, present
end

local function rectFor(ctx, sheet)
    for _, r in ipairs(ctx.sheetRows or {}) do
        if r.key:lower() == sheet:lower() and r.w > 0 and r.h > 0 then return r end
    end
end


local function uv(pos, rect)
    return (pos.x - rect.x)/rect.w, (pos.y - rect.y)/rect.h
end


local function render(ctx, area, sheet, entries, active)
    ctx.medalChecks={}
    local out, known, emitted = {}, designPoints[area] or {}, {}
    local rect = rectFor(ctx, sheet)
    local otherArt=ctx.physicalSheetKey and ctx.sheetKey and sheet:lower()~=ctx.sheetKey:lower()
    local function append(key, pos, wood, medal, kind)
        if emitted[key] then return end
        if otherArt and not (type(pos.x)=="number" and type(pos.y)=="number" and type(pos.z)=="number") then return end
        emitted[key] = true
        local p = {id=key, kind=kind or "chest", wood=wood, medal=medal or nil, sheetKey=otherArt and ctx.sheetKey or sheet,
            placementAnchor=pos.placementAnchor, x=pos.x,y=pos.y,z=pos.z}
        if not otherArt and rect then p.u,p.v = uv(p, rect) end
        out[#out+1] = p
    end
    -- An omitted design pin does not remove a cached live row. Carry the
    -- negative observations through this merge only, keyed by full area!ID.
    local suppressed=ctx.chestSuppressed
    for key,available in pairs(active) do
        if not available then suppressed[key]="actor" end
    end
    local states, medals, hiddenMimics = {}, {}, {}
    local total,openedCount,unknown=0,0,0
    for kind, group in pairs(entries) do
        for key in pairs(group) do
            local opened,choice,rawChoice
            if ctx.isOpened then opened,choice,rawChoice=ctx.isOpened(kind,key) end
            local recordedTaken=opened==true
            if active[key] == false then opened = true
            elseif opened == nil and active[key] == true then opened = false end
            local info=tables.info[key]
            local visible
            if info.mimicIndices then
                local mimic=info.mimicIndices[rawChoice]
                local target=info.mimicTargets and info.mimicTargets[rawChoice]
                if ctx.forgetMimic and (recordedTaken or (type(rawChoice)=="number" and not mimic)) then
                    ctx.forgetMimic(key)
                end
                if mimic and ctx.mimicVisible then visible=ctx.mimicVisible(key,target) end
                hiddenMimics[key]=mimic and (visible==false or not info.mimicChests or not info.mimicChests[rawChoice])
                sources.report("mimic/"..key,string.format("rawChoice=%s outcome=%s target=%s disguised=%s",
                    tostring(rawChoice),mimic and "mimic" or (rawChoice~=nil and "other" or "unknown"),
                    target or "-",tostring(visible)))
            end
            -- A live prompt can override a reused save flag only. Preserve
            -- stronger evidence even when the same ID was also searched.
            if not suppressed[key] then
                if hiddenMimics[key] or (recordedTaken and info.mimicIndices and info.mimicIndices[rawChoice]) then
                    suppressed[key]="mimic"
                elseif recordedTaken then suppressed[key]="save" end
            end
            local reason=recordedTaken and "save" or suppressed[key]
            local confirmed,pending=checks.record(ctx,key,info,opened,choice,rawChoice,reason,visible)
            states[key] = opened
            total=total+1
            if opened then openedCount=openedCount+1 elseif opened==nil then unknown=unknown+1 end
            if opened == false and not hiddenMimics[key] then
                medals[key]=confirmed
                local chest=info.chest or (info.mixedChestIndices and info.mixedChestIndices[choice])
                if info.mimicIndices and info.mimicIndices[rawChoice] then
                    chest=info.mimicChests and info.mimicChests[rawChoice]
                end
                if known[key] and (chest or medals[key] or (ctx.medalFilter and pending)) then
                    append(key, known[key], chest and kind=="random", medals[key],chest and "chest" or "gather")
                end
            end
        end
    end
    for key, available in pairs(active) do
        local hidden=hiddenMimics[key]
        if available and states[key]==nil and hidden==nil and ctx.mimicVisible then
            local mimic,target=M.isMimic(key,ctx)
            if mimic then hidden=ctx.mimicVisible(key,target)==false end
        end
        if available and states[key]~=true and not hidden and known[key] then
            append(key, known[key], entries.random and entries.random[key] ~= nil, medals[key])
        end
    end
    local stats=ctx.explorerSourceStats
    if stats then
        sources.report(ctx.explorerSource or "full-source",string.format(
            "mapId=%s sheet=%s area=%s tables=%s placements=%d taken=%d unknown=%d maps=%d directChests(current/all)=%d/%d eligibleSpawners=%d mismatchedArea=%d missingKey=%d sampleArea=%s nativePins=%d",
            tostring(ctx.mapId),sheet,area,tostring(tables~=nil),total,openedCount,unknown,stats.maps,stats.direct,stats.totalActors or 0,
            stats.spawners,stats.other,stats.noKey,stats.sampleOwner or "-",#out))
    end

    return out
end

function M.snapshot(ctx)
    if ctx then ctx.chestSuppressed={}; ctx.medalChecks=nil end
    if not ctx or type(ctx.mapId) ~= "number" then return {} end
    ctx.explorerSource="full-source"
    local area = mapNames[ctx.mapId]
    if not area or not ctx.sheetBaseKey then
        sources.report("full-source",string.format("mapId=%s knownArea=%s sheet=%s",tostring(ctx.mapId),tostring(area),tostring(ctx.sheetBaseKey)))
        return {}
    end
    local db = initialize()
    local sheet = db and db.sheets[area]
    if not sheet then
        -- The menu itself determined mapId and the displayed sheet. A single
        -- exact rectangle still permits confirmed in-world chests while one
        -- of the design tables is pending.
        if not ctx.sheetKey or #(ctx.sheetRows or {}) ~= 1 then
            sources.report("full-source",string.format("mapId=%s area=%s tableSheet=missing exactSheet=%s rectangles=%d",ctx.mapId,area,tostring(ctx.sheetKey),#(ctx.sheetRows or {})))
            return {}
        end
        sheet = ctx.sheetKey
    end
    if not sheet or sheet:lower():gsub("_wb", "") ~= ctx.sheetBaseKey:lower() or
            (ctx.sheetKey and ctx.sheetKey:lower() ~= sheet:lower()) then
        sources.report("full-source",string.format("mapId=%s area=%s nativeSheet=%s viewedSheet=%s different sheet",ctx.mapId,area,tostring(sheet),tostring(ctx.sheetBaseKey)))
        return {}
    end
    loadPositions(db,ctx)
    local active = nativePins(ctx, db and db.areas, area)
    return render(ctx, area, sheet, db and db.areas[area] or {}, active)
end

function M.areaFor(ctx)
    if not ctx or not ctx.sheetKey then return end
    local db=initialize()
    if not db then return end
    local selected=(ctx.physicalSheetKey or ctx.sheetKey):lower()
    local area=mapNames[ctx.mapId]
    if area and db.sheets[area] and db.sheets[area]:lower()==selected then return area end
    local found
    for name,sheet in pairs(db.sheets) do
        if sheet:lower()==selected and db.areas[name] then
            if found then return end
            found=name
        end
    end
    return found
end

function M.nearby(ctx)
    if ctx then ctx.chestSuppressed={}; ctx.medalChecks=nil end
    if not ctx or not ctx.sheetKey or not valid(ctx.world) then return {} end
    ctx.explorerSource="nearby-source"
    local db = initialize()
    if not db then return {} end
    loadPositions(db,ctx)
    local sourceSheet=ctx.physicalSheetKey or ctx.sheetKey
    local candidates = {}
    for area, sheet in pairs(db.sheets) do
        if sheet:lower() == sourceSheet:lower() and db.areas[area] then candidates[#candidates+1] = area end
    end
    if #candidates == 0 then return {} end
    local area = M.areaFor(ctx)
    if not area and #candidates > 1 then
        local _, present = nativePins(ctx, db.areas)
        area = nil
        for _, name in ipairs(candidates) do
            if present[name] then
                if area then return {} end
                area = name
            end
        end
        if not area then return {} end
    end
    local active = nativePins(ctx, db.areas, area)
    -- The selected native area may share a sheet with another area that
    -- has placements even when this one has none.
    return render(ctx, area, sourceSheet, db.areas[area] or {}, active)
end

function M.reset()
    -- Observations are keyed by native placement ID. UObject addresses must not
    -- survive changing slots, unloading a level or switching menus.
    scanned = {}
    directIndex=nil
    positionCache.flush()
end

return M
