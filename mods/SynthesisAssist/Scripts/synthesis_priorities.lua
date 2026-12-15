local M={}
-- Treat the current roster and earlier planned births as known even if
-- the Monsterpedia snapshot is incomplete. Never edit the live registry.
function M.known(raw,previous)
    if not raw or not raw.registered then return nil end
    local known={}
    for id,v in pairs(raw.registered) do known[id]=v end
    for _,m in ipairs(raw.monsters or {}) do if m.kind then known[m.kind]=true end end
    for id,n in pairs(previous or {}) do if n>0 then known[id]=true end end
    return known
end
local defaults={"discovery","enhancement","diversity","talents","rank"}
local names={discovery=true,enhancement=true,diversity=true,talents=true,rank=true}
local benefits={"graduates","coverage","combos","upgrades","route","progress"}
M.benefits=benefits
local additive={table.unpack(benefits)}
additive[7],additive[8]="retainedPlus","usablePlus"
additive[9],additive[10]="twoTwo","twoThree"
M.additive=additive

local function valid(order,size)
    if type(order)~="table" then return false end
    local seen,count={},0
    for i,id in pairs(order) do
        if math.type(i)~="integer" or i<1 or i>size or not names[id] or seen[id] then return false end
        seen[id]=true; count=count+1
    end
    return count==size and (size==5 or not seen.enhancement)
end
function M.valid(order) return valid(order,5) end
function M.legacy(order) return valid(order,4) end

function M.normalize(order)
    if M.legacy(order) then
        local list={table.unpack(order)}
        for i,id in ipairs(order) do
            if id=="diversity" or id=="talents" then table.insert(list,i,"enhancement"); break end
        end
        return list
    end
    if not M.valid(order) then order=defaults end
    return {table.unpack(order)}
end

-- Ranks G through X, in species_route_graph.grade order. Never add both
-- parents' plus values. Losing an existing point is worse than wasting a
-- level bonus. Two uncapped choices tie, even at very different ranks.
local caps={3,5,10,20,35,50,70,85,100}
function M.cap(rank) return caps[rank] end
function M.promotionRank(m,rank)
    if caps[rank] and m.plus<100 and (m.level==100 or m.plus==caps[rank]) then return rank end
end
function M.enhancement(a,b,rank)
    local cap=caps[rank]
    if not cap or not a or not b or not a.plus or not b.plus or not a.level or not b.level then
        return 0,0
    end
    local levels=a.level+b.level
    local bonus=levels>=100 and 2*(levels//20) or math.max(0,levels//10-1)
    local base=math.max(a.plus,b.plus)
    local actual=math.min(base+bonus,cap)
    return math.min(0,actual-base),math.max(0,actual-base)-bonus,actual,cap
end

-- Cardinality is a safeguard inside the objectives, never a penalty for
-- producing an extra copy. Compare repeat concentration only at equal size.
local cache={}
function M.hasLoss(edges,pulse)
    for i,edge in ipairs(edges) do
        if pulse and i%256==0 then pulse() end
        for _,c in ipairs(edge.children) do
            if M.value(edge,c,"retainedPlus")<0 or M.value(edge,c,"usablePlus")<0 then return true end
        end
    end
    return false
end
function M.layout(order,countFirst,hasLoss)
    local list=M.normalize(order)
    local key=table.concat(list,",")..(countFirst and ":goal" or ":cleanup")..(hasLoss and ":loss" or "")
    if cache[key] then return cache[key] end
    local fields,used={},{}
    local function add(id)
        if not used[id] then fields[#fields+1]=id;used[id]=true end
    end
    if countFirst then add("pairs") end
    -- Only ordinary offers have these scores, after target reservations.
    if list[1]=="discovery" then add("discoveries") end
    add("twoTwo"); add("twoThree")
    for _,id in ipairs(list) do
        if id=="discovery" then add("discoveries")
        elseif id=="enhancement" then
            -- A capped bonus must not make the empty batch optimal. In
            -- lossless pools leave the existing cardinality tiebreak intact.
            if hasLoss then add("pairs") end
            add("retainedPlus");add("usablePlus")
        elseif id=="diversity" then add("variety");add("pairs");add("spread")
        elseif id=="talents" then
            for _,f in ipairs(benefits) do
                if f=="route" then add("pairs") end
                add(f)
            end
        else add("ranks");add("pairs") end
    end
    fields[#fields+1]="owned"
    cache[key]=fields
    return fields
end

function M.compare(a,b,layout)
    if not b then return 1 end
    for _,f in ipairs(layout) do
        if f=="ranks" then
            local x,y=a.ranks,b.ranks
            for i=1,math.max(#x,#y) do
                local v,w=x[i] or -1,y[i] or -1
                if v~=w then return v>w and 1 or -1 end
            end
        else
            local x,y=a[f] or 0,b[f] or 0
            if x~=y then return x>y and 1 or -1 end
        end
    end
    return 0
end

function M.value(edge,child,key)
    return (child.score and child.score[key]) or (edge and edge[key]) or 0
end

-- Only for the initial graph sort. No births have been assigned here, so
-- diversity and stock are tied. Resolve score fallbacks once per edge.
function M.edgeSortKey(order,known)
    local fields={}
    for _,field in ipairs(M.layout(order)) do
        if field~="pairs" and field~="variety" and field~="spread" and field~="owned" then
            fields[#fields+1]=field
        end
    end
    return function(edge)
        local child=edge.children[1]
        local key={}
        for i,field in ipairs(fields) do
            if field=="discoveries" then key[i]=known[child.species] and 0 or 1
            elseif field=="ranks" then key[i]=child.rank
            else key[i]=M.value(edge,child,field) end
        end
        return key
    end
end

local function choice(a,b,counts,known,stock,edge,order,otherEdge,gain,otherGain)
    if not b then return true end
    local ai,bi=a.species,b.species
    local ac,bc=counts[ai] or 0,counts[bi] or 0
    if (order or defaults)[1]=="discovery" then
        local x,y=ac==0 and not known[ai],bc==0 and not known[bi]
        if x~=y then return x end
    end
    for i=9,10 do
        local x=gain and gain[i] or M.value(edge,a,additive[i])
        local y=otherGain and otherGain[i] or M.value(otherEdge or edge,b,additive[i])
        if x~=y then return x>y end
    end
    if order and #order==4 then order=M.normalize(order) end
    for _,group in ipairs(order or defaults) do
        if group=="discovery" then
            local x,y=ac==0 and not known[ai],bc==0 and not known[bi]
            if x~=y then return x end
        elseif group=="enhancement" then
            for i=7,8 do
                local x=gain and gain[i] or M.value(edge,a,additive[i])
                local y=otherGain and otherGain[i] or M.value(otherEdge or edge,b,additive[i])
                if x~=y then return x>y end
            end
        elseif group=="diversity" then
            if ac~=bc then return ac<bc end
        elseif group=="rank" then
            if a.rank~=b.rank then return a.rank>b.rank end
        else
            for i,f in ipairs(benefits) do
                local x=gain and gain[i] or M.value(edge,a,f)
                local y=otherGain and otherGain[i] or M.value(otherEdge or edge,b,f)
                if x~=y then return x>y end
            end
        end
    end
    if (stock[ai] or 0)~=(stock[bi] or 0) then return (stock[ai] or 0)<(stock[bi] or 0) end
    if type(ai)~=type(bi) then return type(ai)=="number" end
    return ai<bi
end
M.precedes=choice
return M
