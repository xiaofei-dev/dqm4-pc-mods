local grammar=require("species_route_graph")
local pedigree=require("species_pedigree")
local safety=require("parent_policy")
local prefs=require("synthesis_priorities")
local M={remember=pedigree.remember}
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

-- Project plus values for recipe gates only. A newborn's protection is
-- evaluated from its actual state when it enters a later roster scan.
local function breed(c,id,x,y)
    local plus=grammar.plus(x,y,c.level)
    if not c.g.carriers[id] and not grammar.permits(c.g,id,x.kind,y.kind,plus) then return false end
    return {kind=id,level=c.level,plus=grammar.birth(c.g,id,plus)}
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
        v={kind=o.child.species,level=c.level,plus=grammar.birth(c.g,o.child.species,p)}
    elseif n.first then
        local a,b=predict(c,n.first),predict(c,n.second)
        if a==false or b==false then return false end
        if a and b then
            v=breed(c,n.id,a,b)
        end
    end
    n.model=v
    return v
end

-- Species are addressed by live IDs. The grammar supplies future ingredients;
-- only actual offers from this search may be turned into executable rows.
local function context(scan,offers,graph,rejected)
    local c={g=graph,live={},owned={},direct={},groups={},excluded={},registered=scan.raw.registered or {},
        pulse=scan.input.pulse or function() end, priorities=scan.input.priorities,stock={},draws={}}
    local filter=scan.input.parentContext
    c.level,c.newborns=filter.policy.minLevel or 10,{}
    c.rules=graph.rules
    local ancestry=scan.raw.pedigree or pedigree.known(scan.raw)
    for _,m in ipairs(scan.raw.monsters) do
        c.live[m.id]=m
        c.stock[m.kind]=(c.stock[m.kind] or 0)+1
        local train=m
        if m.level<(filter.policy.minLevel or 10) then
            train=setmetatable({level=filter.policy.minLevel or 10},{__index=m})
        end
        if safety.eligible(train,filter.policy,filter.quota) and not (filter.blocked and filter.blocked[m.id]) then
            add(c.owned,m.kind,m)
            local parents=ancestry[m.id]
            if parents then
                local carrier=grammar.carrier(parents[1],parents[2])
                if graph.carriers[carrier] then add(c.owned,carrier,m) end
            end
        else
            local reason=filter.blocked and filter.blocked[m.id] and "locked"
                or not safety.flags(train,filter.policy) and "protected"
                or not safety.structural(train,filter.policy) and "filter" or "reserve"
            c.excluded[m.kind]=c.excluded[m.kind] or {}
            c.excluded[m.kind][reason]=true
        end
    end
    for i,e in ipairs(offers) do
        if i%32==0 then c.pulse() end
        local a,b=c.live[e.a],c.live[e.b]
        if a and b then
            local k=grammar.carrier(a.kind,b.kind)
            for _,child in ipairs(e.children) do
                local denied=rejected and rejected[e.a] and rejected[e.a][e.b]
                if not (denied and denied[child.species]) then
                    local option={a=e.a,b=e.b,child=child,edge=e}
                    -- Replacing a living sample with the same species is not progress.
                    if child.species~=a.kind and child.species~=b.kind then add(c.direct,child.species,option) end
                    if graph.carriers[k] then add(c.direct,k,option) end
                end
            end
        end
    end
    for _,list in pairs(c.owned) do table.sort(list,function(a,b) return a.level>b.level or (a.level==b.level and a.id<b.id) end) end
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
local function improves(missing,ready,cost,b)
    if missing~=b.missing then return missing<b.missing end
    if missing>0 and (ready>0)~=(b.ready>0) then return ready>0 end
    if cost~=b.cost then return cost<b.cost end
    return ready>b.ready
end
local function better(a,b)
    return a and (not b or improves(a.missing,a.ready,a.cost,b))
end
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
        local sig=table.concat(parts,"/")
        local bucket=byScore[sig]
        if not bucket then bucket={};byScore[sig]=bucket;groups[#groups+1]=bucket end
        bucket[#bucket+1]=o
    end
    table.sort(groups,function(x,y)
        local a,b=x[1],y[1]
        if prefs.precedes(a.child,b.child,c.draws,c.registered,c.stock,a.edge,c.priorities,b.edge) then return true end
        if prefs.precedes(b.child,a.child,c.draws,c.registered,c.stock,b.edge,c.priorities,a.edge) then return false end
        return #a.edge.children<#b.edge.children
    end)
    c.groups[opts]=groups
    return groups
end
local function choice(c,id,used,avoided)
    local opts=c.direct[id]
    if not opts then return end
    if not c.g.carriers[id] then
        for _,bucket in ipairs(optionGroups(c,opts)) do
            for i,o in ipairs(bucket) do
                if i%128==0 then c.pulse() end
                if not used[o.a] and not used[o.b] and not avoided[o] then return o end
            end
        end
        return
    end
    local best
    for i,o in ipairs(opts or {}) do
        if i%128==0 then c.pulse() end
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
-- Reuse the complete plans across all eight goals. Only the leaves ever
-- contain a native offer; the inner nodes describe later searches.
local function disjoint(a,b)
    for uid in pairs(a) do if b[uid] then return false end end
    return true
end
local function contains(n,id)
    if n.id==id then return true end
    return n.first and (contains(n.first,id) or contains(n.second,id))
end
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
local function join(c,out,a,b,list,width,independent)
    c.work=c.work+1
    if c.work%128==0 then c.pulse() end
    local x,y=a.node,b.node
    -- Two eligible live parents have already been queried. Never substitute
    -- a catalogue prediction for a rejected or absent native result.
    if x.uid and y.uid and c.eligible[x.uid] and c.eligible[y.uid] then return false end
    local cost,missing,ready=a.cost+b.cost+1,a.missing+b.missing,a.ready+b.ready
    if #list>=width and not improves(missing,ready,cost,list[width]) then return false end
    if (not independent and not disjoint(a.used,b.used)) or contains(x,out) or contains(y,out) then return false end
    local node={id=out,first=x,second=y}
    if c.g.gates and predict(c,node)==false then return false end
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
                    for _,b in ipairs(right) do
                        if #list==width and a.cost+b.cost+1>list[width].cost then break end
                        if join(c,id,a,b,list,width) then changed=true end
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
        join(c,id,a,b,list,1)
        return list[1]
    end
end

-- A narrow candidate list is useful for the common case but cannot prove a
-- shortage. Search the reverse grammar again with a shared inventory. Costs
-- count original individuals, so a completed tree with N leaves needs N-1
-- births. Ignoring duplicate UIDs here gives an admissible lower bound.
local function bounds(c)
    local live,later,any={},{},{}
    for id in pairs(c.full) do
        for _,m in ipairs(c.owned[id] or {}) do
            if c.eligible[m.id] then live[id]=1 else later[id]=1 end
        end
        if c.direct[id] then later[id]=later[id] or 2 end
        any[id]=live[id] or later[id]
    end
    local changed=true
    while changed do
        changed=false
        for i,id in ipairs(c.g.outputs) do
            if i%128==0 then c.pulse() end
            if c.full[id] then
                for _,r in ipairs(c.rules[id] or {}) do
                    local a,b=r[1],r[2]
                    local v
                    if r.promotion then
                        -- The fast pass already tested actual promotion values.
                        -- Do not lower the binding bound with arbitrary + values.
                    elseif not b then
                        if live[a] and not live[id] then live[id]=1;changed=true end
                        v=later[a]
                    else
                        -- Two current adults must have an actual native offer.
                        -- In a predicted join at least one parent must be new
                        -- or below the level cap.
                        if later[a] and any[b] then v=later[a]+any[b] end
                        if live[a] and later[b] then v=math.min(v or math.huge,1+later[b]) end
                    end
                    if v and v<=c.population and (not later[id] or v<later[id]) then
                        changed=true;later[id]=v
                    end
                end
                any[id]=live[id] or later[id]
            end
        end
    end
    c.bounds={any,later,live}
end

-- Resolve recipe structure before assigning individuals. In particular,
-- "any dragon" stays a domain of IDs until the named parents and the scarce
-- native pairs in *both* branches are known. A failed binding can reopen a
-- recipe at any depth, including one omitted from the fast pass.
local function complete(c,targets,blocked,limit)
    if not c.bounds then bounds(c) end
    local any,later,live=table.unpack(c.bounds)
    local total,available=0,c.population
    for uid in pairs(blocked) do if c.live[uid] then available=available-1 end end
    for _,id in ipairs(targets) do
        if not any[id] then return end
        total=total+any[id]
    end
    if total>available then return end
    local stop=math.min(c.visits+limit,c.visitLimit)
    local function tick()
        c.visits=c.visits+1
        if c.visits%128==0 then c.pulse() end
        return c.visits<=stop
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
        local bank=c.options[mode]
        if bank[id] then return bank[id] end
        local list={}
        local function push(cost,a,b,x,y,domain)
            list[#list+1]={cost=cost,a=a,b=b,x=x,y=y,domain=domain,order=#list+1}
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
    local used,slots,roots=copy(blocked),{},{}
    -- Smallest domains first. Identical requests take ascending indices
    -- so permuting identical copies never grows the search factorially.
    local floor={}
    local function valid(q)
        if q.domain then
            local v=q.value
            if v.uid then return c.live[v.uid] end
            return predict(c,{id=q.id,offer=v})
        end
        local a=valid(q.first)
        if not q.second or not a then return a end
        local b=valid(q.second)
        if not b then return false end
        return breed(c,q.id,a,b)
    end
    local function assign(i)
        if i>#slots then
            if c.g.gates then
                for _,root in ipairs(roots) do if not valid(root) then return false end end
            end
            return true
        end
        local slot=slots[i]
        local domain=slot.domain
        local prev=floor[domain]
        for j=(prev or 0)+1,#domain do
            if not tick() then return false end
            local v=domain[j]
            local a,b=v.uid or v.a,v.b
            if not used[a] and (not b or not used[b]) then
                used[a],floor[domain]=true,j
                if b then used[b]=true end
                slot.value=v
                if assign(i+1) then return true end
                used[a],floor[domain]=nil,prev
                if b then used[b]=nil end
            end
        end
        return false
    end
    local function bind()
        local ordered={}
        for i,v in ipairs(slots) do ordered[i]=v;v.pos=i end
        table.sort(ordered,function(a,b)
            return #a.domain<#b.domain or (#a.domain==#b.domain and a.pos<b.pos)
        end)
        slots,ordered=ordered,slots
        local ok=assign(1)
        slots=ordered
        return ok
    end
    local counts={}
    local function request(id,mode,parent,tail)
        return {id=id,mode=mode,parent=parent,tail=tail}
    end
    local function expand(q,extra)
        if not tick() then return false end
        if not q then return bind() end
        local min=c.bounds[q.mode][q.id]
        for _,v in ipairs(options(q.id,q.mode)) do
            if v.cost>min+extra or not tick() then break end
            local rest=extra+min-v.cost
            if v.domain then
                local n=counts[v.domain] or 0
                if n<#v.domain and not (q.alias and v.cost==1) then
                    q.domain=v.domain
                    counts[v.domain]=n+1
                    slots[#slots+1]=q
                    if expand(q.tail,rest) then return true end
                    slots[#slots],counts[v.domain],q.domain=nil,n,nil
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
                    if expand(first,rest) then return true end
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
        return {id=q.id,first=a,second=b},sa+sb+1,ra+rb
    end
    local head
    for i=#targets,1,-1 do
        head=request(targets[i],1,nil,head);roots[i]=head
    end
    for extra=0,available-total do
        if expand(head,extra) then
            local plans={}
            for i,root in ipairs(roots) do
                local taken={}
                local node,n,ready=materialize(root,taken)
                plans[i]=result(node,taken,n,n,0,ready)
                plans[i].key=key(c,taken)
            end
            return plans
        end
        if c.visits>=stop then c.cut=true;break end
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
        if #list==0 and c.g.rank[id] and c.visits<c.visitLimit and (id==target or c.full[id] and #c.full[id]==0) then
            local found=complete(c,{id},blocked,id==target and 180000 or 24000)
            if found then insert(list,found[1],width) end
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
                local function combine(a,b)
                    if not next(a.used) and not next(b.used) and c.g.rank[id] then
                        if id==target and not contains(a.node,id) and not contains(b.node,id) then
                            local t={}
                            join(c,id,a,b,t,1)
                            if better(t[1],empty) then empty=t[1] end
                        end
                    else
                        join(c,id,a,b,list,width,true)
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
local function shape(n)
    if n.already or n.future then return end
    if n.offer then return {id=n.id,a=n.offer.a,b=n.offer.b,kind=n.offer.child.species} end
    if n.first then
        local x,y=shape(n.first),shape(n.second)
        if x and y then return {id=n.id,first=x,second=y} end
        return
    end
    return {id=n.id,uid=n.uid,missing=n.missing}
end
local function resumePlan(c,old,root,taken,refresh)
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
        if n.missing then
            if not refresh then return n,0,0,1 end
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
            return {id=id,first=x,second=y,stalled=true},1,0,1
        end
        return {id=id,first=x,second=y},s+t+1,r+u,d+e
    end
    local node,steps,ready,missing=bind(root)
    if node and (not c.g.gates or predict(c,node)~=false) then
        local p=result(node,used,steps+100000*missing,steps,missing,ready)
        p.key=key(c,used)
        return p
    end
end

-- A missing named ingredient can be a whole collapsed branch. Keep one
-- available input per specific species on its way while another pair is
-- advancing. Skip open-ended family slots.
local function pendingInputs(c,info)
    if #info.rows==0 then return end
    local busy=copy(info.held)
    for _,r in ipairs(info.rows) do busy[r.a],busy[r.b]=true,true end
    local queue,seen={},{}
    local function enqueue(id,depth)
        if not seen[id] and (c.g.rank[id] or c.g.carriers[id]) then
            seen[id]=true
            queue[#queue+1]={id,depth}
        end
    end
    for _,d in pairs(info.goals) do
        for kind in pairs(d.needs) do enqueue(kind,0) end
    end
    -- Tie-break overlapping ancestry slots consistently across saves. A
    -- slot for any family is deliberately absent from this queue.
    table.sort(queue,function(a,b) return a[1]<b[1] end)
    local i=1
    while i<=#queue do
        if i%64==0 then c.pulse() end
        local id,depth=table.unpack(queue[i])
        i=i+1
        local held=false
        for _,m in ipairs(c.owned[id] or {}) do
            if c.live[m.id] and not busy[m.id] then
                info.held[m.id],busy[m.id],held=true,true,true
                break
            end
        end
        -- Bound the fallback only. Complete plans retain their full depth.
        if not held and depth<5 then
            for _,r in ipairs(c.rules[id] or {}) do
                if r[2] then
                    enqueue(r[1],depth+1)
                    enqueue(r[2],depth+1)
                end
            end
        end
    end
end

function M.select(scan,offers,wanted,rejected)
    local g=grammar.build(scan.db,scan.input.pulse)
    local c=context(scan,offers,g,rejected)
    c.lean=scan.input.sparseCleanup or (#offers>24000 and not (offers[1].children[1] or {}).score)
    c.eligible={}
    for _,m in ipairs(scan.eligible) do c.eligible[m.id]=true end
    local goals={}
    local wantedSet={}
    local targets=grammar.goals(scan.db,wanted)
    local old=recent[scan.db]
    if old and old.key~=scan.raw.saveKey then old=nil end
    if old then
        for uid,m in pairs(c.live) do
            if old.live[uid] and old.live[uid]~=m.kind then old=nil;break end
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
        table.sort(candidates)
        for _,id in ipairs(candidates) do
            local found=complete(c,{id},{},math.min(180000,800000//#candidates))
            if found then insert(c.full[id],found[1],c.width) end
        end
    end
    for i,id in ipairs(targets) do
        c.pulse("routes",i-1,#targets)
        wantedSet[id]=true
        local p=c.full[id][1] or route(c,id,{})
        local hint=old and old.plans[id]
        local saved=hint and resumePlan(c,old,hint,continued)
        if saved and saved.ready==0 and saved.missing>0 then
            saved=resumePlan(c,old,hint,continued,true)
        end
        -- Reusing an already born ingredient costs no additional pair. A
        -- fresh partial tree with another ready pair can otherwise keep
        -- remaking the same bridge after seven goals have been registered.
        -- Prefer a smaller shortage and never wait for training when the
        -- current native offers can already unlock this entry.
        local keep=saved and (not p or (p.missing>0 and saved.missing>0 and
            (saved.ready>0 or p.ready==0 or p.missing>=saved.missing) and
            (#targets>1 or saved.node.stalled or (saved.missing<=p.missing and saved.steps<p.steps)))
            or (saved.missing==0 and (p.missing>0 or
                (saved.steps<=p.steps and (not p.node.offer or saved.node.offer~=nil)))))
        if keep then
            p=saved
            for uid in pairs(p.used) do continued[uid]=true end
        end
        if p then goals[#goals+1]={id=id,plan=p,continued=keep} end
    end
    -- No slot in the preferences is privileged. Finish a reachable, short
    -- route first; ties stay reproducible over language changes and restarts.
    table.sort(goals,function(a,b)
        if (a.plan.missing==0)==(b.plan.missing==0) and (not not a.continued)~=(not not b.continued) then
            return a.continued==true
        end
        return better(a.plan,b.plan) or (not better(b.plan,a.plan) and a.id<b.id)
    end)
    local owned=c.owned
    local function schedule(order)
        c.draws={}
        c.newborns={}
        c.hasBirth=false
        c.owned=setmetatable({},{__index=owned})
        local info={held={},steps={},rows={},goals={},pedigreePins={},plans={}}
        local blocked,produced={},{}
        local score={0,0,0,0,0,0}
        local conflict=false
        for _,goal in ipairs(order) do
            local p=goal.plan
            local function canShare(n)
                if n.offer then return produced[n.offer.child.species] end
                if n.missing then return produced[n.id] end
                if n.first then return canShare(n.first) or canShare(n.second) end
            end
            if produced[goal.id] then
                -- Registering a species requires its birth, not a dedicated
                -- second living copy when another goal also needs that birth.
                p=result({id=goal.id,already=true},{},0,0,0,0)
            elseif canShare(p.node) then
                p=route(c,goal.id,blocked)
            else
                for uid in pairs(p.used) do
                    if blocked[uid] then conflict=true;p=route(c,goal.id,blocked);break end
                end
            end
            if p then
                if p.missing==0 then score[2]=score[2]+1 end
                if p.ready>0 then score[3]=score[3]+1 end
                if not p.node.missing then score[4]=score[4]+1 end
                score[5],score[6]=score[5]-p.cost,score[6]+p.ready
                -- Store a compact, language-neutral explanation of this exact
                -- branch. Never attach the search tree or its live offer graph
                -- to the view, and never count the target as its own ingredient.
                local desc={remaining=p.steps,ready=p.ready,missing=p.missing,needs={},training={},branches={},
                    minLevel=scan.input.parentContext.policy.minLevel or 10,unresolved=p.node.missing==true,
                    state=p.ready>0 and "ready" or (p.missing>0 and "missing" or "materials")}
                if p.node.first then desc.recipe={p.node.first.id,p.node.second.id} end
                info.plans[goal.id]=shape(p.node)
                info.goals[goal.id]=desc
                local allowance=p.missing>0 and #goals>1 and 2 or math.huge
                local function collect(n)
                    if n.missing then
                        if n.id~=goal.id then desc.needs[n.id]=(desc.needs[n.id] or 0)+1 end
                    elseif n.offer then
                        local o=n.offer
                        if allowance==0 then
                            info.held[o.a],info.held[o.b]=true,true
                            desc.ready=desc.ready-1
                            desc.branches[#desc.branches+1]={out=n.id,a=c.live[o.a].kind,b=c.live[o.b].kind}
                            return
                        end
                        allowance=allowance-1
                        -- The identity of both grandparents matters for a carrier.
                        if g.carriers[n.id] then info.pedigreePins[o.a],info.pedigreePins[o.b]=true,true end
                        local pinned={a=o.a,b=o.b,species=o.child.species,rank=o.child.rank,name=o.child.name,
                            goalSkill=o.child.goalSkill,wantedTarget=goal.id,wantedFinal=wantedSet[o.child.species]==true}
                        info.rows[#info.rows+1]=pinned
                        info.steps[pinned.species]=(info.steps[pinned.species] or 0)+1
                        c.draws[pinned.species]=(c.draws[pinned.species] or 0)+1
                        if pinned.wantedFinal then
                            local id=pinned.species
                            produced[id]=true
                            -- A birth inside another goal's tree already
                            -- occupies its next-generation ingredient slot.
                            if n~=p.node then return end
                            c.hasBirth=true
                            local list=rawget(c.owned,id) or {table.unpack(owned[id] or {})}
                            c.owned[id]=list
                            -- Only the later-generation parent slot can use this
                            -- newborn; it never enters this batch's native offers.
                            local uid="\0birth"..#info.rows
                            local born=predict(c,n)
                            if born then
                                c.newborns[uid]=born
                                list[#list+1]={id=uid,kind=id,future=true}
                            end
                        end
                    elseif n.future then
                        -- A different selected goal supplies this ingredient.
                        -- Include that birth in this goal's remaining work too.
                        desc.shared=desc.shared or {}
                        desc.shared[n.id]=true
                        desc.remaining=desc.remaining+1
                    elseif n.uid then
                        info.held[n.uid]=true
                        local m=c.live[n.uid]
                        if m and g.carriers[n.id] then
                            desc.pedigree=desc.pedigree or {}
                            add(desc.pedigree,n.id,m.kind)
                        end
                        if m and m.level<desc.minLevel then
                            desc.training[m.kind]=(desc.training[m.kind] or 0)+1
                        end
                    elseif n.first then
                        if n.stalled then desc.stalled=(desc.stalled or 0)+1 end
                        collect(n.first);collect(n.second)
                        desc.branches[#desc.branches+1]={out=n.id,a=n.first.id,b=n.second.id}
                    end
                end
                collect(p.node)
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
                        desc.reasons[kind]=c.excluded[kind]
                    end
                end
                for id in pairs(p.used) do blocked[id]=true end
            end
        end
        for _ in pairs(produced) do score[1]=score[1]+1 end
        return info,score,conflict
    end
    local best,score,conflict=schedule(goals)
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
                local candidate,quality=schedule(order)
                if quality[2]>score[2] then best,score=candidate,quality end
            end
        end
        -- Each goal gets a first choice once. Trying a scarce goal early
        -- frees a flexible goal to use its second pair without assigning an
        -- enduring preference to any configured slot.
        for first=2,#goals do
            if goals[first].plan.missing>0 or score[2]>=#goals then break end
            local order={goals[first]}
            for i,g in ipairs(goals) do if i~=first then order[#order+1]=g end end
            local candidate,quality=schedule(order)
            for _,i in ipairs({2,1,5,3,4,6}) do
                if quality[i]~=score[i] then
                    if quality[i]>score[i] then best,score=candidate,quality end
                    break
                end
            end
            if score[1]==#goals then break end
        end
    end
    pendingInputs(c,best)
    local live={}
    for uid,m in pairs(c.live) do live[uid]=m.kind end
    best.hint={key=scan.raw.saveKey,live=live,plans=best.plans}
    best.plans=nil
    if not rejected then recent[scan.db]=best.hint;best.hint=nil end
    best.visits,best.limited=c.visits,c.cut
    for _,desc in pairs(best.goals) do desc.limited=c.cut end
    return best
end

-- Honor only pins present in this stage's eligible native offers. For an
-- explicit talent goal a pin must deliver the requested talent as well.
function M.talent(info,goal)
    local byParent={}
    for _,r in ipairs(info.rows) do byParent[r.a],byParent[r.b]=r,r end
    local function mark(id)
        for _,e in ipairs(goal.offers[id] or {}) do
            local p=byParent[e.a]
            if p and p==byParent[e.b] and not p.goalSkill then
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
    local rejected,best,accepted,bestCount={},nil,{},0
    local function finish(info)
        if not scan.onlyPairs and not scan.resume then recent[scan.db]=info.hint end
        info.hint=nil
        return info
    end
    for attempt=1,4 do
        local info=M.select(scan,snapshot.pairs,scan.wanted,rejected)
        if scan.goal then M.talent(info,scan.goal) end
        if #info.rows==0 or scan.onlyPairs or scan.resume then return finish(best or info) end
        local proposed=info.rows
        if scan.verifyRoute then
            proposed={}
            for _,r in ipairs(info.rows) do
                local ok,why=scan.verifyRoute(r)
                if ok==nil then return nil,why end
                if ok then proposed[#proposed+1]=r else r.unavailable=true end
            end
        end
        local restore=snapshot.savePreviews()
        local safe,err=planner.subset(snapshot,proposed)
        restore()
        if not safe then return nil,err end
        local ok,counts={},{}
        for _,r in ipairs(safe) do
            ok[r.a]=true
            counts[r.wantedTarget]=(counts[r.wantedTarget] or 0)+1
            if r.wantedFinal then counts[r.species]=math.huge end
        end
        local improves=not best or #safe>bestCount
        for id,n in pairs(accepted) do
            if (counts[id] or 0)<n then improves=false end
        end
        if improves then
            best,bestCount,accepted=info,#safe,counts
        end
        best.attempts=attempt
        if #safe==#info.rows then break end
        for _,row in ipairs(info.rows) do
            if not ok[row.a] then
                rejected[row.a]=rejected[row.a] or {}
                local byPair=rejected[row.a]
                byPair[row.b]=byPair[row.b] or {}
                byPair[row.b][row.species]=true
            end
        end
    end
    return finish(best)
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
        elseif not p and not claim[edge.b] and not info.held[edge.a] and not info.held[edge.b] then
            rest[#rest+1]=edge
        end
    end
    local proposed={}
    for _,pin in ipairs(info.rows) do
        if matched[pin] and (not snapshot.maxPairs or #proposed<snapshot.maxPairs) then
            proposed[#proposed+1]=matched[pin]
        end
    end
    local remaining=snapshot.maxPairs and snapshot.maxPairs-#proposed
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
    local checked,held=planner.subset(snapshot,proposed)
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
        end
    end
    for _,g in pairs(info.goals) do
        g.rejected=g.ready<g.proposed
        g.state=g.ready>0 and "ready" or (g.missing>0 and "missing" or "materials")
    end
end
return M
