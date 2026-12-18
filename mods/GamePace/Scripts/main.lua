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

local frame, connected = 0, false
local nextReport = {}
local warning = false
local function report(name, err)
    if frame >= (nextReport[name] or 0) then
        print(("[GamePace] %s: %s\n"):format(name, tostring(err)))
        nextReport[name] = frame + 300
    end
end
local controls = require("pace_controls").new(report)
local values, active, refreshSchema, settingsChanged = {}, false, false, false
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

RegisterLoadMapPreHook(controls.travel)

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
        controls.configure(values, connected and active)
    end
    local failed = controls.tick(frame, values)
    if connected and hub.status then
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
print("[GamePace] 1.0.6 build 014 loaded.\n")
