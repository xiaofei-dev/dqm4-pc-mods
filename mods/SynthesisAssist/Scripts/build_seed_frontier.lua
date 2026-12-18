-- Price one final cross from observed adults. A necessary floor is not a
-- spending allowance. Nor is the best pair in one ranch a global optimum.
-- This query neither holds parents nor replaces live offer verification.
local floor=require("build_seed_floor")
local peak=require("build_peak")
local graph=require("species_route_graph")
local ranks=require("synthesis_priorities")
local inherit=require("build_inheritance")
local rework=require("build_rework")
local M={}
local grammar

-- Keep the same promotion, special-recipe and four-ancestor rules used
-- by the route solver. Bind them once in catalog names, never live IDs.
local function catalog(pulse)
    if not grammar then
        local db={species={}}
        for _,s in pairs(require("species_recipes").species) do db.species[s[1]]={} end
        grammar=graph.build(db,pulse)
    end
    return grammar
end

function M.better(candidate,prior)
    if not candidate then return false end
    return not prior or candidate.low<prior.low or candidate.low==prior.low and candidate.high<prior.high
end

local function tree(s) return type(s)=="table" and s.id or s end
local function covers(skills,a,b)
    for _,id in ipairs(skills) do
        if not a.has[id] and not b.has[id] then return false end
    end
    return true
end

local function candidate(m,p,map,g,safety)
    local id=m.id
    if not id or id=="" or m.level~=100 or m.completed or m.completionUnverified or m.stale
        or math.type(m.plus)~="integer" or m.plus>safety.effectiveMax(p)
        or (p.buildUnavailable and p.buildUnavailable[id]) or (p.buildAncestry and p.buildAncestry[id])
        or (p.materialClaims and p.materialClaims[id] and not require("reserve_materials").usableForBuild(m,p.materialClaims[id]))
        or (p.bridgeHolds and p.bridgeHolds[id])
        or graph.internal(m.kind) or not safety.eligible(m,p) then return end
    local kind=peak.catalogKey(m.kind,map)
    local rank=g.rank[kind]
    if not rank or m.plus>ranks.cap(rank) or not inherit.base(m,map) then return end
    local a={m=m,kind=kind,has={}}
    for _,s in ipairs(m.skills) do a.has[tree(s)]=true end
    local left,right=peak.catalogKey(m.parents[1],map),peak.catalogKey(m.parents[2],map)
    if g.rank[left] and g.rank[right] then a.carrier=graph.carrier(left,right) end
    return a
end

-- Compare against full raw stats for these same parents. Keep all of
-- their observed bloodlines, natures, sizes and enhancement levels fixed.
-- A low-stat ranch must not turn its shortfall into an inflated allowance.
local function capped(v,map)
    if v.capped then return v.capped end
    local m=v.m
    local caps=inherit.caps(m,map)
    v.capped=setmetatable({baseStats=caps},{__index=m})
    return v.capped
end

-- Individual policy checks still run per pair. After those checks, equal
-- parent families, raw stats and caps have identical inheritance prices.
local function signature(v,map)
    if v.signature then return v.signature end
    local m=v.m
    v.signature=table.concat({peak.family(map,m.kind),peak.family(map,m.parents[1]) or 0,
        peak.family(map,m.parents[2]) or 0,table.concat(inherit.base(m,map),","),
        table.concat(inherit.caps(m,map),",")},"/")
    return v.signature
end

-- Use one policy snapshot. A pending body can only breed toward its own
-- slot. Completed, manually locked and unidentified duplicates stay out.
function M.select(p,slot,monsters,pulse)
    if not (p and p.buildSeedMode=="best" and not p.onlyTwoSkills and monsters and #monsters>=2) then return end
    local goal=p.builds and p.builds[slot]
    if not goal or goal.rework or graph.internal(goal.species)
        or type(goal.skills)~="table" or #goal.skills>3 then return end
    local minimum=floor.minimum(p,slot)
    if minimum<=0 then return end
    local safety=require("parent_policy")
    local g,map=catalog(pulse),p.buildFamilies
    local out=peak.catalogKey(goal.species,map)
    local body=p.buildBodies and p.buildBodies[slot]
    local owner=body and p.buildAnchors and p.buildAnchors[body.id]==slot and body.id or false
    -- Price the promised training schedule conditional on supplying all
    -- needed books and size items. This cannot authorize their actual use.
    local model=setmetatable({buildAnchor=owner,buildUse=false,xUnlock=false,
        buildAutoSize=true,buildAutoNature=true,reworkItems=false},{__index=p})
    local pool,seen={},{}
    for i,m in ipairs(monsters) do
        if pulse and i%128==0 then pulse() end
        if m.id then
            if seen[m.id] then return end
            seen[m.id]=true
            if m.id==owner and m~=body and (not m.pairIdentity or m.pairIdentity~=body.pairIdentity) then return end
        end
        local v=candidate(m,model,map,g,safety)
        if v then pool[#pool+1]=v end
    end
    if #pool<2 then return end
    local quota={}
    if p.thresholds and next(p.thresholds) then
        local stock={}
        for _,m in ipairs(monsters) do
            if safety.validTrees(m.skills) then stock[#stock+1]=m end
        end
        quota=safety.budget(safety.stock(stock),p)
    end
    table.sort(pool,function(a,b) return tostring(a.m.id)<tostring(b.m.id) end)
    local buckets={}
    local function members(key)
        if buckets[key] then return buckets[key] end
        local list={}
        local group=graph.familySlot(key)
        for i,v in ipairs(pool) do
            if key==v.kind or key==v.carrier or group and group==g.group[v.kind] then list[#list+1]=i end
        end
        buckets[key]=list
        return list
    end

    local visited,profiles,best,checked,priced={},{},nil,0,0
    local function cross(x,y)
        if x==y then return true end
        if x>y then x,y=y,x end
        local k=(x-1)*#pool+y
        if visited[k] then return true end
        visited[k]=true
        checked=checked+1
        if pulse and checked%128==0 then pulse() end
        if checked>12000 then return false end
        local l,r=pool[x],pool[y]
        local a,b=l.m,r.m
        if not covers(goal.skills,l,r) then return true end
        if l.kind~=out and r.kind~=out and not graph.permits(g,out,l.kind,r.kind,graph.plus(a,b,100)) then return true end
        if not safety.pair(a,b,model,quota,false,goal.skills) or not rework.lineageFits(model,slot,a,b) then return true end
        local u,v=signature(l,map),signature(r,map)
        local profile=u<v and u..":"..v or v..":"..u
        if profiles[profile] then return true end
        profiles[profile]=true
        priced=priced+1
        if pulse and priced%8==0 then pulse() end
        if priced>96 then return false end
        local price=inherit.project(goal,a,b,model,slot)
        if not price or not price.seedLow or price.adjustmentPending or price.seedLow<minimum then return false end
        local ideal=inherit.project(goal,capped(l,map),capped(r,map),model,slot)
        if not ideal or not ideal.seedLow or ideal.seedLow<minimum or ideal.seedLow>price.seedLow
            or ideal.seedTotal>price.seedTotal then return false end
        if price.seedTotal>ideal.seedTotal then return true end
        local row={low=price.seedLow,high=price.seedTotal,optimisticLow=ideal.seedLow,
            optimisticHigh=ideal.seedTotal,floor=minimum,a=a.id,b=b.id,assumesAdjustments=true}
        if M.better(row,best) then best=row end
        return true
    end
    -- Failure or an exhausted budget invalidates the whole scan. A prefix
    -- of the candidates must never set a more permissive target.
    for _,i in ipairs(members(out)) do
        for j=1,#pool do if not cross(i,j) then return end end
    end
    for _,rule in ipairs(g.rules[out] or {}) do
        for _,i in ipairs(members(rule[1])) do
            for _,j in ipairs(members(rule[2])) do if not cross(i,j) then return end end
        end
    end
    return best
end
return M
