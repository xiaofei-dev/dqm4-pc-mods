-- Optional advice for the finalized preview. No permission to spend a
-- parent, no route mutation and no inference that failure is permanent.
local graph=require("species_route_graph")

-- Reuse the optimistic grammar, living stock and native offers. Work only
-- on the ancestors of this preview's affected targets. An over-cap final
-- birth still registers, but cannot be used as a parent in another step.
local function dependencies(t,targets,blocked,pulse)
    if not t.inputs then
        local index={}
        for i,r in ipairs(t.rules) do
            local list=index[r[1]] or {}
            list[#list+1]=r
            index[r[1]]=list
            if i%256==0 then pulse() end
        end
        t.inputs=index
    end
    local need,queue,users={},{},{}
    local function include(k,r)
        if not need[k] then
            need[k]=true
            queue[#queue+1]=k
            users[k]={}
        end
        if r then users[k][#users[k]+1]=r end
    end
    for _,k in ipairs(targets) do include(k) end
    local i=1
    while i<=#queue do
        local k=queue[i]
        if not blocked[k] then
            for _,r in ipairs(t.inputs[k] or {}) do
                include(r[2],r)
                if r[3] and r[3]~=r[2] then include(r[3],r) end
            end
        end
        if i%64==0 then pulse() end
        i=i+1
    end
    return users
end

return function(t,ids,seeds,blocked,native,level,cap,pulse,plans)
    local goals,targets={},{}
    for name,d in pairs(plans) do
        local f=d.feasibility
        if f and not f.impossible and not d.manual and not d.shared and not d.rejected
            and d.ready>0 and d.remaining>d.ready and f.minimumCap and f.minimumCap>cap
            and f.forecastLevel>level and ids[name] then
            goals[ids[name]]=f
            targets[#targets+1]=ids[name]
        end
    end
    if #targets==0 then return end
    table.sort(targets)
    local users=dependencies(t,targets,blocked,pulse)
    local cache={}
    local function admitted(at)
        if cache[at] then return cache[at] end
        local states,queue,found={},{},{}
        local function relax(k,lv,plus)
            if goals[k] then found[k]=true end
            if plus>cap then return end
            local s=states[k]
            if not s then s={level=lv,plus=plus};states[k]=s
            elseif s.level<=lv and s.plus<=plus then return
            else s.level,s.plus=math.min(lv,s.level),math.min(plus,s.plus) end
            if not s.queued then queue[#queue+1]=k;s.queued=true end
        end
        for k,s in pairs(seeds) do
            if users[k] and s.cap<=cap then
                relax(k,native[k] and math.min(s.level,at) or s.level,s.plus)
            end
        end
        local i,work=1,0
        while i<=#queue do
            local k=queue[i]
            states[k].queued=nil
            for _,r in ipairs(users[k]) do
                local x,y=states[r[2]],states[r[3]]
                if not r[3] then relax(r[1],x.level,x.plus)
                elseif x and y then relax(r[1],at,math.min(t.caps[r[1]],graph.plus(x,y,level))) end
                work=work+1
                if work%256==0 then pulse() end
            end
            i=i+1
        end
        cache[at]=found
        return found
    end
    for _,k in ipairs(targets) do
        local f=goals[k]
        local lo,hi=level,f.forecastLevel-1
        if admitted(lo)[k] then
            while lo<hi do
                local mid=(lo+hi+1)//2
                if admitted(mid)[k] then lo=mid else hi=mid-1 end
            end
            f.latestTrainingLevel=lo
        end
    end
end
