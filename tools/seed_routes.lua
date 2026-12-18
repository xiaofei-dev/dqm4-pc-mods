-- Offline parent search and verification. Price the catalog's desired child
-- for each compatible parent preparation. A preparation can serve any goal
-- with those ancestors. It grants neither inventory nor a right to a live pair.
local templates=require("seed_parents")
local recipes=require("species_recipes")
local peak=require("build_peak")
local limits=require("build_limits")
local ranks=require("synthesis_priorities")
local model=require("build_seed_replay")
local joint=require("seed_band_replay")
local birth=require("build_birth")
local rules=require("species_route_graph")
local M={}

local db={species={}}
for _,s in pairs(recipes.species) do db.species[s[1]]={rank=s[3]} end
local graph=rules.build(db)
local function matches(slot,m)
    if slot==m.kind then return true end
    if graph.carriers[slot] then
        return m.parents[1] and m.parents[2] and slot==rules.carrier(m.parents[1],m.parents[2])
    end
    if rules.familySlot(slot) then
        for _,row in ipairs(graph.rules[slot]) do
            if row[1]==m.kind then return true end
        end
    end
    return false
end
-- A promotion threshold alone is not a recipe. Check the two ingredients
-- including complete grandparents before applying the uncapped + gate.
local function permits(a,b,kind)
    if a.kind==kind or b.kind==kind then return true end
    if not rules.permits(graph,kind,a.kind,b.kind,rules.plus(a,b,100)) then return false end
    for _,r in ipairs(graph.rules[kind] or {}) do
        if matches(r[1],a) and matches(r[2],b) or matches(r[1],b) and matches(r[2],a) then
            return true
        end
    end
    return false
end

local nodes={}
local function source(x)
    if math.type(x)=="integer" then return assert(nodes[x],"invalid parent index") end
    local id,size=x:match("^(%d+)([SL])$")
    local m=assert(model.founder(recipes.species[tonumber(id)][1],size))
    m.size=size
    return m
end
for i,s in ipairs(templates.nodes) do
    local a,b=source(s[2]),source(s[3])
    local size,index=s[4]:match("^([SL])(%d+)$")
    local t={kind=recipes.species[s[1]][1],size=size,nature=assert(birth.natures[tonumber(index)])}
    assert(permits(a,b,t.kind),"invalid parent preparation "..i)
    local m=assert(model.cross(a,b,t,false))
    m.left,m.right,m.size,m.nature=a,b,t.size,t.nature
    nodes[i]=m
end

-- Expand any shared recipe twice if two relatives need it. Never reuse the
-- same physical input. The final replay independently checks each reference.
local function expand(m,out)
    if not m.left then return m.kind,m.size end
    local l,ls=expand(m.left,out)
    local r,rs=expand(m.right,out)
    out[#out+1]={kind=m.kind,size=m.size,nature=m.nature,left=l,leftSize=ls,right=r,rightSize=rs}
    return #out
end
local function key(b) return table.concat({b.species,b.size,b.focus,b.secondary or 0},"/") end
local function goal(b)
    local rank=assert(limits.rank(b.species))
    return {rank=rank,cap=ranks.cap(rank),primary=assert(limits.score(b)),
        secondary=require("build_dual").target(b),steps={}}
end
local function admit(b,lo,hi)
    if not lo or hi<lo or lo<0 then return false end
    if hi==0 then return true end
    local floor=require("build_seed_floor").model(b.species,b.size,b.focus,b.secondary)
    return floor>0 and floor<=lo
end
local function better(candidate,best)
    if not best then return true end
    if candidate.high~=best.high then return candidate.high<best.high end
    if candidate.low~=best.low then return candidate.low<best.low end
    return #candidate.steps<#best.steps
end

function M.solve(b)
    local best
    local target=goal(b)
    local t={kind=b.species,size=b.size,nature=peak.targetNature(b.focus)}
    local function consider(a,d)
        if not permits(a,d,t.kind) then return end
        local m,lo,hi=model.cross(a,d,t,true)
        if not m or m.plus~=target.cap or m.scores[b.focus]~=target.primary
            or b.secondary and m.scores[b.secondary]~=target.secondary
            or not admit(b,lo,hi) then return end
        local row=goal(b)
        row.low,row.high=lo,hi
        t.left,t.right=a,d
        expand(t,row.steps)
        if better(row,best) then best=row end
    end
    for _,pair in ipairs(templates.pairs) do consider(source(pair[1]),source(pair[2])) end
    if not best or best.high>0 then
        -- Try new combinations and the same catalog-wide search that supports
        -- arbitrary user builds. A failed search cannot license extra seeds.
        for i,a in ipairs(nodes) do
            for j=i,#nodes do
                local d=nodes[j]
                if d.kind==t.kind then consider(d,a) else consider(a,d) end
            end
        end
        local fresh=require("build_seed_custom").solve(t.kind,b.size,b.focus,b.secondary)
        if fresh and better(fresh,best) then best=fresh end
    end
    return best
end

function M.check(b,row)
    local id=key(b)
    local target=goal(b)
    for _,field in ipairs({"rank","cap","primary","secondary"}) do
        assert(row[field]==target[field],"invalid "..field.." for "..id)
    end
    local lo,hi=model.range(id,row)
    local conditional=row.conditional==true and lo==0 and hi>0
    local provisional=row.provisional==true and lo>0 and not row.conditional
        and require("build_seed_floor").model(b.species,b.size,b.focus,b.secondary)==0
    assert((admit(b,lo,hi) or conditional or provisional) and lo==row.low and hi==row.high,
        "wrong stat range for "..id)
    local spine,source=require("build_seed_step").branch(row.steps)
    if source~=b.species then
        assert(spine[1] and row.steps[1].kind==source,"no talent handoff for "..id)
    end
    -- A fixed training schedule is monotone in founder raw stats. At the
    -- extremes replay the joint six-stat vector for every birth nature at
    -- every node. No profile can license another's nonzero range.
    local weak=joint.replay(row,0,false,permits)
    local full=joint.replay(row,9999,false,permits)
    assert(full.low==lo and weak.high==hi,"joint birth replay differs for "..id)
    assert(weak.founders==#row.steps+1 and weak.plus==target.cap,id)
end

function M.catalog()
    local out,seen={},{}
    local legacy=require("seed_band_data")
    for _,team in ipairs(require("team_catalog")) do
        for _,b in ipairs(team.members) do
            local id=key(b)
            if not seen[id] then
                local row=legacy[id] or M.solve(b)
                assert(row,"no verified route for "..id)
                M.check(b,row)
                if not legacy[id] then out[id]=row end
                seen[id]=true
            end
        end
    end
    return out
end
return M
