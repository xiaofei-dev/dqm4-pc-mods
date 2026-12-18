-- Compare otherwise valid births, never decide whether a build matches.
-- https://hyperwiki.jp/dqm4/status/ describes a quarter of the parents'
-- current stats plus an enhancement term scaled by the three stat caps.
-- Replace the estimate with the living child's V row on F6.
local stages=require("build_seed_mode").stages
local peak=require("build_peak")
local growth=require("build_growth")
local birth=require("build_birth")
local forecast=growth.forecast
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
        if same then return r.values,r.line,r.caps end
    end
    -- The V row contains no equipment or talent bonus but can exceed the
    -- current cap. Inherit only the usable value, just as build_growth does.
    local key=peak.catalogKey(m.kind,map)
    local values,caps={},{}
    for i=1,6 do
        if math.type(v[i])~="integer" or v[i]<1 or v[i]>9999 then return end
        local score=peak.score(i,p,g,map)
        local cap=peak.limit(key,i,m.size,m.plus,score,m.personality)
        if not cap or cap<1 then return end
        values[i]=math.min(v[i],cap)
        caps[i]=cap
    end
    -- Three base-nine digits: this parent's family and both of its
    -- parents' families. Zero is a confirmed empty ancestor position.
    local f=peak.family(map,m.kind)
    local line=f and (f*81+(peak.family(map,p[1]) or 0)*9+(peak.family(map,p[2]) or 0))
    bases[m]={p[1],p[2],g[1],g[2],g[3],g[4],map=map,kind=m.kind,size=m.size,line=line,
        plus=m.plus,personality=m.personality,raw={table.unpack(v,1,6)},values=values,caps=caps}
    return values,line,caps
end

function M.base(m,map)
    local values=base(m,map)
    return values
end

function M.caps(m,map)
    local _,_,caps=base(m,map)
    return caps
end

-- Neither finishing items nor a parent's traits prove the child's traits
-- at birth. Maximize the denominator independently for each stat across
-- both sizes and the strongest nature for that stat.
local function divisor(key,i,plus,score)
    local nature=peak.targetNature(i)
    local small=peak.limit(key,i,"S",plus,score,nature)
    local large=peak.limit(key,i,"L",plus,score,nature)
    if small and large then return 2*math.max(small,large) end
end
local function scaled(plus,left,right,d)
    if not d or d<=0 then return 0 end
    return (plus*(left+right))//d
end
function M.bonus(key,i,plus,score,leftCap,rightCap)
    if math.type(plus)~="integer" or plus<=0 or plus>100
        or math.type(score)~="integer" or score<0 or score>10
        or math.type(i)~="integer" or i<1 or i>6
        or math.type(leftCap)~="integer" or leftCap<1 or leftCap>9999
        or math.type(rightCap)~="integer" or rightCap<1 or rightCap>9999 then return 0 end
    return scaled(plus,leftCap,rightCap,divisor(key,i,plus,score))
end
function M.born(left,right,bonus)
    return math.max(10,(left+right)//4)+(bonus or 0)
end

local function grade(b,p,slot)
    if not (p and p.buildCaps and p.builds) then return end
    if slot and p.builds[slot] and p.builds[slot].species==b.species then
        return p.buildCaps[slot] and p.buildCaps[slot].rank,slot
    end
    for i,spec in pairs(p.builds) do
        if spec.species==b.species and p.buildCaps[i] then return p.buildCaps[i].rank,i end
    end
end

local function valid(m)
    return m and m.baseStats and math.type(m.level)=="integer" and m.level>=1 and m.level<=100
end

-- Capped direct-mapped cache. Only the six family slots and the child's
-- own parameters affect the thresholds. Never cache seed costs: trained
-- stats and the identity of available individuals change between scans.
local thresholds={}
local function requirements(b,a,m,map,rank,plus,nature,x,y,book,size,native)
    if x>y or x==y and (a.personality>m.personality or a.personality==m.personality and a.size>m.size) then
        x,y,a,m=y,x,m,a
    end
    local n1,n2=book and nature or a.personality,book and nature or m.personality
    local s1,s2=size and b.size or a.size,size and b.size or m.size
    if native then
        -- The set of possible births is independent of the current
        -- parents' appearance. Only the available adjustments matter.
        n1,n2,s1,s2=book==true,nil,size==true,nil
    end
    local stamp=(x*729+y)*101+plus
    local index=stamp%251
    local key=peak.catalogKey(b.species,map)
    local t=thresholds[index]
    if t and t.stamp==stamp and t.key==key and t.size==b.size and t.native==native
        and t.rank==rank and t.nature==nature and t.n1==n1 and t.n2==n2
        and t.s1==s1 and t.s2==s2 then return t end
    local parents={a.kind,m.kind}
    local grand={a.parents[1],a.parents[2],m.parents[1],m.parents[2]}
    t={stamp=stamp,key=key,size=b.size,rank=rank,nature=nature,n1=n1,n2=n2,s1=s1,s2=s2,native=native}
    if native then
        -- Evaluate each roll as a whole. Books and size seeds change
        -- subsequent growth, never the bonus paid at birth.
        t.distinct={}
        for j,roll in ipairs(birth.natures) do t[j]={birthNature=roll} end
        for i=1,6 do
            local distinct={}
            t.distinct[i]=distinct
            local score=peak.score(i,parents,grand,map)
            local cap=peak.limit(key,i,b.size,plus,score,nature)
            if not cap or cap<1 then return end
            local byCap={}
            for j,roll in ipairs(birth.natures) do
                local initial=peak.limit(key,i,native,plus,score,roll)
                if not initial or initial<1 then return end
                -- Identical offsets on a stat also imply identical
                -- thresholds for that stat after both adjustments.
                if not byCap[initial] then
                    local training=peak.limit(key,i,size and b.size or native,plus,score,book and nature or roll)
                    if not training or training<1 then return end
                    byCap[initial]={score=score,cap=cap,minimum=cap-forecast(0,training,i,rank,1),
                        divisor=2*initial,floor=math.max(0,cap-training)}
                    distinct[#distinct+1]=byCap[initial]
                end
                t[j][i]=byCap[initial]
            end
        end
        thresholds[index]=t
        return t
    end
    -- A native offer cannot prove the newborn's traits. If a change is
    -- unavailable, compare the target with each observed parent profile.
    -- Keep the six stats of one profile together throughout the comparison.
    local function add(trainingSize,trainingNature)
        local rows={}
        for i=1,6 do
            local target=t[1] and t[1][i]
            local score=target and target.score or peak.score(i,parents,grand,map)
            local training=peak.limit(key,i,trainingSize,plus,score,trainingNature)
            if not training or training<1 then return end
            local cap=target and target.cap or training
            rows[i]={score=score,cap=cap,minimum=cap-forecast(0,training,i,rank,1),
                divisor=target and target.divisor or divisor(key,i,plus,score),
                floor=math.max(0,cap-training)}
        end
        t[#t+1]=rows
        return true
    end
    if not add(b.size,nature) then return end
    if (n1~=nature or s1~=b.size) and not add(s1,n1) then return end
    if (n2~=nature or s2~=b.size) and (n2~=n1 or s2~=s1) and not add(s2,n2) then return end
    thresholds[index]=t
    return t
end

-- Tie-break only after seed cost and eligibility. Count excess in parent
-- points so even the remainder of a division by four is accounted for.
-- Each stat has its own threshold. A surplus never pays for a deficit.
-- Use the largest useful threshold across possible unadjusted profiles.
function M.fit(profiles,left,right,bonuses,lc,rc,plus)
    local missing,extra=0,0
    for i=1,6 do
        local need,gap=0,0
        local combined=left[i]+right[i]
        local initial=M.born(left[i],right[i])
        -- Only the stat-wise tie-break can merge equal caps. Eligibility
        -- and seed ranges always use each complete six-stat profile.
        local distinct=profiles.distinct and profiles.distinct[i]
        for j=1,distinct and #distinct or #profiles do
            local row=distinct and distinct[j] or profiles[j][i]
            local bonus=distinct and scaled(plus,lc[i],rc[i],row.divisor) or bonuses and bonuses[i] or row.bonus or 0
            need=math.max(need,row.minimum-row.floor-bonus)
            gap=math.max(gap,row.floor,row.minimum-initial-bonus)
        end
        missing=missing+gap
        extra=extra+math.max(0,combined-(need>10 and 4*need or 0))
    end
    -- A point closer to the goal wins over saving any possible surplus
    -- (two parents, six verified stats of at most 9999 each).
    return missing*120000+extra
end

-- For a selected species, use the actual child bonus and the two NEW
-- generations, not either parent's own score or the theoretical goal. The
-- target size and personality are conditional on timely adjustment.
local function estimate(b,a,m,p,slot,detail,unadjusted)
    if not (b and b.species and (b.size=="S" or b.size=="L") and valid(a) and valid(m))
        or a==m or a.id and a.id==m.id then return end
    local nature=peak.targetNature(b.focus)
    local rank,index=grade(b,p,slot)
    if not (nature and rank) then return end
    local map=p.buildFamilies
    local left,x,lc=base(a,map)
    if not x then return end
    local right,y,rc=base(m,map)
    if not y then return end
    local _,_,plus=enhancement(a,m,rank)
    if not plus then return end
    local book,size=true,true
    if unadjusted=="material" and stages(p,b) and not b.rework and p.materialItems then
        -- A goal-sized final and its intermediate may have different item
        -- needs. Only surplus above other builds' claims is available here.
        -- Keep the conservative birth profiles for an unproved size change.
        local items=require("rework_inventory")
        -- Probe the opposite birth size: a plan which merely preserves
        -- the newborn's size is no proof that the target will be reached.
        local profile={kind=b.species,size=b.size=="S" and "L" or "S",parents={a.kind,m.kind},plus=plus,
            grandparents={a.parents[1],a.parents[2],m.parents[1],m.parents[2]}}
        local availableSize,availableNature=items.canMaterial(p,b,profile)
        book,size=availableNature==nature,availableSize==b.size
    elseif unadjusted then book,size=false,false
    elseif b.rework or b.fresh then book,size=growth.availability(p,index)
    elseif stages(p,b) and p.reworkItems[index] and p.reworkItems[index].observed then
        -- An ordinary slot owns no reserved items. Price only the surplus
        -- above other goals, without borrowing their final book or size seed.
        local availableSize,availableNature=require("rework_inventory").canMaterial(p,b,{},index)
        book,size=growth.availability(p,index)
        book,size=book or availableNature==nature,size or availableSize==b.size
    end
    local native
    if p.buildSeedMode=="best" then
        native=birth.size(peak.catalogKey(b.species,map))
        book=book and p.buildAutoNature~=false
        size=native==b.size or size and p.buildAutoSize~=false
    end
    local t=requirements(b,a,m,map,rank,plus,nature,x,y,book,size,native)
    if not t then return end
    -- Only the child denominator is shared across equivalent lineages.
    -- The numerator belongs to this particular pair of living individuals.
    local bonuses={}
    if not native then
        for i=1,6 do bonuses[i]=scaled(plus,lc[i],rc[i],t[1][i].divisor) end
    end
    local total,capped,count,largest,low=-1,0,0,0,math.huge
    local rows,profiles=nil,detail and #t>1 and {} or nil
    for j=1,#t do
        local costs=detail and {birthNature=t[j].birthNature}
        local sum,affected=0,0
        for i=1,6 do
            local r=t[j][i]
            local bonus=bonuses[i] or scaled(plus,lc[i],rc[i],r.divisor)
            local now=math.min(r.cap,M.born(left[i],right[i],bonus))
            local gap=math.max(r.floor,r.minimum-now)
            local seeds=(gap+2)//3
            sum=sum+seeds
            if seeds>0 then affected=affected+1; largest=math.max(largest,seeds) end
            if costs then
                costs[i]={score=r.score,cap=r.cap,now=now,predicted=r.cap-gap,gap=gap,seeds=seeds,
                    minimum=r.minimum,floor=r.floor,bonus=bonus}
            end
        end
        if profiles then profiles[j]=costs end
        if sum<low then low=sum end
        count=math.max(count,affected)
        if sum>total then total,capped,rows=sum,6-affected,costs end
    end
    if not rows then
        local fit=(b.rework or b.fresh) and M.fit(t,left,right,bonuses,lc,rc,plus) or nil
        return total,count,largest,fit,native and low
    end
    return {seedTotal=total,seedLow=native and low,birthSize=native,capped=capped,full=capped==6,plus=plus,nature=nature,
        size=b.size,focus=b.focus,score=rows[b.focus].score,rows=rows,
        adjustmentPending=not book or not size,count=count,largest=largest,profiles=profiles}
end

function M.cost(b,a,m,p,slot)
    local total,count,largest,fit,low=estimate(b,a,m,p,slot,false)
    if total and (b.rework or stages(p,b)) then
        local mode=require("build_seed_mode")
        local _,index=grade(b,p,slot)
        -- Rank an intermediate by the stats it can actually inherit.
        local ceiling=p.buildSeedMode=="best" and require("build_seed_band").ceiling(p,index) or nil
        if not mode.accepts(mode.mode(p),count,largest,total,ceiling)
            or not require("build_rework").lineageFits(p,index,a,m) then
            return estimate(b,a,m,p,slot,false,"material")
        end
        -- Keep a verified in-band result. A surplus tie-break can still
        -- help a material, but should never chase the bottom of a band.
        if ceiling and total>0 then fit=nil end
    end
    return total,count,largest,fit,low
end
function M.project(b,a,m,p,slot,unadjusted) return estimate(b,a,m,p,slot,true,unadjusted) end
function M.material(b,a,m,p,slot) return estimate(b,a,m,p,slot,true,"material") end
return M
