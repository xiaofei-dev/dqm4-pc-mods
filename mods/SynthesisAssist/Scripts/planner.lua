local tr = require("synth_locale").t
local M = {}
local preferences=require("synthesis_priorities")
local weightedPairs=require("weighted_pairs")
local speciesMix=require("species_mix")
local smallSpecies=require("small_species_plan")

local function integer(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0
end

local function identifier(value)
    return integer(value) or (type(value) == "string" and value:find("%S") ~= nil)
end

local function before(a, b)
    if type(a) ~= type(b) then return type(a) == "number" end
    return a < b
end

local function array(value)
    if type(value) ~= "table" then return false end
    local last, count = 0, 0
    for index in pairs(value) do
        if not integer(index) or index == 0 then return false end
        last, count = math.max(last, index), count + 1
    end
    return last == count
end

local function optionsFor(child, slots, skills)
    if not integer(slots) or slots == 0 or not array(skills) or #skills == 0 then return nil end
    local options, byId = {}, {}
    for _, option in ipairs(skills) do
        if type(option) ~= "table" or not identifier(option.id)
            or type(option.upgradeable) ~= "boolean" or byId[option.id] ~= nil then return nil end
        options[#options + 1] = option.id
        byId[option.id] = option.upgradeable
    end
    table.sort(options, before)
    return {species=child.species, name=child.name, rank=child.rank,
        slots=math.min(3,slots,#options), options=options, byId=byId}
end

local function childHeader(c, lazy)
    if type(c) ~= "table" or not identifier(c.species) or not integer(c.rank)
        or type(c.name) ~= "string" or not c.name:find("%S") then return false end
    if c.skills ~= nil then return optionsFor(c,c.slots,c.skills) ~= nil end
    return lazy and (c.slots == nil or (integer(c.slots) and c.slots > 0))
end

local function resolve(snapshot, row, retained)
    local child = row.child
    if child.skills ~= nil then return optionsFor(child,child.slots,child.skills) end
    local ok,a,b = pcall(snapshot.resolveSkills,row.a,row.b,child.species,retained,row.goalSkill or child.goalSkill,row.unlock,row.buildRequired)
    if not ok then return nil,tostring(a) end
    if type(a) == "number" then return optionsFor(child,a,b) end
    if type(a) ~= "table" then return nil,b end
    if a.skills then
        local resolved=optionsFor(child,a.slots or child.slots,a.skills)
        if resolved then resolved.profile=a.profile; resolved.goalSkill=row.goalSkill or child.goalSkill end
        return resolved
    end
    return optionsFor(child,b or child.slots,a)
end

local function sameChildren(first, second)
    if #first ~= #second then return false end
    for i, a in ipairs(first) do
        local b = second[i]
        if a.species ~= b.species or a.name ~= b.name or a.rank ~= b.rank
            or a.slots ~= b.slots or (a.skills == nil) ~= (b.skills == nil) then return false end
        if a.skills then
            local x,y = optionsFor(a,a.slots,a.skills),optionsFor(b,b.slots,b.skills)
            if #x.options ~= #y.options then return false end
            for j,id in ipairs(x.options) do
                if id ~= y.options[j] or x.byId[id] ~= y.byId[id] then return false end
            end
        end
    end
    return true
end

-- A parent can pair with any other eligible individual, including on odd cycles.
-- Seed with preferred pairs, then repair conflicts with Edmonds' augmenting paths.
local function matchParents(edges, graph,pulse,sparse,hints)
    local n, mate, matched = #graph, {}, 0
    for i = 1, n do mate[i] = 0 end
    -- In a large cleanup the second proposal starts with disjoint rare
    -- discoveries. The caller keeps it only if the actual batch scores better.
    if sparse and hints then
        for i,e in ipairs(edges) do
            if pulse and i%128==0 then pulse() end
            if hints[e] and hints[e].discovery==1 and mate[e.a]==0 and mate[e.b]==0 then
                mate[e.a],mate[e.b]=e.b,e.a
                matched=matched+1
            end
        end
    end
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        if mate[edge.a] == 0 and mate[edge.b] == 0 then
            mate[edge.a], mate[edge.b] = edge.b, edge.a
            matched=matched+1
        end
    end
    -- In particular, a complete graph with one spare parent has no possible
    -- augmenting path. Traversing every blossom from that spare cannot help.
    if matched==n//2 then return mate end
    local function augment(root)
        -- The matching changes only after finding a free endpoint. Stop
        -- safely on a long alternating search and try the next spare parent.
        local visits,contractions=0,0
        local parent, base, queued, queue = {}, {}, {[root]=true}, {root}
        for i = 1, n do base[i], parent[i] = i, 0 end
        local function commonAncestor(a, b)
            local visited = {}
            while true do
                a = base[a]
                visited[a] = true
                if mate[a] == 0 then break end
                a = parent[mate[a]]
            end
            while not visited[base[b]] do b = parent[mate[base[b]]] end
            return base[b]
        end
        local function markBlossom(v, ancestor, child, marked)
            while base[v] ~= ancestor do
                marked[base[v]], marked[base[mate[v]]] = true, true
                parent[v] = child
                child, v = mate[v], parent[mate[v]]
            end
        end
        local head = 1
        while head <= #queue do
            local v = queue[head]
            head = head + 1
            if pulse then pulse() end
            for _, u in ipairs(graph[v]) do
                if sparse then
                    visits=visits+1
                    if visits>2048 then return false end
                end
                if base[v] ~= base[u] and mate[v] ~= u then
                    if u == root or (mate[u] ~= 0 and parent[mate[u]] ~= 0) then
                        if sparse then
                            contractions=contractions+1
                            if contractions>16 then return false end
                        end
                        local ancestor, marked = commonAncestor(v, u), {}
                        markBlossom(v, ancestor, u, marked)
                        markBlossom(u, ancestor, v, marked)
                        for i = 1, n do
                            if marked[base[i]] then
                                base[i] = ancestor
                                if not queued[i] then
                                    queued[i], queue[#queue + 1] = true, i
                                end
                            end
                        end
                    elseif parent[u] == 0 then
                        parent[u] = v
                        if mate[u] == 0 then
                            while u ~= 0 do
                                local prev = parent[u]
                                local nextU = mate[prev]
                                mate[u], mate[prev] = prev, u
                                u = nextU
                            end
                            return true
                        end
                        local nextV = mate[u]
                        queued[nextV], queue[#queue + 1] = true, nextV
                    end
                end
            end
        end
    end
    for v = 1, n do
        if mate[v] == 0 and #graph[v] > 0 and augment(v) then
            matched=matched+1
            if matched==n//2 then break end
        end
    end
    return mate
end

local safety=require("parent_policy")
local function rosterData(roster, known, context)
    local maxPlus=context and context.policy and safety.effectiveMax(context.policy) or 99
    local minLevel=context and context.policy and context.policy.minLevel or 10
    local rosterById, ambiguous = {}, {}
    for _, monster in ipairs(roster) do
        if type(monster) == "table" then
            if identifier(monster.species) then known[monster.species] = true end
            if identifier(monster.id) then
                if rosterById[monster.id] then ambiguous[monster.id] = true end
                rosterById[monster.id] = monster
            end
        end
    end
    local ids, index = {}, {}
    for id, m in pairs(rosterById) do
        if not ambiguous[id] and identifier(m.species) and integer(m.plus) and m.plus<=maxPlus
            and not m.completed and (m.allowed==true or (m.allowed==nil and m.plus==0 and m.protected==false)) and integer(m.level)
            and m.level >= minLevel and array(m.skills) and safety.validTrees(m.skills,false) then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids, before)
    for i, id in ipairs(ids) do index[id] = i end
    return ids, index, rosterById
end

-- table.sort cannot yield to the game loop. Sort bounded runs first and
-- merge them with the same total order, pausing only between comparisons.
local function sortEdges(edges,less,pulse)
    if not pulse or #edges<=128 then table.sort(edges,less); return edges end
    local n,width=#edges,128
    local passes,span,done=1,width,0
    while span<n do passes,span=passes+1,span*2 end
    for start=1,n,width do
        local run={table.unpack(edges,start,math.min(start+width-1,n))}
        table.sort(run,less)
        table.move(run,1,#run,start,edges)
        done=done+#run
        pulse("sort",done,n*passes)
    end
    local dest={}
    while width<n do
        for start=1,n,width*2 do
            local mid,last=math.min(n,start+width-1),math.min(n,start+width*2-1)
            local left,right=start,mid+1
            for i=start,last do
                if left<=mid and (right>last or not less(edges[right],edges[left])) then
                    dest[i]=edges[left]; left=left+1
                else
                    dest[i]=edges[right]; right=right+1
                end
                if i%128==0 then pulse("sort",done+i,n*passes) end
            end
        end
        edges,dest=dest,edges
        done=done+n
        width=width*2
    end
    return edges
end

local function buildGraph(pairsIn, ids, index, known, lazy,pulse,countFirst,priorities,rosterById)
    local graph, lookup, edges, empty = {}, {}, {}, {}
    for i = 1, #ids do graph[i], lookup[i] = {}, {} end
    for i, pair in ipairs(pairsIn) do
        if pulse and i%64==0 then pulse("score",i-1,#pairsIn) end
        if type(pair) == "table" then
            local a, b = index[pair.a], index[pair.b]
            if a and b and a ~= b and array(pair.children) and #pair.children > 0 then
                a, b = math.min(a, b), math.max(a, b)
                local children, seen, complete = {}, {}, true
                for _, child in ipairs(pair.children) do
                    if not childHeader(child,lazy) or seen[child.species] then complete = false; break end
                    seen[child.species] = true
                    local graduates=preferences.value(pair,child,"graduates")
                    if countFirst or not known[child.species] or graduates>0 or
                        (graduates==0 and preferences.value(pair,child,"coverage")>=0) then
                        -- Direct planner snapshots may reuse the same child across
                        -- multiple pairs. Never put parent-specific scores on it.
                        if not child.score or child.score.retainedPlus==nil then
                            local score=setmetatable({},{__index=child.score})
                            score.retainedPlus,score.usablePlus=preferences.enhancement(rosterById[pair.a],rosterById[pair.b],child.rank)
                            children[#children+1]=setmetatable({score=score},{__index=child})
                        else
                            children[#children+1]=child
                        end
                    end
                end
                if complete and #children>0 then
                    table.sort(children,function(x,y) return speciesMix.precedes(x,y,empty,known,empty,pair,priorities) end)
                    -- Duplicate previews of the same pair must not double-count opportunities.
                    local previous = lookup[a][b]
                    if not previous then
                        local edge = {a=a,b=b,children=children,graduates=pair.graduates or 0,coverage=pair.coverage or 0,
                            combos=pair.combos or 0,upgrades=pair.upgrades or 0,route=pair.route or 0,progress=pair.progress or 0}
                        lookup[a][b], edges[#edges+1] = edge, edge
                    elseif not sameChildren(previous.children,children) then
                        previous.conflicting = true
                    end
                end
            end
        end
    end
    local degrees, verified = {}, {}
    local keyFor=preferences.edgeSortKey(priorities,known)
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        if not edge.conflicting then
            edge.sortKey=keyFor(edge)
            verified[#verified+1] = edge
            degrees[edge.a] = (degrees[edge.a] or 0) + 1
            degrees[edge.b] = (degrees[edge.b] or 0) + 1
        else
            lookup[edge.a][edge.b] = nil
        end
    end
    edges = verified
    edges=sortEdges(edges,function(x,y)
        local p,q=x.sortKey,y.sortKey
        for i=1,#p do
            if p[i]~=q[i] then return p[i]>q[i] end
        end
        local a,b=x.children[1].species,y.children[1].species
        if a~=b then return before(a,b) end
        local xd, yd = degrees[x.a]+degrees[x.b], degrees[y.a]+degrees[y.b]
        if xd ~= yd then return xd < yd end
        if x.a ~= y.a then return x.a < y.a end
        return x.b < y.b
    end,pulse)
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        edge.sortKey=nil
        graph[edge.a][#graph[edge.a]+1], graph[edge.b][#graph[edge.b]+1] = edge.b, edge.a
    end
    return edges, graph, lookup
end

local function edgeOf(lookup,a,b)
    return a < b and lookup[a][b] or lookup[b][a]
end

-- The cardinality matcher already solves a component when every pair has
-- the same value. Otherwise compare the whole component, including cycles
-- where obtaining the better set of partners takes more than a two-pair swap.
local function optimizePairs(graph,lookup,mate,known,pulse,countFirst,hints,priorities,sparse,matchIndex)
    local visited={}
    for start=1,#graph do
        if not visited[start] and #graph[start]>0 then
            local vertices,head={start},1
            local first=edgeOf(lookup,start,graph[start][1])
            local varied=false
            local firstChild=first.children[1]
            visited[start]=true
            while head<=#vertices do
                local v=vertices[head]
                head=head+1
                if pulse then pulse() end
                for _,u in ipairs(graph[v]) do
                    if not visited[u] then vertices[#vertices+1],visited[u]=u,true end
                    if not varied and u>v then
                        local e=edgeOf(lookup,v,u)
                        local child=e.children[1]
                        varied=firstChild.rank~=child.rank or (not known[firstChild.species])~=(not known[child.species])
                        for _,key in ipairs(preferences.additive) do
                            if preferences.value(e,child,key)~=preferences.value(first,firstChild,key) then varied=true; break end
                        end
                    end
                end
            end
            if (varied or hints) and (not sparse or #vertices<=64) then
                local ok,err=weightedPairs.solve(vertices,graph,lookup,known,mate,pulse,countFirst,hints,priorities,matchIndex)
                if not ok then return nil,err or tr("无法完成整批配对优化", "Could not optimize the batch pairings.") end
            end
        end
    end
    return true
end

local function chooseChildren(edges,mate,ids,known,lookup,snapshot,forced,sparse)
    local pulse=snapshot.pulse
    local pending,used,planned,rows={},{},{},{}
    for id,n in pairs(snapshot.previousBirths or {}) do planned[id]=n end
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        if mate[edge.a]==edge.b then
            pending[#pending+1]=edge
            used[ids[edge.a]],used[ids[edge.b]]=true,true
        end
    end
    local stock={}
    for _,m in ipairs(snapshot.roster) do
        if identifier(m.species) and not used[m.id] and not (snapshot.previousParents and snapshot.previousParents[m.id]) then
            stock[m.species]=(stock[m.species] or 0)+1
        end
    end
    -- choose() can run a second weighted blossom over the full set of
    -- matched parents. For sparse cleanup optimize only the offspring of
    -- the selected pairs, including alternating species reassignments.
    local chosen=forced
    if not chosen and sparse and #pending>32 then
        chosen=speciesMix.assignBirths(pending,known,stock,snapshot.previousBirths,pulse,
            snapshot.priorities,preferences.layout(snapshot.priorities,false))
    end
    chosen=chosen or speciesMix.choose(pending,lookup,known,stock,snapshot.previousBirths,pulse,snapshot.priorities,snapshot.prioritizeCopies)
    local score=speciesMix.profile(pending,chosen,known,stock,snapshot.previousBirths)
    while #pending > 0 do
        if pulse then pulse() end
        local which,best
        for i, edge in ipairs(pending) do
            local child = chosen[edge]
            local focus=which and pending[which]
            if preferences.precedes(child,best,planned,known,stock,edge,snapshot.priorities,focus) then which,best=i,child end
        end
        local edge = table.remove(pending, which)
        planned[best.species] = (planned[best.species] or 0) + 1
        rows[#rows+1] = {a=ids[edge.a], b=ids[edge.b], child=best, skills={}}
    end
    return rows,used,score
end

-- Match every tree absent from the surviving roster to one eligible inheritance
-- slot. Moving an earlier reservation can save a tree that has only one option.
local function survivingSkills(roster, used)
    local retained = {}
    for _, monster in ipairs(roster) do
        if type(monster) == "table" and not (identifier(monster.id) and used[monster.id])
            and type(monster.skills) == "table" then
            for _, id in pairs(monster.skills) do
                if identifier(id) then retained[id] = true end
            end
        end
    end
    return retained
end

local function inherit(rows, retained)
    local offers, wanted = {}, {}
    for _,row in ipairs(rows) do
        for id in pairs(row.child.pinned or {}) do
            row.skills[#row.skills+1]=id
            retained[id]=true
        end
    end
    for i, row in ipairs(rows) do
        for _, id in ipairs(row.child.options) do
            if not retained[id] then
                if not offers[id] then
                    offers[id] = {rows={}, upgrades=0}
                    wanted[#wanted+1] = id
                end
                local offer = offers[id]
                offer.rows[#offer.rows+1] = i
                if row.child.byId[id] then offer.upgrades = offer.upgrades + 1 end
            end
        end
    end
    for id, offer in pairs(offers) do
        table.sort(offer.rows, function(a,b)
            local x,y = rows[a].child.byId[id], rows[b].child.byId[id]
            if x ~= y then return x end
            return a < b
        end)
    end
    table.sort(wanted,function(a,b)
        local x,y=offers[a],offers[b]
        if (x.upgrades > 0) ~= (y.upgrades > 0) then return x.upgrades > 0 end
        if #x.rows ~= #y.rows then return #x.rows < #y.rows end
        return before(a,b)
    end)
    local function assign(id, seen)
        for _, i in ipairs(offers[id].rows) do
            if not seen[i] then
                seen[i] = true
                local row = rows[i]
                if #row.skills < row.child.slots then
                    row.skills[#row.skills+1] = id
                    return true
                end
                for slot, previous in ipairs(row.skills) do
                    if offers[previous] and assign(previous, seen) then
                        row.skills[slot] = id
                        return true
                    end
                end
            end
        end
        return false
    end
    for _, id in ipairs(wanted) do assign(id,{}) end
    for _, row in ipairs(rows) do
        local child, selected = row.child, {}
        local function prefer(a,b)
            if child.byId[a] ~= child.byId[b] then return child.byId[a] end
            return before(a,b)
        end
        table.sort(row.skills, prefer)
        for _, id in ipairs(row.skills) do selected[id] = true end
        local extra = {}
        for _, id in ipairs(child.options) do
            if not selected[id] then extra[#extra+1] = id end
        end
        table.sort(extra,prefer)
        for _, id in ipairs(extra) do
            if #row.skills >= child.slots then break end
            row.skills[#row.skills+1] = id
        end
        row.species,row.name,row.rank,row.child = child.species,child.name,child.rank,nil
    end
end

-- At each priority first cover distinct missing trees across the whole batch,
-- then use spare slots for additional copies. Only an equally valuable tree
-- can move a reservation, and only if its original tree can land elsewhere.
local function smartInherit(rows, retained, owned, context)
    local sizes,chosen,assignedInGroup,covered={},{},{},{}
    -- Count copies left after these parents leave, including protected +100
    -- holders. Births reduce demand here only, never the safety budget.
    local missing={}
    local policy=context and context.policy
    if context and next(context.policy.thresholds) then
        for id,n in pairs(context.policy.thresholds) do
            missing[id]=n-safety.poolCount(context.stock,policy,id)
        end
        for _,row in ipairs(rows) do
            for _,uid in ipairs({row.a,row.b}) do
                for _,skill in ipairs(context.originalById[uid].skills) do
                    local key=safety.key(policy,skill.id)
                    if missing[key] then missing[key]=missing[key]+1 end
                end
            end
        end
    end
    local function keep(i,id)
        chosen[i][id],assignedInGroup[id],covered[id]=true,true,true
        sizes[i]=sizes[i]+1
        local key=safety.key(policy,id)
        if missing[key] then missing[key]=missing[key]-1 end
    end
    for i,row in ipairs(rows) do
        sizes[i],chosen[i]=0,{}
        local profile=row.child.profile
        for id in pairs(profile.required or {}) do keep(i,id) end
    end
    local function available(i,id,group)
        local profile=rows[i].child.profile
        local higher=profile.higher and profile.higher[id]
        local actual=profile.group[id]
        if group==7 then
            -- A different offspring can also replace the last living copy.
            -- Once one is secured, further copies compete at their usual priority.
            return (actual==5 or actual==6 or actual==7) and owned[id] and not retained[id]
                and not covered[id] and not chosen[i][id] and (not higher or chosen[i][higher])
        end
        return actual==group and not chosen[i][id] and (not higher or chosen[i][higher])
    end
    local function matchMissing(group,topUp)
        local offers,ids,assigned,openSlots={},{},{},{}
        for i,row in ipairs(rows) do
            local child=row.child
            for _,id in ipairs(child.options) do
                local wanted=(topUp and (missing[safety.key(policy,id)] or 0)>0)
                    or (not topUp and not retained[id] and not assignedInGroup[id])
                if sizes[i]<child.slots and wanted and available(i,id,group) then
                    if not offers[id] then ids[#ids+1],offers[id]=id,{} end
                    table.insert(offers[id],i)
                end
            end
            assigned[i]={}
            openSlots[i]=child.slots-sizes[i]
        end
        local function score(i,id)
            return rows[i].child.profile.preference[id] or 0
        end
        for id,candidates in pairs(offers) do
            table.sort(candidates,function(a,b)
                if group==7 then
                    local x,y=rows[a].child.profile.group[id],rows[b].child.profile.group[id]
                    if x~=y then return x>y end
                end
                if score(a,id)~=score(b,id) then return score(a,id)>score(b,id) end
                return a<b
            end)
        end
        local function bestScore(id) return score(offers[id][1],id) end
        table.sort(ids,function(a,b)
            if group==5 and (owned[a]==true)~=(owned[b]==true) then return owned[a]==true end
            if bestScore(a)~=bestScore(b) then return bestScore(a)>bestScore(b) end
            if #offers[a]~=#offers[b] then return #offers[a]<#offers[b] end
            return before(a,b)
        end)
        local function reserve(id,visited)
            for _,i in ipairs(offers[id]) do
                if not visited[i] then
                    visited[i]=true
                    local slots=assigned[i]
                    if #slots<openSlots[i] then
                        slots[#slots+1]=id
                        return true
                    end
                    for j,old in ipairs(slots) do
                        if reserve(old,visited) then slots[j]=id; return true end
                    end
                end
            end
            return false
        end
        for _,id in ipairs(ids) do reserve(id,{}) end
        if group==7 and #ids>0 then
            -- Move a last-copy reservation to a backup child if this child
            -- needs that slot for a two-material graduate. Each successful
            -- move preserves coverage, even through a chain of reassignments.
            for i,row in ipairs(rows) do
                local slots=assigned[i]
                for _,id in ipairs(row.child.options) do
                    if not offers[id] and available(i,id,6) then
                        if #slots==openSlots[i] then
                            local visited={[i]=true}
                            for j,old in ipairs(slots) do
                                if reserve(old,visited) then table.remove(slots,j); break end
                            end
                        end
                        if #slots<openSlots[i] then openSlots[i]=openSlots[i]-1 end
                    end
                end
            end
        end
        local added=false
        for i,slots in ipairs(assigned) do
            for _,id in ipairs(slots) do keep(i,id); added=true end
        end
        return added
    end
    local function fillCopies(group)
        local added=false
        for i,row in ipairs(rows) do
            local child,best=row.child,nil
            if sizes[i]<child.slots then
                local score=child.profile.preference
                for _,id in ipairs(child.options) do
                    if available(i,id,group) and (not best or score[id]>score[best] or
                        (score[id]==score[best] and before(id,best))) then best=id end
                end
                if best then keep(i,best); added=true end
            end
        end
        return added
    end
    for group=8,1,-1 do
        assignedInGroup={}
        -- Taking a higher stage can expose a lower stage for a spare slot.
        -- Recheck missing trees across the batch before assigning more copies.
        repeat
            -- One copy per talent per pass. Resolve scarce offers before
            -- spending spare slots on trees already at their minimum.
            local added=matchMissing(group) or (group~=7 and
                ((next(missing) and matchMissing(group,true)) or fillCopies(group)))
        until not added
    end
    for i,row in ipairs(rows) do
        local child=row.child
        for _,id in ipairs(child.options) do
            if chosen[i][id] then row.skills[#row.skills+1]=id end
        end
        table.sort(row.skills,function(a,b)
            local g,p=child.profile.group,child.profile.preference
            if g[a]~=g[b] then return g[a]>g[b] end
            if p[a]~=p[b] then return p[a]>p[b] end
            return before(a,b)
        end)
        row.species,row.name,row.rank,row.child=child.species,child.name,child.rank,nil
    end
end

-- Reserve real inheritance slots across the chosen pairs. One child can
-- carry several distinct trees but at most one copy of any given tree.
-- Reassign a flexible slot if another required tree has only one carrier.
-- Builds pin the chosen talents first. A selected X route protects
-- co-op floors first. Both keep any reserves that fit. Claims
-- may break ties but cannot force a fourth slot or a missing native option.
local function unlockSlots(row,context,terminal,quota)
    local child=row.child
    local profile=child.profile or {}
    local held=safety.stock({context.originalById[row.a],context.originalById[row.b]})
    local choices={}
    local fixed,room={},child.slots
    if row.buildUse then
        for id in pairs(row.buildRequired) do fixed[id],room=true,room-1 end
    end
    for _,id in ipairs(child.options) do
        local n=held[id] or 0
        local last=n>0 and (context.stock[id] or 0)<=n
        local key=safety.key(context.policy,id)
        local reserved=quota[key] and safety.poolCount(held,context.policy,id)>quota[key]
        local final=terminal and terminal[id]
        local claim=profile.required and profile.required[id]
        local online=row.buildUse and n>0 and safety.online(context.policy,id)
        if not fixed[id] and (reserved or (last and final) or claim or online) then
            local protected=online or (reserved and context.policy.coopRare and context.policy.coopRare[key])
            local value=(protected and 32 or 0)+(last and 16 or 0)+(reserved and 8 or 0)+(final and 4 or 0)+(claim and 2 or 0)
            if online and safety.poolCount(context.stock,context.policy,id)<=safety.poolCount(held,context.policy,id) then
                value=value+64
            end
            choices[#choices+1]={id=id,value=value,score=(profile.preference or {})[id] or 0}
        end
    end
    table.sort(choices,function(a,b)
        if a.value~=b.value then return a.value>b.value end
        if a.score~=b.score then return a.score>b.score end
        return before(a.id,b.id)
    end)
    for i=1,math.min(room,#choices) do fixed[choices[i].id]=true end
    return fixed
end

local function reserveSlots(rows,context,pinned,terminal)
    -- A confirmed F5 carry still needs native slots when quotas are paused.
    if not context or (not pinned and not next(context.policy.thresholds) and not next(context.policy.xGoals or {})) then return end
    local quota=safety.budget(context.stock,context.policy)
    local needs,offers,allocated,room,ids={},{},{},{},{}
    for i,row in ipairs(rows) do
        local child=row.child
        local fixed={}
        local slots=child.slots
        local profile=child.profile
        if row.unlock or row.buildUse then
            fixed=unlockSlots(row,context,terminal,quota)
        elseif profile then
            for id in pairs(profile.required or {}) do fixed[id]=true end
            if profile.noRoom then row.noRoom=true end
        end
        if row.goalSkill then fixed[row.goalSkill]=true end
        for id in pairs(fixed) do
            slots=slots-1
            if child.byId[id]==nil then row.noRoom=true end
        end
        if slots<0 then row.noRoom=true end
        allocated[i],room[i]={has={}},math.max(0,slots)
        if not row.noRoom then
            local policy=context.policy
            local held=safety.stock({context.originalById[row.a],context.originalById[row.b]})
            for id,n in pairs(safety.poolUse(held,policy)) do
                if quota[id] then
                    if not needs[id] then needs[id],offers[id]=-quota[id],{}; ids[#ids+1]=id end
                    local members=policy.families and policy.families[id] or {id}
                    for _,tier in ipairs(members) do if fixed[tier] then n=n-1 end end
                    needs[id]=needs[id]+math.max(0,n)
                    -- A child's extra tiers cannot repay another pair's loss.
                    for j=#members,1,-1 do
                        if n<=0 or slots<=0 then break end
                        local tier=members[j]
                        if not fixed[tier] and child.byId[tier]~=nil then
                            offers[id][#offers[id]+1]={row=i,tier=tier}
                            n=n-1
                        end
                    end
                end
            end
            child.pinned=fixed
        end
    end
    local function place(id,visited)
        for _,offer in ipairs(offers[id]) do
            local i,tier=offer.row,offer.tier
            local a=allocated[i]
            if not visited[i] and not a.has[tier] then
                visited[i]=true
                if #a<room[i] then
                    a[#a+1],a.has[tier]=tier,true
                    return true
                end
                for j,old in ipairs(a) do
                    if place(safety.key(context.policy,old),visited) then
                        a[j],a.has[old],a.has[tier]=tier,nil,true
                        return true
                    end
                end
            end
        end
    end
    table.sort(ids,function(a,b)
        if #offers[a]~=#offers[b] then return #offers[a]<#offers[b] end
        return before(a,b)
    end)
    for _,id in ipairs(ids) do
        for _=1,needs[id] do if not place(id,{}) then break end end
    end
    for i,row in ipairs(rows) do
        local c=row.child
        if not row.noRoom then
            for _,id in ipairs(allocated[i]) do c.pinned[id]=true end
            if c.profile then c.profile.required=c.pinned end
        end
    end
end

local function selectSkills(snapshot,rows,used)
    local retained=survivingSkills(snapshot.roster,used)
    local pinned
    local offers,order={},{}
    for id,value in pairs(retained) do offers[id]=value end
    for i,row in ipairs(rows) do
        local choices=0
        if snapshot.flexibility then
            if snapshot.pulse and i%8==0 then snapshot.pulse("options",i-1,#rows) end
            local n,why=snapshot.flexibility(row.a,row.b)
            if not n then return nil,why end
            choices=n
        end
        order[i]={row=row,choices=choices,index=i}
    end
    if snapshot.flexibility then
        -- Resolve a forced source first so a parent with two possible
        -- graduations can produce the other missing final tree.
        table.sort(order,function(a,b)
            if a.choices~=b.choices then return a.choices<b.choices end
            return a.index<b.index
        end)
    end
    for i,entry in ipairs(order) do
        if snapshot.pulse then snapshot.pulse("inherit",i-1,#rows) end
        local row=entry.row
        local child,err=resolve(snapshot,row,offers)
        if not child then return nil,err or tr("无法核实子代技能 ", "Could not verify the offspring talent: ") .. tostring(row.child.species) end
        row.child=child
        row.goalSkill=row.goalSkill or child.goalSkill
        if snapshot.smart then
            if not child.profile then return nil,tr("技能进阶预演缺失", "Missing talent evolution preview.") end
            pinned=pinned or child.profile.required
            for _,id in ipairs(child.profile.targets) do offers[id]=true end
        end
    end
    reserveSlots(rows,snapshot.parentContext,pinned,snapshot.terminal)
    for i=#rows,1,-1 do
        if rows[i].noRoom then table.remove(rows,i) end
    end
    if snapshot.smart then smartInherit(rows,retained,survivingSkills(snapshot.roster,{}),snapshot.parentContext)
    else inherit(rows,retained) end
    return safety.limit(rows,snapshot.parentContext)
end

-- Maintain a living source after each individual birth. If a later pair makes
-- the backup, run it first. A dependency cycle cannot safely be executed.
local function protectFinals(snapshot,rows,registered)
    local roster,terminal=snapshot.roster,snapshot.terminal
    if not terminal then return 0 end
    local ctx=snapshot.smart and snapshot.parentContext
    local floors=ctx and ctx.policy.thresholds
    local counts,byId,known={},{},{}
    for id,v in pairs(registered or {}) do if v then known[id]=true end end
    for _,m in ipairs(roster) do
        if m.species then known[m.species]=true end
        byId[m.id]=m
        for _,id in ipairs(m.skills) do
            if terminal[id] then counts[id]=(counts[id] or 0)+1 end
        end
    end
    local remaining={}
    for _,row in ipairs(rows) do
        local delta={}
        for _,parent in ipairs({row.a,row.b}) do
            for _,id in ipairs(byId[parent].skills) do
                if terminal[id] then delta[id]=(delta[id] or 0)-1 end
            end
        end
        for _,id in ipairs(row.skills) do
            if terminal[id] then delta[id]=(delta[id] or 0)+1 end
        end
        local net=0
        for _,n in pairs(delta) do net=net+n end
        -- The native preview can change the inheritance slots scored during matching.
        -- selectSkills already debited this whole subset against the
        -- original quota budget. For an enhancement, only graduate trees
        -- with a positive, satisfied reserve may lose surplus copies.
        local spare=false
        if net<0 and floors and not row.wantedTarget and not row.materialParent and
            snapshot.spareEnhancement and snapshot.spareEnhancement(row) then
            local a,b=byId[row.a],byId[row.b]
            local _,_,plus=preferences.enhancement(a,b,row.rank)
            spare=plus and plus>=math.max(a.plus,b.plus) and plus>math.min(a.plus,b.plus)
            for id,n in pairs(delta) do
                if n<0 and (not floors[id] or (ctx.stock[id] or 0)+n<floors[id]) then spare=false; break end
            end
        end
        remaining[#remaining+1]={row=row,delta=delta,net=net,spare=spare}
    end
    local written=0
    while #remaining>0 do
        local nextIndex
        for i,item in ipairs(remaining) do
            if item.row.unlock or item.row.buildUse then
                local field=item.row.buildUse and "buildReserveLoss" or "xReserveLoss"
                for id,n in pairs(item.delta) do
                    if n<0 and counts[id]+n<1 and not (item.row.buildUse and safety.online(ctx.policy,id)) then
                        local loss=item.row[field] or {}
                        loss[id]=math.max(loss[id] or 0,1-(counts[id]+n))
                        item.row[field]=loss
                    end
                end
                nextIndex=i
                break
            end
            local safe=item.net>=0 or item.spare or item.row.goalSkill or item.row.buildSlot or not known[item.row.species]
            for id,n in pairs(item.delta) do
                if n<0 and counts[id]+n<1 then safe=false; break end
            end
            if safe then nextIndex=i; break end
        end
        if not nextIndex then break end
        local item=table.remove(remaining,nextIndex)
        written=written+1
        known[item.row.species]=true
        rows[written]=item.row
        for id,n in pairs(item.delta) do counts[id]=(counts[id] or 0)+n end
    end
    local removed=#rows-written
    for i=#rows,written+1,-1 do rows[i]=nil end
    return removed
end

-- Protect the original carriers before choosing offspring. A parent released
-- by an over-budget match may still make a legal pair with another spare.
local function respectReserves(edges,mates,ids,context,pulse)
    if not context or not next(context.policy.thresholds) then return 0 end
    local quota=safety.budget(context.stock,context.policy)
    local kept,removed={},0
    local function accept(edge)
        if kept[edge.a] or kept[edge.b] then return false end
        local a,b=context.originalById[ids[edge.a]],context.originalById[ids[edge.b]]
        if not safety.pair(a,b,context.policy,quota,true) then return false end
        kept[edge.a],kept[edge.b]=edge.b,edge.a
        return true
    end
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        if mates[edge.a]==edge.b and not accept(edge) then removed=removed+1 end
    end
    if removed==0 then return 0 end
    -- A contested spare must not strand a parent with just one possible
    -- partner when the other pair can be rematched. Rebudget forced
    -- partners first, then keep the original order among flexible pairs.
    local degree,forced={},{}
    for i,e in ipairs(edges) do
        if pulse and i%256==0 then pulse() end
        degree[e.a],degree[e.b]=(degree[e.a] or 0)+1,(degree[e.b] or 0)+1
    end
    for i,e in ipairs(edges) do
        if pulse and i%256==0 then pulse() end
        if mates[e.a]==e.b and (degree[e.a]==1 or degree[e.b]==1) then forced[#forced+1]=e end
    end
    if #forced>0 then
        local old,lost,budget=kept,removed,quota
        quota,kept,removed=safety.budget(context.stock,context.policy),{},0
        for _,e in ipairs(forced) do if not accept(e) then removed=removed+1 end end
        for i,e in ipairs(edges) do
            if pulse and i%256==0 then pulse() end
            if mates[e.a]==e.b and degree[e.a]>1 and degree[e.b]>1 and not accept(e) then removed=removed+1 end
        end
        if removed>lost then kept,removed,quota=old,lost,budget end
    end
    for edgeIndex,edge in ipairs(edges) do
        if pulse and edgeIndex%128==0 then pulse() end
        if accept(edge) then
            removed=removed-1
            if removed==0 then break end
        end
    end
    for i=1,#ids do mates[i]=kept[i] or 0 end
    return removed,true
end

-- A target needing one copy is a one-birth problem. Searching every legal
-- offspring also considers parents a larger matching would otherwise use apart.
local function planOne(snapshot,edges,ids,known,stock)
    local prior=snapshot.previousBirths or {}
    local context=snapshot.parentContext
    local quota=context and safety.budget(context.stock,context.policy)
    local candidates={}
    for i,edge in ipairs(edges) do
        if snapshot.pulse and i%128==0 then snapshot.pulse() end
        if not context or safety.pair(context.originalById[ids[edge.a]],context.originalById[ids[edge.b]],
            context.policy,quota) then
            for _,child in ipairs(edge.children) do candidates[#candidates+1]={edge=edge,child=child} end
        end
    end
    candidates=sortEdges(candidates,function(x,y)
        if preferences.precedes(x.child,y.child,prior,known,stock,x.edge,snapshot.priorities,y.edge) then return true end
        if preferences.precedes(y.child,x.child,prior,known,stock,y.edge,snapshot.priorities,x.edge) then return false end
        if x.edge.a~=y.edge.a then return x.edge.a<y.edge.a end
        return x.edge.b<y.edge.b
    end,snapshot.pulse)
    for _,candidate in ipairs(candidates) do
        local a,b=ids[candidate.edge.a],ids[candidate.edge.b]
        local row={a=a,b=b,child=candidate.child,skills={}}
        local selected,why=selectSkills(snapshot,{row},{[a]=true,[b]=true})
        if not selected then return nil,why end
        if #selected==1 and protectFinals(snapshot,selected,known)==0 then return selected end
    end
    return {}
end

-- A large maximum matching can split the two parents of the best child even
-- when the player only requested a few copies. Compare the capped incumbent
-- with a second proposal built to the actual quantity, using distinct birth
-- counts and the same original-carrier budget throughout.
local function capGoalRows(snapshot,rows,edges,ids,index,lookup,known,stock,layout)
    local cap=snapshot.maxPairs
    local baseline={table.unpack(rows,1,cap)}
    local function assess(proposal)
        local paired,children,used={}, {}, {}
        local surviving={}
        for id,count in pairs(stock) do surviving[id]=count end
        for _,row in ipairs(proposal) do
            local e=edgeOf(lookup,index[row.a],index[row.b])
            paired[#paired+1],children[e]=e,row.child
            used[row.a],used[row.b]=true,true
        end
        for _,m in ipairs(snapshot.roster) do
            if used[m.id] and m.species and surviving[m.species] then surviving[m.species]=surviving[m.species]-1 end
        end
        return speciesMix.profile(paired,children,known,surviving,snapshot.previousBirths),used
    end
    local baselineScore,baselineUsed=assess(baseline)
    if cap*#edges>300000 then return baseline,baselineUsed end
    local proposed,taken,counts={}, {}, {}
    for id,n in pairs(snapshot.previousBirths or {}) do counts[id]=n end
    local context=snapshot.parentContext
    local quota=context and safety.budget(context.stock,context.policy)
    for i=1,cap do
        local best,chosen
        for j,edge in ipairs(edges) do
            if snapshot.pulse and j%128==0 then snapshot.pulse() end
            if not taken[edge.a] and not taken[edge.b] and
                (not context or safety.pair(context.originalById[ids[edge.a]],context.originalById[ids[edge.b]],context.policy,quota)) then
                for _,child in ipairs(edge.children) do
                    if preferences.precedes(child,chosen,counts,known,stock,edge,snapshot.priorities,best) then best,chosen=edge,child end
                end
            end
        end
        if not best then return baseline,baselineUsed end
        local a,b=ids[best.a],ids[best.b]
        if context then safety.pair(context.originalById[a],context.originalById[b],context.policy,quota,true) end
        taken[best.a],taken[best.b]=true,true
        counts[chosen.species]=(counts[chosen.species] or 0)+1
        proposed[i]={a=a,b=b,child=chosen,skills={}}
    end
    local score,used=assess(proposed)
    if preferences.compare(score,baselineScore,layout)>0 then
        local checked,why=selectSkills(snapshot,proposed,used)
        if not checked then return nil,why end
        if #checked==cap and protectFinals(snapshot,checked,known)==0 then return checked,used,true end
    end
    return baseline,baselineUsed
end

-- A jointly affordable matching may still fail when the game offers fewer
-- inheritance slots than anticipated. Try moving the rejected pair and the
-- surviving pair which spent its spare copy. Never relax a reserve for size.
local function rematch(s,proposed,accepted,index,lookup,known,stock,layout)
    local context=s.parentContext
    local function edge(row) return edgeOf(lookup,index[row.a],index[row.b]) end
    local function assess(rows)
        local edges,children,remaining={},{},{}
        for id,n in pairs(stock) do remaining[id]=n end
        for _,r in ipairs(rows) do
            local e=edge(r)
            edges[#edges+1]=e
            for _,c in ipairs(e.children) do
                if c.species==r.species then children[e]=c;break end
            end
            for _,uid in ipairs({r.a,r.b}) do
                local id=context.originalById[uid].kind
                if remaining[id] then remaining[id]=remaining[id]-1 end
            end
        end
        return speciesMix.profile(edges,children,known,remaining,s.previousBirths)
    end
    local function carried(r)
        return safety.poolUse(safety.stock({context.originalById[r.a],context.originalById[r.b]}),context.policy)
    end
    local kept,scarce,dropped,competing={},{},{},{}
    for _,r in ipairs(accepted) do kept[edge(r)]=true end
    for _,r in ipairs(proposed) do
        if not kept[edge(r)] then
            dropped[#dropped+1]=edge(r)
            for id in pairs(carried(r)) do if context.policy.thresholds[id] then scarce[id]=true end end
        end
    end
    for _,r in ipairs(accepted) do
        local net=carried(r)
        for _,id in ipairs(r.skills) do
            local key=safety.key(context.policy,id)
            net[key]=(net[key] or 0)-1
        end
        for id,n in pairs(net) do
            if n>0 and scarce[id] then competing[#competing+1]=edge(r);break end
        end
    end
    local trials={}
    local limit=#s.pairs<=120 and 6 or 2
    for i=1,math.max(#dropped,#competing) do
        if dropped[i] then trials[#trials+1]=dropped[i] end
        if competing[i] then trials[#trials+1]=competing[i] end
        if #trials>=limit then break end
    end
    local best=assess(accepted)
    for i=1,math.min(#trials,limit) do
        local skip={[trials[i]]=true}
        if limit==2 and i==1 then for _,e in ipairs(dropped) do skip[e]=true end end
        local candidates={}
        for j,p in ipairs(s.pairs) do
            if s.pulse and j%128==0 then s.pulse() end
            if type(p)=='table' and index[p.a] and index[p.b] and not skip[edge(p)] then
                candidates[#candidates+1]=p
            end
        end
        local restore=s.savePreviews and s.savePreviews()
        local trial=setmetatable({pairs=candidates,repairing=true,withheld=0},{__index=s})
        local rows,err=M.plan(trial)
        if not rows then return nil,err end
        local score=assess(rows)
        if preferences.compare(score,best,layout)>0 then
            s.withheld=math.max(0,s.withheld+#accepted-#rows)
            accepted,best=rows,score
        elseif restore then restore() end
    end
    return accepted
end

function M.plan(snapshot)
    if type(snapshot) ~= "table" or not array(snapshot.roster) or not array(snapshot.pairs)
        or type(snapshot.ownedSpecies) ~= "table" then return {} end
    local known = {}
    for species, value in pairs(snapshot.ownedSpecies) do
        if not identifier(species) or type(value) ~= "boolean" then return {} end
        if value then known[species] = true end
    end
    for id,n in pairs(snapshot.previousBirths or {}) do if n>0 then known[id]=true end end
    local ids,index,rosterById = rosterData(snapshot.roster,known,snapshot.parentContext)
    local countFirst=snapshot.prioritizeCopies==true
    local sparse=snapshot.sparseCleanup==true and snapshot.smart and #ids>240 and not countFirst and not snapshot.maxPairs
    snapshot.priorities=preferences.normalize(snapshot.priorities)
    local edges,graph,lookup = buildGraph(snapshot.pairs,ids,index,known,type(snapshot.resolveSkills) == "function",snapshot.pulse,countFirst,snapshot.priorities,rosterById)
    if snapshot.reportGraph and not snapshot.repairing then snapshot.reportGraph(ids,edges) end
    local layout=preferences.layout(snapshot.priorities,countFirst,preferences.hasLoss(edges,snapshot.pulse))
    local stock={}
    for _,m in ipairs(snapshot.roster) do
        if identifier(m.species) and not (snapshot.previousParents and snapshot.previousParents[m.id]) then
            stock[m.species]=(stock[m.species] or 0)+1
        end
    end
    if snapshot.maxPairs==1 then return planOne(snapshot,edges,ids,known,stock) end
    local exact=smallSpecies.choose(edges,known,snapshot.previousBirths,stock,snapshot.pulse,countFirst,snapshot.priorities,snapshot.maxPairs)
    local rows,used,held,best
    if exact then
        local mate,forced={},{}
        for _,decision in ipairs(exact) do
            local edge=decision.edge
            mate[edge.a],mate[edge.b]=edge.b,edge.a
            forced[edge]=decision.child
        end
        local _,limited=respectReserves(edges,mate,ids,snapshot.parentContext,snapshot.pulse)
        if not limited then
            rows,used=chooseChildren(edges,mate,ids,known,lookup,snapshot,forced)
            held=0
        end
    end
    if not rows then
        local function evaluate(hints)
            local mates=matchParents(edges,graph,snapshot.pulse,sparse,hints)
            local ok,reason=optimizePairs(graph,lookup,mates,known,snapshot.pulse,countFirst,hints,snapshot.priorities,sparse,snapshot.matchIndex)
            if not ok then return nil,reason end
            local withheld=respectReserves(edges,mates,ids,snapshot.parentContext,snapshot.pulse)
            local proposed,taken,score=chooseChildren(edges,mates,ids,known,lookup,snapshot,nil,sparse)
            if not best or preferences.compare(score,best,layout)>0 then
                rows,used,held,best=proposed,taken,withheld,score
            end
            return true
        end
        local ok,reason=evaluate()
        if not ok then return nil,reason end
        local hints=speciesMix.discoveryHints(edges,known,snapshot.pulse,snapshot.priorities,snapshot.previousBirths)
        if hints then
            ok,reason=evaluate(hints)
            if not ok then return nil,reason end
        end
        local decisions={}
        for _,row in ipairs(rows) do
            local edge=edgeOf(lookup,index[row.a],index[row.b])
            decisions[#decisions+1]={edge=edge,child=row.child}
        end
        local improved=smallSpecies.refineComponents(edges,decisions,known,snapshot.previousBirths,
            stock,snapshot.pulse,countFirst,snapshot.priorities)
        if improved then
            local mate,forced={},{}
            for _,entry in ipairs(improved) do
                local edge=entry.edge
                mate[edge.a],mate[edge.b]=edge.b,edge.a
                forced[edge]=entry.child
            end
            local _,limited=respectReserves(edges,mate,ids,snapshot.parentContext,snapshot.pulse)
            if not limited then
                local proposed,taken,score=chooseChildren(edges,mate,ids,known,lookup,snapshot,forced)
                if preferences.compare(score,best,layout)>0 then rows,used=proposed,taken end
            end
        end
    end
    if snapshot.maxPairs and #rows>snapshot.maxPairs then
        local verified
        rows,used,verified=capGoalRows(snapshot,rows,edges,ids,index,lookup,known,stock,layout)
        if not rows then return nil,used end
        if verified then snapshot.withheld=held; return rows end
    end
    local planned=#rows
    local retry=not snapshot.repairing and snapshot.parentContext and
        next(snapshot.parentContext.policy.thresholds) and #edges>planned and {table.unpack(rows)}
    local selected,err=selectSkills(snapshot,rows,used)
    if not selected then return nil,err end
    snapshot.withheld=held+(planned-#selected)+protectFinals(snapshot,selected,known)
    if retry and planned>#selected then
        return rematch(snapshot,retry,selected,index,lookup,known,stock,layout)
    end
    return selected
end

-- The exact set of parents being consumed determines which skills can be
-- inherited elsewhere. Re-evaluate it when a row is unchecked or held back.
function M.subset(snapshot,requested)
    local count=#requested
    -- Pinned routes do not have inheritance choices yet. selectSkills
    -- checks the actual returned trees after allocating the native slots.
    requested=safety.limit(requested,snapshot.parentContext,true)
    while #requested>0 do
        local rows,used={},{}
        for _,source in ipairs(requested) do
            if source.a==source.b or used[source.a] or used[source.b] then return nil,tr("勾选的配对含有重复亲本", "The selected pairs reuse a parent.") end
            used[source.a],used[source.b]=true,true
            local unlock=snapshot.parentContext and safety.isUnlock(snapshot.parentContext.policy,source)
            local buildUse=snapshot.parentContext and safety.isBuild(snapshot.parentContext.policy,source)
            rows[#rows+1]={a=source.a,b=source.b,goalSkill=source.goalSkill,skills={},unlock=unlock or nil,
                buildUse=buildUse or nil,
                buildSlot=source.buildSlot,buildTarget=source.buildTarget,buildFinal=source.buildFinal,buildRequired=source.buildRequired,
                bridge=source.bridge,seedStep=source.seedStep,
                routeSwap=source.routeSwap,routeCarry=source.routeCarry,
                materialParent=source.materialParent,materialSpare=source.materialSpare,materialMate=source.materialMate,
                wantedTarget=source.wantedTarget,wantedFinal=source.wantedFinal,xRouteGoal=source.xRouteGoal,alsoTargets=source.alsoTargets,
                child={species=source.species,name=source.name,rank=source.rank}}
        end
        local result,err=selectSkills(snapshot,rows,used)
        if not result then return nil,err end
        if protectFinals(snapshot,result,snapshot.ownedSpecies)==0 then return result,count-#result end
        requested=result
    end
    return {},count
end

function M.firstOnly(snapshot,first)
    local rows,err=M.subset(snapshot,{first})
    if not rows then return nil,err end
    if not rows[1] then return nil,tr("单独执行首对会失去毕业技能的最后一份，已保留亲本", "Synthesizing just the first pair would lose the last copy of a final talent. Both parents have been kept.") end
    return rows[1]
end

return M
