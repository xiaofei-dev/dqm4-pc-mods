-- Build slots identify individual monsters. A bestiary entry, a species
-- count, or an earlier tier of a requested talent cannot satisfy a slot.
local M={key="@settings.build."}
local peak=require("build_peak")
local intent=require("build_intent")

-- Keep rank data on the working policy only. F6, F9 and a resumed pair must
-- use the same native species rank and the enhancement preview's real cap.
function M.setCaps(p,db)
    p.buildCaps,p.buildFamilies=nil,nil
    if not next(p.builds or {}) or not (db and db.species) then return end
    local graph=require("species_route_graph")
    local priorities=require("synthesis_priorities")
    local families=peak.families(db)
    -- Migrate old slots on the working copy, never by editing preferences
    -- during a scan. Unrecognised native kinds must still pass verification.
    p.builds=M.copy(p.builds)
    for slot,b in pairs(p.builds) do
        local species=db.species[b.species]
        local rank=species and graph.grade(species.rank)
        local cap=priorities.cap(rank)
        if b.focus or families[b.species] or species and species.catalogId or next(families) then
            b.focus,b.size=peak.default(b,db)
            p.buildFamilies=families
        end
        if cap and (p.buildMaxPlus or b.focus) then
            p.buildCaps=p.buildCaps or {}
            p.buildCaps[slot]={rank=rank,cap=cap,key=species.catalogId or b.species}
        end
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
    local result,reworking,returning={},{},{}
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
        if (b.focus~=nil or b.size~=nil) and (math.type(b.focus)~="integer" or b.focus<1 or b.focus>6
            or (b.size~="S" and b.size~="L")) then return end
        if b.secondary~=nil and (not b.focus or math.type(b.secondary)~="integer"
            or b.secondary<1 or b.secondary>6 or b.secondary==b.focus) then return end
        local redo
        if b.redo then
            if type(b.redo)~="table" or not next(b.redo) then return end
            redo={}
            for token,flag in pairs(b.redo) do
                if type(token)~="string" or #token~=16 or token:find("[^0-9a-f]") or flag~=true then return end
                redo[token]=true
            end
        end
        if b.rework~=nil then
            if b.reworkChild~=nil and b.reworkChild~=true then return end
            if b.reworkBest~=nil and (math.type(b.reworkBest)~="integer" or b.reworkBest<0 or b.reworkBest>99999) then return end
            if b.reworkMiss~=nil and (not b.reworkChild or math.type(b.reworkMiss)~="integer"
                or b.reworkMiss<1 or b.reworkMiss>99999) then return end
            if not (redo and redo[b.rework]) or reworking[b.rework] then return end
            if b.bridgeKind or b.bridgeReturn or b.bridgeKey then
                if not (b.reworkChild and b.focus and b.reworkBest and validId(b.bridgeKind)
                    and b.bridgeKind~=b.species and (not db or M.playable(db,b.bridgeKind))
                    and validId(b.bridgeReturn) and not returning[b.bridgeReturn]
                    and validId(b.bridgeKey) and b.bridgeKey~=b.bridgeTried
                    and #b.bridgeKind<=440 and #b.bridgeReturn<=440 and #b.bridgeKey<=440) then return end
                returning[b.bridgeReturn]=true
            end
            if b.bridgeVia~=nil or b.bridgeViaKind~=nil then
                if not (b.bridgeKind and validId(b.bridgeVia) and validId(b.bridgeViaKind)
                    and not returning[b.bridgeVia] and (not db or M.playable(db,b.bridgeViaKind))
                    and #b.bridgeVia<=440 and #b.bridgeViaKind<=440) then return end
                returning[b.bridgeVia]=true
            end
            if b.bridgeTried and not (b.reworkChild and validId(b.bridgeTried) and #b.bridgeTried<=440) then return end
            reworking[b.rework]=true
        end
        if not intent.valid(b,redo) then return end
        result[slot]={species=b.species,skills=skills,focus=b.focus,secondary=b.secondary,legacySecondary=b.legacySecondary,size=b.size,redo=redo,rework=b.rework,reworkChild=b.rework and b.reworkChild or nil,reworkBest=b.rework and b.reworkBest or nil,reworkMiss=b.rework and b.reworkMiss or nil,fresh=b.fresh}
        result[slot].exclusionsOnly=b.exclusionsOnly
        if b.copySource or b.copyCost then
            if not (b.fresh and type(b.copySource)=="string" and #b.copySource==16
                and b.copySource:match("^[0-9a-f]+$") and math.type(b.copyCost)=="integer"
                and b.copyCost>=1 and b.copyCost<=99999) then return end
            result[slot].copySource,result[slot].copyCost=b.copySource,b.copyCost
        end
        if b.rework then
            local item=result[slot]
            item.bridgeKind,item.bridgeReturn,item.bridgeKey,item.bridgeTried=b.bridgeKind,b.bridgeReturn,b.bridgeKey,b.bridgeTried
            item.bridgeVia,item.bridgeViaKind=b.bridgeVia,b.bridgeViaKind
        end
    end
    return result
end

local rework=require("build_rework")

-- Only call on a newly decoded or copied slot. Old versions kept either
-- an exclusion set alone or a retry token with an optional route. Those
-- tokens exclude old matches, never authorize spending a completed UID.
function M.migrateRequest(b)
    if b.rework then
        rework.restart(b)
    elseif b.fresh then
        -- A rollback can retain the intent but lose its exclusion row.
        b.redo=b.redo or {}
        b.redo[b.fresh]=true
    elseif b.redo then
        intent.assign(b,b.redo)
    end
end

local function matches(b,m,builds,slot)
    if m.kind~=(b.rework and b.bridgeKind or b.species) or not m.id then return false end
    if b.rework then
        if not rework.matches(b,m) then return false end
    elseif rework.slot(builds,m) then return false
    -- A manual removal releases the body for regular pairing. It must
    -- not finish the same target and silently acquire a new automatic lock.
    elseif m.completionRemoved and not m.completed then return false
    elseif b.redo then
        local key=m.completionToken or require("completed_store").identityToken({saveKey=m.buildSaveKey},m)
        if m.completed and not m.completionToken or key and b.redo[key] then return false end
    end
    for _,id in ipairs(b.skills) do
        local found=false
        for _,s in ipairs(m.skills or {}) do
            if s==id or (type(s)=="table" and s.id==id) then found=true; break end
        end
        if not found then return false end
    end
    return true
end

-- Same talent loadouts may have different optimal lineages. Assign each
-- individual only once. At four slots a complete assignment has 16 masks.
local function weighted(builds,monsters,lockCost,previous)
    -- A finished build must never be reassigned as a parent merely to fill
    -- two unfinished slots. Reuse already completed UIDs before considering
    -- books and size, so a new spare cannot acquire a needless permanent lock.
    local function better(old,matched,completed,strict,n,cost)
        if not old or matched~=old.matched then return not old or matched>old.matched end
        if completed~=old.completed then return completed>old.completed end
        if strict~=old.strict then return strict>old.strict end
        if n~=old.n then return n>old.n end
        return cost<old.cost
    end
    local states={[0]={cost=0,n=0,matched=0,completed=0,strict=0,ids={}}}
    local sorted={table.unpack(monsters)}
    table.sort(sorted,function(a,b) return a.id<b.id end)
    for _,m in ipairs(sorted) do
        local costs,checks={},{}
        for i=1,4 do
            if builds[i] and matches(builds[i],m,builds,i) then
                local cost,check=lockCost(m,i)
                -- nil excludes only this individual/slot combination.
                if cost~=nil then
                    checks[i]=check
                    costs[i]=cost*100-#builds[i].skills*5-(previous and previous[m.id]==i and 1 or 0)
                end
            end
        end
        if next(costs) then
            for mask=14,0,-1 do
                local from=states[mask]
                if from then
                    for slot=1,4 do
                        local nextMask=mask | (1<<(slot-1))
                        if costs[slot] and mask~=nextMask then
                            local value=from.cost+costs[slot]
                            local check=checks[slot]
                            local matched=from.matched+(check and check.met and 1 or 0)
                            local completed=from.completed+(m.completed and 1 or 0)
                            local strict=from.strict+(check and check.strict and 1 or 0)
                            if better(states[nextMask],matched,completed,strict,from.n+1,value) then
                                local ids={}
                                for k,v in pairs(from.ids) do ids[k]=v end
                                ids[slot]=m.id
                                states[nextMask]={n=from.n+1,cost=value,matched=matched,completed=completed,strict=strict,ids=ids}
                            end
                        end
                    end
                end
            end
        end
    end
    local best,locked=states[0],{}
    for i=1,15 do
        local v=states[i]
        if v and better(best,v.matched,v.completed,v.strict,v.n,v.cost) then best=v end
    end
    for slot,uid in pairs(best.ids) do locked[uid]=slot end
    return best.ids,locked
end

function M.match(builds,monsters,lockCost,previous)
    if lockCost then
        for _,b in pairs(builds or {}) do if b.focus then return weighted(builds,monsters,lockCost,previous) end end
    end
    local finished,locked,order,candidates={},{},{},{}
    local costs={}
    for slot=1,4 do
        local b=builds and builds[slot]
        if b then
            order[#order+1]=slot
            local ids={}
            candidates[slot]=ids
            for _,m in ipairs(monsters) do
                if matches(b,m,builds,slot) then
                    local cost=0
                    if lockCost then cost=lockCost(m,slot) end
                    if cost~=nil then
                        ids[#ids+1]=m.id
                        costs[m.id]=cost
                    end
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
        for uid,slot in pairs(previous) do
            if locked[uid] then preferred[slot]=uid end
        end
        local function accepts(slot,uid)
            for _,id in ipairs(candidates[slot]) do if id==uid then return true end end
        end
        for slot=1,4 do
            local uid,other=preferred[slot],finished[slot]
            local current=uid and locked[uid]
            if current and current~=slot and builds[slot] and accepts(slot,uid)
                and (other and accepts(current,other) or not other and #builds[current].skills==#builds[slot].skills) then
                if other then locked[other]=current end
                locked[uid]=slot
                finished[slot],finished[current]=uid,other
            end
        end
    end
    return finished,locked
end
return M
