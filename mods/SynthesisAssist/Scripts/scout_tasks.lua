-- A field request is inventory advice only. Start with one copy of each
-- unregistered goal, walk the existing recipe graph, and charge all targets
-- against a single ledger. No room, candidate pairs or batch exist here.
local grammar=require("species_route_graph")
local policy=require("parent_policy")
local tr=require("synth_locale").t
local M={}

function M.forecast(raw,db,settings,locks)
    local p=assert(policy.copy(settings))
    local targets=grammar.goals(db,p.wantedSpecies,raw.registered)
    local route={goals={},rows={},held={},blocked={},scoutPolicy=p,field=true,generation=settings.generation}
    local cap=policy.effectiveMax(p.wantedIgnoreLimits and policy.routePolicy(p) or p)
    for _,m in ipairs(raw.monsters) do
        if locks[m.id] or m.plus>cap then route.blocked[m.id]=true end
    end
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

function M.sections(raw,db,targets,route,moleDlc,claims)
    local settings={wantedEnabled=true,wantedSpecies=targets,moleDlc=moleDlc}
    claims=claims or {}
    local unlimited=claims.unlimited
    claims.unlimited=true
    local guides=require("wanted_view").scouting(raw,db,settings,route,nil,nil,nil,claims)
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
    return sections
end

function M.read(prefs,reserve,journal,db,moleDlc,checkWorkshop)
    local settings=assert(prefs:read())
    if not settings.wantedEnabled or settings.onlyTwoSkills or not settings.wantedSpecies[1] then
        return nil,tr("请先在合成助手的「怪物」页选择图鉴目标。","Choose Monsterpedia goals on the Monsters tab in Synthesis Assist first.")
    end
    local raw=assert(require("roster").taskSnapshot())
    db=db or require("catalog").speciesOnly()
    raw.pedigree=require("species_pedigree").known(raw)
    local locks={}
    for uid in pairs(assert(reserve:inspect(raw)).held) do locks[uid]=true end
    local history=assert(journal:inspect(raw,settings))
    for uid in pairs(history.held or {}) do locks[uid]=true end
    local search=M.forecast(raw,db,settings,locks)
    if not search.wanted[1] then return nil,tr("已选目标均已登记图鉴。","All selected goals are in the Monsterpedia.") end
    -- Check the live inventory first, before expanding a *different* recipe
    -- from its root. Only a checked workshop ledger can take this fast path.
    if checkWorkshop then
        local count=checkWorkshop(search,locks,moleDlc)
        if count then return {search=search,rows={}}, {workshopCount=count} end
    end
    local claims={}
    local sections=M.sections(raw,db,search.wanted,search.wantedRoute,moleDlc,claims)
    sections=require("scout_limit").sections(sections,claims)
    return {search=search,rows={}}, {scoutClaims=claims,routeNotice={scouting=true,sections=sections}}
end

-- A missing goal still hard-locks at most one parent. Other copies charged
-- to its checklist may keep breeding, provided the offspring can replace
-- that ingredient. Never filter a checked target pair or a recovery row.
function M.protect(s)
    local route=s.wantedRoute
    if s.resume or s.onlyPairs or s.goal or not (route and s.raw.pairSession) then return end
    local claims={}
    M.sections(s.raw,s.db,s.wanted,route,s.moleDlc,claims)
    local assigned,pins={},{}
    for _,r in ipairs(route.rows) do pins[r.a],pins[r.b]=true,true end
    for uid,entry in pairs(claims.owners or {}) do
        local m=s.byId[uid]
        if m and not route.held[uid] and not pins[uid] then assigned[uid]=entry.slot or m.kind end
    end
    -- Keep this mapping on the checked route. A same-slot enhancement
    -- still supplies one ingredient in the preview, never a second copy.
    route.taskSlots=assigned
    if not next(assigned) then return end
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
        if (left or right) and not (pins[e.a] or pins[e.b]) then
            local keep={}
            if not (left and right) then
                for _,child in ipairs(e.children) do
                    if matches(left or right,child.species) then keep[#keep+1]=child end
                end
            end
            e.children=keep
        end
        if e.children[1] then n=n+1;edges[n]=e end
    end
    for i=#edges,n+1,-1 do edges[i]=nil end
end
return M
