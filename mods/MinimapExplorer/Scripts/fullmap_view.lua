local t = require("ui_locale").t
local helpers = require("UEHelpers")
local M = {}
local menus, newMenus = {}, {}
local owners = {}
local worldAddress, proxyAddress, sheet, mapId, candidates
local slate, imageClass, userWidgetClass, treeClass
local detail, proxyDetail, localController, detailClass, menuClass, widgetLibrary, nativeIdAvailable
local ticks, nextSearch, nextOwnerSearch, nextControllerSearch = 0, 0, 0, 0
local layoutClasses = {}
local nextGeometry, nextSlotLayout = 0, 0
local lastReport, nextReport = nil, 0
local controllerSource, queriedMenuCount, queriedOwnerCount = "-", 0, 0

-- A construction notification can outlive its widget before the next poll.
local function check(obj) return obj:IsValid() end
local function valid(obj)
    if not obj then return false end
    local ok, live = pcall(check, obj)
    return ok and live
end

-- Keep widgets announced before the player opens the menu. Never scan the
-- object array per frame. All reflection and hierarchy traversal is on the
-- game thread, after construction has finished.
local listening = pcall(NotifyOnNewObject, "/Script/Blossom.UIMapWidget", function(widget)
    newMenus[#newMenus + 1] = { widget = widget, attempts = 0 }
end)

function M.clear()
    menus, newMenus, owners = {}, {}, {}
    worldAddress, proxyAddress, sheet, mapId, candidates, detail = nil, nil, nil, nil, nil, nil
    proxyDetail, localController, nextControllerSearch = nil, nil, 0
    nextSearch, nextOwnerSearch, M.reason, M.stage = 0, 0, nil, nil
    nextGeometry, nextSlotLayout = 0, 0
    lastReport, nextReport, queriedMenuCount, queriedOwnerCount = nil, 0, 0, 0
end

local function matchesWorld(candidate, world, proxy)
    if not valid(candidate) then return false end
    local addr = candidate:GetAddress()
    return addr == world:GetAddress() or (proxy and addr == proxy:GetAddress())
end

-- Return whether to retire this notification, then whether it belongs here.
local function consider(menu, world, proxy)
    if not valid(menu) then return true end
    local w = menu:GetWorld()
    if matchesWorld(w, world, proxy) then
        menus[menu:GetAddress()] = menu
        return true, true
    end
    local owner = menu:GetOwningPlayer()
    if valid(owner) and matchesWorld(owner:GetWorld(), world, proxy) then
        menus[menu:GetAddress()] = menu
        return true, true
    end
    return valid(w)
end

-- WidgetSwitcher keeps inactive pages locally visible. Check the actual
-- selection both above the map menu and inside its floor selector.
local function isSwitcher(parent)
    if not valid(layoutClasses.WidgetSwitcher) then
        layoutClasses.WidgetSwitcher = StaticFindObject("/Script/UMG.WidgetSwitcher")
    end
    return valid(layoutClasses.WidgetSwitcher) and parent:IsA(layoutClasses.WidgetSwitcher)
end

local function activeBranch(parent, child)
    if isSwitcher(parent) then
        local active = parent:GetActiveWidget()
        return valid(active) and active:GetAddress() == child:GetAddress()
    end
    return true
end

-- A menu can be a child of the game's UI stack instead of being a directly
-- added viewport widget. Walk through WidgetTree ownership at its root.
local function onScreen(menu, owned)
    local node = menu
    for _ = 1, 48 do
        if not valid(node) or not node:IsVisible() then return false end
        if node:IsA(userWidgetClass) and node:IsInViewport() then return true end
        local parent = node:GetParent()
        if not valid(parent) then
            local outer = node:GetOuter()
            -- The native map host can attach a Slate widget without using
            -- UUserWidget:AddToViewport. Its world-scoped reference supplies
            -- ownership in that case; a detached generic search hit cannot.
            if not valid(outer) or not outer:IsA(treeClass) then return owned == true end
            parent = outer:GetOuter()
        elseif not activeBranch(parent, node) then
            return false
        end
        node = parent
    end
    return false
end

local function ownerMenu(actor)
    if not valid(actor) then return end
    local owner = actor._ui_map
    if valid(owner) then
        local menu = owner._widget.obj
        if valid(menu) and valid(menu._map_image_canvas) and onScreen(menu, true) then return menu end
    end
end

local function shortName(obj)
    return valid(obj) and obj:GetFName():ToString() or "-"
end

local function reportDiscovery(world, proxy, source, selected)
    if ticks < nextReport then return end
    nextReport = ticks + 40
    local total, visible, attached, sample = 0,0,0,selected
    for _, menu in pairs(menus) do
        if valid(menu) then
            total = total+1
            if menu:IsVisible() then visible = visible+1 end
            if onScreen(menu) then attached = attached+1 end
            sample = sample or menu
        end
    end
    local msg = string.format("fieldWorld=%s pawnWorld=%s controller=%s detail=%s/%s components=%d queried=%d menus=%d locallyVisible=%d attached=%d class=%s selected=%s",
        shortName(world),shortName(proxy or world),controllerSource,shortName(detail),shortName(proxyDetail),
        queriedOwnerCount,queriedMenuCount,total,visible,attached,
        valid(sample) and shortName(sample:GetClass()) or "-",source)
    if msg ~= lastReport then
        print("[MinimapExplorer] map-discovery " .. msg .. "\n")
        lastReport=msg
    end
end

local function currentMenu(world, proxy, gameplay)
    for i = #newMenus, 1, -1 do
        local new = newMenus[i]
        new.attempts = new.attempts + 1
        if consider(new.widget, world, proxy) or new.attempts >= 30 then table.remove(newMenus, i) end
    end
    if ticks >= nextOwnerSearch and (not valid(detail) or (proxy and not valid(proxyDetail))) then
        nextOwnerSearch = ticks + 40
        if not valid(detailClass) then detailClass = StaticFindObject("/Script/Blossom.UIMapDetailActor") end
        if valid(detailClass) then
            if not valid(detail) then detail = gameplay:GetActorOfClass(world, detailClass) end
            if proxy and not valid(proxyDetail) then proxyDetail = gameplay:GetActorOfClass(proxy, detailClass) end
        end
    end
    local nativeMenu = ownerMenu(detail) or (proxy and ownerMenu(proxyDetail))
    if nativeMenu then reportDiscovery(world,proxy,"detail",nativeMenu);return nativeMenu end
    for key, owner in pairs(owners) do
        if not valid(owner) then owners[key] = nil
        else
            local menu = owner._widget.obj
            if valid(menu) and valid(menu._map_image_canvas) and onScreen(menu,true) then
                reportDiscovery(world,proxy,"UIMap",menu)
                return menu
            end
        end
    end
    for key, menu in pairs(menus) do
        if not valid(menu) then menus[key] = nil
        elseif valid(menu._map_image_canvas) and onScreen(menu) then
            reportDiscovery(world,proxy,"widget",menu)
            return menu
        end
    end
    if ticks >= nextSearch then
        nextSearch = ticks + (listening and 200 or 100)
        -- The UMG query includes Blueprint subclasses and nested instances.
        if not valid(menuClass) then menuClass = StaticFindObject("/Script/Blossom.UIMapWidget") end
        if not valid(widgetLibrary) then widgetLibrary = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end
        local hasWorldMenu = false
        queriedMenuCount, queriedOwnerCount = 0, 0
        if valid(menuClass) and valid(widgetLibrary) then
            local found = {}
            widgetLibrary:GetAllWidgetsOfClass(world, found, menuClass, false)
            -- Unwrap every borrowed Out TArray entry before GetWorld or
            -- another reflected call can recycle the temporary parameters.
            local widgets = {}
            for _, ref in ipairs(found) do
                queriedMenuCount = queriedMenuCount+1
                widgets[#widgets+1] = ref:get()
            end
            for _, menu in ipairs(widgets) do
                local _, matched = consider(menu, world, proxy)
                if matched then hasWorldMenu = true end
            end
        end
        if not hasWorldMenu then
            local hits = FindAllOf("UIMapWidget") or {}
            queriedMenuCount = queriedMenuCount + #hits
            for _, menu in ipairs(hits) do consider(menu, world, proxy) end
        end
        for _, menu in pairs(menus) do
            if valid(menu) and valid(menu._map_image_canvas) and onScreen(menu) then
                reportDiscovery(world,proxy,"widget",menu)
                return menu
            end
        end
        -- The native map controller is an ActorComponent. When the scene
        -- keeps multiple detail actors, the first actor need not own the
        -- opened menu. Look up the few UIMap components by exact native class.
        for _, owner in ipairs(FindAllOf("UIMap") or {}) do
            if valid(owner) and matchesWorld(owner:GetWorld(),world,proxy) then
                queriedOwnerCount=queriedOwnerCount+1
                owners[owner:GetAddress()] = owner
                local menu = owner._widget.obj
                if valid(menu) and valid(menu._map_image_canvas) and onScreen(menu,true) then
                    reportDiscovery(world,proxy,"UIMap",menu)
                    return menu
                end
            end
        end
    end
    reportDiscovery(world,proxy,"none")
end

local function selectedSheet(menu, canvas)
    -- The game caches sheets in _map_images. Floor selection adds the active
    -- sheet back to the canvas. Follow UMG paint order among attached sheets.
    local top, topZ = nil, -math.huge
    for i = 0, canvas:GetChildrenCount() - 1 do
        local child = canvas:GetChildAt(i)
        if valid(child) and child:IsVisible() and child:GetRenderOpacity() > 0 then
            -- During a page fade, a direct sheet and a switcher can coexist.
            -- Compare their canvas slots, not the active leaf's inner slot.
            local page = child
            if isSwitcher(child) then page = child:GetActiveWidget() end
            if valid(page) and page:IsA(imageClass) and valid(child.Slot)
                    and (page == child or (page:IsVisible() and page:GetRenderOpacity() > 0)) then
                local z = child.Slot:GetZOrder()
                if z >= topZ then top, topZ = page, z end
            end
        end
    end
    if top then return top, topZ end
    -- Some layouts wrap the active floor in another panel. Do not select
    -- cached sheets that are detached or in an inactive WidgetSwitcher branch.
    menu._map_images:ForEach(function(_, ref)
        local candidate = ref:get()
        local child = candidate
        for _ = 1, 24 do
            if not valid(child) or not child:IsVisible() or child:GetRenderOpacity() <= 0 then return end
            local parent = child:GetParent()
            if not valid(parent) then return end
            if parent:GetAddress() == canvas:GetAddress() then
                if not valid(child.Slot) then return end
                local z = child.Slot:GetZOrder()
                if z >= topZ then top, topZ = candidate, z end
                return
            end
            if not activeBranch(parent, child) then return end
            child = parent
        end
    end)
    return top, topZ
end

local function storedMapId(current)
    if nativeIdAvailable == nil then
        nativeIdAvailable = pcall(function()
            for _, p in ipairs({{"MinimapExplorerFullMapId",-48,PropertyTypes.IntProperty},
                    {"MinimapExplorerFullMapIdSet",-44,PropertyTypes.ByteProperty}}) do
                RegisterCustomProperty({Name=p[1], Type=p[3], BelongsToClass="/Script/Blossom.UIMapImageWidget",
                    OffsetInternal={Property="_mist_canvas_render_target2d",RelativeOffset=p[2]}})
            end
        end)
    end
    -- Native field player and travel marker transforms consume this optional
    -- map ID when the sheet is attached, even before _map_images is populated.
    if nativeIdAvailable and current.MinimapExplorerFullMapIdSet == 1 then
        local n = current.MinimapExplorerFullMapId
        if type(n) == "number" and n >= 0 then return n end
    end
end

local function sheetInfo(menu, current, stored, sheetForMap)
    local id, ambiguous, ids = nil, false, {}
    menu._map_images:ForEach(function(key, value)
        local widget = value:get()
        if valid(widget) and widget:GetAddress() == current:GetAddress() then
            local found = key:get()
            if id and found ~= id then ambiguous = true end
            id = found
            ids[found] = true
        end
    end)
    -- A reused page can change its native ID before the old index entry is
    -- removed. Never draw another page's records during this transition.
    if stored and id and not ids[stored] then return end
    if ambiguous or type(id) ~= "number" then id = stored end
    if not id then return end
    local name = current:GetClass():GetFName():ToString():match("^[Ww]_(.+)_[Cc]$")
    local family=name and name:lower():gsub("_wb$",""):match("^(wm%d+_dungeon%d+_)%d+$")
    local exact
    if family and sheetForMap then
        -- The menu can reuse a first-floor widget for the next floor.
        -- Resolve the viewed page, independently of the player's field ID.
        local ok,key=pcall(sheetForMap,id)
        if ok and type(key)=="string" and key~="" then
            exact=key:lower()
            name=key:gsub("_[Ww][Bb]$","")
            if not name:lower():match("^"..family.."%d+$") then return end
        end
    end
    local asset = current._mini_map_param
    local rows = { base = name, asset = valid(asset) and asset:GetAddress() or false,
        dungeon=family, retry=ticks+(family and 3 or 20) }
    if not valid(asset) then return id, rows end
    local base = name and name:lower():gsub("_wb", "")
    asset._list:ForEach(function(key, value)
        local k = key:get()
        if type(k) ~= "string" then k = k:ToString() end
        if exact and k:lower()~=exact then return end
        if base and k:lower():gsub("_wb", "") ~= base then return end
        local data = value:get()
        if data.wide <= 0 or data.height <= 0 then return end
        -- The game writes (world - origin) as an offset from its icon slot's
        -- center anchor. Our sheet bounds and marker slots start at the top left.
        rows[#rows + 1] = { key = k, x = data.origin.X - data.wide * 0.5,
            y = data.origin.Y - data.height * 0.5, w = data.wide, h = data.height }
    end)
    if not name then
        if #rows == 1 then rows.base = rows[1].key:lower():gsub("_wb", "")
        else for i = #rows, 1, -1 do rows[i] = nil end end
    end
    return id, rows
end

local function rectangle(rows, exactKey)
    if #rows == 0 then return nil end
    local first = rows[1]
    local identical = true
    for _, r in ipairs(rows) do
        if exactKey and r.key:lower() == exactKey:lower() then return r end
        if first.x ~= r.x or first.y ~= r.y or first.w ~= r.w or first.h ~= r.h then identical = false end
    end
    if identical and not exactKey then return first end
end

local function inCanvas(source, target, x, y)
    local absolute = slate:LocalToAbsolute(source, { X = x, Y = y })
    local localPoint = slate:AbsoluteToLocal(target, absolute)
    return localPoint.X, localPoint.Y
end

local function axes(source, target, w, h)
    local x, y = inCanvas(source, target, 0, 0)
    local rx, ry = inCanvas(source, target, w, 0)
    local dx, dy = inCanvas(source, target, 0, h)
    return { x = x, y = y, xx = rx - x, xy = ry - y, yx = dx - x, yy = dy - y }
end

local function geometry(c, mapImage, range)
    -- Sample three painted points rather than interpreting UMG zoom as a
    -- particular slot size/scale. This follows both native pan and zoom.
    local target = c.pinCanvas:GetCachedGeometry()
    local image = mapImage:GetCachedGeometry()
    local viewport = range:GetCachedGeometry()
    local s, v = slate:GetLocalSize(image), slate:GetLocalSize(viewport)
    if s.X <= 0 or s.Y <= 0 or v.X <= 0 or v.Y <= 0 then return false end
    c.art = axes(image, target, s.X, s.Y)
    c.clip = axes(image, viewport, s.X, s.Y)
    c.width, c.height = v.X, v.Y
    local unit = axes(target, viewport, 1, 1)
    local scale = math.sqrt(unit.xx * unit.xx + unit.xy * unit.xy)
    if scale <= 0 or c.art.xx * c.art.yy == c.art.xy * c.art.yx then return false end
    c.pinScale = 1 / scale
    c.pinAngle = -math.deg(math.atan(unit.xy, unit.xx))
    return true
end

-- Some Lua bridge builds cannot marshal FGeometry. Only reconstruct layouts
-- with known UMG rules: fixed/stretched canvas slots, single-content retainers,
-- and the root of a nested UserWidget. Unresolved layout suppresses the marks.
local function isUMG(node, name)
    if not valid(layoutClasses[name]) then layoutClasses[name] = StaticFindObject("/Script/UMG." .. name) end
    return valid(node) and valid(layoutClasses[name]) and node:IsA(layoutClasses[name])
end

local function ancestry(node)
    local path = {}
    while valid(node) and #path < 48 do
        path[#path + 1] = node
        local parent = node:GetParent()
        if not valid(parent) then
            local outer = node:GetOuter()
            if not valid(outer) or not outer:IsA(treeClass) then break end
            parent = outer:GetOuter()
        end
        node = parent
    end
    return path
end

local function same(a, b) return a:GetAddress() == b:GetAddress() end

local function fixedSize(w)
    local slot = w.Slot
    if not isUMG(slot, "CanvasPanelSlot") then return end
    local a = slot:GetAnchors()
    if a.Minimum.X ~= a.Maximum.X or a.Minimum.Y ~= a.Maximum.Y then return end
    local s = slot:GetAutoSize() and w:GetDesiredSize() or slot:GetSize()
    if s.X > 0 and s.Y > 0 then return s.X, s.Y end
end

local function layoutAxis(parentSize, first, last, offset, tail, alignment, autoSize)
    if first ~= last then return first * parentSize + offset, (last - first) * parentSize - offset - tail end
    local size = autoSize or tail
    return first * parentSize + offset - size * alignment, size
end

local function place(path, index, width, height)
    local x, y, sx, sy = 0, 0, 1, 1
    for i = index - 1, 1, -1 do
        local child, parent = path[i], path[i + 1]
        local left, top = 0, 0
        if isUMG(child.Slot, "CanvasPanelSlot") then
            local slot = child.Slot
            local a, m, align = slot:GetAnchors(), slot:GetOffsets(), slot:GetAlignment()
            local desired = slot:GetAutoSize() and child:GetDesiredSize()
            left, width = layoutAxis(width, a.Minimum.X, a.Maximum.X, m.Left, m.Right, align.X, desired and desired.X)
            top, height = layoutAxis(height, a.Minimum.Y, a.Maximum.Y, m.Top, m.Bottom, align.Y, desired and desired.Y)
        elseif not isUMG(parent, "RetainerBox") and not parent:IsA(userWidgetClass) then
            return
        end
        local t, pivot = child.RenderTransform, child.RenderTransformPivot
        if not t or not pivot or t.Angle ~= 0 or t.Shear.X ~= 0 or t.Shear.Y ~= 0 then return end
        x = x + sx * (left + t.Translation.X + width * pivot.X * (1 - t.Scale.X))
        y = y + sy * (top + t.Translation.Y + height * pivot.Y * (1 - t.Scale.Y))
        sx, sy = sx * t.Scale.X, sy * t.Scale.Y
    end
    if sx > 0 and sy > 0 then return { x=x, y=y, sx=sx, sy=sy, w=width, h=height } end
end

local function relativeArt(img, layer)
    return { x=(img.x-layer.x)/layer.sx, y=(img.y-layer.y)/layer.sy,
        xx=img.w*img.sx/layer.sx, yy=img.h*img.sy/layer.sy, xy=0, yx=0 }
end

local function slotGeometry(c, image, range)
    local a, b, d = ancestry(image), ancestry(c.pinCanvas), ancestry(range)
    local ai, bi, di = #a, #b, #d
    if not same(a[ai], b[bi]) or not same(b[bi], d[di]) then return end
    while ai > 1 and bi > 1 and di > 1 and same(a[ai-1], b[bi-1]) and same(b[bi-1], d[di-1]) do
        ai, bi, di = ai - 1, bi - 1, di - 1
    end
    -- If the common canvas stretches, an explicitly sized ancestor can still
    -- establish its real allocation. Never guess screen dimensions or DPI.
    local w, h = fixedSize(a[ai])
    while not w and ai < #a do
        ai, bi, di = ai + 1, bi + 1, di + 1
        w, h = fixedSize(a[ai])
    end
    if not w then return end
    local img, cvs, view = place(a,ai,w,h), place(b,bi,w,h), place(d,di,w,h)
    if not img or not cvs or not view or img.w <= 0 or img.h <= 0 or view.w <= 0 or view.h <= 0 then return end
    c.art, c.clip = relativeArt(img,cvs), relativeArt(img,view)
    c.width, c.height, c.pinScale = view.w, view.h, view.sx / cvs.sx
    return true
end

local function nativeIconLayout(c, current, range, a, b)
    local panel = current._map_icon_canvas_priority
    if not valid(panel) or not panel:IsVisible() then return end
    -- Measure within the selected sheet. The game's viewport may not expose
    -- FGeometry or a fixed extent; neither is needed for a shared ancestor.
    a, b = a or ancestry(current._map_image), b or ancestry(panel)
    local ai, bi = #a, #b
    if not same(a[ai],b[bi]) then return end
    while ai>1 and bi>1 and same(a[ai-1],b[bi-1]) do ai,bi=ai-1,bi-1 end
    local w,h = fixedSize(a[ai])
    local function measure(width,height)
        local img, layer = place(a,ai,width,height), place(b,bi,width,height)
        if img and layer and img.w>0 and img.h>0 and layer.w>0 and layer.h>0 then
            return relativeArt(img,layer), layer
        end
    end
    local art, layer
    if w then
        art,layer = measure(w,h)
    else
        -- Canvas anchor positions depend linearly on the parent allocation.
        -- Equal fixed-size or centre-anchored branches cancel it exactly.
        -- Verify that independence before using a result with no known extent.
        art,layer = measure(1024,1024)
        local other,otherLayer = measure(2048,2048)
        if not art or not other then return end
        for _,k in ipairs({"x","y","xx","yy"}) do
            if math.abs(art[k]-other[k])>1e-6 then return end
        end
        if layer.w~=otherLayer.w or layer.h~=otherLayer.h then layer=nil end
    end
    if not art then return end
    local sx, sy = 1, 1
    for _, node in ipairs(b) do
        if valid(range) and same(node, range) then break end
        local t = node.RenderTransform
        if t then sx, sy = sx * t.Scale.X, sy * t.Scale.Y end
    end
    if sx <= 0 or sy <= 0 then return end
    c.pinCanvas, c.tree = panel, panel:GetOuter()
    c.art, c.clip, c.pinAngle, c.pinScale = art, nil, nil, 1 / math.sqrt(sx*sy)
    if layer then c.anchorWidth, c.anchorHeight = layer.w,layer.h end
    return true
end

-- Place the overlay beside the image when the priority canvas is outside its
-- zoom retainer or has an unknown layout. Both siblings then inherit the same
-- retainer transform; the renderer mirrors the image slot and local transform.
local function imageSiblingLayout(c, current, range)
    local img = current._map_image
    local panel = img:GetParent()
    if not valid(panel) or not isUMG(panel,"CanvasPanel") or not img:IsVisible() then return end
    local w,h = fixedSize(img)
    if not w then return end
    local render = img.RenderTransform
    if render.Angle~=0 or render.Shear.X~=0 or render.Shear.Y~=0 then return end
    local sx,sy = 1,1
    for _,node in ipairs(ancestry(img)) do
        if valid(range) and same(node,range) then break end
        local t = node.RenderTransform
        if t then sx,sy = sx*t.Scale.X,sy*t.Scale.Y end
    end
    if sx<=0 or sy<=0 then return end
    c.art = { x=0, y=0, xx=w, xy=0, yx=0, yy=h }
    c.clip,c.pinAngle,c.pinScale = nil,nil,1/math.sqrt(sx*sy)
    c.pinCanvas,c.tree,c.mirrorImage = panel,panel:GetOuter(),img
    c.anchorWidth,c.anchorHeight = w,h
    return true
end

local function hasAncestor(path, node)
    for _,parent in ipairs(path) do
        if same(parent,node) then return true end
    end
    return false
end

local function zoomLayerLayout(c, current, range, retainer)
    -- The native zoom slider scales only this RetainerBox. Keep marks inside
    -- the same retainer so Slate also moves them on frames between Lua draws.
    local panel = current._map_icon_canvas_priority
    if not valid(panel) or not panel:IsVisible() then return end
    local a = ancestry(current._map_image)
    if not hasAncestor(a,retainer) then return end
    local b = ancestry(panel)
    if hasAncestor(b,retainer) then
        local ok, ready = pcall(nativeIconLayout,c,current,range,a,b)
        if ok and ready then return "native-icons" end
    end
    if imageSiblingLayout(c,current,range) then return "image-sibling" end
end

function M.refresh(sheetForMap)
    ticks = ticks + 1
    M.reason, M.stage = nil, "no-world"
    local viewport, gameplay = helpers.GetGameViewportClient(), helpers.GetGameplayStatics()
    if not valid(viewport) or not valid(gameplay) then return end
    -- In this game the local controller belongs to PL_<field>, while the
    -- playable pawn can belong to the L_Field container. Keep UI lookup in
    -- both worlds; native placement and save queries use the controller world.
    if not valid(localController) and ticks >= nextControllerSearch then
        nextControllerSearch = ticks + 40
        if helpers.GetPlayerController then localController = helpers.GetPlayerController() end
    end
    local controller = localController
    controllerSource = "UEHelpers"
    if not valid(controller) then controller = gameplay:GetPlayerController(viewport, 0); controllerSource="viewport" end
    local controllerWorld = valid(controller) and controller:GetWorld() or nil
    local pawn = gameplay:GetPlayerPawn(viewport, 0)
    local pawnWorld = valid(pawn) and pawn:GetWorld() or nil
    local world = valid(controllerWorld) and controllerWorld or pawnWorld
    if not valid(controllerWorld) then controllerSource = "pawn" end
    if not valid(world) then return end
    local address = world:GetAddress()
    local proxy = valid(pawnWorld) and pawnWorld:GetAddress() ~= address and pawnWorld or nil
    local nextProxyAddress = proxy and proxy:GetAddress()
    if address ~= worldAddress then
        menus, owners, sheet, mapId, candidates, detail = {}, {}, nil, nil, nil, nil
        worldAddress, nextSearch, nextOwnerSearch, nextGeometry, nextSlotLayout = address, 0, 0, 0, 0
        nextReport, queriedMenuCount, queriedOwnerCount = 0, 0, 0
    end
    if proxyAddress ~= nextProxyAddress then
        proxyAddress, proxyDetail, nextOwnerSearch, nextSearch = nextProxyAddress, nil, 0, 0
        menus, owners = {}, {}
    end
    if not valid(userWidgetClass) then userWidgetClass = StaticFindObject("/Script/UMG.UserWidget") end
    if not valid(treeClass) then treeClass = StaticFindObject("/Script/UMG.WidgetTree") end
    if not valid(imageClass) then imageClass = StaticFindObject("/Script/Blossom.UIMapImageWidget") end
    if not valid(slate) then slate = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary") end
    M.stage = "no-menu"
    if not valid(userWidgetClass) or not valid(treeClass) or not valid(imageClass) then return end
    local menu = currentMenu(world, proxy, gameplay)
    if not menu then
        sheet, mapId, candidates = nil, nil, nil
        return
    end
    local canvas = menu._map_image_canvas
    M.stage, M.reason = "no-sheet", t("大地图已打开，等待当前楼层图层", "Area map open; waiting for the current floor")
    local current, z = selectedSheet(menu, canvas)
    if not valid(current) or not valid(current._map_image) then
        sheet, mapId, candidates = nil, nil, nil
        return
    end
    M.stage, M.reason = "no-map-id", t("大地图已打开，等待读取区域编号", "Area map open; waiting for the area ID")
    local param = current._mini_map_param
    local asset = valid(param) and param:GetAddress() or false
    local stored = storedMapId(current)
    if not valid(sheet) or sheet:GetAddress() ~= current:GetAddress() or not candidates or candidates.asset ~= asset or
            (stored and stored ~= mapId) or (candidates.dungeon and not stored) or
            ((#candidates == 0 or candidates.dungeon) and ticks >= candidates.retry) then
        mapId, candidates = sheetInfo(menu, current, stored, sheetForMap)
        sheet = current
        nextGeometry, nextSlotLayout = 0, 0
    end
    if not candidates then return end
    local c = { world = world, fieldWorld = world, widget = menu, pinCanvas = canvas, tree = canvas:GetOuter(),
        mapId = mapId, sheetBaseKey = candidates.base, sheetKey = #candidates == 1 and candidates[1].key or nil,
        sheetRows = candidates, pinZOrder = math.max(10000, z + 1) }
    local range = menu._map_range
    local retainer = current._retainer_box
    if valid(retainer) then
        local ok, x, y = pcall(function()
            local scale = retainer.RenderTransform.Scale
            return scale.X,scale.Y
        end)
        if ok then c.mapZoomX,c.mapZoomY = x,y end
    end
    M.stage, M.reason = "no-layout", t("等候地图尺寸", "Waiting for map dimensions")
    if valid(retainer) then
        local ok, stage = pcall(zoomLayerLayout,c,current,range,retainer)
        if ok and stage then M.reason,M.stage=nil,stage; return c end
    end
    if valid(range) and valid(slate) and ticks >= nextGeometry then
        local ok, ready = pcall(geometry, c, current._map_image, range)
        if ok and ready then M.reason, M.stage = nil, "slate"; return c end
        -- A page change may report zero size until the next paint. Back
        -- off only when the bridge cannot read FGeometry at all.
        if not ok then nextGeometry = ticks + 20 end
    end
    if valid(range) and ticks >= nextSlotLayout then
        local ok, ready = pcall(slotGeometry, c, current._map_image, range)
        if ok and ready then M.reason, M.stage = nil, "slots"; return c end
        nextSlotLayout = ticks + 20
    end
    local ok, ready = pcall(nativeIconLayout, c, current, range)
    if ok and ready then
        M.reason, M.stage = nil, "native-icons"
        return c
    end
    if valid(current._map_icon_canvas_priority) and current._map_icon_canvas_priority:IsVisible() and
            imageSiblingLayout(c,current,range) then
        M.reason, M.stage = nil, "image-sibling"
        return c
    end
end

function M.project(c, x, y, z, padding, record)
    local u, v
    local key = record and record.sheetKey
    if key and c.sheetKey and key:lower() ~= c.sheetKey:lower() then return end
    if record and (record.u ~= nil or record.v ~= nil) then
        u, v = record.u, record.v
    else
        local row = rectangle(c.sheetRows, key or c.sheetKey)
        if not row or type(x) ~= "number" or type(y) ~= "number" then return end
        u, v = (x - row.x) / row.w, (y - row.y) / row.h
    end
    if type(u) ~= "number" or type(v) ~= "number" or not (u >= 0 and u <= 1 and v >= 0 and v <= 1) then return end
    local clip = c.clip
    if clip then
        local vx,vy = clip.x + u*clip.xx + v*clip.yx, clip.y + u*clip.xy + v*clip.yy
        padding = padding or 0
        if vx < padding or vy < padding or vx > c.width-padding or vy > c.height-padding then return end
    end
    local a = c.art
    return a.x + u * a.xx + v * a.yx, a.y + u * a.xy + v * a.yy
end

return M
