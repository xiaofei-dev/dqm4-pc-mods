-- Change the field player's dash gait. Walking and ordinary movement have
-- separate properties on this component; its native code chooses the gait.
local UEHelpers = require("UEHelpers")
local M = {}

local classPath = "/Script/Blossom.FieldPlayerMovementComponent"
local movementClass
local active
local lastMultiplier
local frames, travelFrames = 0, 0

local function valid(o)
    return o ~= nil and o:IsValid()
end

local function localMovement()
    local viewport = UEHelpers.GetGameViewportClient()
    if not valid(viewport) then return nil end
    local gameplay = UEHelpers.GetGameplayStatics()
    if not valid(gameplay) then return nil end
    local pawn = gameplay:GetPlayerPawn(viewport, 0)
    if not valid(pawn) then return nil end
    if not valid(movementClass) then movementClass = StaticFindObject(classPath) end
    if not valid(movementClass) then return nil end
    local movement = pawn:GetComponentByClass(movementClass)
    if valid(movement) then return movement end
end

-- On possession changes the previous pawn can survive. Resolve it afresh
-- instead of dereferencing a Lua wrapper kept across travel or garbage collection.
local function restorePrevious(component)
    if valid(component) and component:GetAddress() == active.address
        and component:GetFullName() == active.name then
        if component._dash_speed == active.written then component._dash_speed = active.base end
        return true
    end
end

local function release()
    for _, component in ipairs(FindAllOf("FieldPlayerMovementComponent") or {}) do
        local ok, found = pcall(restorePrevious, component)
        if ok and found then break end
    end
    active = nil
end

function M.reset()
    -- Drop the cached class before unloading. The ownership record holds
    -- only numbers and a name, so a surviving pawn can still be restored.
    movementClass, lastMultiplier = nil, nil
    frames, travelFrames = 0, 16
end

function M.tick(multiplier)
    if multiplier == 1 and not active then
        lastMultiplier = 1
        return
    end
    frames = frames + 1
    -- Check immediately after travel, then every other frame for a short
    -- window in case the old pawn is still possessed or the new one is late.
    local interval = travelFrames > 0 and 2 or 12
    if travelFrames > 0 then travelFrames = travelFrames - 1 end
    if multiplier ~= 1 and multiplier == lastMultiplier and frames < interval then return end
    frames = 0
    lastMultiplier = multiplier

    local component = localMovement()
    local address = component and component:GetAddress()
    local name = component and component:GetFullName()
    if active and (active.address ~= address or active.name ~= name) then release() end
    if not component then return end

    local value = component._dash_speed
    if multiplier == 1 then
        if active and value == active.written then component._dash_speed = active.base end
        active = nil
        return
    end
    if type(value) ~= "number" or not (value > 0 and value < math.huge) then return end

    -- A game-side speed change becomes the new baseline. Reading the float
    -- back after each write avoids treating float rounding as a game-side change.
    if not active then active = { address = address, name = name } end
    if value ~= active.written then active.base = value end
    if active.multiplier == multiplier and value == active.written then return end
    component._dash_speed = active.base * multiplier
    active.written = component._dash_speed
    if active.multiplier ~= multiplier then
        print(string.format("[GamePace] field run speed x%.1f: %.2f -> %.2f\n",
            multiplier, active.base, active.written))
    end
    active.multiplier = multiplier
end

return M
