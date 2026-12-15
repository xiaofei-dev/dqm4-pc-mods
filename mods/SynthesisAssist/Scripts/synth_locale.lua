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
-- A scoped value lets the Hub retain a manual choice across restarts, and use
-- the new game's default when that choice no longer belongs to the current list.
function M.decodeChoice(value)
    if names[value] then return nil,value end
    if type(value)~="string" then return end
    local game,chosen=value:match("^([^/]+)/([^/]+)$")
    if names[game] and names[chosen] then return game,chosen end
end

function M.savedChoice()
    -- Restore the previous scope before registration, even if the game's
    -- language library isn't ready yet. The Hub remains the only writer.
    local file=package.searchpath("mh.store",package.path)
    local base=file and file:gsub("\\","/"):match("^(.*[/])Scripts/mh/store%.lua$")
    if not base then return end
    local store=require("mh.store")
    local data=store.loadFile(base.."settings/SynthesisAssist.lua") or store.loadFile(base.."SynthesisAssist.settings.lua")
    if type(data)=="table" and type(data.values)=="table" then return M.decodeChoice(data.values.language) end
end

function M.option(tab,game,initial)
    local tr=M.t
    local values,labels,default=codes,names,"en"
    if game then
        values,labels={},{}
        for i,code in ipairs(codes) do
            local token=game.."/"..code
            values[i],labels[token]=token,names[code]
        end
        default=game.."/"..(initial or game)
    end
    return {id="language", tab=tab, kind="list", global=true, label=tr("语言","Language"),
        help=tr("默认跟随游戏文字语言。手动选择会保留到下次切换游戏语言。正在合成时，批次结束后生效。","Follows the game's text language. Your choice lasts until you change the game language again. An active batch finishes in its current language."),
        values=values, names=labels, default=default}
end
function M.t(zh, en)
    if current == "zh-Hans" then return M.keys(zh) end
    if current == "zh-Hant" then return M.keys(traditional[zh] or zh) end
    if current == "en" then return M.keys(en) end
    local row = strings[en]
    return M.keys(row and row[columns[current]] or en)
end
return M
