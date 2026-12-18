-- A field request is inventory advice only. Start with one copy of each
-- unregistered goal, walk the existing recipe graph, and charge all targets
-- against a single ledger. No room, candidate pairs or batch exist here.
local grammar=require("species_route_graph")
local policy=require("parent_policy")
local tr=require("synth_locale").t
local M={}

local function bindParents(raw,p,route,locks)
    p.blockedParents=next(locks) and locks or nil
    policy.bindBuilds(p,raw.monsters,raw)
    route.blocked={}
    local cap=policy.effectiveMax(p.wantedIgnoreLimits and policy.routePolicy(p) or p)
    for _,m in ipairs(raw.monsters) do
        if m.completed or locks[m.id] or p.buildLocks[m.id] or (p.buildAnchors or {})[m.id] or m.plus>cap then route.blocked[m.id]=true end
    end
end

function M.forecast(raw,db,settings,locks)
    local p=assert(policy.forScan(settings))
    -- A field refresh can price a recent purchase, but only a checked
    -- arrival or F6 may use it. Keep this hint outside the solver flags.
    if settings.monsterConsent then
        p.fieldItemHint={size=settings.buildAutoSize~=false,nature=settings.buildAutoNature~=false}
    end
    if settings.wantedEnabled==false then p.wantedSpecies={} end
    local targets=grammar.bindGoals(p,db,raw.registered)
    require("build_roster").setCaps(p,db)
    -- A build priced in the field must not assume a book or size item
    -- that the checked workshop search would no longer be able to use.
    for _,b in pairs(p.builds or {}) do
        if b.focus or b.rework or b.fresh then
            p.reworkItems={}
            require("rework_inventory").scan(p,settings,raw)
            break
        end
    end
    local route={goals={},rows={},held={},scoutPolicy=p,field=true,generation=settings.generation}
    bindParents(raw,p,route,locks)
    -- Use a ready adult before a young copy of the same species. Keep
    -- independent copies available to other branches of a four-parent goal.
    table.sort(raw.monsters,function(a,b)
        if a.level~=b.level then return a.level>b.level end
        return a.id<b.id
    end)
    for _,id in ipairs(targets) do
        route.goals[id]={manual=true,state="missing",needs={[id]=1},blockers={missing=true},held={}}
    end
    return {raw=raw,db=db,policy=p,wanted=targets,wantedRoute=route}
end

function M.sections(raw,db,targets,route,moleDlc,claims,pulse)
    local settings={wantedEnabled=true,wantedSpecies=targets,moleDlc=moleDlc}
    claims=claims or {}
    local unlimited=claims.unlimited
    claims.unlimited=true
    local guides=require("wanted_view").scouting(raw,db,settings,route,nil,nil,nil,claims,pulse)
    if pulse then pulse() end
    claims.unlimited=unlimited
    local groups,sections={},{}
    -- Use the same X-first target order as the workshop. Append goals
    -- which need only training after all shopping lists have been built.
    for _,g in ipairs(guides) do
        groups[g.id]=g.advice.items
        sections[#sections+1]={portraitKind=g.id,members=g.advice.items}
    end
    if route.field then
        -- Only train a living copy that actually paid for a recipe slot.
        -- This includes flexible family slots and known pedigree carriers.
        local level=route.scoutPolicy.minLevel
        for _,m in ipairs(raw.monsters) do
            local owner=claims.owners and claims.owners[m.id]
            if owner and m.level<level and db.species[m.kind] then
                local list=groups[owner.target] or {}
                list[#list+1]={kind=m.kind,uid=m.id,name=db.species[m.kind].name,count=1,mode="training",
                    threshold=level,location="",action=tr("练到 %d 级","Train to level %d"):format(level),
                    reason="Lv."..m.level}
                groups[owner.target]=list
            end
        end
    end
    for _,g in ipairs(guides) do groups[g.id]=nil end
    for _,id in ipairs(targets) do
        if groups[id] then sections[#sections+1]={portraitKind=id,members=groups[id]} end
    end
    -- Tree locking and pair filtering also call sections(). Never feed
    -- build claims back into those Monsterpedia-only planner operations.
    if route.field or route.trackBuilds then
        require("scout_builds").append(raw,db,route.buildPolicy or route.scoutPolicy,
            route,route.rows,claims,sections,moleDlc,route.checkedBuilds,nil,pulse)
        if pulse then pulse() end
    end
    require("scout_talents").append(raw,db,route.buildPolicy or route.scoutPolicy,
        route.talentGoal,claims,sections,moleDlc)
    return sections
end

function M.read(prefs,reserve,journal,db,moleDlc,checkWorkshop,talentGoal,inventory,pulse,loadSpecies,carry)
    local settings=assert(prefs:read())
    local builds=next(policy.activeBuilds(settings))
    if not talentGoal and not builds and (not settings.wantedEnabled or settings.onlyTwoSkills or not settings.wantedSpecies[1]) then
        if settings.onlyTwoSkills then return nil,require("reserve_controls").twoTreeCaption() end
        return nil,tr("请先在「怪物」页选择图鉴目标或保存毕业方案。","Choose a Monsterpedia goal or save a build on the Monsters tab first.")
    end
    local raw,token=inventory
    if pulse then pulse() end
    if not raw then raw,token=require("roster").taskSnapshot(pulse~=nil,pulse) end
    assert(raw,token)
    if talentGoal and talentGoal.session~=raw.pairSession then talentGoal=nil end
    if pulse then pulse() end
    db=db or (loadSpecies or require("catalog").speciesOnly)()
    if pulse then pulse() end
    local locks={}
    local search=M.forecast(raw,db,settings,locks)
    if pulse then pulse() end
    if not talentGoal and not builds and not search.wanted[1] then return nil,tr("已选目标均已登记图鉴。","All selected goals are in the Monsterpedia.") end
    search.talentGoal,search.wantedRoute.talentGoal=talentGoal,talentGoal
    raw.pedigree=raw.pedigree or require("species_pedigree").known(raw)
    for uid in pairs(assert(reserve:inspect(raw)).held) do locks[uid]=true end
    if pulse then pulse() end
    local history=assert(journal:inspect(raw,search.policy))
    if pulse then pulse() end
    for uid in pairs(history.held or {}) do locks[uid]=true end
    if next(locks) then bindParents(raw,search.policy,search.wantedRoute,locks) end
    -- Check the live inventory first, before expanding a *different* recipe
    -- from its root. Only a checked workshop ledger can take this fast path.
    if checkWorkshop then
        local count=checkWorkshop(search,locks,moleDlc)
        if count then return {search=search,rows={}}, {workshopCount=count} end
    end
    if carry then carry(search,locks) end
    local claims={}
    local sections=M.sections(raw,db,search.wanted,search.wantedRoute,moleDlc,claims,pulse)
    sections=require("scout_limit").sections(sections,claims)
    local p={search=search,rows={}}
    local model={scoutClaims=claims,routeNotice={scouting=true,sections=sections}}
    if pulse then return p,model,token,settings.generation end
    return p,model
end

-- Keep every tree lock exclusive, even against a same-species upgrade.
-- A checklist copy outside those locks may keep breeding if the child
-- can replace it. Never filter a checked target pair or a recovery row.
function M.protect(s)
    local route=s.wantedRoute
    if s.resume or s.onlyPairs or s.goal or not (route and s.raw.pairSession) then return end
    local claims={}
    M.sections(s.raw,s.db,s.wanted,route,s.moleDlc,claims)
    local assigned,pins,locked={},{},route.treeLocksByUid or {}
    for _,r in ipairs(route.rows) do pins[r.a],pins[r.b]=r,r end
    for uid,entry in pairs(claims.owners or {}) do
        local m=s.byId[uid]
        if m and not locked[uid] and not route.held[uid] and not pins[uid] then assigned[uid]=entry.slot or m.kind end
    end
    -- Keep this mapping on the checked route. A same-slot enhancement
    -- still supplies one ingredient in the preview, never a second copy.
    route.taskSlots=assigned
    if not (next(assigned) or next(locked)) then return end
    local g=grammar.build(s.db)
    local families={}
    local function matches(slot,kind)
        if slot==kind then return true end
        if not grammar.familySlot(slot) then return false end
        if not families[slot] then
            local members={}
            for _,id in ipairs(require("scout_path").members(g,slot)) do members[id]=true end
            families[slot]=members
        end
        return families[slot][kind]
    end
    local edges,n=s.input.pairs,0
    for i,e in ipairs(edges) do
        if i%128==0 and s.input.pulse then s.input.pulse() end
        local left,right=assigned[e.a],assigned[e.b]
        local excluded=(locked[e.a] or locked[e.b]) and not (pins[e.a] and pins[e.a]==pins[e.b])
        if not excluded and (left or right) and not (pins[e.a] or pins[e.b]) then
            local keep={}
            if not (left and right) then
                for _,child in ipairs(e.children) do
                    if matches(left or right,child.species) then keep[#keep+1]=child end
                end
            end
            e.children=keep
        end
        if not excluded and e.children[1] then n=n+1;edges[n]=e end
    end
    for i=#edges,n+1,-1 do edges[i]=nil end
end
return M
