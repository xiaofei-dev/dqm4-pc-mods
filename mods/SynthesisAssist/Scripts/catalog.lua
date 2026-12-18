local M = {}
local names = require("local_names")
local english = require("local_names_en")
local world = require("local_names_world")
local locale = require("synth_locale")
local base = "/Game/DataTable/Parameter/Monster/"

local function str(v)
    if v == nil then return "" end
    if type(v) == "string" then return v end
    return v:ToString()
end

local function displayLabel(row)
    local value=str(row.name_for_display)
    return locale.readableName(value) and value or ""
end

local function visitTable(path,visit)
    local data = StaticFindObject(path)
    if not data or not data:IsValid() then data = LoadAsset(path) end
    if not data or not data:IsValid() then return 0 end
    local count = 0
    data:ForEachRow(function(key, row)
        count = count + 1
        visit(key, row)
    end)
    return count
end

local function rows(folder,name,visit)
    local asset="DT_Monster"..name
    local count=visitTable(base..folder.."/"..asset.."."..asset,visit)
    assert(count>0,locale.t("无法读取游戏数据表 ","Could not read game data table ")..asset)
    return count
end

-- Only normalize ASCII character width for matching. Native labels and the
-- FNames used for synthesis keep their original spelling and encoding.
local function labelKey(label)
    return (label:gsub(utf8.charpattern,function(char)
        local code = utf8.codepoint(char)
        if code >= 0xff01 and code <= 0xff5e then return string.char(code - 0xfee0) end
        return char
    end))
end

local function chineseLabel(label,id,dictionary,verified)
    if label=="" or label=="None" then return false end
    local key=labelKey(label)
    if key==verified then return true end
    if key==labelKey(id) or dictionary[key] then return false end
    local han=false
    for _,code in utf8.codes(key) do
        if code>=0x3041 and code<=0x30ff then return false end
        if code>=0x3400 and code<=0x9fff then han=true end
    end
    return han
end

local function englishLabel(label,id,dictionary,verified)
    if label=="" or label=="None" then return false end
    local key=labelKey(label)
    if key==verified then return true end
    if key==labelKey(id) or dictionary[key] or not key:match("%a") then return false end
    for _,cp in utf8.codes(key) do
        if cp>=0x3041 and cp<=0x30ff or cp>=0x3400 and cp<=0x9fff then return false end
    end
    return true
end

local dictionaries={en=english,["zh-Hans"]=names}
for code,data in pairs(world) do dictionaries[code]=data end
local aliases={}
local function namedId(group,label)
    if not aliases[group] then
        local keys={}
        for _,dict in pairs(dictionaries) do
            for id,name in pairs(dict[group]) do
                local key=labelKey(name)
                if keys[key]==nil then keys[key]=id
                elseif keys[key]~=id then keys[key]=false end
            end
        end
        aliases[group]=keys
    end
    return aliases[group][labelKey(label)]
end
M.namedId=namedId
-- Native playable IDs that differ from bestiary keys. Resolve these before
-- consulting translated text so a different game language cannot break a
-- route. The live row IDs remain untouched for roster and synthesis calls.
local speciesKeys={
    ["オルゴデミーラ"]="オルゴ・デミーラ",
    ["キャットリベリオ"]="キャット・リベリオ",
    ["ドンモグーラ"]="ドン・モグーラ",
    ["にせたいこう"]="ニセたいこう",
    ["ランディオル大帝_変身後"]="ランディオル大帝",
    ["グルゴーマ_変身後"]="凶座長グルゴーマ",
}
-- These three live talent keys end in a full-width 2, but the public
-- catalogue names the monster or its form. Never strip numeric suffixes
-- globally: Wisdom Booster II and similar talents are distinct records.
local formTalents={
    ["グルゴーマ２"]={"グルゴーマ","凶座長グルゴーマ"},
    ["サージタウス２"]={"サージタウス","ケイローン"},
    ["邪黒鳥テペル２"]={"邪黒鳥テペル","真邪黒鳥テペル"},
}
-- After a full catalogue read, a verified form can also be identified
-- in an old slot that only stored its native keys.
local verifiedForms={}
function M.legacyKey(id,species)
    if species then return speciesKeys[id] or id end
    return verifiedForms[id] or M.skillKey(nil,id) or id
end
-- Detail views also receive raw FNames from past batches. An unresolved
-- form may have the same display label as its base talent.
function M.skillKey(db,id)
    if type(id)~="string" or id=="" then return nil end
    local entry=db and db.skills and db.skills[id]
    local key=entry and entry.catalogId
    if not key then
        if formTalents[id] then return nil end
        key=labelKey(id)
        if not names.skills[key] then
            key=namedId("skills",entry and entry.name or id)
        end
    end
    if key then return key,dictionaries[locale.current()].skills[key] end
end

local function resolveFormTalents(c,language)
    local claimed,remaining={},{}
    local dictionary=dictionaries[language].skills
    for id,entry in pairs(c.skills) do
        local key=entry.catalogId or (not formTalents[id] and namedId("skills",entry.name))
        if key then claimed[key]=true end
    end
    local internal=require("species_route_graph").internal
    local function soleMissing(key)
        local n=0
        for k in pairs(dictionary) do
            if k~=key and not claimed[k] then return false end
            n=n+1
        end
        return c.counts.skills==n
    end
    -- Resolve the ordinary forms first. The two different 200-point
    -- talents sharing a native stem need independently verified evidence.
    local function resolve(id)
        local possible,linked={},{}
        for _,key in ipairs(formTalents[id] or {}) do
            if dictionary[key] and not claimed[key] then
                possible[#possible+1]=key
                for kind,species in pairs(c.species) do
                    if not internal(kind) and (species.catalogId or speciesKeys[kind] or kind)==key and species.innate==id then
                        linked[#linked+1]=key
                        break
                    end
                end
            end
        end
        local entry=c.skills[id]
        local key=#linked==1 and linked[1]
        if #linked==0 then
            if entry.formLabel and not claimed[entry.formLabel] then
                key=entry.formLabel
            elseif #possible==1 and (id~="サージタウス２" or soleMissing(possible[1])) then
                key=possible[1]
            end
        end
        if key then
            verifiedForms[id]=key
            entry.name=dictionary[key]
            entry.catalogId=key
            claimed[key]=true
            c.counts.skillNames=c.counts.skillNames+1
            if key~=entry.formLabel then c.counts.fallbackSkills=c.counts.fallbackSkills+1 end
        else
            remaining[#remaining+1]=id
        end
        entry.formLabel=nil
    end
    local deferred
    for _,id in ipairs(c.unmatchedSkills) do
        if id=="サージタウス２" then deferred=id else resolve(id) end
    end
    if deferred then resolve(deferred) end
    c.unmatchedSkills=remaining
end
local function localized(entries,asset,group,language)
    local dictionary=dictionaries[language][group]
    local path="/DataTable/Localization/PartOfSpeech/"..asset.."."..asset
    local pending, byLabel = {}, {}
    for id,entry in pairs(entries) do
        pending[id]=true
        local key=labelKey(id)
        if group=="species" then key=speciesKeys[key] or key end
        if group=="skills" and formTalents[id] and not dictionary[key] then
            -- A form's raw display text can duplicate the base row too.
            for _,candidate in ipairs(formTalents[id]) do
                if labelKey(entry.name)==labelKey(dictionary[candidate]) then entry.formLabel=candidate end
            end
            entry.name=id
            key=nil
        elseif not dictionary[key] then
            key=labelKey(entry.name)
            if not dictionary[key] then key=namedId(group,entry.name) end
        end
        if key then
            entry.catalogId=key
            byLabel[id]=dictionary[key]
        end
    end
    local native,fallback=0,0
    local mounts=language=="en" and {"/Game/L10N/en","/Game/L10N/en-US","/Game"} or {"/Game/L10N/"..language,"/Game"}
    local validLabel=language=="en" and englishLabel or chineseLabel
    local other=world[language]~=nil
    for _,mount in ipairs(mounts) do
        if not next(pending) then break end
        pcall(visitTable,mount..path,function(key,row)
            local id=str(row.id)
            if not entries[id] then id=str(key) end
            if not pending[id] then return end
            local label=displayLabel(row)
            -- Base localization assets may expose Japanese source strings as
            -- FText even when mounted successfully in a Chinese game.
            local verified=byLabel[id]
            local matches=verified and labelKey(label)==labelKey(verified)
            -- A base FText follows the game culture, which can differ from our menu.
            local scoped=mount~="/Game" and label~="" and label~="None"
            -- UE can render even a culture-specific table's FText in the game's
            -- current language. Reject verified names from another culture.
            local foreign=verified and not matches and namedId(group,label)~=nil
            if group=="skills" and formTalents[id] and not verified then
                -- A mounted FText can still contain the raw key or a label
                -- in the game's language. Only accept a verified form here.
                scoped=false
                for _,candidate in ipairs(formTalents[id]) do
                    if labelKey(label)==labelKey(dictionary[candidate]) then
                        -- Wait for the other native rows to claim their
                        -- names before accepting a translated form label.
                        entries[id].formLabel=entries[id].formLabel or candidate
                        break
                    end
                end
            end
            if matches or (scoped and not foreign and (other and not verified or not other and validLabel(label,id,dictionary,verified))) then
                entries[id].name=label
                pending[id]=nil
                native=native+1
            end
        end)
    end
    local unmatched={}
    for id in pairs(pending) do
        local entry=entries[id]
        local verified=byLabel[id]
        if verified and labelKey(entry.name)==labelKey(verified) then
            native=native+1
        elseif verified then
            entry.name=verified
            fallback=fallback+1
        else
            if entry.name=="" then entry.name=id end
            unmatched[#unmatched+1]=id
        end
    end
    table.sort(unmatched)
    return native+fallback,fallback,unmatched
end

-- Field requests only need the species table. Never load the mating skill
-- tables or open a preview just to resolve Monsterpedia keys and portraits.
function M.speciesOnly()
    local language=locale.current()
    local c = {species={}, skills={}, maxPoints={}, ranks={}, counts={}}
    c.counts.kinds = rows("MonsterKind","Kind",function(_, r)
        local id = str(r.id)
        local rank = str(r.rank)
        c.species[id] = {name=displayLabel(r),rank=rank,innate=str(r.skill)}
        c.ranks[rank] = true
    end)
    c.counts.kindNames,c.counts.fallbackKinds,c.unmatchedKinds=localized(c.species,"DT_MonsterKindName","species",language)
    return c
end

function M.load()
    local language=locale.current()
    local c=M.speciesOnly()
    c.counts.skills = rows("MonsterKind","Skill",function(_, r)
        c.skills[str(r.id)] = {name=displayLabel(r)}
    end)
    c.counts.skillNames,c.counts.fallbackSkills,c.unmatchedSkills=localized(c.skills,"DT_MonsterSkillName","skills",language)
    if #c.unmatchedSkills>0 then resolveFormTalents(c,language) end
    -- The breeding UI tests mastery against the last unlock in its runtime
    -- skill table. Use the same table so localization and unused raw rows
    -- cannot alter the spending limit.
    local caps,why,groups,evolutions = require("roster").skillCaps()
    assert(caps,why or locale.t("无法读取配种使用的技能点上限","Could not read synthesis talent point limits"))
    assert(type(groups)=="table" and type(evolutions)=="table",locale.t("无法读取配种使用的进阶规则","Could not read synthesis talent upgrade rules"))
    c.recipeGroups,c.evolutions = groups,evolutions
    c.counts.skillPoints = 0
    for id in pairs(c.skills) do
        local cap = caps[id]
        if cap then
            c.maxPoints[id] = cap
            c.counts.skillPoints = c.counts.skillPoints + 1
        end
    end
    return c
end

return M
