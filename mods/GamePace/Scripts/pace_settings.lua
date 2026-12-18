local locale = require("ui_locale")
local t = locale.t
local M = {}

-- 1.2 already has client.online(), but accepts only a single dependency.
-- Probe the model once, keeping the old run switch on older installations.
local probed, multi = pcall(function()
    local schema = require("mh.model").check({protocol=1, id="GamePace", options={
        {id="run", kind="bool"}, {id="zoom", kind="bool", disabledBy={{by="run",is=false}}},
    }})
    return schema.options[2].disabledWhen ~= nil
end)

local function zoomGate()
    if not probed or not multi then return "runEnabled" end
    return {
        {by="runEnabled", is=false, text=t("请先开启跑步速度调节。", "Turn on running speed controls first.")},
        {by="movement.runSpeed", is=1, text=t("跑步倍率高于 1× 时才能加速鲁拉。", "Set running speed above 1× to speed up Zoom.")},
    }
end

local function slider(id, label, tab, maximum, step, default, gate, help)
    return {
        id = id, label = label, tab = tab, kind = "range",
        min = 1, max = maximum, step = step, default = default, fmt = {"mult"},
        disabledBy = gate, disabledIf = false, disabledText = t("请先开启本页的速度调节。", "Turn on speed controls for this tab first."), help = help,
    }
end

function M.makeSchema()
    local runTab, battleTab, scoutTab = locale.tab("跑步", "Running"), locale.tab("转场战斗", "Tempo"), locale.tab("野外驯服", "Scouting")
    return locale.withLanguage({
        protocol = 1, id = "GamePace", name = "Game Pace", version = "1.0.6", noPresets = true,
        description = t("调节跑步、转场、战斗快档和野外驯服，可在投肉后继续移动。", "Adjust running, transitions, fast battle speed, and field scouting. Keep moving after throwing meat."),
        tabs = {runTab, battleTab, scoutTab},
        options = {
            { id = "runEnabled", label = t("启用跑步速度调节", "Adjust running speed"), tab = runTab, kind = "bool", default = true,
              help = t("关闭后，冲刺和鲁拉传送恢复原速。", "Turn off to restore the original dash and Zoom speeds.") },
            slider("movement.runSpeed", t("跑步速度", "Running speed"), runTab, 3, 0.1, 1.5, "runEnabled", t("调节野外冲刺速度。步行和普通跑步速度保持不变。", "Changes your dash speed in the field. Walking and ordinary running stay at their original speeds.")),
            { id = "rulaEnabled", label = t("加速鲁拉传送", "Speed up Zoom"), tab = runTab, kind = "bool", default = true,
              disabledBy = zoomGate(), disabledIf = false, disabledText = t("请先开启跑步速度调节。", "Turn on running speed controls first."),
              help = t("单人使用鲁拉时，起飞和落地演出跟随上方的跑步倍率。场景加载时间取决于游戏。", "In solo play, Zoom takeoff and landing use your running multiplier. Loading time depends on the game.") },
            { id = "tempoEnabled", label = t("启用转场与战斗调速", "Adjust tempo"), tab = battleTab, kind = "bool", default = true,
              help = t("控制遇敌开场、进出房屋和战斗快档。鲁拉传送在跑步页调节。", "Controls battle intros, doors and fast battles. Adjust Zoom on the Running tab.") },
            slider("encounter", t("遇敌开场", "Battle intro"), battleTab, 3, 0.1, 2, "tempoEnabled", t("调节碰到怪物后转入战斗的开场演出。", "Changes the intro speed when you encounter a monster.")),
            slider("doors", t("进出房屋", "Door transitions"), battleTab, 3, 0.1, 2, "tempoEnabled", t("调节普通门口的进出动作和淡入淡出。场景读取仍需等待。", "Speeds up entering and leaving ordinary doors, including fades. Loading still takes time.")),
            slider("battle", t("战斗快档", "Fast battle speed"), battleTab, 4, 0.1, 2, "tempoEnabled", t("单人战斗快档按普通速度的倍数加速，持续到结算结束。在线大师摇奖仅在 Mod Hub 未暂停本模组时加速。", "Fast mode uses this multiple of normal speed through solo battle results. The Online Master wheel speeds up only while Mod Hub allows the mod to run.")),
            { id = "scoutEnabled", label = t("启用驯服演出调速", "Adjust scouting speed"), tab = scoutTab, kind = "bool", default = true,
              help = t("调节投肉和判定演出的速度。投肉后能否移动由下方开关单独控制。", "Controls the throw and result animations. Movement after a hit has its own switch.") },
            slider("speed", t("驯服演出速度", "Scouting animation speed"), scoutTab, 4, 0.5, 2, "scoutEnabled", t("调节投肉和结果出现前的闪光判定演出。1× 为游戏原速。", "Changes the meat throw and the flashes before the result. 1× is the original speed.")),
            { id = "moveWhileScouting", label = t("投肉后允许移动", "Move after throwing meat"), tab = scoutTab, kind = "bool", default = true,
              help = t("肉命中后可用 WASD 或左摇杆移动，冲刺沿用跑步倍率。上一块肉判定结束后，再按一次即可投下一块。", "After a hit, use WASD or the left stick to move. Dashing uses your running multiplier. Press throw again once the result is decided.") },
        },
    })
end
M.schema = M.makeSchema()

local oldGroups = {
    PlayerRunSpeed = { toggle = "runEnabled", values = {"movement.runSpeed"} },
    AdventureTempo = { toggle = "tempoEnabled", values = {"encounter", "doors", "battle"} },
    FieldScoutSpeed = { toggle = "scoutEnabled", values = {"speed"} },
}

-- Only Mod Hub writes settings. Seed its first registration from the legacy
-- files, then register the ordinary defaults once the Hub has stored the values.
function M.inheritedSchema(hubDir)
    if not hubDir then return end
    -- Only the optional import of pre-Game Pace settings needs Hub internals.
    local ok,store = pcall(require,"mh.store")
    if not ok or type(store)~="table" or type(store.loadFile)~="function" or type(store.readFile)~="function" then return end
    local function settings(id)
        return store.loadFile(hubDir .. "settings/" .. id .. ".lua")
            or store.loadFile(hubDir .. id .. ".settings.lua")
    end
    if store.readFile(hubDir .. "settings/GamePace.lua") or store.readFile(hubDir .. "GamePace.settings.lua") then return end
    local overrides = {}
    for id, group in pairs(oldGroups) do
        local old = settings(id)
        if type(old) == "table" then
            if type(old.active) == "boolean" then overrides[group.toggle] = old.active end
            if type(old.values) == "table" then
                for _, key in ipairs(group.values) do overrides[key] = old.values[key] end
            end
        end
    end
    local schema, changed = {}, false
    for key, value in pairs(M.schema) do schema[key] = value end
    schema.options = {}
    for i, def in ipairs(M.schema.options) do
        local value = overrides[def.id]
        local allowed = def.kind == "bool" and type(value) == "boolean"
            or def.kind == "range" and type(value) == "number" and value >= def.min and value <= def.max
        local seed = def
        if allowed and value ~= def.default then
            seed = {}
            for key, v in pairs(def) do seed[key] = v end
            if def.kind == "range" then
                value = def.min + math.floor((value - def.min) / def.step + 0.5) * def.step
                value = tonumber(string.format("%.6f", value))
            end
            seed.default, changed = value, true
        end
        schema.options[i] = seed
    end
    if changed then return schema end
end

return M
