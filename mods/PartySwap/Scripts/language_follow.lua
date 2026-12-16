-- The Hub stores one independent preference per mod. Never write the
-- detected game language into a user's selection, including at startup.
local gameLanguage = require("game_language")
local M = {}
local auto = {
    en="Auto (game)", fr="Auto (jeu)", it="Auto (gioco)", de="Auto (Spiel)", es="Auto (juego)",
    ["zh-Hans"]="自动（跟随游戏）", ["zh-Hant"]="自動（跟隨遊戲）", ja="自動（ゲーム）", ko="자동 (게임)",
}
local help = {
    en="Auto follows the game's text language after loading. A manual choice stays until you select Auto again. Left/right to choose, LB/RB for tabs.",
    ["zh-Hans"]="自动模式在游戏加载后跟随游戏文字语言。手动选择会一直保留，选回自动才恢复同步。左右切换语言，LB/RB 切换分页。",
    ["zh-Hant"]="自動模式會在遊戲載入後跟隨遊戲文字語言。手動選擇會一直保留，選回自動才恢復同步。左右切換語言，LB/RB 切換分頁。",
    ja="自動ではロード後にゲームの表示言語に合わせます。手動の設定は自動に戻すまで維持されます。左右で言語、LB/RB でタブを切り替えます。",
    ko="자동은 로딩 후 게임의 텍스트 언어를 따릅니다. 직접 고른 언어는 자동으로 되돌릴 때까지 유지됩니다. 좌우로 언어를, LB/RB로 탭을 바꿉니다.",
    de="Auto folgt nach dem Laden der Textsprache des Spiels. Eine manuelle Wahl gilt, bis du wieder Auto wählst. Links/rechts für die Sprache, LB/RB für Tabs.",
    fr="Auto suit la langue du jeu après le chargement. Le choix manuel reste actif jusqu’au retour à Auto. Gauche/droite pour la langue, LB/RB pour les onglets.",
    it="Auto segue la lingua del gioco dopo il caricamento. La scelta manuale resta attiva finché non torni ad Auto. Sinistra/destra per la lingua, LB/RB per le schede.",
    es="Auto sigue el idioma del juego tras la carga. La selección manual se mantiene hasta volver a Auto. Izquierda/derecha para el idioma y LB/RB para las pestañas.",
}

-- Match the Hub's settings root, even when another install is on the
-- Lua module search path or UE4SS resolves modules via a custom searcher.
function M.hubRoot()
    for _, root in ipairs({"ue4ss/Mods/ModHub/", "Mods/ModHub/"}) do
        local file = io.open(root.."Scripts/main.lua", "r")
        if file then file:close(); return root end
    end
    if package.searchpath then
        local path = package.searchpath("mh.store", package.path) or package.searchpath("modhub.client", package.path)
        return path and path:gsub("\\", "/"):match("^(.*[/])Scripts/[^/]+/[^/]+%.lua$")
    end
end

local function readSaved(id)
    local root = M.hubRoot()
    if not root then return end
    local store = require("mh.store")
    local data = store.loadFile(root.."settings/"..id..".lua") or store.loadFile(root..id..".settings.lua")
    if type(data)=="table" and type(data.values)=="table" then return data.values.language end
end

function M.new(id, locale, codes, names, saved)
    if saved==nil then
        local ok, value = pcall(readSaved, id)
        if ok then saved = value end
    end
    local mode = names[saved] and saved or "auto"
    local seed, startup
    -- Older versions stored game/choice. Equal halves were also the
    -- automatic default. Only unequal halves prove a manual override.
    if type(saved)=="string" then
        local game, choice = saved:match("^([^/]+)/([^/]+)$")
        if names[game] and names[choice] then
            startup = game
            if game~=choice then mode, seed = choice, choice end
        end
    end
    locale.set(mode=="auto" and (startup or "en") or mode)
    local lastPoll, ready
    local f = {}
    function f.help() return help[locale.current()] or help.en end
    function f.token() return mode end
    function f.choices()
        local values, labels = {"auto"}, {auto=auto[locale.current()] or auto.en}
        for _, code in ipairs(codes) do
            values[#values+1], labels[code] = code, names[code]
        end
        -- The initial schema seeds a migrated manual choice. The Hub
        -- stores the valid code before the ordinary default is restored.
        return values, labels, seed or "auto"
    end
    function f.poll()
        -- Remember startup even in manual mode. A later switch to Auto
        -- may happen in a menu with none of the startup screens visible.
        if ready and mode~="auto" then return false end
        local now = os.time()
        if lastPoll==now then return false end
        lastPoll = now
        if not ready then
            if not gameLanguage.ready() then return false end
            ready = true
            if mode~="auto" then return false end
        end
        local code = gameLanguage.current()
        if not code or not names[code] then return false end
        return locale.set(code)
    end
    function f.apply(value)
        if value~="auto" and not names[value] then return false end
        local redraw = seed~=nil or mode~=value
        seed, mode = nil, value
        if value=="auto" then
            if redraw then lastPoll=nil end
            return f.poll() or redraw
        end
        return locale.set(value) or redraw
    end
    return f
end
return M
