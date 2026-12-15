-- Last ordinary pass. Added pairs can only use unused parents. Every
-- protected copy they carry must return on that same offspring.
local rules=require("parent_policy")
local priority=require("synthesis_priorities")
local grade=require("species_route_graph").grade
local batch=require("batch")
local M={}

local function freeParents(s,rows,context,surplus,locked)
    local route=s.wantedRoute or {}
    local taken={}
    for _,row in ipairs(rows) do
        taken[row.a],taken[row.b]=true,true
        if row.materialSpare then taken[row.materialSpare]=true end
        if row.materialMate then taken[row.materialMate]=true end
    end
    for _,r in ipairs(route.rows or {}) do taken[r.a],taken[r.b]=true,true end
    local free,starts={},{}
    for i,m in ipairs(s.eligible) do
        local id=m.id
        if not taken[id] and not (locked and locked[id]) and not (route.held and route.held[id]) and
            not (route.pedigreePins and route.pedigreePins[id]) and not (context.blocked and context.blocked[id]) then
            local v={id=id,order=i,member=m,keep={},count=0,edges={},choices=0}
            for _,tree in ipairs(m.skills) do
                local key=rules.key(context.policy,tree.id)
                local reserved=context.policy.thresholds[key]
                -- Preserve every graduate in the first pass. Only a positive
                -- reserve with verified spare stock can release a copy later.
                -- Linear tiers get their slots from pinFamilies, so a legal
                -- promotion can replace a lower tier even at the minimum.
                if (s.input.terminal[tree.id] or reserved and not (context.policy.family or {})[tree.id])
                    and not (surplus and (surplus[key] or 0)>0) then
                    v.count=v.count+1
                    v.keep[tree.id]=true
                end
                if reserved and m.plus<100 then v.train=true end
            end
            -- Display level and enhancement are independent. A max-level
            -- monster or one at its own rank cap can still move up a rank.
            -- Give an unused parent without a quota a turn after carriers.
            if not v.train and m.plus<100 then
                local species=s.db.species[m.kind]
                v.promote=species and priority.promotionRank(m,grade(species.rank))
            end
            free[id]=v
            if surplus or v.train or v.promote then starts[#starts+1]=v end
        end
    end
    return free,starts
end

local function fits(a,b,surplus)
    if not a or not b or a==b or not (surplus or a.train or b.train or a.promote or b.promote) or a.count+b.count>3 then return false end
    for id in pairs(a.keep) do if b.keep[id] then return false end end
    return true
end

local function retained(row,request)
    if not row or row.a~=request.a or row.b~=request.b or row.species~=request.species then return false end
    local inherited={}
    for _,id in ipairs(row.skills) do inherited[id]=true end
    for id in pairs(request.carrySkills or {}) do if not inherited[id] then return false end end
    return true
end

-- A young duplicate may already have taken the only available partner.
-- Prefer its capped twin only for an identical ordinary birth. Changing
-- graph weights before quota allocation can cost otherwise safe pairs.
local function equivalent(s,v,partner,old,e)
    if not old or not v.promote or v.count~=0 or old.rank<=v.promote then return end
    local incoming,mate=v.member,s.byId[partner]
    local outgoing=s.byId[old.a==partner and old.b or old.a]
    if outgoing.kind~=incoming.kind or priority.promotionRank(outgoing,v.promote)
        or #outgoing.skills~=#incoming.skills then return end
    if s.claims and (s.claims[incoming.id] or s.claims[outgoing.id] or s.claims[partner]) then return end
    for i,t in ipairs(incoming.skills) do
        local before=outgoing.skills[i]
        if t.id~=before.id or t.points<before.points then return end
    end
    local x,y,plus=priority.enhancement(incoming,mate,old.rank)
    local ox,oy,previous=priority.enhancement(outgoing,mate,old.rank)
    if not plus or not previous or plus<=math.max(incoming.plus,mate.plus)
        or plus<previous or x<ox or y<oy then return end
    for _,child in ipairs(e.children) do
        if child.species==old.species and child.rank==old.rank then return true end
    end
end

local function sameBirth(before,row)
    if not row or row.species~=before.species or row.spend~=before.spend
        or #row.skills~=#before.skills or #row.upgrades~=#before.upgrades
        or #row.combinations~=#before.combinations then return false end
    for i,id in ipairs(row.skills) do
        if id~=before.skills[i] or row.skillPoints[i]<before.skillPoints[i] then return false end
    end
    return true
end

local function extend(s,rows,review,offers,locked)
    local input=s.input
    local ctx=input.parentContext
    if not input.smart or not input.terminal or not input.savePreviews or not ctx
        or s.goal or s.resume or s.onlyPairs
        or input.maxPairs or input.prioritizeCopies then return rows end
    -- Ordinary cleanup may spend only the surplus left by the verified
    -- prefix. A new birth cannot supply the budget for a second pair.
    local surplus
    if offers then
        surplus=rules.budget(ctx.stock,ctx.policy)
        for _,r in ipairs(rows) do
            if not rules.pair(s.byId[r.a],s.byId[r.b],rules.forRow(ctx.policy,r),surplus,true,r.skills) then return rows end
        end
    end
    local pool=offers or input.pairs
    local free,starts=freeParents(s,rows,ctx,surplus,locked)
    if #starts==0 then return rows end
    local pulse=input.pulse or function() end
    local goals=s.wantedRoute and s.wantedRoute.goals
    local known=priority.known(s.raw,input.previousBirths) or {}
    local stock,births={},{}
    for _,m in ipairs(s.raw.monsters) do stock[m.kind]=(stock[m.kind] or 0)+1 end
    for _,r in ipairs(rows) do births[r.species]=(births[r.species] or 0)+1 end
    local function better(x,y)
        if x.twos~=y.twos then return x.twos>y.twos end
        if priority.precedes(x.child,y.child,births,known,stock,x.edge,input.priorities,y.edge) then return true end
        if priority.precedes(y.child,x.child,births,known,stock,y.edge,input.priorities,x.edge) then return false end
        if x.gain~=y.gain then return x.gain>y.gain end
        return x.order<y.order
    end
    local function offer(list,c)
        if #list==8 and not better(c,list[8]) then return end
        local pos=#list+1
        while pos>1 and better(c,list[pos-1]) do pos=pos-1 end
        table.insert(list,pos,c); list[9]=nil
    end
    local function gain(a,b,child)
        if goals and goals[child.species] then return end
        local _,_,plus=priority.enhancement(a.member,b.member,child.rank)
        local left,right=a.member.plus,b.member.plus
        if surplus and plus and plus>=math.max(left,right) then return plus-math.max(left,right) end
        if plus and plus>=math.max(left,right) and ((a.train and plus>left) or (b.train and plus>right)) then
            return (a.train and plus-left or 0)+(b.train and plus-right or 0)
        end
        -- With no reserve to train, require a genuine rank promotion and a
        -- net gain after applying the offered child's cap, not just its bonus.
        if plus and plus>math.max(left,right)
            and ((a.promote and child.rank>a.promote) or (b.promote and child.rank>b.promote)) then
            return plus-math.max(left,right)
        end
    end
    local function link(v,i,n)
        if not (surplus or v.train or v.promote) then return end
        v.edges[#v.edges+1]=i
        v.choices=math.min(8,v.choices+n)
    end
    local occupied={}
    for i,row in ipairs(rows) do
        if not row.wantedTarget and not row.goalSkill and not row.materialParent and not row.carrySkills
            and not row.routeCarry and not row.routeSwap and row.spend==0 then
            occupied[row.a],occupied[row.b]=i,i
        end
    end
    -- The second pass revisits the original lean offers for unmatched
    -- parents only. No new offspring queries or quadratic skill scoring.
    for i,e in ipairs(pool) do
        if i%128==0 then pulse() end
        local a,b=free[e.a],free[e.b]
        if not e.routeOnly and fits(a,b,surplus) and rules.pair(a.member,b.member,ctx.policy,surplus or ctx.quota) then
            local count=0
            for _,child in ipairs(e.children) do
                if gain(a,b,child) then count=count+1 end
            end
            if count>0 then link(a,i,count);link(b,i,count) end
        elseif not surplus and not e.routeOnly and (a or b) then
            local v,other=a or b,a and e.b or e.a
            local slot=occupied[other]
            if slot and equivalent(s,v,other,rows[slot],e)
                and rules.pair(v.member,s.byId[other],ctx.policy,ctx.quota) then
                v.twins=v.twins or {}
                v.twins[#v.twins+1]={slot=slot,edge=e}
            end
        end
    end
    -- Rank only when this parent gets its turn. Occupied partners must
    -- not consume its eight slots. Each edge is revisited at most twice.
    local tried={}
    local function available(v)
        local list={}
        for j,i in ipairs(v.edges) do
            if j%64==0 then pulse() end
            local e=pool[i]
            local a,b=free[e.a],free[e.b]
            if a and b and (not surplus or rules.pair(a.member,b.member,ctx.policy,surplus)) then
                for _,child in ipairs(e.children) do
                    local delta=gain(a,b,child)
                    if delta and not (tried[i] and tried[i][child.species]) then
                        offer(list,{edge=e,child=child,order=i,gain=delta,twos=(#a.member.skills==2 and 1 or 0)+(#b.member.skills==2 and 1 or 0)})
                    end
                end
            end
        end
        return list
    end
    table.sort(starts,function(a,b)
        local x,y=#a.member.skills==2,#b.member.skills==2
        if x~=y then return x end
        if a.train~=b.train then return a.train==true end
        if a.choices~=b.choices then return a.choices<b.choices end
        if a.member.plus~=b.member.plus then return a.member.plus<b.member.plus end
        return a.order<b.order
    end)
    local stats={added=0,reviews=0,promoted=0}
    if surplus then s.refill=stats else s.enhancement=stats end
    local result={table.unpack(rows)}
    local restore=input.savePreviews()
    local previous=s.enhancePins
    s.enhancePins={}
    if surplus then for uid,pin in pairs(previous or {}) do s.enhancePins[uid]=pin end end
    local limit=math.min(96,2*#starts+4)
    for _,v in ipairs(starts) do
        if stats.reviews>=limit then break end
        if free[v.id] then
            for _,c in ipairs(available(v)) do
                local e,child=c.edge,c.child
                local a,b=free[e.a],free[e.b]
                if a and b and stats.reviews<limit then
                    stats.reviews=stats.reviews+1
                    tried[c.order]=tried[c.order] or {}
                    tried[c.order][child.species]=true
                    pulse()
                    local keep={}
                    for id in pairs(a.keep) do keep[id]=true end
                    for id in pairs(b.keep) do keep[id]=true end
                    if surplus then
                        -- A duplicate still needs one slot if only one
                        -- spare remains. Pin against the remaining budget.
                        local held={}
                        for _,parent in ipairs({a.member,b.member}) do
                            for _,t in ipairs(parent.skills) do
                                local id=t.id
                                held[id]=(held[id] or 0)+1
                                if not (ctx.policy.family or {})[id] and surplus[id] and held[id]>surplus[id] then keep[id]=true end
                            end
                        end
                    end
                    local request={a=e.a,b=e.b,species=child.species,rank=child.rank,name=child.name,
                        carrySkills=(next(keep) or surplus) and keep or nil}
                    s.enhancePins[e.a]=request.carrySkills and request or nil
                    -- An independent subset must keep every copy. This
                    -- cannot borrow a slot or a skill from an earlier birth.
                    local checked=review(s,{request})
                    local r=checked and checked[1]
                    if retained(r,request) and (not surplus or rules.pair(a.member,b.member,ctx.policy,surplus,true,r.skills)) then
                        result[#result+1]=r
                        stats.added=stats.added+1
                        free[e.a],free[e.b]=nil,nil
                        break
                    end
                    s.enhancePins[e.a]=nil
                end
            end
        end
    end
    -- Never spend a review on a swap while another pair could be added.
    local swapLimit=math.min(limit,stats.reviews+12)
    for _,v in ipairs(starts) do
        if stats.reviews>=swapLimit then break end
        if v.twins and free[v.id] then
            for _,option in ipairs(v.twins) do
                local i,e=option.slot,option.edge
                if stats.reviews>=swapLimit then break end
                if rows[i]==result[i] then
                    stats.reviews=stats.reviews+1
                    pulse()
                    local undo=input.savePreviews()
                    local old=rows[i]
                    local checked=review(s,{{a=e.a,b=e.b,species=old.species,name=old.name,rank=old.rank}})
                    local row=checked and checked[1]
                    if sameBirth(old,row) and row.a==e.a and row.b==e.b then
                        result[i],free[v.id]=row,nil
                        stats.promoted=stats.promoted+1
                        break
                    end
                    undo()
                end
            end
        end
    end
    -- Recheck the full original stock budget and all material witnesses.
    if (stats.added==0 and stats.promoted==0) or (s.wantedRoute and require("route_materials").invalid(s,result))
        or not batch.prepare(result,s.raw,s.roomKey or "preview",ctx.policy,ctx.stock) then
        stats.added,stats.promoted=0,0
        s.enhancePins=previous
        restore()
        return rows
    end
    input.withheld=math.max(0,(input.withheld or 0)-stats.added)
    for i=#rows+1,#result do
        local id=result[i].species
        if s.discovery and not known[id] and not births[id] then s.discovery.planned=s.discovery.planned+1 end
        births[id]=(births[id] or 0)+1
    end
    return result
end

function M.extend(s,rows,review,offers,locked)
    rows=extend(s,rows,review,nil,locked)
    if offers and #s.eligible>=2*#rows+2 then
        local ctx=s.input.parentContext
        local refill=s.input.sparseCleanup or (s.input.withheld or 0)>0
        -- A net decrease in graduate copies can be filtered out before
        -- matching, so withheld may be zero even with a legal spare.
        if not refill and ctx then
            for id,floor in pairs(ctx.policy.thresholds) do
                if rules.poolCount(ctx.stock,ctx.policy,id)>floor then refill=true; break end
            end
        end
        if refill then rows=extend(s,rows,review,offers,locked) end
    end
    return rows
end
return M
