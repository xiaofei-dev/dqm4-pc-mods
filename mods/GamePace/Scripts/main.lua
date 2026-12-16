for _, folder in ipairs({
    "ue4ss/Mods/GamePace/Scripts/", "Mods/GamePace/Scripts/",
    "ue4ss/Mods/ModHub/Scripts/", "Mods/ModHub/Scripts/",
}) do
    package.path = folder .. "?.lua;" .. package.path
end

local hasHub, hub = pcall(require, "modhub.client")
if not hasHub or type(hub) ~= "table" or type(hub.register) ~= "function" or type(hub.onApply) ~= "function"
    or type(hub.tick) ~= "function" or type(hub.connected) ~= "function" then
    print("[GamePace] Mod Hub is required.\n")
    return
end

local locale = require("ui_locale")
local config = require("pace_settings")
local hubDir = require("language_follow").hubRoot()
local inherited = config.inheritedSchema(hubDir)
hub.register(inherited or config.schema)

local run = require("runspeed")
local encounter = require("tempo.encounter")
local doors = require("tempo.doors")
local battle = require("tempo.battle")
local movement = require("scout_movement")
local scout = require("scout_speed")
encounter.onStart(battle.arm)

local function control(name, fn, off)
    return {name=name, tick=fn, off=off, value=off}
end
local runControl = control("run", run.tick, 1)
local encounterControl = control("encounter", encounter.tick, nil)
local doorsControl = control("doors", doors.tick, nil)
local battleControl = control("battle", battle.tick, nil)
local movementControl = control("scout movement", movement.tick, false)
local scoutControl = control("scout speed", scout.tick, 1)

local values, active, refreshSchema, settingsChanged = {}, false, false, false
local rulaRate
local function set(c, value)
    if c.value ~= value then
        c.value, c.pending, c.retry = value, true, nil
    end
end
local function configure(on)
    set(runControl, on and values.runEnabled and values["movement.runSpeed"] or 1)
    local tempo = on and values.tempoEnabled
    set(encounterControl, tempo and values.encounter or nil)
    rulaRate = values.rulaEnabled and runControl.value > 1 and runControl.value or nil
    -- Keep the shared transition listener ticking if only Rula is enabled.
    set(doorsControl, tempo and values.doors ~= 1 and values.doors or (rulaRate and 1))
    set(battleControl, tempo and values.battle or nil)
    set(movementControl, on and values.moveWhileScouting == true)
    set(scoutControl, on and values.scoutEnabled and values.speed or 1)
end
hub.onApply(function(newValues, enabled, changedKeys, first)
    -- Stage the response until both Hub calls have completed. Publishing a
    -- language change can fail after onApply has already received settings.
    values, active, settingsChanged = newValues, enabled, true
    local changed = locale.apply(newValues.language, changedKeys, first)
    if changed then config.schema = config.makeSchema() end
    if changed or inherited then
        inherited = nil
        hub.register(config.schema)
        refreshSchema = true
    end
end)

local frame, connected = 0, false
local nextReport = {}
local warning = false
local function report(name, err)
    if frame >= (nextReport[name] or 0) then
        print(("[GamePace] %s: %s\n"):format(name, tostring(err)))
        nextReport[name] = frame + 300
    end
end
local function update(c, argument)
    if c.value == c.off and not c.pending then return end
    if c.retry and frame < c.retry then return c.result end
    local ok, result = pcall(c.tick, c.value, argument)
    if ok then
        c.pending, c.retry, c.result, c.failed = false, nil, result, nil
    else
        c.retry, c.failed, c.pending = frame + 60, true, true
        -- Drop temporary gait and speed overrides before the retry delay.
        if c == movementControl then pcall(movement.reset) end
        c.result = c == movementControl and c.value == true
        report(c.name, result)
    end
    return c.result
end

RegisterLoadMapPreHook(function()
    -- A transient failure in the previous world must not delay the new one.
    runControl.retry, movementControl.retry, scoutControl.retry = nil, nil, nil
    encounterControl.retry, doorsControl.retry, battleControl.retry = nil, nil, nil
    local ok, err = pcall(run.reset)
    if not ok then report("run reset", err) end
    ok, err = pcall(battle.reset)
    if not ok then report("battle reset", err) end
    ok, err = pcall(doors.reset)
    if not ok then report("transition reset", err) end
    ok, err = pcall(movement.reset)
    if not ok then report("scout movement reset", err) end
    ok, err = pcall(scout.reset)
    if not ok then report("scout speed reset", err) end
    movementControl.result = nil
end)

local function syncHub()
    hub.tick()
    if hub.connected() and not inherited and frame % 4 == 0 and locale.poll() then
        config.schema = config.makeSchema()
        hub.register(config.schema)
        refreshSchema = true
    end
    -- Publish the new revision before the Hub's next online check. Otherwise
    -- its pause response still refers to the previous schema and gets dropped.
    if refreshSchema then
        refreshSchema = false
        hub.tick()
    end
    return hub.connected()
end

local function tick()
    frame = frame + 1
    -- Receive a guard transition before applying any game-side effect this frame.
    local ok, ready = pcall(syncHub)
    if not ok then
        report("Mod Hub", ready)
        ready = false
    end
    if ready ~= connected or settingsChanged then
        connected, settingsChanged = ready, false
        configure(connected and active)
    end
    update(runControl)
    update(encounterControl)
    update(doorsControl, rulaRate)
    update(battleControl)
    local moving = update(movementControl, values)
    update(scoutControl, moving == true)
    if connected and hub.status then
        local failed = runControl.failed or encounterControl.failed or doorsControl.failed
            or battleControl.failed or movementControl.failed or scoutControl.failed
        local message = failed and locale.t("调速异常，正在重试。请查看 UE4SS.log。",
            "Speed adjustment failed. Retrying. See UE4SS.log.") or false
        if message ~= warning then
            hub.status(message or "", message and "warn" or "info")
            warning = message
        end
    end
    return false
end

if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1, tick)
else
    LoopInGameThreadWithDelay(10, tick)
end
print("[GamePace] 1.0.5 build 013 loaded.\n")
