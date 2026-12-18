local t = require("ui_locale").t
-- The game owns both the entries and the uncollected/collected state. No save
-- edits, local pickup history or timers are needed when the map repopulates.
local M = {}
local placements = require("fullmap_chests")
local sources = require("field_sources")
local forestRoof = require("forest_roof")
local class = {}
local areaCache, activeMapKey, floorError
local chestAnchors = {}
local statesReady = false
local nativeSprites = {}
for sprite, symbols in pairs({
    leaf={"葉っぱ","葉","草","薬草","Leaves","Leaf","Herb"},
    ore={"鉱石","石","岩","Ore","Stone"},
    bottle={"ビン","びん","瓶","小ビン","小瓶","Bottle"},
    bag={"袋","ふくろ","皮袋","布袋","Bag","Sack"},
    pot={"ツボ","つぼ","壺","壷","Pot"},
    dresser={"タンス","たんす","箪笥","Wardrobe","Dresser","Closet"},
    barrel={"タル","たる","樽","Barrel"},
    book={"本","本棚","書棚","Book","Bookshelf"},
    chest={"宝箱","赤宝箱","緑宝箱","Treasure chest","Chest"},
    crate={"茶宝箱","木箱","木の宝箱","Wooden Chest","Crate"},
    ["mini-medal"]={"ちいさなメダル","小さなメダル","Mini Medal"},
}) do
    for _, symbol in ipairs(symbols) do nativeSprites[symbol:lower()] = sprite end
end

local function placementId(actor)
    local id = actor.MinimapExplorerPlacementId
    if id and type(id) ~= "string" then id = id:ToString() end
    if id and id:match("^[^!]+!.+") then return id end
end

local function valid(obj)
    return obj ~= nil and obj:IsValid()
end

local function bind()
    if statesReady then return end
    for key, name in pairs({
        map = "FieldMapLevel", field = "LevelField",
        chest = "FieldTresureBoxObject", gather = "FieldContactGetObject",
        examine = "FieldExamineBase", pot = "FieldPotObject", dresser = "FieldClosetObject",
        book = "FieldBookshelfObject", plant = "FieldPlantBase", lifebud = "FieldFlower", root = "FieldCampRoot",
    }) do
        class[key] = StaticFindObject("/Script/Blossom." .. name)
        assert(valid(class[key]), "Missing native field class " .. name)
    end
    class.access = StaticFindObject("/Script/Blossom.AccessActorComponent")
    RegisterCustomProperty({
        Name = "MinimapExplorerPlacementId", Type = PropertyTypes.StrProperty,
        BelongsToClass = "/Script/Blossom.FieldAccessObject",
        OffsetInternal = { Property = "_access_actor_component", RelativeOffset = -32 },
    })
    -- FieldExamineBase loads the save's opened flag into this state when
    -- spawning. 0 = available, 1..9 = opening, 10 = already examined.
    RegisterCustomProperty({
        Name = "MinimapExplorerExamineState", Type = PropertyTypes.IntProperty,
        BelongsToClass = "/Script/Blossom.FieldExamineBase",
        OffsetInternal = { Property = "_guide_type", RelativeOffset = -4 },
    })
    -- FieldContactGetObject checks state 0 before awarding the item, then
    -- advances through the pickup animation and destroys the collectible.
    RegisterCustomProperty({
        Name = "MinimapExplorerContactState", Type = PropertyTypes.IntProperty,
        BelongsToClass = "/Script/Blossom.FieldContactGetObject",
        OffsetInternal = { Property = "_shadow_effect_niagara_component", RelativeOffset = 8 },
    })
    -- Distance culling can hide the actor and disable its collision while
    -- it remains collectible. The field object's eligibility byte survives
    -- culling and is cleared when the game intentionally hides the item.
    RegisterCustomProperty({
        Name = "MinimapExplorerFieldEligible", Type = PropertyTypes.ByteProperty,
        BelongsToClass = "/Script/Blossom.FieldAccessObject",
        OffsetInternal = { Property = "_access_actor_component", RelativeOffset = -16 },
    })
    statesReady = true
end

function M.reset()
    areaCache, activeMapKey, floorError = nil, nil, nil
    chestAnchors = {}
    M.reason = nil
    sources.reset()
end

local function xyInside(box, x, y)
    return x >= box.x1 and x <= box.x2 and y >= box.y1 and y <= box.y2
end

local function zInside(box, z)
    return z >= box.z1 and z <= box.z2
end

local function measureArea(area)
    local center, extent = {}, {}
    area:GetActorBounds(false, center, extent, false)
    if not center.X or not extent.X or extent.X <= 0 or extent.Y <= 0 or extent.Z <= 0 then return nil end
    local label=area._field_map_area_id_str
    if label and type(label)~="string" then label=label:ToString() end
    return {
        x1 = center.X - extent.X, x2 = center.X + extent.X,
        y1 = center.Y - extent.Y, y2 = center.Y + extent.Y,
        z1 = center.Z - extent.Z, z2 = center.Z + extent.Z,
        id = label or "",
    }
end

local function floorRanges(data)
    if not valid(data) or not valid(data.player) or not valid(data.field_area_info) then return end
    local list = data.field_area_info._area_rect_array
    if #list < 2 then return end
    local boxes, current, nextCache = {}, {}, {}
    local player = data.player:K2_GetActorLocation()
    list:ForEach(function(_, element)
        local area = element:get()
        if not valid(area) then return end
        local outer = area:GetLevel()
        if not valid(outer) or not outer.bIsVisible then return end
        local key = area:GetAddress()
        local box = areaCache[key]
        if box == nil then
            -- A single streaming trigger can lack usable bounds while its
            -- neighbours already identify both floors. Retry on later scans.
            local ok, measured = pcall(measureArea, area)
            if ok then box = measured end
        end
        nextCache[key] = box
        if box and box.id ~= "" then
            boxes[#boxes + 1] = box
            if xyInside(box, player.X, player.Y) and zInside(box, player.Z) then
                current[#current + 1] = box
            end
        end
    end)
    areaCache = nextCache
    if #current > 0 then return boxes, current end
end

local function nativeFloor(x, y, z, boxes, current)
    if not current then return end
    -- Compare overlapping footprints at the pickup. Two distinct triggers
    -- can share a display area ID. A large trigger covering both floors
    -- cannot resolve them and must not override a smaller, disjoint pair.
    local otherFloor = false
    for _, here in ipairs(current) do
        if xyInside(here,x,y) then
            for _, box in ipairs(boxes) do
                if xyInside(box,x,y) and (box.z2<=here.z1 or here.z2<=box.z1) then
                    if z==nil then return false end
                    if zInside(here,z) then return true end
                    if zInside(box,z) then otherFloor=true end
                end
            end
        end
    end
    if otherFloor then return false end
end

local function minimapFloor(ctx, scene, boxes, current)
    -- A single dungeon sheet can contain a bridge above another walkable
    -- path, without separate area triggers. The forest also has roof volumes.
    local key=(ctx.physicalSheetKey or ctx.sheetKey or ""):lower():gsub("_wb$","")
    local forest=key=="wm005_field_00"
    local dungeon=key:match("^wm%d+_dungeon%d+_%d+$")~=nil
    if not current and not forest and not dungeon then return end
    local px,py,pz=ctx.pawnX,ctx.pawnY,ctx.playerZ
    local player=valid(scene.field) and scene.field.player or nil
    if not valid(player) then player=ctx.pawn end
    if (forest or dungeon) and not (px and py and pz) and valid(player) then
        local p=player:K2_GetActorLocation()
        px,py,pz=p.X,p.Y,p.Z
    end
    local roof,stacked
    local radius=ctx.isFullMap and 2400 or nil
    if ctx.radius and ctx.pxX and ctx.pxY and ctx.zoomX and ctx.zoomY then
        local scale=math.min(ctx.pxX*ctx.zoomX,ctx.pxY*ctx.zoomY)
        if scale>0 then radius=ctx.radius/scale+200 end
    end
    if forest and valid(player) then
        local ok, result,layer=pcall(forestRoof.snapshot,scene,player,radius)
        if ok then roof=result else sources.report("forest-roof",tostring(result)) end
        ctx.forestLayer=layer or "unknown"
    elseif forest then
        ctx.forestLayer="unknown"
    end
    if (forest or dungeon) and forestRoof.stackedPaths and radius and px and py and pz then
        stacked=forestRoof.stackedPaths(scene,px,py,pz,radius)
    end
    return function(x,y,z,u,v)
        if not x or not y then
            if not (u and v and ctx.minX and ctx.maxX and ctx.minY and ctx.maxY) then return true end
            x,y=ctx.minX+u*(ctx.maxX-ctx.minX),ctx.minY+v*(ctx.maxY-ctx.minY)
        end
        local same=nativeFloor(x,y,z,boxes,current)
        if same==false then return false,"area-volume" end
        if roof then
            local ok, sameRoof=pcall(roof,x,y,z)
            if ok and sameRoof~=nil then return sameRoof,"roof-volume" end
            if not ok then
                roof=nil
                sources.report("forest-roof",tostring(sameRoof))
            end
        end
        if stacked and stacked(x,y,z) then return false,"stacked-nav" end
        if same then return true,"area-volume" end
        -- With no nav mesh, only reject an abrupt rise at close range.
        -- Keep heightless authored positions and ordinary ramps visible.
        if dungeon and px and py and pz and z then
            local d2=(x-px)^2+(y-py)^2
            if d2<=900^2 and math.abs(z-pz)>280+0.65*math.sqrt(d2) then
                return false,"stacked-height"
            end
        end
        if forest and z==nil and ctx.forestLayer=="under-roof" then return false,"no-floor-coordinate" end
        if forest and px and py and pz then
            local distanceSquared=(x-px)^2+(y-py)^2
            if distanceSquared<=1600^2 then
                if z==nil then return false,"no-floor-coordinate" end
                return math.abs(z-pz)<=250+0.5*math.sqrt(distanceSquared),"nearby-height"
            end
        end
        return true,"no-floor-conflict"
    end
end

local function flagSprite(info)
    if not info or not info.symbol then return end
    local sprite = nativeSprites[info.symbol:lower()]
    if sprite == "mini-medal" and info.dynamic then return end
    if info.dynamic and sprite == "chest" then return "crate" end
    return sprite
end

local function chestPosition(scene, actor, addr, key, pos)
    -- ALevel teardown can leave a readable actor whose transform is the
    -- rootless default. A real placement at the origin still has a root.
    if pos.X == 0 and pos.Y == 0 and pos.Z == 0 and not valid(actor.RootComponent) then return end
    local name = actor:GetFName():ToString()
    local placement = key and placements.placementAnchor and placements.placementAnchor(key)
    local prior = chestAnchors[addr]
    local same = prior and prior.name == name and (not key or not prior.key or key == prior.key)
    local actualX, actualY = pos.X, pos.Y
    if placement then
        pos = { X=placement.x, Y=placement.y, Z=placement.z }
    elseif same then
        pos = prior.pos
    else
        -- Copy the coordinates. UE4SS' FVector wrapper can outlive its backing call.
        pos = { X=pos.X, Y=pos.Y, Z=pos.Z }
    end
    local reported = same and prior.reported
    if not reported and (actualX-pos.X)^2+(actualY-pos.Y)^2 > 100^2 then
        print(string.format("[MinimapExplorer] chest-motion key=%s actor=(%.0f,%.0f) marker=(%.0f,%.0f)\n",
            key or name,actualX,actualY,pos.X,pos.Y))
        reported = true
    end
    scene.nextChestAnchors[addr] = { name=name, key=key, pos=pos, reported=reported }
    return pos
end

-- The interaction prompt can precede registration of a streamed pot. A
-- component alone is not evidence: decorative pots share the same class.
local function activePrompt(actor)
    local access = actor._access_actor_component
    if not valid(access) then return false end
    local function lit(icon)
        return valid(icon) and icon:IsActive() and icon:IsVisible()
    end
    local item=lit(access._in_item_icon)
    return item or lit(access._cursor_icon),item
end

local function appendActor(result, actor, registryId, boxes, current, seen, showChests, showGather, scene, overlapping)
    if not valid(actor) or actor:IsActorBeingDestroyed() then return end
    local addr = actor:GetAddress()
    local previous=seen[addr]
    if previous then
        -- The registry runs before the player's current interaction list.
        -- Only a visible, idle pot can leave a row here for promotion.
        if overlapping and type(previous)=="table" and not previous.potPrompt then
            previous.potPrompt=true
            scene.promptPots=scene.promptPots+1
        end
        return
    end
    seen[addr] = true
    if registryId and (scene.scope.area or scene.scope.sheet) and
            not sources.matches(scene,actor,actor:IsA(class.pot) and "FieldPotObject" or "FieldExamineBase") then
        scene.rejectedLevel=scene.rejectedLevel+1
        return
    end
    if not sources.visible(scene,actor) then scene.rejectedLevel=scene.rejectedLevel+1; return end
    local key, sprite, medalOnly, potGlow, potPrompt, canPrompt, reusedPot
    if actor:IsA(class.plant) then
        if not showGather or actor.bHidden or actor._is_event_only then return end
        if actor:IsA(class.lifebud) then sprite = "lifebud"
        elseif actor:IsA(class.root) then sprite = "root"
        else return end
        -- Both native plant classes set Mesh01 visible and Mesh02 hidden
        -- before watering, and reverse them when applying the unlocked state.
        local before, after = actor._mesh_01, actor._mesh_02
        if not valid(before) or not valid(after) or not before:IsVisible() or after:IsVisible() then return end
    else
        local contact = actor:IsA(class.gather)
        if not contact and not actor:IsA(class.examine) then return end
        if contact then
            if actor.MinimapExplorerContactState ~= 0 then return end
        elseif actor.MinimapExplorerExamineState ~= 0 then scene.rejectedState=scene.rejectedState+1; return end
        -- Alive, interactable objects can precede field manager registration.
        if actor.MinimapExplorerFieldEligible ~= 1 and
                (actor.bHidden ~= false or not actor:GetActorEnableCollision()) then
            scene.rejectedEligible=scene.rejectedEligible+1
            return
        end
        key = placementId(actor)
        local info = key and placements.collectibleInfo(key)
        sprite = flagSprite(info)
        if actor:IsA(class.chest) then
            sprite = (sprite == "crate" or (info and info.dynamic)) and "crate" or "chest"
        elseif actor:IsA(class.pot) then
            sprite = sprite == "barrel" and "barrel" or "pot"
            if sprite=="pot" then
                -- A postgame pot can reuse a searched key from the
                -- original room. Its cursor only lights at short range.
                -- Require a real idle actor and a verified room alias.
                -- Never extend this exception to a same-room save flag.
                local ok,active,glow=pcall(activePrompt,actor)
                canPrompt=actor.bHidden==false and actor:GetActorEnableCollision()
                potPrompt=canPrompt and (overlapping or (ok and active)) or false
                reusedPot=canPrompt and scene.scope.baseArea and key and
                    key:match("^([^!]+)!.+$")==scene.scope.baseArea and (info~=nil or registryId~=nil)
                if not info then
                    potGlow=ok and glow==true
                    if not registryId and not potPrompt then return end
                end
            end
        elseif actor:IsA(class.dresser) then
            if not registryId and not info then return end
            sprite = "dresser"
        elseif actor:IsA(class.book) then
            -- Story-only books share the same class and display a text window.
            if not info or (not info.medal and not info.medalIndices and
                    (not info.item or info.item == "")) then return end
            sprite = "book"
        elseif contact then
            -- Unregistered contact objects also include transient monster drops.
            if not registryId and not info then return end
            if not sprite and info and not info.dynamic and nativeSprites[(info.item or ""):lower()] == "mini-medal" then
                sprite = "mini-medal"
            end
        elseif not sprite then
            -- Mixed reward symbols can leave a valid placement without one
            -- common sprite. Allow only the medal resolver to promote it.
            if not info or not (info.medal or info.medalIndices) then return end
            medalOnly=true
        end
    end
    local kind = (sprite == "crate" or sprite == "chest") and "chest" or "gather"
    if (kind == "chest" and not showChests) or (kind == "gather" and not showGather) then return end
    local pos = actor:K2_GetActorLocation()
    if kind == "chest" then
        pos = chestPosition(scene,actor,addr,key,pos)
        if not pos or (key and scene.chestKeys[key]) then return end
    end
    if nativeFloor(pos.X,pos.Y,pos.Z,boxes,current)~=false then
        if kind == "chest" and key and not scene.deferFloor then scene.chestKeys[key] = true end
        result[#result + 1] = { id = key or registryId or ("actor/" .. addr), placementId = key,
            kind = kind, sprite = sprite, potGlow=potGlow, potPrompt=potPrompt, reusedPot=reusedPot,
            medalOnly = medalOnly, wood = sprite == "crate", x = pos.X, y = pos.Y, z = pos.Z }
        if canPrompt then
            seen[addr]=result[#result]
            if potPrompt then scene.promptPots=scene.promptPots+1 end
        end
    end
end

-- Consult the player's current overlap list before the cached world scan.
-- A just-streamed target may not appear in either the registry or that
-- scan yet. Never keep an entry borrowed from the reflected array.
local function appendOverlappingPots(result, scene, player, seen, boxes, current)
    if not valid(player) then return end
    local access = player._object_access
    if not valid(access) then return end
    local list = access._colliding_access_actor_list
    if not list then return end
    list:ForEach(function(_, entry)
        local obj = entry:get()
        if valid(obj) and valid(class.access) and obj:IsA(class.access) then obj=obj:GetOwner() end
        if valid(obj) and obj:IsA(class.pot) and sources.matches(scene,obj,"FieldPotObject") then
            appendActor(result,obj,nil,boxes,current,seen,false,true,scene,true)
        end
    end)
end

local function appendMap(result, map, showChests, showGather, boxes, current, seen, scene)
    local manager = map._field_map_level_data.field_item_manager
    if not valid(manager) then return false end
    local registry = manager._registory
    if not valid(registry) then return false end
    -- Temporary drops (e.g. from a monster) also use the contact actor class.
    manager._drop_items:ForEach(function(_, value)
        local drop = value:get()
        if valid(drop) then seen[drop:GetAddress()] = true end
    end)
    local mapId = map:GetAddress()
    registry._items:ForEach(function(key, value)
        local actor = value:get().actor
        appendActor(result, actor, mapId .. "/" .. key:get(), boxes, current, seen, showChests, showGather,scene)
    end)
    return true
end

local function appendWorldActors(result, scene, name, seen, boxes, current, showChests, showGather)
    local actors,_,total=sources.actors(scene.world,name,scene.scope)
    for _, actor in ipairs(actors) do
        appendActor(result, actor, nil, boxes, current, seen, showChests, showGather,scene)
    end
    return #actors,total
end

function M.snapshot(world, showChests, showGather, ctx)
    M.reason = nil
    if ctx and ctx.isMinimap then ctx.onMinimapFloor=nil end
    if ctx and ctx.isFullMap then ctx.onFieldFloor=nil end
    if not (showChests or showGather) or not valid(world) then return {} end
    bind()
    local area = ctx and placements.areaFor(ctx)
    local scope = sources.scope(world,ctx,area)
    local scene = sources.scene(world,class.map,class.field,scope)
    scene.nextChestAnchors, scene.chestKeys = {}, {}
    scene.rejectedLevel,scene.rejectedState,scene.rejectedEligible=0,0,0
    local maps, mapKeys, field = scene.maps, {}, scene.field
    for _, map in ipairs(maps) do mapKeys[#mapKeys+1]=map:GetAddress() end
    local key = scope.key .. "/" .. tostring(ctx and ctx.mapId) .. "/" .. table.concat(mapKeys, ",")
    if key ~= activeMapKey then
        areaCache, activeMapKey, floorError = {}, key, nil
        chestAnchors = {}
    end
    local result, seen, registryReady = {}, {}, false
    local boxes, current
    if not floorError or os.time()>=floorError.retryAt then
        local ok, ranges, active = pcall(floorRanges, field)
        if ok then
            boxes, current, floorError = ranges, active, nil
        else
            local reason=tostring(ranges)
            if not floorError or floorError.reason~=reason then
                print("[MinimapExplorer] Waiting for area bounds: " .. reason .. "\n")
            end
            floorError={reason=reason,retryAt=os.time()+2}
        end
    end
    scene.deferFloor=ctx and (ctx.isMinimap or ctx.isFullMap)
    if scene.deferFloor then
        if ctx.isMinimap then ctx.onMinimapFloor=minimapFloor(ctx,scene,boxes,current) end
        if ctx.isFullMap then ctx.onFieldFloor=minimapFloor(ctx,scene,boxes,current) end
        -- A streamed copy on another floor may be registered first. Keep
        -- distinct actors until visibleRows deduplicates the filtered rows.
        boxes,current=nil,nil
    end
    scene.promptPots=0
    for _, map in ipairs(maps) do
        registryReady = appendMap(result, map, showChests, showGather, boxes, current, seen,scene) or registryReady
    end
    local direct,unfiltered=0,0
    local pots,totalPots=0,0
    if showChests then
        direct,unfiltered=appendWorldActors(result,scene,"FieldTresureBoxObject",seen,boxes,current,showChests,showGather)
    end
    if showGather then
        local player=valid(field) and field.player or nil
        if not valid(player) then player=ctx and ctx.pawn end
        local ok,err=pcall(appendOverlappingPots,result,scene,player,seen,boxes,current)
        if not ok then sources.report("pot-overlap",tostring(err)) end
        pots,totalPots=appendWorldActors(result,scene,"FieldPotObject",seen,boxes,current,showChests,showGather)
        appendWorldActors(result,scene,"FieldExamineBase",seen,boxes,current,showChests,showGather)
        appendWorldActors(result,scene,"FieldPlantBase",seen,boxes,current,showChests,showGather)
        -- A live registry can still be incomplete for the next streamed
        -- level. appendActor requires item data for unregistered contacts.
        appendWorldActors(result,scene,"FieldContactGetObject",seen,boxes,current,showChests,showGather)
    end
    sources.report("mini-source",string.format("world=%s fieldWorld=%s sheet=%s area=%s levels=%d streaming=%d maps=%d registry=%s directChests(current/all)=%d/%d excluded(level/state/eligible)=%d/%d/%d records=%d pots(current/all)=%d/%d promptPots=%d",
        world:GetFName():ToString(),scope.physical:GetFName():ToString(),tostring(scope.sheet),tostring(scope.area),scene.levelCount,scene.streamCount,#maps,tostring(registryReady),direct,unfiltered,
        scene.rejectedLevel,scene.rejectedState,scene.rejectedEligible,#result,pots,totalPots,scene.promptPots))
    if #result == 0 and not registryReady then
        M.reason = #maps == 0 and t("未找到区域物件层", "Area object layer not found") or t("区域物件列表暂未就绪", "Waiting for the area object list")
    end
    chestAnchors = scene.nextChestAnchors
    return result
end

return M
