-- Allocate only live, proposed UIDs. This pass reads the checked plan but
-- does not change it, query offers or grant permission to breed a parent.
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

function M.allocate(route,available,active,score)
    local order,plans={},{}
    for target,d in pairs(route.goals) do
        local owner=active[target]
        local plan={held={}}
        plans[target]=plan
        if owner then
            plan.single=not owner.locked and missing(d,owner.x) or false
            order[#order+1]=target
        end
    end
    -- Preserve exact trees first. Resolve duplicate proposals deterministically
    -- without changing the player's goal order or displacing a checked row.
    table.sort(order,function(a,b)
        if plans[a].single~=plans[b].single then return not plans[a].single end
        if active[a].x~=active[b].x then return active[a].x end
        return a<b
    end)
    local busy,stock,held={},{},{}
    for _,r in ipairs(route.rows) do busy[r.a],busy[r.b]=true,true end
    for uid,m in pairs(available) do
        if not busy[uid] then stock[m.kind]=(stock[m.kind] or 0)+1 end
    end
    local function claim(plan,uid,slot)
        local kind=available[uid].kind
        stock[kind]=stock[kind]-1
        plan.held[uid],held[uid]=slot,true
    end
    for _,target in ipairs(order) do
        local d,plan=route.goals[target],plans[target]
        local best
        for uid,slot in pairs(d.held) do
            local m=available[uid]
            if m and route.held[uid] and not busy[uid] and not held[uid] then
                if plan.single then
                    local priority,rank=score(m,slot,d)
                    local copies=stock[m.kind]
                    local candidate={id=uid,slot=slot,level=m.level or 0,copies=copies,
                        unique=copies==1,rank=rank,priority=priority}
                    if prefer(candidate,best) then best=candidate end
                else
                    claim(plan,uid,slot)
                end
            end
        end
        if best then claim(plan,best.id,best.slot) end
    end
    return held,plans
end
return M
