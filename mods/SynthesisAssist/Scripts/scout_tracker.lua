-- Owns a single read-only shopping list from a field request or preview.
-- Keep plain values across map loads, never an engine object, scanner, pair
-- graph, callback or confirmation. A new scan supersedes this entire plan.
local M={}
local plan,visible,due,overlay,reload
local notice,expires
local locale=require("synth_locale")
local party=require("scout_party")
local limits=require("scout_limit")
local builds=require("scout_builds")
local talents=require("scout_talents")
local chosen

local function allSections(model)
    local notice=model.routeNotice
    return model.scoutClaims and model.scoutClaims.fullSections or notice and notice.scouting and notice.sections or {}
end

function M.hide()
    if visible and overlay then overlay.close() end
    visible,due=nil,nil
    notice,expires=nil,nil
end

function M.reset()
    M.hide()
    if overlay and overlay.forget then overlay.forget() end
    plan,reload,chosen=nil,nil,nil
end

-- Editing a goal need not be followed by another workshop search. Drop
-- the stale ledger immediately, then read once in a playable field. A
-- newer preview or an explicit refresh supersedes this pending read.
function M.invalidate()
    local retain=chosen
    M.reset()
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
    M.reset()
    local search=p.search
    local raw=search.raw
    local buildPolicy=builds.policy(search)
    local goal=talents.goal(search)
    local route=search.wantedRoute or (buildPolicy or goal) and {goals={}}
    if not (route and route.goals and raw and raw.pairSession and raw.registered) then return end
    local targets=require("rare_route_status").targets(search)
    if not targets[1] and not buildPolicy and not goal then return end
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
            buildSlot=row.buildSlot}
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
            checkedBuilds=claims and claims.checkedBuilds,
            taskSlots=route.taskSlots,scoutPolicy=route.scoutPolicy or buildPolicy or search.policy or {},
            trackBuilds=buildPolicy~=nil,buildPolicy=buildPolicy,treeLocksByUid=route.treeLocksByUid,talentGoal=goal},
        session=raw.pairSession,original=original,monsters=monsters,pedigree=raw.pedigree,
        registered=raw.registered,language=locale.current(),moleDlc=moleDlc,
        sections=sections,deferred=claims and claims.deferred or limits.start(sections)}
    plan.carrierWatch=talents.watch(raw,search.db,buildPolicy or plan.route.scoutPolicy,goal,claims and claims.buildNeeds)
    party.pin(plan,claims)
end

local function refresh(s,registered,moleDlc,paid)
    local raw={monsters=s.monsters,pedigree=s.pedigree,registered=registered,pairSession=s.session}
    local claims={paid=paid}
    local sections=require("scout_tasks").sections(raw,s.db,s.activeTargets or s.targets,s.route,moleDlc,claims)
    s.trackTalents=claims.trackTalents
    s.carrierWatch=talents.watch(raw,s.db,s.route.buildPolicy or s.route.scoutPolicy,s.route.talentGoal,claims.buildNeeds)
    s.sections,s.registered,s.language,s.moleDlc=sections,registered,locale.current(),moleDlc
    if not paid then
        s.locations,s.groupOrder,s.rowOrder,s.paid=nil,nil,nil,nil
        s.deferred=limits.start(sections)
    end
    party.pin(s,claims)
end

-- Field F6 builds the task list before the native offers have been checked.
-- Merge only verified conditioning and replacement training holds into
-- that same inventory generation.
-- A field preview must not consume or rewrite an unrelated workshop route.
function M.seedTasks(search)
    local s=plan
    if not (s and s.route.trackBuilds and search and search.raw and search.buildReport
        and search.raw.pairSession==s.session and s.generation==search.prefsGeneration
        and not s.recheck) then return end
    local checked=s.route.checkedBuilds or {}
    local changed=false
    for i=1,4 do
        local r=search.buildReport[i]
        local old=checked[i]
        local pair=r and (r.condition or r.replacement)
        if pair and (r.training or pair.blocked) and s.original[pair.a] and s.original[pair.b] then
            checked[i]={body=r.body,condition=r.condition,replacement=r.replacement,training=r.training}
            changed=true
        elseif s.route.field and r and r.pair and r.pair.final and s.original[r.pair.a] and s.original[r.pair.b] then
            -- The field estimate may have picked a different, over-budget mate.
            -- Retain only the checked UIDs, never the preview or native offer.
            checked[i]={checkedPair={a=r.pair.a,b=r.pair.b}}
            changed=true
        elseif old and (old.condition or old.replacement or old.checkedPair) and r and not pair then
            -- A new scan can replace an impossible adult pair with a young,
            -- trainable partner before that partner has a native offer.
            checked[i]=nil
            changed=true
        end
    end
    if changed then
        s.route.checkedBuilds=checked
        refresh(s,s.registered,s.moleDlc)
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
function M.remaining(live,moleDlc,unlimited,fieldTick)
    local s=plan
    if not (s and live and live.pairSession and live.monsters and live.registered) then return end
    if s.session~=live.pairSession then M.invalidate(); return end
    local delta=party.compare(s,live)
    if not delta then return end
    local active,previous={},s.activeTargets or s.targets
    for _,id in ipairs(s.targets) do if delta.active(id) then active[#active+1]=id end end
    if not active[1] and not s.route.trackBuilds and not s.route.talentGoal then M.reset();return end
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
                mole=member.mole,grade=member.grade,familyName=member.familyName,
                mode=member.mode,action=member.action,reason=member.reason,
                partyCount=member.partyCount,groupOrder=s.groupOrder[place],order=s.rowOrder[key],
                uid=member.uid,mateUid=member.mateUid,threshold=member.threshold,estimated=member.estimated,
                family=member.family,familyKeys=member.familyKeys,rank=member.rank}
            byKind[key]=row
            order[#order+1]=row
        end
        row.count=row.count+member.count
    end
    for _,section in ipairs(s.sections) do
        for _,member in ipairs(section.members or {}) do add(member,section.buildTasks or section.talentTasks or delta.active(section.portraitKind)) end
    end
    party.promote(s,delta,order,add)
    -- A new recruit is one individual even when several goals could use
    -- it. Satisfy exact recipes, then ranked slots, then any family slots.
    -- Keep the display order stable regardless of the order of recruitment.
    local function credit(row,id)
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
        local n=math.min(row.count,gained[id] or 0)
        if n>0 then gained[id],row.count=gained[id]-n,row.count-n end
        local young=delta.low[id]
        while young and #young>0 and row.count>0 do
            local m=table.remove(young)
            add({name=s.db.species[id].name,kind=id,uid=m.uid,count=1,mode="training",location="",
                threshold=s.minimum,action=locale.t("练到 %d 级","Train to level %d"):format(s.minimum),
                reason="Lv."..m.level},true)
            row.count=row.count-1
        end
    end
    for id,n in pairs(s.paid or {}) do credit({count=n},id) end
    for id in pairs(delta.lost) do
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
    end
    for _,member in ipairs(party.replace(s,delta,live)) do add(member,true) end
    table.sort(order,function(a,b) return a.order<b.order end)
    local ranked,open,oneOf,optional={},{},{},{}
    for _,row in ipairs(order) do
        if row.mode=="training" then
            local level=levels[row.uid]
            if not seen[row.uid] or delta.blocked[row.uid] then row.count=0
            elseif level and level>=row.threshold then
                row.count=0
                -- At an estimate, read the actual stats before retiring the training hold.
                if row.estimated then s.recheck=true end
            elseif level then row.reason="Lv."..level end
        elseif row.mode=="optional" then optional[#optional+1]=row
        elseif row.mode=="build" then
            -- Locked graduates can train in the party or as favorites.
            -- Keep the task tied to the original UID, even for duplicates.
            local level=levels[row.uid]
            if not seen[row.uid] or seen[row.uid].kind~=row.kind or
                row.mateUid and (not seen[row.mateUid] or seen[row.mateUid].kind~=s.original[row.mateUid]) then
                row.count=0
                s.recheck=true
            elseif level then row.reason="Lv."..level end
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
    local items={}
    for _,row in ipairs(order) do
        if row.count>0 then
            local task=row.mode=="talent" or row.mode=="build"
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
        end
    end
    if items[1] then
        if fieldTick and reprice then s.reprice=true end
        local hud=unlimited and {items=items} or limits.hud(s,items)
        if #hud.items==1 and hud.items[1].mode=="talent" then hud.title=locale.t("技能目标","Talent goal") end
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
local function compatible(search,locks,moleDlc)
    local s,raw,route=plan,search.raw,search.wantedRoute
    if not s or s.recheck or s.incomplete or s.session~=raw.pairSession
        or s.generation~=route.generation or s.moleDlc~=moleDlc or s.language~=locale.current()
        or s.route.trackBuilds~=(builds.policy(search)~=nil)
        or #s.targets~=#search.wanted then return end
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
            if conditioning[m.id] or seedParent or policy and (policy.buildLocks or {})[m.id] then
                if seedParent and m.level~=old.level then return end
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
        if r.mode=="training" or r.mode=="build" or r.mode=="talent" then
            training=training+r.count
        else n=n+r.count end
    end
    return n,training
end

local function keepWorkshop(search,locks,moleDlc)
    local s=plan
    if not s or s.route.field or not compatible(search,locks,moleDlc) then return end
    local due=M.remaining(search.raw,moleDlc,true)
    if plan~=s or s.recheck then return end
    if due then limits.hud(s,due.items,true) end
    local n,t=cost(due and due.items)
    return n+t
end

-- Compare costs only between field forecasts. A fresh workshop preview
-- always supersedes both, including its paid ingredients and locked slots.
local function retained(search,model,moleDlc,automatic)
    local s=plan
    if not s or not s.route.field or not model.routeNotice.sections[1]
        or not compatible(search,search.wantedRoute.blocked,moleDlc) then return end
    local due=M.remaining(search.raw,moleDlc,true)
    if plan~=s or s.recheck then return end
    local a,b=cost(due and due.items)
    local c,d=0,0
    for _,section in ipairs(allSections(model)) do
        local n,t=cost(section.members)
        c,d=c+n,d+t
    end
    if a<c or a==c and b<=d then
        -- Repricing uses the full ledger. Only an explicit refresh after
        -- finishing the current catches starts a new hundred on a tie.
        if due and not automatic then limits.hud(s,due.items,true) end
        return a+b
    end
end

-- Only the Hub setting controls visibility. F6 still computes a full ledger
-- for the planner while the HUD is hidden. A toggle retains its progress.
function M.command(action,show,prefs,reserve,journal,db,moleDlc,log,options)
    if action=="toggle" and not show then return M.hide() end
    reload=nil
    due=nil
    if action=="toggle" and plan then
        plan.justShown=true
        return
    end
    if options and options.setGoal then chosen=options.goal end
    local ok,p,model=pcall(require("scout_tasks").read,prefs,reserve,journal,db,moleDlc,keepWorkshop,chosen,options and options.raw)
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
    if plan then plan.recheck=true end
end

local function sample(moleDlc,hubVisible,position,prefs,reserve,journal)
    local helpers=require("UEHelpers")
    local owner=helpers.GetPlayerController()
    if not (owner and owner:IsValid() and require("game_language").inField(helpers,owner))
        or hubVisible(true,owner) then return end
    local model
    if reload then
        local p,fresh=require("scout_tasks").read(prefs,reserve,journal,nil,moleDlc,nil,chosen)
        if not p then M.reset();return end
        M.remember(p,fresh,moleDlc)
        if not plan then return end
        model=M.remaining(p.search.raw,moleDlc)
    elseif notice then model={status=notice}
    else
        local live=require("roster").scoutSnapshot(plan.watch)
        local report=plan.justShown
        plan.justShown=nil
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
                if plan.original[m.id]~=m.kind or talents.changed(plan.carrierWatch,m,policy)
                    or plan.partners[m.id] and m.favorite and policy.protectFavorite~=false
                        and not (policy.buildAnchors or {})[m.id] then
                    plan.recheck=true;break
                end
            end
        end
        if not plan.recheck then model=M.remaining(live,moleDlc,false,true) end
        -- A missing assigned UID can indicate a manual birth even without
        -- the batch completion callback. Reprice once in the same field tick.
        if plan and (plan.recheck or plan.reprice) and live and live.pairSession==plan.session then
            local p,fresh=require("scout_tasks").read(prefs,reserve,journal,plan.db,moleDlc,nil,chosen)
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
        if model and plan and plan.refreshed and os.time()<plan.refreshed then
            model.title=locale.t("抓怪任务已刷新","Scouting tasks refreshed")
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

function M.tick(show,moleDlc,hubVisible,log,position,prefs,reserve,journal)
    local now=os.time()
    if expires and now>=expires then M.hide() end
    if not show or not (notice or plan or reload) then
        if visible then M.hide() end
        return
    end
    if plan and plan.position~=position then plan.position,due=position,nil end
    if due and now<due and now>=due-1 then return end
    if plan and not notice and not plan.recheck and not plan.justShown and not plan.sections[1] and not next(plan.assigned)
        and not plan.route.talentGoal and not plan.carrierWatch
        and not next(plan.expanded) and plan.moleDlc==moleDlc then return end
    local ok,result=pcall(sample,moleDlc,hubVisible,position,prefs,reserve,journal)
    if not ok or not result then M.hide() else visible=true end
    due=now+1
    if not ok and reload then
        reload=nil
        log("scouting refresh: "..tostring(result))
    elseif not ok and plan and plan.lastError~=tostring(result) then
        plan.lastError=tostring(result)
        log("scouting overlay: "..plan.lastError)
    end
end
return M
