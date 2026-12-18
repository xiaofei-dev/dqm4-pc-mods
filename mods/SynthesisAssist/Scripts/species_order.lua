-- Route ranking has three different scopes. A shortlist ranks alternate
-- ingredients for one result. A saved plan must be repriced before comparing
-- its remaining births. Goal order allocates shared parents across targets.
-- This module owns tie rules only and never reads live offers or reservations.
local M={}

local function disjoint(a,b)
    for uid in pairs(a) do if b[uid] then return false end end
    return true
end
local function improves(missing,ready,cost,b)
    if missing~=b.missing then return missing<b.missing end
    if missing>0 and (ready>0)~=(b.ready>0) then return ready>0 end
    if cost~=b.cost then return cost<b.cost end
    return ready>b.ready
end
local function better(a,b)
    return a and (not b or improves(a.missing,a.ready,a.cost,b))
end
-- Keep one entry per physical parent set. Exact ties retain discovery order.
local function insert(list,p,width)
    if #list>=width and not better(p,list[width]) then return false end
    local duplicate
    for i,old in ipairs(list) do
        if old.key==p.key then
            if not better(p,old) then return false end
            duplicate=i;break
        end
    end
    if duplicate then table.remove(list,duplicate) end
    local i=#list+1
    while i>1 and better(p,list[i-1]) do i=i-1 end
    table.insert(list,i,p)
    list[width+1]=nil
    return true
end
-- The cost of a speculative missing leaf differs from that of a re-bound
-- route. Compare remaining steps instead of those internal costs.
local function preferContinuation(saved,fresh)
    if not saved then return false end
    if not fresh then return true end
    if saved.missing~=fresh.missing then return saved.missing<fresh.missing end
    if (saved.node.missing==true)~=(fresh.node.missing==true) then return not saved.node.missing end
    if (saved.ready>0)~=(fresh.ready>0) then return saved.ready>0 end
    if saved.steps~=fresh.steps then return saved.steps<fresh.steps end
    return saved.ready>=fresh.ready
end

function M.sortGoals(goals,x)
    table.sort(goals,function(a,b)
        if x and x[a.id]~=x[b.id] then
            return x[a.id]==true
        end
        if better(a.plan,b.plan) then return true end
        if better(b.plan,a.plan) then return false end
        if (not not a.continued)~=(not not b.continued) then return a.continued==true end
        return a.id<b.id
    end)
end

M.improves=improves
M.better=better
M.insert=insert
M.disjoint=disjoint
M.preferContinuation=preferContinuation
return M
