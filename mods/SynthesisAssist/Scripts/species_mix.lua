-- Optimize offspring species across legal parent pairs under the selected preferences.
local M={}

local function copyCounts(source)
    local counts={}
    for id,n in pairs(source or {}) do counts[id]=n end
    return counts
end

local policy=require("synthesis_priorities")
local additive,value,compareSpecies=policy.additive,policy.value,policy.precedes
M.precedes=compareSpecies

-- Seed an alternative full-roster matching with disjoint species assignments.
-- Each species contributes at most one discovery and one variety bonus here.
function M.discoveryHints(edges,known,pulse,priorities,prior)
    priorities=policy.normalize(priorities)
    local opportunities,ids={},{}
    local counts,stock=prior or {},{}
    for i,edge in ipairs(edges) do
        if pulse and i%256==0 then pulse() end
        for _,child in ipairs(edge.children) do
            local id=child.species
            if (counts[id] or 0)==0 then
                if not opportunities[id] then opportunities[id]={}; ids[#ids+1]=id end
                local list=opportunities[id]
                list[#list+1]={edge=edge,child=child}
            end
        end
    end
    if #ids==0 or (#ids==1 and known[ids[1]]) then return nil end
    local discoveryFirst=false
    for _,id in ipairs(priorities) do
        if id=="discovery" then discoveryFirst=true; break end
        if id=="diversity" then break end
    end
    table.sort(ids,function(a,b)
        if discoveryFirst and (not known[a])~=(not known[b]) then return not known[a] end
        if #opportunities[a]~=#opportunities[b] then return #opportunities[a]<#opportunities[b] end
        if type(a)~=type(b) then return type(a)=="number" end
        return a<b
    end)
    local hints,used={},{}
    for _,id in ipairs(ids) do
        if pulse then pulse() end
        local best
        for _,offer in ipairs(opportunities[id]) do
            local e=offer.edge
            if not used[e.a] and not used[e.b] and (not best or
                compareSpecies(offer.child,best.child,counts,known,stock,e,priorities,best.edge)) then best=offer end
        end
        if best then
            used[best.edge.a],used[best.edge.b]=true,true
            hints[best.edge]={child=best.child,discovery=known[id] and 0 or 1,variety=1,spread=0}
        end
    end
    return hints
end

-- Keep gains in the fixed order expected by policy.precedes. Intermediate
-- paths to the same species differ only in their additive fields, but those
-- fields must be compared in the player's order, even for a displaced birth.
local zero,index={},{}
for i,field in ipairs(additive) do zero[i],index[field]=0,i end
local function gainOrder(layout)
    local order={}
    for _,field in ipairs(layout) do
        if index[field] then order[#order+1]=index[field] end
    end
    return order
end
local function betterGain(base,e,c,sign,incumbent,order)
    if incumbent then
        local improves=false
        for _,i in ipairs(order) do
            local v=base[i]+sign*value(e,c,additive[i])
            if v~=incumbent[i] then
                if v<incumbent[i] then return end
                improves=true
                break
            end
        end
        if not improves then return end
    end
    local total={}
    for i,f in ipairs(additive) do total[i]=base[i]+sign*value(e,c,f) end
    return total
end

local function bestOffer(start,chosen,holders,counts,known,stock,pulse,priorities,order)
    local queue,offeredBy,arrival={start},{},{[start]=zero}
    local best,head=nil,1
    local queued={[start]=true}
    while head<=#queue do
        local edge=queue[head]
        head=head+1
        queued[edge]=nil
        if pulse and head%64==0 then pulse() end
        for _,child in ipairs(edge.children) do
            local id=child.species
            if chosen[edge]~=child then
                local gain=betterGain(arrival[edge],edge,child,1,offeredBy[id] and offeredBy[id].gain,order)
                if gain then
                    offeredBy[id]={edge=edge,child=child,gain=gain}
                    for _,holder in ipairs(holders[id] or {}) do
                        local net=betterGain(gain,holder,chosen[holder],-1,arrival[holder],order)
                        if net then
                            arrival[holder]=net
                            if not queued[holder] then queue[#queue+1]=holder; queued[holder]=true end
                        end
                    end
                end
            end
        end
    end
    -- Intermediate reassignments preserve species totals but may exchange
    -- innate talents or shift a rank downgrade to higher-plus parents.
    for id,offer in pairs(offeredBy) do
        if not best or compareSpecies(offer.child,best,counts,known,stock,offer.edge,priorities,
            offeredBy[best.species].edge,offer.gain,offeredBy[best.species].gain) then best=offer.child end
    end
    return best,offeredBy
end

-- The alternating search can reach an older pair only through a species
-- it offered. Replaying the same path requires the same prior counts and
-- ordered holders for every species it reached, including the losing offers.
local function sameInputs(inputs,chosen,holders,counts,snapshots)
    for _,old in ipairs(inputs) do
        local id=old.id
        if snapshots[id]~=old then
            local list=holders[id]
            if old.count~=(counts[id] or 0) or #old~=(list and #list*2 or 0) then return false end
            for i=1,#old,2 do
                local edge=list[(i+1)//2]
                if edge~=old[i] or chosen[edge]~=old[i+1] then return false end
            end
            snapshots[id]=old
        end
    end
    return true
end

-- Charge the entire exchange, including entries superseded by later trials.
-- Each new record, path step and holder snapshot pays for table overhead as
-- well as references. On exhaustion the caller drops all cached records.
local exchangeBudget=524288
local function remember(memo,start,best,offers,chosen,holders,counts,snapshots)
    local remaining=memo.remaining-12
    local inputs,path={},{}
    local id=best.species
    while id do
        remaining=remaining-6
        if remaining<0 then return false end
        local offer=offers[id]
        path[id]={edge=offer.edge,child=offer.child}
        id=chosen[offer.edge] and chosen[offer.edge].species
    end
    for id in pairs(offers) do
        local snap=snapshots[id]
        local list=holders[id]
        remaining=remaining-1
        if not snap then remaining=remaining-6-2*(list and #list or 0) end
        if remaining<0 then return false end
        if not snap then
            snap={id=id,count=counts[id] or 0}
            for _,edge in ipairs(list or {}) do
                snap[#snap+1]=edge
                snap[#snap+1]=chosen[edge]
            end
            snapshots[id]=snap
        end
        inputs[#inputs+1]=snap
    end
    memo.remaining=remaining
    memo.records[start]={best=best,path=path,inputs=inputs}
    return true
end

-- Each augmentation adds exactly one species to the batch totals. Moving an
-- earlier assignment along the alternating path preserves every intermediate
-- species count (and its rank).
local function assign(edges,known,stock,prior,pulse,priorities,order,memo)
    local chosen,holders,counts={},{},copyCounts(prior)
    local records=memo and memo.records
    local snapshots=records and {}
    for i,start in ipairs(edges) do
        if pulse then pulse("offspring",i-1,#edges) end
        local best,offeredBy
        local saved=records and records[start]
        if saved and sameInputs(saved.inputs,chosen,holders,counts,snapshots) then
            best,offeredBy=saved.best,saved.path
        else
            best,offeredBy=bestOffer(start,chosen,holders,counts,known,stock,pulse,priorities,order)
            if records and not remember(memo,start,best,offeredBy,chosen,holders,counts,snapshots) then
                memo.records,records,snapshots=nil,nil,nil
            end
        end
        counts[best.species]=(counts[best.species] or 0)+1
        local id=best.species
        while id do
            local offer=offeredBy[id]
            local edge=offer.edge
            local old=chosen[edge] and chosen[edge].species
            if snapshots then snapshots[id]=nil end
            if old then
                local list=holders[old]
                for i=1,#list do
                    if list[i]==edge then list[i]=list[#list]; list[#list]=nil; break end
                end
            end
            holders[id]=holders[id] or {}
            holders[id][#holders[id]+1]=edge
            chosen[edge]=offer.child
            id=old
        end
    end
    return chosen,counts
end

-- Reassign births only. The caller owns the parent matching and may have
-- excluded fixed recipe pairs whose offspring already count in prior.
function M.assignBirths(edges,known,stock,prior,pulse,priorities,layout)
    return assign(edges,known,stock,prior,pulse,priorities,gainOrder(layout))
end

-- Trial matchings within one exchange use the same scored edge objects,
-- preferences, bestiary and stock. Each call still starts with its own fixed
-- births and produces a fresh assignment, ready for full inheritance review.
function M.exchangeAssigner(known,stock,pulse,priorities,layout)
    local memo,order={records={},remaining=exchangeBudget},gainOrder(layout)
    return function(edges,prior)
        return assign(edges,known,stock,prior,pulse,priorities,order,memo)
    end
end

local function bestTwo(edge,counts,known,stock,priorities)
    local first,second
    for _,child in ipairs(edge.children) do
        if compareSpecies(child,first,counts,known,stock,edge,priorities) then first,second=child,first
        elseif compareSpecies(child,second,counts,known,stock,edge,priorities) then second=child end
    end
    return first,second
end

local function pairScore(score,p,q,left,right,counts,known,stock)
    local a,b=left.species,right.species
    local ac,bc=counts[a] or 0,counts[b] or 0
    -- Counts already exclude the two assignments being compared.
    if a==b then bc=bc+1 end
    local newA,newB=ac==0,bc==0
    score.discoveries=(newA and not known[a] and 1 or 0)+(newB and not known[b] and 1 or 0)
    score.variety=(newA and 1 or 0)+(newB and 1 or 0)
    score.spread=-ac-bc
    score.ranks[1],score.ranks[2]=math.max(left.rank,right.rank),math.min(left.rank,right.rank)
    score.owned=-(stock[a] or 0)-(stock[b] or 0)
    -- The four-parent refinement compares several child combinations per
    -- edge. Resolve the same child overrides as policy.value without making
    -- two calls per field for each combination. Zero is an explicit override.
    local l,r=left.score,right.score
    for i=1,#additive do
        local f=additive[i]
        score[f]=((l and l[f]) or p[f] or 0)+((r and r[f]) or q[f] or 0)
    end
end

-- Try both alternate pairings of four parents; count the two replaced births
-- against the rest of the batch before accepting a better outcome.
local function refine(edges,lookup,known,stock,prior,pulse,priorities,layout)
    local order=gainOrder(layout)
    local chosen,counts=assign(edges,known,stock,prior,pulse,priorities,order)
    local function edgeOf(a,b) return a<b and lookup[a][b] or lookup[b][a] end
    local function adjust(child,delta)
        local id=child.species
        counts[id]=(counts[id] or 0)+delta
    end
    -- Each comparison needs just two scores. Keep them local to this solve
    -- so concurrent, yielding previews never share mutable state.
    local best,candidate={pairs=2,ranks={}},{pairs=2,ranks={}}
    local nextP,nextQ,left,right
    local function try(x,y)
        if not x or not y then return end
        local l1,l2=bestTwo(x,counts,known,stock,priorities)
        local r1,r2=bestTwo(y,counts,known,stock,priorities)
        if not l1 or not r1 then return end
        -- Choosing the same species can reduce the second choice's value.
        -- Only that one species is affected. Retain the original tie order.
        for i=1,l2 and 2 or 1 do
            local a=i==1 and l1 or l2
            for j=1,r2 and 2 or 1 do
                local b=j==1 and r1 or r2
                pairScore(candidate,x,y,a,b,counts,known,stock)
                if policy.compare(candidate,best,layout)>0 then
                    best,candidate=candidate,best
                    nextP,nextQ,left,right=x,y,a,b
                end
            end
        end
    end
    local work,changed=0,false
    for pass=1,2 do
        local improved=false
        for i=1,#edges-1 do
            for j=i+1,#edges do
                work=work+1
                if pulse and work%32==0 then pulse("compare",i-1,#edges-1) end
                if work>32768 then break end
                local p,q=edges[i],edges[j]
                left,right=chosen[p],chosen[q]
                local x1,y1=edgeOf(p.a,q.a),edgeOf(p.b,q.b)
                local x2,y2=edgeOf(p.a,q.b),edgeOf(p.b,q.a)
                if (x1 and y1) or (x2 and y2) then
                    adjust(left,-1); adjust(right,-1)
                    pairScore(best,p,q,left,right,counts,known,stock)
                    nextP,nextQ=nil,nil
                    try(x1,y1); try(x2,y2)
                    if nextP then
                        chosen[p],chosen[q]=nil,nil
                        chosen[nextP],chosen[nextQ]=left,right
                        edges[i],edges[j]=nextP,nextQ
                        changed,improved=true,true
                    end
                    adjust(left,1); adjust(right,1)
                end
            end
            if work>32768 then break end
        end
        if not improved or work>32768 then break end
    end
    if changed then chosen=assign(edges,known,stock,prior,pulse,priorities,order) end
    return chosen
end

local function profile(edges,chosen,known,stock,prior)
    local counts=copyCounts(prior)
    local score,discovered,distinct,collisions={},0,0,0
    local ranks={}
    local owned=0
    for _,edge in ipairs(edges) do
        local child=chosen[edge]
        local id=child.species
        local n=counts[id] or 0
        if n==0 then
            if not known[id] then discovered=discovered+1 end
            distinct=distinct+1
        end
        collisions=collisions+n
        counts[id]=n+1
        ranks[#ranks+1]=child.rank
        owned=owned+(stock[id] or 0)
    end
    score.discoveries,score.variety,score.spread=discovered,distinct,-collisions
    score.pairs,score.owned=#edges,-owned
    for _,field in ipairs(additive) do
        local total=0
        for _,e in ipairs(edges) do total=total+value(e,chosen[e],field) end
        score[field]=total
    end
    table.sort(ranks,function(a,b) return a>b end)
    score.ranks=ranks
    return score,counts
end
M.profile=profile

-- Re-pair the same parents along longer cycles. The initial solution's
-- produced counts are only a hint for the alternative matching. Accept it
-- only if its actual distinct species and counts improve the batch.
function M.choose(edges,lookup,known,stock,prior,pulse,priorities,countFirst)
    priorities=policy.normalize(priorities)
    local layout=policy.layout(priorities,countFirst)
    local chosen=refine(edges,lookup,known,stock,prior,pulse,priorities,layout)
    if #edges<3 then return chosen end
    local original,counts=profile(edges,chosen,known,stock,prior)
    local vertices,graph,hints={},{},{}
    for _,e in ipairs(edges) do
        vertices[#vertices+1]=e.a; vertices[#vertices+1]=e.b
        graph[e.a],graph[e.b]={},{}
    end
    table.sort(vertices)
    local highestCount=0
    for _,n in pairs(counts) do highestCount=math.max(highestCount,n) end
    local hasLoss=original.retainedPlus<0 or original.usablePlus<0
    local alternate=false
    for i,v in ipairs(vertices) do
        if pulse then pulse("compare",i-1,#vertices) end
        for j=i+1,#vertices do
            local u=vertices[j]
            local edge=lookup[v][u]
            if edge then
                local best
                for _,child in ipairs(edge.children) do
                    if compareSpecies(child,best,counts,known,stock,edge,priorities) then best=child end
                end
                local n=counts[best.species] or 0
                hints[edge]={child=best,discovery=(not known[best.species] and n==0) and 1 or 0,variety=n==0 and 1 or 0,spread=-n}
                graph[v][#graph[v]+1],graph[u][#graph[u]+1]=u,v
                -- The initial weighted seed used the first child. A discovery
                -- already assigned elsewhere may now expose a lower-loss
                -- pairing even when every species has the same birth count.
                if not chosen[edge] and (n<highestCount or (hasLoss and best~=edge.children[1])) then
                    alternate=true
                end
            end
        end
    end
    if not alternate then return chosen end
    local weighted=require("weighted_pairs")
    local mate,seen={},{}
    for _,start in ipairs(vertices) do
        if not seen[start] then
            local component,head={start},1
            seen[start]=true
            while head<=#component do
                local v=component[head]
                head=head+1
                for _,u in ipairs(graph[v]) do
                    if not seen[u] then seen[u]=true; component[#component+1]=u end
                end
            end
            if #component==2 then
                mate[component[1]],mate[component[2]]=component[2],component[1]
            else
                local ok,why=weighted.solve(component,graph,lookup,known,mate,pulse,true,hints,priorities)
                if not ok then error(why) end
            end
        end
    end
    local proposal={}
    for _,v in ipairs(vertices) do
        if not mate[v] or mate[v]==0 then return chosen end
        if mate[v]>v then proposal[#proposal+1]=lookup[v][mate[v]] end
    end
    local nextChoice=refine(proposal,lookup,known,stock,prior,pulse,priorities,layout)
    local score=profile(proposal,nextChoice,known,stock,prior)
    if policy.compare(score,original,layout)>0 then
        for i,e in ipairs(proposal) do edges[i]=e end
        return nextChoice
    end
    return chosen
end
return M
