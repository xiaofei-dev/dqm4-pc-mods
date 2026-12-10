local M = {}
local package = "/Script/Blossom."
local doorTypes = {
    FieldLevelChangeShortPlay_DoorOutLevel = true,
    FieldLevelChangeShortPlay_InsideMapInLevel = true,
    FieldLevelChangeShortPlay_InsideMapOutLevel = true,
}
local rulaTypes = {
    FieldLevelChangeShortPlay_RulaOutLevel = true,
    FieldLevelChangeShortPlay_RulaInLevel = true,
}
local mapStates = { LevelFieldState_MapIn = true, LevelFieldState_MapJump = true }
local field, fade = {class = "LevelField"}, {class = "UIFadeActor"}
local enabled, watching, pending, active = false, false, nil, nil
local lastError

local function valid(object)
    return object and object:IsValid()
end

local function className(object)
    return object:GetClass():GetFName():ToString()
end

local function remember(slot, object)
    -- UE4SS passes a constructed UObject. Keep its path instead of retaining a
    -- native wrapper from an unloaded level. Never iterate the world's actors.
    local path = object:GetFullName():match("^%S+ (.+)$")
    if path and not path:find("Default__", 1, true) then
        slot.path = path
    end
end

local function resolve(slot)
    local found = slot.path and StaticFindObject(slot.path)
    if valid(found) then return found end
    -- A field already open when this mod is enabled may predate our listener.
    -- Bootstrap only when a supported transition needs this class.
    if not slot.checked then
        slot.checked = true
        found = FindFirstOf(slot.class)
        if valid(found) then
            remember(slot, found)
            return found
        end
    end
end

local function watch()
    NotifyOnNewObject(package .. field.class, function(object)
        if enabled then remember(field, object) end
    end)
    NotifyOnNewObject(package .. fade.class, function(object)
        if enabled then remember(fade, object) end
    end)
    -- The native transition factory constructs a new object for each stage.
    NotifyOnNewObject(package .. "FieldLevelChangeShortPlayBase", function(object)
        if enabled then
            local kind = className(object)
            if doorTypes[kind] or rulaTypes[kind] then
                pending = {address = object:GetAddress(), kind = kind}
            end
        end
    end)
    watching = true
end

local function releaseClock(clock)
    local actor = clock.actor
    if valid(actor) and actor:GetAddress() == clock.address
        and math.abs(actor.CustomTimeDilation - clock.written) < 0.0001 then
        actor.CustomTimeDilation = clock.base
    end
end

local function restore()
    local session = active
    active = nil
    if not session then return end
    -- A destroyed effect must not prevent restoring the player and fade.
    for _, clock in pairs(session.clocks) do pcall(releaseClock, clock) end
end

local function ownedState(changer, manager, address)
    local play = valid(changer) and changer._field_level_change_short_play
    local state = valid(manager) and manager._level_field_state
    return valid(play) and play:GetAddress() == address
        and valid(state) and mapStates[className(state)]
end

local function scale(actor, multiplier)
    if not valid(actor) then return end
    local base = actor.CustomTimeDilation
    if type(base) ~= "number" or base <= 0 or base >= math.huge then return end
    actor.CustomTimeDilation = base * multiplier
    return {
        actor = actor, address = actor:GetAddress(), base = base, written = actor.CustomTimeDilation,
    }
end

local function sameWorld(world, actor)
    local other = valid(actor) and actor:GetWorld()
    return valid(world) and valid(other) and world:GetAddress() == other:GetAddress()
end

local function syncRulaEffect(session)
    -- The native Rula short play may create its own effect after takeoff begins.
    local effect = session.play._rula_effect
    local address = valid(effect) and effect:GetAddress()
    local clock = session.clocks.effect
    if clock and clock.address == address then return end
    if clock then releaseClock(clock); session.clocks.effect = nil end
    if address and sameWorld(session.world, effect) then
        session.clocks.effect = scale(effect, session.rate)
    end
end

local function begin(event, multiplier)
    local actor = resolve(field)
    local data = valid(actor) and actor._level_field_data
    if not valid(data) then return end
    local changer, manager = data.field_level_changer, data.level_field_state_manager
    if not ownedState(changer, manager, event.address) then return end

    local world = actor:GetWorld()
    local rula = rulaTypes[event.kind]
    if rula and (not valid(world) or valid(world.NetDriver)) then return true end
    local session = {address = event.address, kind = event.kind, changer = changer, manager = manager,
        world = world, play = rula and changer._field_level_change_short_play,
        clocks = {}, rate = multiplier, deadline = os.clock() + (rula and 12 or 4)}
    active = session
    -- The LevelField actor passes its own scaled delta into the native field
    -- state machine. The character owns its scripted move/animation component
    -- clocks. Both are released as soon as the map-change state exits.
    session.clocks.field = scale(actor, multiplier)
    session.clocks.player = scale(data.player, multiplier)
    local fadeActor = resolve(fade)
    if sameWorld(world, fadeActor) then
        session.clocks.fade = scale(fadeActor, multiplier)
    end
    if session.play then syncRulaEffect(session) end
    print(("[GamePace] transition %s: %gx\n"):format(event.kind, multiplier))
    return true
end

local function rateFor(kind, door, rula)
    if rulaTypes[kind] then return rula end
    return door
end

local function updateActive(multiplier)
    if not multiplier or multiplier == 1 or os.clock() >= active.deadline
        or not ownedState(active.changer, active.manager, active.address)
        or (active.play and (not valid(active.world) or valid(active.world.NetDriver))) then
        return restore()
    end
    if active.rate ~= multiplier then
        for _, clock in pairs(active.clocks) do
            local actor = clock.actor
            if valid(actor) and actor:GetAddress() == clock.address
                and math.abs(actor.CustomTimeDilation - clock.written) < 0.0001 then
                actor.CustomTimeDilation = clock.base * multiplier
                clock.written = actor.CustomTimeDilation
            end
        end
        active.rate = multiplier
    end
    if active.play then syncRulaEffect(active) end
end

local function update(doorRate, rulaRate)
    if (not doorRate or doorRate == 1) and (not rulaRate or rulaRate == 1) then
        enabled = false
        pending = nil
        if active then restore() end
        return
    end
    if not enabled then
        enabled = true
        field.path, field.checked, fade.path, fade.checked = nil, false, nil, false
    end
    if not watching then watch() end
    if active then updateActive(rateFor(active.kind, doorRate, rulaRate)) end
    if pending then
        local event = pending
        local multiplier = rateFor(event.kind, doorRate, rulaRate)
        if not multiplier or multiplier == 1 then pending = nil; return end
        -- The factory assigns the newly constructed object and transitions
        -- state after the construction callback returns.
        event.deadline = event.deadline or os.clock() + (rulaTypes[event.kind] and 2.5 or 0.6)
        if os.clock() > event.deadline or (not active and begin(event, multiplier)) then pending = nil end
    end
end

function M.reset()
    pending = nil
    field.path, field.checked, fade.path, fade.checked = nil, false, nil, false
    restore()
end

function M.tick(doorRate, rulaRate)
    local ok, err = pcall(update, doorRate, rulaRate)
    if not ok then
        pending = nil
        pcall(restore)
        if lastError ~= tostring(err) then
            lastError = tostring(err)
            print("[GamePace] transition unavailable: " .. lastError .. "\n")
        end
    end
end

return M
