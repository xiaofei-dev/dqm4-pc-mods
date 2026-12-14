-- Reopen the missing side of a nearly complete route first, with a separate
-- binding budget. Only climb to a larger subproblem if that branch fails.
-- Protected goals keep their parents throughout this search.
local function union(a,b)
    local both={}
    for uid in pairs(a) do both[uid]=true end
    for uid in pairs(b) do both[uid]=true end
    return both
end

local function free(plan,blocked)
    for uid in pairs(plan.used) do if blocked[uid] then return false end end
    return true
end

return function(c,root,blocked,complete,join,limit)
    local known={}
    local function read(n)
        local used,steps,ready,missing={},0,0,0
        if n.future or n.already then return end
        if n.offer then
            used[n.offer.a],used[n.offer.b]=true,true
            steps,ready=1,1
        elseif n.uid then used[n.uid]=true
        elseif n.missing then missing=1
        elseif n.first then
            local a,b=read(n.first),read(n.second)
            if not a or not b then return end
            used=union(a.used,b.used)
            steps,ready=a.steps+b.steps+1,a.ready+b.ready
            missing=a.missing+b.missing+(n.stalled and 1 or 0)
        else return end
        local p={node=n,used=used,steps=steps,cost=steps,ready=ready,missing=missing}
        known[n]=p
        return p
    end
    local original=read(root)
    if not original or original.missing~=1 then return end
    local checks=0
    local function visit(n,busy,accept)
        if n.first and not n.stalled then
            local left,right=known[n.first],known[n.second]
            local repairLeft=left.missing>0
            local broken,other=repairLeft and left or right,repairLeft and right or left
            if free(other,busy) then
                local p=visit(broken.node,union(busy,other.used),function(replacement)
                    local a,b=replacement,other
                    if not repairLeft then a,b=b,a end
                    local joined={}
                    if join(c,n.id,a,b,joined,1,n.rule) then return accept(joined[1]) end
                end)
                if p then return p end
            end
        end
        for _,p in ipairs(c.full[n.id] or {}) do
            if free(p,busy) then
                local finished=accept(p)
                if finished then return finished end
            end
        end
        if c.visits>=limit or checks>=16 then return end
        checks=checks+1
        local plans=complete(c,{n.id},busy,math.min(limit-c.visits,10000),true)
        if plans then return accept(plans[1]) end
    end
    return visit(root,blocked,function(p) if p.ready>0 then return p end end)
end
