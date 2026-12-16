-- Young, temporarily protected and already allocated carriers can establish
-- availability. Completed monsters are permanently outside the donor pool.
-- Parent eligibility and actual inheritance are checked separately.
local goals=require("goal_planner")
local M={}

-- One cache per planning pass. Group recipes may have many combinations,
-- so share the native prerequisite lists across slots and donor selection.
function M.routes(index,id,cache)
    if not cache then return goals.routes(index,id) end
    cache.routes=cache.routes or {}
    if not cache.routes[id] then cache.routes[id]=goals.routes(index,id) end
    return cache.routes[id]
end

-- Consult actual offspring offers only when an absent talent can be innate.
-- Co-op/egg-only shortages need no additional pass over the pairing graph.
function M.offers(scan,busy)
    local possible,offered
    return function(id)
        if not possible then
            possible={}
            for _,species in pairs(scan.db.species) do
                if species.innate then possible[species.innate]=true end
            end
        end
        if not possible[id] then return false end
        if not offered then
            offered={}
            local input=scan.input
            for _,list in ipairs({input.pairs,scan.buildExtras}) do
                for i,edge in ipairs(list) do
                    if i%256==0 then input.pulse() end
                    if not edge.routeOnly and not busy[edge.a] and not busy[edge.b] then
                        for _,child in ipairs(edge.children) do
                            local tree=scan.db.species[child.species].innate
                            if tree then offered[tree]=true end
                        end
                    end
                end
            end
        end
        return offered[id]
    end
end

-- Return blocked final talents, missing leaves on a feasible recipe path,
-- the independent talents that can still be prepared, and the already
-- acquired ingredients of the blocked chains that must survive any step.
function M.check(item,db,index,raw,offered,cache)
    cache=cache or {}
    if not index and db.maxPoints and (db.evolutions or db.recipeGroups) then
        cache.index=cache.index or require("upgrade_plan").new(db)
        index=cache.index
    end
    -- Outside the synthesis room a species-only snapshot cannot establish
    -- that an unowned talent has no evolution recipe.
    if not (index and index.recipes and index.recipes.nextSkills) then return end
    if not cache.owned then
        cache.owned={}
        for _,m in ipairs(raw.monsters or {}) do
            -- The last copy on a completed monster cannot enter a new
            -- build, even if ordinary favourites are available as donors.
            if not m.completed then
                for _,skill in ipairs(m.skills or {}) do
                    cache.owned[type(skill)=="table" and skill.id or skill]=true
                end
            end
        end
    end
    local innate=db.species[item.species] and db.species[item.species].innate
    local queue,seen,routes,needs,via={},{},{},{},{}
    local function visit(id)
        if seen[id] then return end
        seen[id]=true
        if id==innate or cache.owned[id] or (type(offered)=="table" and offered[id])
            or (type(offered)=="function" and offered(id)) then
            needs[id]={}
        else
            queue[#queue+1]=id
        end
    end
    for _,id in ipairs(item.skills) do visit(id) end
    for _,id in ipairs(queue) do
        routes[id]=M.routes(index,id,cache)
        if not routes[id][1] then needs[id]={id} end
        for _,recipe in ipairs(routes[id]) do
            for _,part in ipairs(recipe) do visit(part) end
        end
    end
    -- Alternatives are OR, distinct native ingredients within a route are
    -- AND. Resolve bottom-up, including cycles with a usable alternative.
    repeat
        local changed=false
        for i=#queue,1,-1 do
            local id=queue[i]
            for _,recipe in ipairs(routes[id]) do
                if needs[id] and #needs[id]==0 then break end
                local leaves,added={},{}
                for _,part in ipairs(recipe) do
                    if not needs[part] then leaves=nil;break end
                    for _,leaf in ipairs(needs[part]) do
                        if not added[leaf] then leaves[#leaves+1],added[leaf]=leaf,true end
                    end
                end
                if leaves and (not needs[id] or #leaves<#needs[id]) then
                    needs[id],via[id],changed=leaves,recipe,true
                end
            end
        end
    until not changed
    local missing,sources,unique,prepare,keep={},{},{},{},{}
    local function preserve(id)
        if cache.owned[id] then keep[id]=true;return end
        if seen[id] then
            seen[id]=nil
            for _,part in ipairs(via[id] or {}) do preserve(part) end
        end
    end
    local function allow(id)
        if prepare[id] or id==innate or cache.owned[id] then return end
        prepare[id]=true
        for _,recipe in ipairs(routes[id] or {}) do
            local ready=true
            for _,part in ipairs(recipe) do
                if not needs[part] or #needs[part]>0 then ready=false;break end
            end
            if ready then for _,part in ipairs(recipe) do allow(part) end end
        end
    end
    for _,id in ipairs(item.skills) do
        if not needs[id] or #needs[id]>0 then
            missing[#missing+1]=id
            preserve(id)
            for _,leaf in ipairs(needs[id] or {id}) do
                if not unique[leaf] then sources[#sources+1],unique[leaf]=leaf,true end
            end
        else allow(id) end
    end
    if missing[1] then return missing,sources,prepare,keep end
end

return M
