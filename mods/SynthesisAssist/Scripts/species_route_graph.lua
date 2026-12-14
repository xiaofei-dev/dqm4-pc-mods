-- Reverse synthesis grammar. A family slot is a choice of species, while a
-- four-grandparent slot represents an individual with two specific parents.
local data=require("species_recipes")
local M={maxGoals=4}
local cache=setmetatable({},{__mode="k"})
local bindings=setmetatable({},{__mode="k"})

local ranks = {G=1,F=2,E=3,D=4,C=5,B=6,A=7,S=8,X=9}
local wide = {["Ｇ"]="G",["Ｆ"]="F",["Ｅ"]="E",["Ｄ"]="D",["Ｃ"]="C",
    ["Ｂ"]="B",["Ａ"]="A",["Ｓ"]="S",["Ｘ"]="X"}
function M.grade(id)
    if type(id) ~= "string" then return end
    id = id:gsub("ランク",""):gsub("级",""):gsub("級",""):gsub("[Rr]ank",""):gsub("[%s_-]","")
    return ranks[wide[id] or id:upper()]
end

-- The game's monster-kind enum also includes encounters and character
-- profiles. These have their own FNames even when all display names match.
-- Never collapse playable monsters by translated label, rank, or form suffix.
function M.internal(id)
    return type(id)=="string" and (id:find("ボス_",1,true)==1 or id:find("共闘ボス_",1,true)==1
        or id:find("闘技場_共闘_",1,true)==1 or id:find("キャラクターライブラリ_",1,true)==1)
end

-- Preferences from earlier builds may point to an encounter instead of its
-- playable counterpart. Only migrate unambiguous, verified native pairs.
local playable={
    ["ボス_愁嘆の魔巣_邪黒鳥テペル"]="邪黒鳥テペル",
    ["ボス_愁嘆の魔巣_真邪黒鳥テペル"]="真邪黒鳥テペル",
    ["キャラクターライブラリ_聖鳥エルロ"]="聖鳥エルロ",
    ["キャラクターライブラリ_聖鳥テペル"]="聖鳥テペル",
    ["共闘ボス_ブオーン"]="ブオーン",
}
function M.selectionId(id) return playable[id] or id end

local function family(id,rank) return "\0f"..id..":"..(rank or "*") end
function M.familySlot(id)
    if type(id)~="string" then return end
    local group,rank=id:match("^%zf([^:]+):(.+)$")
    if group then return group,rank~="*" and rank or nil end
end
local function carrier(a,b)
    if a>b then a,b=b,a end
    return "\0p"..#a..":"..a..b
end
M.carrier=carrier

-- Resolve the same playable variant for the list and the route solver. Never
-- infer that a second live row with the same display name has its own recipe.
local function playableIds(db)
    if bindings[db] then return bindings[db] end
    local byKey={}
    for id,row in pairs(db.species) do
        if not M.internal(id) then
            local key=row.catalogId or id
            local existing=byKey[key]
            if not existing or key==id or (existing~=key and id<existing) then byKey[key]=id end
        end
    end
    bindings[db]=byKey
    return byKey
end

-- A recipe must be able to register the species for the first time. Test
-- this against the complete recipe catalogue, never the player's inventory,
-- the current pair offers or the set of ingredients already loaded by a UI.
local rare,outputs,usable={},{},{}
for _,s in pairs(data.species) do
    if s[3]=="S" or s[3]=="X" then rare[s[1]]=true end
end
local function possible(out,slot,rank)
    if type(slot)=="number" then return slot~=out and data.species[slot]~=nil end
    if type(slot)~="string" then return false end
    for i,s in pairs(data.species) do
        if i~=out and s[2]==slot and (not rank or s[3]==rank) then return true end
    end
    return false
end
for i,r in ipairs(data.recipes) do
    local out,a,b=r[1],r[3],r[4]
    if data.species[out] and possible(out,a) and possible(out,b)
        and (not r[2] or possible(out,a,r[2]) or possible(out,b,r[2]))
        and (not r[5] or (possible(out,r[5]) and possible(out,r[6]))) then
        usable[i]=true
        local s=data.species[out]
        if s[3]=="S" or s[3]=="X" then outputs[s[1]]=true end
    end
end

function M.isRareEntry(db,id)
    local row=db and db.species and db.species[id]
    if not row or (M.grade(row.rank) or 0)<8 or M.internal(id) then return false end
    local key=row.catalogId or id
    return rare[key]==true and playableIds(db)[key]==id
end
function M.canPlan(db,id)
    if not M.isRareEntry(db,id) then return false end
    return outputs[db.species[id].catalogId or id]==true
end
function M.goals(db,ids,registered)
    local result,seen={},{}
    for _,id in ipairs(ids or {}) do
        if not seen[id] and not (registered and registered[id]) and M.canPlan(db,id) then
            result[#result+1],seen[id]=id,true
            if #result==M.maxGoals then break end
        end
    end
    return result
end

-- MonsterRank, MonsterMating_PlusValueCorrection and the five nonzero
-- Kind thresholds. Test the *uncapped* mating value before clipping the
-- newborn to its own grade. Never use a forecast as a live preview.
local caps={3,5,10,20,35,50,70,85,100}
local thresholds={1,2,6,11,21,36}
local gated={{294,4,2},{327,15,5},{355,3,3},{363,40,5},{317,29,20}}
function M.plus(a,b,level)
    local sum=math.max(a.level or 0,level)+math.max(b.level or 0,level)
    local bonus=sum>=100 and math.min(20,(sum//20)*2) or math.max(0,sum//10-1)
    return math.min(100,math.max(a.plus or 0,b.plus or 0)+bonus)
end
function M.birth(g,id,plus)
    return math.min(plus,caps[g.rank[id]] or 100)
end
function M.promoted(plus)
    for i=6,2,-1 do if plus>=thresholds[i] then return i end end
    return 1
end
function M.permits(g,out,a,b,plus)
    local gate=g.gates and g.gates[out]
    if gate and a==gate[1] and b==a then return plus>=gate[2] end
    local rank=g.lineage and g.lineage[out]
    if not rank then return true end
    -- A fixed or mixed recipe may independently produce this same child.
    local left,right=g.group[a],g.group[b]
    if not ((left==rank[1] and right==rank[2]) or (left==rank[2] and right==rank[1])) then return true end
    local u,v=math.min(6,g.rank[a]),math.min(6,g.rank[b])
    local r=rank[3]
    if r==u or r==v or (r>u and r>v and M.promoted(plus)==r) then return true end
    for _,pair in ipairs(g.special[out] or {}) do
        if (pair[1]==a and (pair[2]==b or pair.group==right))
            or (pair[1]==b and (pair[2]==a or pair.group==left)) then return true end
    end
    return false
end

function M.build(db,pulse)
    if db.wantedGraph then return db.wantedGraph end
    if cache[db] then return cache[db] end
    local g={rules={},rank={},carriers={},outputs={},group={},lineage={},special={},gates={}}
    local byKey,ids=playableIds(db),{}
    local function rule(out,a,b,promotion)
        if not (out and a) then return end
        local list=g.rules[out] or {}
        list[#list+1]={a,b,promotion=promotion}
        g.rules[out]=list
    end
    for i,s in pairs(data.species) do
        if pulse and i%64==0 then pulse() end
        local id=byKey[s[1]]
        if id then
            ids[i]=id
            g.rank[id]=("GFEDCBASX"):find(s[3],1,true)
            rule(family(s[2]),id)
            g.group[id]=s[2]
            rule(family(s[2],s[3]),id)
            if g.rank[id]>6 then rule(family(s[2],"B"),id) end
            for rank=g.rank[id]+1,6 do rule(family(s[2],"<"..rank),id) end
        end
    end
    for _,r in ipairs(gated) do
        if ids[r[1]] and ids[r[2]] then g.gates[ids[r[1]]]={ids[r[2]],r[3]} end
    end
    local function slot(p)
        if type(p)=="string" then return family(p) end
        return ids[p]
    end
    local function grandparents(a,b)
        local id=carrier(a,b)
        if not g.carriers[id] then
            g.carriers[id]={a,b}
            rule(id,a,b)
        end
        return id
    end
    for i,r in ipairs(data.recipes) do
        if pulse and i%32==0 then pulse() end
        local out=ids[r[1]]
        local a,b=slot(r[3]),slot(r[4])
        if usable[i] and out and a and b then
            if r[5] then
                local c,d=slot(r[5]),slot(r[6])
                if c and d then
                    rule(out,grandparents(a,b),grandparents(c,d))
                    rule(out,grandparents(a,c),grandparents(b,d))
                    rule(out,grandparents(a,d),grandparents(b,c))
                end
            elseif r[2] then
                rule(out,family(r[3],r[2]),b)
                rule(out,a,family(r[4],r[2]))
                local rank=ranks[r[2]]
                g.lineage[out]={r[3],r[4],rank}
                if rank and rank>1 and rank<=6 then
                    local x,y=family(r[3],"<"..rank),family(r[4],"<"..rank)
                    if g.rules[x] and g.rules[y] then rule(out,x,y,true) end
                end
            else
                rule(out,a,b)
                local list=g.special[out] or {}
                list[#list+1]={a,b,group=type(r[4])=="string" and r[4] or nil}
                g.special[out]=list
            end
        end
    end
    for key in pairs(g.rules) do g.outputs[#g.outputs+1]=key end
    table.sort(g.outputs)
    cache[db]=g
    return g
end
return M
