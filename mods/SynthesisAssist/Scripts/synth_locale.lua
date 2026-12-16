-- Mod Hub persists the selected code separately for this mod.
local strings = require("synth_translations")
local traditional = require("synth_traditional")
local M = {}
local current = "en"
local shortcuts = {F5="F5",F6="F6"}
function M.setKeys(search,history)
    shortcuts.F6,shortcuts.F5=search,history
end
-- Replace both labels in one pass so swapping the two keys also works.
function M.keys(text)
    if shortcuts.F6=="F6" and shortcuts.F5=="F5" then return text end
    if not text:find("F[56]") then return text end
    return (text:gsub("F[56]%f[%D]",shortcuts))
end
local codes = {"en", "fr", "it", "de", "es", "zh-Hans", "zh-Hant", "ja", "ko"}
local names = {en="English", fr="Français", it="Italiano", de="Deutsch", es="Español",
    ["zh-Hans"]="简体中文", ["zh-Hant"]="繁體中文", ja="日本語", ko="한국어"}
local columns = {fr=1, it=2, de=3, es=4, ja=5, ko=6}

function M.current() return current end
function M.lastBatchLabel()
    return shortcuts.F5.."  "..M.t("上次批次","Last batch")
end
function M.reviewStock(after,loss)
    if after==nil then return end
    local tr=M.t
    return (loss and tr("剩 %d 份","%d left") or tr("共 %d 份","%d total")):format(after)
end
-- Native labels can be empty or undecodable when a culture table fails to
-- load. Keep raw names and identifiers intact for journal and roster checks.
function M.readableName(value)
    return type(value)=="string" and value~="" and utf8.len(value)~=nil
        and not value:find("[%z\1-\31\127]") and not value:find("\u{fffd}",1,true)
end
function M.monsterName(monster,species)
    local nickname=monster.nickname
    return nickname~=monster.kind and M.readableName(nickname) and nickname or species
end
function M.set(code)
    local selected = names[code] and code or "en"
    if selected == current then return false end
    current = selected
    return true
end
-- Before 3.2.9, game/game was the automatic default. Only different
-- halves unambiguously identify a manual override. A bare code is manual.
function M.decodeChoice(value)
    if value=="auto" or names[value] then return value end
    if type(value)~="string" then return end
    local game,chosen=value:match("^([^/]+)/([^/]+)$")
    if names[game] and names[chosen] then
        return game==chosen and "auto" or chosen,game
    end
end

local function hubValues(id)
    -- Match the Hub's own settings-root precedence. A second installation can
    -- shadow mh.store on package.path without owning the active settings.
    local base
    for _,root in ipairs({"ue4ss/Mods/ModHub/","Mods/ModHub/"}) do
        local file=io.open(root.."Scripts/main.lua","r")
        if file then file:close(); base=root; break end
    end
    if not base then
        local file=package.searchpath and package.searchpath("mh.store",package.path)
        base=file and file:gsub("\\","/"):match("^(.*[/])Scripts/mh/store%.lua$")
    end
    if not base then return end
    local store=require("mh.store")
    local data=store.loadFile(base.."settings/"..id..".lua") or store.loadFile(base..id..".settings.lua")
    if type(data)=="table" and type(data.values)=="table" then return data.values end
end

function M.savedChoice()
    -- Read the old token before Hub validation. The Hub remains the only writer.
    local values=hubValues("SynthesisAssist")
    if values then return M.decodeChoice(values.language) end
end

function M.isHubKey(key)
    local values=hubValues("ModHub")
    local name=values and values["menu.key"]
    return type(name)=="string" and Key[name]==key
end

-- Data tables and layout checks iterate these nine actual text languages.
-- Auto is a preference, never a tenth translation column.
function M.option(tab)
    local tr=M.t
    return {id="language", tab=tab, kind="list", global=true, label=tr("语言","Language"),
        help=tr("自动模式在游戏加载后跟随游戏文字语言。手动选择会保留到选回自动为止。合成中更改会在本批结束后生效。","Auto follows the game's text language after loading. A manual choice stays until you select Auto again. Changes during synthesis take effect after the batch."),
        values=codes, names=names, default="en"}
end
function M.hubOption(tab,seed)
    local option=M.option(tab)
    local tr=M.t
    local values,labels={"auto"},{auto=tr("自动（跟随游戏）","Auto (game)")}
    for _,code in ipairs(codes) do
        values[#values+1],labels[code]=code,names[code]
    end
    option.values,option.names,option.default=values,labels,seed or "auto"
    return option
end
local function translate(code,zh,en)
    if code == "zh-Hans" then return zh end
    if code == "zh-Hant" then return traditional[zh] or zh end
    if code == "en" then return en end
    local row = strings[en]
    return row and row[columns[code]] or en
end
function M.t(zh, en)
    return M.keys(translate(current,zh,en))
end
-- The Hub may remember a tab by its previous localized name across restarts.
function M.tabAliases()
    local aliases={}
    for _,pair in ipairs({{"设置","Settings"},{"批量合成","Batch synthesis"},{"抓怪指引","Scouting guide"}}) do
        local target=translate(current,pair[1],pair[2])
        for _,code in ipairs(codes) do aliases[translate(code,pair[1],pair[2])]=target end
    end
    return aliases
end
return M
