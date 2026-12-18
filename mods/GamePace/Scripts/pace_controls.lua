-- Per-client effect state. Only main receives Hub payloads and schedules callbacks.
local M = {}

local run = require("runspeed")
local encounter = require("tempo.encounter")
local doors = require("tempo.doors")
local battle = require("tempo.battle")
local movement = require("scout_movement")
local scout = require("scout_speed")

local function control(name, driver, off)
    return {name=name, tick=driver.tick, off=off, value=off}
end

function M.new(report)
    encounter.onStart(battle.arm)
    local controls = {}
    local runControl = control("run", run, 1)
    local encounterControl = control("encounter", encounter, nil)
    local doorsControl = control("doors", doors, nil)
    local battleControl = control("battle", battle, nil)
    local movementControl = control("scout movement", movement, false)
    local scoutControl = control("scout speed", scout, 1)
    local all = {runControl, encounterControl, doorsControl, battleControl, movementControl, scoutControl}
    local rulaRate
    local function set(c, value)
        if c.value ~= value then
            c.value, c.pending, c.retry = value, true, nil
        end
    end
    function controls.configure(values, on)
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

    local function update(c, frame, argument)
        -- Pending restores still run when the desired value is already off.
        if c.value == c.off and not c.pending then return end
        if c.retry and frame < c.retry then return c.result end
        local ok, result = pcall(c.tick, c.value, argument)
        if ok then
            c.pending, c.retry, c.result, c.failed = false, nil, result, nil
        else
            c.retry, c.failed, c.pending = frame + 60, true, true
            -- Keep the scout speed guard active while movement recovers.
            if c == movementControl then pcall(movement.reset) end
            c.result = c == movementControl and c.value == true
            report(c.name, result)
        end
        return c.result
    end

    local function reset(name, driver)
        local ok, err = pcall(driver.reset)
        if not ok then report(name .. " reset", err) end
    end

    function controls.travel()
        for _, c in ipairs(all) do c.retry = nil end
        -- One expired world object must not block the other restorations.
        reset("run", run)
        reset("battle", battle)
        reset("transition", doors)
        reset("scout movement", movement)
        reset("scout speed", scout)
        movementControl.result = nil
    end

    function controls.tick(frame, values)
        update(runControl, frame)
        update(encounterControl, frame)
        update(doorsControl, frame, rulaRate)
        update(battleControl, frame)
        local moving = update(movementControl, frame, values)
        update(scoutControl, frame, moving == true)
        for _, c in ipairs(all) do
            if c.failed then return true end
        end
        return false
    end

    return controls
end

return M
