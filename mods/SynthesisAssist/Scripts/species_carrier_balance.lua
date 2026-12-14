-- Before committing live grandparents, try the other legal pairings of
-- these same four individuals. Keep their allocation, never substitute a
-- forecast for a native offer, and never break an already born carrier.
local graph=require("species_route_graph")
return function(c,p,level,wanted,predict)
    if not level or c.cap>=100 then return p end
    local carriers=c.g.carriers
    local function forecast(n)
        if n.uid then return c.live[n.uid] end
        local a,b,id
        if n.offer then
            local o=n.offer
            a,b,id=c.live[o.a],c.live[o.b],o.child.species
        elseif n.first then
            a,b,id=forecast(n.first),forecast(n.second),n.id
        end
        if not a or not b then return end
        local plus=graph.plus(a,b,c.level)
        local slot=carriers[id]
        -- For future pairs use the lower inherited cap as an estimate.
        if slot then plus=math.min(graph.birth(c.g,slot[1],plus),graph.birth(c.g,slot[2],plus)) end
        return {level=level,plus=graph.birth(c.g,id,plus)}
    end
    local function risk(n,root)
        local a,b=forecast(n.first),forecast(n.second)
        if not a or not b then return end
        return math.max(a.plus,b.plus,root and 0 or graph.birth(c.g,n.id,graph.plus(a,b,c.level)))
    end
    local function pair(id,x,y)
        if not (x.uid and y.uid) then return {id=id,first=x,second=y,rule=c.rules[id][1]} end
        if c.eligible and not (c.eligible[x.uid] and c.eligible[y.uid]) then return end
        local best,low
        for i,o in ipairs(c.direct[id] or {}) do
            if i%256==0 then c.pulse() end
            if o.a==x.uid and o.b==y.uid or o.a==y.uid and o.b==x.uid then
                local v={id=id,offer=o}
                local plus=forecast(v).plus
                if not low or plus<low then best,low=v,plus end
            end
        end
        return best
    end
    local function regroup(n,root)
        local a,b=n.first,n.second
        if not carriers[a.id] or not carriers[b.id] or not (a.offer or b.offer) then return end
        local peak=risk(n,root)
        if not peak or peak<=c.cap then return end
        -- If one side already exists its pedigree cannot change. The
        -- other live pair may still offer a lower-capped intermediate.
        if a.uid or b.uid then
            local fixed,live=a.uid and a or b,a.uid and b or a
            local o=live.offer
            if wanted[o.child.species] then return end
            local choice=pair(live.id,{uid=o.a},{uid=o.b})
            if choice then
                local v={id=n.id,rule=n.rule,first=a.uid and fixed or choice,second=b.uid and fixed or choice}
                if risk(v,root)<=c.cap then return v,0 end
            end
            return
        end
        local pool={}
        local function split(slot)
            local o=slot.offer
            if o then
                if wanted[o.child.species] then return false end
                for _,uid in ipairs({o.a,o.b}) do pool[#pool+1]={uid=uid,id=c.live[uid].kind} end
            else
                pool[#pool+1]=slot.first
                pool[#pool+1]=slot.second
            end
            return true
        end
        if not split(a) or not split(b) then return end
        local old=(a.offer and 1 or 0)+(b.offer and 1 or 0)
        for _,r in ipairs(c.rules[n.id] or {}) do
            local taken={}
            local function take(kind)
                for i,v in ipairs(pool) do
                    if v.id==kind and not taken[i] then taken[i]=true;return v end
                end
            end
            local function build(id)
                local spec=carriers[id]
                if not spec then return end
                local x,y=take(spec[1]),take(spec[2])
                if x and y then return pair(id,x,y) end
            end
            local x,y=build(r[1]),build(r[2])
            if x and y then
                local v={id=n.id,first=x,second=y,rule=r}
                local delta=(x.offer and 1 or 0)+(y.offer and 1 or 0)-old
                if p.ready+delta>0 and risk(v,root)<=c.cap then return v,delta end
            end
        end
    end
    local function visit(n,root)
        if not n.first or n.trainPair or n.stalled then return end
        local v,d=regroup(n,root)
        if v then return v,d end
        local x,dx=visit(n.first,false)
        local y,dy=visit(n.second,false)
        if x or y then
            return {id=n.id,first=x or n.first,second=y or n.second,rule=n.rule},(dx or 0)+(dy or 0)
        end
    end
    local tree,d=visit(p.node,true)
    if tree and p.ready+d>0 and predict(c,tree) then
        return {node=tree,ready=p.ready+d,cost=p.cost,steps=p.steps,missing=0,key=p.key,used=p.used}
    end
    return p
end
