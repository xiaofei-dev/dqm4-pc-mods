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

function M.t(zh, en)
    if current == "zh-Hans" then return zh end
    if current == "en" then return en end
    return strings[current][en] or en
end

function M.withLanguage(schema)
    -- Keep Language on its own page in the stock Hub.
    local general = M.t("通用", "General")
    table.insert(schema.tabs, 1, general)
    for _, option in ipairs(schema.options) do
        if option.kind == "bool" then
            option.onText = M.t("开启", "On")
            option.offText = M.t("关闭", "Off")
        end
    end
    table.insert(schema.options, 1, {
        id="language", label=M.t("语言", "Language"), kind="list", tab=general,
        values=codes, names=names, default="en", global=true,
        help=M.t("点击箭头或按方向键左右切换语言。LB/RB 切换分页，A 开关选项，B 返回。", "Choose the language with the arrows or D-pad left/right. Use LB/RB to switch tabs, A to toggle and B to go back."),
    })
    return schema
end

return M
