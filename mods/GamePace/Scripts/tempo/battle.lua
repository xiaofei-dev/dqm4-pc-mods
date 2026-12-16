local M = {}
local rewards = require("battle_rewards")

local hudClass = "/Game/2D/UI/Battle/Command/W_BattleTop.W_BattleTop_C"
local speedTable = "/Game/DataTable/Parameter/Config/DT_ConfigBattleSpeed.DT_ConfigBattleSpeed"
local rates
local listening, enabled, hud, newHud, recheckHud, encounter, field
local session, owned, nextPoll, lastMessage
local hudWasShown, nextVisibilityPoll = false, 0
local visibilityInterval = 0.25

local function report(text)
    if text ~= lastMessage then
        print("[GamePace] " .. text .. "\n")
        lastMessage = text
    end
end

-- Expired HUD wrappers may throw even when probing IsValid.
local function check(obj) return obj:IsValid() end
local function valid(obj)
    if not obj then return false end
    local ok, live = pcall(check, obj)
    return ok and live
end

local function near(a, b)
    return math.abs(a - b) < 0.0001
end

local function restore()
    local effect = owned
    owned = nil
    if effect and valid(effect.settings) and near(effect.settings.DemoPlayTimeDilation, effect.written) then
        effect.settings.DemoPlayTimeDilation = effect.previous
    end
end

local function finish()
    session, nextPoll = nil, nil
    -- The outgoing world can expire before the result panel. Neither clock
    -- should prevent the other from being released on a pause or load.
    local ok, err = pcall(restore)
    rewards.stop()
    if not ok then report("battle clock restore failed: " .. tostring(err)) end
end

function M.reset()
    -- Release the outgoing world's clock before its wrappers become invalid.
    hud, newHud, recheckHud, encounter, field = nil, nil, nil, nil, nil
    hudWasShown, nextVisibilityPoll = false, 0
    finish()
    rewards.reset()
end

local function readRates()
    -- Cache only a completed read. A transient failure ends this session,
    -- but the next battle must be able to try the loaded table again.
    if rates then return end
    -- The two rows were measured on Steam build 26482399. The native loader has
    -- copied them by battle entry. Never initiate disk I/O to retrieve them.
    local data = StaticFindObject(speedTable)
    local normal, fast = 1.2, 2.0
    if valid(data) then
        local values = {}
        data:ForEachRow(function(_, row) values[#values + 1] = row.speed end)
        if #values ~= 2 or type(values[1]) ~= "number" or type(values[2]) ~= "number" then
            return report("unexpected native battle speed table")
        end
        normal, fast = math.min(values[1], values[2]), math.max(values[1], values[2])
        if not (normal > 0 and fast < math.huge and fast - normal > 0.02) then
            return report("unexpected native battle speed range")
        end
    end
    rates = {normal = normal, fast = fast}
end

local function worldSettings(source)
    if not valid(source) then return nil end
    local world = source:GetWorld()
    if not valid(world) then return nil end
    local level = world.PersistentLevel
    if not valid(level) then return nil end
    local settings = level.WorldSettings
    if valid(settings) then return settings, world end
end

local function fieldManager(source)
    if not valid(source) then return nil end
    local world = source:GetWorld()
    if not valid(world) then return nil end
    local cachedWorld = valid(field) and field:GetWorld() or nil
    if not valid(cachedWorld) or cachedWorld:GetAddress() ~= world:GetAddress() then
        -- One class lookup at an observed encounter if the field has changed.
        -- Nothing enumerates objects or checks the field while the user walks.
        field = FindFirstOf("LevelField")
    end
    if not valid(field) then return nil end
    local fieldWorld = field:GetWorld()
    if not valid(fieldWorld) or fieldWorld:GetAddress() ~= world:GetAddress() then return nil end
    local data = field._level_field_data
    if valid(data) and valid(data.level_field_state_manager) then return data.level_field_state_manager end
end

local function visible(widget)
    return valid(widget) and widget:IsInViewport() and widget:IsVisible()
end

-- Called from the identified field-encounter sequence. The actor supplies the
-- world even when the game reuses its HUD or delays adding it to the viewport.
function M.arm(actor)
    if enabled and actor then encounter = actor end
end

local function begin(source, now, fromEncounter, reusedHud)
    finish()
    session = {source = source, deadline = now + (fromEncounter and 20 or 2),
        manager = fromEncounter and fieldManager(source) or nil}
    report(reusedHud and "battle entry observed (reused HUD)" or "battle entry observed")
end

-- The native Fast setting is a selection signal, not a clock we own.
-- Leave unusual rates and another mod's secondary clock alone.
local function apply(settings, desired, multiplier, stage)
    local secondary = settings.DemoPlayTimeDilation
    if owned and not near(secondary, owned.written) then owned = nil end
    if not owned and not near(secondary, 1) then return false end
    if near(desired, 1) then
        restore()
    elseif not near(secondary, desired) then
        local previous = owned and owned.previous or secondary
        settings.DemoPlayTimeDilation = desired
        owned = {settings = settings, previous = previous, written = desired}
        report(("%s applied: %gx (native %g, secondary %g)"):format(stage, multiplier, settings.TimeDilation, desired))
    end
    return true
end

local function presentation(now, multiplier, kind, widget)
    -- This deadline is only a window for noticing a delayed screen. During
    -- every gap both clocks are released, even if the next screen never opens.
    session.showing = kind ~= nil
    if not kind then
        restore()
        rewards.stop()
        if now >= session.waitUntil then return finish() end
        nextPoll = now + 0.1
        return
    end
    if session.stage ~= kind then report("battle presentation: " .. kind) end
    session.stage = kind
    session.reachedWheel = kind == "roulette" or kind == "prize"
    session.waitUntil = now + (session.reachedWheel and 2 or 15)
    local settings = session.settings
    local native = settings.TimeDilation
    if multiplier <= 1 or not (near(native, 1) or math.abs(native - rates.normal) <= 0.01001
        or math.abs(native - rates.fast) <= 0.01001) then
        restore()
        return rewards.stop()
    end
    if apply(settings, multiplier / native, multiplier, kind) then
        rewards.animate(kind, widget, multiplier)
    else
        rewards.stop()
    end
end

local function sample(multiplier, now)
    if newHud then
        local candidate = newHud
        newHud = nil
        -- RF_ClassDefaultObject | RF_ArchetypeObject.
        if valid(candidate) and not candidate:HasAnyFlags(0x30)
            and (not visible(hud) or visible(candidate)) then
            if session and candidate ~= hud then session.usingHud = false end
            hud = candidate
            if not session and not encounter and (not recheckHud or visible(hud)) then
                begin(candidate, now, false)
            end
        end
        recheckHud = nil
    end
    if encounter then
        begin(encounter, now, true)
        encounter = nil
    end
    -- Tavern rematches show the same widget again without constructing a HUD
    -- or playing a field encounter. Observe that widget's visibility edge.
    if not session then
        if not hud or now < nextVisibilityPoll then return end
        nextVisibilityPoll = now + visibilityInterval
        if not valid(hud) then hud, hudWasShown = nil, false; return end
        local shown = hud:IsInViewport() and hud:IsVisible()
        local reopened = shown and not hudWasShown
        hudWasShown = shown
        if not reopened then return end
        begin(hud, now, false, true)
    end
    if nextPoll and now < nextPoll then return end
    nextPoll = now + 0.05

    local shown = visible(hud)
    if session.waitUntil and shown and not hudWasShown then
        begin(hud, now, false, true)
    end
    -- Some battles put the stock clock back to Normal just before hiding
    -- the command HUD. This grace period never grants speed without a screen.
    if session.normalSince and now - session.normalSince > 0.6 then session.fast = false end
    hudWasShown = shown
    local inFieldBattle = false
    if not session.waitUntil and valid(session.manager) then
        local state = session.manager._level_field_state
        if valid(state) then
            local address = state:GetAddress()
            if address ~= session.stateAddress then
                session.stateAddress = address
                session.stateName = state:GetClass():GetFName():ToString()
            end
            inFieldBattle = session.stateName == "LevelFieldState_Battle"
        end
    end
    local leftBattle = session.sawFieldBattle and not inFieldBattle
    if inFieldBattle then session.sawFieldBattle = true end
    if not session.waitUntil and (leftBattle or (not shown and not inFieldBattle)) then
        if not leftBattle and not session.shown and now < session.deadline then return end
        if not session.fast then return finish() end
        session.waitUntil = now + 15
    end
    session.shown = shown
    if not session.waitUntil and (not session.settings or (shown and not session.usingHud)) then
        local settings, world = worldSettings(shown and hud or session.source)
        if settings then
            if owned and (not valid(owned.settings) or settings:GetAddress() ~= owned.settings:GetAddress()) then
                restore()
            end
            session.settings, session.world, session.usingHud = settings, world, shown
        elseif shown then
            -- Do not keep writing to the previous world while a new HUD loads.
            restore()
            session.settings, session.world = nil, nil
        end
    end
    if not valid(session.settings) then
        if session.settings or now >= session.deadline then finish() end
        return
    end

    -- All entry paths (including a newly constructed HUD and a field
    -- encounter) must stay local. A session may connect after its first tick.
    if not valid(session.world) or valid(session.world.NetDriver) then return finish() end
    readRates()
    if not rates then return finish() end
    local settings = session.settings
    local native = settings.TimeDilation
    -- Retail truncates the selected native rate to two decimal places before
    -- writing TimeDilation. Leave that field alone so Normal and Fast stay
    -- distinguishable, even when the requested wheel multiplier is 1x.
    local fast = math.abs(native - rates.fast) <= 0.01001
    if session.fast or session.waitUntil then
        if session.waitUntil and not session.showing and now >= session.waitUntil then return finish() end
        local kind, widget = rewards.current(session.world, now, session.reachedWheel)
        if kind or session.waitUntil then
            return presentation(now, multiplier, kind, widget)
        end
    end
    if not fast then
        if math.abs(native - rates.normal) <= 0.01001 then session.normalSince = session.normalSince or now end
        restore()
        return
    end
    session.normalSince = nil
    if not session.armed then
        session.armed = true
        rewards.arm()
    end
    session.fast = apply(settings, rates.normal * multiplier / native, multiplier, "battle Fast")
end

function M.tick(multiplier)
    if multiplier == nil then
        enabled, encounter, recheckHud = false, nil, nil
        hudWasShown, nextVisibilityPoll = false, 0
        return finish()
    end
    if not enabled then
        enabled = true
        if not listening then
            listening = true
            local ok, err = pcall(NotifyOnNewObject, hudClass, function(widget) newHud = widget end)
            if not ok then report("battle widget notification unavailable: " .. tostring(err)) end
            rewards.listen()
        else
            -- The user can re-enable the feature in a world with a pooled HUD.
            newHud, recheckHud = newHud or hud, true
        end
    end
    local now = os.clock()
    if not encounter and not newHud and not session and (not hud or now < nextVisibilityPoll) then return end
    local ok, err = pcall(sample, multiplier, now)
    if not ok then
        encounter, newHud = nil, nil
        pcall(finish)
        report("battle speed unavailable: " .. tostring(err))
    end
end

return M
