-- Explain only the surviving blocked offer. No speculative individual or
-- scouting recipe enters the matcher, the archive, or the execution queue.
local peak=require("build_peak")
local dual=require("build_dual")
local graph=require("species_route_graph")
local budget=require("build_seed_mode")
local growth=require("build_growth")
local inherit=require("build_inheritance")
local sources=require("parent_sources")
local safety=require("parent_policy")
local M={}

local function missing(spec,body,db)
    local owns,needed={},{}
    for _,t in ipairs(body.skills or {}) do owns[type(t)=="table" and t.id or t]=true end
    for _,id in ipairs(spec.skills or {}) do
        if not owns[id] and id~=(db.species[spec.species] or {}).innate then
            needed[#needed+1]=(db.skills and db.skills[id] or {}).name or id
        end
    end
    return needed
end

-- Compare species on equal terms. Neutral small caps at +0 are a sorting
-- proxy only. Live bodies always use the actual clamped V row.
local cache=setmetatable({},{__mode="k"})
local function catalog(db,map,pulse)
    local pool=cache[db]
    if pool and pool.map==map then return pool end
    pool={map=map,examples={}}
    local n=0
    for id,row in pairs(db.species) do
        local f=peak.family(map,id)
        if f and row.name and not graph.internal(id) then
            local key=peak.catalogKey(id,map)
            local stats={}
            for i=1,6 do stats[i]=peak.limit(key,i,"S",0,0,"普通") end
            if stats[6] then
                pool.examples[f]=id
                pool[#pool+1]={id=id,f=f,values=stats,rank=graph.grade(row.rank) or 0}
            end
        end
        n=n+1
        if pulse and n%128==0 then pulse() end
    end
    cache[db]=pool
    return pool
end

-- Invert the same floor((left + right) / 4) as build_inheritance for
-- the desired final traits. The suggested values are sufficient estimates,
-- never evidence that a wild catch has those stats or ancestors.
local function branch(p,slot,body,base,kind,x,y)
    local spec,map=p.builds[slot],p.buildFamilies
    local d={kind=kind,parents={x,y}}
    local score=peak.predict(spec,body,d,map)
    if not score or score<peak.goalScore(spec,map) or not dual.canPair(spec,body,d,map) then return end
    local parents={body.kind,kind}
    local grand={body.parents[1],body.parents[2],x,y}
    local goal=p.buildCaps[slot]
    local targets={}
    for i=1,6 do
        local lineage=peak.score(i,parents,grand,map)
        local cap=peak.limit(peak.catalogKey(spec.species,map),i,spec.size,goal.cap,lineage,peak.targetNature(spec.focus))
        if not cap or cap<1 then return end
        local gain=growth.forecast(0,cap,i,goal.rank,1)
        if not gain then return end
        targets[i]=math.max(0,4*(cap-gain)-base[i])
    end
    return {pair={peak.family(map,x),peak.family(map,y)},targets=targets,score=score,side=dual.predict(spec,body,d,map)}
end

local function options(p,slot,body,base,db,mate,restricted,stock,pulse)
    local pool=catalog(db,p.buildFamilies,pulse)
    local groups,choices={},{}
    -- A change of donor species is advisory only for a retained body
    -- already carrying the full build. Other offers keep the proven species.
    for f,id in pairs(pool.examples) do
        local rows={}
        groups[f]=rows
        for i=1,8 do for j=i,8 do
            local x,y=pool.examples[i],pool.examples[j]
            if x and y then
                local r=branch(p,slot,body,base,id,x,y)
                if r then rows[#rows+1]=r end
            end
        end end
    end
    for _,d in ipairs(pool) do
        if not restricted or d.id==mate.kind then
            local best,pairsForKind
            for _,r in ipairs(groups[d.f]) do
                local n=0
                for i=1,6 do n=n+math.max(0,(r.targets[i]-d.values[i]+11)//12) end
                if not best or n<best then best,pairsForKind=n,{r.pair}
                elseif n==best then pairsForKind[#pairsForKind+1]=r.pair end
            end
            if best then choices[#choices+1]={id=d.id,cost=best,rank=d.rank,pairs=pairsForKind,
                stocked=(stock[d.id] or 0)>0} end
        end
    end
    table.sort(choices,function(a,b)
        if a.cost~=b.cost then return a.cost<b.cost end
        if a.stocked~=b.stocked then return a.stocked end
        return a.id<b.id
    end)
    local shortlist,owned={},0
    for i,d in ipairs(choices) do
        if i<=16 or owned<4 and d.stocked then
            shortlist[#shortlist+1]=d
            if d.stocked then owned=owned+1 end
        end
    end
    return shortlist
end

-- A young body may gain substantial stats before the next cross.
-- Reprice after every observed change. Never write estimates back to raw.
local function trained(p,body,db)
    local base=inherit.base(body,p.buildFamilies)
    if not base or body.level==100 then return base,body end
    local rank=graph.grade((db.species[body.kind] or {}).rank)
    if not rank or not body.level then return base,body end
    local v={}
    for i=1,6 do
        local score=peak.score(i,body.parents,body.grandparents,p.buildFamilies)
        local cap=peak.limit(peak.catalogKey(body.kind,p.buildFamilies),i,body.size,body.plus,score,body.personality)
        local gain=growth.forecast(0,cap,i,rank,1)
        v[i]=math.min(cap,base[i]+gain*(100-body.level)//99)
    end
    return v,setmetatable({level=100,baseStats=v},{__index=body})
end

-- Check a prepared partner against the same intermediate and final
-- profiles used by live ranking. Only recipe-proven families can contribute
-- to reference caps. No implied ancestry for stock or wild catches.
local function benchmark(p,slot,body,path,d,line,previous)
    local spec=p.builds[slot]
    local plus=math.min(require("synthesis_priorities").cap(d.rank) or 0,safety.effectiveMax(p))
    local best
    for _,size in ipairs({"S","L"}) do
        for stat=0,6 do
            local nature=peak.targetNature(stat) or "普通"
            local m={kind=d.id,parents=path.parents,grandparents=path.grandparents or {},plus=plus,level=100,
                size=size,personality=nature,baseStats={9999,9999,9999,9999,9999,9999}}
            local cost,n,gap=inherit.cost(spec,body,m,p,slot)
            local ready=cost and require("build_seed_band").accepts(p,slot,cost,n,gap)
                and require("build_rework").lineageFits(p,slot,body,m)
            local improves=cost and (spec.rework or budget.stages(p,spec)) and previous and cost<previous
            local stage=ready and 0 or improves and 1 or 2
            if cost and (not best or stage<line.stage or stage==line.stage and cost<best) then
                best,line.stage,line.estimate=cost,stage,cost
                line.size,line.plus,line.nature=size,plus,stat
                line.limits=inherit.base(m,p.buildFamilies)
            end
        end
    end
    return best
end

local function example(p,slot,body,base,mate,c,restricted,previous,usable)
    local candidates=options(p,slot,body,base,c.db,mate,restricted,c.freeStock,c.pulse)
    local best,choice,score,stocked,discarded,discardedLine
    -- Price a bounded shortlist. Prefer a practical recipe over a long
    -- chain for a marginal gain. A finished partner is picked by the real
    -- planner before this advisory path runs.
    for _,d in ipairs(candidates) do
        local path=sources.lookup(c,d.id,d.pairs)
        if path and path.parents then
            local line=branch(p,slot,body,base,d.id,table.unpack(path.parents))
            local estimate=line and benchmark(p,slot,body,path,d,line,previous)
            if estimate and (not choice or line.stage<=choice.stage) then
                if not usable or usable(line,path) then
                    -- A real recipe can cost more than the optimistic cap
                    -- or require another generation. Compare it after pricing.
                    local cost=line.estimate+path.cost+path.steps
                    local ready=usable and not path.items[1]
                    local current=usable and best and not best.items[1]
                    if not choice or line.stage<choice.stage or line.stage==choice.stage
                        and (ready and not current or ready==current
                            and (cost<score or cost==score and d.stocked and not stocked)) then
                        best,choice,score,stocked=path,line,cost,d.stocked
                    end
                elseif not discarded then
                    discarded,discardedLine=path,line
                end
            end
        end
        if c.pulse then c.pulse() end
    end
    if choice then return choice,best end
    if discarded then return discardedLine,discarded end
    -- A small catalogue or an exceptional recipe may have only the
    -- original witness. Retain its two families and do not invent a map.
    if not mate.parents then return end
    local line=branch(p,slot,body,base,mate.kind,mate.parents[1],mate.parents[2])
    if line and line.pair[1] and line.pair[2] then return line,sources.lookup(c,mate.kind,{line.pair}) end
end

-- In an intermediate generation a deferred book/size can change growth.
-- Never lower a recommended stat if doing so would erase the modeled gain.
local function targets(p,slot,body,path,line)
    if not (line.limits and path) then return end
    local m={kind=path.kind,parents=path.parents,grandparents=path.grandparents or {},
        level=100,plus=line.plus,personality=peak.targetNature(line.nature) or "普通",
        size=line.size,baseStats=line.limits}
    local spec=p.builds[slot]
    local child
    if line.stage==1 and budget.stages(p,spec) then
        child=inherit.material(spec,body,m,p,slot)
    else
        child=inherit.project(spec,body,m,p,slot,line.stage~=0 and spec.rework)
    end
    local base=inherit.base(body,p.buildFamilies)
    if not child then return end
    for i=1,6 do
        local target=0
        for _,rows in ipairs(child.profiles or {child.rows}) do
            local row=rows[i]
            local required=row.minimum-row.gap-(row.bonus or 0)
            if required>10 then target=math.max(target,4*required-base[i]) end
        end
        line.targets[i]=target
    end
end

local function formatGuide(p,slot,db,body,mate,line,path,skills)
    local spec=p.builds[slot]
    local words=require("build_guidance_text")()
    local l=require("build_peak_text")()
    local function name(id) return (db.species[id] or {}).name or id end
    local target=name(spec.species)
    local id=path and path.kind or mate.kind
    local donor=name(id)
    local f=peak.family(p.buildFamilies,id)
    local family=l[3][line.pair[1]].." × "..l[3][line.pair[2]]
    local item=path and path.items[1]
    local action=(path and words[2] or words[3]).." · "..donor.." → "..target
    if line.training then
        action=require("build_condition").words()[3].." · Lv.100 → "..donor
    end
    local need,values={},{}
    local v=inherit.base(mate,p.buildFamilies)
    for i,value in ipairs(line.targets) do
        if line.limits then value=math.min(value,line.limits[i]) end
        values[i]=value
        if value>0 then need[#need+1]={i=i,value=value,gap=value-(v and v[i] or 0)} end
    end
    table.sort(need,function(a,b) return a.gap>b.gap or a.gap==b.gap and a.i<b.i end)
    local stats={}
    for _,r in ipairs(need) do stats[#stats+1]=l[1][r.i].." ≈ "..r.value end
    local lineage=l[1][spec.focus].." "..line.score.."/"..peak.goalScore(spec,p.buildFamilies)
    if spec.secondary then
        lineage=lineage.." · "..l[1][spec.secondary].." "..line.side.."/"..dual.target(spec,p.buildFamilies)
    end
    local profile=line.size and (" · "..l[21].." "..line.size.." · "..l[12].." +"..line.plus.." · "..
        (l[2][line.nature] or words[13])) or ""
    local lines={
        words[4].." "..name(body.kind).." #"..body.id.." · "..words[5].." "..donor.." ("..l[3][f]..")",
        l[16].." · "..family.." → "..donor,
        words[6].." · "..target.." · "..lineage,
    }
    if #skills>0 then lines[#lines+1]=words[10].." · "..table.concat(skills," / ") end
    lines[#lines+1]=path and path.text or words[9]
    if stats[1] then
        lines[#lines+1]=words[7]..profile.."\n"..table.concat(stats," / ")
        if line.stage==2 then lines[#lines+1]=words[14]
        elseif line.stage==1 then lines[#lines+1]=words[16]:format(line.previous,line.estimate) end
        lines[#lines+1]=words[8]
    else lines[#lines+1]=words[12] end
    return {stage=line.stage,estimate=line.estimate,training=line.training,action=action,reason=family.." · "..(stats[1] or lineage),
        location=item and item.location or path and path.brief or words[12],
        nextParents=path and path.nextParents,nextKind=path and path.nextKind,
        name=item and (words[1].." "..item.name..(item.count>1 and " ×"..item.count or "")) or path and path.nextKind and name(path.nextKind) or donor,kind=item and item.kind,donorKind=id,donorName=donor,
        parents=path and path.parents,grandparents=path and path.grandparents,targets=values,
        nature=line.nature,size=line.size,plus=line.plus,families=line.pair,score=line.score,secondary=line.side,
        text=table.concat(lines,"\n")}
end

-- Resolve stock only for the chosen recipe. Exact carrier witnesses own
-- their IDs before generic leaves can compete for the same species.
local function holdStock(guide,path,copies,p)
    guide.held,guide.used={},{}
    if not path or guide.stage~=0 and guide.stage~=1 then return end
    local held,counts,byId,byKind={},{},{},{}
    for _,m in ipairs(copies) do
        byId[m.id]=m
        if path.used[m.kind] and not path.exact[m.id] then
            local list=byKind[m.kind] or {}
            list[#list+1]=m
            byKind[m.kind]=list
        end
    end
    for _,list in pairs(byKind) do table.sort(list,sources.prefer) end
    local function claim(m)
        held[m.id]=true
        counts[m.kind]=(counts[m.kind] or 0)+1
    end
    for uid,kind in pairs(path.exact) do
        if not byId[uid] or byId[uid].kind~=kind then return end
        claim(byId[uid])
    end
    local nextUids=path.nextUids
    if not guide.kind and guide.nextParents then
        -- Keep young catches eligible for training. A pair already over
        -- the SP gap cannot occupy the route when another pair fits.
        local a,b=table.unpack(guide.nextParents)
        local left=nextUids and {byId[nextUids[1]]} or byKind[a]
        local right=nextUids and {byId[nextUids[2]]} or byKind[b]
        local first,second
        for _,x in ipairs(left or {}) do
            for _,y in ipairs(right or {}) do
                local plus,gap=safety.numericLimits(x,y,p)
                if x.id~=y.id and not plus and not gap then first,second=x,y;break end
            end
            if first then break end
        end
        if not first then guide.incompatible=true;return end
        if not nextUids then
            nextUids={first.id,second.id}
            claim(first)
            claim(second)
        end
    end
    for kind,n in pairs(path.used) do
        for _,m in ipairs(byKind[kind] or {}) do
            if counts[kind]==n then break end
            if not held[m.id] then claim(m) end
        end
        if counts[kind]~=n then return end
    end
    guide.held,guide.used,guide.nextUids=held,path.used,nextUids
end

-- A catalogue example may assume max boost and a personality the parents
-- cannot supply. Price a real intermediate before spending its two parents.
-- A manual adjustment is advice. Only the observed next generation can
-- become a parent and a forecast never grants permission to spend items.
function M.trainedMate(p,slot,body,a,b,child,manual,before)
    local map=p.buildFamilies
    local left,right=inherit.base(a,map),inherit.base(b,map)
    if not (left and right and child.rank) then return end
    local forecast=require("build_bridge").carrier(p,a,b,child.rank,child.species,p.builds[slot],manual)
    local profiles=forecast and forecast({level=a.level,plus=a.plus,baseStats=left},
        {level=b.level,plus=b.plus,baseStats=right},100)
    if not profiles or not profiles[1] or not profiles[1].plus
        or profiles[1].plus>safety.effectiveMax(p)
        or not require("build_rework").lineageFits(p,slot,body,profiles[1]) then return end
    -- A final must fit the budget in every profile. A new copy can also
    -- take a strictly improving return and continue from its real V row.
    -- Never spend materials on an ideal species cap alone.
    local worst,stage=0,0
    for _,m in ipairs(profiles) do
        local cost,n,gap=inherit.cost(p.builds[slot],body,m,p,slot)
        if not cost then return end
        if not require("build_seed_band").accepts(p,slot,cost,n,gap) then
            if not (budget.stages(p,p.builds[slot]) and before and cost<before) then return end
            stage=1
        end
        worst=math.max(worst,cost)
    end
    if stage==1 and worst>=before then return end
    return worst,profiles[1],stage
end

function M.readyBranch(goal,body,m,map)
    return m.parents and (peak.predict(goal,body,m,map) or -1)>=peak.goalScore(goal,map)
        and dual.canPair(goal,body,m,map)
end

-- Keep the numerical comparison available, but do not turn a failed
-- example into an instruction to catch or train yet another copy.
function M.reject(guide,body,db)
    guide.held,guide.used,guide.nextUids,guide.incompatible={},{},nil,true
    guide.kind,guide.nextKind,guide.nextParents=nil,nil,nil
    guide.name=(db.species[body.kind] or {}).name or body.kind
    local reason=budget.blocked()
    guide.action,guide.reason,guide.location,guide.text=reason,reason,reason,reason
end

-- A wild ingredient has no inherited ancestry or enhancement. Use a
-- modest Lv.1 start for the advisory estimate. Never place it in stock.
local function recruitProfile(p,db,kind)
    local rank=graph.grade((db.species[kind] or {}).rank)
    local key=peak.catalogKey(kind,p.buildFamilies)
    if not (rank and key) then return end
    local m={kind=kind,level=100,size="S",personality="普通",plus=0,parents={},grandparents={},baseStats={}}
    for i=1,6 do
        m.baseStats[i]=growth.forecast(10,peak.limit(key,i,"S",0,0,"普通"),i,rank,1)
    end
    return m
end

function M.replacement(p,slot,db,raw,moleDlc,body,mate,condition,available,pulse)
    local spec=p and p.builds and p.builds[slot]
    if not (condition and condition.blocked and condition.cost and spec and spec.focus
        and db and db.species and body and body.id and mate and mate.id and body.id~=mate.id
        and body.level and (not condition.a or condition.a==body.id and condition.b==mate.id
            or condition.b==body.id and condition.a==mate.id)
        and p.buildCaps and p.buildCaps[slot] and p.buildCaps[slot].cap and p.buildCaps[slot].rank) then return end
    if spec.rework and not require("build_rework").matches(spec,body) then return end
    local base,projected=trained(p,body,db)
    if not base then return end
    local skills=missing(spec,body,db)
    local context=sources.context(db,raw,moleDlc)
    context.freeStock,context.pulse,context.freeCopies={},pulse,{}
    local seen={}
    for _,m in ipairs(available or {}) do
        -- The rejected mate may itself be useful to breed a stronger
        -- donor. Only the caller can release it into the ingredient pool.
        if m.kind and m.id and m.id~=body.id and not seen[m.id] and m.level and not m.completed
            and safety.flags(m,p) and m.plus and m.plus<=safety.effectiveMax(p)
            and not (p.buildUnavailable and p.buildUnavailable[m.id]) then
            seen[m.id]=true
            context.freeCopies[#context.freeCopies+1]=m
            context.freeStock[m.kind]=(context.freeStock[m.kind] or 0)+1
        end
    end
    local before=math.min(condition.original or math.huge,spec.reworkMiss or math.huge)
    if budget.stages(p,spec) and not condition.original and body.kind==spec.species then
        local current,uncertain=growth.progressCost(body,p,slot)
        if current and not uncertain then before=current end
    end
    local previous=before<math.huge and before or nil
    -- Catalogue ceilings are optimistic. When a new copy's next donor
    -- already has two physical inputs, reject a losing recipe before it
    -- can hide a different capture or preparation that makes progress.
    local function usable(line,path)
        if line.stage==2 then return true end
        local recruit=path.items[1]
        line.failed=true
        -- The advisory graph exposes the first pair and final pair only.
        -- Opaque intervening recipes cannot prove a gain from actual stock.
        if not path.nextParents or path.steps>2 then return false end
        local temp={stage=line.stage,nextParents=path.nextParents,kind=recruit and recruit.kind}
        holdStock(temp,path,context.freeCopies,p)
        local a,b,retained
        if recruit or path.steps==2 then
            -- A weak retained parent must not generate an endless series
            -- of scouts priced at the donor's perfect cap.
            local leaves={}
            for _,m in ipairs(context.freeCopies) do
                if temp.held[m.id] then
                    local values,adult=trained(p,m,db)
                    if not values then
                        if recruit and not m.baseStats then line.failed=nil;return true end
                        return false
                    end
                    leaves[#leaves+1]=adult
                end
            end
            for _,item in ipairs(path.items) do
                for n=1,item.count do leaves[#leaves+1]=recruitProfile(p,db,item.kind) end
            end
            if #leaves~=path.steps+1 then return false end
            local function take(kind)
                for i,m in ipairs(leaves) do if m.kind==kind then return table.remove(leaves,i) end end
            end
            a,b=take(path.nextParents[1]),take(path.nextParents[2])
            retained=leaves[1]
        else
            if not temp.nextUids then return false end
            for _,m in ipairs(context.freeCopies) do
                if m.id==temp.nextUids[1] then a=m elseif m.id==temp.nextUids[2] then b=m end
            end
        end
        local rank=graph.grade((db.species[path.kind] or {}).rank)
        if not (a and b and rank) then return false end
        for _,m in ipairs({a,b}) do
            if m.kind==path.kind and M.readyBranch(spec,body,m,p.buildFamilies) then return false end
        end
        local child={species=path.kind,rank=rank}
        local function attempt(left,right,manual)
            if not retained then
                local cost,_,stage=M.trainedMate(p,slot,projected,left,right,child,manual,previous)
                return cost,stage
            end
            local grade=graph.grade((db.species[path.nextKind] or {}).rank)
            if not grade then return end
            local make=require("build_bridge").carrier(p,left,right,grade,path.nextKind,spec,manual)
            local variants=make and make(left,right,100)
            if not variants or not variants[1] then return end
            local worst,stage=0,0
            for _,m in ipairs(variants) do
                local cost,_,step=M.trainedMate(p,slot,projected,m,retained,child,manual,previous)
                if not cost then return end
                worst=math.max(worst,cost)
                stage=math.max(stage,step)
            end
            return worst,stage
        end
        local function fits(left,right)
            local cost,stage=attempt(left,right,false)
            if not cost and p.reworkItems and p.reworkItems[slot] then cost,stage=attempt(left,right,true) end
            if not cost then return end
            line.estimate,line.stage=cost,stage
            return true
        end
        if fits(a,b) then line.failed=nil;return true end
        if a.level<100 or b.level<100 then
            local _,left=trained(p,a,db)
            local _,right=trained(p,b,db)
            if left and right and fits(left,right) then
                line.training={[a.id]=100,[b.id]=100}
                line.failed=nil
                return true
            end
        end
        return false
    end
    local line,path=example(p,slot,projected,base,mate,context,body.kind~=spec.species or #skills>0,
        previous,budget.stages(p,spec) and usable)
    if (not line or line.stage==2 or line.failed) and require("build_seed_band").reference(p,slot) then
        -- The losing benchmark cannot justify another catch, hold or birth.
        return require("build_seed_route").guide(p,slot,db,body,context.freeCopies,pulse)
    end
    if not line or not line.pair[1] or not line.pair[2] then return end
    line.previous=previous
    targets(p,slot,projected,path,line)
    local guide=formatGuide(p,slot,db,body,mate,line,path,skills)
    holdStock(guide,path,context.freeCopies,p)
    if not spec.rework then
        if guide.stage==2 or line.failed then
            M.reject(guide,body,db)
        elseif not budget.stages(p,spec) and guide.nextUids and guide.nextKind==guide.donorKind then
            local found={}
            for _,m in ipairs(context.freeCopies) do found[m.id]=m end
            local a,b=found[guide.nextUids[1]],found[guide.nextUids[2]]
            local rank=graph.grade((db.species[guide.nextKind] or {}).rank)
            -- Defer the exact check for young catches until their V rows
            -- reach the configured level. A workshop rescan can reprice.
            if a and b and a.level==100 and b.level==100 and rank
                and not M.trainedMate(p,slot,body,a,b,{species=guide.nextKind,rank=rank},false,line.previous) then
                M.reject(guide,body,db)
            end
        end
    end
    return guide
end

function M.attach(p,slot,db,raw,moleDlc,report,excluded,pulse,allowMate)
    local c=report and report.condition
    if report then report.guide=nil end
    if not (c and c.blocked and c.cost and raw and raw.monsters) or report.pair or report.finished then return end
    local body,mate,available=nil,nil,{}
    local uid=report.body or c.a
    if uid~=c.a and uid~=c.b then return end
    for _,m in ipairs(raw.monsters) do
        if m.id==uid then body=m
        elseif m.id==c.a or m.id==c.b then
            mate=m
            if allowMate and not (excluded and excluded[m.id]) then available[#available+1]=m end
        elseif not (excluded and excluded[m.id]) then available[#available+1]=m end
    end
    local guide=M.replacement(p,slot,db,raw,moleDlc,body,mate,c,available,pulse)
    report.blockedSummary=report.blockedSummary or report.detail or ""
    local text=report.blockedSummary
    if guide then text=guide.text.."\n"..text end
    report.detail,report.note,report.guide=text,text,guide
    return guide
end
return M
