-- Price a fixed stat route once. The route has distinct founders, no stat
-- items, and a single post-birth training profile through Lv.100 per step.
-- The offline replay verifies these endpoints against every joint outcome.
local birth=require("build_birth")
local peak=require("build_peak")
local limits=require("build_limits")
local ranks=require("synthesis_priorities")
local forecast=require("build_growth").forecast
local born=require("build_inheritance").born
local M={}

local function founder(kind,size,nature)
    local rank=limits.rank(kind)
    if not rank then return end
    local m={kind=kind,parents={},level=100,plus=0,caps={},low={},high={}}
    for i=1,6 do
        local cap=peak.limit(kind,i,size,0,0,nature or "積極的")
        if not cap or cap<=0 then return end
        m.caps[i],m.low[i],m.high[i]=cap,forecast(0,cap,i,rank,1),cap
    end
    return m
end

local function cross(a,b,step,last)
    if not a or not b then return end
    local rank,size=limits.rank(step.kind),birth.size(step.kind)
    if not rank or not size then return end
    local _,_,plus=ranks.enhancement(a,b,rank)
    local m={kind=step.kind,parents={a.kind,b.kind},level=100,plus=plus,
        caps={},low={},high={},scores={}}
    local gp={a.parents[1],a.parents[2],b.parents[1],b.parents[2]}
    for i=1,6 do
        local score=peak.score(i,m.parents,gp)
        local cap=peak.limit(m.kind,i,step.size,plus,score,step.nature)
        if not cap or cap<=0 then return end
        m.scores[i],m.caps[i]=score,cap
        m.low[i],m.high[i]=math.huge,0
    end
    -- Current raw stats only enter the inherited quarter, which is monotone.
    -- Carry envelopes on intermediates to avoid branching 13 ways per node.
    -- For the last birth, price all six stats at the *same* birth nature.
    local low,high=math.huge,0
    for _,nature in ipairs(birth.natures) do
        local best,worst=0,0
        for i=1,6 do
            local cap=m.caps[i]
            local divisor=peak.limit(m.kind,i,size,plus,m.scores[i],nature)
            if not divisor or divisor<=0 then return end
            local bonus=(plus*(a.caps[i]+b.caps[i]))//(2*divisor)
            local lo=forecast(born(a.low[i],b.low[i],bonus),cap,i,rank,1)
            local hi=forecast(born(a.high[i],b.high[i],bonus),cap,i,rank,1)
            if last then
                best=best+(cap-hi+2)//3
                worst=worst+(cap-lo+2)//3
            else
                m.low[i],m.high[i]=math.min(m.low[i],lo),math.max(m.high[i],hi)
            end
        end
        if last then low,high=math.min(low,best),math.max(high,worst) end
    end
    return m,low,high
end

-- A roster hint may already have a trained result for part of this tree.
-- Its own parents and six measured stats must replace the entire subtree.
-- Eligibility and any talent or archive permissions stay with the planner.
local function trained(m,step,used)
    if type(m)~="table" or m.kind~=step.kind or m.level~=100
        or type(m.parents)~="table" or type(m.caps)~="table"
        or type(m.low)~="table" or type(m.high)~="table"
        or math.type(m.plus)~="integer" or m.plus<0 then return end
    local rank=limits.rank(m.kind)
    if not rank or m.plus>ranks.cap(rank) or used[m.id or m] then return end
    for i=1,2 do
        if m.parents[i] and not peak.family(nil,m.parents[i]) then return end
    end
    for i=1,6 do
        local lo,hi,cap=m.low[i],m.high[i],m.caps[i]
        if math.type(lo)~="integer" or math.type(hi)~="integer" or math.type(cap)~="integer"
            or lo<0 or hi<lo or cap<1 or hi>cap or cap>9999 then return end
    end
    used[m.id or m]=true
    return m
end

-- A plan lasts one scan and owns immutable profiles. Reuse unchanged
-- branches while trying different adults. Still walk the whole tree to
-- check duplicate inputs, even on a cache hit.
function M.range(key,row,substitutes,cache,pulse,verify)
    if cache and cache.row~=row then cache.row,cache.nodes=row,{} end
    local nodes=cache and cache.nodes
    local kind,size,x,y=key:match("^([^/]+)/([SL])/([1-6])/([0-6])$")
    local focus,secondary=tonumber(x),tonumber(y)
    local steps=row.steps
    local last=steps[#steps]
    if not last or last.kind~=kind or last.size~=size or last.nature~=peak.targetNature(focus)
        or row.rank~=limits.rank(kind) or row.cap~=ranks.cap(row.rank) then return end
    local visited,used,count={},{},0
    local function take(source,trainingSize,consumer,side)
        if type(source)=="string" then
            local input=substitutes and substitutes[consumer..side]
            if input then return trained(input,{kind=source},used) end
            local pos=consumer..side
            if nodes and nodes[pos] then return nodes[pos] end
            local m=founder(source,trainingSize,steps[consumer][side=="L" and "leftNature" or "rightNature"])
            if nodes then nodes[pos]=m end
            return m
        end
        if math.type(source)~="integer" or source>=consumer or not steps[source] or visited[source] then return end
        visited[source],count=true,count+1
        local step=steps[source]
        if substitutes and substitutes[source] then
            if source==#steps then return end
            return trained(substitutes[source],step,used)
        end
        local a=take(step.left,step.leftSize,source,"L")
        if not a then return end
        local b=take(step.right,step.rightSize,source,"R")
        if pulse then pulse() end
        local old=nodes and nodes[source]
        if old and old.a==a and old.b==b then return old.m,old.lo,old.hi end
        if verify and (not b or not verify(a,b,step.kind)) then return end
        local m,lo,hi=cross(a,b,step,source==#steps)
        if row.joint and m then
            local l,h=require("build_seed_rolls")(a,b,m,source==#steps,pulse)
            if l and h then lo,hi=l,h end
        end
        if nodes then nodes[source]={a=a,b=b,m=m,lo=lo,hi=hi} end
        return m,lo,hi
    end
    local m,lo,hi=take(#steps,nil,#steps+1)
    if m and (substitutes or count==#steps) and m.plus==row.cap
        and m.scores[focus]==row.primary and (secondary==0 and not row.secondary or m.scores[secondary]==row.secondary) then
        return lo,hi
    end
end
-- Check the whole proposal before publishing a price. A stat fit by
-- itself says nothing about whether a child is available from that pair.
-- The real workshop still has the final say for each individual cross.
function M.verify(key,row,pulse)
    if type(row.steps)~="table" or #row.steps==0 then return false end
    local rules=require("species_route_graph")
    local g=require("build_seed_recipe").graph(pulse)
    local function accepts(slot,parent)
        if slot==parent.kind then return true end
        if g.carriers[slot] then
            local a,b=parent.parents[1],parent.parents[2]
            return a and b and rules.carrier(a,b)==slot
        end
        if rules.familySlot(slot) then
            for _,member in ipairs(g.rules[slot] or {}) do
                if member[1]==parent.kind then return true end
            end
        end
        return false
    end
    local function legal(a,b,child)
        if child==a.kind or child==b.kind then return true end
        if not rules.permits(g,child,a.kind,b.kind,rules.plus(a,b,100)) then return false end
        for _,pair in ipairs(g.rules[child] or {}) do
            if accepts(pair[1],a) and accepts(pair[2],b)
                or accepts(pair[2],a) and accepts(pair[1],b) then return true end
        end
        return false
    end
    local lo,hi=M.range(key,row,nil,nil,pulse,legal)
    return lo~=nil and lo==row.low and hi==row.high
end
M.founder,M.cross=founder,cross
return M
