-- Training is attached to one living individual. A registration, a future
-- child or a second copy of the same species cannot satisfy that task.
local safety=require("parent_policy")
local M={}

local function candidates(c,plan,id,pending,committed)
    local result={}
    local policy=safety.copy(c.settings)
    if not policy or policy.onlyTwoSkills then return result end
    if policy.wantedIgnoreLimits then policy=safety.routePolicy(policy) end
    local minimum=plan.minLevel or policy.minLevel
    if math.type(minimum)~="integer" or minimum<10 or minimum>100 then return result end
    policy.minLevel=minimum
    local ledger=c.ledger or {}
    local held,own=ledger.held or c.held or {},plan.held or ledger.own or {}
    local training,gates=plan.training or {},plan.gateTrainingById or {}
    local function candidate(m)
        local uid=m.id
        if not uid or not m.kind or (id and m.kind~=id) or math.type(m.level)~="integer" or m.level<1 then return end
        if c.db and not (c.db.species or {})[m.kind] then return end
        if held[uid] and not own[uid] or c.blocked and c.blocked[uid] then return end
        if committed and not committed[uid] then return end
        if not committed and ledger.used and ledger.used[uid] then return end
        local gate=gates[uid]
        if pending and not gate and (not training[m.kind] or not committed and next(own) and not own[uid]) then return end
        if gate and (math.type(gate)~="integer" or gate>100 or gate<1) then return end
        local threshold=math.max(minimum,gate or 0)
        if m.level>=threshold then return end
        local projected=setmetatable({level=threshold},{__index=m})
        if not safety.eligible(projected,policy) then return end
        result[#result+1]={uid=uid,kind=m.kind,level=m.level,threshold=threshold}
    end
    for _,m in ipairs(c.monsters or {}) do candidate(m) end
    table.sort(result,function(a,b)
        if (not gates[a.uid])~=(not gates[b.uid]) then return gates[a.uid]~=nil end
        if (not own[a.uid])~=(not own[b.uid]) then return own[a.uid]~=nil end
        if a.level~=b.level then return a.level>b.level end
        return a.uid<b.uid
    end)
    return result,minimum
end

local function claim(c,rows,accept,committed)
    local ledger=c.ledger or {}
    ledger.used=ledger.used or {}
    local result={}
    for _,row in ipairs(rows) do
        if (not ledger.used[row.uid] or committed and committed[row.uid]) and accept(row) then
            ledger.used[row.uid]=true
            if committed then committed[row.uid]=nil end
            result[#result+1]=row
        end
    end
    return result
end

function M.eligible(c,plan,id,n)
    if not plan or not id or math.type(n)~="integer" or n<1 then return {} end
    local rows=candidates(c,plan,id,false)
    return claim(c,rows,function()
        if n>0 then n=n-1; return true end
    end)
end

function M.pending(c,plan,committed)
    if not plan or plan.unresolved or (plan.feasibility or {}).impossible then return {} end
    -- A partial plan may have skipped a whole branch in favour of a catch.
    -- Only train IDs the current walk actually committed, even if the
    -- reservation policy retained just one of them for ordinary pairing.
    if not committed and ((plan.missing or 0)>0 or (plan.blockers or {}).missing or next(plan.needs or {})) then return {} end
    local gates=plan.gateTrainingById or {}
    if not next(gates) and not next(plan.training or {}) then return {} end
    local rows,minimum=candidates(c,plan,nil,true,committed)
    local counts={}
    return claim(c,rows,function(row)
        -- A gate above the minimum may also cover one ordinary low-level
        -- slot, but an already mature gate parent does not consume a slot.
        if row.level<minimum then
            local left=counts[row.kind] or (plan.training or {})[row.kind] or 0
            if left>0 then counts[row.kind]=left-1; return true end
        end
        return gates[row.uid]~=nil
    end,committed)
end
return M
