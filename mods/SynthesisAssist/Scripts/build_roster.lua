-- Build slots identify individual monsters. A bestiary entry, a species
-- count, or an earlier tier of a requested talent cannot satisfy a slot.
local M={key="@settings.build."}

-- Keep rank data on the working policy only. F6, F9 and a resumed pair must
-- use the same native species rank and the enhancement preview's real cap.
function M.setCaps(p,db)
    p.buildCaps=nil
    if p.buildMaxPlus~=true or not next(p.builds or {}) or not (db and db.species) then return end
    local graph=require("species_route_graph")
    local priorities=require("synthesis_priorities")
    p.buildCaps={}
    for slot,b in pairs(p.builds) do
        local species=db.species[b.species]
        local rank=species and graph.grade(species.rank)
        local cap=priorities.cap(rank)
        if cap then p.buildCaps[slot]={rank=rank,cap=cap} end
    end
end

local function validId(id)
    -- The v1 settings file stores the slot and position in the key.
    return type(id)=="string" and #id>0 and #id+#M.key+4<=512
        and not id:find("%c") and not id:match("^@settings%.")
end
function M.playable(db,id)
    local row=db and db.species and db.species[id]
    local graph=require("species_route_graph")
    return validId(id) and type(row)=="table" and not graph.internal(id) and graph.grade(row.rank)~=nil
end
function M.talent(db,id)
    if not validId(id) or not (db and db.skills and db.skills[id]) then return false end
    if db.maxPoints==nil then return true end
    local cap=db.maxPoints[id]
    return math.type(cap)=="integer" and cap>0
end

-- Validate the sparse outer array and dense, ordered talent arrays separately.
-- Only edits require a live catalogue. Reading a file or copying protection
-- must not silently discard a user's goals while the catalogue is loading.
function M.copy(builds,db)
    if type(builds)~="table" then return end
    local result={}
    for slot,b in pairs(builds) do
        if math.type(slot)~="integer" or slot<1 or slot>4 or type(b)~="table"
            or not validId(b.species) or (db and not M.playable(db,b.species))
            or type(b.skills)~="table" then return end
        local skills,seen,count={},{},0
        for pos,id in pairs(b.skills) do
            if math.type(pos)~="integer" or pos<1 or pos>3 or not validId(id)
                or seen[id] or (db and not M.talent(db,id)) then return end
            skills[pos],seen[id],count=id,true,count+1
        end
        if count==0 then return end
        for i=1,count do if not skills[i] then return end end
        result[slot]={species=b.species,skills=skills}
    end
    return result
end

local function matches(b,m)
    if m.kind~=b.species or not m.id then return false end
    for _,id in ipairs(b.skills) do
        local found=false
        for _,s in ipairs(m.skills or {}) do
            if s==id or (type(s)=="table" and s.id==id) then found=true; break end
        end
        if not found then return false end
    end
    return true
end

function M.match(builds,monsters,lockCost,previous)
    local finished,locked,order,candidates={},{},{},{}
    local costs={}
    for slot=1,4 do
        local b=builds and builds[slot]
        if b then
            order[#order+1]=slot
            local ids={}
            candidates[slot]=ids
            for _,m in ipairs(monsters) do
                if matches(b,m) then
                    ids[#ids+1]=m.id
                    costs[m.id]=costs[m.id] or (lockCost and lockCost(m,slot) or 0)
                end
            end
            -- Stable ties across snapshots with a different paddock order.
            if lockCost then table.sort(ids) end
        end
    end
    table.sort(order,function(a,b)
        local x,y=#builds[a].skills,#builds[b].skills
        return x>y or (x==y and a<b)
    end)
    -- Every augmenting path keeps all previously protected individuals.
    -- Only its free endpoint adds a lock. Look through overlapping slots
    -- before spending a usable parent, preferring fewer moves on a tie.
    for _,slot in ipairs(order) do
        local queue,via,head={slot},{[slot]=false},1
        local best,at
        while queue[head] do
            local current=queue[head]
            head=head+1
            for _,uid in ipairs(candidates[current]) do
                local owner=locked[uid]
                if not owner then
                    if not best or costs[uid]<costs[best] then best,at=uid,current end
                elseif via[owner]==nil then
                    via[owner]=current
                    queue[#queue+1]=owner
                end
            end
        end
        while at do
            local previous=finished[at]
            locked[best],finished[at]=at,best
            best,at=previous,via[at]
        end
    end
    -- A newborn from a duplicate build may outrank a sibling still queued
    -- for enhancement. Keep the selected set and restore the sibling's
    -- slot if both individuals still meet the exchanged requirements.
    if previous then
        local preferred={}
        for uid,slot in pairs(previous) do preferred[slot]=uid end
        local function accepts(slot,uid)
            for _,id in ipairs(candidates[slot]) do if id==uid then return true end end
        end
        for slot=1,4 do
            local uid,other=preferred[slot],finished[slot]
            local current=uid and locked[uid]
            if current and other and current~=slot and accepts(slot,uid) and accepts(current,other) then
                locked[uid],locked[other]=slot,current
                finished[slot],finished[current]=uid,other
            end
        end
    end
    return finished,locked
end
return M
