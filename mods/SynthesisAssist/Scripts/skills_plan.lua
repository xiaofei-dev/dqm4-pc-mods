local tr = require("synth_locale").t
local M = {}
local Index = {}
Index.__index = Index

-- Internal Japanese IDs from this game's skill enum, independent of UI language.
-- These contrasting in-game recipes distinguish paired lists from choice pools.
local examples = {
    ["グランスペルSP"] = {{"闇の爆炎SP"}, {"聖なる吹雪SP"}},
    ["超回復SP"] = {{"全体回復"}, {"HP回復", "異常回復"}},
    ["けんごうSP"] = {{"氷炎の剣技", "風雷の剣技", "爆氷の剣技", "風炎の剣技"}},
    ["闇の爆炎SP"] = {{"火の極意", "闇の極意", "地の極意", "爆発の極意"}},
    ["聖なる吹雪SP"] = {{"水の極意", "風の極意", "氷結の極意", "光の極意", "電撃の極意"}},
}

local function blank(id)
    return id == "" or id == "None" or id == "なし" or id == "無し"
end

local function natural(n)
    return type(n) == "number" and n >= 0 and n < math.huge and n % 1 == 0
end

local function dense(list)
    if type(list) ~= "table" then return false end
    local max,count = 0,0
    for i in pairs(list) do
        if not natural(i) or i == 0 then return false end
        max,count = math.max(max,i),count+1
    end
    return max == count
end

local function referenceList(catalog, list)
    if not dense(list) then return nil end
    local out = {}
    for _, id in ipairs(list) do
        if type(id) ~= "string" then return nil end
        if not blank(id) then
            if not catalog.skills[id] then return nil end
            out[#out+1] = id
        end
    end
    return out
end

local function pairKey(a,b)
    if a > b then a,b = b,a end
    return a .. "\0" .. b
end

local function expectedPairs(groups)
    local expected = {}
    for _,a in ipairs(groups[1]) do
        for _,b in ipairs(groups[2] or groups[1]) do
            if a ~= b then expected[pairKey(a,b)] = true end
        end
    end
    return expected
end

local function sameKeys(a,b)
    for k in pairs(a) do if not b[k] then return false end end
    for k in pairs(b) do if not a[k] then return false end end
    return true
end

-- A row can encode two ingredient lists, an explicit list of corresponding
-- pairs, or a single pool requiring two different skills. Accept a layout only
-- when its complete set of input pairs agrees with every known reference row.
local function decodeRecipes(rows, paired, inputColumn)
    local recipes, triples = {}, {}
    local function put(row, a, b)
        local out = row
        if inputColumn == "a" then out,a = a,row end
        if inputColumn == "b" then out,b = b,row end
        if a == b then return end
        if out == a or out == b then return end
        local key = pairKey(a,b)
        recipes[out] = recipes[out] or {}
        recipes[out][key] = true
        triples[out .. "\0" .. key] = true
    end
    for id, row in pairs(rows) do
        local a,b = row.a,row.b
        if #a > 0 or #b > 0 then
            if #a == 0 or #b == 0 then
                if inputColumn then return nil end
                local group = #a > 0 and a or b
                if #group < 2 then return nil end
                for i = 1,#group-1 do
                    for j = i+1,#group do put(id,group[i],group[j]) end
                end
            elseif paired and #a > 1 and #b > 1 then
                if #a ~= #b then return nil end
                for i = 1,#a do put(id,a[i],b[i]) end
            else
                for _, left in ipairs(a) do
                    for _, right in ipairs(b) do put(id,left,right) end
                end
            end
        end
    end
    for out, groups in pairs(examples) do
        if not recipes[out] or not sameKeys(recipes[out],expectedPairs(groups)) then return nil end
    end
    return triples
end

-- The native preview already supplies the legal inheritance options and exact
-- points. Future upgrade eligibility only needs the direction of these links.
function M.progression(catalog)
    local rows = catalog.skills
    if not rows["火の心"] or rows["火の心"].evolution ~= "火の極意" then
        return nil,tr("无法核实技能进化方向", "Could not verify the direction of talent evolution.")
    end
    local flags = {}
    for id,row in pairs(rows) do
        if not blank(row.evolution) then
            if not rows[row.evolution] then return nil,tr("进化技能缺失 ", "Missing evolved talent: ") .. id end
            flags[id]=true
        end
        for _,side in ipairs({row.a,row.b}) do
            for _,parent in ipairs(side) do
                if not blank(parent) then
                    if not rows[parent] then return nil,tr("技能材料缺失 ", "Missing talent material: ") .. parent end
                    flags[parent]=true
                end
            end
        end
    end
    -- The live localized build stores the resulting special tree in the row
    -- key, and its two groups of ingredient IDs in the associated columns.
    if not flags["全体回復"] or not flags["闇の爆炎SP"] or not flags["氷炎の剣技"] then
        return nil,tr("无法核实特殊技能材料", "Could not verify special talent materials.")
    end
    return {upgradeable=flags}
end

-- The native breeding table holds the output tree and an ordered list of
-- requirement groups. The game takes the first mastered, unused ID in each
-- group, so expanding every possible pair would be wrong for overlapping
-- groups. No named example or guide threshold is needed on this path.
function M.native(catalog)
    local caps,groups,evolutions = catalog.maxPoints,catalog.recipeGroups,catalog.evolutions
    if type(caps)~="table" or type(groups)~="table" or type(evolutions)~="table" then
        return nil,tr("缺少游戏配种使用的进阶规则", "The game's synthesis evolution rules are missing.")
    end
    local x = {catalog=catalog,nextSkills={},special={},upgradeable={},groups={},groupResults={}}
    local function known(id)
        return type(id)=="string" and catalog.skills[id] and natural(caps[id]) and caps[id]>0
    end
    for from,to in pairs(evolutions) do
        if not known(from) or not known(to) or from==to then return nil,tr("非法技能进阶 ", "Invalid talent evolution: ") .. tostring(from) end
        x.nextSkills[from],x.upgradeable[from] = {to},true
    end
    for out,requirements in pairs(groups) do
        if not known(out) or not dense(requirements) then return nil,tr("非法技能合成组 ", "Invalid combination group: ") .. tostring(out) end
        local usable = #requirements>0 and #requirements<=6
        local used={}
        for _,group in ipairs(requirements) do
            if not dense(group) then return nil,tr("无法读取技能合成材料组 ", "Could not read the material group for ") .. out end
            local first
            for _,id in ipairs(group) do
                if not known(id) then return nil,tr("非法技能材料 ", "Invalid material talent: ") .. tostring(id) end
                if not first and not used[id] then first=id end
            end
            -- Replay the native first-unused choice on the complete ingredient
            -- set. A subset can never free an earlier group's first choice for
            -- a later group while still supplying that same ingredient.
            if first then used[first]=true else usable=false end
        end
        if usable then
            x.groups[out] = requirements
            local indexed = {}
            for _,group in ipairs(requirements) do
                for _,id in ipairs(group) do
                    if not indexed[id] then
                        local targets=x.groupResults[id] or {}
                        targets[#targets+1]=out
                        x.groupResults[id],x.upgradeable[id],indexed[id]=targets,true,true
                    end
                end
            end
        end
    end
    return x
end

function M.new(catalog)
    if type(catalog) ~= "table" or type(catalog.skills) ~= "table"
        or type(catalog.species) ~= "table" or type(catalog.maxPoints) ~= "table" then
        return nil,tr("技能表不完整", "Incomplete talent table.")
    end
    local rows = {}
    for key, row in pairs(catalog.skills) do
        if type(key) ~= "string" or key == "" or key:find("\0",1,true) or type(row) ~= "table"
            or type(row.evolution) ~= "string" then return nil,tr("技能行格式无效", "Invalid talent record format.") end
        local a,b = referenceList(catalog,row.a),referenceList(catalog,row.b)
        if not a or not b or (not blank(row.evolution) and not catalog.skills[row.evolution]) then
            return nil,tr("技能材料无法识别：", "Unrecognized talent material: ") .. key
        end
        rows[key] = {a=a,b=b,evolution=row.evolution}
    end
    local origin, target = rows["火の心"],rows["火の極意"]
    if not origin or not target or catalog.maxPoints["火の心"] ~= 100 then
        return nil,tr("普通技能进化表自检未通过（火之心）", "The basic talent evolution check failed for the fire talent.")
    end
    local forward, backward = origin.evolution == "火の極意",target.evolution == "火の心"
    if forward == backward then return nil,tr("普通技能进化方向无法确认", "Could not confirm the direction of basic talent evolution.") end
    local accepted
    for _, destination in ipairs({"row","a","b"}) do
        for _, paired in ipairs({false,true}) do
            local orientation
            if destination ~= "row" then orientation = destination end
            local triples = decodeRecipes(rows,paired,orientation)
            if triples then
                if accepted and not sameKeys(accepted,triples) then
                    return nil,tr("特殊技能配方两种读法产生不同结果", "The two interpretations of the special talent recipe give different results.")
                end
                accepted = triples
            end
        end
    end
    if not accepted then return nil,tr("特殊技能配方自检未通过（剑豪、咒文或恢复）", "The special recipe check failed for the sword, spell or healing route.") end
    local index = setmetatable({catalog=catalog,nextSkills={},special={},upgradeable={}},Index)
    for id,row in pairs(rows) do
        if not blank(row.evolution) then
            local source, result = id,row.evolution
            if backward then source,result = result,source end
            if not natural(catalog.maxPoints[source]) or catalog.maxPoints[source] == 0 then
                return nil,tr("进化材料点数缺失：", "Missing point data for evolution material: ") .. source
            end
            local list = index.nextSkills[source] or {}
            list[#list+1],index.nextSkills[source],index.upgradeable[source] = result,list,true
        end
    end
    for triple in pairs(accepted) do
        local out,a,b = triple:match("^([^%z]+)%z([^%z]+)%z([^%z]+)$")
        if not natural(catalog.maxPoints[a]) or catalog.maxPoints[a] == 0
            or not natural(catalog.maxPoints[b]) or catalog.maxPoints[b] == 0 then
            return nil,tr("特殊技能材料点数缺失：", "Missing point data for special talent material: ") .. out
        end
        local key = pairKey(a,b)
        local list = index.special[key] or {}
        list[#list+1],index.special[key] = out,list
        index.upgradeable[a],index.upgradeable[b] = true,true
    end
    return index
end

-- All children from this pair use exactly the same inherited and evolved
-- choices. Only the individual child's innate skill is added afterwards.
function Index:parents(first, second)
    local totals, available = {},{}
    if type(first) ~= "table" or type(second) ~= "table" then return nil,tr("亲本技能缺失", "Missing parent talents.") end
    for _, parent in ipairs({first,second}) do
        if not dense(parent.skills) then return nil,tr("亲本技能列表不完整", "Incomplete list of parent talents.") end
        local seen = {}
        for _, entry in ipairs(parent.skills) do
            if type(entry) ~= "table" then return nil,tr("亲本技能记录无效", "Invalid parent talent record.") end
            local id,points = entry.id,entry.points
            local cap = self.catalog.maxPoints[id]
            if not self.catalog.skills[id] or seen[id] or not natural(points)
                or not natural(cap) or cap == 0 or points > cap then return nil,tr("亲本技能或点数无效", "Invalid parent talent or point value.") end
            seen[id],available[id] = true,true
            totals[id] = (totals[id] or 0) + points
        end
    end
    local mastered = {}
    for id,points in pairs(totals) do
        if points >= self.catalog.maxPoints[id] then
            for _, target in ipairs(self.nextSkills[id] or {}) do available[target] = true end
            for _, other in ipairs(mastered) do
                for _, target in ipairs(self.special[pairKey(id,other)] or {}) do available[target] = true end
            end
            mastered[#mastered+1] = id
        end
    end
    return available
end

function Index:childOptions(available, childSpecies)
    local child = self.catalog.species[childSpecies]
    if type(available) ~= "table" or not child or not self.catalog.skills[child.innate] then
        return nil,tr("子代固有技能无法确认", "Could not verify the offspring's innate talent.")
    end
    local ids = {}
    for id in pairs(available) do ids[#ids+1] = id end
    if not available[child.innate] then ids[#ids+1] = child.innate end
    table.sort(ids)
    local choices = {}
    for _, id in ipairs(ids) do choices[#choices+1] = {id=id,upgradeable=self.upgradeable[id] == true} end
    return choices
end

function Index:options(first, second, childSpecies)
    local available,err = self:parents(first,second)
    if not available then return nil,err end
    return self:childOptions(available,childSpecies)
end

return M
