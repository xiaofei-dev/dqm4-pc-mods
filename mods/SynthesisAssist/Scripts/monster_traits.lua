-- Species base caps in HP, MP, attack, defence, agility, wisdom order.
-- L additions stack with the three traits in S.
local M = {}
local ranks,total,peaks
local function sum(row) return row[1]+row[2]+row[3]+row[4]+row[5]+row[6] end
local function rankIndex(species)
    ranks,total,peaks={{},{},{},{},{},{},{}},0,{}
    for _,row in pairs(species) do
        total=total+1
        for i,bucket in ipairs(ranks) do
            local value=i==7 and sum(row) or row[i]
            peaks[i]=math.max(peaks[i] or 0,value)
            bucket[value]=(bucket[value] or 0)+1
        end
    end
    -- Ties share one rank. Only canonical species count towards the total.
    for _,bucket in ipairs(ranks) do
        local values={}
        for value in pairs(bucket) do values[#values+1]=value end
        table.sort(values)
        local ahead=total
        for _,value in ipairs(values) do
            ahead=ahead-bucket[value]
            bucket[value]=ahead+1
        end
    end
end

function M.get(speciesId, lang)
    if type(speciesId) ~= "string" or speciesId == "" then return nil end
    local data = require("monster_traits_data")
    local key = data.aliases[speciesId] or speciesId
    local row = data.species[key]
    if not row then return nil end
    local names = data.names[lang or require("synth_locale").current()] or data.names.en
    if not ranks then rankIndex(data.species) end
    local out = {stats={table.unpack(row, 1, 6)}, statsSource=row[13] or "GameWith", S={}, L={}, ranks={}, total=total}
    out.sum=sum(row)
    out.sumRank=ranks[7][out.sum]
    out.peaks={table.unpack(peaks)}
    for i=1,6 do out.ranks[i]=ranks[i][row[i]] end
    for i, level in ipairs(data.levels) do
        local id = row[i+6]
        local group = i <= 3 and out.S or out.L
        group[#group+1] = {id=id, name=names[id], level=level}
    end
    return out
end

return M
