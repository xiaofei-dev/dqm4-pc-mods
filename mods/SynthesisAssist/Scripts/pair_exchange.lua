-- Recovery pass for ordinary cleanup. Reserve and inheritance checks can remove
-- edges from an otherwise maximum matching. Try short alternating paths on
-- the original individual-ID graph, never on a species-level recipe guess.
local rules=require("parent_policy")
local priority=require("synthesis_priorities")
local mix=require("species_mix")
local batch=require("batch")
local routeGraph=require("species_route_graph")
local M={}

local function network(ids,edges,routed,pulse)
    local links,index={},{}
    for i,id in ipairs(ids) do links[id]={}; index[id]=i end
    for i,edge in ipairs(edges) do
        if i%256==0 then pulse() end
        local a,b=ids[edge.a],ids[edge.b]
        if not routed[a] and not routed[b] then
            table.insert(links[a],{to=b,edge=edge})
            table.insert(links[b],{to=a,edge=edge})
        end
    end
    return links,index
end

-- Give each free individual a share of the work. Probe short and longer
-- paths separately so a dense neighbourhood cannot starve all deeper moves.
local function paths(ids,links,index,rows,depth,pulse,offer)
    local mates,starts={},{}
    for _,r in ipairs(rows) do mates[r.a],mates[r.b]=r,r end
    for _,id in ipairs(ids) do
        if not mates[id] and #links[id]>0 then starts[#starts+1]=id end
    end
    if #starts<2 then return end
    table.sort(starts,function(a,b)
        if #links[a]~=#links[b] then return #links[a]<#links[b] end
        return index[a]<index[b]
    end)
    local order={}
    for i,id in ipairs(starts) do order[id]=i end
    local removed,path={},{}
    for i,start in ipairs(starts) do
        if i==#starts then break end
        local visits,left=0,math.max(1,192//(#starts-1))
        local budget=math.max(64,12000//(#starts-1))
        local function walk(here,step)
            for _,link in ipairs(links[here]) do
                if visits>=budget or left<=0 then return end
                visits=visits+1
                if visits%64==0 then pulse() end
                local other=link.to
                local mate=mates[other]
                path[step]=link.edge
                if step==depth+1 then
                    if order[other] and order[other]>i then
                        left=left-1
                        offer(removed,path)
                    end
                elseif mate and not removed[mate] and not mate.wantedTarget then
                    removed[mate]=true
                    walk(mate.a==other and mate.b or mate.a,step+1)
                    removed[mate]=nil
                end
            end
        end
        walk(start,1)
        pulse()
    end
end

-- Compare the actual inherited trees, including what leaves the paddock.
-- An extra birth must not mask a lost final tree or a new reserve deficit.
local function actual(s,rows,score)
    local delta,context={},s.input.parentContext
    score.graduates,score.coverage,score.combos,score.upgrades=0,0,0,0
    for _,r in ipairs(rows) do
        score.combos=score.combos+#r.combinations
        score.upgrades=score.upgrades+#r.upgrades
        for _,id in ipairs({r.a,r.b}) do
            for _,tree in ipairs(s.byId[id].skills) do delta[tree.id]=(delta[tree.id] or 0)-1 end
        end
        for _,id in ipairs(r.skills) do delta[id]=(delta[id] or 0)+1 end
    end
    for id,d in pairs(delta) do
        local final=s.input.terminal[id]
        if final then score.graduates=score.graduates+d end
        local n=context.stock[id] or 0
        local grouped=context.policy.family and context.policy.family[id]
        local limit=math.max(final and 1 or 0,not grouped and context.policy.thresholds[id] or 0)
        score.coverage=score.coverage+math.min(n+d,limit)-math.min(n,limit)
    end
    for id,d in pairs(rules.poolUse(delta,context.policy)) do
        local floor=context.policy.families and context.policy.families[id] and context.policy.thresholds[id]
        if floor then
            local n=rules.poolCount(context.stock,context.policy,id)
            score.coverage=score.coverage+math.min(n+d,floor)-math.min(n,floor)
        end
    end
    return score
end

local function intact(request,checked)
    if not checked or #checked~=#request then return false end
    local expected,used={},{}
    for _,r in ipairs(request) do expected[r.a]=r end
    for _,r in ipairs(checked) do
        local old=expected[r.a]
        if not old or old.b~=r.b or old.species~=r.species or old.wantedTarget~=r.wantedTarget
            or old.wantedFinal~=r.wantedFinal or r.a==r.b or used[r.a] or used[r.b] then return false end
        used[r.a],used[r.b]=true,true
    end
    return true
end

-- Finalized rows have lists named "upgrades" and "graduates". Never pass
-- one as a scoring edge, where the same keys must be numbers.
local function profile(rows,chosen,known,stock)
    local births,choices={},{}
    for i,row in ipairs(rows) do
        local child=chosen[row]
        births[i],choices[child]=child,child
    end
    return mix.profile(births,choices,known,stock)
end

local function preserves(a,b,layout)
    return a.discoveries>=b.discoveries and a.variety>=b.variety
        and a.retainedPlus>=b.retainedPlus and a.usablePlus>=b.usablePlus
        and priority.compare(a,b,layout)>0
end

function M.improve(s,rows,ids,edges,routed,review)
    local input=s.input
    local pulse,context=input.pulse,input.parentContext
    local stats={before=#rows,added=0,paths=0,reviews=0,reassigned=0}
    local limit=math.min(12,math.max(2,240//(#rows+1)))
    local links,index=network(ids,edges,routed,pulse)
    local layout=priority.layout(input.priorities,false,priority.hasLoss(edges,pulse))
    local known,stock={},{}
    for id,v in pairs(s.raw.registered) do known[id]=v end
    for _,m in ipairs(s.raw.monsters) do
        known[m.kind]=true
        stock[m.kind]=(stock[m.kind] or 0)+1
    end
    local function profiles(plan)
        local chosen,offers={},{}
        for _,r in ipairs(plan) do
            chosen[r]={species=r.species,rank=r.rank} -- Fixed routes are outside the residual graph.
            for _,link in ipairs(links[r.a] or {}) do
                if link.to==r.b then
                    for _,c in ipairs(link.edge.children) do
                        if c.species==r.species then chosen[r],offers[r]=c,link.edge; break end
                    end
                    break
                end
            end
        end
        return chosen,offers
    end
    -- A constrained birth may need a species that another pair can replace
    -- elsewhere. Do not edit incumbent rows or change a pinned offspring.
    local assignTrial=mix.exchangeAssigner(known,stock,pulse,input.priorities,layout)
    local function reassign(plan,chosen,offers)
        local flexible,previous={},{}
        for _,r in ipairs(plan) do
            local e=offers[r]
            if e and not r.wantedTarget and #e.children>1 then
                flexible[#flexible+1]=e
            else
                previous[r.species]=(previous[r.species] or 0)+1
            end
        end
        if #flexible==0 then return end
        stats.reassigned=stats.reassigned+1
        local assigned=assignTrial(flexible,previous)
        for i,r in ipairs(plan) do
            local child=assigned[offers[r]]
            if child and child.species~=r.species then
                local fresh={a=r.a,b=r.b,species=child.species,name=child.name,rank=child.rank}
                plan[i],chosen[fresh]=fresh,child
            end
        end
        return profile(plan,chosen,known,stock)
    end
    while stats.reviews<limit and #rows*2+2<=#s.eligible and
            (not input.maxPairs or #rows<input.maxPairs) do
        local incumbent,offers=profiles(rows)
        local base=profile(rows,incumbent,known,stock)
        local verified=actual(s,rows,{})
        local lists={}
        for depth=0,math.min(3,#rows) do
            local best={}
            lists[#lists+1]=best
            paths(ids,links,index,rows,depth,pulse,function(removed,path)
                stats.paths=stats.paths+1
                pulse()
                local plan,chosen,counts={},{},{}
                local choices=setmetatable({},{__index=offers})
                for _,r in ipairs(rows) do
                    if not removed[r] then
                        plan[#plan+1],chosen[r]=r,incumbent[r]
                        counts[r.species]=(counts[r.species] or 0)+1
                    end
                end
                for _,edge in ipairs(path) do
                    local child
                    for _,c in ipairs(edge.children) do
                        if priority.precedes(c,child,counts,known,stock,edge,input.priorities) then child=c end
                    end
                    local r={a=ids[edge.a],b=ids[edge.b],species=child.species,name=child.name,rank=child.rank}
                    plan[#plan+1],chosen[r],choices[r]=r,child,edge
                    counts[r.species]=(counts[r.species] or 0)+1
                end
                if #rules.limit(plan,context,true)~=#plan then return end
                local score=profile(plan,chosen,known,stock)
                if not preserves(score,base,layout) then
                    if stats.reassigned>=16 then return end
                    score=reassign(plan,chosen,choices)
                    if not score or not preserves(score,base,layout) then return end
                end
                local pos=#best+1
                while pos>1 and priority.compare(score,best[pos-1].score,layout)>0 do pos=pos-1 end
                if pos<=4 then
                    table.insert(best,pos,{plan=plan,score=score})
                    best[5]=nil
                end
            end)
        end
        local found=false
        -- Round-robin the shortlists. A cheap graph score never authorizes a
        -- swap. Rebuild all allocations, including those outside the path.
        for k=1,4 do
            local options={}
            for _,list in ipairs(lists) do
                local option=list[k]
                if option then
                    local at=#options+1
                    while at>1 and priority.compare(option.score,options[at-1].score,layout)>0 do at=at-1 end
                    table.insert(options,at,option)
                end
            end
            for _,option in ipairs(options) do
                if stats.reviews>=limit then break end
                stats.reviews=stats.reviews+1
                local restore=input.savePreviews()
                local checked=review(s,option.plan)
                if intact(option.plan,checked) then
                    local score=actual(s,checked,option.score)
                    if score.graduates>=verified.graduates and score.coverage>=verified.coverage
                        and score.combos>=verified.combos and score.upgrades>=verified.upgrades
                        and batch.prepare(checked,s.raw,s.roomKey or "preview",context.policy,context.stock) then
                        rows,found=checked,true
                        stats.added=stats.added+1
                        break
                    end
                end
                restore()
            end
            if found or stats.reviews>=limit then break end
        end
        if not found then break end
    end
    return rows,stats
end
-- A maximum matching can still repeat a discovery. Start at a missing
-- species and follow the displaced births, even if no two parents are free.
-- Only actual scanned offers are indexed. A route must get the same births,
-- and its held individuals and four-grandparent carriers cannot move.
function M.discover(s,rows,review,materialPairs)
    local input,route=s.input,s.wantedRoute or {}
    local held,fixed=route.held or {},route.pedigreePins or {}
    local shared={}
    for _,goal in pairs(route.goals or {}) do
        for id in pairs(goal.shared or {}) do shared[id]=true end
    end
    local known=priority.known(s.raw,input.previousBirths)
    local stock,pins,bySpecies,links={},{},{},{}
    local stats={offered=0,planned=0,added=0,reviews=0}
    for _,m in ipairs(s.raw.monsters) do
        stock[m.kind]=(stock[m.kind] or 0)+1
    end
    for _,r in ipairs(rows) do if r.wantedTarget then pins[r.species]=true end end
    local function index(t,k,v)
        local list=t[k] or {}
        t[k]=list
        list[#list+1]=v
    end
    local function blocked(id) return held[id] or fixed[id] end
    local offered={}
    for _,pool in ipairs({input.pairs,materialPairs}) do
        for i,e in ipairs(pool) do
            if i%128==0 then input.pulse() end
            for _,c in ipairs(e.children) do
                if not known[c.species] and not offered[c.species] then
                    stats.offered=stats.offered+1
                    offered[c.species]=true
                end
            end
        end
    end
    local function counts()
        local used,born={},{}
        stats.planned=0
        for _,r in ipairs(rows) do
            used[r.a],used[r.b]=r,r
            if not born[r.species] and not known[r.species] then stats.planned=stats.planned+1 end
            born[r.species]=(born[r.species] or 0)+1
        end
        return used,born
    end
    local mates,born=counts()
    if #rows==0 or stats.planned>=stats.offered or input.priorities[1]~="discovery" then return rows,stats end
    -- A route that failed the initial inheritance check is still reserved.
    -- Never turn its unused parents into ordinary cleanup material.
    local withheld={}
    for _,r in ipairs(route.rows or {}) do
        local m=mates[r.a]
        if not m or m~=mates[r.b] or m.wantedTarget~=r.wantedTarget or m.species~=r.species then
            withheld[r.a],withheld[r.b]=true,true
        end
    end
    for i,e in ipairs(input.pairs) do
        if i%128==0 then input.pulse() end
        if not e.routeOnly and not blocked(e.a) and not blocked(e.b) and not withheld[e.a] and not withheld[e.b] then
            index(links,e.a,e)
            index(links,e.b,e)
            for _,c in ipairs(e.children) do
                if not known[c.species] or pins[c.species] then
                    index(bySpecies,c.species,{edge=e,child=c})
                end
            end
        end
    end
    local layout=priority.layout(input.priorities,false,priority.hasLoss(input.pairs,input.pulse))
    local context=input.parentContext
    local function projectedPlus(pair,species)
        local plus=routeGraph.plus(s.byId[pair.a],s.byId[pair.b],context.policy.minLevel or 10)
        return routeGraph.birth(routeGraph.build(s.db,input.pulse),species,plus)
    end
    local before=stats.planned
    local visits,totalProbes,limit=0,0,math.min(12,math.max(3,360//(#rows+1)))
    while stats.planned<stats.offered and stats.reviews<limit and visits<16000 do
        local todo,incumbent={},{}
        for id in pairs(bySpecies) do
            if not known[id] and (born[id] or 0)==0 then todo[#todo+1]=id end
        end
        table.sort(todo,function(a,b)
            if #bySpecies[a]~=#bySpecies[b] then return #bySpecies[a]<#bySpecies[b] end
            return a<b
        end)
        if #todo==0 then break end
        for _,r in ipairs(rows) do
            incumbent[r]={species=r.species,rank=r.rank}
            for i,e in ipairs(links[r.a] or {}) do
                if i%128==0 then input.pulse() end
                if e.a==r.a and e.b==r.b or e.a==r.b and e.b==r.a then
                    for _,c in ipairs(e.children) do if c.species==r.species then incumbent[r]=c;break end end
                    break
                end
            end
        end
        local best,removed,lost,added,taken,replaced,chosen={},{},{},{},{},{},{}
        local budget,probes
        local function consider()
            if #added~=#lost or #added==0 then return end
            probes,totalProbes=probes+1,totalProbes+1
            input.pulse()
            local plan,choices={},{}
            for _,r in ipairs(rows) do
                if not removed[r] then plan[#plan+1],choices[r]=r,incumbent[r] end
            end
            for _,r in ipairs(added) do plan[#plan+1],choices[r]=r,chosen[r] end
            local score=profile(plan,choices,known,stock)
            if score.discoveries<=stats.planned then return end
            local pos=#best+1
            while pos>1 and priority.compare(score,best[pos-1].score,layout)>0 do pos=pos-1 end
            for _,option in ipairs(best) do
                if intact(option.plan,plan) then return end
            end
            if pos<=limit and #rules.limit(plan,context,true)==#plan then
                table.insert(best,pos,{score=score,plan=plan})
                best[limit+1]=nil
            end
        end
        local function displace(r)
            if r and not removed[r] then
                removed[r],lost[#lost+1]=true,r
                born[r.species]=born[r.species]-1
            end
        end
        local function exhausted()
            visits=visits+1
            if visits%64==0 then input.pulse() end
            return visits>budget or probes>=32 or totalProbes>=256
        end
        local function free(id) return not taken[id] and (not mates[id] or removed[mates[id]]) end
        local walk
        local function insert(e,c,pin)
            if taken[e.a] or taken[e.b] then return end
            if pin and (s.byId[e.a].kind==c.species or s.byId[e.b].kind==c.species) then return end
            -- A later recipe may require this birth to satisfy both a parent
            -- cap and a rank-promotion threshold, even across selected goals.
            if pin and (not pin.wantedFinal or pin.wantedTarget~=pin.species or shared[pin.species])
                and projectedPlus(e,c.species)~=projectedPlus(pin,c.species) then return end
            local mark=#lost
            displace(mates[e.a]);displace(mates[e.b])
            local r={a=e.a,b=e.b,species=c.species,name=c.name,rank=c.rank}
            if pin then
                r.wantedTarget,r.wantedFinal,r.alsoTargets=pin.wantedTarget,pin.wantedFinal,pin.alsoTargets
                r.xRouteGoal=pin.xRouteGoal
                replaced[pin]=true
            end
            added[#added+1],chosen[r],taken[e.a],taken[e.b]=r,c,true,true
            born[r.species]=(born[r.species] or 0)+1
            walk()
            born[r.species]=born[r.species]-1
            added[#added],chosen[r],taken[e.a],taken[e.b]=nil,nil,nil,nil
            if pin then replaced[pin]=nil end
            while #lost>mark do
                local old=lost[#lost]
                removed[old],lost[#lost]=nil,nil
                born[old.species]=born[old.species]+1
            end
        end
        walk=function()
            local missing,pin
            for _,r in ipairs(lost) do
                if r.wantedTarget and not replaced[r] then missing,pin=r.species,r;break end
                if not known[r.species] and born[r.species]==0 then missing=r.species end
            end
            if not missing and #added>=#lost then consider();return end
            if #added>=5 then return end
            if missing then
                for _,o in ipairs(bySpecies[missing] or {}) do
                    if exhausted() then return end
                    insert(o.edge,o.child,pin)
                end
                return
            end
            -- Refill a spare slot from the freed endpoints. Prefer direct
            -- joins before extending the path through another incumbent.
            for step=1,2 do
                for _,old in ipairs(lost) do
                    for _,id in ipairs({old.a,old.b}) do
                        if free(id) then
                            for _,e in ipairs(links[id] or {}) do
                                if exhausted() then return end
                                local other=e.a==id and e.b or e.a
                                if not taken[other] and free(other)==(step==1) then
                                    local child
                                    for _,c in ipairs(e.children) do
                                        local score=c.score
                                        if (not known[c.species] or score.graduates>0 or
                                            (score.graduates==0 and score.coverage>=0)) and
                                            priority.precedes(c,child,born,known,stock,e,input.priorities) then child=c end
                                    end
                                    if child then insert(e,child) end
                                end
                            end
                        end
                    end
                end
                if #best>0 then return end
            end
        end
        for i,id in ipairs(todo) do
            if visits>=16000 or totalProbes>=256 then break end
            budget=visits+(16000-visits)//(#todo-i+1)
            probes=0
            for _,o in ipairs(bySpecies[id]) do
                if exhausted() then break end
                insert(o.edge,o.child)
            end
        end
        local accepted=false
        for _,option in ipairs(best) do
            if stats.reviews>=limit then break end
            stats.reviews=stats.reviews+1
            local restore=input.savePreviews()
            local checked=review(s,option.plan)
            if intact(option.plan,checked) and
                batch.prepare(checked,s.raw,s.roomKey or "preview",context.policy,context.stock) then
                rows,accepted=checked,true
                mates,born=counts()
                stats.added=stats.planned-before
                break
            end
            restore()
        end
        if not accepted then break end
    end
    return rows,stats
end
return M
