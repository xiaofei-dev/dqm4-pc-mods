-- A read-only training report for one living monster. Do not use this
-- projection to allocate, lock or favorite a monster.
local locale=require("synth_locale")
local peak=require("build_peak")
local names=require("build_peak_text")
local labels=require("build_growth_text")
local grade=require("species_route_graph").grade
local M={}

-- https://game-cap.com/dqm4/plus-value.html
-- https://hyperwiki.jp/dqm4/status/
-- Rank correction rises by 3 percentage points per grade. HP gets 80%
-- of that growth. Levels 2..99 use species- and stat-specific curves
-- unavailable in the roster. Only the display may estimate that interval.
local function forecast(value,cap,i,rank,level)
    if not (value and cap and level) then return end
    if level==100 or value==cap then return value end
    if level==1 and rank then
        local rate=50+3*(rank-1)
        local growth=(cap*rate*(i==1 and 4 or 5))//500
        return math.min(cap,value+growth)
    end
end

M.forecast=forecast

-- Keep only observed Lv.1 starts for living individuals in this save session.
-- The native generation changes when an ID is reused. Build identity also
-- covers size, personality and both generations of ancestry. No game object,
-- roster, inventory or translated name is retained here.
local session,starts=nil,{}
local witnesses=setmetatable({},{__mode="k"})
local function matches(s,m)
    return s and s.identity==m.pairIdentity and s.traits==m.buildIdentity and s.kind==m.kind
        and s.plus==m.plus and s.size==m.size and s.nature==m.personality
end
local function observe(m,s)
    local v=m.baseStats
    if not (v and m.pairIdentity and m.buildIdentity and m.size and m.personality
        and m.level>=1 and m.level<100) then return end
    if m.level==1 and (not matches(s,m) or s.level~=1) then
        s={identity=m.pairIdentity,traits=m.buildIdentity,kind=m.kind,plus=m.plus,
            size=m.size,nature=m.personality,initial={table.unpack(v)},last={}}
    else
        if not matches(s,m) or m.level<s.level then return end
        for i=1,6 do
            local change=v[i]-s.last[i]
            if change<0 and m.level>1 then return end
            -- Only gains observed without a level increase can be added to
            -- the original projection without double-counting natural growth.
            if m.level==s.level then s.initial[i]=s.initial[i]+change end
        end
    end
    for i=1,6 do s.last[i]=v[i] end
    s.level=m.level
    witnesses[m]=s
    return s
end

function M.observe(raw)
    local seen={}
    if raw.pairSession then
        for _,m in ipairs(raw.monsters) do
            local s=session==raw.pairSession and starts[m.id]
            if s or m.level==1 then seen[m.id]=observe(m,s) end
        end
    end
    session,starts=raw.pairSession,seen
end

-- An F6 result can still be rendering the earlier of two equal snapshots.
-- Both are valid only while the same proof and six actual values still match.
local function birth(m)
    local s=witnesses[m]
    if not matches(s,m) or s~=starts[m.id] or s.level~=m.level or not m.baseStats then return end
    for i=1,6 do if s.last[i]~=m.baseStats[i] then return end end
    return s.initial
end

-- This sidecar belongs to the displayed section only. Keep project(),
-- trainingCost(), actual gaps and item/lock eligibility unmodified.
local function estimate(g,rank,start)
    local e={rows={},capped=0,seedTotal=0,fromBirth=start~=nil}
    for i,r in ipairs(g.rows) do
        local n=r.predicted
        if not n and r.now and r.cap and rank then
            if start then
                n=math.max(r.now,forecast(start[i],r.cap,i,rank,1))
            else
                local gain=forecast(0,r.cap,i,rank,1)
                n=math.min(r.cap,r.now+gain*(100-g.level)//99)
            end
        end
        if n then
            local gap=r.cap-n
            local seeds=(gap+2)//3
            e.rows[i]={predicted=n,gap=gap,seeds=seeds,approx=r.predicted==nil}
            e.seedTotal=e.seedTotal+seeds
            if gap==0 then e.capped=e.capped+1 end
        else e.partial=true end
    end
    if e.partial then e.seedTotal,e.capped=nil,nil end
    return e
end

local function measure(result,r,i,value,rank)
    if value and value>0 then r.now=r.cap and math.min(value,r.cap) or value end
    r.predicted=forecast(r.now,r.cap,i,rank,result.level)
    if r.predicted then
        r.gap=r.cap-r.predicted
        -- Ordinary seeds and fruit add three points each. Round separately
        -- for each stat. One item cannot make up two different shortfalls.
        -- https://gamewith.jp/monsters4/575826
        r.seeds=(r.gap+2)//3
        result.seedTotal=result.seedTotal+r.seeds
    elseif result.interim and r.now and r.cap then
        r.gap=r.cap-r.now
    else
        result.partial=true
    end
    if r.gap==0 then result.capped=result.capped+1 end
    result.rows[i]=r
end

local function finish(result)
    if not result.partial and (not result.interim or result.capped==6) then
        result.full=result.capped==6
    else
        result.seedTotal=nil
    end
end

-- https://game-cap.com/dqm4/personality.html
-- A late personality change can lower current stats but does not grant
-- points retroactively. Project from the *clamped* current values, never
-- a previous cap or the unclamped values from the native growth record.
local function adjusted(m,db,b,g,key,rank)
    if not (b and b.species==m.kind and b.skills and m.id and rank and g.level
        and m.plus==require("synthesis_priorities").cap(rank)) then return end
    local focus,size=peak.default(b,db)
    local main=g.rows[focus]
    if not main or not main.cap or main.score<main.goal or (size~="S" and size~="L") then return end
    -- A donor or an intermediate with an excellent pedigree still needs
    -- another birth. Never recommend spending items on such a monster.
    if not require("build_roster").match({b},{m})[1] then return end
    local nature=peak.targetNature(focus)
    local target={rows={},level=g.level,interim=g.interim,capped=0,seedTotal=0,
        focus=focus,size=size,nature=nature,needsBook=m.personality~=nature,needsSize=m.size~=size}
    for i,r in ipairs(g.rows) do
        local value=r.now
        if value and target.needsBook and target.needsSize then
            local afterBook=peak.limit(key,i,m.size,m.plus,r.score,nature)
            if afterBook then value=math.min(value,afterBook) end
        end
        local cap=peak.limit(key,i,size,m.plus,r.score,nature)
        measure(target,{label=r.label,score=r.score,goal=r.goal,cap=cap},i,value,rank)
    end
    finish(target)
    return target
end

local function project(m,db,b,bound,map)
    if not (m and m.kind) then return end
    local species=db and db.species and db.species[m.kind]
    local key=bound and bound.key or species and species.catalogId or m.kind
    local rank=bound and bound.rank or species and grade(species.rank)
    map=map or peak.families(db)
    local level=math.tointeger(m.level)
    if level and (level<1 or level>100) then level=nil end
    local result={rows={},level=level,capped=0,seedTotal=0,interim=level and level>1 and level<100}
    local stats=names()[1]
    for i=1,6 do
        local r={label=stats[i],score=peak.score(i,m.parents,m.grandparents,map)}
        r.goal=peak.goalScore({species=m.kind,focus=i},map)
        r.cap=peak.limit(key,i,m.size,m.plus,r.score,m.personality)
        -- The V row contains trained values before the game's optional
        -- clamp, without talent or accessory bonuses.
        local value=m.baseStats and math.tointeger(m.baseStats[i])
        measure(result,r,i,value,rank)
    end
    finish(result)
    result.target=adjusted(m,db,b,result,key,rank)
    return result
end

function M.project(m,db,b) return project(m,db,b) end

-- Use the same target nature and size for both sides of a rebuild.
-- A mid-level estimate can suggest training but never authorizes a birth.
function M.reworkTarget(m,p,slot)
    local cap=p.buildCaps and p.buildCaps[slot]
    if not (cap and m.baseStats and m.level) then return end
    local t=project(m,nil,p.builds[slot],cap,p.buildFamilies).target
    if t and t.seedTotal then return t end
    if t and t.interim and not t.partial then return estimate(t,cap.rank),true end
end

-- Tie-break only between equivalent existing matches. The working policy
-- already contains the same catalog keys as the detail screen.
function M.trainingCost(m,p,slot)
    if not m.baseStats or (m.level~=1 and m.level~=100) then return end
    local g=project(m,nil,p.builds[slot],p.buildCaps[slot],p.buildFamilies)
    return g.target and g.target.seedTotal
end

local function trainingNote(g,l,adjustedEstimate)
    local t=g.target
    local parts={}
    if t.needsBook or t.needsSize then
        local actions={l.after}
        if t.needsBook then actions[#actions+1]=peak.book(t.focus) end
        if t.needsSize then actions[#actions+1]=names()[9].." → "..t.size end
        parts[1]=table.concat(actions," · ")
        local changes={}
        for i,r in ipairs(t.rows) do
            local old=g.rows[i].cap
            if old and r.cap and old~=r.cap then
                changes[#changes+1]=r.label.." "..old.." → "..r.cap
            end
        end
        if #changes>0 then parts[#parts+1]=l.headers[5].." · "..table.concat(changes," / ") end
    end
    if adjustedEstimate and adjustedEstimate.seedTotal then
        parts[#parts+1]=l.after.." · Lv.100 ≈ "..adjustedEstimate.capped.."/6 · "..
            l.seedTotal:format(adjustedEstimate.seedTotal)
    elseif t.seedTotal and (t.seedTotal>0 or not g.interim) then
        local seeds={}
        for _,r in ipairs(t.rows) do
            if r.seeds>0 then seeds[#seeds+1]=r.label.." ×"..r.seeds end
        end
        local measured=g.level==100 and not t.needsBook and not t.needsSize
        parts[#parts+1]=(measured and l.measuredTotal or l.seedTotal):format(t.seedTotal)
            ..(#seeds>0 and " · "..table.concat(seeds," / ") or "")
    end
    if t.needsBook or t.needsSize then parts[#parts+1]=l.recheck end
    return table.concat(parts,"\n")
end

-- The text fallback and both widget widths use the same numeric labels.
-- Only the current gap is measured while levelling. A capped stat already
-- has a verified zero cost, even when the other five rows are estimates.
function M.cells(section,i)
    local g=section.growth
    local r=g.rows[i]
    local e=section.levelForecast
    local projected=e and (e.rows[i] or {}) or r
    local approx=projected.approx or g.level==1 and r.now and r.cap and r.now<r.cap
    local function number(n)
        if n==nil then return names()[11] end
        return approx and "≈"..n or n
    end
    local row={r.label,r.score and (r.score.."/"..(r.goal or 10)) or "–",r.now or "–",
        number(projected.predicted),r.cap or "–"}
    if e then row[6]=r.gap or "–" end
    row[#row+1]=number(projected.gap)
    row[#row+1]=number(projected.seeds)
    return row
end

function M.section(m,db,b,mode)
    local g=M.project(m,db,b)
    if not g then return end
    local l=labels()
    local headers={table.unpack(l.headers)}
    local note,heading,projection,after
    local needsChanges=g.target and (g.target.needsBook or g.target.needsSize)
    if g.interim then
        local species=db and db.species and db.species[m.kind]
        local rank=species and grade(species.rank)
        local start=birth(m)
        projection=estimate(g,rank,start)
        if needsChanges then after=estimate(g.target,rank) end
        headers[6],headers[7],headers[8]=l.remaining,l.finalGap,headers[7]
        heading=l.current
        note=(start and l.fromBirth or l.interim)
        if projection.seedTotal then
            note=l.seedTotal:format(projection.seedTotal).." · "..note
        end
    elseif g.level==1 then
        note,heading=l.estimate,l.prediction
    else
        note,heading=l.measured,l.current
    end
    local title="Lv."..(g.level or "?")..(g.level==1 and " → 100" or "")
    if g.partial or projection and projection.partial then
        title=title.." · "..names()[11]
        note=l.unknown.." "..note
    else
        title=title.." · "..heading.." "..g.capped.."/6"
        if projection and g.capped<6 then title=title.." · Lv.100 ≈"..projection.capped.."/6" end
    end
    if g.target then
        if needsChanges and not after and not g.target.partial then title=title.." · "..l.after.." "..g.target.capped.."/6" end
        local extra=trainingNote(g,l,after)
        if extra~="" then note=note.."\n"..extra end
    elseif b and b.species==m.kind and b.focus then
        local warning=require("build_condition").warning(g,mode)
        if warning then note=warning.."\n"..note end
    end
    if mode then
        local budget=require("build_seed_mode")
        local label=budget.title(mode)
        if not g.target and g.seedTotal and not projection and mode~="ignore" then
            label=label.." · "..(g.level==100 and l.measuredTotal or l.seedTotal):format(g.seedTotal)
        end
        note=label.."\n"..note
    end
    local trained=g.full and (not b or (g.target and not needsChanges and g.level==100))
    local section={label=title,role=trained and "ok" or "hint",mark="book",growth=g,headers=headers,
        levelForecast=projection,caption=locale.keys(note)}
    local lines={table.concat(headers," · ")}
    for i=1,6 do lines[#lines+1]=table.concat(M.cells(section,i)," · ") end
    section.text=table.concat(lines,"\n")
    return section
end
return M
