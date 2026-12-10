local sources = require("field_sources")
local M = {}
local noBone
local retryAfter = 0

local function valid(obj) return obj ~= nil and obj:IsValid() end
local function finite(n) return type(n) == "number" and math.abs(n) < math.huge end

-- UE returns a negative distance if a component has no usable collision.
-- Some unsupported shapes return zero for every query. Check a point well
-- outside the bounds before accepting zero as evidence of containment.
local function distance(brush, x, y, z)
    if os.time() < retryAfter or not valid(brush) then return end
    local ok, d = pcall(function()
        noBone = noBone or FName("None")
        return brush:GetClosestPointOnCollision({X=x, Y=y, Z=z}, {}, noBone)
    end)
    if not ok then retryAfter=os.time()+10
    elseif finite(d) and d >= 0 then return d end
end

local function inside(roof, x, y, z)
    if z < roof.bottom or z > roof.top then return false end
    local d = distance(roof.brush, x, y, z)
    if d ~= nil then return d <= 1 end
end

local function measure(volume, scene, p, player, radius)
    if not valid(volume) or volume:IsActorBeingDestroyed() then return end
    local level = volume:GetLevel()
    if not valid(level) or not (level.bIsVisible or scene.visible[level:GetAddress()]) then return end
    local brush = volume.BrushComponent
    local c, e = {}, {}
    volume:GetActorBounds(false, c, e, false)
    if not (finite(c.X) and finite(c.Y) and finite(c.Z) and finite(e.X) and finite(e.Y) and finite(e.Z))
            or e.X <= 0 or e.Y <= 0 or e.Z <= 0 then return end
    if math.abs(p.X-c.X)>e.X+radius or math.abs(p.Y-c.Y)>e.Y+radius then return end
    local roof = {x=c.X, y=c.Y, w=e.X, h=e.Y, bottom=c.Z-e.Z, top=c.Z+e.Z, brush=brush}
    local overlapOK, overlap = pcall(function() return player:IsOverlappingActor(volume) end)
    roof.nativeOverlap = overlapOK and type(overlap)=="boolean"
    local outside = distance(brush,c.X,c.Y,roof.top+100)
    roof.hasBrush = outside~=nil and outside>1
    if not roof.hasBrush and not (roof.nativeOverlap and overlap) then return end
    roof.playerXY = math.abs(p.X-c.X)<=e.X and math.abs(p.Y-c.Y)<=e.Y
    roof.playerInside = roof.nativeOverlap and overlap or
        (roof.playerXY and roof.hasBrush and inside(roof,p.X,p.Y,p.Z)) or false
    return roof
end

-- On this shared field sheet, a tunnel and the terrace over it can have
-- identical XY. Match the game's actual under-roof brush instead of an AABB
-- alone: passages may bend or run diagonally inside those bounds.
local function makeSnapshot(scene, player, radius)
    local pos = player:K2_GetActorLocation()
    local p = {X=pos.X, Y=pos.Y, Z=pos.Z}
    if not (finite(p.X) and finite(p.Y) and finite(p.Z)) then return end
    local roofs = {}
    for _, volume in ipairs(sources.actors(scene.world, "UnderRoofVolume", scene.scope)) do
        local ok, roof = pcall(measure, volume, scene, p, player, radius)
        if ok and roof then roofs[#roofs+1] = roof end
    end
    if #roofs == 0 then return end
    local covered=false
    for _,r in ipairs(roofs) do if r.playerInside then covered=true;break end end
    local function classify(x, y, z)
        if not (finite(x) and finite(y) and finite(z)) then return end
        local same, different
        for _, r in ipairs(roofs) do
            local targetXY=math.abs(x-r.x)<=r.w and math.abs(y-r.y)<=r.h
            if r.nativeOverlap and r.playerInside and z>r.top+75 then
                different=true
            end
            if r.hasBrush and valid(r.brush) and targetXY then
                local targetInside=inside(r,x,y,z)
                if targetInside and covered and math.abs(z-p.Z) <= 150 then
                    same = true
                elseif targetInside and r.nativeOverlap and not covered and p.Z>r.top+75 then
                    different=true
                elseif r.playerInside and targetInside == false and z-p.Z >= 200 and inside(r,x,y,p.Z) then
                    different=true
                elseif targetInside and not r.playerInside and r.playerXY and p.Z-z >= 200 and inside(r,p.X,p.Y,z) then
                    different=true
                end
            end
        end
        if same then return true end
        if different then return false end
    end
    return function(x,y,z)
        local ok,result=pcall(classify,x,y,z)
        if ok then return result end
    end, covered and "under-roof" or "outside-roof"
end

function M.snapshot(scene, player, radius)
    local sheet=scene and scene.scope and scene.scope.sheet
    if not sheet or sheet:lower():gsub("_wb$","")~="wm005_field_00" then return end
    local ok, result, layer = pcall(function()
        if valid(player) then return makeSnapshot(scene, player,radius or math.huge) end
    end)
    if ok then return result,layer end
    retryAfter=os.time()+10
end

-- Optional fallback on shared forest and dungeon sheets. A rise on a
-- hillside is inconclusive. Two distinct navigable surfaces in the same
-- narrow XY column provide positive evidence of a stacked path.
local nav, navProbeWorld, navProbeSheet, navCache, navUntil, navCount
local navRetry=0

function M.stackedPaths(scene, px, py, pz, radius)
    if not (finite(px) and finite(py) and finite(pz) and finite(radius)) then return end
    local world=scene.scope.physical or scene.world
    if not valid(world) then return end
    local now=os.time()
    if now<navRetry then return end
    local worldId=world:GetAddress()
    if navProbeWorld~=worldId or navProbeSheet~=scene.scope.sheet or now>=navUntil or navCount>=160 then
        navProbeSheet=scene.scope.sheet
        navProbeWorld,navCache,navUntil,navCount=worldId,{},now+5,0
    end
    local budget=12
    local function surface(x,y,z)
        local key=string.format("%.0f/%.0f/%.0f",x,y,z)
        local cached=navCache[key]
        if cached~=nil then return cached or nil end
        if budget<=0 or now<navRetry then return end
        budget=budget-1
        local ok, hit=pcall(function()
            if not valid(nav) then nav=StaticFindObject("/Script/NavigationSystem.Default__NavigationSystemV1") end
            if not valid(nav) then error("NavigationSystemV1 unavailable") end
            local out={}
            if nav:K2_ProjectPointToNavigation(world,{X=x,Y=y,Z=z},out,nil,nil,{X=45,Y=45,Z=140})
                    and finite(out.X) and finite(out.Y) and finite(out.Z)
                    and math.abs(out.X-x)<=45 and math.abs(out.Y-y)<=45 and math.abs(out.Z-z)<=140 then
                return out.Z
            end
        end)
        if not ok then navRetry=now+10; return end
        navCache[key],navCount=hit or false,navCount+1
        return hit
    end
    return function(x,y,z)
        if not finite(z) or math.abs(z-pz)<=280 or (x-px)^2+(y-py)^2>radius^2 then return end
        local function stacked(atX,atY)
            local a=surface(atX,atY,pz)
            if a then
                local b=surface(atX,atY,z)
                return b and math.abs(a-b)>200
            end
        end
        return stacked(x,y) or stacked(px,py)
    end
end

return M
