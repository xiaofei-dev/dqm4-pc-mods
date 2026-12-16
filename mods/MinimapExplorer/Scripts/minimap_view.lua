local t = require("ui_locale").t
local helpers = require("UEHelpers")
local M = {}
local hud, owner, pendingOwner, pendingHUD, map, metadata, material, sampling
local worldId, scans, lastUsableHUD
local retryAt, ticks = 0, 0
local materialClass, uvName, angleName, nativePoseBound
local fieldController, nextControllerLookup, nativeIdBound, nextZoomTry, zoomError
local activeMotion, overlayHUD, overlayCanvas, overlayZ

-- A construction notification can outlive its widget before the next poll.
local function check(obj) return obj:IsValid() end
local function valid(obj)
    if not obj then return false end
    local ok, live = pcall(check, obj)
    return ok and live
end

local function near(a, b)
    return math.abs(a - b) < 0.0001
end

local function readRegion(rect)
    local r = { l=rect.Min.X, t=rect.Min.Y, r=rect.Max.X, b=rect.Max.Y, valid=rect.bIsValid }
    if type(r.l) ~= "number" or type(r.t) ~= "number" or type(r.r) ~= "number" or type(r.b) ~= "number"
            or (type(r.valid) ~= "boolean" and type(r.valid) ~= "number") then error("unsupported brush UV fields") end
    return r
end

local function requestPaint()
    if valid(map) and valid(map._retainer_box) then map._retainer_box:RequestRender() end
    if valid(hud) and valid(hud._mini_map_mask) then hud._mini_map_mask:RequestRender() end
end

local function originalChart()
    local state=sampling
    sampling,zoomError,nextZoomTry=nil,nil,nil
    if not state or not valid(state.widget) then return end
    local scale=state.widget.RenderTransform.Scale
    -- Restore only the transform we own. The game may have rebound the
    -- widget to a different sheet with its own scale in the meantime.
    if near(scale.X,state.x) and near(scale.Y,state.y) then
        state.widget:SetRenderScale({X=state.baseX,Y=state.baseY})
        requestPaint()
    end
end

function M.clear()
    activeMotion, overlayHUD, overlayCanvas, overlayZ = nil, nil, nil, nil
    originalChart()
    hud, owner, map, metadata, material, worldId, lastUsableHUD = nil, nil, nil, nil, nil, nil, nil
    fieldController, nextControllerLookup = nil, 0
    scans, retryAt = 0, 0
    M.reason = nil
end

-- The scrolling material can ignore UV changes and the inner image scale
-- even when UMG reads both values back. Transform the composed map once,
-- outside its retainer. The frame, player arrow and mod pins are siblings.
local function applySampling(img,zoom)
    local res=img.Brush.ResourceObject
    if not valid(res) then return false end
    if not valid(materialClass) then materialClass=StaticFindObject("/Script/Engine.MaterialInstanceDynamic") end
    if not valid(materialClass) or not res:IsA(materialClass) then return false end
    local scale=map.RenderTransform.Scale
    local x,y=scale.X,scale.Y
    local state=sampling
    if state and (not valid(state.widget) or state.widget:GetAddress()~=map:GetAddress()
            or not (near(x,state.x) and near(y,state.y))) then
        -- A native reset (including a non-unit scale) becomes the new baseline.
        state,sampling=nil,nil
    end
    local bx,by=state and state.baseX or x,state and state.baseY or y
    local pivot=map.RenderTransformPivot
    local size=img.Slot:GetSize()
    local aperture=hud._mapframe_actual_size_canvas.Slot:GetSize().X
    if not pivot or not near(pivot.X,.5) or not near(pivot.Y,.5) or
            not (aperture>0 and size.X*bx>=aperture*zoom and size.Y*by>=aperture*zoom) then
        error("The composed minimap cannot cover the centered aperture")
    end
    local tx,ty=bx/zoom,by/zoom
    if state and near(x,tx) and near(y,ty) then return true end
    local ok,why=pcall(function()
        map:SetRenderScale({X=tx,Y=ty})
        local live=map.RenderTransform.Scale
        if not near(live.X,tx) or not near(live.Y,ty) then error("Composed minimap scale did not persist") end
    end)
    if not ok then
        -- A setter can fail after applying just one axis.
        sampling=nil
        local live=map.RenderTransform.Scale
        if not near(live.X,bx) or not near(live.Y,by) then
            map:SetRenderScale({X=bx,Y=by})
            requestPaint()
        end
        error(why)
    end
    sampling={widget=map,baseX=bx,baseY=by,x=tx,y=ty}
    requestPaint()
    print(string.format("[MinimapExplorer] Composed map scale %.4fx%.4f at %.2fx\n",tx,ty,zoom))
    return true
end

local function zoomStatus()
    if zoomError == "material" then
        return t("等候游戏的滚动地图材质", "Waiting for the scrolling map material")
    end
    return t("小地图范围暂时无法调整，正在重试", "Minimap range unavailable; retrying")
end

local function nativeZoom(img, zoom)
    if nextZoomTry and ticks < nextZoomTry then return 1, zoomStatus() end
    local ok, ready = pcall(applySampling, img, zoom)
    if ok and ready then
        zoomError, nextZoomTry = nil, nil
        return zoom
    end
    local cause = ok and "material" or "sampling"
    if zoomError ~= cause then
        print("[MinimapExplorer] " .. (ok and "Waiting for the scrolling map material" or tostring(ready)) .. "\n")
    end
    originalChart()
    zoomError, nextZoomTry = cause, ticks+30
    return 1, zoomStatus()
end

local function fieldWorld(fallback)
    if not valid(fieldController) and ticks >= (nextControllerLookup or 0) then
        nextControllerLookup = ticks + 100
        fieldController = helpers.GetPlayerController()
    end
    if valid(fieldController) then
        local world = fieldController:GetWorld()
        if valid(world) then return world end
    end
    return fallback
end

local function fieldMapId()
    if nativeIdBound == nil then
        nativeIdBound = pcall(function()
            for _, p in ipairs({{"ExplorerFieldMapId",-48,PropertyTypes.IntProperty},
                    {"ExplorerFieldMapIdSet",-44,PropertyTypes.ByteProperty}}) do
                RegisterCustomProperty({Name=p[1],Type=p[3],BelongsToClass="/Script/Blossom.UIMapImageWidget",
                    OffsetInternal={Property="_mist_canvas_render_target2d",RelativeOffset=p[2]}})
            end
        end)
    end
    if nativeIdBound and map.ExplorerFieldMapIdSet == 1 then
        local n = map.ExplorerFieldMapId
        if type(n) == "number" and n >= 0 then return n end
    end
end
local function sameWorld(widget, world)
    if not valid(widget) then return false end
    local w = widget:GetWorld()
    if valid(w) and w:GetAddress() == world:GetAddress() then return true end
    local controller = widget:GetOwningPlayer()
    if not valid(controller) then return false end
    w = controller:GetWorld()
    return valid(w) and w:GetAddress() == world:GetAddress()
end

-- New widgets are announced on construction; wait for bindings on the game
-- thread. At most three catch-up lookups per world cover enabling mid-session.
local listening = pcall(NotifyOnNewObject, "/Script/Blossom.FieldHUDWidgetMinimap", function(widget)
    pendingHUD = widget
end)
pcall(NotifyOnNewObject, "/Script/Blossom.UIFieldHUDWidget", function(widget)
    pendingOwner = widget
end)

local function ready(h)
    return valid(h) and h:IsVisible() and valid(h._map_canvas) and valid(h._map_image)
end

local function getHUD(world)
    if pendingOwner and not valid(pendingOwner) then pendingOwner = nil end
    if pendingHUD and not valid(pendingHUD) then pendingHUD = nil end
    if pendingOwner and (sameWorld(pendingOwner, world) or pendingOwner:IsInViewport()) then
        owner, pendingOwner = pendingOwner, nil
    end
    if valid(owner) and owner:IsVisible() and ready(owner._minimap) then
        hud, lastUsableHUD = owner._minimap, true
        return hud
    end
    if ready(pendingHUD) and sameWorld(pendingHUD, world) then
        hud, pendingHUD = pendingHUD, nil
    end
    if ready(hud) and sameWorld(hud, world) then
        lastUsableHUD = true
        return hud
    end
    if lastUsableHUD then
        lastUsableHUD, scans, retryAt = false, 0, 0
    end
    if ticks < retryAt or (listening and scans >= 3) then return nil end
    scans = scans + 1
    retryAt = ticks + (scans >= 3 and 150 or 30 * scans)
    -- Keep the actual field HUD even before its child sheet has been built.
    -- Screens constructed hidden can become visible without a new-object event.
    for _, wrapper in ipairs(FindAllOf("UIFieldHUDWidget") or {}) do
        if valid(wrapper) and (sameWorld(wrapper, world) or wrapper:IsInViewport()) then
            owner = wrapper
            if owner:IsVisible() and ready(owner._minimap) then
                hud, lastUsableHUD = owner._minimap, true
                return hud
            end
        end
    end
    for _, h in ipairs(FindAllOf("FieldHUDWidgetMinimap") or {}) do
        if sameWorld(h, world) then
            hud = h
            if ready(h) then
                lastUsableHUD = true
                return h
            end
        end
    end
end

local function asText(key)
    if type(key) == "string" then return key end
    return key:ToString()
end

local function readSheetRows(mapImage, asset, expected, previous)
    local className = mapImage:GetClass():GetFName():ToString()
    local sheetKey = className:match("^[Ww]_(.+)_[Cc]$")
    local baseKey=sheetKey and sheetKey:lower():gsub("_wb$","")
    local dungeon=baseKey and baseKey:match("^(wm%d+_dungeon%d+_)%d+$")
    local rows = { matched = {}, variants = {}, all = {}, byName={}, nextCheck = 0,
        base = sheetKey, asset = asset:GetAddress(), expected=expected, dungeon=dungeon, reread=ticks+20 }
    -- The native path builder formats W_<field key>_C, stripping "_WB".
    -- Both regular and world-before-change variants can share that widget.
    asset._list:ForEach(function(key, value)
        local keyText = asText(key:get())
        local k = keyText:lower():gsub("_wb", "")
        local r = value:get()
        if r.wide > 0 and r.height > 0 then
            -- DA.origin is the world location at the *center* of the image.
            -- The shared row contract uses the world location at its top left.
            local w,h=r.wide,r.height
            local x,y=r.origin.X-w/2,r.origin.Y-h/2
            local row=previous and previous.byName[keyText:lower()]
            if not row or row.x~=x or row.y~=y or row.w~=w or row.h~=h then
                row={key=keyText,x=x,y=y,w=w,h=h}
            end
            rows.byName[keyText:lower()]=row
            rows.all[#rows.all + 1] = row
            if baseKey and k == baseKey then
                rows.matched[#rows.matched + 1] = row
            elseif (baseKey=="wm005_field_00" and
                    (k:match("^wm005_field_%d+$") or k:match("^wm005_field_00_[%w_]+$"))) or
                    (dungeon and k:match("^"..dungeon.."%d+$")) then
                rows.variants[#rows.variants + 1] = row
            end
        end
    end)
    if #rows.all > 0 then return rows end
end

local function distanceError(r, u, v, pos)
    local dx, dy = r.x + u * r.w - pos.X, r.y + v * r.h - pos.Y
    return dx * dx + dy * dy
end

local function nativeRow(rows, pos, u, v, width, height)
    -- Dungeon floors can share the widget, world and even the image center.
    -- The native field ID disambiguates them before the player starts moving.
    -- Do not fall through to the old class while the requested row is loading.
    if rows.expected and rows.dungeon then
        local name=rows.expected:lower()
        if not name:gsub("_wb$",""):match("^"..rows.dungeon.."%d+$") then return nil end
        local target=rows.byName[name]
        if target and distanceError(target,u,v,pos)>100^2 then
            -- During a switch the field ID and rendered UV can advance
            -- on different frames. Wait if the pose still fits a sibling.
            for key,r in pairs(rows.byName) do
                if r~=target and key:gsub("_wb$",""):match("^"..rows.dungeon.."%d+$")
                    and distanceError(r,u,v,pos)<=100^2 then return nil end
            end
        end
        return target
    end
    if #rows.matched > 0 and #rows.variants > 0 then
        -- Some fields keep the widget while the displayed rectangle can
        -- change. Compare the rendered center against the pawn on each
        -- candidate sheet. Never borrow the rectangle of another region.
        local best, bestError
        local ambiguous = false
        for _, group in ipairs({rows.matched,rows.variants}) do
            for _, r in ipairs(group) do
                local err=distanceError(r,u,v,pos)
                if not bestError or err < bestError then
                    ambiguous = best and bestError-err < 1 and
                        (r.x~=best.x or r.y~=best.y or r.w~=best.w or r.h~=best.h)
                    best,bestError=r,err
                elseif err-bestError < 1 and (r.x~=best.x or r.y~=best.y or r.w~=best.w or r.h~=best.h) then
                    ambiguous = true
                end
            end
        end
        if not ambiguous and bestError <= 100^2 then return best end
        return nil
    end
    if #rows.matched == 1 then return rows.matched[1] end
    if #rows.matched > 1 then
        local best, bestError
        for _, r in ipairs(rows.matched) do
            local err = distanceError(r, u, v, pos)
            if not bestError or err < bestError then best, bestError = r, err end
        end
        return best
    end

    -- Unnamed sheet variants are only usable when the texture aspect and the
    -- material's current player UV independently identify one world rectangle.
    if rows.verified and distanceError(rows.verified, u, v, pos) <= 100^2 then return rows.verified end
    if ticks < rows.nextCheck then return nil end
    rows.nextCheck, rows.verified = ticks + 10, nil
    local found
    for _, r in ipairs(rows.all) do
        local aspectMatches = math.abs((width / height) / (r.w / r.h) - 1) < 0.001
        if aspectMatches and distanceError(r, u, v, pos) <= 100^2 then
            if found and (found.x ~= r.x or found.y ~= r.y or found.w ~= r.w or found.h ~= r.h) then
                return nil
            end
            found = r
        end
    end
    rows.verified = found
    return found
end

local function bindPose()
    -- These three native cache fields are written together when the HUD updates
    -- its circular icon positions. On Steam build 26482399 they immediately
    -- follow the frame canvas pointer (+8, +16, +24). The angle is in degrees,
    -- the two coordinates are signed full-sheet pixels from its center anchor.
    for _, p in ipairs({
        { "MinimapExplorerViewAngle", PropertyTypes.FloatProperty, 8 },
        { "MinimapExplorerViewX", PropertyTypes.DoubleProperty, 16 },
        { "MinimapExplorerViewY", PropertyTypes.DoubleProperty, 24 },
    }) do
        RegisterCustomProperty({ Name = p[1], Type = p[2], BelongsToClass = "/Script/Blossom.FieldHUDWidgetMinimap",
            OffsetInternal = { Property = "_mapframe_actual_size_canvas", RelativeOffset = p[3] } })
    end
end

local function nativePose(h, width, height)
    if nativePoseBound then
        local angle, x, y = h.MinimapExplorerViewAngle, h.MinimapExplorerViewX, h.MinimapExplorerViewY
        -- Native startup uses 99999 for all three until the first field frame.
        if type(angle) == "number" and angle >= -180 and angle <= 180 and type(x) == "number" and type(y) == "number" then
            local u, v = 0.5 + x / width, 0.5 + y / height
            if u >= -0.1 and u <= 1.1 and v >= -0.1 and v <= 1.1 then return u, v, math.rad(angle) end
        end
    end
end

local function shaderPose(mid)
    if not uvName then uvName, angleName = FName("UVOffset"), FName("MapAngle") end
    local uv = mid:K2_GetVectorParameterValue(uvName)
    local u,v,angle=0.5+uv.R,0.5+uv.G,-mid:K2_GetScalarParameterValue(angleName)
    -- The MID can expose an uninitialized offset for a frame during travel.
    if u>=-0.1 and u<=1.1 and v>=-0.1 and v<=1.1 and math.abs(angle)<math.huge then
        return u,v,angle
    end
end

local function pose(h, img, width, height)
    if nativePoseBound == nil then nativePoseBound = pcall(bindPose) end
    local u,v,angle = nativePose(h,width,height)
    if u then return u,v,angle end
    -- Fallback for bridge versions without read-only custom float/double fields.
    local resource = img.Brush.ResourceObject
    if not valid(resource) then return end
    if not valid(material) or resource:GetAddress() ~= material:GetAddress() then
        if not valid(materialClass) then materialClass = StaticFindObject("/Script/Engine.MaterialInstanceDynamic") end
        if not valid(materialClass) or not resource:IsA(materialClass) then return end
        material = resource
    end
    -- The native shader receives signed icon position / sheet size, before the
    -- image-center bias. Both sources return ordinary top-left UVs to callers.
    return shaderPose(material)
end

local function waiting(reason, c)
    M.reason = reason
    return c
end

local function waitingView(reason, c)
    if sampling then originalChart() end
    return waiting(reason, c)
end

local function markerSurface(h, canvas)
    -- The game's destination arrows use the center of _minimap_canvas
    -- (Shipping 0x145af9818), in the same local units as its field map.
    -- This sibling overlay keeps moving markers outside the terrain retainer.
    local outer = h._minimap_canvas
    if not valid(outer) then return canvas, valid(map.Slot) and map.Slot:GetZOrder()+1 or 1 end
    if overlayHUD ~= h:GetAddress() or not valid(overlayCanvas) or overlayCanvas:GetAddress() ~= outer:GetAddress() then
        overlayHUD, overlayCanvas, overlayZ = h:GetAddress(), outer, 1
        local node = canvas
        for _ = 1, 32 do
            if not valid(node) then break end
            local parent = node:GetParent()
            if valid(parent) and parent:GetAddress() == outer:GetAddress() then
                if valid(node.Slot) then overlayZ = node.Slot:GetZOrder()+1 end
                break
            end
            node = parent
        end
    end
    return overlayCanvas,overlayZ
end

function M.refresh(zoom, needPins, sheetForMap)
    activeMotion = nil
    ticks = ticks + 1
    local viewport, gameplay = helpers.GetGameViewportClient(), helpers.GetGameplayStatics()
    if not valid(viewport) or not valid(gameplay) then return waitingView(t("等候游戏视口", "Waiting for the viewport")) end
    local pawn = gameplay:GetPlayerPawn(viewport, 0)
    if not valid(pawn) then return waitingView(t("等候场景角色", "Waiting for the player character")) end
    local world = pawn:GetWorld()
    if not valid(world) then return waitingView(t("等候场景", "Waiting for the world")) end
    if world:GetAddress() ~= worldId then
        M.clear()
        worldId = world:GetAddress()
    end
    local h = getHUD(world)
    if not h then return waitingView(t("等候野外小地图", "Waiting for the field minimap")) end
    local m, canvas, frame = h._map_image, h._map_canvas, h._mapframe_actual_size_canvas
    if not valid(m) or not valid(canvas) then return waitingView(t("等候小地图画布", "Waiting for the minimap canvas")) end
    if not valid(map) or map:GetAddress() ~= m:GetAddress() then
        originalChart()
        map, metadata, material = m, nil, nil
    end
    local pinCanvas, zOrder = markerSurface(h, canvas)
    local c = { world = world, fieldWorld = fieldWorld(world), mapId = fieldMapId(), widget = h,
        tree = pinCanvas:GetOuter(), pinCanvas = pinCanvas, pinZOrder = zOrder }
    zoom = math.max(1, math.min(2, zoom or 1))
    if zoom == 1 then
        originalChart()
        c.zoomActive, c.actualZoom = true, 1
        if needPins == false then return waiting(nil, c) end
    end
    local img = map._map_image
    if not valid(img) or not valid(img.Slot) or not valid(frame) or not valid(frame.Slot) then
        return waitingView(t("等候地图图像和圆框", "Waiting for the map image and frame"), c)
    end
    local effective, why = 1, nil
    if zoom > 1 then effective, why = nativeZoom(img, zoom) end
    c.zoomActive, c.actualZoom, c.zoomReason = not why, effective, why
    if needPins == false then return waiting(why, c) end
    local tex = img.Slot:GetSize()
    if tex.X <= 0 or tex.Y <= 0 then return waiting(t("等候地图尺寸", "Waiting for map dimensions"), c) end
    local u, v, angle = pose(h, img, tex.X, tex.Y)
    if not u then return waiting(t("等候地图中心和朝向", "Waiting for the map center and heading"), c) end
    local aperture = frame.Slot:GetSize()
    if aperture.X <= 0 then return waiting(t("等候小地图圆框尺寸", "Waiting for the minimap frame size"), c) end
    local scale = map.RenderTransform.Scale
    -- The composite transform already includes the range multiplier.
    local sx, sy = scale.X, scale.Y
    local param = map._mini_map_param
    local expected
    if sheetForMap and c.mapId then
        local ok,name=pcall(sheetForMap,c.mapId)
        if ok and type(name)=="string" and name~="" then expected=name end
    end
    local res=img.Brush.ResourceObject
    local resource=valid(res) and res:GetAddress()
    if not valid(param) then
        metadata = nil
    elseif not metadata or metadata.asset ~= param:GetAddress() or metadata.mapId~=c.mapId or
            metadata.expected~=expected or metadata.resource~=resource or metadata.width~=tex.X or
            metadata.height~=tex.Y or (metadata.dungeon and ticks>=metadata.reread) then
        metadata = readSheetRows(map,param,expected,metadata)
        if metadata then
            metadata.mapId,metadata.resource,metadata.width,metadata.height=c.mapId,resource,tex.X,tex.Y
        end
    end
    if not metadata then return waiting(t("等候地图坐标参数", "Waiting for map coordinates"), c) end
    local playerPosition = pawn:K2_GetActorLocation()
    local r = nativeRow(metadata, playerPosition, u, v, tex.X, tex.Y)
    if not r then
        if metadata.dungeon then metadata.reread=math.min(metadata.reread,ticks+3) end
        return waiting(t("等候识别当前地图楼层", "Waiting for the current map floor"), c)
    end
    -- Native sheet and our marker layer are both anchored to the center of
    -- _map_canvas. No dependence on cached Slate geometry, allocation of the
    -- enclosing RetainerBox, or whether this layout canvas is zero-sized.
    c.pinFrameSize = { X = aperture.X, Y = aperture.X }
    c.cx, c.cy = aperture.X / 2, aperture.X / 2
    c.radius = aperture.X / 2
    c.playerX, c.playerY = r.x + u * r.w, r.y + v * r.h
    c.pawnX, c.pawnY, c.playerZ = playerPosition.X, playerPosition.Y, playerPosition.Z
    c.pawn = pawn
    c.sheetKey, c.sheetBaseKey = r.key, metadata.base
    if metadata.base and metadata.base:lower():gsub("_wb$","")=="wm005_field_00" then
        if r.key:lower():gsub("_wb$","")=="wm005_field_00" then
            c.physicalSheetKey=r.key
        else
            c.physicalSheetKey=metadata.base
            local physical=c.fieldWorld
            if valid(physical) and physical.GetFName then
                local name=physical:GetFName():ToString():lower():match("^pl_(wm005_field_00_wb)$")
                if name then c.physicalSheetKey=name end
            end
        end
    end
    -- Native crops can change even without a new map widget.
    if not valid(materialClass) then materialClass=StaticFindObject("/Script/Engine.MaterialInstanceDynamic") end
    if valid(res) and valid(materialClass) and res:IsA(materialClass) then
        local ok,region=pcall(function() return readRegion(img.Brush.UVRegion) end)
        if not ok then region=nil end
        c.visibleRegion=region
        if region and (region.valid==true or region.valid==1) then
            local w,h=region.r-region.l,region.b-region.t
            if w>0 and h>0 and w<math.huge and h<math.huge then
                c.cropX,c.cropY=w,h
                sx,sy=sx/w,sy/h
            end
        end
    end
    c.sheetRow = r
    c.sheetRows = { r }
    c.minX, c.minY, c.maxX, c.maxY = r.x, r.y, r.x + r.w, r.y + r.h
    c.pxX, c.pxY = tex.X / r.w, tex.Y / r.h
    c.cosine, c.sine = math.cos(angle), math.sin(angle)
    c.zoomX, c.zoomY = sx, sy
    c.textureWidth, c.textureHeight = tex.X, tex.Y
    c.poseU, c.poseV, c.poseAngle = u, v, angle
    c.sheetAddress = map:GetAddress()
    c.paramAddress,c.scaleX,c.scaleY=metadata.asset,scale.X,scale.Y
    c.imageAddress,c.resourceAddress=img:GetAddress(),resource
    activeMotion = c
    return waiting(nil, c)
end

-- Fast path for an existing marker layer. Read the last *rendered* field pose,
-- not an independently interpolated pawn transform. Width, range, sheet row
-- and material discovery belong to refresh(); this function never repaints
-- the terrain, queries actors, allocates widgets or touches a retainer.
function M.updatePose(c)
    if not c or c ~= activeMotion or not valid(c.widget) or not c.widget:IsVisible() then return nil end
    local current = c.widget._map_image
    if not valid(current) or current:GetAddress() ~= c.sheetAddress then return nil end
    if fieldMapId()~=c.mapId then return nil end
    local img=current._map_image
    if not valid(img) or img:GetAddress()~=c.imageAddress then return nil end
    local res=img.Brush.ResourceObject
    if (valid(res) and res:GetAddress())~=c.resourceAddress then return nil end
    local param=current._mini_map_param
    if not valid(param) or param:GetAddress()~=c.paramAddress then return nil end
    local size,scale=img.Slot:GetSize(),current.RenderTransform.Scale
    if size.X~=c.textureWidth or size.Y~=c.textureHeight or scale.X~=c.scaleX or scale.Y~=c.scaleY then return nil end
    local seen=c.visibleRegion
    if seen then
        local rect=img.Brush.UVRegion
        if rect.bIsValid~=seen.valid or not near(rect.Min.X,seen.l) or not near(rect.Min.Y,seen.t)
            or not near(rect.Max.X,seen.r) or not near(rect.Max.Y,seen.b) then return nil end
    end
    local u,v,angle = nativePose(c.widget,c.textureWidth,c.textureHeight)
    if not u and valid(material) then u,v,angle = shaderPose(material) end
    if not u then return nil end
    if u == c.poseU and v == c.poseV and angle == c.poseAngle then return false end
    if angle ~= c.poseAngle then c.cosine,c.sine = math.cos(angle),math.sin(angle) end
    c.playerX = c.minX + u*(c.maxX-c.minX)
    c.playerY = c.minY + v*(c.maxY-c.minY)
    c.poseU, c.poseV, c.poseAngle = u,v,angle
    return true
end

function M.project(c, x, y, z, padding, record)
    if not c.radius then return end
    if record and record.sheetKey and (not c.sheetKey or record.sheetKey:lower() ~= c.sheetKey:lower()) then return end
    -- A cached atlas coordinate is specific to the sheet on which it was
    -- computed. Reproject physical placements from their own world position.
    if (x == nil or y == nil) and record and (record.u ~= nil or record.v ~= nil) then
        local u, v = record.u, record.v
        if type(u) ~= "number" or type(v) ~= "number" or not (u >= 0 and u <= 1 and v >= 0 and v <= 1) then return end
        x, y = c.minX + u * (c.maxX - c.minX), c.minY + v * (c.maxY - c.minY)
    end
    if type(x) ~= "number" or type(y) ~= "number" or x < c.minX or x > c.maxX or y < c.minY or y > c.maxY then return end
    local dx, dy = (x - c.playerX) * c.pxX, (y - c.playerY) * c.pxY
    local rx = (c.cosine * dx - c.sine * dy) * c.zoomX
    local ry = (c.sine * dx + c.cosine * dy) * c.zoomY
    local radius = c.radius - (padding or 0)
    if not (radius > 0 and rx * rx + ry * ry <= radius * radius) then return nil end
    return c.cx + rx, c.cy + ry
end

return M
