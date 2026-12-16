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
                    fn(x,y,{family(a),family(b)},{family(c),family(d)})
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
    local key=id*10+b.focus
    if not cache[key] then cache[key]=solve(id,b.focus) end
    return cache[key]
end
function M.score(b,map)
    local t=M.target(b,map)
    return t and t.score
end
return M
