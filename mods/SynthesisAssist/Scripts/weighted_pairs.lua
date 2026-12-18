-- Weighted general matching, Edmonds' primal-dual blossom algorithm.
-- Adapted from ShahjalalShohag/code-library, Graph Theory/Blossom Algorithm Weighted.cpp
-- commit 0884be6ab81fce26b8bba76d6013b3fcaadd92fd. Lua adaptation uses dynamic
-- storage, cooperative yields and exact lexicographic breeding objectives.
--[[
Copyright (c) 2021 Shahjalal Shohag
License: MIT

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
]]
local M={}
local policy=require("synthesis_priorities")

local function bits(x)
    local width=0
    while x>0 do width=width+1; x=x>>1 end
    return width
end

-- Large components with many distinct ranks need more than 64 bits. All dual
-- arithmetic stays integral. Lower limbs are unsigned, the last limb signed;
-- this also represents negative slack on edges internal to a blossom.
-- A signed 64-bit integer can hold the six terms of a slack comparison
-- plus a carry at this radix. Many common layouts now fit in two limbs.
local limbBits=52
local radix=1<<limbBits
local mask=radix-1
local wide={}
local function number(size)
    local result={}
    for i=1,size do result[i]=0 end
    return setmetatable(result,wide)
end
function wide.__add(a,b)
    local result,carry={},0
    for i=1,#a-1 do
        local sum=a[i]+b[i]+carry
        result[i],carry=sum & mask,sum//radix
    end
    result[#a]=a[#a]+b[#a]+carry
    return setmetatable(result,wide)
end
function wide.__sub(a,b)
    local result,carry={},0
    for i=1,#a-1 do
        local diff=a[i]-b[i]+carry
        result[i],carry=diff & mask,diff//radix
    end
    result[#a]=a[#a]-b[#a]+carry
    return setmetatable(result,wide)
end
function wide.__lt(a,b)
    for i=#a,1,-1 do
        if a[i]~=b[i] then return a[i]<b[i] end
    end
    return false
end
function wide.__eq(a,b)
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
function wide.__idiv(a,two)
    local result,carry={},0
    for i=#a,1,-1 do
        local value=carry*radix+a[i]
        result[i],carry=value//two,value%two
    end
    return setmetatable(result,wide)
end

-- Represent the configured group order exactly for each additive matching
-- seed. Distinct births and repeat counts are verified on the actual batch.
local function scoreLayout(vertices,graph,lookup,known,pulse,countFirst,hints,priorities)
    local edges,byRank,hasLoss={},{},false
    local lows,highs={},{}
    local localId={}
    for i,v in ipairs(vertices) do localId[v]=i end
    for i,v in ipairs(vertices) do
        if pulse then pulse() end
        for _,u in ipairs(graph[v]) do
            local j=localId[u]
            if j and i<j then
                local edge=lookup[math.min(u,v)][math.max(u,v)]
                local hint=hints and hints[edge]
                local child=hint and hint.child or edge.children[1]
                local graduates,coverage=policy.value(edge,child,"graduates"),policy.value(edge,child,"coverage")
                local discovery=hint and hint.discovery or (not hints and not known[child.species] and 1 or 0)
                if not countFirst and discovery==0 and (graduates<0 or (graduates==0 and coverage<0)) then goto nextEdge end
                local rank=child.rank
                local retained,usable=policy.value(edge,child,"retainedPlus"),policy.value(edge,child,"usablePlus")
                if retained<0 or usable<0 then hasLoss=true end
                byRank[rank]=true
                local values={graduates,policy.value(edge,child,"combos"),
                    policy.value(edge,child,"upgrades"),discovery,policy.value(edge,child,"progress"),
                    policy.value(edge,child,"route"),1,coverage,hint and hint.spread or 0,hint and hint.variety or 0,
                    retained,usable,policy.value(edge,child,"twoTwo"),policy.value(edge,child,"twoThree")}
                -- Visit the scores while this one row is hot. The signed bounds
                -- and field order are independent of the edge iteration order.
                for k=1,#values do
                    local value=values[k]
                    assert(math.type(value)=='integer' and value>=-0x3fffffff and value<=0x3fffffff,'invalid matching score')
                    if not lows[k] or value<lows[k] then lows[k]=value end
                    if not highs[k] or value>highs[k] then highs[k]=value end
                end
                edges[#edges+1]={a=i,b=j,rank=rank,values=values}
                if pulse and #edges%128==0 then pulse() end
            end
            ::nextEdge::
        end
    end
    local ranks={}
    for rank in pairs(byRank) do ranks[#ranks+1]=rank end
    table.sort(ranks)
    local cap=#vertices//2
    local fields={}
    local function field(index,rank,absolute)
        local low,high
        if rank then low,high=0,1
        else low,high=lows[index],highs[index] end
        -- Above the cardinality field, offsetting a score by its minimum
        -- would reward or punish using more parents even when totals tie.
        if absolute and high then low,high=math.min(0,low),math.max(0,high) end
        if high and high>low then
            fields[#fields+1]={index=index,rank=rank,low=absolute and 0 or low,width=bits(cap*(high-low))}
        end
    end
    -- Place the least important fields at the low end. With fixed cardinality
    -- the last (lowest) rank count is completely determined by the others.
    local layout=policy.layout(priorities,countFirst,hasLoss)
    local indices={graduates=1,combos=2,upgrades=3,discoveries=4,progress=5,route=6,
        pairs=7,coverage=8,spread=9,variety=10,retainedPlus=11,usablePlus=12,twoTwo=13,twoThree=14}
    local cardinality
    for i,key in ipairs(layout) do if key=="pairs" then cardinality=i; break end end
    for i=#layout,1,-1 do
        local key=layout[i]
        if key=="ranks" then
            for r=2,#ranks do field(nil,ranks[r]) end
        elseif indices[key] then field(indices[key],nil,i<=cardinality) end
    end
    local top=0
    for _,f in ipairs(fields) do f.offset=top; top=top+f.width end
    local required=top+1+bits(8*#vertices)
    local size=required<=62 and 0 or (required//limbBits+1)
    local zero=size==0 and 0 or number(size)
    local function addField(weight,value,offset)
        if size==0 then return weight | (value<<offset) end
        local i=offset//limbBits+1
        -- Each field fits in 31 bits, including the distance from its
        -- minimum. Extract the spill before a left shift can discard it.
        local shift=offset%limbBits
        local spill=value>>(limbBits-shift)
        weight[i]=weight[i] | ((value<<shift) & mask)
        if spill~=0 then weight[i+1]=weight[i+1] | spill end
        return weight
    end
    local maximum=zero
    for i,e in ipairs(edges) do
        if pulse and i%128==0 then pulse() end
        local weight,negative=size==0 and 0 or number(size),nil
        for _,f in ipairs(fields) do
            local value=f.rank and (e.rank==f.rank and 1 or 0) or (e.values[f.index]-f.low)
            if value<0 then
                negative=addField(negative or (size==0 and 0 or number(size)),-value,f.offset)
            else
                weight=addField(weight,value,f.offset)
            end
        end
        if negative then weight=weight-negative end
        if maximum<weight then maximum=weight end
        e.twice=weight+weight
        e.values=nil
    end
    return edges,zero,maximum
end

local function blossom(n,edges,zero,maximum,pulse)
    -- matrix[x][y] retains the original directed endpoints of the best edge
    -- between two contracted nodes. Real-vertex neighbors never change.
    local matrix,neighbors,inside={},{},{}
    local top,mate,parent,dual,cycle={},{},{},{},{}
    for v=1,n do
        matrix[v],neighbors[v],inside[v]={},{},{[v]=v}
        top[v],dual[v]=v,maximum
    end
    for i,e in ipairs(edges) do
        if pulse and i%256==0 then pulse() end
        matrix[e.a][e.b]=e
        matrix[e.b][e.a]={a=e.b,b=e.a,twice=e.twice}
        neighbors[e.a][#neighbors[e.a]+1]=e.b
        neighbors[e.b][#neighbors[e.b]+1]=e.a
    end
    local last=n
    local state,slack,queue
    local OUTER,INNER=1,2
    local twoLimbs=type(zero)=="table" and #zero==2
    local function distance(e) return dual[e.a]+dual[e.b]-e.twice end
    local function lessSlack(e,old) return distance(e)<distance(old) end
    local function isTight(e) return distance(e)==zero end
    if type(zero)=="table" then
        -- Scanning an edge does not need to materialize either multiword
        -- slack. A high-place difference of three exceeds any possible carry
        -- from the three positive and three negative lower-place terms.
        lessSlack=function(e,old)
            local a,b,w=dual[e.a],dual[e.b],e.twice
            local c,d,v=dual[old.a],dual[old.b],old.twice
            local difference=0
            for i=#w,1,-1 do
                difference=difference*radix+a[i]+b[i]+v[i]-c[i]-d[i]-w[i]
                if difference>=3 then return false end
                if difference<=-3 then return true end
            end
            return difference<0
        end
        isTight=function(e)
            local a,b,w=dual[e.a],dual[e.b],e.twice
            local carry=0
            for i=1,#w-1 do
                local value=carry+a[i]+b[i]-w[i]
                if (value & mask)~=0 then return false end
                carry=value//radix
            end
            return carry+a[#w]+b[#w]-w[#w]==0
        end
    end
    if twoLimbs then
        -- A contracted edge can point at two different leaves. Compare all
        -- six terms and multiply only when a low-limb carry could decide it.
        lessSlack=function(e,old)
            local a,b,w=dual[e.a],dual[e.b],e.twice
            local c,d,v=dual[old.a],dual[old.b],old.twice
            local hi=a[2]+b[2]+v[2]-c[2]-d[2]-w[2]
            if hi>=3 then return false end
            return hi<=-3 or hi*radix+a[1]+b[1]+v[1]-c[1]-d[1]-w[1]<0
        end
        isTight=function(e)
            local a,b,w=dual[e.a],dual[e.b],e.twice
            local low=a[1]+b[1]-w[1]
            return (low & mask)==0 and a[2]+b[2]-w[2]+low//radix==0
        end
    end
    local function relax(u,x)
        local old=slack[x]
        -- Several neighbours can belong to the same contracted blossom.
        -- The representative edge matrix[u][x] is identical for all of them.
        if not old or (old~=u and lessSlack(matrix[u][x],matrix[old][x])) then slack[x]=u end
    end
    local function recompute(x)
        slack[x]=nil
        for u=1,n do
            if matrix[u][x] and top[u]~=x and state[top[u]]==OUTER then relax(u,x) end
        end
    end
    local function enqueue(x)
        if x<=n then queue[#queue+1]=x
        else for _,child in ipairs(cycle[x]) do enqueue(child) end end
    end
    local function setTop(x,b)
        top[x]=b
        if x>n then for _,child in ipairs(cycle[x]) do setTop(child,b) end end
    end
    local function reverseTail(list)
        local a,b=2,#list
        while a<b do list[a],list[b]=list[b],list[a]; a,b=a+1,b-1 end
    end
    local function orient(list,child)
        for i,v in ipairs(list) do
            if v==child then
                if i%2==0 then reverseTail(list); return #list-i+2 end
                return i
            end
        end
        error('invalid alternating cycle')
    end
    local function link(u,v)
        local edge=matrix[u][v]
        mate[u]=edge.b
        if u<=n then return end
        local list,entry=cycle[u],inside[u][edge.a]
        local start=orient(list,entry)
        for i=1,start-1,2 do link(list[i],list[i+1]); link(list[i+1],list[i]) end
        link(entry,v)
        local rotated={}
        for i=start,#list do rotated[#rotated+1]=list[i] end
        for i=1,start-1 do rotated[#rotated+1]=list[i] end
        cycle[u]=rotated
    end
    local function augment(u,v)
        while u do
            local nextNode=top[mate[u]]
            link(u,v)
            if not nextNode then return end
            local previous=top[parent[nextNode]]
            link(nextNode,previous)
            u,v=previous,nextNode
        end
    end
    local function ancestor(u,v)
        local seen={}
        while u or v do
            if u then
                if seen[u] then return u end
                seen[u]=true
                u=top[mate[u]]
                if u then u=top[parent[u]] end
            end
            u,v=v,u
        end
    end
    local function contract(u,root,v)
        local b=n+1
        while top[b] do b=b+1 end
        last=math.max(last,b)
        dual[b],state[b],mate[b]=zero,OUTER,mate[root]
        local list={root}
        local function trace(x)
            while x~=root do
                local m=top[mate[x]]
                list[#list+1]=x
                list[#list+1]=m
                enqueue(m)
                x=top[parent[m]]
            end
        end
        trace(u); reverseTail(list); trace(v)
        cycle[b]=list
        setTop(b,b)
        matrix[b],inside[b]={},{}
        for x=1,last do matrix[x][b]=nil end
        for _,child in ipairs(list) do
            if pulse then pulse() end
            for x=1,last do
                local e=matrix[child][x]
                if e and top[x]~=b then
                    local old=matrix[b][x]
                    if not old or lessSlack(e,old) then
                        matrix[b][x],matrix[x][b]=e,matrix[x][child]
                    end
                end
            end
            for leaf in pairs(inside[child]) do inside[b][leaf]=child end
        end
        recompute(b)
    end
    local function expand(b)
        local list=cycle[b]
        for _,child in ipairs(list) do setTop(child,child) end
        local entry=inside[b][matrix[b][parent[b]].a]
        local start=orient(list,entry)
        for i=1,start-1,2 do
            local inner,outer=list[i],list[i+1]
            parent[inner]=matrix[outer][inner].a
            state[inner],state[outer],slack[inner]=INNER,OUTER,nil
            recompute(outer); enqueue(outer)
        end
        state[entry],parent[entry]=INNER,parent[b]
        for i=start+1,#list do
            local child=list[i]
            state[child]=nil
            recompute(child)
        end
        top[b]=nil
    end
    local function tight(e)
        local u,v=top[e.a],top[e.b]
        if not state[v] then
            parent[v],state[v]=e.a,INNER
            local m=top[mate[v]]
            state[m],slack[m],slack[v]=OUTER,nil,nil
            enqueue(m)
        elseif state[v]==OUTER then
            local root=ancestor(u,v)
            if root then contract(u,root,v)
            else augment(u,v); augment(v,u); return true end
        end
        return false
    end
    local function stage()
        state,slack,queue={},{},{}
        for x=1,last do
            if top[x]==x and not mate[x] then parent[x],state[x]=nil,OUTER; enqueue(x) end
        end
        if #queue==0 then return false end
        local head=1
        while true do
            while head<=#queue do
                if pulse then pulse() end
                local u=queue[head]; head=head+1
                if state[top[u]]==OUTER then
                    local row,a=matrix[u],dual[u]
                    local adjacent=neighbors[u]
                    for index=1,#adjacent do
                        local v=adjacent[index]
                        local x=top[v]
                        -- An inner vertex cannot grow the alternating tree.
                        -- Contraction and expansion rebuild the outer slack.
                        -- Read top[u] on each edge because tight() may contract.
                        if x~=top[u] and state[x]~=INNER then
                            local e=row[v]
                            if twoLimbs and x==v then
                                -- Both edges end at the same real vertex. Its dual
                                -- cancels when comparing slack. A contracted node
                                -- may have different endpoints, so use relax there.
                                local b,w=dual[v],e.twice
                                local low=a[1]+b[1]-w[1]
                                if (low & mask)==0 and a[2]+b[2]-w[2]+low//radix==0 then
                                    if tight(e) then return true end
                                else
                                    local old=slack[v]
                                    if not old then slack[v]=u
                                    else
                                        local c,t=dual[old],matrix[old][v].twice
                                        local high=a[2]-c[2]+t[2]-w[2]
                                        -- The low terms have magnitude below two
                                        -- radices. Only multiply a high part of -1,
                                        -- 0 or 1. A tie keeps the first edge.
                                        if high<=-2 or (high<2 and high*radix+a[1]-c[1]+t[1]-w[1]<0) then
                                            slack[v]=u
                                        end
                                    end
                                end
                            elseif isTight(e) then
                                if tight(e) then return true end
                            else relax(u,x) end
                        end
                    end
                end
            end
            local delta
            local function consider(d) if not delta or d<delta then delta=d end end
            for b=n+1,last do
                if top[b]==b and state[b]==INNER then consider(dual[b]//2) end
            end
            for x=1,last do
                if top[x]==x and slack[x] and state[x]~=INNER then
                    local d=distance(matrix[slack[x]][x])
                    if not state[x] then consider(d)
                    elseif state[x]==OUTER then consider(d//2) end
                end
            end
            if not delta then return false end
            for u=1,n do
                if state[top[u]]==OUTER then
                    if not (delta<dual[u]) then return false end
                    dual[u]=dual[u]-delta
                elseif state[top[u]]==INNER then dual[u]=dual[u]+delta end
            end
            local doubled=delta+delta
            for b=n+1,last do
                if top[b]==b then
                    if state[b]==OUTER then dual[b]=dual[b]+doubled
                    elseif state[b]==INNER then dual[b]=dual[b]-doubled end
                end
            end
            head,queue=1,{}
            for x=1,last do
                local u=slack[x]
                if top[x]==x and u and top[u]~=x then
                    local e=matrix[u][x]
                    if isTight(e) and tight(e) then return true end
                end
            end
            for b=n+1,last do
                if top[b]==b and state[b]==INNER and dual[b]==zero then expand(b) end
            end
            if pulse then pulse() end
        end
    end
    local matched=0
    while stage() do
        matched=matched+1
        if pulse then pulse("match",matched,n//2) end
    end
    return mate
end

-- Index only the pure numeric problem sent to blossom. The same local
-- graph may recur after a parent gains a level or an unrelated goal changes.
-- Preserve edge order for ties. No monster, skill choice or native object
-- belongs in this index. Compare exact bytes, including signed wide weights.
local matchBytes=4*1024*1024
local function matchKey(n,edges,zero,pulse)
    if #edges<64 or n>65535 then return end
    local limbs=type(zero)=="table" and #zero or 0
    if limbs>32 then return end
    local fmt=limbs==0 and "<I2I2j" or "<I2I2"..string.rep("I8",limbs-1).."j"
    if #edges*string.packsize(fmt)>matchBytes//2 then return end
    local parts={string.pack("<I2B",n,limbs)}
    for i,e in ipairs(edges) do
        if i%256==0 and pulse then pulse() end
        if limbs==0 then parts[i+1]=string.pack(fmt,e.a,e.b,e.twice)
        else parts[i+1]=string.pack(fmt,e.a,e.b,table.unpack(e.twice)) end
    end
    return table.concat(parts)
end

local function remember(bank,key,result,n)
    if bank.entries[key] then return end
    while #bank.order>=12 or bank.bytes+#key>matchBytes do
        local oldest=table.remove(bank.order,1)
        bank.entries[oldest]=nil
        bank.bytes=bank.bytes-#oldest
    end
    local localMate={}
    for i=1,n do localMate[i]=result[i] end
    bank.entries[key]=localMate
    bank.order[#bank.order+1]=key
    bank.bytes=bank.bytes+#key
end

function M.solve(vertices,graph,lookup,known,mate,pulse,countFirst,hints,priorities,cache)
    -- The caller's matching stays intact until all mates have been validated.
    local key
    local ok,result=pcall(function()
        if pulse then pulse("match",0,#vertices//2) end
        local edges,zero,maximum=scoreLayout(vertices,graph,lookup,known,pulse,countFirst,hints,priorities)
        if cache then
            key=matchKey(#vertices,edges,zero,pulse)
            local saved=key and cache.bank.entries[key]
            if saved then
                cache.hits=cache.hits+1
                return saved
            end
        end
        return blossom(#vertices,edges,zero,maximum,pulse)
    end)
    if not ok then return false,tostring(result) end
    for i,v in ipairs(vertices) do
        local j=result[i]
        if j then
            local u=vertices[j]
            if not u or i==j or result[j]~=i or not lookup[math.min(u,v)][math.max(u,v)] then
                return false,'invalid matching returned'
            end
        end
    end
    if key then remember(cache.bank,key,result,#vertices) end
    for i,v in ipairs(vertices) do mate[v]=vertices[result[i]] or 0 end
    return true
end
return M
