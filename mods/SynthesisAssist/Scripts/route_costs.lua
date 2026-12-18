-- Minimum living parents needed per ingredient. This is a lower bound only.
-- Never cache a UID, plan, reservation, ancestry choice or successful binding.
-- The small-roster solver uses individual masks instead of these costs.
local M={}
local previous=setmetatable({},{__mode="k"})
local function stock(c,id,excluded)
    local live,later
    for _,m in ipairs(c.owned[id] or {}) do
        if not m.future and not (excluded and excluded[m.id]) then
            if c.eligible[m.id] then live=1 else later=1 end
        end
    end
    if not later and c.direct[id] then
        for _,v in ipairs(c.direct[id]) do
            if not excluded or not (excluded[v.a] or excluded[v.b]) then later=2;break end
        end
    end
    return live,later
end

function M.solve(c,excluded)
    -- Standalone binding checks may run before the ranked fast pass.
    if not c.costParents then
        local parents={}
        for id in pairs(c.full) do
            for _,rule in ipairs(c.rules[id] or {}) do
                for _,input in ipairs(rule) do
                    parents[input]=parents[input] or {}
                    table.insert(parents[input],id)
                end
            end
        end
        c.costParents=parents
    end
    -- An addition can lift the population limit. Solve up to the paddock
    -- capacity internally and clip only on export. All costs are positive,
    -- so a larger intermediate value can never enable a cheaper derivation.
    local limit=math.max(c.population,1000)
    local old=c.costBase or previous[c.g]
    if old and old.limit~=limit then old=nil end
    local current={limit=limit,rules={},direct={},adult={},live={},later={},any={}}
    local live,later,any=current.live,current.later,current.any
    local dirty,queue={},{}
    local function enqueue(id)
        if not dirty[id] then
            dirty[id]=true
            queue[#queue+1]=id
        end
    end
    -- Graph rule lists are immutable. Lineage and ranking overrides replace
    -- a list for this context. A changed list invalidates its entire cone.
    for id in pairs(c.full) do
        local x,y=stock(c,id,excluded)
        current.adult[id],current.direct[id]=x,y
        current.rules[id]=c.rules[id] or false
        if not old or old.rules[id]~=current.rules[id] or old.adult[id]~=x or old.direct[id]~=y then
            enqueue(id)
        end
    end
    -- Remove stale values before relaxation. In particular a recipe cycle
    -- must not support itself after its only available parent disappears.
    local pos=1
    while pos<=#queue do
        if pos%128==0 then c.pulse() end
        local id=queue[pos]
        for _,out in ipairs(c.costParents[id] or {}) do enqueue(out) end
        pos=pos+1
    end
    for id in pairs(c.full) do
        if dirty[id] then
            live[id],later[id]=current.adult[id],current.direct[id]
            any[id]=live[id] or later[id]
        else
            live[id],later[id],any[id]=old.live[id],old.later[id],old.any[id]
        end
    end
    local affected=#queue
    local outputs=c.costOutputs
    if not outputs then
        outputs={}
        for _,id in ipairs(c.g.outputs) do outputs[id]=true end
        c.costOutputs=outputs
    end
    pos=1
    while pos<=#queue do
        if pos%64==0 then c.pulse() end
        local id=queue[pos]
        dirty[id]=nil
        pos=pos+1
        if outputs[id] then
            local before,after=live[id],later[id]
            for i,r in ipairs(c.rules[id] or {}) do
                if i%256==0 then c.pulse() end
                local a,b=r[1],r[2]
                local v
                if not r.promotion then
                    if not b then
                        if live[a] then live[id]=1 end
                        v=later[a]
                    else
                        if later[a] and any[b] then v=later[a]+any[b] end
                        if live[a] and later[b] then v=math.min(v or math.huge,1+later[b]) end
                    end
                    if v and v<=limit and (not later[id] or v<later[id]) then later[id]=v end
                end
            end
            if live[id]~=before or later[id]~=after then
                any[id]=live[id] or later[id]
                for _,out in ipairs(c.costParents[id] or {}) do enqueue(out) end
            end
        end
    end
    if not excluded then
        c.costBase=current
        previous[c.g]=current
    end
    local visible,delayed={},{}
    for id,v in pairs(any) do if v<=c.population then visible[id]=v end end
    for id,v in pairs(later) do if v<=c.population then delayed[id]=v end end
    return {visible,delayed,live},affected
end
return M
