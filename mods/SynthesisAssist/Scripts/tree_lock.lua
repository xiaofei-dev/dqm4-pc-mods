-- Recompute concrete parents from the same, uncapped recipe ledger as the tree.
-- This is a per-goal preference, never a persistent blacklist of monster IDs.
local M={}
function M.apply(scan)
    local route,ctx=scan.wantedRoute,scan.input.parentContext
    local policy=ctx and ctx.policy
    local locks=policy and policy.treeLocks
    if not (locks and next(locks) and route and route.goals) then return end
    -- A full commit already resolved manual and build locks together.
    -- Restricted reviews skip that pass and use their own live context.
    if scan.onlyPairs or scan.resume or not route.blocked then route.blocked=ctx.blocked end
    route.scoutPolicy=policy
    route.treeLocksByUid={}
    local claims={unlimited=true}
    require("scout_tasks").sections(scan.raw,scan.db,scan.wanted,route,scan.moleDlc,claims)
    local busy,owner={},{}
    for _,row in ipairs(route.rows) do
        busy[row.a],busy[row.b]=true,true
        if locks[row.wantedTarget] or (row.wantedFinal and locks[row.species]) then
            route.treeLocksByUid[row.a],route.treeLocksByUid[row.b]=true,true
        end
    end
    for id,plan in pairs(route.goals) do
        for uid in pairs(plan.held or {}) do
            if route.held[uid] then owner[uid]=id end
        end
    end
    local trees=require("plan_tree")
    local touched={}
    for _,id in ipairs(scan.wanted) do
        local plan=route.goals[id]
        if locks[id] and plan and not scan.raw.registered[id] then
            local suppliers={}
            local slots=trees.materials(scan.raw,scan.db,id,route,route.rows,claims,suppliers)
            plan.treeLocked,plan.singleReserve,plan.deferred=true,nil,nil
            plan.held=plan.held or {}
            touched[plan]=true
            -- An unlocked intermediate can replace an entire subtree. The
            -- one-parent default may have picked a leaf below that cut.
            for uid in pairs(plan.held) do
                if not slots[uid] and owner[uid]==id then
                    plan.held[uid],route.held[uid],owner[uid]=nil,nil,nil
                    for kind,ids in pairs(plan.supplyHolds or {}) do
                        ids[uid]=nil
                        if not next(ids) then plan.supplyHolds[kind]=nil end
                    end
                end
            end
            for uid,slot in pairs(slots) do
                -- A live route pair already has exclusive use of its two inputs.
                -- Shared ingredients stay with the goal that actually breeds them.
                local supplier=suppliers[uid] or id
                if not busy[uid] and (not owner[uid] or owner[uid]==supplier) then
                    local source=route.goals[supplier]
                    source.held=source.held or {}
                    source.held[uid],route.held[uid],owner[uid]=slot,true,supplier
                    route.treeLocksByUid[uid]=true
                    source.singleReserve=nil
                    touched[source]=true
                end
                local charged=route.goals[owner[uid]]
                if charged and charged.deferred then charged.deferred[uid]=nil end
            end
        end
    end
    for plan in pairs(touched) do
        local counts={}
        for uid,slot in pairs(plan.held) do
            if route.held[uid] then counts[slot]=(counts[slot] or 0)+1 end
        end
        for _,r in ipairs(plan.familyReserves or {}) do
            if r.slot then r.held=counts[r.slot] or 0 end
        end
    end
end
return M
