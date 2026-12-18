-- A read-only training report for one living monster. Do not use this
-- projection to allocate, lock or favorite a monster.
local stages=require("build_seed_mode").stages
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

-- A projection made outside a live scan (for example the book comparison
-- in the details card) is explicitly conditional on making the adjustment.
-- Once the policy carries inventory evidence, missing entries mean no.
function M.availability(p,slot,living)
    local proof=p.reworkItems
    local ready=proof and proof[slot]
    -- A visible mismatched individual has already passed the adjustment
    -- attempt. Remaining inventory is evidence for a future birth only.
    if living and proof and (living.level>1 or ready and ready.observed) then return false,false end
    return p.buildAutoNature~=false and (not proof or ready and ready.nature==true or false),
        p.buildAutoSize~=false and (not proof or ready and ready.size==true or false)
end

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
        and m.level>=1 and m.level<=100) then return end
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

-- The detail card and interim build comparison share the same forecast.
-- Never replace measured stats or credit an unobserved change of traits.
local function estimate(g,rank,start)
    local e={rows={},capped=0,seedTotal=0,fromBirth=start~=nil}
    for i,r in ipairs(g.rows) do
        local n=r.predicted
        if not n and r.now and r.cap and rank then
            if start then
                n=math.max(r.now,forecast(start[i],r.cap,i,rank,1))
            else
                local training=r.trainingCap or r.cap
                local gain=forecast(0,training,i,rank,1)
                n=math.min(r.cap,training,r.now+gain*(100-g.level)//99)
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
    r.predicted=forecast(r.now,r.trainingCap or r.cap,i,rank,result.level)
    if r.predicted and r.trainingCap then r.predicted=math.min(r.predicted,r.cap) end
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

-- The V record is read before the optional display clamp. At Lv.1 it
-- still contains the actual inheritance. Do not erase that observation
-- before applying the first item. At later levels use capped stats only.
local function adjustmentStart(m,i,cap)
    local v=m.baseStats and math.tointeger(m.baseStats[i])
    if not (v and v>0 and cap) then return end
    return m.level==1 and v or math.min(v,cap)
end

-- The policy has a bound catalog key and rank even when no db is
-- available. Use the same transient limits in the forecast and queue.
local function itemOrder(m,size,nature,key,rank,map)
    if not (rank and m.baseStats and m.size and m.personality and m.plus and m.level
        and m.size~=size and m.personality~=nature) then return end
    local books,sizes=0,0
    for i=1,6 do
        local score=peak.score(i,m.parents,m.grandparents,map)
        local final=peak.limit(key,i,size,m.plus,score,nature)
        local first=peak.limit(key,i,m.size,m.plus,score,nature)
        local other=peak.limit(key,i,size,m.plus,score,m.personality)
        local start=adjustmentStart(m,i,peak.limit(key,i,m.size,m.plus,score,m.personality))
        if not (final and first and other and start) then return end
        local function cost(cap)
            local v=math.min(start,cap,final)
            local gap=final-(forecast(v,final,i,rank,m.level) or v)
            return (gap+2)//3*100000+gap
        end
        books,sizes=books+cost(first),sizes+cost(other)
    end
    if books~=sizes then return books<sizes and nature or size end
end

function M.itemOrder(m,db,size,nature)
    local row=db and db.species and db.species[m.kind]
    if row then
        return itemOrder(m,size,nature,row.catalogId or m.kind,grade(row.rank),peak.families(db))
    end
end

-- https://game-cap.com/dqm4/personality.html
-- A late personality change can lower current stats but does not grant
-- points retroactively. Each item imposes its own cap on the observation.
local function adjusted(m,db,b,g,key,rank,map)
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
    local first=itemOrder(m,size,nature,key,rank,map)
    for i,r in ipairs(g.rows) do
        local value=adjustmentStart(m,i,r.cap)
        if value and target.needsBook and target.needsSize then
            local cap=peak.limit(key,i,first==size and size or m.size,m.plus,r.score,
                first==size and m.personality or nature)
            if cap then value=math.min(value,cap) end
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
    if not b or require("build_dual").met(b,m,map) then
        result.target=adjusted(m,db,b,result,key,rank,map)
    end
    return result
end

function M.project(m,db,b) return project(m,db,b) end
function M.current(m,p,slot)
    return project(m,nil,nil,p.buildCaps and p.buildCaps[slot],p.buildFamilies)
end

-- The projected capped count can reflect future training and a change of
-- traits. Count only the six values measured under today's personal caps.
function M.currentCapped(g)
    local n=0
    for i=1,6 do
        local r=g.rows[i]
        if not (r and r.now and r.cap) then return end
        if r.now==r.cap then n=n+1 end
    end
    return n
end

local function interimTarget(t,rank,start)
    local e=estimate(t,rank,start)
    t.seedTotal,t.capped=e.seedTotal,e.capped
    for i,r in ipairs(t.rows) do
        local nextRow=e.rows[i]
        if nextRow then r.predicted,r.gap,r.seeds=nextRow.predicted,nextRow.gap,nextRow.seeds end
    end
    return t
end

-- Use the same target nature and size for both sides of a rebuild.
-- A mid-level estimate can suggest training but never authorizes a birth.
function M.reworkTarget(m,p,slot)
    local cap=p.buildCaps and p.buildCaps[slot]
    if not (cap and m.baseStats and m.level) then return end
    local observed=m
    local b=p.builds[slot]
    local active=require("build_rework").matches(b,m)
    -- An authorized legacy anchor may still lack the secondary. It is a
    -- comparison point only. All proposed final births need both scores.
    if (active or b.fresh) and b.secondary then
        local copy={}
        for k,v in pairs(b) do if k~="secondary" then copy[k]=v end end
        b=copy
    end
    -- Compute only a comparison. Exclusion from automatic slot matching
    -- must not hide a free donor's measured six-stat baseline.
    if b.fresh and not m.completed then
        local source=m
        m=setmetatable({completionRemoved=false},{__index=source})
        b={species=b.species,skills=b.skills,size=b.size,focus=b.focus}
    end
    local current=project(m,nil,b,cap,p.buildFamilies)
    local t=current.target
    if not t or t.partial then return end
    local uncertain
    if not t.seedTotal and t.interim then
        -- Uneven growth can make a viable birth appear over budget halfway
        -- through training. Only use a witnessed start in the same traits,
        -- on the original roster object (fresh builds use a view above).
        local start
        if p.buildSeedMode=="best" and not t.needsBook and not t.needsSize then start=birth(observed) end
        t,uncertain=interimTarget(t,cap.rank,start),true
    end
    if not t.seedTotal then return end
    -- Only credit growth in the traits actually retained by an intermediate.
    -- At handoff, an unobserved review can still model a final adjustment.
    local book,size=M.availability(p,slot,m)
    if active then book,size=false,false end
    if m.level<100 and (t.needsBook and not book or t.needsSize and not size) then
        local live={level=m.level,interim=t.interim,rows={},seedTotal=0,capped=0,
            focus=t.focus,size=t.size,nature=t.nature,needsBook=t.needsBook,needsSize=t.needsSize,
            adjustmentPending=true,immediateSeedTotal=t.seedTotal}
        local trainingSize=size and t.size or m.size
        local trainingNature=book and t.nature or m.personality
        for i,r in ipairs(t.rows) do
            local limit=peak.limit(cap.key or m.kind,i,trainingSize,m.plus,r.score,trainingNature)
            if not limit then return end
            measure(live,{label=r.label,score=r.score,goal=r.goal,cap=r.cap,trainingCap=limit},
                i,math.min(r.now,limit),cap.rank)
        end
        finish(live)
        if not live.seedTotal and live.interim then live,uncertain=interimTarget(live,cap.rank),true end
        if not live.seedTotal then return end
        t=live
    end
    local best=t.seedTotal
    if active then
        best=math.min(best,b.reworkBest or math.huge)
        local start=m.level>1 and birth(m)
        if start then
            -- Reconstruct only the witnessed birth, in its retained traits.
            local newborn=setmetatable({level=1,baseStats=start},{__index=m})
            local first=M.reworkTarget(newborn,p,slot)
            if first and first.seedTotal then best=math.min(best,first.seedTotal) end
        end
    end
    t.currentCapped=M.currentCapped(current)
    return t,uncertain,best,active and b.reworkMiss or nil
end

-- A fresh build may have the right skills before either lineage is complete.
-- Compare against the requested caps without crediting any unearned points.
-- This number is a baseline only. It must never grant completion, items or
-- permission to spend a protected or unverified individual.
function M.progressCost(m,p,slot)
    local b=p.builds and p.builds[slot]
    local bound=p.buildCaps and p.buildCaps[slot]
    if not (m and b and stages(p,b) and not b.rework and b.focus and m.kind==b.species
        and not m.completed and not m.completionUnverified and m.baseStats
        and bound and bound.rank and bound.cap and math.type(m.plus)=="integer"
        and m.plus>=0 and m.plus<=bound.cap and math.type(m.level)=="integer"
        and m.level>=1 and m.level<=100) then return end
    local c=peak.check(p,slot,m)
    if not c or not c.known then return end
    if c.met then
        local t,estimate,best=M.reworkTarget(m,p,slot)
        if t then return best,estimate end
        return
    end
    -- A same-species return donor with unrelated talents must not
    -- replace a stronger saved baseline just because its stats are high.
    local source=setmetatable({completionRemoved=false},{__index=m})
    if not require("build_roster").match({{species=b.species,skills=b.skills}},{source})[1] then return end
    local g=M.current(m,p,slot)
    if g.partial then return end
    local key=bound.key or peak.catalogKey(m.kind,p.buildFamilies)
    local nature=peak.targetNature(b.focus)
    local total=0
    local projected=g.interim and estimate(g,bound.rank,birth(m))
    for i,r in ipairs(g.rows) do
        local score=i==b.focus and c.goal or i==b.secondary and c.secondaryGoal or r.score
        local cap=peak.limit(key,i,b.size,bound.cap,score,nature)
        local value=r.predicted or projected and projected.rows[i] and projected.rows[i].predicted
        if not cap or not value then return end
        total=total+(math.max(0,cap-value)+2)//3
    end
    return total,g.interim or nil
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

local rebuildingNote={
    ["zh-Hans"]="按任务练级或合成。每次毕业合成后按设置调整性格和体型，缺少道具会提示。",
    ["zh-Hant"]="依任務練級或配種。每次畢業配種後依設定調整性格和體型，缺少道具時會提示。",
    en="Follow the training or synthesis tasks. After each build synthesis, enabled adjustments apply to personality and size. Check tasks for missing items.",
    ja="課題に従って育成・配合してください。育成プランの配合ごとに設定に応じて性格とサイズを調整し、不足した道具をお知らせします。",
    ko="과제에 따라 훈련하거나 배합하세요. 육성 배합 후 매번 설정에 따라 성격과 크기를 조정하고 부족한 도구를 알려 줍니다.",
    fr="Suivez les tâches. Après chaque synthèse du profil, les réglages de personnalité et de taille s’appliquent. Les objets manquants sont signalés.",
    de="Folge den Aufgaben. Nach jeder Zucht für das Profil werden Größe und Wesen je nach Einstellung angepasst. Fehlende Gegenstände werden gemeldet.",
    it="Segui le attività. Dopo ogni sintesi del profilo, taglia e carattere si adattano alle impostazioni. Gli oggetti mancanti vengono segnalati.",
    es="Sigue las tareas. Tras cada síntesis del perfil se ajustan la personalidad y el tamaño según tus ajustes. Se avisa si faltan objetos.",
}
function M.section(m,db,b,mode,rebuilding)
    -- A comparison can change the displayed target, never the active phase.
    if rebuilding then b=nil end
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
    if rebuilding then note=rebuildingNote[locale.current()] or rebuildingNote.en end
    local trained=not rebuilding and g.full and (not b or (g.target and not needsChanges and g.level==100))
    local section={label=title,role=trained and "ok" or "hint",mark="book",growth=g,headers=headers,
        levelForecast=projection,caption=locale.keys(note)}
    local lines={table.concat(headers," · ")}
    for i=1,6 do lines[#lines+1]=table.concat(M.cells(section,i)," · ") end
    section.text=table.concat(lines,"\n")
    return section
end
return M
