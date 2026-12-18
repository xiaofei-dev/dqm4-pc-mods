-- Owns a single read-only shopping list from a field request or preview.
-- Only plain plan data survives a map change. A new scan supersedes the
-- plan and cancels any suspended read before it can publish stale tasks.
local M={}
local plan,visible,due,overlay,reload
local notice,expires
local locale=require("synth_locale")
local party=require("scout_party")
local limits=require("scout_limit")
local builds=require("scout_builds")
local talents=require("scout_talents")
local decisions=require("decision_log")
local trace=require("task_diagnostics")
local chosen
local pendingRead
local reloadError

local function allSections(model)
    local notice=model.routeNotice
    return model.scoutClaims and model.scoutClaims.fullSections or notice and notice.scouting and notice.sections or {}
end

-- Keep the lightweight SCOUT read on the normal path. A blocked build
-- needs fresh stats when the body or a potential mate actually changes.
-- The values below are plain copies from the same inventory as the tasks.
local function pin(s,claims)
    party.pin(s,claims)
    s.itemAdvice=claims and claims.itemAdvice
    s.parentAdvice=claims and claims.parentAdvice
    s.stalled=claims and next(claims.stalled or {}) and claims.stalled or nil
    s.candidates,s.preparing,s.adjustments,s.materials=nil,nil,nil,nil
    for _,r in pairs(claims and claims.checkedBuilds or {}) do
        for _,uid in ipairs(r.materials or {}) do
            s.materials=s.materials or {}
            s.materials[uid]=true
        end
    end
    for _,section in ipairs(s.sections) do
        for _,row in ipairs(section.members or {}) do
            if row.adjustment then s.adjustments=true end
            if row.preparing then
                s.preparing=s.preparing or {}
                s.preparing[row.uid]=row
            end
        end
    end
    if not s.stalled then return end
    local previous={}
    for i,uid in pairs(s.route.previousBlocks or {}) do previous[i]=uid end
    for i,uid in pairs(s.stalled) do previous[i]=uid end
    s.route.previousBlocks=previous
    local policy=s.route.buildPolicy or s.route.scoutPolicy
    local peak=require("build_peak")
    local candidates,needs={},{}
    for _,m in ipairs(s.monsters) do
        local slot=(policy.buildAnchors or {})[m.id]
        if slot and s.stalled[slot]==m.id then
            local r=claims.checkedBuilds and claims.checkedBuilds[slot]
            if r and r.cross then
                local c=r.cross
                for _,id in pairs({m.id,c.donor,c.uid,c.via}) do s.watch[id]=true end
            elseif not policy.builds[slot].bridgeKind then
                needs[slot]=peak.complement(policy.builds[slot],m,policy.buildFamilies)
            end
        end
    end
    for _,m in ipairs(s.monsters) do
        candidates[m.id]=m
        if m.level and m.level<100 and not (m.completed or s.route.blocked[m.id] or s.assigned[m.id]) then
            for slot,need in pairs(needs) do
                if peak.fits(need,peak.branch(policy.builds[slot],m,policy.buildFamilies)) then
                    s.watch[m.id]=true
                    break
                end
            end
        end
    end
    s.candidates=candidates
end

function M.hide()
    pendingRead=nil
    if visible and overlay then overlay.close() end
    visible,due=nil,nil
    notice,expires=nil,nil
end

local function discard()
    M.hide()
    if overlay and overlay.forget then overlay.forget() end
    plan,reload,chosen,reloadError=nil,nil,nil,nil
end

function M.reset()
    discard()
    trace.reset()
end

-- Editing a goal need not be followed by another workshop search. Drop
-- the stale ledger immediately, then read once in a playable field. A
-- newer preview or an explicit refresh supersedes this pending read.
function M.invalidate()
    local retain=chosen
    discard()
    trace.invalidate()
    chosen=retain
    reload=true
end

function M.useDefault(show)
    M.hide()
    if show and not plan then reload=true end
end

function M.page(delta)
    if visible and plan and overlay and overlay.page(delta) then due=nil;return true end
    return false
end

function M.remember(p,model,moleDlc)
    discard()
    local search=p.search
    local raw=search.raw
    local buildPolicy=builds.policy(search)
    local goal=talents.goal(search)
    local route=search.wantedRoute or (buildPolicy or goal) and {goals={}}
    if not (route and route.goals and raw and raw.pairSession and raw.registered) then trace.reset("no_ledger");return end
    local targets=require("rare_route_status").targets(search)
    if not targets[1] and not buildPolicy and not goal then trace.reset("no_goals");return end
    chosen=goal
    local goals,rows,monsters,original={},{},{},{}
    if buildPolicy then goals[builds.target]={} end
    for _,id in ipairs(targets) do
        local v=route.goals[id]
        if v then
            goals[id]={manual=v.manual,blockers=v.blockers,needs=v.needs,unavailable=v.unavailable,
                branches=v.branches,blockedStep=v.blockedStep,unusableStock=v.unusableStock,
                reasons=v.reasons,training=v.training,minLevel=v.minLevel,gateTrainingById=v.gateTrainingById,missing=v.missing,
                recruit=v.recruit,feasibility=v.feasibility,state=v.state,held=v.held,unresolved=v.unresolved,
                shared=v.shared,forecastUid=v.forecastUid,finishedLineage=v.finishedLineage}
        end
    end
    for _,row in ipairs(p.rows or route.rows or {}) do
        rows[#rows+1]={a=row.a,b=row.b,species=row.species,wantedTarget=row.wantedTarget,wantedFinal=row.wantedFinal,
            buildSlot=row.buildSlot,seedStep=row.seedStep,skills=row.buildSlot and row.skills and {table.unpack(row.skills)}}
    end
    for _,m in ipairs(raw.monsters) do
        local trees,points={},{}
        for i,t in ipairs(m.skills or {}) do
            trees[i]=type(t)=="table" and t.id or t
            if type(t)=="table" then points[i]=t.points end
        end
        monsters[#monsters+1]={id=m.id,kind=m.kind,level=m.level,party=m.party,reserve=m.reserve,
            protected=m.protected,favorite=m.favorite,completed=m.completed,completionToken=m.completionToken,plus=m.plus,skills=trees,points=points,pairIdentity=m.pairIdentity,
            buildIdentity=m.buildIdentity,size=m.size,personality=m.personality,trainingNotice=m.trainingNotice,
            baseStats=m.baseStats and {table.unpack(m.baseStats)},
            parents=m.parents and {m.parents[1],m.parents[2]},
            grandparents=m.grandparents and {m.grandparents[1],m.grandparents[2],m.grandparents[3],m.grandparents[4]}}
        original[m.id]=m.kind
    end
    local sections=allSections(model)
    local claims=model.scoutClaims
    if (buildPolicy and not (claims and claims.builds)) or (goal and not claims) then
        -- A nonstandard preview can omit the guide. Build the same list
        -- without mutating its UI model or retaining its solver tables.
        local previous=claims or {}
        claims={owners={},incomplete=previous.incomplete,deferred=previous.deferred}
        for uid,owner in pairs(previous.owners or {}) do claims.owners[uid]=owner end
        sections={table.unpack(sections)}
        builds.append(raw,search.db,buildPolicy,route,rows,claims,sections,moleDlc,search.buildReport,search.index)
        talents.append(raw,search.db,buildPolicy or search.policy,goal,claims,sections,moleDlc)
    end
    plan={db=search.db,targets=targets,generation=search.prefsGeneration or route.generation,
        incomplete=claims and claims.incomplete,trackTalents=claims and claims.trackTalents,
        route={goals=goals,rows=rows,held=route.held,blocked=route.blocked or {},field=route.field,
            previousBlocks=route.previousBlocks,
            checkedBuilds=claims and claims.checkedBuilds,
            taskSlots=route.taskSlots,scoutPolicy=route.scoutPolicy or buildPolicy or search.policy or {},
            trackBuilds=buildPolicy~=nil,buildPolicy=buildPolicy,treeLocksByUid=route.treeLocksByUid,talentGoal=goal},
        session=raw.pairSession,original=original,monsters=monsters,pedigree=raw.pedigree,
        registered=raw.registered,language=locale.current(),moleDlc=moleDlc,
        sections=sections,deferred=claims and claims.deferred or limits.start(sections)}
    plan.carrierWatch=talents.watch(raw,search.db,buildPolicy or plan.route.scoutPolicy,goal,claims and claims.buildNeeds)
    pin(plan,claims)
    plan.traceSave=raw.saveKey
    trace.publish(plan,raw,route.field and "field" or "workshop",nil,nil,route.traceDropped)
end

local function refresh(s,registered,moleDlc,paid)
    local raw={monsters=s.monsters,pedigree=s.pedigree,registered=registered,pairSession=s.session}
    -- This plain snapshot has no bag. Keep this scan's resolved reminders
    -- through recipe updates. Translation needs one full read on return.
    if (s.itemAdvice or s.parentAdvice) and s.language~=locale.current() then s.recheck=true end
    local claims={paid=paid,savedAdvice=s.itemAdvice or {},savedParentAdvice=s.parentAdvice or {}}
    local sections=require("scout_tasks").sections(raw,s.db,s.activeTargets or s.targets,s.route,moleDlc,claims)
    for slot,r in pairs(s.route.checkedBuilds or {}) do
        if r.request then s.route.checkedBuilds[slot]=claims.checkedBuilds and claims.checkedBuilds[slot] end
    end
    s.trackTalents=claims.trackTalents
    s.carrierWatch=talents.watch(raw,s.db,s.route.buildPolicy or s.route.scoutPolicy,s.route.talentGoal,claims.buildNeeds)
    s.sections,s.registered,s.language,s.moleDlc=sections,registered,locale.current(),moleDlc
    if not paid then
        s.locations,s.groupOrder,s.rowOrder,s.paid=nil,nil,nil,nil
        s.deferred=limits.start(sections)
    end
    pin(s,claims)
end

M.checkedBuilds=require("build_receipts").checkedBuilds

-- Field F6 builds its task list before the native offers have been
-- checked. Only merge results from that same inventory generation.
function M.seedTasks(search,sameRoster)
    local s=plan
    if not (s and s.route.trackBuilds and search and search.raw and search.buildReport
        and search.raw.pairSession==s.session and s.generation==search.prefsGeneration
        and not s.recheck) then return end
    if sameRoster and (pendingRead or reload or not (s.route.field or s.stalled or s.materials)) then return end
    local checked=M.checkedBuilds(search,s.route,s.original)
    if checked then
        if sameRoster then
            -- A verified idle search supplies advice only. Use the existing
            -- sliced reader to price it and reject any intervening edit.
            -- Keep plain roster values, never the search or its handles.
            local raw=search.raw
            s.forecast={checked=checked,same=sameRoster,items=search.policy and search.policy.reworkItems,
                locks=search.policy and search.policy.blockedParents or {},
                raw={pairSession=raw.pairSession,saveKey=raw.saveKey,
                    registered=raw.registered,monsters=raw.monsters}}
            s.recheck=true
            notice,expires=nil,nil
            return true
        end
        s.route.checkedBuilds=checked
        refresh(s,s.registered,s.moleDlc)
        s.traceItems=nil
        trace.publish(s,search.raw,"checked")
        notice,expires=nil,nil
        return true
    end
end

-- Only a change to a previously expanded ingredient needs its lower
-- tiers redrawn. Keep the original scan, group order and pair decisions.
local function settleExpanded(s,live,delta)
    if not next(s.expanded) then return delta end
    local paid,changed={},false
    for id,n in pairs(s.expanded) do
        paid[id]=math.min(n,(delta.gained[id] or 0)+#(delta.low[id] or {}))
        if paid[id]~=((s.paid or {})[id] or 0) then changed=true end
    end
    if changed then
        local balance={}
        for id,n in pairs(paid) do balance[id]=n end
        refresh(s,s.registered,s.moleDlc,balance)
        s.paid=paid
        delta=party.compare(s,live)
    end
    return delta
end

-- Outstanding demand is relative to stock already accounted for by F6.
-- Sum shared species BEFORE subtracting additions. A sighting, party reorder
-- or reading the same ID twice must never pay for another parent.
function M.remaining(live,moleDlc,unlimited,fieldTick,probe)
    local s=plan
    if not (s and live and live.pairSession and live.monsters and live.registered) then return end
    if s.session~=live.pairSession then M.invalidate(); return end
    local delta=party.compare(s,live)
    if not delta then return end
    local active,previous={},s.activeTargets or s.targets
    for _,id in ipairs(s.targets) do if delta.active(id) then active[#active+1]=id end end
    if not active[1] and not s.route.trackBuilds and not s.route.talentGoal then
        trace.reset("targets_registered_or_obtained")
        M.reset()
        return
    end
    -- A caught intermediate can have its own training task. Rebuild its
    -- shared bill when a goal completes, before debiting any fresh copies.
    -- Otherwise the completed route still spends the surviving goal's stock.
    local changed=s.moleDlc~=moleDlc or s.language~=locale.current()
    local different=#active~=#previous
    for i,id in ipairs(active) do if previous[i]~=id then different=true end end
    if changed or different and (s.activeTargets or next(s.expanded)) then
        s.activeTargets=active
        refresh(s,changed and live.registered or s.registered,moleDlc)
        delta=party.compare(s,live)
        if not delta then return end
    end
    delta=settleExpanded(s,live,delta)
    if not delta then return end
    -- A newly available intermediate has no shopping row of its own.
    -- Price the alternative once per increase, even if we keep this plan.
    -- Unrelated catches and ordinary leaf tasks stay on the cheap path.
    local reprice=false
    if (fieldTick or unlimited) and s.intermediates then
        for id,previous in pairs(s.intermediates) do
            local count=(delta.gained[id] or 0)+#(delta.low[id] or {})
            if count>previous then reprice=true end
            s.intermediates[id]=count
        end
    end
    local gained,seen,levels=delta.gained,delta.seen,delta.levels
    -- Keep the original group order even if this scan's first item in a
    -- location disappears or an entire target has just been completed.
    if not s.groupOrder then
        s.groupOrder,s.rowOrder,s.groups,s.lines={},{},0,0
    end
    local order,byKind={},{}
    local function add(member,include)
        local key,place=limits.key(member),member.location or ""
        if not s.rowOrder[key] then s.lines=s.lines+1;s.rowOrder[key]=s.lines end
        if not s.groupOrder[place] then s.groups=s.groups+1;s.groupOrder[place]=s.groups end
        if not include then return end
        local row=byKind[key]
        if not row then
            -- The scrolling F6 list has room for both parents and the budget
            -- explanation. Keep only the compact action on the field HUD.
            row={name=member.name,location=unlimited and member.blockedDetail or member.location,kind=member.kind,count=0,
                replacement=member.replacement,portraitKind=member.portraitKind,reviewOnReady=member.reviewOnReady,
                preparing=member.preparing,checkSlot=member.checkSlot,nextPair=member.nextPair,
                seedSlot=member.seedSlot,seedRoute=member.seedRoute,seedFinish=member.seedFinish,adjustment=member.adjustment,
                buildSlot=member.buildSlot,subjectName=member.subjectName,mateName=member.mateName,archived=member.archived,
                retryNotice=member.retryNotice,seedRejected=member.seedRejected,seedLimit=member.seedLimit,verifiedPair=member.verifiedPair,
                recipe=member.recipe,itemDetail=member.itemDetail,inherited=member.inherited,
                seedInput=member.seedInput,seedSize=member.seedSize,seedNature=member.seedNature,
                seedTrainingStep=member.seedTrainingStep,eggTalents=member.eggTalents,giftSource=member.giftSource,
                mole=member.mole,grade=member.grade,familyName=member.familyName,
                mode=member.mode,action=member.action,reason=member.reason,
                partyCount=member.partyCount,groupOrder=s.groupOrder[place],order=s.rowOrder[key],
                uid=member.uid,mateUid=member.mateUid,threshold=member.threshold,estimated=member.estimated,trainingTarget=member.trainingTarget,
                family=member.family,familyKeys=member.familyKeys,rank=member.rank}
            byKind[key]=row
            order[#order+1]=row
        end
        limits.mergeSlots(row,member)
        row.count=row.count+member.count
    end
    for _,section in ipairs(s.sections) do
        for _,member in ipairs(section.members or {}) do add(member,section.buildTasks or section.talentTasks or delta.active(section.portraitKind)) end
    end
    party.promote(s,delta,order,add)
    -- A new recruit is one individual even when several goals could use
    -- it. Satisfy exact recipes, then ranked slots, then any family slots.
    -- Keep the display order stable regardless of the order of recruitment.
    local function recruit(row,m,slot,name)
        -- Ordinary parent eligibility is not a route's growth target. The
        -- next full ledger verifies the UID and reprices all alternatives.
        s.recheck=true
        local fresh={{mode="training",uid=m.id,kind=m.kind,name=row.name,subjectName=row.name,count=1,
            slotCounts=slot and {[slot]=1},slotNames=slot and {[slot]=name},
            seedRoute=true,seedSlot=slot,seedSize=row.seedSize,seedNature=row.seedNature,
            threshold=100,reviewOnReady=true,location="",action=locale.keys("F6")}}
        require("material_guidance").decorate(live,fresh,{},s.route.buildPolicy)
        add(fresh[1],true)
    end
    local function credit(row,id)
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
        local n=math.min(row.count,gained[id] or 0)
        if row.seedInput and n>0 then
            s.recheck=true
            local arrivals=delta.arrivals and delta.arrivals[id] or {}
            for i=gained[id],gained[id]-n+1,-1 do
                local m=seen[arrivals[i]]
                local slot=row.seedSlot
                local name=slot and row.slotNames and row.slotNames[slot]
                limits.reduce(row,1)
                if m and m.level and m.level>=s.minimum and m.level<100 then recruit(row,m,slot,name) end
            end
        elseif n>0 then limits.reduce(row,n) end
        if n>0 then gained[id]=gained[id]-n end
        local young=delta.low[id]
        while young and #young>0 and row.count>0 do
            local m=table.remove(young)
            local seed,names=row.seedSlot,row.slotNames
            local first=seed
            if not first and row.slotCounts then
                for i=1,4 do if row.slotCounts[i] then first=i;break end end
            end
            local name=names and names[first]
            local slot=limits.reduce(row,1)
            if row.seedInput then recruit(row,seen[m.uid],slot or seed,name)
            else
                add({name=s.db.species[id].name,kind=id,uid=m.uid,count=1,mode="training",location="",
                    slotCounts=slot and {[slot]=1},slotNames=slot and {[slot]=name},
                    threshold=s.minimum,action=locale.t("练到 %d 级","Train to level %d"):format(s.minimum),
                    reason="Lv."..m.level},true)
            end
        end
    end
    for id,n in pairs(s.paid or {}) do credit({count=n},id) end
    for id in pairs(delta.lost) do
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
    end
    for _,member in ipairs(party.replace(s,delta,live)) do add(member,true) end
    table.sort(order,function(a,b) return a.order<b.order end)
    local ranked,open,oneOf,optional={},{},{},{}
    local training,partyHold,pendingSlots={},{},{}
    for _,row in ipairs(order) do
        if row.checkSlot and (not levels[row.uid] or levels[row.uid]<row.threshold) then
            pendingSlots[row.checkSlot]=true
        end
    end
    for uid,member in pairs(s.preparing or {}) do
        local m=seen[uid]
        if not m or not m.level or m.level<member.threshold then training[member.preparing]=true end
        if m and (m.party or m.reserve) and s.route.buildPolicy.protectTeam~=false then
            partyHold[member.preparing]=true
        end
    end
    for _,row in ipairs(order) do
        if row.mode=="training" then
            local level=levels[row.uid]
            if not seen[row.uid] or seen[row.uid].kind~=row.kind
                or row.mateUid and (not seen[row.mateUid] or seen[row.mateUid].kind~=s.original[row.mateUid]) then
                row.count=0
                if row.slotCounts then s.recheck=true end
            elseif delta.blocked[row.uid] then row.count=0
            elseif level and level>=row.threshold then
                row.count=0
                -- At an estimate, read the actual stats before retiring the training hold.
                if row.preparing and partyHold[row.preparing] then
                    local m=seen[row.uid]
                    if m.party or m.reserve then
                        row.count,row.mode,row.action,row.reason=1,"build",require("build_guidance_text")()[15],"Lv."..level
                    end
                elseif row.estimated or row.reviewOnReady or row.preparing and not training[row.preparing]
                    or row.checkSlot and not pendingSlots[row.checkSlot] then
                    s.recheck=true
                end
            elseif level then row.reason="Lv."..level end
        elseif row.mode=="optional" then optional[#optional+1]=row
        elseif row.mode=="build" and not row.uid and (row.retryNotice or row.seedRejected or row.seedLimit) then
            -- A terminal or rejected route has no authorized material.
        elseif row.mode=="build" then
            -- Locked graduates can train in the party or as favorites.
            -- Keep the task tied to the original UID, even for duplicates.
            local level=levels[row.uid]
            if not seen[row.uid] or seen[row.uid].kind~=row.kind or
                row.mateUid and (not seen[row.mateUid] or seen[row.mateUid].kind~=s.original[row.mateUid]) then
                row.count=0
                s.recheck=true
            elseif row.replacement and partyHold[row.uid] and not training[row.uid] then
                row.action=require("build_guidance_text")()[15]
            elseif level and not row.adjustment and not row.replacement and not row.nextPair then row.reason="Lv."..level end
        elseif row.mode=="talent" then -- One species cannot pay for a talent.
        elseif not row.family then credit(row,row.kind)
        elseif row.rank then ranked[#ranked+1]=row
        elseif row.familyKeys and #row.familyKeys>1 then oneOf[#oneOf+1]=row
        else open[#open+1]=row end
    end
    if ranked[1] or open[1] or oneOf[1] or optional[1] then
        s.domains=s.domains or {}
        local graph=require("species_route_graph").build(s.db)
        local membersOf=require("scout_path").members
        for _,group in ipairs({ranked,open,oneOf,optional}) do
            for _,row in ipairs(group) do
                local members=s.domains[row.kind]
                if not members and row.familyKeys then
                    members={}
                    for _,key in ipairs(row.familyKeys) do
                        for _,id in ipairs(membersOf(graph,"\0f"..key..":*")) do
                            members[#members+1]=id
                        end
                    end
                end
                members=members or (row.family and membersOf(graph,row.kind) or {row.kind})
                s.domains[row.kind]=members
                for _,id in ipairs(members) do
                    credit(row,id)
                    if row.count==0 then break end
                end
            end
        end
    end
    -- A field forecast may replace a trainee after paying the other goals.
    -- A simultaneous party swap can change ancestry without changing counts.
    -- The fresh walk still checks lineage, explicit holds and route locks.
    if fieldTick and s.trainingSpare then
        local arrivals={}
        for uid,id in pairs(delta.adults) do
            if s.trainingAdults[uid]~=id then arrivals[id]=true end
        end
        s.trainingAdults=delta.adults
        for id,previous in pairs(s.trainingSpare) do
            for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
            local n=(gained[id] or 0)+(delta.free[id] or 0)
            if n>previous or (n>0 and arrivals[id]) then reprice=true end
            s.trainingSpare[id]=n
        end
    end
    local items,adjusting={},{}
    local prior=s.traceItems
    for _,row in ipairs(order) do
        if row.count>0 and row.uid and row.adjustment then adjusting[row.uid]=true end
    end
    for _,row in ipairs(order) do
        if row.count>0 and not (row.mode=="training" and adjusting[row.uid]) then
            local task=row.mode=="talent" or row.mode=="build" or row.mode=="gift"
            if not task then party.label(delta,row) end
            if moleDlc and row.mode~="training" and not task and not row.family and live.registered[row.kind] and not s.registered[row.kind] then
                s.locations=s.locations or {}
                if s.locations[row.kind]==nil then
                    local where,item=require("wanted_view").recruitLocation(s.db,live.registered,row.kind)
                    s.locations[row.kind]=item or (where and {location=where}) or false
                end
                local loc=s.locations[row.kind]
                if loc then row.location,row.mole,row.grade,row.familyName=loc.location,loc.mole,loc.grade,loc.familyName end
            end
            items[#items+1]=row
            -- Compare scalar fields in the existing pass. An unchanged HUD
            -- does no diagnostic walks, formatting or output.
            if prior then
                local old=prior[#items]
                if not old or row.order~=old.order or row.count~=old.count or row.mode~=old.mode
                    or row.action~=old.action or row.mateUid~=old.mateUid or row.uid~=old.uid
                    or row.threshold~=old.threshold or row.seedSlot~=old.seedSlot or row.seedFinish~=old.seedFinish
                    or row.nextPair~=old.nextPair then prior=nil end
            end
        end
    end
    if not probe and not s.recheck and not (fieldTick and reprice) and (not prior or #prior~=#items) then
        s.traceItems=items
        trace.publish(s,live,"ledger",items,delta)
    end
    if items[1] then
        if fieldTick and reprice then s.reprice=true end
        local hud=unlimited and {items=items} or limits.hud(s,items)
        hud.title=require("field_planner").title()
        return hud
    end
    -- A completed list goes dormant. Its last available parent may
    -- move to the party a minute later. Legacy snapshots cannot tell.
    if not delta.flags and s.sections[1] and not s.recheck then M.reset() end
end

-- A field-only forecast cannot disprove a checked pairing or a talent
-- conflict. Reconcile catches, levels and party moves on that same tree.
-- A real birth, a different individual, a changed rule or an explicit lock
-- invalidates its original assignments and needs a fresh inventory walk.
local function compatible(search,locks,moleDlc,claims)
    local s,raw,route=plan,search.raw,search.wantedRoute
    if not s or s.recheck or s.incomplete or s.session~=raw.pairSession
        or s.generation~=route.generation or s.moleDlc~=moleDlc or s.language~=locale.current()
        or s.route.trackBuilds~=(builds.policy(search)~=nil)
        or #s.targets~=#search.wanted then return end
    if s.route.trackBuilds and not require("rework_inventory").same(
        s.route.buildPolicy.reworkItems,search.policy.reworkItems) then return end
    -- The standalone talent and quantity can change without changing the
    -- saved preferences or the ranch. The older, shorter list cannot win.
    local previous,current=s.route.talentGoal or {},search.talentGoal or {}
    if previous.target~=current.target or previous.copies~=current.copies then return end
    for _,id in ipairs(s.targets) do if not route.goals[id] then return end end
    for id in pairs(s.registered) do if not raw.registered[id] then return end end
    local by={}
    for _,m in ipairs(raw.monsters) do
        if (s.route.trackBuilds or s.route.talentGoal) and not s.original[m.id] then return end
        -- The workshop records explicit locks separately from the + cap.
        if locks[m.id]~=s.route.blocked[m.id] or not s.original[m.id] and route.blocked[m.id] then return end
        by[m.id]=m
    end
    -- Buying an item can leave every UID, level and task count unchanged.
    -- A full refresh must replace the old purchase prompt even on a tie.
    local parents=claims and claims.parentAdvice
    for uid in pairs(parents or {}) do
        if not (s.parentAdvice and s.parentAdvice[uid]) then return end
    end
    for uid,note in pairs(s.parentAdvice or {}) do
        local current=parents and parents[uid]
        if not claims and by[uid] then
            local brief,detail=require("training_items").parentAdvice(raw,by[uid],note.task,search.policy)
            current={brief=brief,detail=detail or brief}
        end
        if not current or current.brief~=note.brief or current.detail~=note.detail then return end
    end
    local currentItems=claims and claims.itemAdvice
    for uid in pairs(currentItems or {}) do
        if not (s.itemAdvice and s.itemAdvice[uid]) then return end
    end
    for uid,note in pairs(s.itemAdvice or {}) do
        local nextNote=currentItems and currentItems[uid]
        if not claims and by[uid] then
            -- The workshop shortcut has no newly computed field list.
            local brief,detail=require("training_items").advice(raw,by[uid],search.policy)
            nextNote={brief=brief,detail=detail or brief}
        end
        if not nextNote or nextNote.brief~=note.brief or nextNote.detail~=note.detail then return end
    end
    local conditioning={}
    for _,r in pairs(s.route.checkedBuilds or {}) do
        local pair=r.condition or r.replacement or r.checkedPair
        if pair then conditioning[pair.a],conditioning[pair.b]=true,true end
    end
    for _,old in ipairs(s.monsters) do
        local m=by[old.id]
        if not m or m.kind~=old.kind or m.completed~=old.completed or m.completionToken~=old.completionToken
            or m.pairIdentity~=old.pairIdentity
            or m.plus~=old.plus or m.level<old.level then return end
        if s.route.trackBuilds then
            if old.buildIdentity~=m.buildIdentity or old.personality~=m.personality or old.size~=m.size then return end
            local policy=s.route.buildPolicy
            local seedParent=policy and policy.buildSeedMode and policy.buildSeedMode~="ignore"
                and (s.partners[m.id] or (policy.buildAnchors or {})[m.id])
            local candidate=s.candidates and s.candidates[m.id] or s.materials and s.materials[m.id]
            if conditioning[m.id] or seedParent or candidate or policy and (policy.buildLocks or {})[m.id] then
                if (seedParent or candidate) and m.level~=old.level then return end
                if candidate and (m.party~=old.party or m.reserve~=old.reserve or m.favorite~=old.favorite) then return end
                if (m.level==100)~=(old.level==100) then return end
                for i=1,6 do if (m.baseStats or {})[i]~=(old.baseStats or {})[i] then return end end
            end
            for _,key in ipairs({"parents","grandparents"}) do
                local a,b=old[key],m[key]
                if (not a)~=(not b) then return end
                if a then for i=1,4 do if a[i]~=b[i] then return end end end
            end
        end
        if #old.skills~=#(m.skills or {}) then return end
        for i,t in ipairs(m.skills or {}) do
            local tree,points=t,nil
            if type(t)=="table" then tree,points=t.id,t.points end
            if tree~=old.skills[i] or points~=old.points[i] then return end
        end
        if talents.changed(s.carrierWatch,m,s.route.buildPolicy or s.route.scoutPolicy) then return end
        if s.route.field and (m.party~=old.party or m.reserve~=old.reserve or m.favorite~=old.favorite) then return end
    end
    return true
end

local function cost(items)
    local n,training=0,0
    for _,r in ipairs(items or {}) do
        if r.mode=="training" or r.mode=="build" or r.mode=="talent" or r.mode=="gift" then
            training=training+r.count
        else n=n+r.count end
    end
    return n,training
end

local function keepWorkshop(search,locks,moleDlc)
    local s=plan
    if not s or s.route.field or not compatible(search,locks,moleDlc) then return end
    local due=M.remaining(search.raw,moleDlc,true,nil,true)
    if plan~=s or s.recheck then return end
    if due then limits.hud(s,due.items,true) end
    local n,t=cost(due and due.items)
    return n+t
end

local function sameValues(a,b,n)
    if not a or not b then return a==b end
    for i=1,n do if a[i]~=b[i] then return false end end
    return true
end

local function sameLocks(a,b)
    for uid in pairs(a) do if not b[uid] then return false end end
    for uid in pairs(b) do if not a[uid] then return false end end
    return true
end

-- Reprice a failed pair on the new ranch, without cancelling a different
-- slot's verified training plan. Neither an invalidated UID nor a rejected
-- combination is ever carried over as a new reservation.
local function carry(search,locks)
    local s,raw,route=plan,search.raw,search.wantedRoute
    if not (s and s.session==raw.pairSession and s.generation==route.generation) then return end
    route.previousBlocks=s.route.previousBlocks
    local forecast=s.forecast
    if forecast and sameLocks(forecast.locks,locks)
        and require("rework_inventory").same(forecast.items,search.policy.reworkItems)
        and forecast.same(forecast.raw,raw) then
        route.checkedBuilds=forecast.checked
        return
    end
    if not s.route.checkedBuilds then return end
    local sameStock=not s.route.trackBuilds or require("rework_inventory").same(
        s.route.buildPolicy.reworkItems,search.policy.reworkItems)
    local checked,by={},{}
    for _,m in ipairs(raw.monsters) do by[m.id]=m end
    local baseline=s.candidates
    if not baseline then
        baseline={}
        for _,m in ipairs(s.monsters) do baseline[m.id]=m end
    end
    local function unchanged(uid,i)
        local m,old=by[uid],baseline[uid]
        local owner=(search.policy.buildAnchors or {})[uid]
        if not (m and old) then return false,"parent_missing" end
        if #old.skills~=#(m.skills or {}) then return false,"talents_changed" end
        for j,t in ipairs(m.skills or {}) do
            if old.skills[j]~=(type(t)=="table" and t.id or t)
                or type(t)=="table" and old.points[j]~=t.points then return false,"talents_changed" end
        end
        if locks[uid] then return false,"parent_held" end
        if owner~=i and route.blocked[uid] then return false,"parent_blocked" end
        if m.level~=old.level then return false,"parent_level_changed" end
        if m.party~=old.party or m.reserve~=old.reserve or m.favorite~=old.favorite then
            return false,"parent_flags_changed"
        end
        return m.kind==old.kind and m.pairIdentity==old.pairIdentity and m.buildIdentity==old.buildIdentity
            and m.plus==old.plus and m.completed==old.completed
            and m.completionToken==old.completionToken and m.size==old.size and m.personality==old.personality
            and sameValues(m.baseStats,old.baseStats,6) and sameValues(m.parents,old.parents,2)
            and sameValues(m.grandparents,old.grandparents,4)
    end
    for i,r in pairs(s.route.checkedBuilds) do
        local pair=r.condition or r.replacement or r.checkedPair
        -- Buying a book does not revoke a native child offer. Carry only
        -- its two unchanged parents across a stock change. scout_builds
        -- checks eligibility and prices the finish against the new bag.
        if r.materials and (sameStock or r.finish) then
            local valid=search.policy.builds[i] and search.policy.builds[i].fresh==r.request
            local failed,reason
            for _,uid in ipairs(r.materials) do
                local same,why=unchanged(uid,i)
                if not same then failed,reason,valid=uid,why,false;break end
            end
            if not valid and r.finish and decisions.enabled() then
                -- This forecast could still be abandoned. Report its reason
                -- only if a new ledger actually supersedes the old pair.
                route.traceDropped=route.traceDropped or {}
                route.traceDropped[i]={uid=failed,reason=reason or (failed and "parent_changed" or "request_changed")}
            end
            if valid then checked[i]=r end
        elseif sameStock and pair and (s.stalled or r.training) and not pair.blocked
            and unchanged(pair.a,i) and unchanged(pair.b,i) then checked[i]=r end
    end
    route.checkedBuilds=checked
end

-- Compare costs only between field forecasts. A fresh workshop preview
-- always supersedes both, including its paid ingredients and locked slots.
local function retained(search,model,moleDlc,automatic)
    local s=plan
    if not s or not s.route.field or not model.routeNotice.sections[1]
        or not compatible(search,search.wantedRoute.blocked,moleDlc,model.scoutClaims) then return end
    local due=M.remaining(search.raw,moleDlc,true,nil,true)
    if plan~=s or s.recheck then return end
    local a,b=cost(due and due.items)
    local c,d=0,0
    for _,section in ipairs(allSections(model)) do
        local n,t=cost(section.members)
        c,d=c+n,d+t
    end
    local keep=a<c or a==c and b<=d
    decisions.emit("forecast","oldCatch",a,"newCatch",c,"oldWork",b,"newWork",d,
        "kept",keep,"reason",a~=c and "fewer_catches" or b~=d and "less_training" or "retain_tie")
    if keep then
        -- Repricing uses the full ledger. Only an explicit refresh after
        -- finishing the current catches starts a new hundred on a tie.
        if due and not automatic then limits.hud(s,due.items,true) end
        return a+b
    end
end

-- Only the Hub setting controls visibility. F6 still computes a full ledger
-- for the planner while the HUD is hidden. A toggle retains its progress.
function M.command(action,show,prefs,reserve,journal,db,moleDlc,log,options)
    pendingRead=nil
    if action=="toggle" and not show then return M.hide() end
    reload=nil
    due=nil
    if action=="toggle" and plan then
        plan.justShown=true
        return
    end
    if options and options.setGoal then chosen=options.goal end
    local ok,p,model=pcall(require("scout_tasks").read,prefs,reserve,journal,db,moleDlc,keepWorkshop,chosen,options and options.raw,nil,nil,carry)
    if not ok then
        log("field task refresh: "..tostring(p))
        notice=locale.t("牧场数据暂不可用，请稍后重试。","Paddock data unavailable. Please try again shortly.")
    elseif not p then
        M.reset()
        notice=model
    else
        local count=model.workshopCount or retained(p.search,model,moleDlc)
        local kept=count~=nil
        if not kept then
            M.remember(p,model,moleDlc)
            count=0
            for _,section in ipairs(allSections(model)) do
                for _,r in ipairs(section.members or {}) do count=count+r.count end
            end
        end
        log(("field tasks refreshed targets=%d remaining=%d retained=%s source=%s"):format(
            #p.search.wanted,count,tostring(kept),model.workshopCount and "workshop" or "field"))
        expires=nil
        notice=count==0 and locale.t("暂无抓怪或练级任务。","No scouting or training tasks right now.") or nil
        if plan and count>0 then plan.refreshed=os.time()+2 end
    end
    if notice then expires=os.time()+3 end
    return ok and p~=nil,notice
end

-- The old checklist charged the parents, not the resulting child. Rebase
-- once after the last confirmed birth, including a partially stopped batch.
-- Do not read the field roster during the animation or keep a world handle.
function M.born()
    pendingRead=nil
    if plan then plan.recheck=true end
end

-- Only automatic HUD refreshes can span callbacks. The foreground command,
-- the F6 pairing ledger and the batch proof always use their own fresh reads.
-- Keep no controller, widget or world reference in the suspended worker.
function M.refreshing() return pendingRead~=nil end

local function startRead(prefs,reserve,journal,db,dlc,goal)
    local job={dlc=dlc,language=locale.current()}
    local function pulse()
        if os.clock()>=job.deadline then coroutine.yield() end
    end
    -- UE4SS only associates its own callback Lua state with this mod.
    -- Suspend for the one native table lookup. Resume with plain Lua data.
    local function loadSpecies() return coroutine.yield("species") end
    job.worker=coroutine.create(function()
        return require("scout_tasks").read(prefs,reserve,journal,db,dlc,nil,goal,nil,pulse,loadSpecies,carry)
    end)
    return job
end

local function advance(owner,prefs,reserve,journal,db,dlc,reads)
    local roster=require("roster")
    if not reads or not roster.taskCurrent then
        return require("scout_tasks").read(prefs,reserve,journal,db,dlc,nil,chosen,nil,nil,nil,carry)
    end
    reads.busy=true
    local world=owner:GetWorld()
    if not world or not world:IsValid() then return nil,nil,"retry" end
    local wid,uid=world:GetAddress(),owner:GetAddress()
    local job=pendingRead
    if not job then
        job=startRead(prefs,reserve,journal,db,dlc,chosen)
        job.world,job.owner=wid,uid
        pendingRead=job
        -- Leave the callback that first noticed an inventory change free
        -- of full roster parsing and task construction.
        return nil,nil,"wait"
    end
    if job.world~=wid or job.owner~=uid or dlc~=job.dlc or job.language~=locale.current() then
        return nil,nil,"retry"
    end
    if job.worker then
        if job.wantSpecies then
            job.catalog=require("catalog").speciesOnly()
            job.wantSpecies=nil
            return nil,nil,"wait"
        end
        job.deadline=os.clock()+0.0015
        local ok,p,model,token,generation=coroutine.resume(job.worker,job.catalog)
        job.catalog=nil
        job.wantSpecies=p=="species"
        if not ok then error(p) end
        if coroutine.status(job.worker)~="dead" then return nil,nil,"wait" end
        if not p then pendingRead=nil; return nil,model end
        job.worker=nil
        job.p,job.model,job.token,job.generation=p,model,token,generation
        return nil,nil,"wait"
    end
    pendingRead=nil
    -- A capture, manual team edit or save switch can occur mid-refresh.
    -- Never publish a result computed against another inventory.
    local fresh=prefs:read()
    if not fresh or fresh.generation~=job.generation or not roster.taskCurrent(job.token) then
        return nil,nil,"retry"
    end
    return job.p,job.model
end

local function changedCandidate(s,m)
    local old=s.candidates and s.candidates[m.id]
    if not old then return false end
    -- SCOUT3 supplies flags and watched levels. A full preview or an
    -- inventory-backed poll can also see stat edits at the same level.
    local trainee=s.preparing and s.preparing[m.id]
    return not trainee and m.level and m.level~=old.level
        or m.favorite~=nil and old.favorite~=m.favorite
        or not trainee and m.party~=nil and old.party~=m.party
        or not trainee and m.reserve~=nil and old.reserve~=m.reserve
        or m.plus and m.plus~=old.plus
        or m.buildIdentity and m.buildIdentity~=old.buildIdentity
        or m.pairIdentity and m.pairIdentity~=old.pairIdentity
        or not trainee and m.baseStats and not sameValues(old.baseStats,m.baseStats,6)
        or m.parents and not sameValues(old.parents,m.parents,2)
        or m.grandparents and not sameValues(old.grandparents,m.grandparents,4)
end

local function fieldPaused(helpers,owner)
    -- The game can keep the same field pawn when opening its item menu.
    local game=helpers.GetGameplayStatics()
    return game and game:IsValid() and game:IsGamePaused(owner)
end

local function sample(moleDlc,hubVisible,position,prefs,reserve,journal,reads)
    local helpers=require("UEHelpers")
    local owner=helpers.GetPlayerController()
    local unavailable=not (owner and owner:IsValid() and require("game_language").inField(helpers,owner))
        or hubVisible(true,owner)
    if not unavailable and plan and (plan.adjustments or plan.materials) and helpers.GetGameplayStatics then
        local ok,paused=pcall(fieldPaused,helpers,owner)
        unavailable=ok and paused
    end
    if unavailable then
        -- Manual items can change a capped parent's stats without a level
        -- or UID change. Verify once on return, never on a polling timer.
        if plan and (plan.adjustments or plan.materials or plan.stalled and not plan.preparing) then
            plan.forecast=nil
            plan.recheck=true
        end
        return
    end
    local model
    if reload then
        local p,fresh,state=advance(owner,prefs,reserve,journal,nil,moleDlc,reads)
        if state then return state end
        if not p then M.reset();return end
        M.remember(p,fresh,moleDlc)
        if not plan then return end
        model=M.remaining(p.search.raw,moleDlc)
    elseif notice then model={status=notice}
    else
        local live
        local report=plan.justShown
        if not pendingRead then live=require("roster").scoutSnapshot(plan.watch,reads) end
        -- A field sample has IDs and species but no secondary talents or
        -- ancestry. Read those once per changed roster, not once per tick.
        -- Replacing one copy with another can leave the total unchanged.
        if (plan.route.trackBuilds or plan.route.talentGoal or plan.trackTalents) and live and not plan.recheck then
            if #live.monsters~=#plan.monsters then plan.recheck=true end
            local locks=plan.route.buildPolicy and plan.route.buildPolicy.buildLocks
            if locks and next(locks) then
                local trained={}
                for _,m in ipairs(plan.monsters) do if locks[m.id] and m.level<100 then trained[m.id]=true end end
                for _,m in ipairs(live.monsters) do if trained[m.id] and m.level==100 then plan.recheck=true;break end end
            end
            local policy=plan.route.buildPolicy or plan.route.scoutPolicy
            for _,m in ipairs(live.monsters) do
                if plan.original[m.id]~=m.kind or plan.stalled and changedCandidate(plan,m)
                    or plan.materials and plan.materials[m.id] and
                        (m.favorite and policy.protectFavorite~=false
                            or (m.party or m.reserve) and policy.protectTeam~=false)
                    or not (plan.preparing and plan.preparing[m.id]) and talents.changed(plan.carrierWatch,m,policy)
                    or plan.partners[m.id] and m.favorite and policy.protectFavorite~=false
                        and not (policy.buildAnchors or {})[m.id] then
                    plan.recheck=true;break
                end
            end
        end
        if not pendingRead and not plan.recheck then model=M.remaining(live,moleDlc,false,true) end
        -- A missing assigned UID can indicate a manual birth even without
        -- the batch completion callback. Reprice against the one fresh ledger.
        if plan and (pendingRead or (plan.recheck or plan.reprice) and live and live.pairSession==plan.session) then
            local p,fresh,state=advance(owner,prefs,reserve,journal,plan.db,moleDlc,reads)
            if state then return state end
            if not p or p.search.raw.pairSession~=plan.session then M.reset();return end
            if plan.reprice and not plan.recheck and retained(p.search,fresh,moleDlc,true) then
                plan.reprice=nil
            else
                M.remember(p,fresh,moleDlc)
            end
            if not plan then return end
            model=M.remaining(p.search.raw,moleDlc)
        elseif plan and plan.recheck and live then
            M.invalidate()
            return
        end
        if plan then plan.justShown=nil end
        if model and plan and plan.refreshed and os.time()<plan.refreshed then
            model.title=require("field_planner").title()
        elseif not model and plan and report then
            notice=locale.t("暂无抓怪或练级任务。","No scouting or training tasks right now.")
            expires=os.time()+3
            model={status=notice}
        end
    end
    if model then
        overlay=overlay or require("scout_overlay")
        local ok,err=overlay.show(owner,model,position)
        if not ok then error(err) end
        return true
    end
end

function M.tick(show,moleDlc,hubVisible,log,position,prefs,reserve,journal,reads)
    local now=os.time()
    if expires and now>=expires then M.hide() end
    if not show or not (notice or plan or reload) then
        if visible and plan and (plan.adjustments or plan.materials) then plan.recheck=true end
        if visible or pendingRead then M.hide() end
        return
    end
    if plan and plan.position~=position then plan.position,due=position,nil end
    if not pendingRead and due and now<due and now>=due-1 then return end
    if not pendingRead and plan and not notice and not plan.recheck and not plan.reprice and not plan.justShown and not plan.sections[1] and not next(plan.assigned)
        and not plan.route.talentGoal and not plan.carrierWatch
        and not next(plan.expanded) and plan.moleDlc==moleDlc then return end
    local ok,result=pcall(sample,moleDlc,hubVisible,position,prefs,reserve,journal,reads)
    if ok and result=="wait" then return end
    if ok and result=="retry" then M.hide(); return end
    if not ok or not result then M.hide() else visible=true end
    due=now+1
    if not ok and reload then
        -- A capture or travel may temporarily make the roster unreadable.
        -- Retry on the normal poll, not immediately on every frame.
        if reloadError~=tostring(result) then
            reloadError=tostring(result)
            log("scouting refresh: "..reloadError)
        end
    elseif not ok and plan and plan.lastError~=tostring(result) then
        plan.lastError=tostring(result)
        log("scouting overlay: "..plan.lastError)
    end
end
return M
