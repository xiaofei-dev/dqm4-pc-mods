-- Cleanup may use one distant route parent only if its role survives.
-- A new child cannot fill any other slot in the current generation.
local graph=require("species_route_graph")
local safety=require("parent_policy")
local priority=require("synthesis_priorities")
local batch=require("batch")
local M={}

-- Shortlisted scans normally throw away all held edges. Save a bounded,
-- evenly spaced sample of actual offers, without another game query.
function M.sample(s)
    if s.goal or s.onlyPairs or s.resume or not s.wantedRoute then return end
    local held=s.wantedRoute.held
    local assigned,pins=s.wantedRoute.taskSlots or {},s.wantedRoute.pedigreePins or {}
    local pool={}
    for _,d in pairs(s.wantedRoute.goals) do
        for uid,spec in pairs(d.deferred or {}) do
            if held[uid] and d.held[uid] then
                local m=s.byId and s.byId[uid]
                pool[uid]={n=0,kind=spec.carry and m and m.kind}
            end
        end
    end
    if not next(pool) then return end
    local function owner(e)
        if not e.routeOnly then
            if not held[e.b] and not assigned[e.b] and not pins[e.b] then return pool[e.a] end
            if not held[e.a] and not assigned[e.a] and not pins[e.a] then return pool[e.b] end
        end
    end
    for i,e in ipairs(s.input.pairs) do
        if i%256==0 then s.input.pulse() end
        local p=owner(e)
        if p then
            -- Anchor the sample at a witnessed same-species offer. A rare
            -- legal carry should not fall between two sample positions.
            if p.kind and not p.first then
                for _,v in ipairs(e.children or {}) do
                    if v.species==p.kind then p.first=p.n;break end
                end
            end
            p.n=p.n+1
        end
    end
    local sample={}
    for i,e in ipairs(s.input.pairs) do
        if i%256==0 then s.input.pulse() end
        local p=owner(e)
        if p then
            local j=p.i or 0
            p.i=j+1
            if (j-(p.first or 0))*16%p.n<16 then sample[#sample+1]=e end
        end
    end
    return sample
end

local function burden(s,skills,quota)
    local n=0
    for _,t in ipairs(skills) do
        local id=type(t)=="table" and t.id or t
        if s.input.terminal[id] or quota[safety.key(s.input.parentContext.policy,id)]==0 then n=n+1 end
    end
    return n
end

-- Debit only actual losses on original parents. A future birth never
-- pays for another pair. Check remaining inheritance space before any
-- extra native preview, especially on near-empty cleanup scans.
local function remaining(s,rows)
    local ctx=s.input.parentContext
    local quota=safety.budget(ctx.stock,ctx.policy)
    for _,r in ipairs(rows) do
        if not safety.pair(s.byId[r.a],s.byId[r.b],safety.forRow(ctx.policy,r),quota,true,r.skills) then return end
    end
    return quota
end

local function fits(s,role,partner,quota,spare)
    local a,b=s.byId[role.id],s.byId[partner]
    if not safety.pair(a,b,s.input.parentContext.policy,quota) then return false end
    if spare then return true end
    -- With no spare, the same species must remain usable. A partner
    -- bringing extra mandatory slots cannot possibly meet that bound.
    return burden(s,b.skills,quota)==0
end

local function roles(s,free,eligible,quota)
    local route=s.wantedRoute
    local shared={}
    for _,d in pairs(route.goals) do
        for id in pairs(d.shared or {}) do shared[id]=true end
    end
    local g=graph.build(s.db,s.input.pulse)
    local ancestry=s.raw.pedigree or require("species_pedigree").known(s.raw)
    local result,seen={},{}
    local function carrier(id)
        local p=ancestry[id]
        return p and p[1] and p[2] and g.carriers[graph.carrier(p[1],p[2])]
    end
    local spares={}
    for _,m in ipairs(s.eligible) do
        -- A checklist credit is already committed, even without a hard lock.
        if carrier(m.id) or (route.pedigreePins or {})[m.id] or (route.taskSlots or {})[m.id] then free[m.id]=nil
        elseif free[m.id] then spares[#spares+1]=m end
    end
    table.sort(spares,function(a,b) return a.id<b.id end)
    for target,d in pairs(route.goals) do
        for uid,slot in pairs(d.held) do
            local spec=d.deferred and d.deferred[uid]
            if seen[uid] then result[uid]=nil
            elseif spec and eligible[uid] and route.held[uid] and not g.carriers[slot]
                and not carrier(uid) and not (route.pedigreePins or {})[uid]
                and not d.treeLocked and not (s.input.parentContext.policy.treeLocks or {})[target]
                and not d.gateTrainingById and not d.shared and not shared[target]
                and not (d.blockers and d.blockers.reserve and not spec.loose) then
                local m=s.byId[uid]
                local cost=burden(s,m.skills,quota)
                local role={id=uid,kind=m.kind,target=target,goal=d,slot=slot,mate=spec.mate,spares={},
                    carry=(spec.loose or spec.carry) and not spec.mate and (d.missing or 0)>0}
                local family={}
                if spec.family and graph.familySlot(slot) then
                    for _,r in ipairs(g.rules[slot] or {}) do family[r[1]]=true end
                end
                for i,other in ipairs(spares) do
                    if i%128==0 then s.input.pulse() end
                    -- Rebinding a known promotion or complete route must
                    -- preserve its forecast, including enhancement thresholds.
                    if (other.kind==m.kind or family[other.kind]) and
                        (role.carry or spec.mate or (other.level==m.level and other.plus==m.plus)) and
                        burden(s,other.skills,quota)<=cost then
                        role.spares[#role.spares+1]=other.id
                        if #role.spares>=16 then break end
                    end
                end
                if role.carry or #role.spares>0 then result[uid]=role end
            end
            seen[uid]=true
        end
    end
    return result
end

local function rebind(route,role,other)
    local d,uid=role.goal,role.id
    route.held[uid],d.held[uid]=nil,nil
    if other then
        route.held[other],d.held[other]=true,role.slot
    else
        -- Keep exactly one checklist credit across preview, exclusion and
        -- confirmation. The replacement is not a live parent this batch.
        route.taskSlots=route.taskSlots or {}
        route.taskSlots[uid]=role.kind
    end
    for _,group in pairs(d.supplyHolds or {}) do
        if group[uid] then
            group[uid]=nil
            if other then group[other]=true end
        end
    end
    if not other and graph.familySlot(role.slot) then
        for _,row in ipairs(d.familyReserves or {}) do
            if row.slot==role.slot then row.held=math.max(0,row.held-1) end
        end
    end
end

-- Don't lose an endgame tree to increase this batch. Require a useful
-- outcome on the actual child, including after a manual selection edit.
local function worthwhile(s,r,parent,known)
    local n=0
    for _,uid in ipairs({r.a,r.b}) do
        for _,sk in ipairs(s.byId[uid].skills) do
            if s.input.terminal[sk.id] then n=n+1 end
        end
    end
    if #r.graduates~=n then return #r.graduates>n end
    if not known[r.species] or #r.upgrades>0 then return true end
    local _,_,plus=priority.enhancement(s.byId[r.a],s.byId[r.b],r.rank)
    return r.species==parent.kind and plus and plus>parent.plus
end

-- Keep every existing pair, including its inherited trees. If the extra
-- candidate changes any of them, fall back to the original preview.
local function accepts(s,original,checked,candidate,replacement,known)
    if not checked or #checked~=#original+1 then return false end
    local byId={}
    for _,r in ipairs(checked) do byId[r.a]=r end
    for _,r in ipairs(original) do
        local n=byId[r.a]
        if not n or n.b~=r.b or n.species~=r.species or n.wantedTarget~=r.wantedTarget
            or #r.skills~=#n.skills or n.spend~=r.spend then return false end
        for i,id in ipairs(r.skills) do
            if id~=n.skills[i] or n.skillPoints[i]~=r.skillPoints[i] then return false end
        end
    end
    local r=byId[candidate.edge.a]
    if not r or r.b~=candidate.edge.b or r.species~=candidate.child.species or r.wantedTarget then return false end
    local ctx=s.input.parentContext
    local quota=remaining(s,checked)
    local role=candidate.role
    if not quota or not worthwhile(s,r,s.byId[role.id],known) then return false end
    if candidate.spare then
        candidate.spare=replacement(role,candidate.partner,quota)
        if not candidate.spare then return false end
    elseif burden(s,r.skills,quota)>burden(s,s.byId[role.id].skills,quota) then return false end
    r.materialParent,r.materialSpare,r.materialMate=role.id,candidate.spare,role.mate
    if batch.prepare(checked,s.raw,s.roomKey or "preview",ctx.policy,ctx.stock) then return quota end
end

-- Excluding a pair can change the inheritance chosen for other rows.
-- Only keep an optional pair if its material still fits after that edit.
function M.invalid(s,rows)
    local quota,known
    local invalid
    for _,r in ipairs(rows) do
        if r.materialParent then
            quota=quota or remaining(s,rows)
            known=known or priority.known(s.raw,s.input.previousBirths) or {}
            local original=s.byId[r.materialParent]
            local skills=r.materialSpare and s.byId[r.materialSpare].skills or r.skills
            if not quota or (not r.materialSpare and r.species~=original.kind)
                or not worthwhile(s,r,original,known) or burden(s,skills,quota)>burden(s,original.skills,quota)
                or (r.materialMate and not safety.pair(s.byId[r.materialMate],s.byId[r.materialSpare],
                    s.input.parentContext.policy,quota)) then
                invalid=invalid or {}
                invalid[r.a]=true
            end
        end
    end
    return invalid
end

-- Only inspect leftovers. No existing goal, skill lock, ranked pairing,
-- recovery or user selection can be displaced by this pass.
function M.extend(s,rows,review,sample,score)
    local input,route=s.input,s.wantedRoute
    if not route or not next(route.held) or not input.smart or s.goal or s.onlyPairs or s.resume or
        input.maxPairs or not input.terminal or not input.savePreviews then return rows end
    local used,eligible,free,stock,births={},{},{},{},{}
    for _,r in ipairs(rows) do
        used[r.a],used[r.b]=true,true
        births[r.species]=(births[r.species] or 0)+1
    end
    for _,r in ipairs(route.rows) do used[r.a],used[r.b]=true,true end
    for _,m in ipairs(s.raw.monsters) do stock[m.kind]=(stock[m.kind] or 0)+1 end
    for _,m in ipairs(s.eligible) do
        if not used[m.id] and not (input.parentContext.blocked or {})[m.id] then
            eligible[m.id]=true
            if not route.held[m.id] then free[m.id]=true end
        end
    end
    if not next(free) then return rows end
    local quota=remaining(s,rows)
    if not quota then return rows end
    local mobile=roles(s,free,eligible,quota)
    local stats={swapped=0,carried=0,reviews=0}
    s.materialReuse=stats
    if not next(mobile) then return rows end
    local known=priority.known(s.raw,input.previousBirths) or {}
    -- Paused pairs need a witnessed replacement cross. Sparse scans
    -- discarded the full score graph, so leave those pairs alone.
    local witnesses={}
    if not input.sparseCleanup then
        for uid,role in pairs(mobile) do
            if role.mate and route.held[role.mate] then witnesses[role.mate]={role=role} end
        end
        if next(witnesses) then
            local function witness(edge,a,b)
                local w=witnesses[a]
                if w and free[b] then
                    for _,v in ipairs(edge.children) do
                        if v.species==w.role.slot then
                            -- The same child at a different enhancement can
                            -- invalidate a later promotion or exceed the cap.
                            local _,_,before=priority.enhancement(s.byId[a],s.byId[w.role.id],v.rank)
                            local _,_,after=priority.enhancement(s.byId[a],s.byId[b],v.rank)
                            if before and before==after then w[b]=true end
                            break
                        end
                    end
                end
            end
            for i,e in ipairs(input.pairs) do
                if i%256==0 then input.pulse() end
                if not e.routeOnly then witness(e,e.a,e.b);witness(e,e.b,e.a) end
            end
        end
    end
    local function replacement(role,partner,budget)
        local w=role.mate and witnesses[role.mate]
        local best
        local limit=burden(s,s.byId[role.id].skills,budget)
        for _,id in ipairs(role.spares) do
            if free[id] and id~=partner and (not role.mate or (w and w[id] and
                    safety.pair(s.byId[role.mate],s.byId[id],input.parentContext.policy,budget))) then
                local cost=burden(s,s.byId[id].skills,budget)
                if cost<=limit and (not best or cost<limit) then best,limit=id,cost end
            end
        end
        return best
    end
    local function prefers(a,b)
        return priority.precedes(a.child,b.child,births,known,stock,a.edge,input.priorities,b.edge)
    end
    local function better(a,b)
        if input.priorities[1]=="discovery" then
            local function new(v) return not known[v.child.species] and not births[v.child.species] end
            if new(a)~=new(b) then return new(a) end
        end
        if (not a.spare)~=(not b.spare) then return a.spare~=nil end
        if prefers(a,b) then return true end
        if prefers(b,a) then return false end
        return a.order<b.order
    end
    local candidates={}
    local function offer(edge,role,partner,i)
        local spare=replacement(role,partner,quota)
        if not spare and not role.carry then return end
        if not fits(s,role,partner,quota,spare) then return end
        if sample then
            local choices={}
            for j,v in ipairs(edge.children) do choices[j]=v.species end
            local ok,full=score(s,{edge.a,edge.b},choices,true)
            if not ok or not full then return end
            edge=full
        end
        local best
        for _,v in ipairs(edge.children) do
            local gain=priority.value(edge,v,"graduates")
            local valid=gain>0 or (gain==0 and priority.value(edge,v,"coverage")>=0)
            if valid and not spare then
                local _,_,plus=priority.enhancement(s.byId[edge.a],s.byId[edge.b],v.rank)
                valid=v.species==role.kind and plus and plus<=safety.effectiveMax(input.parentContext.policy)
                    and (plus>s.byId[role.id].plus or gain>0 or priority.value(edge,v,"upgrades")>0)
            end
            if valid and priority.precedes(v,best,births,known,stock,edge,input.priorities) then best=v end
        end
        if best then candidates[#candidates+1]={edge=edge,child=best,role=role,partner=partner,spare=spare,order=i} end
    end
    for i,e in ipairs(sample or input.pairs) do
        if i%64==0 then input.pulse() end
        if not e.routeOnly then
            if mobile[e.a] and free[e.b] then offer(e,mobile[e.a],e.b,i)
            elseif mobile[e.b] and free[e.a] then offer(e,mobile[e.b],e.a,i) end
        end
    end
    -- Keep native work bounded even when hundreds of rows already exist.
    local limit=math.max(2,math.min(16,320//(#rows+1)))
    local attempted={}
    while stats.reviews<limit do
        local best
        for i,v in ipairs(candidates) do
            if i%128==0 then input.pulse() end
            local role=v.role
            if mobile[role.id] and free[v.partner] and not attempted[v] then
                if v.spare and not free[v.spare] then
                    v.spare=replacement(role,v.partner,quota)
                    if not v.spare then attempted[v]=true end
                end
                if not attempted[v] and (not best or better(v,best)) then best=v end
            end
        end
        if not best then break end
        attempted[best]=true
        local role,e,v=best.role,best.edge,best.child
        local request={table.unpack(rows)}
        request[#request+1]={a=e.a,b=e.b,species=v.species,name=v.name,rank=v.rank,
            routeSwap=best.spare and role.target,routeCarry=not best.spare and role.target or nil}
        local restore=input.savePreviews()
        stats.reviews=stats.reviews+1
        local checked=review(s,request)
        local nextQuota=accepts(s,rows,checked,best,replacement,known)
        if nextQuota then
            rows,quota=checked,nextQuota
            if best.spare then
                free[best.spare]=nil
                stats.swapped=stats.swapped+1
            else stats.carried=stats.carried+1 end
            free[best.partner],mobile[role.id]=nil,nil
            if role.mate then mobile[role.mate]=nil end
            rebind(route,role,best.spare)
            require("species_routes").forgetPlan(s.db,role.target,s)
            if not births[v.species] and not known[v.species] and s.discovery then
                s.discovery.planned=s.discovery.planned+1
            end
            births[v.species]=(births[v.species] or 0)+1
        else restore() end
    end
    return rows
end
return M
