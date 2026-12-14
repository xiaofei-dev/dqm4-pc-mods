-- Expand named ingredients across the entire forest before spending a
-- single flexible pair. Price again when a species runs out: the next
-- request may have to manufacture it, even for a previously trivial pair.
local graph=require("species_route_graph")
local family=graph.familySlot
local INF=math.huge

local function forest(c,roots,variant,leaf,join,tick)
    local lineage=c.g.lineage or {}
    local stock,taken,queue,flex,trees={},{},{},{},{}
    local function nextFree(id)
        local pool=c.owned[id]
        if not pool then return end
        local i=stock[id] or 1
        while pool[i] and taken[pool[i].id] do i=i+1 end
        stock[id]=i
        return pool[i]
    end
    local function enqueue(id,parent)
        local node={id=id,parent=parent}
        queue[#queue+1]=node
        return node
    end
    for i,id in ipairs(roots) do trees[i]=enqueue(id) end
    local costs,path={},{}
    local function price(id)
        if family(id) or nextFree(id) then return 1 end
        if path[id] then return INF end
        if costs[id] then return costs[id] end
        path[id]=true
        local v=INF
        if lineage[id] and c.direct[id] then v=2 end
        if v>2 then
            for _,r in ipairs(c.rules[id] or {}) do
                tick()
                if r[2] and not r.promotion and r[1]~=id and r[2]~=id then
                    v=math.min(v,price(r[1])+price(r[2]))
                    if v==2 then break end
                end
            end
        end
        path[id]=nil
        if v<INF then costs[id]=v end
        return v
    end
    local population=#roots
    local pos=1
    while pos<=#queue do
        tick()
        local n=queue[pos]
        pos=pos+1
        local id=n.id
        local m=nextFree(id)
        if m then
            n.uid=m.id
            taken[m.id]=true
            if not nextFree(id) then costs={} end
        elseif family(id) then
            flex[#flex+1]=n
        else
            local a=n.parent
            while a do if a.id==id then return end;a=a.parent end
            population=population+1
            if population>c.population then return end
            local best,rule=INF
            for _,r in ipairs(c.rules[id] or {}) do
                if r[2] and not r.promotion and r[1]~=id and r[2]~=id and not (family(r[1]) and family(r[2])) then
                    local v=price(r[1])+price(r[2])
                    if v<best or (v==best and variant==2) then best,rule=v,r end
                end
            end
            if c.direct[id] and (not rule or best==INF or (lineage[id] and (best>2 or variant~=3))) then
                flex[#flex+1]=n
            elseif rule and best<INF then
                n.rule=rule
                n.x,n.y=enqueue(rule[1],n),enqueue(rule[2],n)
            else return end
        end
    end

    -- Running out of current pairs need not mean that a species is
    -- exhausted. Try one extra generation using another fixed recipe.
    local function bridge(n,r,side)
        local held={}
        for _,alias in ipairs(c.rules[r[side]] or {}) do
            for _,m in ipairs(c.owned[alias[1]] or {}) do
                if not taken[m.id] and m.kind~=n.id then held[#held+1]=m end
            end
        end
        if #held==0 then return end
        for _,alias in ipairs(c.rules[r[3-side]] or {}) do
            local id=alias[1]
            for _,o in ipairs(id~=n.id and c.direct[id] or {}) do
                tick()
                if not taken[o.a] and not taken[o.b] then
                    for _,m in ipairs(held) do
                        if m.id~=o.a and m.id~=o.b then
                            n.x,n.y,n.rule={id=m.kind,uid=m.id},{id=id,offer=o},r
                            if side==2 then n.x,n.y=n.y,n.x end
                            taken[m.id],taken[o.a],taken[o.b]=true,true,true
                            population=population+1
                            return true
                        end
                    end
                end
            end
        end
    end
    local function expand(n)
        if family(n.id) or n.rebuilt or population>=c.population then return false end
        local function input(id)
            if family(id) or id==n.id then return end
            local m=nextFree(id)
            if m then return {id=id,uid=m.id} end
            for _,o in ipairs(c.direct[id] or {}) do
                tick()
                if not taken[o.a] and not taken[o.b] then return {id=id,parent=n,rebuilt=true} end
            end
        end
        for _,r in ipairs(c.rules[n.id] or {}) do
            if r[2] and not r.promotion then
                local a,b=input(r[1]),input(r[2])
                if a and b and not (a.uid and b.uid) then
                    n.x,n.y,n.rule=a,b,r
                    for _,child in ipairs({a,b}) do
                        if child.uid then taken[child.uid]=true
                        else
                            population=population+1
                            flex[#flex+1]=child
                        end
                    end
                    return true
                end
            end
        end
        -- If both categories exist but the right grade is exhausted,
        -- make that grade first using a different pair. Keep the other
        -- parent and verify the predicted child again when binding.
        if lineage[n.id] then
            for _,r in ipairs(c.rules[n.id] or {}) do
                if not r.promotion and family(r[1]) and family(r[2]) then
                    if bridge(n,r,1) or bridge(n,r,2) then return true end
                end
            end
        end
        return false
    end
    -- Use actual native offers as two-person domains. A family alias
    -- contributes just one member. Narrowest remaining domain goes first.
    local function choose(n,limit)
        local count,opt,score=0,nil,INF
        local function rank(uid)
            local m=c.live[uid]
            return (c.g.rank[m.kind] or 0)*16+math.max(0,8-#(c.owned[m.kind] or {}))
        end
        if family(n.id) then
            for _,r in ipairs(c.rules[n.id] or {}) do
                tick()
                for _,m in ipairs(c.owned[r[1]] or {}) do
                    if not taken[m.id] and m.kind~=n.parent.id then
                        count=count+1
                        if count>=limit then return count end
                        local q=rank(m.id)
                        if q<score then opt,score=m,q end
                    end
                end
            end
        else
            for _,o in ipairs(c.direct[n.id] or {}) do
                tick()
                if not taken[o.a] and not taken[o.b] then
                    count=count+1
                    if count>=limit then return count end
                    local q=rank(o.a)+rank(o.b)
                    if q<score then opt,score=o,q end
                end
            end
        end
        return count,opt
    end
    while #flex>0 do
        local count,chosen,opt=INF
        for i,n in ipairs(flex) do
            local total,o=choose(n,count)
            if total==0 then chosen,opt=i,nil;break end
            if total<count then count,chosen,opt=total,i,o end
        end
        local n=table.remove(flex,chosen)
        if not opt then
            if not expand(n) then return end
        elseif opt.a then
            taken[opt.a],taken[opt.b],n.offer=true,true,opt
        else
            taken[opt.id],n.uid,n.id=true,opt.id,opt.kind
        end
    end
    local function bind(n)
        if n.uid then return leaf(c,{id=n.id,uid=n.uid},{[n.uid]=true},0) end
        local o=n.offer
        if not o then
            local x,y=n.x.uid,n.y.uid
            if x and y and c.eligible[x] and c.eligible[y] then
                for _,v in ipairs(c.direct[n.id] or {}) do
                    tick()
                    if (v.a==x and v.b==y) or (v.a==y and v.b==x) then o=v;break end
                end
            end
        end
        if o then return leaf(c,{id=n.id,offer=o},{[o.a]=true,[o.b]=true},1) end
        local a,b=bind(n.x),bind(n.y)
        local result={}
        if a and b and join(c,n.id,a,b,result,1,n.rule) then return result[1] end
    end
    local plans={}
    for i,t in ipairs(trees) do
        plans[i]=bind(t)
        if not plans[i] then return end
    end
    return plans
end

local function coverage(plan)
    local n=0
    for _,d in pairs(plan.goals) do if not d.manual and d.missing==0 then n=n+1 end end
    return n
end

return function(c,goals,best,schedule,leaf,join,old,resume)
    local high=coverage(best)
    if high>=#goals then return best end
    local owned=c.owned
    local function reset()
        c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
    end
    local function try(ids,plans)
        if not plans then return end
        local order,selected={},{}
        for i,id in ipairs(ids) do
            selected[id]=true
            order[i]={id=id,plan=plans[i],fixed=true}
        end
        for _,g in ipairs(goals) do if not selected[g.id] then order[#order+1]=g end end
        local candidate=schedule(order)
        reset()
        local n=coverage(candidate)
        local preference=c.preference and c.preference(candidate,best) or 0
        if preference>0 then
            best,high=candidate,n
        elseif preference==0 and n>high then
            for id,d in pairs(best.goals) do
                local nextGoal=candidate.goals[id]
                if d.missing==0 and (not nextGoal or nextGoal.missing>0 or (not d.manual and nextGoal.manual)) then return end
            end
            best,high=candidate,n
        end
    end
    if old then
        local ids,plans,used={},{},{}
        for _,g in ipairs(goals) do
            local shape=old.plans[g.id]
            local plan=shape and resume(c,old,shape,used)
            if plan and plan.missing==0 then
                for uid in pairs(plan.used) do used[uid]=true end
                ids[#ids+1],plans[#plans+1]=g.id,plan
            end
        end
        if #ids>0 then try(ids,plans) end
    end
    -- Bounded supplementary search. A budget exit preserves the last
    -- fully scheduled incumbent and is never evidence of a shortage.
    local limit,work={},0
    local function tick()
        work=work+1
        if work%256==0 then
            c.pulse()
            if work>=900000 then error(limit,0) end
        end
    end
    -- Count a goal inside another recipe once. Test the reduced set
    -- first, then all other subsets if that particular recipe changes.
    local function explore()
        local embedded,roots={},{}
        local function mark(n)
            if n.offer then embedded[n.offer.child.species]=true
            elseif n.first then
                embedded[n.id]=true
                mark(n.first)
                mark(n.second)
            end
        end
        for _,g in ipairs(goals) do
            local n=g.plan.node
            if n.first then mark(n.first);mark(n.second) end
        end
        for _,g in ipairs(goals) do if not embedded[g.id] then roots[#roots+1]=g.id end end
        if high<#goals and #roots>0 and #roots<#goals then
            try(roots,forest(c,roots,1,leaf,join,tick))
        end
        for size=#goals,1,-1 do
            for mask=1,(1<<#goals)-1 do
                if high==#goals then return end
                local ids={}
                for i,g in ipairs(goals) do if mask & (1<<(i-1))~=0 then ids[#ids+1]=g.id end end
                if #ids==size then
                    for variant=1,3 do
                        local plans=forest(c,ids,variant,leaf,join,tick)
                        if plans then try(ids,plans);break end
                    end
                end
            end
        end
    end
    local ok,err=pcall(explore)
    if not ok and err~=limit then error(err,0) end
    return best
end
