-- UMG markers on a native map canvas. Each renderer owns its layer and pool.
-- All widget operations run on the game thread.
local classes = {}
local icons = require("map_icons")
local NEW_MARKERS_PER_DRAW = 6
local MINIMAP_ICON_SCALE = 1.2
-- The 16 x 12 outer chest brush reaches 10 units from the icon centre.
local ICON_RADIUS = 10
-- Give confirmed rewards a clear silhouette without scaling the artwork
-- anchor. Dense clusters of live pickups need less space on the area map.
local function emphasis(name,area)
    if name=="mini-medal" then return 1.18 end
    if name=="pending-medal" or name=="medal-encounter" then return 1 end
    if name=="chest" or name=="crate" or name=="gather" then return 1 end
    if area then return 0.76 end
    return 0.91
end

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function construct(name, tree)
    local ok, live = pcall(valid, classes[name])
    if not ok or not live then
        classes[name] = StaticFindObject('/Script/UMG.' .. name)
        if not valid(classes[name]) then error('Missing UMG class ' .. name) end
    end
    local object = StaticConstructObject(classes[name], tree)
    if not valid(object) then error('Could not construct UMG ' .. name) end
    return object
end

local HIT_TEST_INVISIBLE, COLLAPSED = 3, 1
local ORIGIN, CENTER = { X = 0, Y = 0 }, { X = 0.5, Y = 0.5 }
local FILL = { Minimum = ORIGIN, Maximum = { X = 1, Y = 1 } }
local CENTER_ANCHORS = { Minimum = CENTER, Maximum = CENTER }
local ZERO_MARGIN = { Left = 0, Top = 0, Right = 0, Bottom = 0 }
local DARK = { R = 0.055, G = 0.04, B = 0.024, A = 1 }
local GOLD = { R = 1, G = 0.69, B = 0.13, A = 1 }
local WOOD = { R = 0.72, G = 0.41, B = 0.19, A = 1 }
local MINT = { R = 0.18, G = 0.96, B = 0.72, A = 1 }
local WHITE = { R = 1, G = 0.98, B = 0.84, A = 1 }

local function detach(layer)
    if valid(layer) then
        layer:SetVisibility(COLLAPSED)
        layer:RemoveFromParent()
    end
end

local function reset(state)
    -- An expired UMG wrapper can throw while checking validity or detaching.
    -- Release every reference first so a failed cleanup cannot poison retries.
    local layer = state.layer
    state.owner, state.layer, state.slot, state.z = nil, nil, nil, nil
    state.frameX, state.frameY, state.mirrored = nil, nil, nil
    state.pools = {}
    state.byId, state.spares, state.tracked = {}, {}, {}
    state.epoch = 0
    if layer then pcall(detach, layer) end
end

local function layoutLayer(state, size, source, width, height)
    if source then
        local slot, render = source.Slot,source.RenderTransform
        local anchor, align = slot:GetAnchors().Minimum,slot:GetAlignment()
        local offset, pivot = slot:GetOffsets(),source.RenderTransformPivot
        local scale, pan = render.Scale,render.Translation
        local values = { anchor.X,anchor.Y,align.X,align.Y,offset.Left,offset.Top,
            width,height,pivot.X,pivot.Y,scale.X,scale.Y,pan.X,pan.Y }
        local changed = not state.mirrored
        if not changed then
            for i,v in ipairs(values) do
                if v~=state.mirrored[i] then changed=true; break end
            end
        end
        if changed then
            local a = { X=anchor.X, Y=anchor.Y }
            state.slot:SetAnchors({ Minimum=a, Maximum=a })
            state.slot:SetAlignment({ X=align.X, Y=align.Y })
            state.slot:SetPosition({ X=offset.Left, Y=offset.Top })
            state.slot:SetSize({ X=width, Y=height })
            state.layer:SetRenderTransformPivot({ X=pivot.X, Y=pivot.Y })
            state.layer:SetRenderScale({ X=scale.X, Y=scale.Y })
            state.layer:SetRenderTranslation({ X=pan.X, Y=pan.Y })
            state.mirrored = values
        end
        return
    end
    if state.mirrored then
        state.layer:SetRenderTransformPivot(CENTER)
        state.layer:SetRenderScale({ X=1, Y=1 })
        state.layer:SetRenderTranslation(ORIGIN)
        state.mirrored, state.frameX = nil,nil
    end
    if size then
        if size.X == state.frameX and size.Y == state.frameY then return end
        state.slot:SetAnchors(CENTER_ANCHORS)
        state.slot:SetAlignment(CENTER)
        state.slot:SetPosition(ORIGIN)
        state.slot:SetSize(size)
        state.frameX, state.frameY = size.X, size.Y
    elseif state.frameX ~= false then
        state.slot:SetAnchors(FILL)
        state.slot:SetAlignment(ORIGIN)
        state.slot:SetOffsets(ZERO_MARGIN)
        state.frameX, state.frameY = false, false
    end
end

local function ensureLayer(state, canvas, tree, z, size, source, width, height)
    local address = canvas:GetAddress()
    if state.owner == address and valid(state.layer) and valid(state.slot) then
        local parent = state.layer:GetParent()
        if valid(parent) and parent:GetAddress() == address then
            layoutLayer(state, size, source, width, height)
            if z ~= state.z then
                state.slot:SetZOrder(z)
                state.z = z
            end
            return
        end
    end
    reset(state)
    local layer = construct('CanvasPanel', tree)
    state.layer = layer
    layer:SetVisibility(HIT_TEST_INVISIBLE)
    local slot = canvas:AddChildToCanvas(layer)
    if not valid(slot) then error('Could not attach map marker layer') end
    slot:SetZOrder(z)
    state.owner, state.slot, state.z = address, slot, z
    layoutLayer(state, size, source, width, height)
end

-- Use solid UMG brushes so these icons also work with the game's non-Latin fonts.
local function rectangle(canvas, tree, x, y, width, height, color, angle)
    local fill = construct('Border', tree)
    fill:SetBrushColor(color)
    fill:SetVisibility(HIT_TEST_INVISIBLE)
    local slot = canvas:AddChildToCanvas(fill)
    slot:SetPosition({ X = x, Y = y })
    slot:SetSize({ X = width, Y = height })
    if angle then fill:SetRenderTransformAngle(angle) end
end

local function addMarker(layer, tree, name, world)
    local icon = construct('CanvasPanel', tree)
    icon:SetVisibility(HIT_TEST_INVISIBLE)
    local texture = icons.texture(name, world)
    if texture then
        local face = construct('Image', tree)
        face:SetBrushFromTexture(texture, false)
        face:SetVisibility(HIT_TEST_INVISIBLE)
        local faceSlot = icon:AddChildToCanvas(face)
        faceSlot:SetSize({ X = 18, Y = 18 })
        faceSlot:SetPosition({ X = 0, Y = -1 })
    elseif name == 'medal-encounter' then
        rectangle(icon,tree,1,0,16,16,DARK)
        rectangle(icon,tree,2,1,14,14,{R=.86,G=.05,B=.02,A=1})
        rectangle(icon,tree,7.5,3,3,6.5,WHITE)
        rectangle(icon,tree,7.5,11,3,2,WHITE)
    elseif name == 'pending-medal' then
        -- A blue question mark, deliberately distinct from the gold star.
        local blue={R=.045,G=.39,B=.9,A=1}
        rectangle(icon,tree,1,0,16,16,DARK)
        rectangle(icon,tree,2,1,14,14,blue)
        rectangle(icon,tree,6,3,6,2,WHITE)
        rectangle(icon,tree,10,5,2,3,WHITE)
        rectangle(icon,tree,8,7,2,3,WHITE)
        rectangle(icon,tree,8,11,2,2,WHITE)
    elseif name == 'mini-medal' then
        rectangle(icon, tree, 2, 1, 14, 14, DARK, 45)
        rectangle(icon, tree, 4, 3, 10, 10, GOLD, 45)
        rectangle(icon, tree, 7, 6, 4, 4, WHITE, 45)
    elseif name == 'crate' then
        -- Keep the wooden cross-braces even if texture loading fails on travel.
        rectangle(icon, tree, 2, 1, 14, 14, DARK)
        rectangle(icon, tree, 3.5, 2.5, 11, 11, WOOD)
        rectangle(icon, tree, 5, 4, 8, 8, DARK)
        rectangle(icon, tree, 2.5, 7, 13, 2, WHITE, 45)
        rectangle(icon, tree, 2.5, 7, 13, 2, WHITE, -45)
    elseif name == 'chest' then
        rectangle(icon, tree, 1, 2, 16, 12, DARK)
        rectangle(icon, tree, 2.5, 3.5, 13, 3.5, GOLD)
        rectangle(icon, tree, 2.5, 8.5, 13, 4, GOLD)
        rectangle(icon, tree, 8, 6.5, 2, 3.5, WHITE)
    else
        rectangle(icon, tree, 3.5, 2.5, 11, 11, DARK, 45)
        rectangle(icon, tree, 5, 4, 8, 8, MINT, 45)
        rectangle(icon, tree, 8, 6, 2, 3, WHITE)
    end
    local slot = layer:AddChildToCanvas(icon)
    if name == 'mini-medal' then slot:SetZOrder(3)
    elseif name=='pending-medal' or name=='medal-encounter' then slot:SetZOrder(2)
    elseif name=='chest' or name=='crate' then slot:SetZOrder(1) end
    slot:SetAlignment(CENTER)
    slot:SetSize({ X = 18, Y = 16 })
    return { icon = icon, slot = slot, shown = true }
end

local function position(marker, x, y, moving)
    if marker.x == x and marker.y == y then return end
    if moving then
        if not marker.baseX then
            marker.slot:SetPosition({ X=x, Y=y })
            marker.baseX, marker.baseY = x,y
        else
            -- Slate can move an existing icon without re-laying out the canvas.
            marker.icon:SetRenderTranslation({ X=x-marker.baseX, Y=y-marker.baseY })
        end
    else
        marker.slot:SetPosition({ X=x, Y=y })
    end
    marker.x, marker.y = x,y
end

local function move(marker, x, y, scale, angle, moving, anchorWidth, anchorHeight)
    if not marker.shown then
        marker.icon:SetVisibility(HIT_TEST_INVISIBLE)
        marker.shown = true
    end
    if marker.scale ~= scale then
        marker.icon:SetRenderScale({ X = scale, Y = scale })
        marker.scale = scale
    end
    if marker.angle ~= angle then
        marker.icon:SetRenderTransformAngle(angle)
        marker.angle = angle
    end
    if anchorWidth then
        -- A zoom can resize both native slots between Lua updates. Canvas
        -- anchors follow Slate's current size, including during that frame.
        local u,v = x / anchorWidth, y / anchorHeight
        if marker.u ~= u or marker.v ~= v then
            local anchor = { X=u, Y=v }
            marker.slot:SetAnchors({ Minimum=anchor, Maximum=anchor })
            marker.u, marker.v = u,v
        end
        position(marker,0,0,false)
    else
        if marker.u then
            marker.slot:SetAnchors({ Minimum=ORIGIN, Maximum=ORIGIN })
            marker.u, marker.v = nil,nil
        end
        position(marker,x,y,moving)
    end
end

-- Keep a nearby pot visible beside the native player arrow. Shift only the
-- minimap glyph, on its original bearing, never the saved/map coordinates.
local function miniPosition(c,r,padding,project)
    local x,y=project(c,r.x,r.y,r.z,padding,r)
    if x and y and c.cx and c.cy and (r.sprite=="pot" or r.sprite=="barrel") then
        local dx,dy=x-c.cx,y-c.cy
        local clearance=math.min(c.radius-padding,c.radius*0.10+padding)
        local d2=dx*dx+dy*dy
        if clearance>0 and d2<clearance*clearance then
            if d2<0.0001 then return c.cx,c.cy-clearance end
            local scale=clearance/math.sqrt(d2)
            return c.cx+dx*scale,c.cy+dy*scale
        end
    end
    return x,y
end

local function drawMini(state,c,records,project,tree)
    local baseScale=MINIMAP_ICON_SCALE*(c.pinScale or 1)*math.max(1,math.min(2,c.radius/180))
    state.epoch=state.epoch+1
    local n,created,chests,wood,gather,medals=0,0,0,0,0,0
    for _,r in ipairs(records) do
        local name=icons.name(r)
        local scale=baseScale*emphasis(name,false)
        local padding=ICON_RADIUS*scale
        local x,y=miniPosition(c,r,padding,project)
        if x and y then
            local id=r.placementId or r.id or r
            local m=state.byId[id]
            if m and m.name~=name then
                m.icon:SetVisibility(COLLAPSED)
                m.shown=false
                table.insert(state.spares[m.name],m)
                state.byId[id],m=nil,nil
            end
            if not m then
                local spare=state.spares[name]
                if not spare then spare={}; state.spares[name]=spare end
                m=table.remove(spare)
                if not m and created<NEW_MARKERS_PER_DRAW then
                    m=addMarker(state.layer,tree,name,c.world)
                    created=created+1
                end
                if m then m.name=name; state.byId[id]=m end
            end
            if m and m.epoch~=state.epoch then
                m.epoch,m.record,m.padding=state.epoch,r,padding
                n=n+1; state.tracked[n]=m
                move(m,x,y,scale,c.pinAngle or 0,true)
                if name=="mini-medal" then medals=medals+1 end
                if r.kind=="chest" then
                    chests=chests+1
                    if r.wood or r.sprite=="crate" then wood=wood+1 end
                else gather=gather+1 end
            end
        end
    end
    for i=#state.tracked,n+1,-1 do state.tracked[i]=nil end
    for id,m in pairs(state.byId) do
        if m.epoch~=state.epoch then
            m.icon:SetVisibility(COLLAPSED)
            m.shown,m.record=false,nil
            table.insert(state.spares[m.name],m)
            state.byId[id]=nil
        end
    end
    return chests,gather,wood,medals
end

local function reposition(state,c,project)
    if #state.tracked==0 or not valid(state.layer) then return end
    for _,m in ipairs(state.tracked) do
        local r=m.record
        local x,y=miniPosition(c,r,m.padding,project)
        if x and y then
            if not m.shown then
                m.icon:SetVisibility(HIT_TEST_INVISIBLE)
                m.shown = true
            end
            position(m,x,y,true)
        elseif m.shown then
            -- Keep the slot until the next scan. A quick turn may bring the
            -- marker back into range before the slower draw pass runs.
            m.icon:SetVisibility(COLLAPSED)
            m.shown = false
        end
    end
end

local function draw(state, context, records, project)
    if not context or not valid(context.pinCanvas) then
        if state.layer then reset(state) end
        return 0, 0
    end
    local tree = context.tree
    if not valid(tree) then tree = context.pinCanvas:GetOuter() end
    if not valid(tree) then
        reset(state)
        return 0, 0
    end
    ensureLayer(state, context.pinCanvas, tree, context.pinZOrder or 1, context.pinFrameSize,
        context.mirrorImage, context.anchorWidth, context.anchorHeight)
    if context.radius then return drawMini(state,context,records,project,tree) end

    local used = {}
    local created, countChest, countGather, countWood, countMedal = 0, 0, 0, 0, 0
    local size = context.iconSize or 1
    local iconScale = (context.pinScale or 1) * size
    for _, record in ipairs(records) do
        if (record.kind == "chest" or record.kind == "gather") and (not state.only or state.only == record.kind or record.medal or record.pendingMedal or record.medalEncounter) then
            local name = icons.name(record)
            local weight = emphasis(name,true)
            local padding = ICON_RADIUS * size * weight
            local x, y = project(context, record.x, record.y, record.z, padding, record)
            if x and y then
                local pool = state.pools[name]
                if not pool then pool = {}; state.pools[name] = pool end
                local index = (used[name] or 0) + 1
                if not pool[index] and created < NEW_MARKERS_PER_DRAW then
                    pool[index] = addMarker(state.layer, tree, name, context.world)
                    created = created + 1
                end
                if pool[index] then
                    used[name] = index
                    if record.kind == "gather" then countGather = countGather + 1
                    else countChest = countChest + 1 end
                    if name == "crate" then countWood = countWood + 1 end
                    if name=="mini-medal" then countMedal = countMedal + 1 end
                    move(pool[index], x, y, iconScale*weight, context.pinAngle or 0, false,
                        context.anchorWidth, context.anchorHeight)
                end
            end
        end
    end
    for kind, pool in pairs(state.pools) do
        for i = (used[kind] or 0) + 1, #pool do
            local marker = pool[i]
            if marker.shown then
                marker.icon:SetVisibility(COLLAPSED)
                marker.shown = false
            end
        end
    end
    return countChest, countGather, countWood, countMedal
end

local function new(kind)
    local state = { only = kind }
    reset(state)
    return {
        draw = function(context, records, project) return draw(state, context, records, project) end,
        reposition = function(context, project) reposition(state,context,project) end,
        reset = function() reset(state) end,
    }
end

local minimap = new()
minimap.new = new
return minimap
