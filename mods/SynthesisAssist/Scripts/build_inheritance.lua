-- Compare otherwise valid births, never decide whether a build matches.
-- https://game-cap.com/dqm4/plus-value.html reports Lv.1 slightly above
-- (parent A + parent B) / 4, with a variable bonus. Use the conservative
-- baseline only. Replace the estimate with the living child's V row on F6.
local peak=require("build_peak")
local forecast=require("build_growth").forecast
local enhancement=require("synthesis_priorities").enhancement
local M={}

-- A single donor may be considered thousands of times. Keep only its last
-- snapshot. The six returned values are read-only, like the roster itself.
local bases=setmetatable({},{__mode="k"})
local function base(m,map)
    if not (m and m.baseStats and m.kind and m.personality and m.size
        and m.parents and m.grandparents and math.type(m.plus)=="integer"
        and m.plus>=0 and m.plus<=100) then return end
    local r,p,g,v=bases[m],m.parents,m.grandparents,m.baseStats
    if r and r.map==map and r.kind==m.kind and r.size==m.size and r.plus==m.plus
        and r.personality==m.personality and r[1]==p[1] and r[2]==p[2]
        and r[3]==g[1] and r[4]==g[2] and r[5]==g[3] and r[6]==g[4] then
        local same=true
        for i=1,6 do if r.raw[i]~=v[i] then same=false; break end end
        if same then return r.values,r.line end
    end
    -- The V row contains no equipment or talent bonus but can exceed the
    -- current cap. Inherit only the usable value, just as build_growth does.
    local key=peak.catalogKey(m.kind,map)
    local values={}
    for i=1,6 do
        if math.type(v[i])~="integer" or v[i]<1 or v[i]>9999 then return end
        local score=peak.score(i,p,g,map)
        local cap=peak.limit(key,i,m.size,m.plus,score,m.personality)
        if not cap or cap<1 then return end
        values[i]=math.min(v[i],cap)
    end
    -- Three base-nine digits: this parent's family and both of its
    -- parents' families. Zero is a confirmed empty ancestor position.
    local f=peak.family(map,m.kind)
    local line=f and (f*81+(peak.family(map,p[1]) or 0)*9+(peak.family(map,p[2]) or 0))
    bases[m]={p[1],p[2],g[1],g[2],g[3],g[4],map=map,kind=m.kind,size=m.size,line=line,
        plus=m.plus,personality=m.personality,raw={table.unpack(v,1,6)},values=values}
    return values,line
end

function M.base(m,map)
    local values=base(m,map)
    return values
end

local function grade(b,p,slot)
    if not (p and p.buildCaps and p.builds) then return end
    if slot and p.builds[slot] and p.builds[slot].species==b.species then
        return p.buildCaps[slot] and p.buildCaps[slot].rank
    end
    for i,spec in pairs(p.builds) do
        if spec.species==b.species and p.buildCaps[i] then return p.buildCaps[i].rank end
    end
end

local function valid(m)
    return m and m.baseStats and math.type(m.level)=="integer" and m.level>=1 and m.level<=100
end

-- Capped direct-mapped cache. Only the six family slots and the child's
-- own parameters affect the thresholds. Never cache seed costs: trained
-- stats and the identity of available individuals change between scans.
local thresholds={}
local function requirements(b,a,m,map,rank,plus,nature,x,y)
    if x>y then x,y=y,x end
    local stamp=(x*729+y)*101+plus
    local index=stamp%251
    local key=peak.catalogKey(b.species,map)
    local t=thresholds[index]
    if t and t.stamp==stamp and t.key==key and t.size==b.size
        and t.rank==rank and t.nature==nature then return t end
    local parents={a.kind,m.kind}
    local grand={a.parents[1],a.parents[2],m.parents[1],m.parents[2]}
    t={stamp=stamp,key=key,size=b.size,rank=rank,nature=nature}
    for i=1,6 do
        local score=peak.score(i,parents,grand,map)
        local cap=peak.limit(key,i,b.size,plus,score,nature)
        if not cap or cap<1 then return end
        t[i]={score=score,cap=cap,minimum=cap-forecast(0,cap,i,rank,1)}
    end
    thresholds[index]=t
    return t
end

-- For a selected species, use the actual child bonus and the two NEW
-- generations, not either parent's own score or the theoretical goal. The
-- target size and personality book are assumed to be applied before training.
local function estimate(b,a,m,p,slot,detail)
    if not (b and b.species and (b.size=="S" or b.size=="L") and valid(a) and valid(m))
        or a==m or a.id and a.id==m.id then return end
    local nature,rank=peak.targetNature(b.focus),grade(b,p,slot)
    if not (nature and rank) then return end
    local map=p.buildFamilies
    local left,x=base(a,map)
    if not x then return end
    local right,y=base(m,map)
    if not y then return end
    local _,_,plus=enhancement(a,m,rank)
    if not plus then return end
    local t=requirements(b,a,m,map,rank,plus,nature,x,y)
    if not t then return end
    local total,capped,count,largest=0,0,0,0
    local rows=detail and {}
    for i=1,6 do
        local r=t[i]
        local now=math.min(r.cap,math.max(1,(left[i]+right[i])//4))
        local gap=math.max(0,r.minimum-now)
        local seeds=(gap+2)//3
        total=total+seeds
        if seeds>0 then count=count+1; largest=math.max(largest,seeds) end
        if rows then
            if gap==0 then capped=capped+1 end
            rows[i]={score=r.score,cap=r.cap,now=now,predicted=r.cap-gap,gap=gap,seeds=seeds}
        end
    end
    if not rows then return total,count,largest end
    return {seedTotal=total,capped=capped,full=capped==6,plus=plus,nature=nature,
        size=b.size,focus=b.focus,score=rows[b.focus].score,rows=rows}
end

function M.cost(b,a,m,p,slot) return estimate(b,a,m,p,slot,false) end
function M.project(b,a,m,p,slot) return estimate(b,a,m,p,slot,true) end
return M
