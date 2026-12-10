-- Exact parent and offspring choices for a small component of eligible pairs.
local M = {}
local MAX_PARENTS, MAX_VISITS = 8, 45000
local policy=require("synthesis_priorities")
local benefits=policy.additive

local function choose(edges, known, prior, stock, pulse, countFirst, incumbent, limit, priorities, maxPairs)
    known, prior, stock = known or {}, prior or {}, stock or {}
    local parents, seen = {}, {}
    for _,edge in ipairs(edges) do
        for _,v in ipairs({edge.a, edge.b}) do
            if not seen[v] then
                seen[v], parents[#parents+1] = true, v
                if #parents > MAX_PARENTS then return nil,0 end
            end
        end
    end
    table.sort(parents)
    local bits, partners = {}, {}
    for i,v in ipairs(parents) do
        local bit=1 << (i-1)
        bits[v], partners[bit] = bit, {}
    end
    for _,edge in ipairs(edges) do
        local a,b = bits[edge.a], bits[edge.b]
        if a>b then a,b=b,a end
        local list=partners[a]
        list[#list+1]={other=b,edge=edge}
    end
    for _,list in pairs(partners) do table.sort(list,function(a,b) return a.other<b.other end) end

    -- Count the search nodes before enumerating any offspring assignments.
    -- This bound includes the option to leave the first parent unmatched.
    local size = {[0]=1}
    local function visits(mask)
        if size[mask] then return size[mask] end
        local first = mask & -mask
        local rest = mask ~ first
        local total = 1 + visits(rest)
        for _,link in ipairs(partners[first]) do
            if (rest & link.other) ~= 0 then
                total = total + #link.edge.children * visits(rest ~ link.other)
                if total>limit then break end
            end
        end
        size[mask]=math.min(total,limit+1)
        return size[mask]
    end
    local all=(1 << #parents)-1
    local budget=visits(all)
    if budget>limit then return nil,0 end

    local order=policy.layout(priorities,countFirst,policy.hasLoss(edges,pulse))
    local score,bestScore={},nil
    for _,key in ipairs(order) do score[key]=0 end
    local ranks,byRank,counts={}, {}, {}
    for _,edge in ipairs(edges) do
        for _,child in ipairs(edge.children) do
            if byRank[child.rank]==nil then
                byRank[child.rank]=0
                ranks[#ranks+1]=child.rank
            end
        end
    end
    table.sort(ranks,function(a,b) return a>b end)
    local held,best,bestRanks={}, {}, {}
    local owned,bestOwned=0,0
    local function improved()
        if not bestScore then return true end
        for _,key in ipairs(order) do
            if key=="ranks" then
                for _,rank in ipairs(ranks) do
                    if byRank[rank]~=bestRanks[rank] then return byRank[rank]>bestRanks[rank] end
                end
            elseif score[key]~=bestScore[key] then return score[key]>bestScore[key] end
        end
        return owned<bestOwned
    end
    local function change(edge,child,delta,earlier)
        local id=child.species
        if earlier==0 then
            score.variety=score.variety+delta
            if not known[id] then score.discoveries=score.discoveries+delta end
        end
        score.pairs=score.pairs+delta
        score.spread=score.spread-delta*earlier
        counts[id]=(counts[id] or 0)+delta
        byRank[child.rank]=byRank[child.rank]+delta
        owned=owned+delta*(stock[id] or 0)
        for _,key in ipairs(benefits) do
            local value=child.score and child.score[key]
            score[key]=score[key]+delta*(value or edge[key] or 0)
        end
    end
    local function remember(rows)
        bestScore={}
        for _,key in ipairs(order) do bestScore[key]=score[key] end
        for _,rank in ipairs(ranks) do bestRanks[rank]=byRank[rank] end
        bestOwned=owned
        best=rows
    end
    -- Keep the caller's exact parents and options on ties.
    if incumbent then
        for _,row in ipairs(incumbent) do
            local id=row.child.species
            change(row.edge,row.child,1,(counts[id] or 0)+(prior[id] or 0))
        end
        remember(incumbent)
        for i=#incumbent,1,-1 do
            local row=incumbent[i]
            local id=row.child.species
            change(row.edge,row.child,-1,counts[id]+(prior[id] or 0)-1)
        end
    end
    local work=0
    local function search(mask)
        work=work+1
        if pulse and work%128==0 then pulse() end
        if mask==0 or #held==maxPairs then
            if improved() then remember({table.unpack(held)}) end
            return
        end
        local first=mask & -mask
        local rest=mask ~ first
        for _,link in ipairs(partners[first]) do
            if (rest & link.other)~=0 then
                for _,child in ipairs(link.edge.children) do
                    local id=child.species
                    local earlier=(counts[id] or 0)+(prior[id] or 0)
                    held[#held+1]={edge=link.edge,child=child}
                    change(link.edge,child,1,earlier)
                    search(rest ~ link.other)
                    change(link.edge,child,-1,earlier)
                    held[#held]=nil
                end
            end
        end
        search(rest)
    end
    search(all)
    return best,budget
end

function M.choose(edges,known,prior,stock,pulse,countFirst,priorities,maxPairs)
    local result=choose(edges,known,prior,stock,pulse,countFirst,nil,MAX_VISITS,priorities,maxPairs)
    return result
end

-- Keep large components as the weighted matcher's proposal. In each small
-- component, parents the proposal left unmatched are available for exchange.
-- The comparison counts every offspring currently chosen outside the component.
function M.refineComponents(edges,baseline,known,prior,stock,pulse,countFirst,priorities)
    local parent={}
    local function root(v)
        if not parent[v] then parent[v]=v end
        while parent[v]~=v do
            parent[v]=parent[parent[v]]
            v=parent[v]
        end
        return v
    end
    for i,edge in ipairs(edges) do
        local a,b=root(edge.a),root(edge.b)
        if a<b then parent[b]=a elseif b<a then parent[a]=b end
        if pulse and i%128==0 then pulse() end
    end
    local groups={}
    for v in pairs(parent) do
        local id=root(v)
        local group=groups[id]
        if not group then group={id=id,size=0,edges={},rows={}}; groups[id]=group end
        group.size=group.size+1
    end
    local small={}
    for _,group in pairs(groups) do
        if group.size<=MAX_PARENTS then small[#small+1]=group end
    end
    if #small==0 then return nil end
    table.sort(small,function(a,b) return a.size<b.size or (a.size==b.size and a.id<b.id) end)
    for _,edge in ipairs(edges) do
        local group=groups[root(edge.a)]
        if group.size<=MAX_PARENTS then group.edges[#group.edges+1]=edge end
    end
    local counts={}
    for id,n in pairs(prior or {}) do counts[id]=n end
    local function add(rows,delta)
        for _,row in ipairs(rows) do
            local species=row.child.species
            counts[species]=(counts[species] or 0)+delta
        end
    end
    add(baseline,1)
    for _,row in ipairs(baseline) do
        local group=groups[root(row.edge.a)]
        group.rows[#group.rows+1]=row
    end
    local changed=false
    local remaining=2*MAX_VISITS
    for _,group in ipairs(small) do
        if remaining<=0 then break end
        add(group.rows,-1)
        local found,used=choose(group.edges,known,counts,stock,pulse,countFirst,group.rows,math.min(MAX_VISITS,remaining),priorities)
        remaining=remaining-used
        if found and found~=group.rows then
            group.rows,group.changed,changed=found,true,true
        end
        add(group.rows,1)
    end
    if not changed then return nil end
    local result={}
    for _,row in ipairs(baseline) do
        if not groups[root(row.edge.a)].changed then result[#result+1]=row end
    end
    for _,group in ipairs(small) do
        if group.changed then
            for _,row in ipairs(group.rows) do result[#result+1]=row end
        end
    end
    return result
end

return M
