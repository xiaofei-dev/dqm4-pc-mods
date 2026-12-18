local grammar=require("species_route_graph")
local pedigree=require("species_pedigree")
local safety=require("parent_policy")
local prefs=require("synthesis_priorities")
local M={remember=pedigree.remember}
local function burden(snapshot,m)
    if not m then return 0 end
    local quota=snapshot.parentContext.quota or {}
    local terminal=snapshot.terminal or {}
    local n=0
    for _,s in ipairs(m.skills or {}) do
        local id=type(s)=="table" and s.id or s
        if quota[safety.key(snapshot.parentContext.policy,id)]==0 or terminal[id] then n=n+1 end
    end
    return n
end
local function copy(t)
    local r={}
    for k,v in pairs(t) do r[k]=v end
    return r
end
local function add(t,k,v)
    local a=t[k]
    if not a then a={};t[k]=a end
    a[#a+1]=v
end

-- Raise only the future parent(s). Two actual parents may receive a training
-- instruction, but only their native preview can authorize their birth.
local function gateLevel(c,id,x,y,livePair)
    local gate=c.g.gates and c.g.gates[id]
    if not gate or x.kind~=gate[1] or y.kind~=gate[1] or not (livePair or x.projected or y.projected) then return end
    local a,b={level=x.level,plus=x.plus},{level=y.level,plus=y.plus}
    local function gain(level)
        if livePair or x.projected then a.level=math.max(level,x.level) end
        if livePair or y.projected then b.level=math.max(level,y.level) end
        return grammar.plus(a,b,c.level)
    end
    if gain(c.level)>=gate[2] or gain(100)<gate[2] then return end
    local low,high=c.level+1,100
    while low<high do
        local mid=(low+high)//2
        if gain(mid)>=gate[2] then high=mid else low=mid+1 end
    end
    return low,gain(low)
end

local function breed(c,id,x,y,livePair)
    if c.cap and ((not x.unknownCap and x.plus>c.cap) or (not y.unknownCap and y.plus>c.cap)) then
        c.mayDiagnose=true
        return false
    end
    local plus=grammar.plus(x,y,c.level)
    local training
    if not c.g.carriers[id] and not grammar.permits(c.g,id,x.kind,y.kind,plus) then
        training,plus=gateLevel(c,id,x,y,livePair)
        if not training then return false end
        c.trainingPossible=true
        if not c.allowTraining then return false end
    end
    -- A future pedigree carrier can inherit its lower-ranked parent's
    -- ceiling. A live offer always uses its actual child's ceiling below.
    local slot=c.g.carriers[id]
    if c.balanceCarriers and slot then
        plus=math.min(grammar.birth(c.g,slot[1],plus),grammar.birth(c.g,slot[2],plus))
    end
    return {kind=id,level=c.level,plus=grammar.birth(c.g,id,plus),unknownCap=slot~=nil,
        projected=true,gateLevel=training,gateKind=training and x.kind}
end
local function predict(c,n)
    if n.model~=nil then return n.model end
    if n.missing or n.stalled then return end
    local v
    if n.uid then
        v=c.live[n.uid] or c.newborns[n.uid]
    elseif n.offer then
        local o=n.offer
        local p=grammar.plus(c.live[o.a],c.live[o.b],c.level)
        v={kind=o.child.species,level=c.level,plus=grammar.birth(c.g,o.child.species,p),projected=true}
    elseif n.first then
        local a,b=predict(c,n.first),predict(c,n.second)
        if a==false or b==false then return false end
        if a and b then
            v=breed(c,n.id,a,b,n.trainPair)
        end
    end
    n.model=v
    return v
end

-- All three splits of a four-grandparent recipe describe the same birth.
-- Keep the splits that use the most existing halves. A juvenile can fill a
-- slot in this forecast but cannot be offered as a live parent. Restrict
-- this search's grammar only; a later scan may find that the carrier is gone.
local function bindLineages(c,target,young)
    local rules=c.g.rules[target]
    if not rules then return end
    local function available(slot,n)
        local list=c.owned[slot]
        if not list then
            c.owned[slot]=young[slot]
        elseif n==2 and #list==1 and young[slot] and list~=young[slot] then
            -- A single adult cannot fill both sides of a repeated slot.
            c.owned[slot]={list[1],table.unpack(young[slot])}
        end
        return c.owned[slot] and #c.owned[slot]>=n and 1 or 0
    end
    local matches,best={},0
    for _,rule in ipairs(rules) do
        local a,b=rule[1],rule[2]
        if c.g.carriers[a] and c.g.carriers[b] then
            matches[rule]=available(a,1)+available(b,a==b and 2 or 1)
            best=math.max(best,matches[rule])
        end
    end
    if best==0 then return end
    if c.rules==c.g.rules then c.rules=copy(c.rules) end
    local keep={}
    for _,rule in ipairs(rules) do
        if not matches[rule] or matches[rule]==best then
            keep[#keep+1]=rule
            if matches[rule] then
                local need=rule[1]==rule[2] and 2 or 1
                for side=1,2 do
                    local slot=rule[side]
                    if c.owned[slot] and #c.owned[slot]>=need then c.rules[slot]={} end
                end
            end
        end
    end
    if #keep<#rules then c.rules[target]=keep end
end

-- Species are addressed by live IDs. The grammar supplies future ingredients;
-- only actual offers from this search may be turned into executable rows.
local function context(scan,offers,graph,rejected,targets,diagnostic,occupied,forecastLevels)
    local c={g=graph,live={},owned={},direct={},groups={},excluded={},registered=scan.raw.registered or {},
        pulse=scan.input.pulse or function() end, priorities=scan.input.priorities,stock={},draws={}}
    local filter=scan.input.parentContext
    c.level,c.newborns=filter.policy.minLevel or 10,{}
    local relaxed=diagnostic or filter.policy.wantedIgnoreLimits
    local policy=relaxed and (filter.routePolicy or safety.routePolicy(filter.policy)) or filter.policy
    c.policy,c.quota=policy,filter.quota
    c.cap=not relaxed and safety.effectiveMax(policy) or nil
    c.rules=graph.rules
    local ancestry=scan.raw.pedigree or pedigree.known(scan.raw)
    c.scan,c.ancestry,c.diagnostic=scan,ancestry,diagnostic
    c.excludedCounts={}
    local young={}
    for _,m in ipairs(scan.raw.monsters) do
        if m.level<c.level or (c.cap and m.plus>c.cap) then c.mayDiagnose=true end
        c.live[m.id]=m
        c.stock[m.kind]=(c.stock[m.kind] or 0)+1
        local train=m
        -- Forecast a low-level ingredient without changing its real level or
        -- making it eligible for a live pair. inspectRoute pauses this tree.
        if (diagnostic or forecastLevels) and m.level<c.level then
            train=setmetatable({level=filter.policy.minLevel or 10},{__index=m})
        end
        if safety.eligible(train,policy,filter.quota) and not occupied[m.id] and not (filter.blocked and filter.blocked[m.id]) then
            add(c.owned,m.kind,m)
            local parents=ancestry[m.id]
            if parents then
                local carrier=grammar.carrier(parents[1],parents[2])
                if graph.carriers[carrier] then add(c.owned,carrier,m) end
            end
        else
            local reason=occupied[m.id] and "allocated" or filter.blocked and filter.blocked[m.id] and "locked"
                or not safety.flags(train,policy) and "protected"
                or m.level<c.level and "training"
                or not safety.structural(train,policy) and "filter" or "reserve"
            c.excluded[m.kind]=c.excluded[m.kind] or {}
            c.excluded[m.kind][reason]=true
            local counts=c.excludedCounts[m.kind] or {}
            counts[reason]=(counts[reason] or 0)+1
            c.excludedCounts[m.kind]=counts
            if reason=="training" then
                c.lowTraining=true
                local p=ancestry[m.id]
                if safety.eligible(setmetatable({level=c.level},{__index=m}),policy,filter.quota) then
                    add(young,m.kind,m)
                    if p and p[1] and p[2] then add(young,grammar.carrier(p[1],p[2]),m) end
                end
            end
        end
    end
    -- A finished half of a selected recipe is not an ordinary copy.
    -- Keep a scarce carrier available to its own final cross even if a
    -- different goal could immediately consume it by species alone.
    local exclusive={}
    if not scan.onlyPairs and not scan.resume then
        local visited={}
        local function protect(target,deep)
            if deep and visited[target] then return end
            if deep then visited[target]=true end
            -- Direct S recipes also reuse a living half. Only a selected X
            -- extends this search to every named ingredient below it.
            bindLineages(c,target,young)
            for _,rule in ipairs(c.rules[target] or {}) do
                if graph.carriers[rule[1]] and graph.carriers[rule[2]] then
                    for side=1,2 do
                        local slot=rule[side]
                        local carriers=c.owned[slot]
                        if carriers and #carriers<=(rule[1]==rule[2] and 2 or 1) then
                            for _,m in ipairs(carriers) do
                                exclusive[m.id]=exclusive[m.id] or {}
                                exclusive[m.id][target]=true
                            end
                        end
                    end
                end
                -- Follow named ingredients to nested four-way recipes.
                -- An existing ingredient cuts off its entire earlier branch.
                if deep and rule[2] then
                    for side=1,2 do
                        local slot=rule[side]
                        -- A named material that just hatched also cuts off
                        -- the branch that produced it. Keep the adult pool
                        -- preferred when another copy is ready for use.
                        if not c.owned[slot] and young[slot] then c.owned[slot]=young[slot] end
                        if not c.owned[slot] and not grammar.familySlot(slot) then protect(slot,true) end
                    end
                end
            end
        end
        for _,id in ipairs(targets) do protect(id,policy.xGoals and policy.xGoals[id]) end
        for uid in pairs(exclusive) do
            local kind=c.live[uid].kind
            local list=c.owned[kind] or {}
            for i,m in ipairs(list) do
                if m.id==uid then table.remove(list,i);break end
            end
            if #list==0 then c.owned[kind]=nil end
        end
    end
    -- Cleanup still sees every native offer. Only index births usable in a
    -- target's ancestry here, including every permitted member of a family.
    local needed,queue,carrierByKind={},{},{}
    local function enqueue(id)
        if id and not needed[id] then needed[id]=true;queue[#queue+1]=id end
    end
    for _,id in ipairs(targets) do enqueue(id) end
    local i=1
    while i<=#queue do
        if i%64==0 then c.pulse() end
        local id=queue[i]
        for _,r in ipairs(c.rules[id] or {}) do enqueue(r[1]);enqueue(r[2]) end
        local ab=graph.carriers[id]
        -- A filled lineage needs neither its grandparents nor a fresh
        -- native cross. The same pair can still offer a different goal.
        if ab and c.rules[id]==graph.rules[id] then
            local a,b=ab[1],ab[2]
            carrierByKind[a]=carrierByKind[a] or {}
            carrierByKind[b]=carrierByKind[b] or {}
            carrierByKind[a][b],carrierByKind[b][a]=id,id
        end
        i=i+1
    end
    local ordinary,extra=#offers,scan.buildSpecies and scan.buildExtras or {}
    for i=1,ordinary+#extra do
        local e=offers[i] or extra[i-ordinary]
        if i%32==0 then c.pulse() end
        local numeric=e.routeOnly and e.routeReason~="unlock"
        if numeric and not relaxed then c.mayDiagnose=true end
        local a,b=c.live[e.a],c.live[e.b]
        if a and b and not occupied[e.a] and not occupied[e.b] and (not numeric or relaxed) then
            local carriers=carrierByKind[a.kind]
            local left,right=exclusive[e.a],exclusive[e.b]
            local k=not left and not right and carriers and carriers[b.kind]
            local denied=rejected and rejected[e.a] and rejected[e.a][e.b]
            for _,child in ipairs(e.children) do
                local kind=child.species
                local born=needed[kind] and kind~=a.kind and kind~=b.kind
                    and (not left or left[kind]) and (not right or right[kind])
                if (born or k) and not (denied and denied[kind]) then
                    local option={a=e.a,b=e.b,child=child,edge=e}
                    if born then add(c.direct,kind,option) end
                    if k then add(c.direct,k,option) end
                end
            end
        end
    end
    -- A pedigree child must breed once more. Rebuilding a blocked
    -- pedigree with the same protected talents can repeat forever.
    -- Prefer lighter copies for that slot, retaining native offer order
    -- on ties. No ordinary species priorities or reserves are changed.
    local weight={}
    for uid,m in pairs(c.live) do weight[uid]=burden(scan.input,m) end
    for id,list in pairs(c.owned) do
        local carrier=graph.carriers[id] or carrierByKind[id]
        table.sort(list,function(a,b)
            if carrier and weight[a.id]~=weight[b.id] then return weight[a.id]<weight[b.id] end
            return a.level>b.level or (a.level==b.level and a.id<b.id)
        end)
    end
    for id,list in pairs(c.direct) do
        if not graph.carriers[id] and policy.xGoals and next(policy.xGoals) and #list>1 then
            -- Stable partition also covers sparse native offers, which
            -- have no talent score until the pair is actually previewed.
            local safe,exceptional={},{}
            for _,o in ipairs(list) do
                local group=o.edge.xOnly and exceptional or safe
                group[#group+1]=o
            end
            for i,o in ipairs(exceptional) do safe[#safe+1]=o end
            c.direct[id]=safe
        elseif graph.carriers[id] and #list>1 then
            -- A failed inheritance belongs to one pair and one child.
            -- Try another pair of actual grandparents before spending
            -- every retry on the same two adults' remaining offspring.
            for i,o in ipairs(list) do
                local failed=rejected and rejected[o.a] and rejected[o.a][o.b]
                local retries=0
                if failed then for _ in pairs(failed) do retries=retries+1 end end
                o.retries,o.load,o.order=retries,weight[o.a]+weight[o.b],i
            end
            table.sort(list,function(a,b)
                if a.retries~=b.retries then return a.retries<b.retries end
                return a.load<b.load or a.load==b.load and a.order<b.order
            end)
        end
    end
    return c
end

local function missingCost(g,id)
    -- A missing low-tier ingredient is preferable to a missing high-tier
    -- intermediate. All real, fully sourced routes beat missing material.
    return 100000+(g.rank[id] or 1)*100
end
local function result(node,used,cost,steps,missing,ready)
    return {node=node,used=used,cost=cost,steps=steps,missing=missing,ready=ready}
end
local ranking=require("species_order")
local improves,better,insert=ranking.improves,ranking.better,ranking.insert
-- All options for an ordinary intermediate produce the very same species.
-- Their discovery, grade and diversity values are identical. Classify by
-- inherited-talent value and remaining native alternatives just once so we
-- can find another legal pair cheaply as siblings reserve individual parents.
local function optionGroups(c,opts)
    local ready=c.groups[opts]
    if ready then return ready end
    if c.lean then
        local groups={opts}
        c.groups[opts]=groups
        return groups
    end
    local byScore,groups,parts={},{},{}
    for i,o in ipairs(opts) do
        if i%48==0 then c.pulse() end
        for j,key in ipairs(prefs.additive) do parts[j]=prefs.value(o.edge,o.child,key) end
        parts[#prefs.additive+1]=#o.edge.children
        parts[#prefs.additive+2]=o.edge.xOnly and 1 or 0
        local sig=table.concat(parts,"/")
        local bucket=byScore[sig]
        if not bucket then bucket={};byScore[sig]=bucket;groups[#groups+1]=bucket end
        bucket[#bucket+1]=o
    end
    table.sort(groups,function(x,y)
        local a,b=x[1],y[1]
        if a.edge.xOnly~=b.edge.xOnly then return not a.edge.xOnly end
        if prefs.precedes(a.child,b.child,c.draws,c.registered,c.stock,a.edge,c.priorities,b.edge) then return true end
        if prefs.precedes(b.child,a.child,c.draws,c.registered,c.stock,b.edge,c.priorities,a.edge) then return false end
        return #a.edge.children<#b.edge.children
    end)
    c.groups[opts]=groups
    return groups
end
-- In a priority bucket, consecutive native offers often share a parent.
-- The run is independent of the current reservations and ends before the
-- first offer that could still be accepted when that parent is occupied.
local function afterParent(c,bucket,start,side)
    local jumps=bucket.parentRuns and bucket.parentRuns[side]
    if jumps and jumps[start] then return jumps[start] end
    local uid=bucket[start][side]
    local i=start+1
    while bucket[i] and (bucket[i].a==uid or bucket[i].b==uid) do
        if i%128==0 then c.pulse() end
        i=i+1
    end
    if i-start>=3 then
        if not bucket.parentRuns then bucket.parentRuns={a={},b={}} end
        bucket.parentRuns[side][start]=i
    end
    return i
end

local function choice(c,id,used,avoided)
    local opts=c.direct[id]
    if not opts then return end
    if not c.g.carriers[id] then
        for _,bucket in ipairs(optionGroups(c,opts)) do
            local i,checks=1,0
            while i<=#bucket do
                checks=checks+1
                if checks%128==0 then c.pulse() end
                local o=bucket[i]
                if used[o.a] then i=afterParent(c,bucket,i,"a")
                elseif used[o.b] then i=afterParent(c,bucket,i,"b")
                elseif not avoided[o] then return o
                else i=i+1 end
            end
        end
        return
    end
    local best
    for i,o in ipairs(opts or {}) do
        if i%128==0 then c.pulse() end
        if best and o.load and (o.retries~=best.retries or o.load>best.load) then break end
        if not used[o.a] and not used[o.b] and not avoided[o] then
            if not best or prefs.precedes(o.child,best.child,c.draws,c.registered,c.stock,o.edge,c.priorities,best.edge)
                or (not prefs.precedes(best.child,o.child,c.draws,c.registered,c.stock,best.edge,c.priorities,o.edge)
                    and #o.edge.children<#best.edge.children) then best=o end
        end
    end
    return best
end

-- Keep several *different sets of individuals* per intermediate. A locally
-- cheapest pair can be the only source of an ingredient on the other side.
-- Reuse the complete plans across the selected goals. Only the leaves ever
-- contain a native offer; the inner nodes describe later searches.
local disjoint=ranking.disjoint
local function contains(n,id)
    if n.id==id then return true end
    return n.first and (contains(n.first,id) or contains(n.second,id))
end
local function key(c,used)
    local ids={}
    for uid in pairs(used) do ids[#ids+1]=c.token[uid] or uid end
    table.sort(ids)
    return table.concat(ids,",")
end
local function leaf(c,node,used,cost)
    local p=result(node,used,cost,cost,0,cost)
    p.key=key(c,used)
    return p
end
local function gap(c,id)
    if c.g.carriers[id] then
        local r=(c.rules[id] or {})[1]
        if not r then return end
        local a,b=gap(c,r[1]),gap(c,r[2])
        if not a or not b then return end
        local p=result({id=id,first=a.node,second=b.node},{},1+a.cost+b.cost,1,2,0)
        p.key=""
        return p
    end
    if not c.g.rank[id] then return end
    local p=result({id=id,missing=true},{},missingCost(c.g,id),0,1,0)
    p.key=""
    return p
end
local function join(c,out,a,b,list,width,rule,independent)
    c.work=c.work+1
    if c.work%128==0 then c.pulse() end
    local x,y=a.node,b.node
    -- A gated live pair may be held for training. Only an offer node
    -- contributes a row to the executable batch.
    local trainPair=x.uid and y.uid and c.eligible[x.uid] and c.eligible[y.uid]
    if trainPair then
        if x.uid==y.uid or not gateLevel(c,out,c.live[x.uid],c.live[y.uid],true) then return false end
        c.trainingPossible=true
        if not c.allowTraining then return false end
    end
    local cost,missing,ready=a.cost+b.cost+1,a.missing+b.missing,a.ready+b.ready
    if #list>=width and not improves(missing,ready,cost,list[width]) then return false end
    if (not independent and not disjoint(a.used,b.used)) or contains(x,out) or contains(y,out) then return false end
    local node={id=out,first=x,second=y,rule=rule,trainPair=trainPair}
    if (c.g.gates or c.cap) and predict(c,node)==false then return false end
    local used=copy(a.used)
    for uid in pairs(b.used) do used[uid]=true end
    local p=result(node,used,cost,a.steps+b.steps+1,missing,ready)
    p.key=key(c,used)
    return insert(list,p,width)
end

-- Evaluate every reachable production, including all family alternatives
-- and the three possible pairings of four grandparents. Revisit a parent
-- production when either ingredient gains a new allocation, even if its
-- minimum synthesis count did not change. The bounded lists prevent a large
-- paddock from materialising a Cartesian product of entire family trees.
local function prepare(c,targets)
    c.work,c.token,c.full=0,{},{}
    local width=12
    c.width=width
    local n=0
    for uid in pairs(c.live) do n=n+1;c.token[uid]=tostring(n) end
    local order,seen,parents={},{},{}
    local function visit(id)
        if seen[id] then return end
        seen[id]=true
        for _,r in ipairs(c.rules[id] or {}) do
            for _,input in ipairs(r) do
                add(parents,input,id)
                visit(input)
            end
        end
        order[#order+1]=id
        if #order%64==0 then c.pulse() end
    end
    for _,id in ipairs(targets) do visit(id) end
    c.costParents=parents
    local pending={}
    for _,id in ipairs(order) do
        pending[id]=true
        local list={}
        c.full[id]=list
        for _,m in ipairs(c.owned[id] or {}) do
            insert(list,leaf(c,{id=id,uid=m.id},{[m.id]=true},0),width)
            if #list==width then break end
        end
        local opts=c.direct[id]
        if opts and #list<width then
            -- Different children of the same ancestry represent the same
            -- expenditure. Keep the priority winner for each actual pair.
            if c.g.carriers[id] then
                local avoid={}
                while #list<width do
                    local o=choice(c,id,{},avoid)
                    if not o then break end
                    avoid[o]=true
                    insert(list,leaf(c,{id=id,offer=o},{[o.a]=true,[o.b]=true},1),width)
                end
            else
                for _,group in ipairs(optionGroups(c,opts)) do
                    for _,o in ipairs(group) do
                        insert(list,leaf(c,{id=id,offer=o},{[o.a]=true,[o.b]=true},1),width)
                        if #list==width then break end
                    end
                    if #list==width then break end
                end
            end
        end
    end
    local cursor=1
    while cursor<=#order do
        local id=order[cursor];cursor=cursor+1
        pending[id]=nil
        if cursor%16==0 then c.pulse() end
        local list,changed=c.full[id],false
        for _,r in ipairs(c.rules[id] or {}) do
            local left,right=c.full[r[1]],c.full[r[2]]
            if not right then
                for _,p in ipairs(left) do
                    if insert(list,p,width) then changed=true end
                end
            elseif #left>0 and #right>0 and (#list<width or list[width].cost>=left[1].cost+right[1].cost+1) then
                for _,a in ipairs(left) do
                    if #list==width and a.cost+right[1].cost+1>list[width].cost then break end
                    -- All prepared plans have zero missing leaves. At equal
                    -- cost, right[1] has the most ready births. If even that
                    -- cannot improve a full list, skip the entire tie. Gated
                    -- pairs must still check training before comparing cost.
                    local worst=list[width]
                    local initial=right[1]
                    if worst and a.cost+initial.cost+1==worst.cost and a.ready+initial.ready<=worst.ready
                        and not (c.g.gates and c.g.gates[id]) then
                        local n=#right
                        while right[n].cost~=initial.cost do n=n-1 end
                        -- At most width (12) joins. Preserve the pulse boundary.
                        local nextPulse=128-c.work%128
                        if nextPulse<=n then
                            c.work=c.work+nextPulse
                            c.pulse()
                            n=n-nextPulse
                        end
                        c.work=c.work+n
                    else
                        for _,b in ipairs(right) do
                            if #list==width and a.cost+b.cost+1>list[width].cost then break end
                            if join(c,id,a,b,list,width,r) then changed=true end
                        end
                    end
                end
            end
        end
        if changed then
            for _,parent in ipairs(parents[id] or {}) do
                if not pending[parent] then pending[parent]=true;order[#order+1]=parent end
            end
        end
    end
end

-- For incomplete routes expand concrete ingredients recursively. Collapse
-- a wholly unsourced subtree to the missing species, but retain every
-- grounded step on its sibling. An empty pedigree slot still needs both
-- grandparents. Missing items never become executable offers.
local function reallocate(c,node,busy)
    local id=node.id
    if node.missing then return gap(c,id) end
    if node.uid then
        for _,m in ipairs(c.owned[id] or {}) do
            if not busy[m.id] then return leaf(c,{id=id,uid=m.id,future=m.future},{[m.id]=true},0) end
        end
    elseif node.offer then
        local o=choice(c,id,busy,{})
        if o then return leaf(c,{id=id,offer=o},{[o.a]=true,[o.b]=true},1) end
    elseif node.first then
        local a=reallocate(c,node.first,busy)
        if not a then return end
        local taken=copy(busy)
        for uid in pairs(a.used) do taken[uid]=true end
        local b=reallocate(c,node.second,taken)
        if not b then return end
        local list={}
        join(c,id,a,b,list,1,node.rule)
        return list[1]
    end
end

-- A narrow candidate list is useful for the common case but cannot prove a
-- shortage. Search the reverse grammar again with a shared inventory. Costs
-- count original individuals, so a completed tree with N leaves needs N-1
-- births. Ignoring duplicate UIDs here gives an admissible lower bound.
local function bounds(c,excluded)
    if c.population<=63 then
        return require("species_route_bounds")(c)
    end
    local costs=require("route_costs").solve(c,excluded)
    if excluded then return costs end
    c.bounds=costs
end

-- Resolve recipe structure before assigning individuals. In particular,
-- "any dragon" stays a domain of IDs until the named parents and the scarce
-- native pairs in *both* branches are known. A failed binding can reopen a
-- recipe at any depth, including one omitted from the fast pass.
local function searchAssignments(c,targets,blocked,total,available,retry,clock,blockedMask,bound,alternatives)
    local any,later,live=table.unpack(bound)
    local function tick()
        if c.visits>=clock.stop then coroutine.yield(false) end
        c.visits=c.visits+1
        if c.visits%128==0 then coroutine.yield(true) end
    end
    -- Preserve the exact visit allowance and pulse sequence, including a
    -- suspension in the middle of a previously proved dead end.
    local function skip(count)
        while count>0 do
            if c.visits>=clock.stop then coroutine.yield(false) end
            local step=math.min(count,clock.stop-c.visits,128-c.visits%128)
            count=count-step
            c.visits=c.visits+step
            if c.visits%128==0 then coroutine.yield(true) end
        end
    end
    -- Domains are shared across goals. A family can select a concrete
    -- living member directly; recipe alternatives remain separate.
    local function stock(id,mode)
        local bank=c.domains[mode]
        if bank[id] then return bank[id] end
        local list={}
        local function members(kind)
            for _,m in ipairs(c.owned[kind] or {}) do
                if not m.future and (mode==1 or (mode==3)==(c.eligible[m.id]==true)) then
                    list[#list+1]={id=kind,uid=m.id}
                end
            end
        end
        members(id)
        if not c.g.rank[id] and not c.g.carriers[id] then
            for _,r in ipairs(c.rules[id] or {}) do if not r[2] then members(r[1]) end end
        end
        bank[id]=list
        return list
    end
    local function options(id,mode)
        local bank=alternatives[mode]
        if bank[id] then return bank[id] end
        local list={}
        local function push(cost,a,b,x,y,domain)
            if domain and bound~=c.bounds then
                -- Retain the original order and width of each surviving domain.
                -- The binder still has to check conflicts between siblings.
                local available=false
                for _,v in ipairs(domain) do
                    if not blocked[v.uid or v.a] and not (v.b and blocked[v.b]) then
                        available=true
                        break
                    end
                end
                if not available then return end
            end
            local mask=0
            if c.must then
                if domain then
                    mask=-1
                    for _,v in ipairs(domain) do
                        mask=mask & (c.parentBits[v.uid or v.a] | (v.b and c.parentBits[v.b] or 0))
                        if mask==0 then break end
                    end
                elseif b and c.must[x][a] & c.must[y][b]~=0 then return end
            end
            list[#list+1]={cost=cost,a=a,b=b,x=x,y=y,domain=domain,mask=mask,order=#list+1}
        end
        local choices=stock(id,mode)
        if #choices>0 then push(1,nil,nil,nil,nil,choices) end
        if mode~=3 then
            if c.direct[id] then push(2,nil,nil,nil,nil,c.direct[id]) end
            for _,r in ipairs(c.rules[id] or {}) do
                local a,b=r[1],r[2]
                if r.promotion then
                    -- Conditional family promotions are explored by prepare.
                elseif not b then
                    -- An alias contributes no birth. Stock is already in
                    -- the combined domain above. Only expand its births.
                    if later[a] then push(later[a],a,nil,2) end
                else
                    if later[a] and any[b] then push(later[a]+any[b],a,b,2,1) end
                    if live[a] and later[b] then push(1+later[b],a,b,3,2) end
                end
            end
        end
        table.sort(list,function(a,b) return a.cost<b.cost or (a.cost==b.cost and a.order<b.order) end)
        bank[id]=list
        return list
    end
    local used,slots,roots={},{},{}
    for uid in pairs(blocked) do used[uid]=0 end
    -- Smallest domains first. Identical requests take ascending indices
    -- so permuting identical copies never grows the search factorially.
    local floor,floorOwner={},{}
    -- A rejected future birth depends only on the individuals below that birth.
    -- Changing a parent on an unrelated branch cannot fix its rank or plus gate.
    local function validationConflict(q)
        if q.domain then return q.assignmentBit end
        local mask=validationConflict(q.first)
        return q.second and (mask | validationConflict(q.second)) or mask
    end
    local function valid(q)
        if q.domain then
            local v=q.value
            if v.uid then return c.live[v.uid] end
            if q.lastChoice~=v then
                q.lastChoice=v
                q.lastBirth=predict(c,{id=q.id,offer=v})
            end
            return q.lastBirth
        end
        local a,invalid=valid(q.first)
        if not q.second or not a then return a,invalid end
        local b,other=valid(q.second)
        if not b then return false,other end
        -- The same concrete operands have the same projected birth in this scan.
        if q.validLeft~=a or q.validRight~=b then
            q.validLeft,q.validRight=a,b
            q.validBirth=breed(c,q.id,a,b)
        end
        if q.validBirth then return q.validBirth end
        return false,q
    end
    -- A dead end caused entirely by earlier parents cannot be repaired by
    -- trying a different individual in the current slot. Each occupied UID
    -- points to the slot that selected it; fixed exclusions have owner 0.
    local deepest
    local function assign(i,track)
        if i>deepest then deepest=i end
        if i>#slots then
            if c.g.gates or c.cap then
                for _,root in ipairs(roots) do
                    local model,failed=valid(root)
                    if not model then return track and failed and validationConflict(failed) or -1 end
                end
            end
            return true
        end
        local slot=slots[i]
        local domain=slot.domain
        -- In a retry two slots that both accept species A may need
        -- different individuals. A high-plus A can produce an ineligible
        -- future parent in only one branch. Reopen swapped bindings.
        local prev=not retry and floor[domain]
        local causes=(prev and floorOwner[domain]) or 0
        local owner=track and 1<<(i-1) or 0
        slot.assignmentBit=owner
        for j=(prev or 0)+1,#domain do
            tick()
            local v=domain[j]
            local a,b=v.uid or v.a,v.b
            local left,right=used[a],b and used[b]
            if left or right then
                if track then causes=causes | (left or 0) | (right or 0) end
            else
                local oldOwner=floorOwner[domain]
                used[a],floor[domain],floorOwner[domain]=owner,j,owner
                if b then used[b]=owner end
                slot.value=v
                local conflict=assign(i+1,track)
                if conflict==true then return true end
                used[a],floor[domain],floorOwner[domain]=nil,prev,oldOwner
                if b then used[b]=nil end
                if track then
                    if conflict & owner==0 then return conflict end
                    causes=causes | (conflict & ~owner)
                end
            end
        end
        return causes
    end
    -- If assign never reached a complete binding, even the prefix ending
    -- at its deepest slot fails. Later domains and birth tests cannot change
    -- that. Keys are exact ordered domain identities within this search.
    local failed,space={},512
    local function bind()
        deepest=0
        if #slots>63 then return assign(1,false)==true end
        local node=failed
        for i=1,#slots do
            node=node[slots[i].domain]
            if not node then break end
            if node.cost then skip(node.cost);return false end
        end
        local start,stop=c.visits,clock.stop
        if assign(1,true)==true then return true end
        -- After a suspension another search can also have spent visits.
        -- Never charge its work to a replay of this prefix.
        if deepest<=#slots and deepest<=space and stop==clock.stop and c.visits-start>=4 then
            node=failed
            for i=1,deepest do
                local domain=slots[i].domain
                if not node[domain] then
                    node[domain]={}
                    space=space-1
                end
                node=node[domain]
            end
            node.cost=c.visits-start
        end
        return false
    end
    local counts={}
    local function request(id,mode,parent,tail)
        if not c.must then return {id=id,mode=mode,parent=parent,tail=tail} end
        local mask=c.must[mode][id] or 0
        local pending=tail and tail.required or 0
        return {id=id,mode=mode,parent=parent,tail=tail,required=mask | pending,
            conflict=mask & pending~=0 or tail and tail.conflict}
    end
    local function expand(q,extra,committed)
        tick()
        if not q then return extra==0 and bind() end
        if c.must and (q.conflict or q.required & committed~=0) then return false end
        local budget=bound[q.mode][q.id]+extra
        local choices=alternatives[q.mode][q.id] or options(q.id,q.mode)
        for k=1,#choices do
            local v=choices[k]
            if v.cost>budget then break end
            tick()
            local rest=budget-v.cost
            if v.domain then
                local n=counts[v.domain] or 0
                if n<#v.domain and not (q.alias and v.cost==1) and v.mask & committed==0 then
                    q.domain=v.domain
                    counts[v.domain]=n+1
                    -- Keep the stable smallest-domain order on the shared prefix
                    -- instead of copying and sorting it for every complete recipe.
                    local i=#slots+1
                    while i>1 and #slots[i-1].domain>#v.domain do i=i-1 end
                    if i>#slots then
                        slots[i]=q
                        if expand(q.tail,rest,committed | v.mask) then return true end
                        slots[i]=nil
                    else
                        table.insert(slots,i,q)
                        if expand(q.tail,rest,committed | v.mask) then return true end
                        table.remove(slots,i)
                    end
                    counts[v.domain],q.domain=n,nil
                end
            else
                local same=false
                local p=q
                while p do
                    if p.id==v.a or p.id==v.b then same=true;break end
                    p=p.parent
                end
                if not same then
                    local second=v.b and request(v.b,v.y,q,q.tail) or nil
                    local first=request(v.a,v.x,q,second or q.tail)
                    first.alias=not second
                    q.first,q.second=first,second
                    if expand(first,rest,committed) then return true end
                end
            end
        end
        return false
    end
    local function materialize(q,taken)
        if q.domain then
            local v=q.value
            if v.uid then taken[v.uid]=true;return v,0,0 end
            taken[v.a],taken[v.b]=true,true
            return {id=q.id,offer=v},1,1
        end
        if not q.second then return materialize(q.first,taken) end
        local a,sa,ra=materialize(q.first,taken)
        local b,sb,rb=materialize(q.second,taken)
        return {id=q.id,first=a,second=b,rule={q.first.id,q.second.id}},sa+sb+1,ra+rb
    end
    local head
    for i=#targets,1,-1 do
        head=request(targets[i],1,nil,head);roots[i]=head
    end
    for extra=0,available-total do
        if expand(head,extra,blockedMask) then
            local plans={}
            for i,root in ipairs(roots) do
                local taken={}
                local node,n,ready=materialize(root,taken)
                plans[i]=result(node,taken,n,n,0,ready)
                plans[i].key=key(c,taken)
            end
            return plans
        end
    end
end

local function complete(c,targets,blocked,limit,retry,owner)
    if not c.bounds then bounds(c) end
    local total,available=0,c.population
    for _,id in ipairs(targets) do
        local minimum=c.bounds[1][id]
        if not minimum then return end
        total=total+minimum
    end
    if total>available then return end
    local excluded,blockedMask={},0
    for uid in pairs(blocked) do
        if c.live[uid] then
            excluded[uid]=true;available=available-1
            if c.parentBits then blockedMask=blockedMask | c.parentBits[uid] end
        end
    end
    if total>available then return end
    local committed=blockedMask
    if c.must then
        for _,id in ipairs(targets) do
            local mask=c.must[1][id]
            if committed & mask~=0 then return end
            committed=committed | mask
        end
    end

    -- Only native individuals participate in this exact search. Projected
    -- births can change between schedules and are never eligible here.
    local memo,signature,entry
    if #targets==1 then
        c.exactMemo=c.exactMemo or {{},{}}
        local bank=c.exactMemo[retry and 2 or 1]
        local id=targets[1]
        bank[id]=bank[id] or {}
        memo,signature=bank[id],key(c,excluded)
        entry=memo[signature]
        if entry and entry.done then return entry.plans end
    end
    entry=entry or {spent=0}
    local function cutoff(scope)
        c.cut=true
        if c.probingPortfolio then return end
        c.routeLimits=c.routeLimits or {}
        local function mark(goal,ingredient)
            local reasons=c.routeLimits[goal]
            if not reasons then reasons={};c.routeLimits[goal]=reasons end
            reasons[entry]={scope=scope,ingredient=ingredient}
        end
        if owner then mark(owner,targets[1])
        else for _,goal in ipairs(targets) do mark(goal,goal) end end
    end
    local room=c.visitLimit-c.visits
    if limit<=entry.spent or room<=0 then
        if memo then memo[signature]=entry end
        cutoff(room<=0 and "scan" or "branch")
        return
    end
    -- Suspended searches keep their exact recipe, binding, and iteration
    -- positions. Bound resident stacks; evicted failures keep their proven
    -- allowance and replay only when a larger budget can cover that prefix.
    local bound,alternatives=c.bounds,c.options
    if not entry.thread then
        if room<=entry.spent then cutoff("scan");return end
        if not c.must and next(excluded) then
            -- On large farms the whole-ranch bound misses fixed exclusions.
            -- A single parent reserved by another goal can invalidate an
            -- entire subtree. Reuse one inventory across the sibling probes.
            -- Suspended searches keep their own tables on the coroutine stack.
            local k=signature or key(c,excluded)
            if c.restrictedKey~=k then
                c.restrictedBounds=bounds(c,excluded)
                c.restrictedOptions={{},{},{}}
                c.restrictedKey=k
            end
            bound,alternatives=c.restrictedBounds,c.restrictedOptions
            total=0
            for _,id in ipairs(targets) do
                local minimum=bound[1][id]
                if not minimum then return end
                total=total+minimum
            end
            if total>available then return end
        end
        entry.spent=0
        entry.clock={}
        entry.thread=coroutine.create(searchAssignments)
        entry.fresh=true
    end
    local allowance=math.min(limit-entry.spent,room)
    entry.clock.stop=c.visits+allowance
    local start=c.visits
    while true do
        local ok,value
        if entry.fresh then
            entry.fresh=nil
            ok,value=coroutine.resume(entry.thread,c,targets,excluded,total,available,retry,entry.clock,blockedMask,bound,alternatives)
        else ok,value=coroutine.resume(entry.thread) end
        if not ok then error(value,0) end
        if coroutine.status(entry.thread)=="dead" then
            entry.thread,entry.clock=nil,nil
            entry.done=true
            if memo then entry.plans=value;memo[signature]=entry end
            return value
        end
        if value then
            c.pulse()
        else
            entry.spent=entry.spent+c.visits-start
            if memo and not entry.queued then
                c.pausedSearches=c.pausedSearches or {}
                local queue=c.pausedSearches
                c.pauseIndex=(c.pauseIndex or 0)%32+1
                local old=queue[c.pauseIndex]
                if old then old.queued,old.clock,old.thread=nil,nil,nil end
                queue[c.pauseIndex],entry.queued=entry,true
            end
            if memo then memo[signature]=entry
            else entry.thread,entry.clock=nil,nil end
            cutoff(c.visits>=c.visitLimit and "scan" or "branch")
            return
        end
    end
end

-- A native query can be skipped before it runs if the two finished
-- offspring cannot pass on all reserved talents. Keep their real slots
-- for the diagnostic pass. Never turn this evidence into a batch row.
local function waitingLineage(c,id,blocked,probe)
    if c.g.carriers[id] or not next(c.quota) or c.scan.onlyPairs or c.scan.resume then return end
    for _,r in ipairs(c.g.rules[id] or {}) do
        if c.g.carriers[r[1]] and c.g.carriers[r[2]] then
            for _,a in ipairs(c.owned[r[1]] or {}) do
                if c.live[a.id] and not blocked[a.id] and c.eligible[a.id] then
                    for _,b in ipairs(c.owned[r[2]] or {}) do
                        if a.id~=b.id and c.live[b.id] and not blocked[b.id] and c.eligible[b.id]
                            and select(2,safety.pair(a,b,c.policy,c.quota))=="reserve" then
                            c.mayDiagnose=true
                            if probe then return true end
                            if not c.diagnostic then return end
                            local model=breed(c,id,a,b,false)
                            if model then
                                local used={[a.id]=true,[b.id]=true}
                                local node={id=id,first={id=r[1],uid=a.id},second={id=r[2],uid=b.id},
                                    stalled=true,model=model,rule=r,finishedLineage=true}
                                local p=result(node,used,1,1,0,0)
                                p.key=key(c,used)
                                return p
                            end
                        end
                    end
                end
            end
        end
    end
end

local function route(c,target,blocked)
    local memo,visiting={},{}
    local width=c.width
    local function plans(id)
        if memo[id] then return memo[id] end
        if visiting[id] then return {} end
        local list={}
        local fresh=rawget(c.owned,id)
        for _,m in ipairs(fresh or {}) do
            if m.future and not blocked[m.id] then
                insert(list,leaf(c,{id=id,uid=m.id,future=true},{[m.id]=true},0),width)
            end
        end
        for _,p in ipairs(c.full[id] or {}) do
            if disjoint(p.used,blocked) then insert(list,p,width) end
        end
        if #list==0 then
            -- A previous goal may occupy every cached alternative. Inspect
            -- the full live lists again, not just the retained prefix.
            for _,m in ipairs(c.owned[id] or {}) do
                if not blocked[m.id] then
                    insert(list,leaf(c,{id=id,uid=m.id,future=m.future},{[m.id]=true},0),width)
                    if #list==width then break end
                end
            end
            local o=choice(c,id,blocked,{})
            if o then insert(list,leaf(c,{id=id,offer=o},{[o.a]=true,[o.b]=true},1),width) end
        end
        if #list==0 and c.g.rank[id] and (id==target or c.full[id] and #c.full[id]==0) then
            local found=complete(c,{id},blocked,id==target and 180000 or 24000,false,target)
            if found then insert(list,found[1],width) end
        end
        if not list[1] or list[1].cost>1 then
            local existing=waitingLineage(c,id,blocked)
            if existing then insert(list,existing,width) end
        end
        -- For an incomplete X route an already bound material is a leaf.
        -- Do not give a redundant cross credit as progress. A complete
        -- disjoint plan for repeated slots was checked above.
        if id~=target and list[1] and list[1].node.uid and c.policy.xGoals and c.policy.xGoals[target] then
            while not list[#list].node.uid do list[#list]=nil end
            memo[id]=list
            return list
        end
        if #list>0 and (not c.hasBirth or list[1].cost<=1) then memo[id]=list;return list end
        -- The complete pass already examined all family members. Recursing
        -- through *missing* families multiplies cycles and would prescribe
        -- unrelated monsters to acquire for a generic slot.
        if not c.hasBirth and not c.g.rank[id] and not c.g.carriers[id] and #c.full[id]==0 then
            memo[id]=list;return list
        end
        local stalled=c.stalled[id]
        if stalled and #list==0 then
            local used={}
            local function reserve(kind)
                for _,m in ipairs(c.owned[kind] or {}) do
                    if not blocked[m.id] and not used[m.id] and not m.future then
                        used[m.id]=true
                        return {id=kind,uid=m.id}
                    end
                end
                return {id=kind,missing=true}
            end
            local x=reserve(stalled[1])
            local y=reserve(stalled[2])
            local n=(x.missing and 1 or 0)+(y.missing and 1 or 0)
            local p=result({id=id,first=x,second=y,stalled=true},used,1+100000*(n+1),1,n+1,0)
            p.key=key(c,used)
            list[1]=p
            memo[id]=list
            return list
        end
        visiting[id]=true
        c.pulse()
        local empty
        for _,r in ipairs(c.rules[id] or {}) do
            if not r[2] then
                -- Do not prescribe a random missing member of a family.
                for _,p in ipairs(plans(r[1])) do
                    if p.missing==0 then insert(list,p,width) end
                end
            else
                local left,right=plans(r[1]),plans(r[2])
                if c.policy.xGoals and c.policy.xGoals[target] and c.g.carriers[id] and c.scan.moleDlc~=false then
                    -- A single scout can fill an absent grandparent slot.
                    -- Keep any branch that actually advances this batch.
                    local function fallback(slot,options)
                        if options[1] and options[1].ready==0 and options[1].missing>1 and c.registered[slot] then
                            return {gap(c,slot)}
                        end
                        return options
                    end
                    left,right=fallback(r[1],left),fallback(r[2],right)
                end
                local function combine(a,b)
                    if not next(a.used) and not next(b.used) and c.g.rank[id] then
                        if id==target and not contains(a.node,id) and not contains(b.node,id) then
                            local t={}
                            join(c,id,a,b,t,1,r)
                            if better(t[1],empty) then empty=t[1] end
                        end
                    else
                        join(c,id,a,b,list,width,r,true)
                    end
                end
                local overlap,independent=false,false
                for _,a in ipairs(left) do
                    for _,b in ipairs(right) do
                        if disjoint(a.used,b.used) then
                            independent=true;combine(a,b)
                        else overlap=true end
                    end
                end
                if overlap and not independent then
                    -- Cached alternatives can all share the same scarce
                    -- partner. Probe the entire native list with the other
                    -- branch's UID set excluded before declaring a shortage.
                    local function reopen(slot,plansForSlot,others,reverse)
                        for _,other in ipairs(others) do
                            local busy=copy(blocked)
                            for uid in pairs(other.used) do busy[uid]=true end
                            local function try(p)
                                if reverse then combine(other,p) else combine(p,other) end
                            end
                            for _,m in ipairs(c.owned[slot] or {}) do
                                if not busy[m.id] then
                                    try(leaf(c,{id=slot,uid=m.id,future=m.future},{[m.id]=true},0))
                                    break
                                end
                            end
                            local o=choice(c,slot,busy,{})
                            if o then try(leaf(c,{id=slot,offer=o},{[o.a]=true,[o.b]=true},1)) end
                            -- The conflict can be several generations below
                            -- this branch. Reopen its native leaves as well.
                            local first=plansForSlot[1]
                            if first and first.node.first and #plansForSlot==width then
                                local alternate=reallocate(c,first.node,busy)
                                if alternate then try(alternate) end
                            end
                        end
                    end
                    reopen(r[1],left,right,false)
                    reopen(r[2],right,left,true)
                    local x,y=gap(c,r[1]),gap(c,r[2])
                    if y then for _,a in ipairs(left) do combine(a,y) end end
                    if x then for _,b in ipairs(right) do combine(x,b) end end
                end
            end
        end
        visiting[id]=nil
        if #list==0 then
            local p=empty or gap(c,id)
            if p then list[1]=p end
        end
        memo[id]=list
        return list
    end
    return plans(target)[1] or gap(c,target)
end

-- Carry the chosen shape between searches in this Lua session. Retain
-- plain IDs only, never a UObject, an offer graph or a previous safety
-- decision. A changed roster, filter or native result can invalidate it.
local recent=setmetatable({},{__mode="k"})
local revisions=setmetatable({},{__mode="k"})
-- A cached preview can replace a more recently calculated variant. Keep
-- the displayed recipe as the tie-breaker when the ranch next changes.
function M.rememberHint(scan,hint)
    if not scan.onlyPairs and not scan.resume then
        scan.routeHint=hint
        if not scan.idleIndex then recent[scan.db],revisions[scan.db]=hint,{} end
    end
end
function M.idleHint(db) return revisions[db] end
function M.forgetRoutes(db)
    if db and recent[db] then recent[db],revisions[db]=nil,{} end
end
function M.forgetPlan(db,target,scan)
    if scan and scan.idleIndex then
        if scan.routeHint then scan.routeHint.plans[target]=nil end
        return
    end
    if recent[db] then
        recent[db].plans[target]=nil
        revisions[db]={}
    end
end
local function shape(n)
    if n.already or n.future then return end
    if n.offer then return {id=n.id,a=n.offer.a,b=n.offer.b,kind=n.offer.child.species} end
    if n.first then
        local x,y=shape(n.first),shape(n.second)
        if x and y then return {id=n.id,first=x,second=y,rule=n.rule} end
        return
    end
    return {id=n.id,uid=n.uid,missing=n.missing}
end
local function resumePlan(c,old,root,taken)
    local used={}
    local function free(uid) return not (taken[uid] or used[uid]) end
    local function offered(id,a,b,kind)
        for i,o in ipairs(c.direct[id] or {}) do
            if i%256==0 then c.pulse() end
            if ((o.a==a and o.b==b) or (o.b==a and o.a==b)) and (not kind or o.child.species==kind) then
                used[a],used[b]=true,true
                return {id=id,offer=o},1,1,0
            end
        end
    end
    local function bind(n)
        local id=n.id
        -- Another grandparent split may have become available since the
        -- displayed plan. A cached pair must not bypass a living lineage.
        if n.first and c.g.carriers[n.first.id] and c.rules[id]~=c.g.rules[id] then
            local valid=false
            for _,rule in ipairs(c.rules[id]) do
                if rule[1]==n.first.id and rule[2]==n.second.id then valid=true;break end
            end
            if not valid then return end
        end
        -- An actual ingredient or carrier can replace an entire old
        -- subtree. Let the current solver allocate it across all goals.
        if (n.a or n.first) and c.policy.xGoals and c.policy.xGoals[root.id] then
            for _,m in ipairs(c.owned[id] or {}) do
                if free(m.id) then return end
            end
        end
        if n.missing then
            -- A gap is a request, not a cached fact. Rebind only from this
            -- scan's permitted stock, including parents still in training.
            for _,m in ipairs(c.owned[id] or {}) do
                if free(m.id) then
                    used[m.id]=true
                    return {id=id,uid=m.id},0,0,0
                end
            end
            return n,0,0,1
        end
        if n.a and (c.live[n.a] or c.live[n.b]) then
            if free(n.a) and free(n.b) and c.eligible[n.a] and c.eligible[n.b] then
                local pair=offered(id,n.a,n.b,n.kind)
                if pair then return pair,1,1,0 end
                local x,y=c.live[n.a].kind,c.live[n.b].kind
                used[n.a],used[n.b]=true,true
                return {id=id,first={id=x,uid=n.a},second={id=y,uid=n.b},stalled=true},1,0,1
            end
            return
        end
        if n.uid or n.a then
            for _,m in ipairs(c.owned[id] or {}) do
                if free(m.id) and ((n.uid and n.uid==m.id) or (n.a and not old.live[m.id] and n.kind==m.kind)) then
                    used[m.id]=true
                    return {id=id,uid=m.id},0,0,0
                end
            end
            return
        end
        local x,s,r,d=bind(n.first)
        if not x then return end
        local y,t,u,e=bind(n.second)
        if not y then return end
        if x.uid and y.uid and c.eligible[x.uid] and c.eligible[y.uid] then
            local pair=offered(id,x.uid,y.uid)
            if pair then return pair,1,1,0 end
            return {id=id,first=x,second=y,rule=n.rule,stalled=true},1,0,1
        end
        return {id=id,first=x,second=y,rule=n.rule},s+t+1,r+u,d+e
    end
    local node,steps,ready,missing=bind(root)
    if node and (not (c.g.gates or c.cap) or predict(c,node)~=false) then
        local p=result(node,used,steps+100000*missing,steps,missing,ready)
        p.key=key(c,used)
        return p
    end
end

-- Reserve the outstanding quantities of one supported recipe per missing
-- ingredient. The verified route gets first use of every individual.
local function hold(info,target,uid,slot)
    info.held[uid]=true
    info.goals[target].held[uid]=slot
end

-- Record how a leaf was bound before discarding the search tree. A slot
-- label alone cannot distinguish a live pair from a remote requirement.
local function deferred(d,uid,flexible,loose)
    d.deferred=d.deferred or {}
    d.deferred[uid]={family=flexible,loose=loose}
end
local function openSlot(g,out)
    return not g.carriers[out] and not (g.gates and g.gates[out]) and not (g.lineage and g.lineage[out])
end

-- A proved shortage must not claim a whole speculative breeding tree.
-- Keep only named stock on unambiguous branches, including existing
-- carriers. Other viable routes, their skill checks and their holds win.
local function anchors(c,info,wanted)
    local busy=copy(info.held)
    for _,r in ipairs(info.rows) do busy[r.a],busy[r.b]=true,true end
    local function free(id)
        for _,m in ipairs(c.owned[id] or {}) do
            if not busy[m.id] and c.live[m.id] then return m.id end
        end
    end
    local path,empty={},{}
    local function visit(target,id,slot,loose)
        if empty[id] or path[id] or grammar.familySlot(id) then return false end
        local uid=free(id)
        if uid then
            busy[uid]=true
            hold(info,target,uid,c.g.carriers[id] and id or slot)
            local d=info.goals[target]
            d.supplyHolds=d.supplyHolds or {}
            d.supplyHolds[target]=d.supplyHolds[target] or {}
            d.supplyHolds[target][uid]=true
            if loose and not c.g.carriers[id] then deferred(d,uid,false,true) end
            return true
        end
        local rules=c.g.rules[id] or {}
        local chosen,priority
        for _,r in ipairs(rules) do
            -- Multiple four-grandparent partitions describe the same
            -- ingredients. Prefer the partition already present as stock.
            if #rules>1 and not (c.g.carriers[r[1]] and c.g.carriers[r[2]]) then return false end
            if r[2] then
                local p=(free(r[1]) and 1 or 0)+(free(r[2]) and 1 or 0)
                if not priority or p>priority then chosen,priority=r,p end
            end
        end
        if not chosen then return false end
        path[id]=true
        local looseA=openSlot(c.g,id) and not free(chosen[2])
        local looseB=openSlot(c.g,id) and not free(chosen[1])
        local a=visit(target,chosen[1],id,looseA)
        local b=visit(target,chosen[2],id,looseB)
        path[id]=nil
        if not a and not b then empty[id]=true end
        return a or b
    end
    local targets={}
    for _,id in ipairs(wanted) do
        local d=info.goals[id]
        if d and d.feasibility and d.feasibility.impossible and not d.feasibility.partial then targets[#targets+1]=id end
    end
    table.sort(targets,c.byGrade)
    for _,id in ipairs(targets) do
        local f=info.goals[id].feasibility
        for i=1,f.shortageHave or 0 do
            if not free(f.shortageKind) then break end
            visit(id,f.shortageKind,id)
        end
        visit(id,id,id)
        c.pulse()
    end
end

-- Explain the same preflight the scanner applied, without debiting it.
-- A missing native offer alone is not proof that a talent would be lost.
-- In a four-grandparent join either grandparent can be replaced by
-- another copy of its species. Prefer relieving the larger talent burden.
-- This describes only the scoutable adults, never the unnamed child.
local function spareParents(snapshot,a,b,other)
    local x,y=burden(snapshot,a),burden(snapshot,b)
    if x+y==0 then return end
    if y>x or (y==x and b.kind<a.kind) then a,b=b,a end
    return {a.kind,b.kind,both=math.min(x,y)+(other or 0)>3}
end

local function blockedPair(c,a,b,step,target)
    -- Diagnose the same floors as the pinned route, even when we only
    -- simulate a young carrier at the minimum parent level.
    local unlock=c.policy.xGoals and c.policy.xGoals[target]
    local rule=unlock and safety.unlockPolicy(c.policy) or c.policy
    local _,reason=safety.pair(a,b,rule,c.quota)
    if reason~="reserve" then return reason or "native" end
    local need,required={},{}
    for _,m in ipairs({a,b}) do
        for _,skill in ipairs(m.skills) do
            local id=type(skill)=="table" and skill.id or skill
            id=safety.key(rule,id)
            if c.quota[id] and (not unlock or (rule.coopRare and rule.coopRare[id])) then
                need[id]=(need[id] or 0)+1
            end
        end
    end
    local stock=c.scan.input.parentContext.stock
    for id,n in pairs(need) do
        local capacity=c.policy.families and c.policy.families[id] and #c.policy.families[id] or 1
        for _=1,math.min(capacity,n-c.quota[id]) do required[#required+1]=id end
        local have,minimum=stock and safety.poolCount(stock,c.policy,id),c.policy.thresholds[id]
        if n-capacity>c.quota[id] and have and have>=n and minimum and have-n+capacity<minimum
            and (not step.reserveConflict or id<step.reserveConflict.id) then
            step.reserveConflict={id=id,stock=have,after=have-n+capacity,minimum=minimum}
        end
    end
    if #required>3 then
        table.sort(required,function(x,y) return tostring(x)<tostring(y) end)
        step.requiredSlots,step.requiredSkills=#required,required
    end
    return reason
end

-- Snapshot only the constrained skills from the chosen schedule. The
-- guide can then reprice each generation after applying the DLC setting
-- without a native read or charging skills from a bypassed subtree.
local function futureLimits(c,desc)
    local terminal=c.scan.input.terminal or {}
    if not desc.manual or not (next(c.quota or {}) or next(terminal)) then return end
    local function load(uid)
        local m=uid and c.live[uid]
        if not m then return end
        local counts
        for _,skill in ipairs(m.skills or {}) do
            local id=type(skill)=="table" and skill.id or skill
            local key=safety.key(c.policy,id)
            if c.quota[key] or terminal[id] then
                counts=counts or {}
                local members=c.policy.families and c.policy.families[key]
                if members and c.quota[key] then
                    local group=counts[key] or {quota=c.quota[key],copies=0,tiers=#members}
                    group.copies=group.copies+1
                    counts[key]=group
                else
                    counts[id]=terminal[id] and 0 or c.quota[id]
                end
            end
        end
        return counts
    end
    for _,s in ipairs(desc.branches or {}) do
        s.leftBudget,s.rightBudget=load(s.leftUid),load(s.rightUid)
    end
end

-- Reconstruct a blocked *named* cross only after the executable search
-- failed. Never infer an offer from a family, a carrier or a failed preview.
local function reserveCross(c,id,busy)
    if c.direct[id] or c.g.carriers[id] then return end
    for _,r in ipairs(c.rules[id] or {}) do
        if r[2] and not r.promotion and not grammar.familySlot(r[1]) and not grammar.familySlot(r[2])
            and not c.g.carriers[r[1]] and not c.g.carriers[r[2]] then
            local function adult(kind,other)
                for _,m in ipairs(c.owned[kind] or {}) do
                    if not busy[m.id] and m.id~=other and c.live[m.id] and m.level>=c.level then return m end
                end
            end
            local a=adult(r[1])
            local b=a and adult(r[2],a.id)
            -- Retain both inputs if ordinary pairing excluded this cross.
            -- inspectRoute distinguishes a hard floor from a missing native
            -- offer after the X exception. Either way, the inputs exist.
            if b and select(2,safety.pair(a,b,c.policy,c.quota))=="reserve" then
                local model=breed(c,id,a,b,false)
                if model then
                    local n={id=id,stalled=true,model=model,rule=r,first={id=a.kind,uid=a.id},second={id=b.kind,uid=b.id}}
                    return result(n,{[a.id]=true,[b.id]=true},1,1,0,0)
                end
            end
        end
    end
end

local function pendingInputs(c,info)
    local busy=copy(info.held)
    for _,r in ipairs(info.rows) do busy[r.a],busy[r.b]=true,true end
    local targets={}
    for target in pairs(info.goals) do targets[#targets+1]=target end
    table.sort(targets,c.byGrade)
    local pools={}
    local function pool(slot)
        if pools[slot] then return pools[slot] end
        local list,seen={},{}
        local function members(kind)
            for _,m in ipairs(c.owned[kind] or {}) do
                if c.live[m.id] and not seen[m.id] then
                    list[#list+1]=m
                    seen[m.id]=true
                end
            end
        end
        if grammar.familySlot(slot) then
            for _,r in ipairs(c.rules[slot] or {}) do members(r[1]) end
        else
            members(slot)
        end
        pools[slot]=list
        return list
    end
    local requests={}
    local function familyRequest(target,slot,uid,flexible)
        local d=info.goals[target]
        local rows=d.familyReserves or {}
        d.familyReserves=rows
        local record
        for _,row in ipairs(rows) do if row.slot==slot then record=row;break end end
        if not record then
            local family,rank=grammar.familySlot(slot)
            record={slot=slot,family=family,rank=rank,required=0,eligible=#pool(slot),held=0}
            rows[#rows+1]=record
        end
        record.required=record.required+1
        if uid and not flexible then
            record.held=record.held+1
        else
            requests[#requests+1]={slot=slot,target=target,record=record,original=uid,order=#requests+1,loose=flexible}
            if uid then info.held[uid],d.held[uid],busy[uid]=nil,nil,nil end
        end
    end
    for _,target in ipairs(targets) do
        local d=info.goals[target]
        for _,v in ipairs(d.familyLeaves or {}) do familyRequest(target,v.slot,v.uid,v.flexible) end
        d.familyLeaves=nil
    end
    -- With a missing sibling, a loose family member can be replaced without
    -- invalidating a proven birth. Claim named stock first. Rank-specific
    -- and unrestricted family slots then compete only for the remaining IDs.
    local function available(slot,other)
        for _,m in ipairs(pool(slot)) do if not busy[m.id] and m.id~=other then return m end end
    end
    local memo,work={},0
    local function branch(id,depth)
        if available(id) then return 0,0 end
        if depth==0 or grammar.familySlot(id) then return 1,0 end
        local cache=memo[depth] or {}
        memo[depth]=cache
        if cache[id] then return table.unpack(cache[id]) end
        work=work+1
        if work%64==0 then c.pulse() end
        local best
        for _,r in ipairs(c.rules[id] or {}) do
            if r[2] and not r.promotion then
                local a,x=branch(r[1],depth-1)
                local b,y=branch(r[2],depth-1)
                local gaps,steps=a+b,x+y+1
                if not best or gaps<best[1] or (gaps==best[1] and steps<best[2]) then
                    best={gaps,steps,r}
                end
            end
        end
        -- Collapse an entirely ungrounded subtree. Do not gather reserves
        -- from all alternative recipes or walk cycles to arbitrary species.
        if not best or best[1]>=best[2]+1 then best={1,0} end
        cache[id]=best
        return table.unpack(best)
    end
    local function gather(target,id,depth,material,loose)
        if grammar.familySlot(id) then familyRequest(target,id,nil,loose);return end
        local m=available(id)
        if m then
            hold(info,target,m.id,material)
            busy[m.id]=true
            local desc=info.goals[target]
            desc.supplyHolds=desc.supplyHolds or {}
            desc.supplyHolds[material]=desc.supplyHolds[material] or {}
            desc.supplyHolds[material][m.id]=true
            if not c.g.carriers[id] then deferred(desc,m.id,false,loose) end
            return
        end
        if id~=target and info.goals[id] then return end
        local _,_,r=branch(id,depth)
        if r then
            local left=available(r[1])
            local right=available(r[2],left and left.id)
            local desc=info.goals[target]
            if left and right and desc.manual and desc.blockers.missing
                and not (c.direct[id] and #c.direct[id]>0) then
                -- Both actual adults are present but this scan had no native
                -- offer. Report a known pair filter when it can be verified.
                local step={a=left.kind,b=right.kind,out=id}
                local reason=blockedPair(c,left,right,step,target)
                desc.blockers[reason]=true
                if not (desc.blockedStep and desc.blockedStep.stalled) then desc.blockedStep=step end
                if desc.unresolved or desc.needs[id] and desc.missing==desc.needs[id] then
                    desc.blockers.missing=nil
                end
            end
            gather(target,r[1],depth-1,material,not right and openSlot(c.g,id))
            gather(target,r[2],depth-1,material,not left and openSlot(c.g,id))
        end
    end
    for _,target in ipairs(targets) do
        local d=info.goals[target]
        local needs={}
        for kind in pairs(d.needs) do needs[#needs+1]=kind end
        if d.unresolved then needs[#needs+1]=target end
        table.sort(needs)
        for _,kind in ipairs(needs) do
            for i=1,(d.needs[kind] or 1) do
                memo={}
                gather(target,kind,5,kind)
                c.pulse()
            end
        end
    end
    -- Try the smallest domains first; augmenting paths move a flexible
    -- assignment when two goals need different members of overlapping sets.
    table.sort(requests,function(a,b)
        if a.record.eligible~=b.record.eligible then return a.record.eligible<b.record.eligible end
        return a.order<b.order
    end)
    local owners={}
    local function assign(q,seen)
        local function try(uid)
            if busy[uid] or seen[uid] then return false end
            seen[uid]=true
            if not owners[uid] or assign(owners[uid],seen) then
                owners[uid],q.uid=q,uid
                return true
            end
        end
        if q.original and not owners[q.original] and try(q.original) then return true end
        for _,m in ipairs(pool(q.slot)) do
            if not owners[m.id] and try(m.id) then return true end
        end
        for i,m in ipairs(pool(q.slot)) do
            if i%128==0 then c.pulse() end
            if try(m.id) then return true end
        end
        return false
    end
    for _,q in ipairs(requests) do assign(q,{}) end
    for _,q in ipairs(requests) do
        if q.uid then
            hold(info,q.target,q.uid,q.slot)
            q.record.held=q.record.held+1
            -- A family request created by the missing-supply search has
            -- no individual in a forecast. Its family and rank still bind.
            local d=info.goals[q.target]
            if q.loose or (not q.original and d.missing>0) then deferred(d,q.uid,true,true) end
        end
        if q.original and q.uid~=q.original then
            -- The saved partial tree contained the previous individual.
            -- Rebuild it on the next changed-roster search.
            info.plans[q.target]=nil
            local d=info.goals[q.target]
            local previous,now=c.live[q.original],c.live[q.uid]
            if previous.level<d.minLevel then
                local n=(d.training[previous.kind] or 1)-1
                d.training[previous.kind]=n>0 and n or nil
            end
            if now and now.level<d.minLevel then
                d.training[now.kind]=(d.training[now.kind] or 0)+1
            end
        end
    end
    for _,target in ipairs(targets) do
        local rows=info.goals[target].familyReserves
        if rows then table.sort(rows,function(a,b) return a.slot<b.slot end) end
    end
end

local function inspectRoute(c,node,policy,desc)
    local blockers,stops={},{}
    local function record(reason,step)
        blockers[reason]=true
        if step and not desc.blockedStep then desc.blockedStep=step end
    end
    local function enhancement(m,step)
        if not policy.wantedIgnoreLimits and m and not m.unknownCap and m.plus and m.plus>safety.effectiveMax(policy) then
            record(m.plus==100 and policy.protectMaxPlus~=false and "maxed" or "maxPlus",step)
        end
    end
    local function species(n)
        if n.offer then return n.offer.child.species end
        if n.uid and c.live[n.uid] then return c.live[n.uid].kind end
        if not c.g.carriers[n.id] and not grammar.familySlot(n.id) then return n.id end
    end
    local function walk(n,parent)
        if n.offer then
            local o=n.offer
            if o.edge.routeOnly and o.edge.routeReason~="unlock" and not policy.wantedIgnoreLimits then
                local a,b=c.live[o.a],c.live[o.b]
                local step={a=a.kind,b=b.kind,out=o.child.species}
                local cap,gap=safety.numericLimits(a,b,policy)
                record(o.edge.routeReason or "filter",step)
                if cap then record(cap,step) end
                if gap then record("gap",step) end
            end
        elseif n.uid then
            local m=c.live[n.uid]
            local wait=c.forecasts and c.forecasts[n.uid]
            if wait then
                record(wait.reason,wait.step or parent)
            end
            if m and m.level<c.level then record("training",parent) end
            enhancement(m,parent)
        elseif n.missing then
            local reasons=c.excluded[n.id]
            if reasons then
                for reason in pairs(reasons) do record(reason,parent) end
            else record("missing",parent) end
        elseif n.first then
            local step={a=species(n.first),b=species(n.second),out=n.stalled and n.id or species(n),
                stalled=n.stalled or nil}
            walk(n.first,step)
            walk(n.second,step)
            local model=c.allowTraining and predict(c,n)
            if model and model.gateLevel then
                desc.gateTraining=desc.gateTraining or {}
                desc.gateTraining[model.gateKind]=math.max(desc.gateTraining[model.gateKind] or 0,model.gateLevel)
                if n.trainPair then
                    record("training",step)
                    desc.gateTrainingById=desc.gateTrainingById or {}
                    for _,leaf in ipairs({n.first,n.second}) do
                        if c.live[leaf.uid].level<model.gateLevel then desc.gateTrainingById[leaf.uid]=model.gateLevel end
                    end
                end
            end
            if n==node and not n.stalled and blockers.training and desc.blockedStep==step
                and c.live[n.first.uid] and c.live[n.second.uid] and next(c.quota or {}) then
                -- Show known inheritance conflicts before the player trains
                -- this pair. Only the live scan can make it executable.
                local function trained(uid)
                    local m=c.live[uid]
                    return m.level>=c.level and m or setmetatable({level=c.level},{__index=m})
                end
                blockedPair(c,trained(n.first.uid),trained(n.second.uid),step,node.id)
            end
            if n.stalled then
                local a,b=c.live[n.first.uid],c.live[n.second.uid]
                if a and b then
                    local reason=blockedPair(c,a,b,step,node.id)
                    if n.reserveOnly then reason="reserve" end
                    stops[n]=reason
                    if not desc.blockedStep or not desc.blockedStep.stalled
                        or (reason=="reserve" and not blockers.reserve) then desc.blockedStep=step end
                    record(reason,step)
                end
            end
            if not policy.wantedIgnoreLimits then
                enhancement(predict(c,n.first),step)
                enhancement(predict(c,n.second),step)
            end
        end
    end
    walk(node)
    if next(blockers) then desc.manual,desc.blockers=true,blockers end
    return stops
end

-- Only unregistered, explicitly requested entries can change the priority.
-- Never reorder an already confirmed batch or change the user's target list.
local function priorityX(scan,targets)
    if scan.onlyPairs or scan.resume or #targets<2 then return end
    local x,n={},0
    for _,id in ipairs(targets) do
        if grammar.grade(scan.db.species[id].rank)==9 then x[id],n=true,n+1 end
    end
    if n>0 then return x end
end

-- Count immediate X entries before longer, usable X routes. A shared
-- birth registers that species once. Missing or unsafe trees earn nothing.
local function xScore(info,x)
    if not x then return 0 end
    local born={}
    for _,row in ipairs(info.rows) do
        if x[row.species] then born[row.species]=true end
    end
    local complete,now,training,advancing,bound=0,0,0,0,0
    for id in pairs(x) do
        local d=info.goals[id]
        if born[id] then
            complete,now=complete+1,now+1
        elseif d and d.missing==0 then
            if not d.manual then complete=complete+1
            elseif d.blockers and next(d.blockers)=="training" and not next(d.blockers,"training") then
                training=training+1
            end
        end
        -- Prefer a checked step on an incomplete X over an independent
        -- S entry. A held ingredient is still needed if the sibling is
        -- missing. Count goals, not leaves, to avoid rewarding longer trees.
        if d and not born[id] then
            if (d.ready or 0)>0 then advancing=advancing+1
            elseif next(d.held or {}) then bound=bound+1 end
        end
    end
    local base=grammar.maxGoals+1
    return (((now*base+complete)*base+training)*base+advancing)*base+bound
end

local function selectRoutes(scan,offers,wanted,rejected,diagnostic,occupied,allowTraining,proof)
    local g=grammar.build(scan.db,scan.input.pulse)
    local targets=scan.buildSpecies and {scan.buildSpecies} or grammar.goals(scan.db,wanted,scan.raw.registered)
    local x=priorityX(scan,targets)
    local function byGrade(a,b)
        if x and x[a]~=x[b] then return x[a]==true end
        return a<b
    end
    if x then table.sort(targets,byGrade) end
    local c=context(scan,offers,g,rejected,targets,diagnostic,occupied,allowTraining and x)
    c.xGoals,c.byGrade,c.targetOrder=x,byGrade,targets
    c.preference=function(a,b) return xScore(a,x)-xScore(b,x) end
    -- Include preparation joins and recursive visits across training,
    -- diagnostic and retry passes. The search budget is not a work total.
    local prior,pulse=scan.routeChecks or 0,c.pulse
    local function reportChecks()
        scan.routeChecks=prior+(c.work or 0)+(c.visits or 0)
    end
    c.pulse=function(...)
        reportChecks()
        pulse(...)
    end
    if proof and not scan.onlyPairs and not scan.resume and scan.species then
        proof.results=proof.results or require("species_feasibility").analyze(c,targets,proof)
        local viable={}
        -- A shortage proves only that we cannot finish the whole tree.
        -- Preserve a native pair deeper in the selected recipe, even when
        -- both of its parents are the only monsters in the paddock.
        local function liveStep(id,seen)
            if seen[id] then return false end
            -- Owned intermediates, including young ones, terminate their
            -- branches even if the rest of this recipe is still impossible.
            if c.owned[id] then return true end
            seen[id]=true
            if c.direct[id] then return true end
            for _,r in ipairs(c.g.rules[id] or {}) do
                if liveStep(r[1],seen) or (r[2] and liveStep(r[2],seen)) then return true end
            end
            return false
        end
        for _,id in ipairs(targets) do
            local f=proof.results[id]
            -- Re-pairing is optional. When every goal already exceeds the
            -- training forecast, optimistic carrier discounts can keep
            -- rebuilding the same blocked branch. Keep normal search there.
            if c.cap and f and f.minimumCap and f.minimumCap<=c.cap then c.balanceCarriers=true end
            -- A missing source on just one side of a fixed cross can
            -- still leave a concrete, fully bindable sibling to protect.
            if f and f.impossible and not f.partial and c.policy.xGoals and c.policy.xGoals[id] then
                f.partial=liveStep(id,{})
            end
            if not (f and f.impossible) or f.partial then viable[#viable+1]=id end
        end
        targets=viable
        proof.context=c
    end
    c.allowTraining=allowTraining
    c.lean=scan.input.sparseCleanup or (#offers>24000 and not (offers[1].children[1] or {}).score)
    c.eligible={}
    for _,m in ipairs(scan.routeParents or scan.queryParents or scan.eligible) do c.eligible[m.id]=true end
    local goals={}
    local wantedSet={}
    -- The previous confirmation owns each recovered rare pair. A shared
    -- intermediate may have native recipes for two goals, but recovery may
    -- not reassign its individuals to a different goal's branch.
    local reservedForOther={}
    if scan.onlyPairs then
        for _,id in ipairs(targets) do
            local claims={}
            for _,pair in ipairs(scan.onlyPairs) do
                if pair.wantedTarget and pair.wantedTarget~=id then claims[pair[1]],claims[pair[2]]=true,true end
            end
            if next(claims) then reservedForOther[id]=claims end
        end
    end
    local function claimsFor(id,claimed)
        local other=reservedForOther[id]
        if not other then return claimed end
        local both=copy(claimed)
        for uid in pairs(other) do both[uid]=true end
        return both
    end
    local old=not scan.buildSpecies and not diagnostic and not scan.onlyPairs and not scan.resume and recent[scan.db]
    if old and (old.key~=scan.raw.saveKey or old.room~=scan.raw.pairSession) then old=nil end
    if old then
        for uid,m in pairs(c.live) do
            if old.live[uid] and (old.live[uid]~=m.kind or old.identities[uid]~=m.pairIdentity) then old=nil;break end
        end
    end
    local continued={}
    -- Even with parent-species inheritance, filters can exclude every bridge.
    -- If the two adult species are here but no matching offer exists,
    -- keep them and try the other partitions before making more copies.
    c.stalled={}
    for id,ab in pairs(g.carriers) do
        if not c.direct[id] and c.rules[id] and #c.rules[id]>0 then
            local function adult(kind,other)
                for _,m in ipairs(c.owned[kind] or {}) do
                    if m.id~=other and c.eligible[m.id] then return m.id end
                end
            end
            local a=adult(ab[1])
            local b=a and adult(ab[2],a)
            if b then
                if c.rules==g.rules then c.rules=copy(c.rules) end
                c.rules[id]={}
                c.stalled[id]=ab
            end
        end
    end
    -- If both living halves are here but the final cross is blocked by
    -- talent floors, do not spend unrelated stock rebuilding grandparents.
    -- A native offer from any compatible pair still takes precedence.
    for _,id in ipairs(targets) do
        if not c.direct[id] and waitingLineage(c,id,{},true) then
            if c.rules==g.rules then c.rules=copy(c.rules) end
            c.rules[id]={}
        end
    end
    prepare(c,targets)
    c.domains,c.options={{},{},{}},{{},{},{}}
    c.population,c.visits,c.visitLimit=0,0,1500000
    for _ in pairs(c.live) do c.population=c.population+1 end
    -- Give every unresolved target a turn at full inventory before the
    -- recursion for one partial branch can spend the shared search budget.
    -- Only a proven, disjoint assignment enters the fast cache.
    if #targets>1 then
        local candidates={}
        for _,id in ipairs(targets) do
            if #c.full[id]==0 then candidates[#candidates+1]=id end
        end
        table.sort(candidates,byGrade)
        for _,id in ipairs(candidates) do
            local found=complete(c,{id},{},math.min(180000,800000//#candidates))
            if found then insert(c.full[id],found[1],c.width) end
        end
    end
    for i,id in ipairs(targets) do
        c.pulse("routes",i-1,#targets)
        wantedSet[id]=true
        local recoveryClaims=reservedForOther[id]
        local p=c.full[id][1]
        if p and p.cost>1 and diagnostic then p=waitingLineage(c,id,recoveryClaims or {}) or p end
        if not p or (recoveryClaims and not disjoint(p.used,recoveryClaims)) then
            p=route(c,id,recoveryClaims or {})
        end
        local hint=old and old.plans[id]
        local available=claimsFor(id,continued)
        local saved=hint and resumePlan(c,old,hint,available)
        -- A previous route can save a birth when an intermediate has been
        -- made manually. Reprice it at today's roster and native offers.
        -- A shorter executable route beats continuity; an equal one stays.
        local keep=ranking.preferContinuation(saved,p)
        if keep then
            p=saved
            for uid in pairs(p.used) do continued[uid]=true end
        end
        if p then goals[#goals+1]={id=id,plan=p,continued=keep} end
    end
    -- Give active X routes first use of shared parents. The portfolio
    -- comparison can still choose a better assignment among X goals.
    ranking.sortGoals(goals,x)
    local owned=c.owned
    local function schedule(order)
        c.draws={}
        c.newborns={}
        c.forecasts={}
        c.hasBirth=false
        c.owned=setmetatable({},{__index=owned})
        local info={held={},steps={},rows={},goals={},pedigreePins={},plans={},activeParents={},trees={},order=order}
        local blocked,produced,embedded,waiting={},{},{},{}
        local function supply(id,uid,born)
            if not born then return end
            local list=rawget(c.owned,id) or {table.unpack(owned[id] or {})}
            c.owned[id]=list
            c.hasBirth=true
            c.newborns[uid]=born
            list[#list+1]={id=uid,kind=id,future=true}
        end
        -- An exceptional offer may also appear in an S recipe. Treat it
        -- like any other blocked pair there, including for shared forecasts.
        local function ordinary(n)
            local o=n.offer
            if o and o.edge.xOnly and not (c.policy.xGoals and c.policy.xGoals[o.child.species]) then
                return {id=n.id,first={id=c.live[o.a].kind,uid=o.a},second={id=c.live[o.b].kind,uid=o.b},
                    stalled=true,reserveOnly=true,model=predict(c,n)},1
            end
            if n.first then
                local l,a=ordinary(n.first)
                local r,b=ordinary(n.second)
                if a+b>0 then
                    local branch=copy(n)
                    branch.first,branch.second=l,r
                    return branch,a+b
                end
            end
            return n,0
        end
        local score={0,0,0,0,0,0}
        local conflict=false
        for _,goal in ipairs(order) do
            local p=goal.plan
            local busy=claimsFor(goal.id,blocked)
            local function canShare(n)
                if n.offer then return produced[n.offer.child.species] end
                if waiting[n.id] then return true end
                if n.missing then return produced[n.id] end
                if n.first then return canShare(n.first) or canShare(n.second) end
            end
            local supplier=embedded[goal.id]
            if not goal.fixed and (produced[goal.id] or supplier) then
                -- Registering a species requires its birth, not a dedicated
                -- second living copy when another goal also needs that birth.
                p=result({id=goal.id,already=true},{},0,0,0,0)
            elseif not goal.fixed and canShare(p.node) then
                p=route(c,goal.id,busy)
            else
                for uid in pairs(p.used) do
                    if busy[uid] then conflict=true;p=route(c,goal.id,busy);break end
                end
            end
            if p and (p.node.missing or p.node.stalled) and not goal.fixed and not scan.onlyPairs and not scan.resume then
                local reserved=reserveCross(c,goal.id,busy)
                if reserved then
                    if diagnostic then p=reserved
                    else c.mayDiagnose=true end
                end
            end
            if p then
                local f=proof and proof.results and proof.results[goal.id]
                if c.balanceCarriers and f and f.minimumCap and f.minimumCap<=c.cap and p.ready>0 and p.missing==0 then
                    p=require("species_carrier_balance")(c,p,f.forecastLevel,wantedSet,predict)
                end
                if p.ready>0 and c.policy.xGoals and next(c.policy.xGoals) and not c.policy.xGoals[goal.id] then
                    local node,count=ordinary(p.node)
                    if count>0 then
                        c.mayDiagnose=true
                        p=copy(p)
                        p.node,p.ready=node,p.ready-count
                    end
                end
                if p.ready>0 then score[3]=score[3]+1 end
                if not p.node.missing then score[4]=score[4]+1 end
                score[5],score[6]=score[5]-p.cost,score[6]+p.ready
                -- Store a compact, language-neutral explanation of this exact
                -- branch. Never attach the search tree or its live offer graph
                -- to the view, and never count the target as its own ingredient.
                local desc={remaining=p.steps,ready=p.ready,missing=p.missing,needs={},training={},branches={},held={},
                    minLevel=scan.input.parentContext.policy.minLevel or 10,unresolved=p.node.missing==true,
                    state=p.ready>0 and "ready" or (p.missing>0 and "missing" or "materials")}
                local stops=inspectRoute(c,p.node,scan.input.parentContext.policy,desc)
                if p.missing==0 and (diagnostic or not desc.manual) then score[2]=score[2]+1 end
                if p.node.finishedLineage then desc.finishedLineage=true end
                if supplier and not goal.fixed then
                    desc.shared={[supplier.owner]=true}
                    desc.remaining=supplier.steps
                    desc.ready=#supplier.rows
                    desc.state=desc.ready>0 and "ready" or "materials"
                    for _,row in ipairs(supplier.rows) do
                        row.alsoTargets=row.alsoTargets or {}
                        row.alsoTargets[goal.id]=true
                    end
                    if supplier.node.first then desc.recipe={supplier.node.first.id,supplier.node.second.id} end
                end
                if not desc.manual then
                    for uid in pairs(p.used) do if c.live[uid] then info.activeParents[uid]=true end end
                end
                if p.node.first then desc.recipe={p.node.first.id,p.node.second.id} end
                info.plans[goal.id]=shape(p.node)
                info.trees[goal.id]=p.node
                info.goals[goal.id]=desc
                -- A fixed tree can still be waiting for training or a rule
                -- change. Share only the rows actually scheduled for this
                -- subtree. A forecast cannot claim a second goal's birth.
                local shareable=goal.fixed and not desc.manual and p.missing==0
                local advancing=not diagnostic and desc.manual and p.ready>0 and c.policy.xGoals and c.policy.xGoals[goal.id]
                local function complete(n)
                    if n.missing or n.stalled or n.future or n.trainPair then return false end
                    if n.offer then return true end
                    if n.uid then return c.live[n.uid] and c.live[n.uid].level>=c.level end
                    return n.first and complete(n.first) and complete(n.second)
                end
                local function register(n,id,firstRow,steps)
                    if id==goal.id or not wantedSet[id] or firstRow>#info.rows then return end
                    -- A live subtree may advance a second goal while an
                    -- unrelated sibling of this X still needs training.
                    if not shareable and not (advancing and complete(n)) then return end
                    if embedded[id] and embedded[id].steps<=steps then return end
                    local rows={}
                    for i=firstRow,#info.rows do rows[#rows+1]=info.rows[i] end
                    embedded[id]={owner=goal.id,steps=steps,node=n,rows=rows}
                end
                local function collect(n,family,loose,output,sibling)
                    -- A locked copy cannot stand in for a failed birth.
                    -- A trainable copy is different: report its level first.
                    local excluded=c.excluded[n.id]
                    if (n.first or n.offer) and excluded and not c.owned[n.id]
                        and not excluded.training and (excluded.protected or excluded.locked or excluded.allocated) then
                        desc.unusableStock=desc.unusableStock or {}
                        desc.unusableStock[n.id]=true
                    end
                    if n.missing then
                        if n.id~=goal.id then desc.needs[n.id]=(desc.needs[n.id] or 0)+1 end
                    elseif n.offer then
                        local o=n.offer
                        -- A missing or underlevel sibling does not invalidate a
                        -- real pair on this X route. Never execute a forecast,
                        -- an unapproved limit exception or a diagnostic branch.
                        local advance=not diagnostic and c.policy.xGoals and c.policy.xGoals[goal.id]
                            and (not o.edge.routeOnly or o.edge.routeReason=="unlock" or c.policy.wantedIgnoreLimits)
                        if desc.manual and not advance then
                            hold(info,goal.id,o.a,o.child.species)
                            hold(info,goal.id,o.b,o.child.species)
                            if not g.carriers[n.id] and not o.edge.routeOnly then
                                -- A paused live pair can move only to a spare
                                -- with the very same native offspring offer.
                                deferred(desc,o.a,false,false)
                                deferred(desc,o.b,false,false)
                                desc.deferred[o.a].mate=o.b
                                desc.deferred[o.b].mate=o.a
                            end
                            desc.ready=desc.ready-1
                            desc.branches[#desc.branches+1]={out=n.id,a=c.live[o.a].kind,b=c.live[o.b].kind,
                                leftUid=o.a,rightUid=o.b}
                            return #desc.branches
                        end
                        -- The identity of both grandparents matters for a carrier.
                        if g.carriers[n.id] then info.pedigreePins[o.a],info.pedigreePins[o.b]=true,true end
                        local pinned={a=o.a,b=o.b,species=o.child.species,rank=o.child.rank,name=o.child.name,
                            goalSkill=o.child.goalSkill,wantedTarget=goal.id,wantedFinal=wantedSet[o.child.species]==true}
                        if scan.buildSpecies then pinned.buildCandidate=o.edge.buildCandidate end
                        local xGoals=c.policy.xGoals
                        if xGoals and xGoals[goal.id] and not (pinned.wantedFinal and xGoals[pinned.species]) then
                            pinned.xRouteGoal=goal.id
                        end
                        if safety.isUnlock(c.policy,pinned) then
                            pinned.xAlternatives=#(c.direct[n.id] or {})>1
                        elseif o.edge.xOnly then
                            -- The shared index also serves S goals. A relaxed
                            -- offer on its own cannot grant them this exception.
                            pinned.unavailable=true
                        end
                        info.activeParents[o.a],info.activeParents[o.b]=true,true
                        info.rows[#info.rows+1]=pinned
                        register(n,pinned.species,#info.rows,1)
                        info.steps[pinned.species]=(info.steps[pinned.species] or 0)+1
                        c.draws[pinned.species]=(c.draws[pinned.species] or 0)+1
                        if pinned.wantedFinal then
                            local id=pinned.species
                            produced[id]=true
                            -- A birth inside another goal's tree already
                            -- occupies its next-generation ingredient slot.
                            if n~=p.node then return nil,1 end
                            supply(id,"\0birth"..#info.rows,predict(c,n))
                        end
                        return nil,1
                    elseif n.future then
                        -- A different selected goal supplies this ingredient.
                        -- Include that birth in this goal's remaining work too.
                        desc.shared=desc.shared or {}
                        desc.shared[n.id]=true
                        local wait=c.forecasts[n.uid]
                        desc.remaining=desc.remaining+(wait and wait.steps or 1)
                    elseif n.uid then
                        hold(info,goal.id,n.uid,family or (g.carriers[n.id] and n.id) or output or n.id)
                        local m=c.live[n.uid]
                        if m and sibling and not sibling.uid and not c.g.carriers[n.id] and
                            not c.g.carriers[output] and not (c.g.gates and c.g.gates[output]) then
                            -- Only an absent sibling leaves the future cross
                            -- open. Keep every forecast on a known branch.
                            deferred(desc,n.uid,false,loose and openSlot(c.g,output))
                        end
                        if family and m then
                            desc.familyLeaves=desc.familyLeaves or {}
                            desc.familyLeaves[#desc.familyLeaves+1]={slot=family,uid=n.uid,flexible=loose and openSlot(c.g,output)}
                        end
                        if m and g.carriers[n.id] then
                            desc.pedigree=desc.pedigree or {}
                            add(desc.pedigree,n.id,m.kind)
                        end
                        if m and m.level<desc.minLevel then
                            desc.training[m.kind]=(desc.training[m.kind] or 0)+1
                        end
                    elseif n.first then
                        if n.stalled then desc.stalled=(desc.stalled or 0)+1 end
                        local left,right
                        if n.rule then
                            if grammar.familySlot(n.rule[1]) then left=n.rule[1] end
                            if grammar.familySlot(n.rule[2]) then right=n.rule[2] end
                        end
                        -- Preserve the actual tree. Equal species can occur in
                        -- different slots, including two independent carriers.
                        local firstRow=#info.rows+1
                        local l,a=collect(n.first,left,n.second.missing==true and not n.stalled,n.id,n.second)
                        local r,b=collect(n.second,right,n.first.missing==true and not n.stalled,n.id,n.first)
                        local steps=1+(a or 0)+(b or 0)
                        register(n,n.id,firstRow,steps)
                        local model=c.allowTraining and predict(c,n)
                        local spares
                        if stops[n]=="reserve" and n==p.node and n.stalled and not n.finishedLineage and not g.carriers[n.id]
                            and desc.blockedStep and desc.blockedStep.requiredSlots then
                            -- A clean spare can replace either adult. Only
                            -- suggest a direct catch, never its whole ancestry.
                            local a,b=n.first.id,n.second.id
                            if (g.rank[b] or 0)<(g.rank[a] or 0) then a,b=b,a end
                            spares={a,b,directOnly=true}
                        elseif stops[n]=="reserve" and g.carriers[n.id] then
                            spares=spareParents(scan.input,c.live[n.first.uid],c.live[n.second.uid],
                                burden(scan.input,sibling and c.live[sibling.uid]))
                        end
                        desc.branches[#desc.branches+1]={out=n.id,a=n.first.id,b=n.second.id,stalled=n.stalled or nil,
                            leftStep=l,rightStep=r,leftMissing=n.first.missing or nil,rightMissing=n.second.missing or nil,
                            leftSlot=left,rightSlot=right,leftUid=n.first.uid,rightUid=n.second.uid,
                            leftForecast=c.forecasts[n.first.uid] and n.first.id or nil,
                            rightForecast=c.forecasts[n.second.uid] and n.second.id or nil,
                            leftParent=n.first.offer and n.first.offer.a,rightParent=n.second.offer and n.second.offer.a,
                            siblingLoad=(g.carriers[n.first.id] or g.carriers[n.second.id]) and
                                burden(scan.input,c.live[n.first.uid] or c.live[n.second.uid]) or nil,
                            blockedReason=stops[n],spares=spares,
                            gateLevel=model and model.gateLevel or nil,gateKind=model and model.gateKind or nil}
                        return #desc.branches,steps
                    end
                end
                collect(p.node)
                -- One physical result can both unlock its entry and feed a
                -- later recipe. Diagnostic stock never adds a ready row or a
                -- completed registration. blocked[uid] prevents a second use.
                if diagnostic and not scan.onlyPairs and not scan.resume
                    and desc.manual and desc.missing==0 then
                    local reason=next(desc.blockers)
                    if (reason=="training" or reason=="reserve") and not next(desc.blockers,reason) then
                        local born=predict(c,p.node)
                        if born then
                            local uid="\0forecast"..goal.id
                            waiting[goal.id]=true
                            desc.forecastUid=uid
                            c.forecasts[uid]={reason=reason,steps=desc.remaining,step=desc.blockedStep}
                            supply(goal.id,uid,born)
                        end
                    end
                end
                -- An owned copy already committed to another slot cannot fill
                -- a second one. Only report unavailable *additional* copies.
                local unused={}
                for kind in pairs(desc.needs) do unused[kind]=c.stock[kind] or 0 end
                for uid in pairs(p.used) do
                    local m=c.live[uid]
                    if m and unused[m.kind] and not blocked[uid] then unused[m.kind]=unused[m.kind]-1 end
                end
                for kind,copies in pairs(unused) do
                    if copies>0 then
                        desc.unavailable=desc.unavailable or {}
                        desc.unavailable[kind]=math.min(copies,desc.needs[kind])
                        desc.reasons=desc.reasons or {}
                        if c.excluded[kind] then
                            local why=copy(c.excluded[kind])
                            why.counts=c.excludedCounts[kind]
                            desc.reasons[kind]=why
                        end
                    end
                end
                for id in pairs(p.used) do blocked[id]=true end
            end
        end
        for _ in pairs(produced) do score[1]=score[1]+1 end
        return info,score,conflict
    end
    local best,score,conflict=schedule(goals)
    local function consider(order,joint)
        local candidate,quality=schedule(order)
        local priority=c.preference(candidate,best)
        if priority==0 then
            for _,i in ipairs({2,1,5,3,4,6}) do
                if quality[i]~=score[i] or joint then
                    priority=quality[i]-score[i]
                    break
                end
            end
        end
        if priority>0 then best,score=candidate,quality end
    end
    if conflict then
        -- If independently complete routes compete, try binding the whole
        -- forest before dropping a branch or accepting an early unlock.
        local joint={}
        for _,goal in ipairs(goals) do
            if goal.plan.missing==0 then
                joint[#joint+1]=goal.id
            end
        end
        if #joint>1 and score[2]<#joint then
            local plans=complete(c,joint,{},300000)
            if plans then
                local order={}
                for i,id in ipairs(joint) do order[i]={id=id,plan=plans[i]} end
                for _,goal in ipairs(goals) do if goal.plan.missing>0 then order[#order+1]=goal end end
                consider(order,true)
            end
        end
        -- Each goal gets a first choice once. Trying a scarce goal early
        -- frees a flexible goal to use its second pair without assigning an
        -- enduring preference to any configured slot.
        for first=2,#goals do
            if goals[first].plan.missing>0 or score[2]>=#goals then break end
            local order={goals[first]}
            for i,g in ipairs(goals) do if i~=first then order[#order+1]=g end end
            consider(order)
            if score[1]==#goals then break end
        end
    end
    if #goals>1 and #goals<=4 and score[1]<#goals and not diagnostic and not scan.onlyPairs and not scan.resume then
        local order=require("species_portfolio")(c,goals,scan.input.parentContext.policy,join,inspectRoute)
        if order then consider(order) end
    end
    if not diagnostic and not scan.onlyPairs and not scan.resume then
        -- The main search shares its budget across targets. Give a stalled
        -- branch its own retry. First try keeping all established parents;
        -- then bind the stalled goal and the other complete goals together.
        local retry={}
        for _,g in ipairs(goals) do
            local d=best.goals[g.id]
            if d and d.manual and d.blockers.missing then retry[#retry+1]=g.id end
        end
        table.sort(retry,function(a,b)
            if x and x[a]~=x[b] then return x[a]==true end
            local x,y=best.goals[a],best.goals[b]
            return x.missing<y.missing or (x.missing==y.missing and a<b)
        end)
        for _,id in ipairs(retry) do
            if best.goals[id].manual then
                c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
                local completeIds={}
                for _,g in ipairs(goals) do
                    local d=best.goals[g.id]
                    if d and not d.manual and d.missing==0 then completeIds[#completeIds+1]=g.id end
                end
                local function accept(ids,plans)
                    if not plans then return false end
                    local order,rebuilt={},{}
                    for j,kind in ipairs(ids) do
                        rebuilt[kind]={id=kind,plan=plans[j],fixed=true}
                    end
                    -- Give previously established routes first claim during
                    -- the final inheritance/reserve check as well.
                    for _,g in ipairs(best.order) do
                        if not best.goals[g.id].manual then order[#order+1]=rebuilt[g.id] or g end
                    end
                    order[#order+1]=rebuilt[id]
                    for _,g in ipairs(best.order) do
                        if g.id~=id and best.goals[g.id].manual then order[#order+1]=g end
                    end
                    local candidate=schedule(order)
                    if c.preference(candidate,best)<0 then return false end
                    local goal=candidate.goals[id]
                    if not goal or goal.manual or goal.missing>0 or goal.ready==0 then return false end
                    for _,kind in ipairs(completeIds) do
                        local d=candidate.goals[kind]
                        if not d or d.manual or d.missing>0 then return false end
                    end
                    best=candidate
                    return true
                end
                local allowance=math.min(80000,160000//#retry)
                c.visitLimit=c.visits+allowance
                local function probe(ctx,ids,taken,limit,retry)
                    return complete(ctx,ids,taken,limit,retry,id)
                end
                local p=require("species_rescue")(c,best.trees[id],best.activeParents,probe,join,
                    c.visits+(#completeIds==0 and allowance or allowance//2))
                if not accept({id},p and {p}) and #completeIds>0 then
                    local together={id,table.unpack(completeIds)}
                    c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
                    accept(together,complete(c,together,{},math.max(0,c.visitLimit-c.visits),true))
                end
            end
        end
    end
    if conflict and #goals>=2 and #goals<=4 and not diagnostic and not scan.onlyPairs and not scan.resume then
        c.probingPortfolio=true
        best=require("species_lookahead").choose(c,goals,owned,best,schedule,complete,predict,breed,reallocate)
        c.probingPortfolio=nil
    end
    if #goals>0 and not diagnostic and not scan.onlyPairs and not scan.resume then
        c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
        best=require("species_allocation")(c,goals,best,schedule,leaf,join,old,resumePlan)
    end
    for id,desc in pairs(best.goals) do
        futureLimits(c,desc)
        local limits=c.routeLimits and c.routeLimits[id]
        if desc.manual and desc.missing>0 and limits then
            local relevant={}
            local function visit(n)
                if not n then return end
                relevant[n.id]=true
                visit(n.first)
                visit(n.second)
            end
            visit(best.trees[id])
            local winner
            for entry,why in pairs(limits) do
                if not entry.done and relevant[why.ingredient] and (not winner
                    or why.scope=="scan" and winner.scope~="scan"
                    or why.scope==winner.scope and why.ingredient<winner.ingredient) then
                    winner=why
                end
            end
            if winner then
                desc.limited,desc.limitScope=true,winner.scope
                if winner.ingredient~=id then desc.limitIngredient=winner.ingredient end
                if desc.unresolved then desc.blockers.limited=true end
            end
        end
    end
    best.trees,best.order=nil,nil
    pendingInputs(c,best)
    local live,identities={},{}
    for uid,m in pairs(c.live) do live[uid],identities[uid]=m.kind,m.pairIdentity end
    best.hint={key=scan.raw.saveKey,room=scan.raw.pairSession,live=live,identities=identities,plans=best.plans}
    best.plans=nil
    reportChecks()
    best.visits=c.visits
    for _,limits in pairs(c.routeLimits or {}) do
        for entry in pairs(limits) do
            if not entry.done then best.limited=true;break end
        end
        if best.limited then break end
    end
    best.mayDiagnose=c.mayDiagnose
    best.trainingPossible=c.trainingPossible
    return best
end

-- After every independent alternative has been tried, a training-only
-- route can already hold the entire recipe for another selected goal.
-- Explain that dependency once. It earns no ready rows or extra holds.
local function linkTrainingGoals(info,wanted)
    local produced={}
    for _,row in ipairs(info.rows) do produced[row.species]=true end
    for _,owner in ipairs(wanted) do
        local plan=info.goals[owner]
        local flags=plan and plan.blockers
        if plan and plan.manual and plan.missing==0 and flags and next(flags)=="training"
            and not next(flags,"training") and (next(plan.training or {}) or plan.gateTrainingById) then
            local lengths={}
            for i,b in ipairs(plan.branches) do
                local function length(step,uid)
                    if step then return lengths[step] end
                    if uid and plan.held[uid] and info.held[uid] then return 0 end
                end
                local l,r=length(b.leftStep,b.leftUid),length(b.rightStep,b.rightUid)
                if l and r then
                    lengths[i]=1+l+r
                    local d=info.goals[b.out]
                    if d and d.manual and d.missing>0 and not produced[b.out] then
                        for uid in pairs(d.held) do info.held[uid]=nil end
                        info.goals[b.out]={manual=true,state="manual",ready=0,remaining=lengths[i],missing=0,
                            training={},held={},needs={},branches={},recipe={b.a,b.b},blockers={training=true},
                            waitingFor=owner,shared={[owner]=true}}
                    end
                end
            end
        end
    end
end

-- A requested individual may already be registered, or below S rank.
-- Reuse the recipe walk, never its X permissions or registered-goal state.
function M.forBuild(scan,id,occupied)
    local graph=grammar.build(scan.db,scan.input.pulse)
    if not graph.rules[id] then return end
    local filter=copy(scan.input.parentContext)
    filter.policy=copy(filter.policy)
    filter.policy.wantedIgnoreLimits,filter.policy.xGoals=false,{}
    filter.quota={}
    local input={parentContext=filter,priorities=scan.input.priorities,pulse=scan.input.pulse,sparseCleanup=scan.input.sparseCleanup}
    local view={buildSpecies=id,buildExtras=scan.buildExtras,raw=scan.raw,input=input,db=scan.db,eligible=scan.eligible,moleDlc=scan.moleDlc}
    return selectRoutes(view,scan.input.pairs,{id},{},false,occupied)
end

function M.select(scan,offers,wanted,rejected)
    local proof={}
    local active=selectRoutes(scan,offers,wanted,rejected,false,{},false,proof)
    -- When an S would consume a parent of a trainable X, price the X at
    -- training level before committing the S. No forecast authorizes a row.
    local original=proof.context
    local forecast=false
    if original and original.lowTraining and original.xGoals then
        local stalled,competing=false,false
        for id,d in pairs(active.goals) do
            if original.xGoals[id] then stalled=stalled or d.manual==true
            elseif not d.manual then competing=true end
        end
        forecast=stalled and competing
    end
    if active.trainingPossible or forecast then
        local missing=false
        for _,d in pairs(active.goals) do if d.manual then missing=true;break end end
        if missing then
            local candidate=selectRoutes(scan,offers,wanted,rejected,false,{},true,proof)
            local preference=proof.context and proof.context.preference(candidate,active) or 0
            local gain,safe=false,true
            for id,d in pairs(active.goals) do
                local n=candidate.goals[id]
                if not d.manual and (not n or n.manual or n.gateTraining or n.remaining>d.remaining or n.ready<d.ready) then safe=false end
                if d.manual and n and n.missing==0 and n.gateTraining then
                    if not n.manual or (next(n.blockers)=="training" and not next(n.blockers,"training")) then gain=true end
                end
            end
            if (forecast or gain) and preference>0 or (gain and preference==0 and safe) then
                active=candidate
            else
                proof.context=original
            end
        end
    end
    active.trainingPossible=nil
    local paused={}
    for _,id in ipairs(wanted) do
        local d=active.goals[id]
        if d and d.manual and d.ready==0 and not d.gateTrainingById then paused[#paused+1]=id end
    end
    if #paused>0 and active.mayDiagnose then
        -- Diagnose only the unresolved goals. A disallowed direct pair can
        -- explain a manual step, but it must never displace a legal route
        -- or take a parent already committed to another reachable target.
        local busy=active.activeParents
        for _,d in pairs(active.goals) do
            if d.gateTrainingById or d.ready>0 then
                for uid in pairs(d.held) do busy[uid]=true end
            end
        end
        local report=selectRoutes(scan,offers,paused,rejected,true,busy)
        active.limited=active.limited or report.limited
        active.held={}
        for uid in pairs(busy) do active.held[uid]=true end
        for _,row in ipairs(active.rows) do active.held[row.a],active.held[row.b]=nil,nil end
        for uid in pairs(report.held) do active.held[uid]=true end
        for _,id in ipairs(paused) do
            local d=report.goals[id]
            if d then
                -- The diagnostic pass is evidence, never permission to breed.
                local original=active.goals[id]
                if not d.limited and original.limited and d.missing>0
                    and (not original.limitIngredient or d.needs[original.limitIngredient]) then
                    d.limited,d.limitScope,d.limitIngredient=true,original.limitScope,original.limitIngredient
                end
                d.manual,d.ready,d.state=true,0,"manual"
                d.blockers=d.blockers or {[d.limited and "limited" or "native"]=true}
                active.goals[id]=d
            end
        end
        for _,row in ipairs(report.rows) do
            hold(active,row.wantedTarget,row.a,row.species)
            hold(active,row.wantedTarget,row.b,row.species)
        end
    end
    for _,id in ipairs(paused) do active.hint.plans[id]=nil end
    if #wanted>1 and not scan.onlyPairs and not scan.resume then linkTrainingGoals(active,wanted) end
    if proof.results then
        for _,id in ipairs(wanted) do
            local f=proof.results[id]
            if f and f.impossible and not active.goals[id] then
                active.goals[id]={manual=true,unresolved=true,missing=1,state="manual",blockers={missing=true},
                    remaining=0,ready=0,needs={},training={},branches={},held={},minLevel=proof.context.level}
            end
            if active.goals[id] then active.goals[id].feasibility=f end
        end
        anchors(proof.context,active,wanted)
        require("species_feasibility").protectStock(proof.context,active,proof.context.targetOrder,proof.minimumStock,hold)
        active.trainingWindow=proof.trainingWindow
    end
    active.activeParents,active.mayDiagnose=nil,nil
    if not rejected then
        if not scan.idleIndex then recent[scan.db],revisions[scan.db]=active.hint,{} end
        active.hint=nil
    end
    return active
end

-- Honor only pins present in this stage's eligible native offers. For an
-- explicit talent goal a pin must deliver the requested talent as well.
function M.talent(info,goal,policy)
    local byParent={}
    for _,r in ipairs(info.rows) do byParent[r.a],byParent[r.b]=r,r end
    local function mark(id)
        for _,e in ipairs(goal.offers[id] or {}) do
            local p=byParent[e.a]
            if p and p==byParent[e.b] and not p.goalSkill and not safety.isUnlock(policy,p) then
                for _,child in ipairs(e.children) do
                    if child.species==p.species then p.goalSkill=id;break end
                end
            end
        end
    end
    mark(goal.target)
    for _,id in ipairs(goal.chain or {}) do mark(id) end
end
-- A valid recipe can still fail when the native preview supplies fewer
-- inheritance slots than expected. Exclude only the rejected pair and
-- result on the next pass. Keep the failed plan's parents reserved unless
-- an alternative really does advance the goal under the same safeguards.
function M.checked(scan,planner)
    local snapshot=scan.input
    local x=priorityX(scan,grammar.goals(scan.db,scan.wanted,scan.raw.registered))
    local rejected,best,accepted,bestCount,bestLoss={},nil,{},0
    local function skip(row)
        rejected[row.a]=rejected[row.a] or {}
        local byPair=rejected[row.a]
        byPair[row.b]=byPair[row.b] or {}
        byPair[row.b][row.species]=true
    end
    local function finish(info)
        M.rememberHint(scan,info.hint)
        info.hint=nil
        return info
    end
    for attempt=1,4 do
        -- A rejected inheritance ends the subset check. Restore the route
        -- phase before the next graph walk can yield an unnamed progress tick.
        scan.routePass=attempt
        if snapshot.pulse then snapshot.pulse("routes",0,#scan.wanted) end
        local info=M.select(scan,snapshot.pairs,scan.wanted,rejected)
        if scan.goal then M.talent(info,scan.goal,snapshot.parentContext.policy) end
        if #info.rows==0 then return finish(best or info) end
        local proposed={}
        for _,r in ipairs(info.rows) do
            if not r.unavailable and scan.verifyRoute then
                local ok,why=scan.verifyRoute(r)
                if ok==nil then return nil,why end
                if not ok then r.unavailable=true end
            end
            if not r.unavailable then proposed[#proposed+1]=r end
        end
        local restore=snapshot.savePreviews()
        local safe,err=planner.subset(snapshot,proposed)
        restore()
        if not safe then return nil,err end
        local ok,failed,counts={},{},{}
        for _,r in ipairs(safe) do ok[r.a]=r end
        local allSafe=#safe==#info.rows
        for _,row in ipairs(info.rows) do
            if not ok[row.a] then
                local target=row.wantedTarget
                failed[target]=true
                local desc=info.goals[target]
                desc.manual,desc.state,desc.blockers=true,"manual",{reserve=true}
                -- A rejected live birth may stand for a pedigree. Its
                -- displayed species alone cannot replace its ancestry.
                desc.blockedStep={a=snapshot.parentContext.originalById[row.a].kind,
                    b=snapshot.parentContext.originalById[row.b].kind,out=row.species,reviewed=true}
                for _,s in ipairs(desc.branches) do
                    local spares
                    if info.pedigreePins[row.a] and not row.unavailable and
                        (s.leftParent==row.a or s.rightParent==row.a) then
                        local live=snapshot.parentContext.originalById
                        spares=spareParents(snapshot,live[row.a],live[row.b],s.siblingLoad)
                    end
                    if s.leftParent==row.a then s.leftRejected,s.leftSpares=true,spares end
                    if s.rightParent==row.a then s.rightRejected,s.rightSpares=true,spares end
                end
                info.hint.plans[target]=nil
                skip(row)
            end
        end
        -- Mark dependent goals for retry when a shared birth failed.
        -- A separate checked X step can still advance on this scan.
        if next(failed) then
            local changed=true
            while changed do
                changed=false
                for id,d in pairs(info.goals) do
                    if not failed[id] then
                        for source in pairs(d.shared or {}) do
                            if failed[source] then
                                failed[id],changed=true,true
                                d.manual,d.ready,d.state,d.blockers=true,0,"manual",{reserve=true}
                                d.blockedStep=info.goals[source].blockedStep
                                info.hint.plans[id]=nil
                                break
                            end
                        end
                    end
                end
            end
        end
        local retained={}
        for _,r in ipairs(info.rows) do
            local unlock=safety.isUnlock(snapshot.parentContext.policy,r)
            if failed[r.wantedTarget] and not (ok[r.a] and unlock) then
                hold(info,r.wantedTarget,r.a,r.species)
                hold(info,r.wantedTarget,r.b,r.species)
                local goal=info.goals[r.wantedTarget]
                if unlock then
                    -- Neither failed input may fall back to cleanup when
                    -- its sibling is the only branch in the shopping list.
                    goal.failedInputs=goal.failedInputs or {}
                    goal.failedInputs[r.a],goal.failedInputs[r.b]=true,true
                end
                info.steps[r.species]=info.steps[r.species]-1
                if info.steps[r.species]==0 then info.steps[r.species]=nil end
            else
                retained[#retained+1]=r
                counts[r.wantedTarget]=(counts[r.wantedTarget] or 0)+1
                if r.wantedFinal then counts[r.species]=math.huge end
            end
        end
        info.rows=retained
        for id in pairs(failed) do
            info.goals[id].ready=0
            for _,r in ipairs(retained) do
                if r.wantedTarget==id or (r.alsoTargets and r.alsoTargets[id]) then
                    info.goals[id].ready=info.goals[id].ready+1
                end
            end
        end
        -- Actual skill lists can make otherwise identical offers differ.
        -- Retain the executable fallback while trying a cheaper pair in
        -- the same bounded retry loop. Never retry an approved F5 pair.
        local loss,alternative=0,nil
        for _,row in ipairs(retained) do
            local costs=ok[row.a].xReserveLoss
            if costs then
                for _,n in pairs(costs) do loss=loss+n end
                if row.xAlternatives and not scan.onlyPairs and not scan.resume then alternative=row end
            end
        end
        local improves=not best or #retained>bestCount or (#retained==bestCount and loss<bestLoss)
        for id,n in pairs(accepted) do
            if (counts[id] or 0)<n then improves=false end
        end
        if best and x then
            local preference=xScore(info,x)-xScore(best,x)
            if preference~=0 then improves=preference>0 end
        end
        if improves then
            best,bestCount,accepted,bestLoss=info,#retained,counts,loss
        end
        best.attempts=attempt
        if allSafe then
            if not alternative or bestLoss==0 then break end
            skip(alternative)
        end
    end
    return finish(best)
end

-- Ordinary pairs can change the talents offered to a previously verified
-- route parent. If that costs a route step, try removing one competing row
-- at a time. Every attempt goes through the same final-talent checks.
local function verifyBatch(snapshot,planner,rows,n)
    local checked,held=planner.subset(snapshot,rows)
    if not checked or n==0 or n==#rows then return checked,held end
    local function intact(result)
        local count=0
        for _,r in ipairs(result) do if r.wantedTarget or r.buildSlot then count=count+1 end end
        return count==n
    end
    if intact(checked) then return checked,held end
    local retained,needs={},{}
    for _,r in ipairs(checked) do if r.wantedTarget or r.buildSlot then retained[r.a]=true end end
    local roster=snapshot.parentContext.originalById
    local function skills(row,visit)
        for _,uid in ipairs({row.a,row.b}) do
            for _,skill in ipairs(roster[uid].skills) do
                visit(type(skill)=="table" and skill.id or skill)
            end
        end
    end
    for i=1,n do
        if not retained[rows[i].a] then skills(rows[i],function(id) needs[id]=true end) end
    end
    local overlaps,order={},{}
    for i=n+1,#rows do
        local shared=0
        skills(rows[i],function(id) if needs[id] then shared=shared+1 end end)
        if shared>0 then
            overlaps[i]=shared
            order[#order+1]=i
        end
    end
    table.sort(order,function(a,b)
        if overlaps[a]~=overlaps[b] then return overlaps[a]>overlaps[b] end
        return a>b
    end)
    local retries=math.min(#order,math.max(2,math.min(8,256//#rows)))
    for i=1,retries+2 do
        local trial={table.unpack(rows,1,n)}
        for j=n+1,#rows do
            if (i<=retries and j~=order[i]) or (i==retries+1 and not overlaps[j]) then
                trial[#trial+1]=rows[j]
            end
        end
        if #trial<#rows and (i==retries+2 or #trial>n) then
            local result,err=planner.subset(snapshot,trial)
            if not result then return nil,err end
            if intact(result) or #trial==n then return result,#rows-#result end
        end
    end
end

function M.apply(snapshot,info,planner,pinsOnly)
    local claim,matched={},{}
    for _,pin in ipairs(info.rows) do claim[pin.a],claim[pin.b]=pin,pin end
    local rest={}
    for i,edge in ipairs(snapshot.pairs) do
        if snapshot.pulse and i%64==0 then snapshot.pulse() end
        local p=claim[edge.a]
        if p and p==claim[edge.b] then
            for _,child in ipairs(edge.children) do
                if child.species==p.species then
                    local row=copy(p)
                    row.goalSkill=p.goalSkill or child.goalSkill
                    matched[p]=row
                    break
                end
            end
        elseif not edge.routeOnly and not p and not claim[edge.b] and not info.held[edge.a] and not info.held[edge.b] then
            rest[#rest+1]=edge
        end
    end
    local proposed={}
    for _,pin in ipairs(info.rows) do
        if matched[pin] and (not snapshot.maxPairs or #proposed<snapshot.maxPairs) then
            proposed[#proposed+1]=matched[pin]
        end
    end
    local pins=#proposed
    local remaining=snapshot.maxPairs and snapshot.maxPairs-pins
    local births,parents=copy(snapshot.previousBirths or {}),copy(snapshot.previousParents or {})
    for _,row in ipairs(proposed) do
        births[row.species]=(births[row.species] or 0)+1
        parents[row.a],parents[row.b]=true,true
    end
    local residual=setmetatable({pairs=rest,maxPairs=remaining,previousBirths=births,previousParents=parents,withheld=0},{__index=snapshot})
    if not pinsOnly and #rest>0 and remaining~=0 then
        local rows,err=planner.plan(residual)
        if not rows then return nil,err end
        for _,row in ipairs(rows) do proposed[#proposed+1]=row end
    end
    local checked,held=verifyBatch(snapshot,planner,proposed,pins)
    if not checked then return nil,held end
    snapshot.withheld=(residual.withheld or 0)+(held or 0)
    return checked
end

function M.finalize(info,rows)
    info.rows,info.steps={},{}
    for _,g in pairs(info.goals) do g.proposed=g.ready;g.ready=0 end
    for _,row in ipairs(rows) do
        if row.wantedTarget then
            info.rows[#info.rows+1]=row
            info.steps[row.species]=(info.steps[row.species] or 0)+1
            local goal=info.goals[row.wantedTarget]
            goal.ready=goal.ready+1
            if row.wantedFinal and row.species~=row.wantedTarget and info.goals[row.species] then
                info.goals[row.species].ready=info.goals[row.species].ready+1
            end
            for id in pairs(row.alsoTargets or {}) do
                if id~=row.species then info.goals[id].ready=info.goals[id].ready+1 end
            end
        end
    end
    for _,g in pairs(info.goals) do
        g.rejected=g.ready<g.proposed
        g.state=g.manual and "manual" or (g.ready>0 and "ready" or (g.missing>0 and "missing" or "materials"))
    end
    -- Calculate training advice only once, after parent and talent checks.
    -- Never retain a scan callback in a reusable preview.
    local advise=info.trainingWindow
    info.trainingWindow=nil
    if advise then advise(info.goals) end
end
return M
