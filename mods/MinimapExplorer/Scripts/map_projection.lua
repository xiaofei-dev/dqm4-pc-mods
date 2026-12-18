-- Coordinate math only. Each view owns its sheet records and frame clock.
-- Never reuse a player's pose, a verified rectangle or a UV across views.
local M = {}

local function sameSheet(a, b)
    return a == b or a:lower() == b:lower()
end

local function sameRectangle(a, b)
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function validUV(u, v)
    return type(u) == "number" and type(v) == "number" and u >= 0 and u <= 1 and v >= 0 and v <= 1
end

local function distanceError(r, u, v, pos)
    local dx, dy = r.x + u * r.w - pos.X, r.y + v * r.h - pos.Y
    return dx * dx + dy * dy
end

function M.minimapRow(rows, pos, u, v, width, height, ticks)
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
        for index = 1, 2 do
            local group = index == 1 and rows.matched or rows.variants
            for _, r in ipairs(group) do
                local err=distanceError(r,u,v,pos)
                if not bestError or err < bestError then
                    ambiguous = best and bestError-err < 1 and
                        not sameRectangle(r, best)
                    best,bestError=r,err
                elseif err-bestError < 1 and not sameRectangle(r, best) then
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
            if found and not sameRectangle(found, r) then
                return nil
            end
            found = r
        end
    end
    rows.verified = found
    return found
end

function M.minimap(c, x, y, z, padding, record)
    if not c.radius then return end
    if record and record.sheetKey and (not c.sheetKey or not sameSheet(record.sheetKey, c.sheetKey)) then return end
    -- A cached atlas coordinate is specific to the sheet on which it was
    -- computed. Reproject physical placements from their own world position.
    if (x == nil or y == nil) and record and (record.u ~= nil or record.v ~= nil) then
        local u, v = record.u, record.v
        if not validUV(u, v) then return end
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

local function rectangle(rows, exactKey)
    if #rows == 0 then return nil end
    local first = rows[1]
    local identical = true
    for _, r in ipairs(rows) do
        if exactKey and sameSheet(r.key, exactKey) then return r end
        if not sameRectangle(first, r) then identical = false end
    end
    if identical and not exactKey then return first end
end

-- Area-map records can belong to a browsed floor away from the player.
-- Their explicit atlas UV takes precedence over any world coordinates.
function M.area(c, x, y, z, padding, record)
    local u, v
    local key = record and record.sheetKey
    if key and c.sheetKey and not sameSheet(key, c.sheetKey) then return end
    if record and (record.u ~= nil or record.v ~= nil) then
        u, v = record.u, record.v
    else
        local row = rectangle(c.sheetRows, key or c.sheetKey)
        if not row or type(x) ~= "number" or type(y) ~= "number" then return end
        u, v = (x - row.x) / row.w, (y - row.y) / row.h
    end
    if not validUV(u, v) then return end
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
