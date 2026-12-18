-- Keep the exact bindings of active X trees and explicitly locked S
-- trees. Only incomplete, unlocked S goals use the one-parent fallback.
local graph=require("species_route_graph")
local safety=require("parent_policy")
local claims=require("route_claim_policy")
local M={}

-- Training and diagnostic holds can precede a legal pairing. Check the
-- effective protection flags once, without imposing today's level or + cap.
local function inventory(monsters,ctx)
    local available,blocked={},{}
    local policy=ctx.policy or {protectFavorite=true,protectTeam=true}
    for _,m in ipairs(monsters) do
        local flags=m
        -- Detached advice can contain species and UID only. A workshop
        -- snapshot must always supply the original protection evidence.
        if not ctx.policy and m.protected==nil then
            flags=setmetatable({protected=false},{__index=m})
        end
        if m.completed or ctx.blocked and ctx.blocked[m.id] or not safety.flags(flags,policy) then
            blocked[m.id]=true
        else
            available[m.id]=m
        end
    end
    return available,blocked
end

local function owners(scan,policy)
    local selected,active={},{}
    for _,id in ipairs(scan.wanted or {}) do selected[id]=true end
    local locks=policy and policy.treeLocks or {}
    for id in pairs(scan.wantedRoute.goals) do
        if (not scan.wanted or selected[id]) and not (scan.raw.registered and scan.raw.registered[id]) then
            active[id]={locked=locks[id],x=graph.grade((scan.db.species[id] or {}).rank)==9}
        end
    end
    return active
end

local function publish(d,plan,g)
    d.held=plan.held
    if plan.single then
        local uid,slot=next(d.held)
        local spec=uid and d.deferred and d.deferred[uid]
        d.singleReserve,d.deferred,d.familyLeaves=true,nil,nil
        -- An ordinary loose ingredient may return as its own species
        -- after verification. Exact ancestry must stay on the living UID.
        if spec and not spec.mate and not spec.family then
            local carry=(d.missing or 0)>0 and not g.carriers[slot] and not d.gateTrainingById
                and not (g.gates and g.gates[slot]) and not (g.lineage and g.lineage[slot])
            d.deferred={[uid]={loose=false,carry=carry or nil}}
        end
        for _,item in ipairs(d.recruit and d.recruit.materials or {}) do
            if item.pedigree then item.pedigree.adviceOnly=true end
        end
    else
        d.singleReserve=nil
        for uid,spec in pairs(d.deferred or {}) do
            if not d.held[uid] or spec.mate and not d.held[spec.mate] then d.deferred[uid]=nil end
        end
    end
    for _,r in ipairs(d.familyReserves or {}) do
        r.held=0
        for _,slot in pairs(d.held) do if r.slot==slot then r.held=r.held+1 end end
    end
    for kind,ids in pairs(d.supplyHolds or {}) do
        for uid in pairs(ids) do if not d.held[uid] then ids[uid]=nil end end
        if not next(ids) then d.supplyHolds[kind]=nil end
    end
end

function M.commit(scan)
    local route,ctx=scan.wantedRoute,scan.input.parentContext or {}
    local available,blocked=inventory(scan.raw.monsters,ctx)
    local g
    local function score(m,slot,d)
        g=g or graph.build(scan.db,scan.input.pulse)
        local direct=d.recipe and (m.kind==d.recipe[1] or m.kind==d.recipe[2])
        local priority=g.carriers[slot] and 4 or direct and 3 or graph.familySlot(slot) and 1 or 2
        local rank=(g.rank or {})[m.kind] or graph.grade((scan.db.species[m.kind] or {}).rank) or 0
        return priority,rank
    end
    local held,plans=claims.allocate(route,available,owners(scan,ctx.policy),score)
    -- Only publish once the entire allocation is known. Tree and scout
    -- passes rebuild their UID indexes using the same exclusions.
    for target,d in pairs(route.goals) do publish(d,plans[target],g) end
    route.treeLocksByUid,route.taskSlots=nil,nil
    route.held,route.blocked,route.scoutPolicy=held,blocked,ctx.policy
end
return M
