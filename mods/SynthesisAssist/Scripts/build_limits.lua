-- Score the species' possible *last two generations*, not the ranch.
-- A family that does not raise the stat can still be retained on one
-- side, with three distinct contributing grandparents on the other slots.
-- https://hyperwiki.jp/dqm4/status/   https://gamewith.jp/monsters4/594675
local data=require("species_recipes")
local peak=require("build_peak")
local M={}
local ids,groups,recipes,options,cache={},{},{},{},{}
local function add(list,key,x)
    if not list[key] then list[key]={} end
    table.insert(list[key],x)
end
for id,s in pairs(data.species) do
    ids[s[1]]=id
    add(groups,s[2],id)
end
for _,a in pairs(groups) do table.sort(a) end
for _,r in ipairs(data.recipes) do add(recipes,r[1],r) end
local function family(id)
    return peak.family(nil,data.species[id][1])
end
local gradeOf,cap={},{}
for id,s in pairs(data.species) do
    local rank=("GFEDCBASX"):find(s[3],1,true)
    gradeOf[id]=math.min(6,rank)
    cap[id]=require("synthesis_priorities").cap(rank)
end
local function candidates(slot)
    return groups[slot] or {slot}
end
function M.rank(kind,map)
    local id=ids[peak.catalogKey(kind,map)]
    return id and ("GFEDCBASX"):find(data.species[id][3],1,true)
end
local function pairable(r,x,y)
    if not r[2] then return true end
    local rank=("GFEDCB"):find(r[2],1,true)
    local l,h=gradeOf[x],gradeOf[y]
    return l==rank or h==rank or (l<rank and h<rank)
end

-- An intermediate can retain either parent or be a regular recipe result.
-- The fixed four ancestors must stay attached to this exact pairing.
local outputs={}
local function children(x,y)
    local key=math.min(x,y)*1024+math.max(x,y)
    if outputs[key] then return outputs[key] end
    local function is(a,s) return a==s or data.species[a][2]==s end
    local result={x,y}
    for _,r in ipairs(data.recipes) do
        if not r[5] and ((is(x,r[3]) and is(y,r[4])) or (is(x,r[4]) and is(y,r[3]))) and pairable(r,x,y) then
            result[#result+1]=r[1]
        end
    end
    outputs[key]=result
    return result
end
local function each(r,fn)
    if r[5] then
        local function partition(a,b,c,d)
            for _,x in ipairs(children(a,b)) do
                for _,y in ipairs(children(c,d)) do
                    fn(x,y,{family(a),family(b)},{family(c),family(d)},false,a,b,c,d)
                end
            end
        end
        partition(r[3],r[4],r[5],r[6])
        partition(r[3],r[5],r[4],r[6])
        partition(r[3],r[6],r[4],r[5])
    else
        for _,x in ipairs(candidates(r[3])) do
            for _,y in ipairs(candidates(r[4])) do
                if pairable(r,x,y) then fn(x,y) end
            end
        end
    end
end
local function parents(id)
    if options[id] then return options[id] end
    local list,seen={},{}
    local function include(a,b)
        local k=math.min(a,b)*10+math.max(a,b)
        if not seen[k] then list[#list+1]={a,b};seen[k]=true end
    end
    for f=1,8 do include(family(id),f) end
    for _,r in ipairs(recipes[id] or {}) do
        if r[5] then
            each(r,function(x,y) include(family(x),family(y)) end)
        else
            -- Every member of a family slot contributes the same family.
            include(family(candidates(r[3])[1]),family(candidates(r[4])[1]))
        end
    end
    options[id]=list
    return list
end
-- Collapse interchangeable family ingredients by rank and the attainable
-- grandparent pair. Keep one real witness for the plan tree.
local pools={}
local function pool(slot)
    if pools[slot] then return pools[slot] end
    local out,seen={},{}
    for _,id in ipairs(candidates(slot)) do
        for _,pair in ipairs(parents(id)) do
            local k=gradeOf[id]*100+math.min(pair[1],pair[2])*10+math.max(pair[1],pair[2])
            if not seen[k] then
                out[#out+1]={id,pair}
                seen[k]=out[#out]
            elseif cap[id]>cap[seen[k][1]] then seen[k][1]=id end
        end
    end
    pools[slot]=out
    return out
end
local function solve(id,stat)
    local function points(f) return peak.included(stat,f) and 1 or 0 end
    if points(family(id))==1 then return {score=10} end
    local best={score=7}
    local function try(x,y,l,r)
        -- Even two Lv.100 parents can add at most 20. Rebreeding
        -- afterwards would overwrite the very pedigree being tested.
        if math.max(cap[x],cap[y])+20<cap[id] then return end
        local p=2*(points(family(x))+points(family(y)))
        if p+6<=best.score then return end
        local a,b,c,d=l[1],l[2],r[1],r[2]
        local bonus=a~=b and a~=c and a~=d and b~=c and b~=d and c~=d and 2 or 0
        local score=p+points(a)+points(b)+points(c)+points(d)+bonus
        if score>best.score then
            best={score=score,left=l,right=r,a=data.species[x][1],b=data.species[y][1]}
        end
    end
    for _,r in ipairs(recipes[id] or {}) do
        if r[5] then each(r,try)
        else
            local left,right=pool(r[3]),pool(r[4])
            local p=2*(points(family(left[1][1]))+points(family(right[1][1])))
            if p+6>best.score then
                for _,x in ipairs(left) do
                    for _,y in ipairs(right) do
                        if pairable(r,x[1],y[1]) then try(x[1],y[1],x[2],y[2]) end
                        if best.score>=p+6 then break end
                    end
                    if best.score>=p+6 then break end
                end
            end
        end
        if best.score==10 then break end
    end
    -- An off-family species produced by two *different* scoring families
    -- can be retained once with a complementary pair for 8 points.
    if best.score<8 then
        for _,l in ipairs(parents(id)) do
            if l[1]~=l[2] and points(l[1])+points(l[2])==2 then
                for i=1,8 do
                    if points(i)==1 and i~=l[1] and i~=l[2] then
                        for j=i+1,8 do
                            if points(j)==1 and j~=l[1] and j~=l[2] then
                                return {score=8,a=data.species[id][1],left=l,right={i,j},partner=i}
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end
function M.target(b,map)
    local id=ids[peak.catalogKey(b.species,map)]
    if not id or not b.focus then return end
    if b.secondary then return M.dual(b,map) end
    local key=id*10+b.focus
    if not cache[key] then cache[key]=solve(id,b.focus) end
    return cache[key]
end
function M.score(b,map)
    local t=M.target(b.secondary and {species=b.species,focus=b.focus} or b,map)
    return t and t.score
end
-- A secondary maximum is meaningful only on a *single attainable tree*
-- that reaches the primary goal. Keep witnesses so preparation, display
-- and the last cross all agree. Scores depend on families, not individuals.
local dualCache={}
local function mask(pair) return (1<<pair[1])|(1<<pair[2]) end
-- When neither input family is an allowed output, keeping a parent
-- cannot prepare this branch. Index exact recipes once, including the
-- real ancestor pairs on each side of four-grandparent recipes.
local unusual={}
local function signature(id,a,b)
    if not a then return id end
    return (id*1024+math.min(a,b))*1024+math.max(a,b)
end
function M.partnerRecipes(right,flags)
    local key=right*1024+flags
    if unusual[key] then return unusual[key] end
    local list={}
    for _,r in ipairs(data.recipes) do
        if flags&(1<<family(r[1]))~=0 then
            local function record(x,y,_,_,_,a,b,c,d)
                if ((1<<family(x))|(1<<family(y)))==right then
                    list[#list+1]={left=signature(x,a,b),right=signature(y,c,d),
                        inputs={data.species[x][1],data.species[y][1]},output=data.species[r[1]][1],
                        ancestors=a and {data.species[a][1],data.species[b][1],data.species[c][1],data.species[d][1]}}
                end
            end
            if r[5] or ((1<<family(candidates(r[3])[1]))|(1<<family(candidates(r[4])[1])))==right then
                each(r,record)
            end
        end
    end
    unusual[key]=list
    return list
end
function M.partnerKeys(m,map)
    local id=ids[peak.catalogKey(m.kind,map)]
    if not id or not m.parents then return id end
    local a,b=ids[peak.catalogKey(m.parents[1],map)],ids[peak.catalogKey(m.parents[2],map)]
    return id,a and b and signature(id,a,b)
end
-- Prepared partners can be direct recipe outputs. Their family need not
-- match either grandparent. Collapse equivalent recipes only after collecting
-- every legal unordered parent pair for that output family.
local partnerPool
local function partners()
    if partnerPool then return partnerPool end
    partnerPool={}
    local seen={}
    local sorted={}
    for id in pairs(data.species) do sorted[#sorted+1]=id end
    table.sort(sorted)
    for _,id in ipairs(sorted) do
        local f=family(id)
        for _,pair in ipairs(parents(id)) do
            if pair[1]~=pair[2] then
                local key=f*1024+mask(pair)
                if not seen[key] then
                    seen[key]=true
                    partnerPool[#partnerPool+1]={f=f,id=id,pair=pair}
                end
            end
        end
    end
    return partnerPool
end
local function solveDual(id,main,second,goal)
    local a,b={},{}
    for f=1,8 do
        a[f]=peak.included(main,f) and 1 or 0
        b[f]=peak.included(second,f) and 1 or 0
    end
    local best
    local function try(x,y,l,r,retain)
        if x~=id and math.max(cap[x],cap[y])+20<cap[id] then return end
        local f,h=family(x),family(y)
        local p=2*(a[f]+a[h])
        if p+6<goal then return end
        local i,j,k,n=l[1],l[2],r[1],r[2]
        local bonus=i~=j and i~=k and i~=n and j~=k and j~=n and k~=n and 2 or 0
        if p+a[i]+a[j]+a[k]+a[n]+bonus~=goal then return end
        local value=2*(b[f]+b[h])+b[i]+b[j]+b[k]+b[n]+bonus
        if best and value<best.secondary then return end
        if not best or value>best.secondary then
            best={score=goal,secondary=value,left=l,right=r,a=data.species[x][1],
                b=data.species[y][1],partner=retain and (h==k or h==n) and h or nil,routes={}}
        end
        if retain and bonus==2 then
            local left,right=mask(l),mask(r)
            if i==f or j==f then best.retainedFounder=true end
            local routes=best.routes[left] or {}
            best.routes[left]=routes
            routes[right]=(routes[right] or 0)|(1<<h)
        end
    end
    -- A retained species can be crossed with any family. A prepared mate
    -- may itself have been created by a recipe instead of simple retention.
    for _,l in ipairs(parents(id)) do
        if l[1]~=l[2] and 2*a[family(id)]+a[l[1]]+a[l[2]]+6>=goal then
            for _,mate in ipairs(partners()) do
                if a[mate.f]==1 then try(id,mate.id,l,mate.pair,true) end
            end
        end
    end
    -- Direct recipes can exceed the retained-body ceiling. Preserve the
    -- actual four-grandparent partition and the rank test from solve().
    local opposite=({4,6,5,1,3,2})[main]==second
    if not best or not opposite and best.secondary<18-goal then
        for _,r in ipairs(recipes[id] or {}) do
            if r[5] then each(r,try)
            else
                local x,y=candidates(r[3])[1],candidates(r[4])[1]
                if 2*(a[family(x)]+a[family(y)])+6>=goal then
                    for _,u in ipairs(pool(r[3])) do
                        for _,v in ipairs(pool(r[4])) do
                            if pairable(r,u[1],v[1]) then try(u[1],v[1],u[2],v[2]) end
                        end
                    end
                end
            end
        end
    end
    return best
end
function M.dual(b,map)
    if not (b.focus and b.secondary) then return end
    local id=ids[peak.catalogKey(b.species,map)]
    if not id then return end
    local key=id*100+b.focus*10+b.secondary
    if not dualCache[key] then dualCache[key]=solveDual(id,b.focus,b.secondary,M.score(b,map)) end
    return dualCache[key]
end
return M
