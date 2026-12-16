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

local values, active = {}, false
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
    values, active = newValues, enabled
    configure(active)
    local changed = locale.apply(newValues.language, changedKeys, first)
    if changed then config.schema = config.makeSchema() end
    if changed or inherited then
        inherited = nil
        hub.register(config.schema)
    end
end)

local frame, online = 0, false
local nextReport = {}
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
        c.pending, c.retry, c.result = false, nil, result
    else
        c.retry = frame + 60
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

local function tick()
    frame = frame + 1
    if frame == 1 or frame % 4 == 0 then
        local ok, err = pcall(hub.tick)
        local connected = ok and hub.connected()
        if not ok then report("Mod Hub", err) end
        -- Wait for inherited values to be accepted before replacing the schema.
        if connected and not inherited and locale.poll() then
            config.schema = config.makeSchema()
            hub.register(config.schema)
        end
        if connected ~= online then
            online = connected
            configure(online and active)
        end
    end
    update(runControl)
    update(encounterControl)
    update(doorsControl, rulaRate)
    update(battleControl)
    local moving = update(movementControl, values)
    update(scoutControl, moving == true)
    return false
end

if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1, tick)
else
    LoopInGameThreadWithDelay(10, tick)
end
print("[GamePace] 1.0.3 build 011 loaded.\n")
