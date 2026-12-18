-- Necessary conditions for a fixed training profile. The final newborn is
-- immediately adjusted to its target size and nature and trained to Lv.100.
-- Zero means inconclusive. A positive floor rules out cheaper outcomes in
-- this model but does not identify a route or authorize a particular cost.
local peak=require("build_peak")
local limits=require("build_limits")
local ranks=require("synthesis_priorities")
local birth=require("build_birth")
local forecast=require("build_growth").forecast
local catalog=require("species_recipes")
local M={}
local ids,recipes,members,examples,all={},{},{},{},{}
for id,s in pairs(catalog.species) do
    ids[s[1]]=id
    all[#all+1]=id
    examples[peak.family(nil,s[1])]=s[1]
    local list=members[s[2]] or {}
    list[#list+1]=id
    members[s[2]]=list
end
table.sort(all)
for _,list in pairs(members) do table.sort(list) end
for _,r in ipairs(catalog.recipes) do
    local list=recipes[r[1]] or {}
    list[#list+1]=r
    recipes[r[1]]=list
end

-- Parent personalities contribute additive offsets after all multipliers.
-- Price the distinct sums once, keeping all six coordinates together.
local offsets,minimum,maximum,positive={},{},{},0
local function prepare()
    local choices,seen={},{}
    for _,nature in ipairs(birth.natures) do
        local v,extra={},0
        for i=1,6 do
            v[i]=peak.limit(examples[1],i,"S",0,0,nature)-peak.limit(examples[1],i,"S",0,0,"普通")
            minimum[i]=math.min(minimum[i] or 0,v[i])
            maximum[i]=math.max(maximum[i] or 0,v[i])
            extra=extra+math.max(0,v[i])
        end
        positive=math.max(positive,2*extra)
        choices[#choices+1]=v
        for _,w in ipairs(choices) do
            local sum={}
            for i=1,6 do sum[i]=v[i]+w[i] end
            local key=table.concat(sum,",")
            if not seen[key] then seen[key]=true; offsets[#offsets+1]=sum end
        end
    end
end

-- Ignore all conflicts among grandparent families and species recipes.
-- The weakest eligible score in each coordinate is favorable to the child
-- both for the required starting value and for the enhancement bonus.
local grandparents={}
local function pedigrees()
    if #grandparents>0 then return grandparents end
    local seen={}
    for a=0,8 do for b=a,8 do for c=b,8 do for d=c,8 do
        local g={examples[a],examples[b],examples[c],examples[d]}
        local scores={}
        for i=1,6 do scores[i]=peak.score(i,{},g) end
        local key=table.concat(scores,",")
        if not seen[key] then seen[key]=true; grandparents[#grandparents+1]=scores end
    end end end end
    return grandparents
end

-- Every parent gets maximum enhancement and ten pedigree points in *all*
-- stats. Give its bonus term the best possible cap even if that requires
-- another size or personality than the one used to attain the raw values.
local parents={}
local function parent(id)
    if parents[id] then return parents[id] end
    local kind=catalog.species[id][1]
    local rank=limits.rank(kind)
    local p={{},{},id=id,family=peak.family(nil,kind),plus=ranks.cap(rank),grade=math.min(6,rank),top={}}
    for i=1,6 do
        for j,size in ipairs({"S","L"}) do
            local value=peak.limit(kind,i,size,p.plus,10,"普通")
            if not value or value+minimum[i]<20 then return end
            p[j][i]=value
        end
        p.top[i]=math.max(p[1][i],p[2][i])+maximum[i]
    end
    parents[id]=p
    return p
end

-- Keep both requested lines on the same legal set of grandparents. A
-- parent may have retained its species or come from a recipe. Do not
-- restrict its earlier enhancements, training or intervening crosses.
-- A wild parent supplies no grandparents. Even two contributing parents
-- plus the two ancestors on the other side cannot exceed six that way.
local families={}
for id,s in pairs(catalog.species) do families[id]=peak.family(nil,s[1]) end
local children=require("build_seed_ancestors")
local function ancestry(p,pulse)
    if p.ancestry then return p.ancestry end
    local choices={}
    local function add(f,g)
        choices[#choices+1]={f,g}
    end
    for f=1,8 do add(p.family,f) end
    for _,r in ipairs(recipes[p.id] or {}) do
        if r[5] then
            local function partition(a,b,c,d)
                for _,x in ipairs(children(a,b,pulse)) do
                    for _,y in ipairs(children(c,d,pulse)) do add(families[x],families[y]) end
                end
            end
            local a,b,c,d=r[3],r[4],r[5],r[6]
            partition(a,b,c,d)
            partition(a,c,b,d)
            partition(a,d,b,c)
        else
            local function family(key) return families[key] or families[members[key][1]] end
            add(family(r[3]),family(r[4]))
        end
    end
    p.ancestry=choices
    return choices
end

local function lineage(stat)
    local t={}
    for i=1,8 do t[i]=peak.included(stat,i) and 1 or 0 end
    return t
end
local function compatible(a,d,x,y,primary,secondary,pulse)
    local need=primary-2*(x[a.family]+x[d.family])
    local other=secondary-2*(y[a.family]+y[d.family])
    local right=ancestry(d,pulse)
    for _,l in ipairs(ancestry(a,pulse)) do
        local f,g=l[1],l[2]
        if x[f]+x[g]+4>=need and y[f]+y[g]+4>=other then
            for _,r in ipairs(right) do
                local h,k=r[1],r[2]
                local bonus=f~=g and f~=h and f~=k and g~=h and g~=k and h~=k and 2 or 0
                if x[f]+x[g]+x[h]+x[k]+bonus>=need and y[f]+y[g]+y[h]+y[k]+bonus>=other then return true end
            end
        end
    end
    return false
end

local function requirements(b,rank,cap,primary,secondary,f,g)
    local start,least={},{}
    for i=1,6 do
        start[i]=(peak.included(i,f) and 2 or 0)+(peak.included(i,g) and 2 or 0)
    end
    if start[b.focus]+6<primary or b.secondary and start[b.secondary]+6<secondary then return false end
    for _,ancestors in ipairs(pedigrees()) do
        if start[b.focus]+ancestors[b.focus]>=primary
            and (not b.secondary or start[b.secondary]+ancestors[b.secondary]>=secondary) then
            for i=1,6 do least[i]=math.min(least[i] or 11,start[i]+ancestors[i]) end
        end
    end
    if not least[1] then return false end
    local req={divisor={}}
    local size=birth.size(b.species)
    for i=1,6 do
        local target=peak.limit(b.species,i,b.size,cap,least[i],peak.targetNature(b.focus))
        local base=peak.limit(b.species,i,size,cap,least[i],"普通")
        if not target or not base or base+minimum[i]<=0 then return end
        req[i]=target-forecast(0,target,i,rank,1)
        req.divisor[i]=2*(base+minimum[i])
    end
    return req
end

-- One ordinary item replaces three newborn points, or twelve points of
-- parental sum. Preserve the minimum inherited value of ten in each stat.
local function compare(req,cap,a,b,best,budget)
    local needs,deficit={},{}
    for i=1,6 do
        local bonus=(cap*(a.top[i]+b.top[i]))//req.divisor[i]
        local raw=req[i]-bonus
        needs[i]=raw>10 and 4*raw or 0
    end
    for x=1,2 do for y=1,2 do
        local sum=0
        for i=1,6 do
            deficit[i]=needs[i]-a[x][i]-b[y][i]
            sum=sum+math.max(0,deficit[i])
        end
        -- First try a cheaper relaxation. A nature can only grant so many
        -- positive points even when its penalties are ignored.
        if sum-positive<12*best then
            for _,shift in ipairs(offsets) do
                budget.left=budget.left-1
                if budget.left<0 then return 0 end
                local cost=0
                for i=1,6 do
                    local gap=deficit[i]-shift[i]
                    if gap>0 then cost=cost+(gap+11)//12 end
                    if cost>=best then break end
                end
                if cost<best then best=cost end
                if best==0 then return 0 end
            end
        end
    end end
    return best
end

-- The two direct parents may each have any grandparent quartet, including
-- unknown slots. Require one quartet to supply all its stats. The other
-- parent still gets its best bonus in every dimension at once.
local function pedigreeFits(p,pair,size,other,offset,needed,tick)
    local minimumScore={}
    local kind=catalog.species[p.id][1]
    for i=1,6 do
        local fixed=(peak.included(i,pair[1]) and 2 or 0)+(peak.included(i,pair[2]) and 2 or 0)
        local required=needed[i]-other[i]-offset[i]
        local score=0
        while score<=6 and peak.limit(kind,i,size,p.plus,fixed+score,"普通")<required do score=score+1 end
        if score>6 then return false end
        minimumScore[i]=score
    end
    for _,gp in ipairs(pedigrees()) do
        if not tick() then return true end
        local ok=true
        for i=1,6 do
            if gp[i]<minimumScore[i] then ok=false;break end
        end
        if ok then return true end
    end
    return false
end

-- Required parental sums for this birth nature. All terms are monotone.
local function inherited(b,cap,need,scores,native,nature)
    local targets={}
    for i=1,6 do
        local div=2*peak.limit(b.species,i,native,cap,scores[i],nature)
        local lo,hi=0,4*need[i]
        while lo<hi do
            local n=(lo+hi)//2
            if math.max(10,n//4)+cap*n//div>=need[i] then hi=n else lo=n+1 end
        end
        targets[i]=lo
    end
    return targets
end

local function possible(b,rank,cap,primary,secondary,a,d,budget)
    local function tick()
        budget.tests=budget.tests+1
        if budget.tests%96==0 then budget.pulse() end
        return budget.tests<=128000
    end
    local function profile(p,l)
        local kind=catalog.species[p.id][1]
        local out={{},{}}
        for i=1,6 do
            local points=6+(peak.included(i,l[1]) and 2 or 0)+(peak.included(i,l[2]) and 2 or 0)
            out[1][i]=peak.limit(kind,i,"S",p.plus,points,"普通")
            out[2][i]=peak.limit(kind,i,"L",p.plus,points,"普通")
        end
        return out
    end
    local function fits(scores,l,r)
        local left,right=profile(a,l),profile(d,r)
        local need,divisor={},{}
        local native=birth.size(b.species)
        for i=1,6 do
            local target=peak.limit(b.species,i,b.size,cap,scores[i],peak.targetNature(b.focus))
            need[i]=target-forecast(0,target,i,rank,1)
            divisor[i]=peak.limit(b.species,i,native,cap,scores[i],"普通")
        end
        for _,x in ipairs(left) do for _,y in ipairs(right) do
            for _,offset in ipairs(offsets) do
                if not tick() then return true end
                local ok=true
                for i=1,6 do
                    local sum=x[i]+y[i]+offset[i]
                    if math.max(10,sum//4)+cap*sum//(2*(divisor[i]+minimum[i]))<need[i] then
                        ok=false; break
                    end
                end
                if ok then
                    for _,nature in ipairs(birth.natures) do
                        local valid=true
                        for i=1,6 do
                            local sum=x[i]+y[i]+offset[i]
                            local div=peak.limit(b.species,i,native,cap,scores[i],nature)
                            if math.max(10,sum//4)+cap*sum//(2*div)<need[i] then valid=false;break end
                        end
                        if valid then
                            local targets=inherited(b,cap,need,scores,native,nature)
                            if pedigreeFits(d,r,y==right[1] and "S" or "L",x,offset,targets,tick)
                                and pedigreeFits(a,l,x==left[1] and "S" or "L",y,offset,targets,tick) then return true end
                        end
                    end
                end
            end
        end end
    end
    local parents={catalog.species[a.id][1],catalog.species[d.id][1]}
    for _,l in ipairs(ancestry(a)) do for _,r in ipairs(ancestry(d)) do
        if not tick() then return true end
        local gp={examples[l[1]],examples[l[2]],examples[r[1]],examples[r[2]]}
        if peak.score(b.focus,parents,gp)>=primary and
            (not b.secondary or peak.score(b.secondary,parents,gp)>=secondary) then
            local scores={}
            for i=1,6 do scores[i]=peak.score(i,parents,gp) end
            if fits(scores,l,r) then return true end
        end
    end end
end

local function calculate(b,rank,cap,primary,secondary,pulse)
    if #offsets==0 then prepare() end
    local id=ids[b.species]
    local memo,best,budget={},math.huge,{left=24000,tests=0,pulse=pulse}
    local main,second
    if (b.secondary or pulse) and primary>6 then
        main,second=lineage(b.focus),lineage(b.secondary or b.focus)
        secondary=secondary or primary
    end
    local function include(a,d)
        if pulse then pulse() end
        if not a or not d then return false end
        if math.max(a.plus,d.plus)+20<cap then return true end
        local key=math.min(a.family,d.family)*10+math.max(a.family,d.family)
        local req=memo[key]
        if req==nil then
            req=requirements(b,rank,cap,primary,secondary,a.family,d.family)
            if req==nil then return false end
            memo[key]=req
        end
        if req then
            if main and not compatible(a,d,main,second,primary,secondary,pulse) then return true end
            best=compare(req,cap,a,d,best,budget)
            if best==0 then
                if not pulse or budget.left<0 or not main or possible(b,rank,cap,primary,secondary,a,d,budget) then return false end
                best=1
            end
        end
        return true
    end
    local retained=parent(id)
    for _,mate in ipairs(all) do
        if not include(retained,parent(mate)) then return 0 end
    end
    local function consider(lefts,rights,grade)
        for _,left in ipairs(lefts) do
            local a=parent(left)
            for _,right in ipairs(rights) do
                local d=parent(right)
                if not a or not d then return false end
                if not grade or a.grade==grade or d.grade==grade or a.grade<grade and d.grade<grade then
                    if not include(a,d) then return false end
                end
            end
        end
        return true
    end
    for _,r in ipairs(recipes[id] or {}) do
        if r[5] then
            local a,d,x,y=r[3],r[4],r[5],r[6]
            if not consider(children(a,d),children(x,y)) or not consider(children(a,x),children(d,y))
                or not consider(children(a,y),children(d,x)) then return 0 end
        else
            local grade=r[2] and ("GFEDCB"):find(r[2],1,true)
            if not consider(members[r[3]] or {r[3]},members[r[4]] or {r[4]},grade) then return 0 end
        end
    end
    return best==math.huge and 0 or best
end

-- A deliberate scan may spend additional, interruptible work checking
-- joint ancestry. Never publish an incomplete bound or repeat its search
-- during later comparisons of the same custom goal.
local cache,checked={},{}
function M.model(kind,size,focus,secondary,pulse)
    if not ids[kind] or (size~="S" and size~="L") or not peak.targetNature(focus)
        or secondary and (secondary==focus or not peak.targetNature(secondary)) then return 0 end
    local key=table.concat({kind,size,focus,secondary or 0},"/")
    if cache[key]~=nil and (not pulse or checked[key] or cache[key]>0) then return cache[key] end
    local b={species=kind,size=size,focus=focus,secondary=secondary}
    local rank=limits.rank(kind)
    local main=limits.score(b)
    local second=secondary and require("build_dual").target(b)
    local result=0
    if main and (not secondary or second) then result=calculate(b,rank,ranks.cap(rank),main,second,pulse) end
    if pulse then checked[key]=true end
    cache[key]=result
    return result
end
function M.minimum(p,slot)
    local b=p and p.builds and p.builds[slot]
    local cap=p and p.buildCaps and p.buildCaps[slot]
    if not (b and cap and p.buildMaxPlus and b.focus and b.species and not b.bridgeKind) then return 0 end
    local kind=peak.catalogKey(b.species,p.buildFamilies)
    if not ids[kind] or cap.rank~=limits.rank(kind) or cap.cap~=ranks.cap(cap.rank)
        or cap.key and peak.catalogKey(cap.key,p.buildFamilies)~=kind then return 0 end
    return M.model(kind,b.size,b.focus,b.secondary)
end
return M
