-- Offline audit of zero-seed templates. Run with Lua 5.4 from the Scripts
-- directory or via tests/test_seed_bounds.py. No roster or in-game work.
-- A result needs a necessary-condition proof for EVERY possible last pair.
-- Species with alternate recipes, missing data or inconclusive bounds are
-- deliberately left open. A surviving profile does not prove attainability.
local catalog=require("species_recipes")
local peak=require("build_peak")
local limits=require("build_limits")
local cap=require("synthesis_priorities").cap
local natures={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
local families,members,retained={},{},{}
for i,row in pairs(catalog.species) do
    local key=row[1]
    local f=assert(peak.family(nil,key))
    families[f]=key
    members[f]=members[f] or {}
    table.insert(members[f],key)
    retained[key]=true
end
for _,r in pairs(catalog.recipes) do retained[catalog.species[r[1]][1]]=nil end

-- Every non-negative combination of stats obeys the same growth bound.
-- Single stats eliminate most pairs. Extra separating directions found by
-- enumerating small integer weights catch mutually exclusive preferences.
-- An omitted direction can only make the audit inconclusive.
local weights={{0,2,1,1,1,1},{0,4,0,0,4,3},{0,5,3,3,2,2},{0,2,1,0,2,1}}
local function dot(w,v)
    local s=0
    for i=1,6 do s=s+w[i]*v[i] end
    return s
end
local function profiles(key,scores)
    local out={}
    local plus=cap(limits.rank(key))
    for _,size in ipairs({"S","L"}) do
        for _,nature in ipairs(natures) do
            local v={}
            for i=1,6 do
                v[i]=assert(peak.limit(key,i,size,plus,scores[i],nature))
                if v[i]<=0 then return end
            end
            out[#out+1]=v
        end
    end
    return out
end
local function parents(x,y)
    -- Grant the best four grandparents and diversity simultaneously
    -- for every stat, regardless of whether those lineages coexist.
    local scores={}
    for i=1,6 do
        scores[i]=6+(peak.included(i,x) and 2 or 0)+(peak.included(i,y) and 2 or 0)
    end
    return scores
end
local function testRoute(b,scores,h,x,y,z,stats)
    local key=b.species
    local rank=limits.rank(key)
    local plus,rate=cap(rank),50+3*(rank-1)
    local destiny,smallest,best,weighted={},{},{},{}
    local children=profiles(key,scores)
    if not children then return end
    for i=1,6 do
        destiny[i]=peak.limit(key,i,b.size,plus,scores[i],peak.targetNature(b.focus))
    end
    for _,v in ipairs(children) do
        local gain={}
        for i=1,6 do
            -- Use a common denominator of 500 with no lost fractional
            -- growth. Each switch may choose any profile at no cost.
            smallest[i]=math.min(smallest[i] or math.huge,v[i])
            gain[i]=v[i]*rate*(i==1 and 4 or 5)
            best[i]=math.max(best[i] or 0,gain[i])
        end
        for j,w in ipairs(weights) do
            weighted[j]=math.max(weighted[j] or 0,dot(w,gain))
        end
    end
    local own=profiles(key,parents(peak.family(nil,key),x))
    if not own then return end
    local need={}
    local function possible(a,d)
        for i=1,6 do
            -- Both parents are capped. Round the entire inheritance up
            -- and grant the smallest denominator for each independent stat.
            local s,c=a[i]+d[i],smallest[i]
            local born=(math.max(40,s)*c+2*plus*s+4*c-1)//(4*c)
            need[i]=(destiny[i]-born)*500
            if need[i]>best[i] then return false end
        end
        for j,w in ipairs(weights) do
            if dot(w,need)>weighted[j] then return false end
        end
        return true
    end
    local other=parents(y,z)
    for _,mate in ipairs(members[h]) do
        local choices=profiles(mate,other)
        if not choices then return end
        for _,d in ipairs(choices) do
            for _,a in ipairs(own) do
                stats.pairs=stats.pairs+1
                if possible(a,d) then return end
            end
        end
    end
    return true
end

local function audit(b)
    if not (retained[b.species] and b.focus and b.secondary) then return end
    local main,second=limits.score(b),require("build_dual").target(b)
    if not (main and second) then return end
    local rank=limits.rank(b.species)
    local stats={routes=0,pairs=0,rank=rank,cap=cap(rank),primary=main,secondary=second}
    local key=b.species
    -- A retained parent must itself be retained or caught. Allow empty
    -- ancestors and any pair of families on the other side.
    for h=1,8 do for x=0,8 do for y=0,8 do for z=y,8 do
        local p,g={key,families[h]},{key,families[x],families[y],families[z]}
        if x==0 then g[1]=nil end
        if peak.score(b.focus,p,g)>=main and peak.score(b.secondary,p,g)>=second then
            if x==0 or y==0 then return end
            local scores={}
            for i=1,6 do scores[i]=peak.score(i,p,g) end
            stats.routes=stats.routes+1
            if not testRoute(b,scores,h,x,y,z,stats) then return end
        end
    end end end end
    if stats.routes>0 then return stats end
end
local function catalogAudit()
    local seen,result={},{}
    for _,team in ipairs(require("team_catalog")) do
        for _,b in ipairs(team.members) do
            local k=table.concat({b.species,b.size,b.focus,b.secondary},"/")
            if not seen[k] then
                seen[k]=true
                result[k]=audit(b)
            end
        end
    end
    return result
end
local function generate()
    local rows={}
    for key,r in pairs(catalogAudit()) do
        rows[#rows+1]=('    ["%s"]={rank=%d,cap=%d,primary=%d,secondary=%d,routes=%d,pairs=%d},')
            :format(key,r.rank,r.cap,r.primary,r.secondary,r.routes,r.pairs)
    end
    table.sort(rows)
    return "-- Generated by tools/seed_bounds.lua. Only conclusive zero-seed model bounds.\nreturn {\n"..
        table.concat(rows,"\n").."\n}\n"
end
return {audit=audit,all=catalogAudit,generate=generate}
