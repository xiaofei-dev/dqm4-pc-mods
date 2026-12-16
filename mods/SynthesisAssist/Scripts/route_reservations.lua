-- Keep the exact bindings of active X trees and explicitly locked S
-- trees. Only incomplete, unlocked S goals use the one-parent fallback.
local graph=require("species_route_graph")
local M={}

local function missing(d,isX)
    if d.finishedLineage then return false end
    if d.feasibility and d.feasibility.impossible then return true end
    if d.recruit and d.recruit.targetMissing then return true end
    -- A failed native offer is a gap too. A complete tree waiting for
    -- training or for a user filter to change keeps its exact inputs.
    local flags=d.blockers or {}
    return (d.missing or 0)>0 or d.unresolved==true or
        (isX and d.manual and (d.ready or 0)==0 and (flags.native or flags.reserve) and not flags.training)
end

local function prefer(a,b)
    if not b then return true end
    if a.priority~=b.priority then return a.priority>b.priority end
    if a.unique~=b.unique then return a.unique end
    if a.rank~=b.rank then return a.rank>b.rank end
    if a.copies~=b.copies then return a.copies<b.copies end
    if a.level~=b.level then return a.level>b.level end
    return tostring(a.id)<tostring(b.id)
end

function M.commit(scan)
    local route=scan.wantedRoute
    route.blocked=(scan.input.parentContext or {}).blocked
    route.scoutPolicy=(scan.input.parentContext or {}).policy
    local function x(id) return graph.grade((scan.db.species[id] or {}).rank)==9 end
    local byId,stock,busy={},{},{}
    for _,m in ipairs(scan.raw.monsters) do
        byId[m.id]=m
        if not m.completed and not m.protected then stock[m.kind]=(stock[m.kind] or 0)+1 end
    end
    for _,r in ipairs(route.rows) do busy[r.a],busy[r.b]=true,true end
    local held,paused={},{}
    -- Preserve exact parents even when a blocked pair has no drawable branch.
    -- tree_lock.apply prunes unused subtrees after route selection.
    local locks=(route.scoutPolicy or {}).treeLocks or {}
    for target,d in pairs(route.goals) do
        if not locks[target] and missing(d,x(target)) then paused[#paused+1]=target
        else
            for uid in pairs(d.held) do
                if not busy[uid] and route.held[uid] then held[uid]=true end
            end
        end
    end
    if #paused==0 then return end
    local g=graph.build(scan.db,scan.input.pulse)
    table.sort(paused,function(a,b)
        if x(a)~=x(b) then return x(a) end
        return a<b
    end)
    for _,target in ipairs(paused) do
        local d=route.goals[target]
        local best
        for uid,slot in pairs(d.held) do
            local m=byId[uid]
            if m and route.held[uid] and not m.completed and not m.protected and not busy[uid] and not held[uid] then
                local copies=stock[m.kind] or 1
                local direct=d.recipe and (m.kind==d.recipe[1] or m.kind==d.recipe[2])
                local candidate={id=uid,slot=slot,level=m.level or 0,copies=copies,unique=copies==1,
                    rank=(g.rank or {})[m.kind] or graph.grade((scan.db.species[m.kind] or {}).rank) or 0,
                    priority=g.carriers[slot] and 4 or direct and 3 or graph.familySlot(slot) and 1 or 2}
                if prefer(candidate,best) then best=candidate end
            end
        end
        -- An ordinary loose ingredient may return as its own species
        -- after verification. Exact ancestry must stay on the living UID.
        local spec=best and d.deferred and d.deferred[best.id]
        d.singleReserve=true
        d.held,d.deferred,d.familyLeaves={},nil,nil
        if best then
            d.held[best.id]=best.slot
            held[best.id]=true
            if spec and not spec.mate and not spec.family then
                local carry=(d.missing or 0)>0 and not g.carriers[best.slot] and not d.gateTrainingById
                    and not (g.gates and g.gates[best.slot]) and not (g.lineage and g.lineage[best.slot])
                d.deferred={[best.id]={loose=false,carry=carry or nil}}
            end
        end
        for _,r in ipairs(d.familyReserves or {}) do
            r.held=best and r.slot==best.slot and 1 or 0
        end
        for kind,ids in pairs(d.supplyHolds or {}) do
            d.supplyHolds[kind]=best and ids[best.id] and {[best.id]=true} or nil
        end
        for _,item in ipairs(d.recruit and d.recruit.materials or {}) do
            if item.pedigree then item.pedigree.adviceOnly=true end
        end
    end
    route.held=held
end
return M
