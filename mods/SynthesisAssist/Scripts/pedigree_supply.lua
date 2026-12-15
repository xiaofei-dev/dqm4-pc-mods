-- A four-grandparent recipe accepts three possible splits of its ancestors.
-- For each half, use a living child with that pedigree, or match the two
-- grandparents individually. A named grandparent may itself carry a lineage.
local graph=require("species_route_graph")
local safety=require("parent_policy")
local M={}

local function add(t,k,n) t[k]=(t[k] or 0)+n end
local function index(t,k,m)
    t[k]=t[k] or {}
    t[k][#t[k]+1]=m
end

function M.context(scan,ancestry)
    local filter=scan.input.parentContext
    if not filter or not filter.policy then return end
    local route=scan.wantedRoute
    local ctx={scan=scan,filter=filter,slots={},byId={},busy={},held=route.held or {},
        policy=filter.policy,pulse=scan.input.pulse}
    if ctx.policy.wantedIgnoreLimits then ctx.policy=filter.routePolicy or safety.routePolicy(ctx.policy) end
    route.held=ctx.held
    for _,row in ipairs(route.rows or {}) do ctx.busy[row.a],ctx.busy[row.b]=true,true end
    for i,m in ipairs(scan.raw.monsters) do
        if ctx.pulse and i%128==0 then ctx.pulse() end
        ctx.byId[m.id]=m
        if not ctx.busy[m.id] and not (filter.blocked and filter.blocked[m.id]) and
            not (scan.claims and scan.claims[m.id]) and safety.eligible(m,ctx.policy,filter.quota) then
            index(ctx.slots,m.kind,m)
            local p=ancestry[m.id]
            if p and p[1] and p[2] then index(ctx.slots,graph.carrier(p[1],p[2]),m) end
        end
    end
    for _,pool in pairs(ctx.slots) do table.sort(pool,function(a,b) return a.id<b.id end) end
    return ctx
end

local function charge(quota,m,delta,policy)
    for _,skill in ipairs(m.skills) do
        local id=type(skill)=="table" and skill.id or skill
        id=safety.key(policy,id)
        if quota[id] then quota[id]=quota[id]+delta end
    end
end

local function spare(quota,m,policy)
    for id,n in pairs(safety.poolUse(safety.stock({m}),policy)) do
        if quota[id] and quota[id]<n then return false end
    end
    return true
end

local function named(t)
    local rows={}
    for id,n in pairs(t) do if n>0 then rows[#rows+1]={id=id,count=n} end end
    table.sort(rows,function(a,b) return a.id<b.id end)
    return rows
end

-- Reuse this scan's native results. Usually a parent's offers occupy one
-- contiguous range; support reordered and sparse results as well.
local function offered(ctx,a,b,out)
    if not safety.pair(a,b,ctx.policy,{}) then return false end
    if not ctx.ranges then
        ctx.ranges={}
        local previous,range
        for i,e in ipairs(ctx.scan.input.pairs) do
            if i%512==0 and ctx.pulse then ctx.pulse() end
            if previous~=e.a then
                range={i,i}
                index(ctx.ranges,e.a,range)
                previous=e.a
            end
            range[2]=i
        end
    end
    local function find(left,right)
        for _,range in ipairs(ctx.ranges[left] or {}) do
            for i=range[1],range[2] do
                local e=ctx.scan.input.pairs[i]
                if e.b==right and (not e.routeOnly or ctx.policy.wantedIgnoreLimits) then
                    for _,child in ipairs(e.children) do if not out or child.species==out then return true end end
                end
            end
        end
    end
    return find(a.id,b.id) or find(b.id,a.id)
end

function M.recipe(g,id)
    local layouts={}
    if not g.carriers then return end
    for _,r in ipairs((g.rules or {})[id] or {}) do
        local a,b=g.carriers[r[1]],g.carriers[r[2]]
        if a and b then layouts[#layouts+1]={r[1],r[2],a,b} end
    end
    if #layouts>0 then return layouts end
end

function M.match(ctx,plan,kind,count,layouts)
    local own=(plan.supplyHolds or {})[kind] or {}
    local used,missing,stock,groups={},{},{},{}
    local quota={}
    for id,n in pairs(ctx.filter.quota or {}) do quota[id]=n end
    -- Do not count on an unverified future inheritance to save a talent.
    -- Route rows and the other branches get first use of the current budget.
    if next(quota) then
        for uid,m in pairs(ctx.byId) do
            if ctx.busy[uid] or (ctx.held[uid] and not own[uid]) then charge(quota,m,-1,ctx.policy) end
        end
    end
    local function available(m)
        return not used[m.id] and not ctx.busy[m.id] and (not ctx.held[m.id] or own[m.id]) and spare(quota,m,ctx.policy)
    end
    local work,limit=0,4096
    -- Always start with a complete shopping list. The budget bounds attempts
    -- to reduce it with local stock; no truncation can drop an ingredient.
    for copy=1,count do
        local l=layouts[1]
        local best={layout=l,needs={l[3][1],l[3][2],l[4][1],l[4][2]},ids={}}
        local chosen,needs={},{}
        local function take(m,fn)
            used[m.id]=true
            charge(quota,m,-1,ctx.policy)
            chosen[#chosen+1]=m
            fn()
            chosen[#chosen]=nil
            charge(quota,m,1,ctx.policy)
            used[m.id]=nil
        end
        local function choose(slot,allowSupply,visit)
            for _,m in ipairs(ctx.slots[slot] or {}) do
                if work>=limit or #best.needs==0 then break end
                work=work+1
                if work%128==0 and ctx.pulse then ctx.pulse() end
                if available(m) then take(m,function() visit(m) end) end
            end
            if allowSupply and #needs+1<#best.needs and work<limit then
                needs[#needs+1]=slot
                visit(nil)
                needs[#needs]=nil
            end
        end
        local function half(layout,i,leftCarrier)
            if #needs>=#best.needs or work>=limit then return end
            if i==3 then
                best={layout=layout,needs={table.unpack(needs)},ids={table.unpack(chosen)}}
                return
            end
            local pair=layout[i+2]
            choose(layout[i],false,function(m)
                if not leftCarrier or offered(ctx,leftCarrier,m,kind) then half(layout,i+1,m) end
            end)
            choose(pair[1],true,function(a)
                choose(pair[2],true,function(b)
                    if not a or not b or offered(ctx,a,b) then half(layout,i+1) end
                end)
            end)
        end
        for _,layout in ipairs(layouts) do
            if work>=limit or #best.needs==0 then break end
            half(layout,1)
        end
        for _,id in ipairs(best.needs) do add(missing,id,1) end
        for _,m in ipairs(best.ids) do used[m.id]=true;charge(quota,m,-1,ctx.policy);add(stock,m.kind,1) end
        local r=best.layout
        local group=groups[r]
        if not group then group={a=r[3],b=r[4],count=0};groups[r]=group end
        group.count=group.count+1
    end
    -- A proved missing source can still have a useful shopping list. It
    -- must not tie up individuals that other goals can use this scan.
    local adviceOnly=plan.feasibility and plan.feasibility.impossible
    if not adviceOnly and next(used) then
        plan.held=plan.held or {}
        plan.supplyHolds=plan.supplyHolds or {}
        plan.supplyHolds[kind]=own
        for uid in pairs(used) do
            ctx.held[uid],own[uid]=true,true
            plan.held[uid]=plan.held[uid] or kind
        end
    end
    local rows={}
    for _,l in ipairs(layouts) do if groups[l] then rows[#rows+1]=groups[l] end end
    return {missing=named(missing),stock=named(stock),groups=rows,adviceOnly=adviceOnly}
end
return M
