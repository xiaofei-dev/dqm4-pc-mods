for _, folder in ipairs({
    "ue4ss/Mods/MinimapExplorer/Scripts/", "Mods/MinimapExplorer/Scripts/",
    "ue4ss/Mods/ModHub/Scripts/", "Mods/ModHub/Scripts/",
}) do
    package.path = folder .. "?.lua;" .. package.path
end

local present, hub = pcall(require, "modhub.client")
if not present or type(hub) ~= "table" or type(hub.register) ~= "function" or type(hub.onApply) ~= "function"
    or type(hub.tick) ~= "function" or type(hub.status) ~= "function" then
    print("[MinimapExplorer] Mod Hub is required.\n")
    return
end
local locale = require("ui_locale")
local t = locale.t
local view = require("minimap_view")
local items = require("mapitems")
local potLoot = require("pot_loot")
local pins = require("map_pins")
local icons = require("map_icons")
local fullView = require("fullmap_view")
local fullChests = require("fullmap_chests")
local checks = require("medal_checks")
local medalSummary
local mimics = require("mimic_visibility")
local fullPins = pins.new()
local filterView = require("map_filter_view")
local miniMask,areaMask,mode={},{},"configured"
local function openingMode()
    return areaMask.focus and "medals" or "configured"
end
local containers={bottle=true,bag=true,pot=true,dresser=true,barrel=true,book=true}
local function mask(values,area)
    local function option(id,legacy)
        if area then id="map"..id:sub(1,1):upper()..id:sub(2) end
        local v=values[id]
        if v==nil then return legacy==true end
        return v==true
    end
    local boxes=option("chests")
    local gather=option("gather")
    local medals=option("medals",area and boxes)
    return {chests=boxes,wood=option("wood",boxes),gather=gather,lootPotsOnly=values.mapLootPotsOnly~=false,
        containers=option("containers",gather),medals=medals,
        highlight=medals and values.medalDisplay~="manual",
        focus=area and medals and values.medalDisplay=="focus",
        legacyMedals=not area and values.medals==nil}
end

local function visibleRows(rows,m,filter)
    local gold,rest,seen={},{},{}
    for _,row in ipairs(rows) do
        local key
        if row.kind=="chest" then key=(row.wood or row.sprite=="crate") and "wood" or "chests"
        else key=containers[row.sprite] and "containers" or "gather" end
        local medal=row.medal or row.sprite=="mini-medal"
        -- A partial 005 minimap payload has no medal switch. In that case
        -- only a visible source category can contribute a medal marker.
        if medal and not m.legacyMedals then key="medals" end
        if (filter=="medals" or (filter=="configured" and m.highlight))
                and (row.pendingMedal or row.medalEncounter) then key="medals"
        elseif row.medalOnly and not medal then key=nil end
        -- Streaming can register two actors for one placement. Wait until
        -- floor filtering is complete so an off-floor copy cannot win.
        if m[key] and (filter=="configured" or filter==key or (filter=="chests" and key=="wood")) then
            local prior=seen[row.placementId]
            if not prior then
                local list=medal and gold or rest
                list[#list+1]=row
                if row.placementId then
                    -- Remember the slot of a passive reused pot. During
                    -- streaming, a current cursor identifies the live copy.
                    seen[row.placementId]=row.reusedPot and not row.potPrompt and not medal and #rest or true
                end
            elseif type(prior)=="number" and row.potPrompt and not medal then
                rest[prior],seen[row.placementId]=row,true
            end
        end
    end
    -- Load medals first even when UMG throttles new widgets per frame.
    if #gold==0 then return rest end
    for _,row in ipairs(rest) do gold[#gold+1]=row end
    return gold
end

local function registerMenu()
    local mini,area=locale.tab("小地图", "Minimap"),locale.tab("大地图", "Area map")
    local quick=t("大地图打开时，按 F7 在已开启的类别间切换。", "With the area map open, press F7 to cycle through enabled categories.")
    -- Hub 1.3+: leave a shared setting usable as long as either map can use it.
    -- Older models ignore the table and retain the existing runtime masks.
    local function allOff(reason, ...)
        local parts = {}
        for _, id in ipairs({...}) do parts[#parts+1] = {by=id, is=false} end
        return {{all=parts, text=reason}}
    end
    local options = {
        { id="medalDisplay", tab=t("通用","General"), kind="list",
          disabledBy=allOff(t("请在任一地图开启小徽章。", "Enable mini medals on either map."), "medals", "mapMedals"),
          label=t("徽章特殊显示","Medal highlights"),
          values={"manual","always","focus"},default="always",
          names={manual=t("仅 F7","F7 only"),always=t("常开","Always on"),focus=t("大地图只看徽章","Medals only on area map")},
          help=t("常开时，两张地图保留普通标记。金色是确定有徽章，蓝色问号是奖励待确认，红色叹号是拟态箱。仅 F7 时，平时只高亮确定的徽章。","Always on keeps other markers on both maps. Gold marks a medal, blue ? an unknown reward and red ! a disguised chest. F7 only keeps just gold highlighted in normal play.") },
        { id="mapLootPotsOnly", tab=t("通用", "General"), kind="bool", default=true,
          -- An unidentified pot can still contribute a pending medal.
          disabledBy=allOff(t("请在任一地图开启可搜查物品或小徽章。", "Enable searchable objects or mini medals on either map."),
              "containers", "mapContainers", "medals", "mapMedals"),
          label=t("仅显示有道具的罐子", "Only show pots with items"),
          help=t("只影响小地图和大地图上的罐子。关闭后标记所有可搜查的罐子，包括空罐和内容未知的罐子。", "Applies only to pots on both maps. Turn off to mark all searchable pots, including empty pots and those with unknown contents.") },
        { id = "zoom", tab = mini, label = t("地图范围", "Minimap range"), kind = "range",
          min = 1, max = 2, step = 0.1, default = 2, fmt = { "mult" },
          help = t("1× 为游戏原始范围。2× 时横向和纵向各显示两倍距离。", "1× shows the original area. At 2× you can see twice as far in each direction.") },
    }
    local function addMarkers(tab)
        local full=tab==area
        local function marker(id,mapId,label,help)
            options[#options+1]={id=full and mapId or id,tab=tab,label=label,kind="bool",default=true,
                help=full and (help.." "..quick) or help}
        end
        marker("medals","mapMedals",t("小徽章", "Mini medals"),
            t("确定能获得小徽章时直接显示金色徽章，领取后隐藏。可单独开启。", "A gold medal marks a confirmed reward until you collect it. You can show medals on their own."))
        marker("chests","mapChests",t("宝箱", "Treasure chests"),
            t("显示尚未开启的宝箱。木箱可单独设置。", "Shows unopened treasure chests. Wooden chests have their own switch."))
        marker("wood","mapWood",t("木箱", "Wooden chests"),
            t("显示可开启的木箱，刷新后重新标记。", "Marks wooden chests when available, including after they refill."))
        marker("gather","mapGather",t("采集点", "Gathering spots"),
            t("标记植物、矿石等资源，刷新后重新显示。", "Marks plants, ore and other resources when available."))
        marker("containers","mapContainers",t("可搜查物品", "Searchable objects"),
            t("标记可搜查的袋子、罐子、木桶、书架等。可在「通用」中筛选罐子。", "Marks searchable bags, pots, barrels and bookshelves. Filter pots under General."))
    end
    addMarkers(mini)
    options[#options+1] = { id = "mapIconSize", tab = area, label = t("图标大小", "Marker size"), kind = "range",
        disabledBy=allOff(t("请先开启至少一类大地图标记。", "Enable at least one area map marker type."),
            "mapChests", "mapWood", "mapGather", "mapContainers", "mapMedals"),
        min=1, max=4, step=0.25, default=3, fmt={"mult"},
        help = t("调整大地图上所有标记的大小。1× 为原始大小。", "Adjusts all area map markers. 1× is the original size.") }
    addMarkers(area)
    hub.register(locale.withLanguage({
        protocol = 1, id = "MinimapExplorer", name = "Minimap Explorer", version = "1.0.14",
        description = t("分别设置两张地图上的标记。", "Choose markers separately for each map.").." "..quick,
        -- Only draws local map UI. The Hub's default still pauses visual mods.
        onlineSafe = true, noPresets = true, tabs = {mini,area}, options = options,
    }))
end
registerMenu()

local enabled, zoom, chests, gather = false, 1, false, false
local records, currentWorld, nextSnapshot = {}, nil, 0
local lastMiniSheet, lastMiniRow, lastMiniId, lastFloorZ, filteredByFloor
local dirty, mapChanged = false, false
local untilRetry, lastError = 0, nil
local tickNumber = 0
local fullEnabled, fullReset, fullIconSize = false, false, 3
local motionContext
local motionSheet, motionFrames
local fullWorldId, fullMapId, fullSheet, fullRows = nil, nil, nil, {}
local nextFullSnapshot, fullRetry, fullError = 0, 0, nil
local flagReader, triedFlagReader
local miniStatus, fullStatus, publishedStatus, publishedLevel
local lastSourceError = {}
local traces = {}
local fieldSnapshot, fieldSnapshotWorld, fieldSnapshotSheet, fieldSnapshotTick
-- Only scalars may survive the HUD being hidden by the area map.
local fieldLocation
local travelSample

-- Log the first observation straight away, then only changes. Keep full-map
-- visits and field status independent so a quick map visit stays diagnosable.
local function observe(channel, state, detail)
    local last = traces[channel]
    if last and last.state == state then return end
    if last and tickNumber - last.tick < 20 and channel == "field" then return end
    print(string.format("[MinimapExplorer] %s %s %s\n", channel, state, detail or ""))
    traces[channel] = { state=state, tick=tickNumber }
end

-- Compare HUD and pawn displacement once per dungeon geometry. Report only
-- ratios, so a field test can distinguish scale drift from a fixed offset.
local function observeGeometry(c)
    local r=c.sheetRow
    if not (r and c.textureWidth and c.sheetKey and c.sheetKey:lower():find("_dungeon",1,true)) then
        travelSample=nil
        return
    end
    local basis=string.format("id=%s sheet=%s world=%.1fx%.1f texture=%.0fx%.0f crop=%.3fx%.3f zoom=%.2f px100=(%.3f,%.3f)",
        tostring(c.mapId),c.sheetKey,r.w,r.h,c.textureWidth,c.textureHeight,c.cropX or 1,c.cropY or 1,
        c.actualZoom,c.pxX*c.zoomX*100,c.pxY*c.zoomY*100)
    if c.scaleX then basis=basis..string.format(" composite-scale=(%.4f,%.4f)",c.scaleX,c.scaleY) end
    observe("minimap-basis",basis)
    local s=travelSample
    if s and s.basis==basis and s.row==r then
        if s.done then return end
        local dx,dy=c.pawnX-s.x,c.pawnY-s.y
        local d=math.sqrt(dx*dx+dy*dy)
        if d<500 then return end
        if d<2500 then
            local mx,my=c.playerX-s.u,c.playerY-s.v
            observe("minimap-travel",basis,string.format("hud/pawn=%.4f relativeError=%.4f",
                math.sqrt(mx*mx+my*my)/d,math.sqrt((mx-dx)^2+(my-dy)^2)/d))
            s.done=true
            return
        end
    end
    travelSample={basis=basis,row=r,x=c.pawnX,y=c.pawnY,u=c.playerX,v=c.playerY}
    traces["minimap-travel"]=nil
end

local function isChestOpened(kind, placementId)
    if not triedFlagReader then
        triedFlagReader = true
        local sourcePath = package.searchpath("fullmap_chests", package.path)
        local sourceDir = sourcePath and sourcePath:gsub("\\", "/"):match("^(.*)/[^/]+$")
        local paths = {"ue4ss/Mods/MinimapExplorer/Scripts", "Mods/MinimapExplorer/Scripts"}
        if sourceDir then table.insert(paths, 1, sourceDir) end
        for _, dir in ipairs(paths) do
            local path = dir .. "/minimap_chest_rewards_v2.dll"
            local ok, reader = pcall(package.loadlib, path, "chest_opened")
            if ok then flagReader = reader end
            if flagReader then break end
        end
        if not flagReader then print("[MinimapExplorer] Chest state reader unavailable.\n") end
    end
    if flagReader then return flagReader(kind, placementId) end
end

local function preparePickupState(context)
    context.chestSuppressed=nil
    context.medalChecks=nil
    -- A temporary area filter must never change the circular minimap.
    if context.isFullMap then
        context.medalFilter=areaMask.medals and (mode=="medals" or (mode=="configured" and areaMask.highlight))
    else
        context.medalFilter=miniMask.highlight
    end
    context.isOpened = isChestOpened
    context.mimicTargetUnique = fullChests.mimicTargetUnique
    context.forgetMimic = mimics.forget
    context.mimicVisible = function(key, target)
        local ok, visible = pcall(mimics.visible,context,key,target)
        if ok then return visible end
        observe("mimic-read-error",tostring(visible))
        return nil
    end
end

local function clearFullPins()
    filterView.reset()
    fullPins.reset()
    fullChests.reset()
    traces["map-zoom"] = nil
    fullWorldId, fullMapId, fullSheet, fullRows = nil, nil, nil, {}
    nextFullSnapshot = 0
    fullStatus,medalSummary = nil,nil
end

local function clearPins()
    motionContext = nil
    traces["minimap-basis"], traces["minimap-travel"] = nil,nil
    travelSample=nil
    motionSheet, motionFrames = nil, 0
    pins.reset()
    items.reset()
    records, currentWorld, nextSnapshot = {}, nil, 0
    lastMiniSheet, lastMiniRow, lastMiniId, lastFloorZ, filteredByFloor = nil, nil, nil, nil, 0
    fieldSnapshot, fieldSnapshotWorld, fieldSnapshotSheet, fieldSnapshotTick = nil, nil, nil, nil
end

local function readSource(source, reader, ...)
    local ok, rows = pcall(reader, ...)
    if ok then
        lastSourceError[reader] = nil
        return rows
    end
    local reason = tostring(rows)
    if lastSourceError[reader] ~= reason then
        print("[MinimapExplorer] " .. source .. ": " .. reason .. "\n")
        lastSourceError[reader] = reason
    end
    return {}
end

local function mergeChests(live, design, includeGather, context, offFloor)
    local byKey, liveBoxes, removed = {}, {}, context.chestSuppressed or {}
    local mask=context.isFullMap and areaMask or miniMask
    local pots,prompts,saved,restored=0,0,0,0
    local function suppress(i,row,reason)
        if reason=="save" and row.sprite=="pot" then
            saved=saved+1
            -- The saved reward stays taken. An idle postgame pot can
            -- still be searched, even outside the cursor's range.
            if row.kind=="gather" and (row.potPrompt or row.reusedPot) and not mask.lootPotsOnly then
                row.medal,row.potLoot=false,false
                restored=restored+1
                return
            end
        end
        table.remove(live,i)
    end
    -- The field actor can survive its collection animation. Its stable ID
    -- also lets us honor the saved flag during that handover.
    for i = #live, 1, -1 do
        local row = live[i]
        if row.sprite=="pot" then
            pots=pots+1
            if row.potPrompt then prompts=prompts+1 end
        end
        row.medalCheckKey,row.pendingMedal,row.medalEncounter=nil,nil,nil
        row.potLoot=nil
        -- A live row from the HUD may predate the area-map actor scan.
        local reason=removed[row.placementId or row.id]
        if reason then
            suppress(i,row,reason)
        elseif row.placementId then
            local info = fullChests.collectibleInfo(row.placementId)
            if info then
                local key = row.placementId
                local opened, reward, choice = isChestOpened(info.dynamic and "random" or "fixed", key)
                if row.sprite=="pot" then row.potLoot=potLoot.confirmed(info,reward,choice) end
                local disguised
                local hidden = opened == true
                local mimic=info.mimicIndices and choice~=nil and fullChests.isMimic(key,context,choice)
                if not hidden and mimic then
                    disguised=context.mimicVisible(key,fullChests.mimicTarget(key,choice))
                    hidden=disguised==false
                end
                if hidden then
                    removed[key] = mimic and "mimic" or "save"
                    checks.record(context,key,info,opened,reward,choice,opened==true and "save" or removed[key])
                    suppress(i,row,removed[key])
                else
                    -- A live pot or bag may be the only source of coordinates.
                    -- Only the verified item roll can override its normal icon.
                    local confirmed=checks.record(context,key,info,opened,reward,choice,nil,disguised)
                    row.medal = confirmed or false
                end
            end
        end
    end
    local channel=context.isFullMap and "area-pots" or "mini-pots"
    if pots>0 or traces[channel] then
        observe(channel,string.format("sheet=%s lootOnly=%s containers=%s live=%d prompts=%d saved=%d restored=%d",
            tostring(context.sheetKey),tostring(mask.lootPotsOnly),tostring(mask.containers),pots,prompts,saved,restored))
    end
    for i, row in ipairs(live) do
        if row.id then byKey[row.id] = i end
        if row.placementId then byKey[row.placementId] = i end
        if row.kind == "chest" then
            liveBoxes[#liveBoxes + 1] = i
        end
    end
    for _, box in ipairs(design) do
        local index = byKey[box.id]
        if not index and box.kind == "chest" then
            for _, i in ipairs(liveBoxes) do
                local row = live[i]
                if not row.placementId and not row.medalCheckKey and row.x and box.x and
                    (row.x-box.x)^2 + (row.y-box.y)^2 <= 50^2 and
                    (not row.z or not box.z or math.abs(row.z-box.z) <= 150) then
                    index = i
                    break
                end
            end
        end
        if removed[box.id] then
            -- The earlier design snapshot predates the live collection flag.
        elseif not index and offFloor and offFloor[box.id] then
            -- A placement without authored height must not restore a live
            -- pickup which the current floor's volumes explicitly excluded.
        elseif index then
            local row = live[index]
            -- The proximity match is valid for this draw only. Never promote
            -- it to a saved placement ID or re-use it for a second box.
            if not row.placementId then row.medalCheckKey=box.id end
            if box.wood then row.wood = true end
            if box.medal and row.medal ~= false then row.medal = true end
            if box.placementAnchor and row.placementId == box.id then
                row.x,row.y,row.z = box.x,box.y,box.z
                row.u,row.v = nil,nil
            end
        elseif box.kind ~= "gather" or includeGather then
            live[#live+1] = box
        end
    end
    return live
end

-- A keyless live chest belongs on the full map only if the viewed floor
-- exactly matches the player's physical level, including its floor suffix.
local function physicalSheet(context)
    if not context.sheetRows or #context.sheetRows == 0 then return end
    local world = context.fieldWorld or context.world
    -- Streaming dungeon floors can share a persistent world. A recent
    -- native minimap reading identifies the active floor more precisely.
    if fieldLocation and fieldLocation.world==world:GetAddress() and tickNumber-fieldLocation.tick<=10
        and context.mapId then
        if fieldLocation.id~=context.mapId then return end
        -- With every minimap category disabled the HUD still supplies its
        -- map ID, but skips reading the artwork and its sheet rectangles.
        local sheet=fieldLocation.sheet
        if not sheet and fullChests.sheetForMap then
            local ok,name=pcall(fullChests.sheetForMap,fieldLocation.id)
            if ok and type(name)=="string" and name~="" then sheet=name:lower() end
        end
        if sheet then
            if context.sheetKey and context.sheetKey:lower()~=sheet then return end
            for _,row in ipairs(context.sheetRows) do
                if row.key:lower()==sheet then return row.key end
            end
            return
        end
    end
    local level = world:GetFName():ToString():lower():match("^pl_(wm[%w_]+)$")
    if not level or not context.sheetBaseKey or context.sheetBaseKey:lower() ~= level then return end
    if context.sheetKey and context.sheetKey:lower() ~= level then return end
    for _, row in ipairs(context.sheetRows) do
        if row.key:lower() == level then return row.key end
    end
end

local function filterMinimapFloor(rows, context)
    if not context.onMinimapFloor then return 0 end
    local kept, count = 0, #rows
    local nearestBag,bagEvidence
    local dungeon=context.sheetKey and context.sheetKey:lower():find("_dungeon",1,true)
    local overpass,steep,volume=0,0,0
    for i = 1, count do
        local row = rows[i]
        local show,reason=context.onMinimapFloor(row.x, row.y, row.z, row.u, row.v)
        if dungeon and not show then
            if reason=="stacked-nav" then overpass=overpass+1
            elseif reason=="stacked-height" then steep=steep+1
            elseif reason=="area-volume" then volume=volume+1 end
        end
        if context.forestLayer and row.sprite=="bag" and row.x and row.y and context.pawnX and context.pawnY then
            local dist=(row.x-context.pawnX)^2+(row.y-context.pawnY)^2
            if not nearestBag or dist<nearestBag then
                nearestBag=dist
                bagEvidence=string.format("%s %s reason=%s",tostring(row.id),show and "shown" or "hidden",tostring(reason))
            end
        end
        if show then
            kept = kept + 1
            rows[kept] = row
        end
    end
    if dungeon then
        observe("dungeon-layers",string.format("sheet=%s volumes=%d stacked=%d steep=%d",
            context.sheetKey,volume,overpass,steep))
    end
    if context.forestLayer then
        local r=context.sheetRow
        observe("forest-layer",string.format("player=%s sheet=%s rectangle=%.0fx%.0f crop=%.3fx%.3f nearestBag=%s",
            context.forestLayer,tostring(context.sheetKey),r and r.w or 0,r and r.h or 0,
            context.cropX or 1,context.cropY or 1,bagEvidence or "none"))
    end
    for i = kept + 1, count do rows[i] = nil end
    return count - kept
end

local function fieldFloor(rows,predicate)
    local result={rows={},offFloor={}}
    for _,row in ipairs(rows) do
        if not predicate or predicate(row.x,row.y,row.z,row.u,row.v) then
            result.rows[#result.rows+1]=row
            if row.potPrompt or row.reusedPot then result.livePots=true end
        elseif row.placementId then
            result.offFloor[row.placementId]=true
        end
    end
    return result
end

-- Log changes on the area map, never inventory contents or player data.
-- The aggregate total alone cannot distinguish a refill from a stale pin.
local function traceChests(context,rows)
    local keys={}
    for key,reason in pairs(context.chestSuppressed or {}) do
        keys[#keys+1]=key.."="..reason
    end
    for _,row in ipairs(rows) do
        local key=row.placementId or row.id
        if key and row.kind=="chest" then keys[#keys+1]=key..(row.wood and "=wood" or "=red") end
    end
    table.sort(keys)
    observe("chest-pins",tostring(context.mapId).." "..table.concat(keys,","))
end

-- Learn the position, never the reward. A pot with an ordinary item now
-- can contain a medal on the next visit, even if its actor has unloaded.
local function rememberPickups(context,rows)
    if not context.sheetKey or not context.medalChecks then return end
    for _,row in ipairs(rows) do
        local check=context.medalChecks[row.placementId]
        if check and check.opened==false and check.state~="mimic" and check.state~="encounter" and row.x and row.y and row.z
                and not (context.isFullMap and row.kind=="chest") then
            fullChests.observeLivePickup(context,row)
        end
    end
end

local function fieldBoxes(context, key)
    local src = fieldSnapshot
    local world = context.fieldWorld or context.world
    if not src or fieldSnapshotWorld ~= world:GetAddress() or fieldSnapshotSheet ~= key:lower()
            or tickNumber - fieldSnapshotTick > 10 or (src.livePots and fieldSnapshotTick~=tickNumber) then
        local rows = readSource(t("大地图场景物件", "Area map field objects"), items.snapshot, context.world, true, true, context)
        src=fieldFloor(rows,context.onFieldFloor)
    end
    local boxes = {}
    for _, row in ipairs(src.rows) do
        if row.kind=="chest" then fullChests.observeLivePickup(context,row) end
        if row.kind == "chest" or row.kind=="gather" then
            local box = {kind=row.kind, id=row.id, placementId=row.placementId, wood=row.wood, medalOnly=row.medalOnly,sprite=row.sprite,
                potGlow=row.potGlow,potPrompt=row.potPrompt,reusedPot=row.reusedPot,
                x=row.x, y=row.y, z=row.z, sheetKey=key}
            boxes[#boxes+1] = box
        end
    end
    return boxes,src.offFloor
end

local function hubUsesFilterKey()
    -- Mod Hub lets the player rebind F4 in the running game. Read its saved
    -- binding only on an area-map key press, never in either render loop.
    local root = require("language_follow").hubRoot()
    if not root then return false end
    local store = require("mh.store")
    local data = store.loadFile(root.."settings/ModHub.lua") or store.loadFile(root.."ModHub.settings.lua")
    return data and data.values and data.values["menu.key"] == "F7"
end

filterView.bind(function()
    if not fullEnabled or not fullWorldId or fullReset or mapChanged then return end
    local ok, reserved = pcall(hubUsesFilterKey)
    if ok and reserved then return end
    local live=fullView.refresh(fullChests.sheetForMap)
    if not live or live.mapId~=fullMapId or live.world:GetAddress()~=fullWorldId then return end
    local modes={"configured"}
    if areaMask.focus then table.insert(modes,1,"medals")
    elseif areaMask.medals then modes[#modes+1]="medals" end
    if areaMask.chests or areaMask.wood then modes[#modes+1]="chests" end
    if areaMask.gather then modes[#modes+1]="gather" end
    if areaMask.containers then modes[#modes+1]="containers" end
    for i,name in ipairs(modes) do
        if mode==name then mode=modes[i%#modes+1]; break end
    end
    nextFullSnapshot=0
end)

local function updateFullMap()
    if fullReset then
        clearFullPins()
        fullView.clear()
        fullReset = false
    end
    if not fullEnabled then return end

    local context = fullView.refresh(fullChests.sheetForMap)
    if fullView.stage then observe("map-view", fullView.stage) end
    if not context or not context.world or not context.world:IsValid() then
        if fullView.stage=="no-menu" or not fullView.stage then mode=openingMode() end
        if fullWorldId then
            observe("map", "closed")
            clearFullPins()
        end
        fullStatus = fullView.reason
        if fullStatus then observe("map", "waiting=" .. fullStatus) end
        return
    end
    local worldId = context.world:GetAddress()
    local sheet = context.sheetKey or context.sheetBaseKey
    -- Holding the area map open can hide the HUD for longer than the
    -- live-object cache lasts. Never extend the lifetime of actor data.
    if fieldLocation and fieldLocation.world==(context.fieldWorld or context.world):GetAddress()
        and tickNumber-fieldLocation.tick<=10 then fieldLocation.tick=tickNumber end
    if fullWorldId ~= worldId or fullMapId ~= context.mapId or fullSheet ~= sheet then
        clearFullPins()
        fullWorldId, fullMapId, fullSheet = worldId, context.mapId, sheet
    end
    if tickNumber >= nextFullSnapshot then
        context.isFullMap,context.isMinimap = true,false
        preparePickupState(context)
        fullRows = readSource(t("大地图宝箱点位", "Area map chest locations"), fullChests.snapshot, context)
        local key = physicalSheet(context)
        local live,offFloor
        if key then
            live,offFloor=fieldBoxes(context,key)
            fullRows=mergeChests(live,fullRows,true,context,offFloor)
            rememberPickups(context,fullRows)
        end
        if areaMask.lootPotsOnly then potLoot.filter(context,fullRows) end
        medalSummary=checks.finish(context,fullRows,offFloor)
        traceChests(context,fullRows)
        fullRows=visibleRows(fullRows,areaMask,mode)
        nextFullSnapshot = tickNumber + 10
    end
    context.iconSize = fullIconSize
    local captionMode=mode
    if mode=="configured" and areaMask.highlight and medalSummary and
            medalSummary.confirmed+medalSummary.pending+medalSummary.other+medalSummary.taken+medalSummary.encounters>0 then
        captionMode="highlight"
    end
    filterView.draw(context,captionMode,medalSummary)
    local shown, other, _, medals = fullPins.draw(context, fullRows, fullView.project)
    local total = (shown or 0) + (other or 0)
    fullStatus = string.format(t("大地图 · 已标记 %d 处，含小徽章 %d 处", "Area map · %d markers, including %d mini medals"), total, medals or 0)
    local state = string.format("id=%s sheet=%s found=%d drawn=%d medals=%d iconSize=%.2f layout=%s",
        tostring(context.mapId), tostring(sheet), #fullRows, total, medals or 0, fullIconSize, tostring(fullView.stage))
    if not traces.map or traces.map.state ~= state then
        observe("map", state)
    end
    -- Sample scale changes after the native slider has moved. The origin in
    -- the same sample helps distinguish panning from a change of map size.
    local last, art = traces["map-zoom"], context.art
    if art and (not last or (tickNumber % 20 == 0 and tickNumber - last.tick >= 20)) then
        local scaleState = string.format("map=%s layout=%s axes=(%.1f,%.1f;%.1f,%.1f) pinScale=%.3f panel=%.1fx%.1f",
            tostring(sheet), tostring(fullView.stage), art.xx, art.xy, art.yx, art.yy,
            context.pinScale or 1, context.anchorWidth or 0, context.anchorHeight or 0)
        if context.mapZoomX and context.mapZoomY then
            scaleState = scaleState .. string.format(" zoom=(%.3f,%.3f)", context.mapZoomX, context.mapZoomY)
        end
        observe("map-zoom", scaleState, string.format("origin=(%.1f,%.1f)", art.x, art.y))
    end
end

local refreshSchema = false
local function refreshLanguage()
    registerMenu()
    refreshSchema = true
    miniStatus, fullStatus, publishedStatus = nil, nil, nil
    fullRetry = 0
end

local function configure(values, active, changed, first)
    -- Language is independent of the in-session F7 filter. Full applies
    -- and changes to map options still restore the configured category.
    local languageOnly = not first and active == enabled and changed
        and #changed == 1 and changed[1] == "language"
    if enabled and not active then
        -- Invalidate even a queued F7 press before the slower map refresh.
        filterView.reset()
        mapChanged, fullReset, fullRetry = true, true, 0
        miniStatus, fullStatus = nil, nil
        if publishedStatus then hub.status(""); publishedStatus, publishedLevel = "", "info" end
    end
    enabled, zoom = active, values.zoom
    if not active then fieldLocation=nil end
    fieldSnapshot=nil
    fullIconSize = values.mapIconSize or 3
    motionContext = nil
    miniMask,areaMask=mask(values,false),mask(values,true)
    chests=miniMask.chests or miniMask.wood or miniMask.medals
    gather=miniMask.gather or miniMask.containers or miniMask.medals
    if not languageOnly then mode=openingMode() end
    nextFullSnapshot=0
    dirty, nextSnapshot, untilRetry = true, 0, 0
    local showOnMap = active and (areaMask.chests or areaMask.wood or areaMask.gather or areaMask.containers or areaMask.medals)
    if not active then mimics.reset()
    elseif not chests and not showOnMap then mimics.resetScout() end
    if fullEnabled ~= showOnMap then
        fullEnabled, fullReset, fullRetry = showOnMap, fullReset or not showOnMap, 0
    end
    observe("options", string.format("active=%s zoom=%s chests=%s gather=%s mapChests=%s",
        tostring(active), tostring(zoom), tostring(chests), tostring(gather), tostring(values.mapChests)))
end

local lastValues, lastActive
hub.onApply(function(values, active, changed, first)
    lastValues, lastActive = values, active
    configure(values, active, changed, first)
    if locale.apply(values.language, changed, first) then refreshLanguage() end
end)

RegisterLoadMapPreHook(function()
    mode=openingMode()
    fieldLocation=nil
    motionContext = nil
    icons.onTravel()
    checks.reset()
    mimics.reset()
    mapChanged, fullReset, untilRetry, fullRetry = true, true, 0, 0
    lastSourceError = {}
end)

local function update()
    motionContext = nil
    if mapChanged or (dirty and not enabled) then
        clearPins()
        view.clear()
        mapChanged = false
    end
    dirty = false
    if not enabled then return end

    local context = view.refresh(zoom, chests or gather, fullChests.sheetForMap)
    if not context or not context.world or not context.world:IsValid() then
        if currentWorld then clearPins() end
        miniStatus = view.reason or t("等候野外小地图", "Waiting for the field minimap")
        observe("field", "waiting=" .. miniStatus)
        return
    end

    local worldId = (context.fieldWorld or context.world):GetAddress()
    if worldId ~= currentWorld then
        clearPins()
        currentWorld = worldId
    end
    if context.mapId then
        local key=context.physicalSheetKey or context.sheetKey
        key=key and key:lower()
        if not fieldLocation or fieldLocation.world~=worldId or fieldLocation.id~=context.mapId
            or fieldLocation.sheet~=key then
            fieldLocation={world=worldId,id=context.mapId,sheet=key}
            fieldSnapshot,nextFullSnapshot=nil,0
        end
        fieldLocation.tick=tickNumber
    else
        fieldLocation=nil
    end
    if not (chests or gather) then
        if nextSnapshot ~= -1 then
            pins.reset()
            items.reset()
            records, nextSnapshot = {}, -1
        end
        miniStatus = context.zoomReason or string.format(t("小地图范围 %.1f×", "Minimap range %.1f×"), zoom)
        return
    end
    if view.reason then
        if nextSnapshot ~= 0 then
            pins.reset()
            records, nextSnapshot = {}, 0
        end
        miniStatus = view.reason
        observe("field", "waiting=" .. view.reason)
        return
    end
    -- A layered map can change height without changing the physical world or the sheet name.
    -- Refresh on a large vertical step rather than repainting last floor's records until the next scan.
    if lastMiniRow ~= context.sheetRow or lastMiniSheet ~= context.sheetKey or lastMiniId ~= context.mapId or
            (lastFloorZ and context.playerZ and math.abs(context.playerZ-lastFloorZ) >= 150) then
        nextSnapshot = 0
    end
    if tickNumber >= nextSnapshot then
        observeGeometry(context)
        context.isMinimap,context.isFullMap = true,false
        records = readSource(t("场景物件", "Field objects"), items.snapshot, context.world, chests, gather, context)
        if chests and gather then
            fieldSnapshot=fieldFloor(records,context.onMinimapFloor)
            fieldSnapshotWorld, fieldSnapshotTick = worldId, tickNumber
            fieldSnapshotSheet = context.sheetKey and context.sheetKey:lower()
        else
            fieldSnapshot = nil
        end
        if context.sheetKey then
            preparePickupState(context)
            local design=chests and readSource(t("宝箱点位", "Chest locations"), fullChests.nearby, context) or {}
            records = mergeChests(records, design, gather, context)
        end
        filteredByFloor = filterMinimapFloor(records, context)
        rememberPickups(context,records)
        if miniMask.lootPotsOnly then
            local hidden=potLoot.filter(context,records)
            observe("pot-filter",string.format("sheet=%s hidden=%d",tostring(context.sheetKey),hidden))
        end
        checks.finish(context,records)
        records=visibleRows(records,miniMask,"configured")
        lastMiniSheet, lastMiniRow, lastMiniId = context.sheetKey, context.sheetRow, context.mapId
        lastFloorZ = context.onMinimapFloor and context.playerZ or nil
        nextSnapshot = tickNumber + 10
    end
    local c, g, w, medals = pins.draw(context, records, view.project)
    if context.radius and ((c or 0)+(g or 0)>0) then motionContext=context end
    miniStatus = context.zoomReason or view.reason or (#records == 0 and (items.reason or
        (next(lastSourceError) and t("物件数据暂未就绪，正在重试", "Waiting for object data; retrying")))) or string.format(
        t("小地图 %.1f× · 已标记 %d 处，含小徽章 %d 处", "Minimap %.1f× · %d markers, including %d mini medals"), zoom, (c or 0)+(g or 0), medals or 0)
    if tickNumber % 10 == 1 then
        local state = string.format("sheet=%s zoom=%.1f appliedZoom=%.1f found=%d drawnChests=%d wood=%d drawnGather=%d floorFiltered=%d medals=%d",
            tostring(context.sheetKey), zoom, context.actualZoom or zoom, #records, c or 0, w or 0, g or 0, filteredByFloor or 0,medals or 0)
        local detail
        if #records > 0 and c == 0 and g == 0 and context.playerX and context.playerY then
            local nearest
            for _, p in ipairs(records) do
                if p.x and p.y then
                    local d = (p.x-context.playerX)^2 + (p.y-context.playerY)^2
                    if not nearest or d < nearest then nearest = d end
                end
            end
            if nearest then detail = string.format("nearest=%.0f world units", math.sqrt(nearest)) end
        end
        observe("field", state, detail or context.zoomReason or items.reason)
    end
end

-- The Hub measures heartbeats in frames. Match its own scheduler and let the
-- heavier map work run independently of frame rate.
local function syncHub()
    hub.tick()
    if locale.poll() then refreshLanguage() end
    -- A pending pause must target the new language revision on the next frame.
    if refreshSchema then
        refreshSchema = false
        hub.tick()
    end
end

local hubError
local function heartbeat()
    local ok, err = pcall(syncHub)
    if not ok then
        -- The independent 50 ms renderer must not keep using an old active
        -- state when the Hub poll fails. Let the next successful poll resume
        -- only if no pause or explicit disable has superseded those settings.
        if enabled then configure(lastValues, false) end
        local message = tostring(err)
        if message ~= hubError then print("[MinimapExplorer] Mod Hub: " .. message .. "\n") end
        hubError = message
        return false
    elseif hubError then
        hubError = nil
        if lastActive and not enabled then configure(lastValues, true) end
    end
    local c = motionContext
    if c then
        local ok, moved = pcall(view.updatePose,c)
        if ok and moved then
            ok, moved = pcall(pins.reposition,c,view.project)
            if ok then
                if motionSheet ~= c.sheetKey then motionSheet, motionFrames = c.sheetKey, 0 end
                if (motionFrames or 0) < 30 then
                    motionFrames = (motionFrames or 0) + 1
                    if motionFrames == 30 then
                        observe("marker-motion", "sheet=" .. tostring(c.sheetKey), "30 moving frames")
                    end
                end
            end
        elseif moved == nil then
            motionContext=nil
            pins.reset()
            records, nextSnapshot = {}, 0
        end
        if not ok then
            observe("marker-motion-error", tostring(moved))
            motionContext=nil
        end
    end
    return false
end
if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1, heartbeat)
else
    LoopInGameThreadWithDelay(10, heartbeat)
end
LoopInGameThreadWithDelay(50, function()
    tickNumber = tickNumber + 1
    if enabled and (chests or fullEnabled) and mimics.pollScout() then
        nextSnapshot, nextFullSnapshot = 0, 0
    end
    if tickNumber >= untilRetry and (enabled or dirty or mapChanged) then
        local ok, err = pcall(update)
        if not ok then
            local msg = tostring(err)
            if msg ~= lastError then print("[MinimapExplorer] " .. msg .. "\n") end
            lastError, untilRetry = msg, tickNumber + 40
            dirty = true
            pcall(clearPins)
            miniStatus = t("小地图读取失败，正在重试", "Could not read the minimap; retrying")
        else
            lastError = nil
        end
    end
    if tickNumber >= fullRetry and (fullEnabled or fullReset) then
        local ok, err = pcall(updateFullMap)
        if not ok then
            local msg = tostring(err)
            if msg ~= fullError then print("[MinimapExplorer] Full map: " .. msg .. "\n") end
            fullError, fullRetry = msg, tickNumber + 40
            pcall(clearFullPins)
            fullStatus = t("大地图读取失败，正在重试", "Could not read the area map; retrying")
        else
            fullError = nil
        end
    end
    if tickNumber % 10 == 1 then
        local status = enabled and (fullStatus or miniStatus) or ""
        local level = enabled and (fullError or (not fullStatus and lastError)) and "warn" or "info"
        if status ~= publishedStatus or level ~= publishedLevel then
            hub.status(status, level)
            publishedStatus, publishedLevel = status, level
        end
    end
    return false
end)
print("[MinimapExplorer] 1.0.14 build 027 loaded.\n")
