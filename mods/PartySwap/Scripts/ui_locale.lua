-- Keep the selected language and the game language separate while in F4.
local strings = require("ui_strings")
local M = {}
local codes = {"en", "fr", "it", "de", "es", "zh-Hans", "zh-Hant", "ja", "ko"}
local names = {
    en="English", fr="Français", it="Italiano", de="Deutsch", es="Español",
    ["zh-Hans"]="简体中文", ["zh-Hant"]="繁體中文", ja="日本語", ko="한국어",
}
local current = 1
function M.current() return codes[current] end
function M.set(code)
    local selected = 1
    for i,v in ipairs(codes) do if code==v then selected=i;break end end
    if selected==current then return false end
    current=selected
    return true
end
function M.t(key,...)
    local row=strings[key]
    local text=row[current] or row[1]
    if select("#",...)==0 then return text end
    return text:format(...)
end
function M.follow(saved)
    local follow=require("language_follow").new("PartySwap",M,codes,names,saved)
    M.apply,M.poll,M.token,M.help=follow.apply,follow.poll,follow.token,follow.help
    M.choices=follow.choices
end
function M.withLanguage(schema)
    local general=M.t("general")
    table.insert(schema.tabs,1,general)
    -- Mod Hub saves the translated tab title. Resolve it again on each
    -- redraw, including the first Auto schema before the game loads.
    schema.tabAliases={DLC="DLC"}
    for _,key in ipairs({"general","features","controls"}) do
        local title=M.t(key)
        for _,alias in ipairs(strings[key]) do schema.tabAliases[alias]=title end
    end
    for _,opt in ipairs(schema.options) do
        if opt.kind=="bool" then
            opt.onText=opt.onText or M.t("on")
            opt.offText=opt.offText or M.t("off")
        end
    end
    local values,labels,default=M.choices()
    table.insert(schema.options,1,{
        id="language", label=M.t("language"), kind="list", tab=general,
        values=values, names=labels, default=default, global=true, help=M.help(),
    })
    return schema
end
return M
