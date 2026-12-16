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
local entries,outputs,usable,familiesByKind={},{},{},{}
for _,s in pairs(data.species) do
    entries[s[1]]=ranks[s[3]]
    familiesByKind[s[1]]=s[2]
end
function M.entryFamily(db,id)
    return familiesByKind[db.species[id].catalogId or id]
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
        outputs[data.species[out][1]]=true
    end
end

-- The catalog includes gifts and wild-only species. They can be viewed but
-- cannot occupy a synthesis slot or reserve parents without a first recipe.
function M.isEntry(db,id)
    local row=db and db.species and db.species[id]
    if not row or M.internal(id) then return false end
    local key=row.catalogId or id
    local rank,base=M.grade(row.rank),entries[key]
    if not rank or not base then return false end
    -- Keep existing high-rank bindings, but never turn a mismatched lower
    -- tier (e.g. another form bound by name) into a targeted X exception.
    return (rank==base or rank>=8 and base>=8) and playableIds(db)[key]==id
end
function M.isRareEntry(db,id)
    return M.isEntry(db,id) and M.grade(db.species[id].rank)>=8
end
function M.canPlan(db,id)
    if not M.isEntry(db,id) then return false end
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

-- Resolve against the current roster on every search. No per-save
-- approval survives registration or removing a target.
function M.xGoals(db,goals,registered)
    local x={}
    for _,id in ipairs(goals) do
        if registered and not registered[id] and M.grade(db.species[id].rank)==9 then x[id]=true end
    end
    return x
end

-- Automatic X locks are derived from live entries, never saved as
-- individual monster IDs or merged into the player's manual preferences.
function M.treeLocks(goals,xGoals,manual)
    local result={}
    for _,id in ipairs(goals) do
        if xGoals[id] or (manual and manual[id]) then result[id]=true end
    end
    return result
end

-- A completed build can overlap a four-grandparent carrier. Keep the
-- named ancestry of selected X goals available when another copy fits.
-- Do not expand generic family slots into every possible species.
local function buildCarriers(policy,db)
    if not next(policy.builds or {}) or not next(policy.xGoals) then return end
    local g=M.build(db)
    local seen,carriers={},{}
    local function visit(id)
        if not id or seen[id] or M.familySlot(id) then return end
        seen[id]=true
        if (g.carriers or {})[id] then carriers[id]=true end
        for _,r in ipairs(g.rules[id] or {}) do
            visit(r[1]); visit(r[2])
        end
    end
    for id in pairs(policy.xGoals) do visit(id) end
    return next(carriers) and carriers or nil
end

-- Field advice, workshop planning and recovery must agree even when
-- the saved preferences came from a different save. Only the working
-- policy changes. Never persist derived locks or the filtered list.
function M.bindGoals(policy,db,registered)
    local goals=M.goals(db,policy.wantedSpecies,registered)
    policy.wantedSpecies=goals
    policy.xGoals=M.xGoals(db,goals,registered)
    policy.buildCarriers=buildCarriers(policy,db)
    policy.treeLocks=M.treeLocks(goals,policy.xGoals,policy.treeLocks)
    if not goals[1] then policy.wantedIgnoreLimits=false end
    return goals
end

-- Index candidate parent kinds for the entire ancestry. This is a query
-- filter only. The game must actually return the child, and the solver must
-- bind both individual parents to a concrete step of a selected X goal.
function M.unlockCandidates(db,x,ancestry,monsters)
    if not next(x) then return end
    local g=M.build(db)
    local names,slots,known,seen,four={},{},{},{},{}
    local function pair(map,a,b,out)
        map[a]=map[a] or {}
        map[b]=map[b] or {}
        local choices=map[a][b] or {}
        map[a][b],map[b][a]=choices,choices
        choices[out]=true
    end
    local present,families={},{}
    for _,m in ipairs(monsters or {}) do present[m.kind]=true end
    local function members(slot)
        if not M.familySlot(slot) then return {slot} end
        if not families[slot] then
            local list={}
            for _,r in ipairs(g.rules[slot] or {}) do
                if present[r[1]] then list[#list+1]=r[1] end
            end
            families[slot]=list
        end
        return families[slot]
    end
    -- Stop general family expansion at existing stock. Traversing from a
    -- generic family through every member and back into its own families
    -- would send almost every cleanup pair to the game again. Named recipes
    -- and all three four-grandparent partitions stay indexed even for spares.
    local frontier={}
    local function need(id)
        if not id or frontier[id] or present[id] then return end
        frontier[id]=true
        if M.familySlot(id) and #members(id)>0 then return end
        for _,r in ipairs(g.rules[id] or {}) do need(r[1]);need(r[2]) end
    end
    for id in pairs(x) do need(id) end
    local function visit(id)
        if not id or seen[id] then return end
        seen[id]=true
        for _,r in ipairs(g.rules[id] or {}) do
            local a,b=r[1],r[2]
            if b then
                if g.carriers[a] and g.carriers[b] then
                    pair(slots,a,b,id)
                    four[id]=true
                elseif M.familySlot(a) or M.familySlot(b) then
                    if frontier[id] then
                        for _,left in ipairs(members(a)) do
                            for _,right in ipairs(members(b)) do pair(names,left,right,id) end
                        end
                    end
                else
                    -- Either parent's species can carry a newly made lineage.
                    pair(names,a,b,g.carriers[id] and true or id)
                end
            end
            if b or frontier[id] then visit(a);visit(b) end
        end
    end
    for id in pairs(x) do
        if not g.rules[id] or not g.rules[id][1] then return function() return true end end
        visit(id)
    end
    for uid,parents in pairs(ancestry or {}) do
        if parents[1] and parents[2] then known[uid]=carrier(parents[1],parents[2]) end
    end
    return function(a,b,child)
        local choices=names[a.kind] and names[a.kind][b.kind]
        if choices and (not child or choices[true] or choices[child]) then return true end
        if not next(slots) then return false end
        local left,right=known[a.id],known[b.id]
        if left and not slots[left] or right and not slots[right] then return false end
        if not left or not right then return not child or four[child] end
        local out=slots[left][right]
        return out and (not child or out[child])
    end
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
