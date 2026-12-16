-- Mod Hub persists the chosen language independently for this mod.
local strings = require("ui_strings")
local M = {}
local current = "en"
local codes = {"en", "fr", "it", "de", "es", "zh-Hans", "zh-Hant", "ja", "ko"}
local names = {
    en="English", fr="Français", it="Italiano", de="Deutsch", es="Español",
    ["zh-Hans"]="简体中文", ["zh-Hant"]="繁體中文", ja="日本語", ko="한국어",
}

function M.current()
    return current
end

function M.set(code)
    if not names[code] then code = "en" end
    if code == current then return false end
    current = code
    return true
end

local follow = require("language_follow").new("GamePace", M, codes, names)
M.apply, M.poll, M.token, M.help = follow.apply, follow.poll, follow.token, follow.help

function M.t(zh, en)
    if current == "zh-Hans" then return zh end
    if current == "en" then return en end
    return strings[current][en] or en
end

-- Hub stores the visible tab text. Supply the same logical tab under
-- every translated name so changing language does not jump to General.
local aliases = {}
function M.tab(zh, en)
    local label = M.t(zh, en)
    aliases[zh], aliases[en] = label, label
    for _, catalog in pairs(strings) do
        if catalog[en] then aliases[catalog[en]] = label end
    end
    return label
end

function M.withLanguage(schema)
    -- Keep Language on its own page in the stock Hub.
    local general = M.tab("通用", "General")
    schema.tabAliases, aliases = aliases, {}
    table.insert(schema.tabs, 1, general)
    for _, option in ipairs(schema.options) do
        if option.kind == "bool" then
            option.onText = M.t("开启", "On")
            option.offText = M.t("关闭", "Off")
        end
    end
    local values, labels, default = follow.choices()
    table.insert(schema.options, 1, {
        id="language", label=M.t("语言", "Language"), kind="list", tab=general,
        values=values, names=labels, default=default, global=true,
        help=M.help(),
    })
    return schema
end

return M
