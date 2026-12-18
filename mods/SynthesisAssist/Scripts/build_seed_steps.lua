-- Advance a verified, fixed-profile reference one workshop batch at a
-- time. Reread the whole roster each time. A projected tree can suggest
-- stock, but never supplies a child option or overrides player locks.
local safety=require("parent_policy")
local band=require("build_seed_band")
local peak=require("build_peak")
local tr=require("synth_locale").t
local M={}

local function complete(goal,m)
    local held={}
    for _,s in ipairs(m.skills or {}) do held[type(s)=="table" and s.id or s]=true end
    for _,id in ipairs(goal.skills) do if not held[id] then return false end end
    return true
end

function M.consolidates(goal,a,b)
    return not complete(goal,a) and not complete(goal,b)
end

local function visible(m,p,anchor)
    if not anchor or m.id~=anchor.id then return safety.flags(m,p) end
    if m.level and m.level<100 then
        -- Show the owner's training task even below the breeding level.
        return safety.flags(m,setmetatable({buildAnchor=m.id},{__index=p}))
    end
    return safety.anchorEligible(m,p)
end

local function carrier(p,slot,pool)
    local goal=p.builds[slot]
    local anchor=p.buildBodies and p.buildBodies[slot]
    local body
    local ref=band.reference(p,slot)
    if not ref then return end
    local path=require("build_seed_step").branch(ref.steps)
    local carriers={}
    for i in pairs(path) do carriers[ref.steps[i].kind]=true end
    local assigned
    for id,owner in pairs(p.seedCarriers or {}) do if owner==slot then assigned=id end end
    for _,m in ipairs(pool) do
        if carriers[peak.catalogKey(m.kind,p.buildFamilies)] and (not anchor or anchor.id==m.id) and not m.completed
            and (not assigned or assigned==m.id) and not (p.seedCarriers and p.seedCarriers[m.id]~=nil and p.seedCarriers[m.id]~=slot)
            and not m.completionUnverified and complete(goal,m) and m.level and m.plus
            and not (p.buildUnavailable and p.buildUnavailable[m.id])
            and not (p.buildAncestry and p.buildAncestry[m.id])
            and (m.plus<=safety.effectiveMax(p) or anchor and anchor.id==m.id)
            and visible(m,p,anchor)
            and (not body or m.level>body.level or m.level==body.level and m.id<body.id) then body=m end
    end
    return body
end

-- The first carrier cannot be replaced by a wild copy without its
-- talents. Check the real partner with it. A first cross may also
-- strengthen that founder before the recipe itself becomes affordable.
local function firstPrice(key,r,route,pick,a,b)
    local replay=require("build_seed_replay")
    if not route.transfer then
        pick["1L"],pick["1R"]=a,b
        local _,high=replay.range(key,r,pick,route.cache)
        pick["1R"]=nil
        if high and high<=r.high then return high end
        -- Never repeat a boost once the measured carrier already fits
        -- this branch. The other input is then the limiting factor.
        local _,prior=replay.range(key,r,pick,route.cache)
        pick["1L"]=nil
        if prior and prior<=r.high then return end
    end
    local moved=replay.cross(a,b,r.steps[1],false)
    if not moved then return end
    pick[1]=moved
    local _,high=replay.range(key,r,pick,route.cache)
    pick[1]=nil
    if high and high<=r.high then return high end
    pick["1L"]=moved
    high=select(2,replay.range(key,r,pick,route.cache))
    pick["1L"]=nil
    return high,true
end

-- Match each input once. A young copy gets a training task, never a
-- second scouting task. Only an absent founder has a source to look up.
local function request(p,slot,db,raw,moleDlc,pool,body,route,pulse)
    local r,routeKey=band.reference(p,slot)
    local step=r.steps[route.first]
    local map=p.buildFamilies
    local held={}
    for id in pairs(route.used) do held[id]=true end
    local goal=p.builds[slot]
    local title=tr("方案树","Plan tree").." · #"..route.first
    local task={name=db.species[goal.species].name,kind=goal.species,mode="build",count=1,
        action="F6 · "..title,location=route.next,reason=route.heading,seedRoute=true,seedSlot=slot}
    local function free(m)
        return not held[m.id] and not m.completed and not m.completionUnverified
            and not (p.seedCarriers and p.seedCarriers[m.id] and m~=body)
            and (safety.flags(m,p) or m==body) and not (p.buildUnavailable and p.buildUnavailable[m.id])
            and not (p.buildAncestry and p.buildAncestry[m.id])
            and m.plus and (m.plus<=safety.effectiveMax(p)
                or m==body and p.buildAnchors and p.buildAnchors[m.id]==slot and safety.anchorEligible(m,p))
            and m.level and m.level>=1
    end
    local function train(m,size,nature)
        held[m.id]=true
        task.name,task.portraitKind,task.kind=db.species[m.kind].name,m.kind,m.kind
        task.uid,task.mode,task.threshold=m.id,"training",100
        task.seedSize,task.seedNature=size,nature
        task.action=require("training_items").parentAdvice(nil,m,task) or require("material_guidance").progress(m.level,100)
        task.reason="ID "..m.id
    end
    local picked=setmetatable({},{__index=route.picked})
    local sides={L=route.picked[step.left],R=route.picked[step.right]}
    local fixed
    if route.first==1 and route.spine[1] then
        for _,m in ipairs(route.candidates) do if m.id==body.id then fixed=m;break end end
        sides[route.transfer and "R" or "L"]=fixed
    end
    local function check(key,size,side)
        if type(key)~="string" then return end
        -- A matching species alone does not prove a useful founder. Test
        -- the measured adult in this exact position, including its sibling.
        local input=route.first..side
        local rejected,boost
        local nature=step[side=="L" and "leftNature" or "rightNature"] or "積極的"
        for _,m in ipairs(route.candidates) do
            if m.kind==key and not held[m.id] and route.allows(m,side) then
                if pulse then pulse() end
                local high,extra
                if fixed then
                    high,extra=firstPrice(routeKey,r,route,picked,route.transfer and m or fixed,route.transfer and fixed or m)
                else
                    picked[input]=m
                    high=select(2,require("build_seed_replay").range(routeKey,r,picked,route.cache))
                end
                if high and high<=r.high then
                    if not extra then
                        if fixed then route.prefer=m.id end
                        sides[side]=m
                        held[m.id]=true
                        return
                    end
                    boost=boost or m
                end
                picked[input]=nil
                rejected=true
            end
        end
        if boost then held[boost.id]=true;sides[side]=boost;return end
        local young
        for _,m in ipairs(pool) do
            if free(m) and route.allows(m,side) and m.level<100 and peak.catalogKey(m.kind,map)==key
                and (not young or m.level>young.level or m.level==young.level and m.id<young.id) then
                young=m
            end
        end
        if young then train(young,size,nature);sides[side]=young;return true end
        local id
        for k,entry in pairs(db.species) do if (entry.catalogId or peak.catalogKey(k,map))==key then id=k;break end end
        if not id then task.unavailable=true;return true end
        local name=db.species[id].name
        local traits=size.." · "..require("completed_compare").nature(nature)
        task.name,task.portraitKind,task.kind=name,id,id
        local sources=require("parent_sources")
        local source=sources.lookup(sources.context(db,raw,moleDlc),id)
        local words=require("build_guidance_text")()
        task.action=(rejected and require("build_seed_mode").words()[6] or words[3]).." · "..traits
        -- A source summary already contains a count for this one request.
        -- Merge physical demands first, then show the live remaining count.
        task.location=source and (source.recipe or source.location) or route.next
        task.recipe=source and source.recipe~=nil or not source
        task.seedInput,task.seedSize,task.seedReplace,task.seedNature=id,size,rejected,nature
        if rejected then task.reason=words[14] end
        return true
    end
    if body.level<100 then
        local i=require("build_seed_route").progress(p,slot,body,route.cache)
        if i then
            train(body,r.steps[i].size,r.steps[i].nature)
            task.seedTrainingStep=i
            task.location=tr("方案树","Plan tree").." · #"..i.." · "..task.reason
        else
            task.name,task.kind=db.species[body.kind].name,body.kind
            task.mode,task.uid,task.threshold="training",body.id,100
            task.action=tr("练到 %d 级","Train to level %d"):format(100)
        end
    else
        local young,i=require("build_seed_training").find(p,slot,route,pool,body,free,pulse)
        if young then
            train(young,r.steps[i].size,r.steps[i].nature)
            task.seedTrainingStep=i
            task.location=tr("方案树","Plan tree").." · #"..i.." · "..task.reason
        elseif fixed and not route.transfer then check(step.right,step.rightSize,"R")
        elseif not check(step.left,step.leftSize,"L") and not route.transfer then check(step.right,step.rightSize,"R") end
    end
    -- A reference from a different catalog cannot establish a usable
    -- next step. Leave the real offers to the ordinary material planner.
    if task.unavailable then return end
    if task.seedInput then task.mode="required"
    elseif task.threshold then task.reviewOnReady=true
    else
        local uid=sides.L and sides.L.id or body.id
        local parent=body
        for _,m in ipairs(pool) do if m.id==uid then parent=m;break end end
        task.uid,task.nextPair=parent.id,true
        task.name,task.kind=db.species[parent.kind].name,parent.kind
    end
    if task.uid and not task.seedTrainingStep then
        -- A recipe may contain a different adult than the trainee. Carry
        -- the exact opposite side, never infer its UID from the species.
        task.recipe=true
        if sides.L and sides.R and (sides.L.id==task.uid or sides.R.id==task.uid) then
            local function subject(m)
                for _,live in ipairs(pool) do
                    if live.id==m.id then
                        return ((db.species[live.kind] or {}).name or live.kind).." · ID "..live.id
                    end
                end
            end
            local left,right=subject(sides.L),subject(sides.R)
            if left and right and sides.L.id~=sides.R.id then
                task.mateUid=sides.L.id==task.uid and sides.R.id or sides.L.id
                task.location=left.." × "..right..(route.next:match(" → .*$") or "")
            end
        end
    end
    held[body.id]=true
    task.brief=task.name.." · "..task.action
    task.text=task.brief.."\n"..route.heading.."\n"..task.location
    if task.seedReplace then task.text=task.text.."\n"..task.reason end
    if task.seedInput and task.location~=route.next then task.text=task.text.."\n"..route.next end
    return task,held
end

local function soleCarriers(free,owners)
    local sole={}
    for _,m in ipairs(free) do
        if not owners[m.id] and not m.completed then
            for _,skill in ipairs(m.skills or {}) do
                local id=type(skill)=="table" and skill.id or skill
                if sole[id]==nil then sole[id]=m.id
                elseif sole[id]~=m.id then sole[id]=false end
            end
        end
    end
    return sole
end

-- Compare spare copies in the sibling's actual next step. A real adult
-- replaces its entire six-stat profile in the replay, including both
-- lineage targets. One scan-local cache is shared by all alternatives.
-- This is a tie-break only. It cannot reserve or authorize a donor.
local function donorOptions(p,slot,db,body,free,contested,pulse)
    local ref,key=band.reference(p,slot)
    if not ref or body.level~=100 or carrier(p,slot,{body})~=body then return end
    local pool={body}
    for _,m in ipairs(free) do pool[#pool+1]=m end
    local route=require("build_seed_route").plan(p,slot,db,pool,pulse,body)
    local i=route.first
    local step=ref.steps[i]
    local profiles,options={},{}
    for _,v in ipairs(route.candidates) do profiles[v.id]=v end
    local anchor=profiles[body.id]
    local function price(m,gap)
        if gap==false and m.level==100 and body.kind==p.builds[slot].species then
            local finish,cost=require("build_rework").freshFits(p,slot,body,m)
            if finish then return 0,cost end
        end
        local v=profiles[m.id]
        if route.used[m.id] then return 0 end
        local kind=peak.catalogKey(m.kind,p.buildFamilies)
        local side=kind==step.left and route.allows(m,"L") and "L"
            or not route.transfer and kind==step.right and route.allows(m,"R") and "R"
        if not side then return end
        -- A trainee saves a capture but its adult stats are still unknown.
        if m.level<100 then return 3 end
        if not v then return end
        local pick=setmetatable({},{__index=route.picked})
        local high,extra
        if i==1 and route.spine[i] then
            if not anchor then return end
            high,extra=firstPrice(key,ref,route,pick,route.transfer and v or anchor,route.transfer and anchor or v)
        else
            pick[i..side]=v
            high=select(2,require("build_seed_replay").range(key,ref,pick,route.cache))
        end
        if high and high<=ref.high then return extra and 2 or 1,high end
    end
    local training=setmetatable({minLevel=1},{__index=p})
    for _,m in ipairs(free) do
        if contested[m.kind] and safety.eligible(m,training) then
            if pulse then pulse() end
            local _,gap=safety.numericLimits(body,m,p)
            if not route.spine[i] or gap==false then
                local work,high=price(m,gap)
                -- Maximizing distinct supplied slots dominates all possible
                -- savings in work, training and seed cost across four slots.
                if work then options[m.id]=100000-work*1000+m.level-(high or 0)/16384 end
            end
        end
    end
    if next(options) then return options end
end

-- A side branch has no talent inheritance contract with another build.
-- Assign the best partial bodies together before looking for expendable
-- materials. Recompute from the current roster, never persist a UID.
function M.progress(p,raw,busy,blocked,done,registering,db,pulse)
    local owners,covered,jobs,free,anchors={},{},{},{},{}
    for _,slot in pairs(p.buildLocks or {}) do covered[slot]=true end
    for _,slot in pairs(p.buildAnchors or {}) do covered[slot]=true end
    for _,slot in pairs(p.seedCarriers or {}) do covered[slot]=true end
    local active=0
    for i=1,4 do
        local b=p.builds[i]
        if b and not (done and done[i]) and not (registering and registering[b.species]) then
            active=active+1
            if not covered[i] and not (p.buildBodies and p.buildBodies[i]) and not b.rework then
                jobs[#jobs+1]={slot=i,kind=b.species,skills=b.skills,owned={}}
            elseif not b.rework then
                anchors[i]=p.buildBodies and p.buildBodies[i] or false
            end
        end
    end
    if active<2 or #jobs==0 then return owners end
    for _,m in ipairs(raw.monsters) do
        local slot=p.seedCarriers and p.seedCarriers[m.id]
        if slot and anchors[slot]==false then anchors[slot]=m end
        if m.level and not busy[m.id] and not (blocked and blocked[m.id])
            and not (p.buildUnavailable and p.buildUnavailable[m.id])
            and not (p.buildAncestry and p.buildAncestry[m.id])
            and not (p.seedCarriers and p.seedCarriers[m.id])
            and not m.completionUnverified and safety.flags(m,p) then
            free[#free+1]=m
        end
    end
    local assignment=require("build_assignment")
    local function alternatives(initial)
        local donors,contested,exclusive={},{},{}
        local sole=soleCarriers(free,owners)
        for j,job in ipairs(jobs) do
            if initial[j] and assignment.coverage(job,initial[j])>0 then
                contested[job.kind]=true
                -- If this copy isn't the body, it will still be held for
                -- the missing talent below. Do not count it as a spare.
                local species=db.species[job.kind]
                for _,id in ipairs(job.skills) do
                    if sole[id] and species and id~=species.innate then exclusive[sole[id]]=true end
                end
            end
        end
        if next(contested) then
            local stock={}
            for _,m in ipairs(free) do if not exclusive[m.id] then stock[#stock+1]=m end end
            for i=1,4 do
                local body=anchors[i]
                if body and not busy[body.id] and not (blocked and blocked[body.id]) then
                    donors[#donors+1]=donorOptions(p,i,db,body,stock,contested,pulse)
                end
            end
        end
        return donors
    end
    local prior
    for slot,plan in pairs(p.buildFallback or {}) do
        prior=prior or {}
        for uid in pairs(plan.held or {}) do prior[uid]=slot end
    end
    local bodies=assignment.assignBodies(jobs,free,db and next(anchors) and alternatives,prior)
    for i,job in ipairs(jobs) do
        local m=bodies[i]
        if m and assignment.coverage(job,m)>0 then owners[m.id]=job.slot end
    end
    -- A sibling short of a talent may still propose a preparatory
    -- cross that discards the only donor for an existing partial body.
    -- Charge the last free copy, excluding the species' innate talent.
    if db and next(owners) then
        local sole=soleCarriers(free,owners)
        for i,job in ipairs(jobs) do
            local m=bodies[i]
            local species=db.species[job.kind]
            if m and owners[m.id]==job.slot and species then
                for _,id in ipairs(job.skills) do
                    local uid=sole[id]
                    if uid and not owners[uid] and id~=species.innate and not assignment.has(m,id) then
                        owners[uid]=job.slot
                    end
                end
            end
        end
    end
    return owners
end

function M.task(p,slot,db,raw,moleDlc,pool,pulse)
    local body=carrier(p,slot,pool)
    if not body then return end
    local route=require("build_seed_route").plan(p,slot,db,pool,pulse,body)
    if route then return request(p,slot,db,raw,moleDlc,pool,body,route,pulse) end
end

local function edges(scan,busy,slot,uid)
    local found={}
    local function collect(list)
        for i,e in ipairs(list or {}) do
            if i%256==0 then scan.input.pulse() end
            if (not uid or e.a==uid or e.b==uid) and not e.routeOnly and not busy[e.a] and not busy[e.b]
                and (not e.buildSlot or e.buildSlot==slot) then
                found[e.a]=found[e.a] or {}
                found[e.b]=found[e.b] or {}
                found[e.a][e.b],found[e.b][e.a]=e,e
            end
        end
    end
    collect(scan.input.pairs)
    collect(scan.buildExtras)
    return found
end

local function child(e,kind,map)
    for _,c in ipairs(e and e.children or {}) do
        if peak.catalogKey(c.species,map)==kind then return c end
    end
end

local function trial(scan,info,verify,slot,step,e,c,body)
    local p=scan.input.parentContext.policy
    local goal=p.builds[slot]
    local required={}
    if body.id==e.a or body.id==e.b then
        for _,id in ipairs(goal.skills) do required[id]=true end
        local claim=scan.claims and scan.claims[body.id]
        if claim then for id in pairs(claim.trees) do required[id]=true end end
    end
    local row={a=e.a,b=e.b,species=c.species,name=c.name,rank=c.rank,scoredEdge=e,
        buildSlot=slot,buildTarget=goal.species,buildRequired=required,buildFinal=false,seedStep=step}
    local a,b=scan.byId[e.a],scan.byId[e.b]
    if not (a and b and a.pairIdentity and b.pairIdentity and safety.validBuildGain(p,row,a,b)
        and safety.pair(a,b,safety.forRow(p,row),scan.input.parentContext.quota)) then return end
    local probe={table.unpack(info.rows)}
    probe[#probe+1]=row
    local restore=scan.input.savePreviews()
    local checked=verify(scan,probe)
    restore()
    if not checked or #checked~=#probe then return nil,nil,true end
    for _,r in ipairs(checked) do
        if r.a==row.a and r.b==row.b and r.buildSlot==slot and r.species==row.species then
            -- The carrier keeps all requested talents. As for any other
            -- build its reserve effects are priced in the shared F9 review.
            -- An optional donor-only preparation must not reduce reserves.
            if r.buildReserveLoss and not next(required) then return nil,r.buildReserveLoss end
            return row
        end
    end
end

-- A later slot must not borrow a ready final pair for a preparatory
-- branch. Protect one eligible pair per slot during this pass only. The
-- normal matcher still prices its talents, verifies it and runs F9.
function M.finalists(scan,done,busy,registering,rows,verify,progress)
    local raw,p=scan.raw,scan.input.parentContext.policy
    if scan.onlyPairs or scan.resume or not raw or not (raw.nativeRoster or scan.planningOnly and raw.itemRoster) or not raw.pairSession or not p.buildBodies then return end
    local active=0
    for i=1,4 do if p.builds[i] and not done[i] then active=active+1 end end
    if active<2 then return end
    local ready={}
    for slot=1,4 do
        local body,goal=p.buildBodies[slot],p.builds[slot]
        if body and goal and not done[slot] and not registering[goal.species] and not busy[body.id]
            and not ready[body.id] and body.level==100 and complete(goal,body) and band.reference(p,slot) then
            local best,price
            local byId=edges(scan,busy,slot,body.id)
            for id,e in pairs(byId[body.id] or {}) do
                local m=scan.byId[id]
                if m and m.level==100 and not ready[id] and not m.completed and not m.completionUnverified
                    and not (progress and progress[id] and progress[id]~=slot)
                    and not (p.seedCarriers and p.seedCarriers[id])
                    and not (p.buildUnavailable and p.buildUnavailable[id])
                    and not (p.buildAnchors and p.buildAnchors[id] and p.buildAnchors[id]~=slot)
                    and safety.flags(m,p) and child(e,peak.catalogKey(goal.species,p.buildFamilies),p.buildFamilies) then
                    local fits,cost=require("build_rework").freshFits(p,slot,body,m)
                    if fits and cost and (not price or cost<price or cost==price and id<best) then best,price=id,cost end
                end
            end
            if best then
                -- A species offer alone cannot prove the talents can be
                -- inherited. Check just the best candidate per active
                -- slot and roll back the speculative preview immediately.
                local e=byId[body.id][best]
                local c=child(e,peak.catalogKey(goal.species,p.buildFamilies),p.buildFamilies)
                local required,probe={},{table.unpack(rows)}
                for _,id in ipairs(goal.skills) do required[id]=true end
                probe[#probe+1]={a=e.a,b=e.b,species=c.species,name=c.name,rank=c.rank,
                    buildSlot=slot,buildTarget=goal.species,buildRequired=required,buildFinal=true}
                local restore=scan.input.savePreviews()
                local checked=verify(scan,probe)
                restore()
                if checked and #checked==#probe then ready[body.id],ready[best]=slot,slot end
            end
        end
    end
    return ready
end

-- A restricted recovery must reconstruct pending material assignments
-- from the live paddock without proposing any pair outside the journal.
function M.fallback(scan,slot,info,busy,skip)
    local input,raw=scan.input,scan.raw
    local ctx=input.parentContext
    local p=ctx.policy
    local reference,key=band.reference(p,slot)
    if not reference then return end
    local anchor=p.buildBodies and p.buildBodies[slot]
    local validClaim=require("reserve_materials").usableForBuild
    info.progress=info.progress or M.progress(p,raw,busy,ctx.blocked,nil,nil,scan.db,input.pulse)
    local pool={}
    for _,m in ipairs(raw.monsters) do
        if not (info.finalists and info.finalists[m.id] and info.finalists[m.id]~=slot)
            and not (info.progress[m.id] and info.progress[m.id]~=slot)
            and not (p.seedCarriers and p.seedCarriers[m.id] and p.seedCarriers[m.id]~=slot)
            and not (skip and skip[m.id]) and not busy[m.id] and not info.held[m.id] and not m.completed and not m.completionUnverified
            and not (ctx.blocked and ctx.blocked[m.id])
            and not (p.buildUnavailable and p.buildUnavailable[m.id])
            and not (p.buildAncestry and p.buildAncestry[m.id])
            and visible(m,p,anchor) then
            local claim=scan.claims and scan.claims[m.id]
            if validClaim(m,claim) then pool[#pool+1]=m end
        end
    end
    local body=carrier(p,slot,pool)
    if not body then return end
    local route=require("build_seed_route").plan(p,slot,scan.db,pool,input.pulse,body)
    local task,held=request(p,slot,scan.db,raw,scan.moleDlc,pool,body,route,input.pulse)
    if not task then return end
    scan.buildFallback=scan.buildFallback or {}
    scan.buildFallback[slot]=held
    return task,held,route,body,reference,key
end

local function rejected(scan,slot,info,busy,body,held)
    for id in pairs(held) do busy[id],info.held[id]=true,true end
    local report=require("build_receipts").rejection(scan.input.parentContext.policy.builds[slot],{body=body})
    report.held=held
    scan.buildReport[slot]=report
    return true
end

function M.apply(scan,slot,info,busy,verify,add,result,skip,retry)
    local input,raw=scan.input,scan.raw
    if scan.onlyPairs or scan.resume or not (raw.nativeRoster or scan.planningOnly and raw.itemRoster) or not raw.pairSession
        or input.maxPairs and #info.rows>=input.maxPairs then return end
    local task,held,route,body,reference,key=M.fallback(scan,slot,info,busy,skip)
    if not task then return end
    local p=input.parentContext.policy
    local goal,map,steps,i=p.builds[slot],p.buildFamilies,reference.steps,route.first
    local shortage,failed
    local function waitForStep()
        if shortage then
            local deficit=require("build_seed_reserve").task(shortage.loss,p,scan.db,raw,scan.moleDlc,i,shortage.a,shortage.b)
            -- Reprice an alternative branch if a convenient shortcut would
            -- spend protected talent copies. Preserve the carrier and do not
            -- leak any tentative holds into the next trial.
            if deficit and (not deficit.portraitKind or deficit.count>1 or deficit.seedAlternate)
                and (not skip or skip.depth<3) then
                local omit=skip or {depth=0}
                local removed=false
                for _,id in ipairs({shortage.a,shortage.b}) do
                    for _,s in ipairs(scan.byId[id].skills) do
                        if id~=body.id and (shortage.loss[s.id] or shortage.loss[safety.key(p,s.id)]) then
                            omit[id],removed=true,true
                        end
                    end
                end
                if removed then
                    omit.depth=omit.depth+1
                    if M.apply(scan,slot,info,busy,verify,add,result,omit,retry) then return true end
                end
            end
            task=deficit or task
        end
        for id in pairs(held) do busy[id],info.held[id]=true,true end
        local report={seedRoute=true,seedTask=task,held=held,body=body.id,status=task.brief,
            short=tr("方案树","Plan tree").." · #"..(task.seedTrainingStep or i),detail=task.text,note=task.text}
        if task.threshold then report.training={[task.uid]=task.threshold} end
        scan.buildReport[slot]=report
        return true
    end
    if body.level<100 then return waitForStep() end
    -- A shortcut is only a forecast. If the final matcher rejects every
    -- offer, it re-enters this slot once, using the then-current free pool
    -- and accepted rows. Never let the same projection short-circuit it.
    local function defer()
        info.deferredSteps=info.deferredSteps or {}
        info.deferredSteps[slot]={body=body.id,held=held,failed=failed}
    end
    if i==#steps then
        if not retry then return defer() end -- only the final matcher can authorize graduation
        if task.nextPair then return rejected(scan,slot,info,busy,body.id,held) end
        return waitForStep()
    end
    local s=steps[i]
    local byId=edges(scan,busy,slot)
    -- A real in-range final cross always wins over making new material.
    for id,e in pairs(not retry and byId[body.id] or {}) do
        local m=scan.byId[id]
        if not (info.progress[id] and info.progress[id]~=slot)
            and child(e,steps[#steps].kind,map) and require("build_rework").lineageFits(p,slot,body,m) then
            -- Include all joint birth rolls when deciding whether an
            -- explicit Zero build can keep its shorter native path.
            local traits=p.buildSeedMode=="strict" and setmetatable({buildSeedMode="best"},{__index=p}) or p
            local projection=require("build_inheritance").project(goal,body,m,traits,slot)
            if projection and projection.seedTotal<=reference.high then return defer() end
            -- Do not preempt an improving Zero-mode cross to scout
            -- a completely new tree. Normal checks still own that pair.
            if p.buildSeedMode=="strict" and i==1 and task.seedInput
                and require("build_condition").progress(p,slot,body,m) then return defer() end
        end
    end
    local notice=require("build_cycle").retryNotice(raw,p,slot,body)
    if notice then
        busy[body.id],info.held[body.id]=true,true
        scan.buildReport[slot]=notice
        return true
    end
    if task.seedTrainingStep then return waitForStep() end
    local function choices(value,side)
        if type(value)=="number" then return {route.picked[value]} end
        local o={}
        for _,m in ipairs(route.candidates) do
            if m.kind==value and not route.used[m.id] and route.allows(m,side) then
                if route.prefer==m.id then table.insert(o,1,m) else o[#o+1]=m end
            end
        end
        return o
    end
    local left,right=choices(s.left,"L"),choices(route.transfer and peak.catalogKey(body.kind,map) or s.right,"R")
    for _,a in ipairs(left) do for _,b in ipairs(right) do
        local e=byId[a.id] and byId[a.id][b.id]
        local c=child(e,s.kind,map)
        if c and a.id~=b.id and (route.spine[i]==true)==(a.id==body.id or b.id==body.id) then
            local pick=setmetatable({},{__index=route.picked})
            local replay=require("build_seed_replay")
            input.pulse()
            local high
            if i==1 and route.spine[1] then
                high=firstPrice(key,reference,route,pick,a,b)
            else
                if type(s.left)=="string" then pick[i.."L"]=a end
                if type(s.right)=="string" then pick[i.."R"]=b end
                high=select(2,replay.range(key,reference,pick,route.cache))
            end
            local row,loss,refused
            if high and high<=reference.high then row,loss,refused=trial(scan,info,verify,slot,i,e,c,body) end
            failed=failed or refused
            if loss and not shortage then shortage={loss=loss,a=e.a,b=e.b} end
            if row then
                add(row,e)
                local report=result(scan,row)
                report.seedRoute,report.held=true,{}
                local function keep(id)
                    if id~=e.a and id~=e.b then
                        busy[id],info.held[id],report.held[id]=true,true,true
                    end
                end
                keep(body.id)
                for id in pairs(route.used) do keep(id) end
                report.status=tr("本批准备材料","Preparing materials").." · #"..i
                report.detail=report.detail.."\n"..route.heading.."\n"..s.size.." · "..
                    require("completed_compare").nature(s.nature).." → Lv.100"
                report.note=report.detail
                scan.buildReport[slot]=report
                return true
            end
        end
    end end
    if not task.nextPair or shortage then return waitForStep() end
    if retry then return rejected(scan,slot,info,busy,body.id,held) end
    -- A staged rejection alone must not preempt an ordinary offer
    -- that still needs to go through the normal final matcher.
    if failed then return defer() end
end

function M.recover(scan,job,info,busy,verify,add,result)
    local slot=job.slot
    local step=info.deferredSteps[slot]
    info.deferredSteps[slot]=nil
    if job.row or not step then return end
    if step.failed then return rejected(scan,slot,info,busy,step.body,step.held) end
    if next(job.rejected) then
        return M.apply(scan,slot,info,busy,verify,add,result,nil,true)
    end
end
return M
