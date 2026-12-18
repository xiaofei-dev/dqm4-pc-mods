-- Index recent settings for ONE verified ranch. Compare actual values, not a
-- hash. Each hit binds the saved result to a fresh roster and selection scope.
local M={}
local pairCache=require("pair_cache")
local maxVariants=3
local function encode(value)
    local kind=type(value)
    if kind=="table" then
        local parts={}
        for key,item in pairs(value) do parts[#parts+1]=encode(key)..encode(item) end
        table.sort(parts)
        return "{"..table.concat(parts).."}"
    end
    local text=tostring(value)
    return kind:sub(1,1)..#text..":"..text
end

local function signature(s)
    local filter=s.input.parentContext
    local eligible={}
    for _,m in ipairs(s.eligible) do eligible[m.id]=true end
    local builds=next(filter.policy.builds or {})~=nil
    if (#s.wanted>0 or builds) and not s.raw.pedigree then
        s.raw.pedigree=require("species_pedigree").known(s.raw)
    end
    local scope=encode({save=s.raw.saveKey,session=s.raw.pairSession,registered=s.raw.registered,
        pedigree=s.raw.pedigree,locks=filter.blocked,stock=filter.stock})
    -- Tree locks are applied after checking the route. On X routes a DLC
    -- scout can also replace a missing branch during the search itself.
    local policy={}
    for k,v in pairs(filter.policy) do if k~="treeLocks" then policy[k]=v end end
    local plan=encode({policy=policy,goal=s.goal and {s.goal.target,s.goal.copies},wanted=s.wanted})
    if next(filter.policy.xGoals or {}) then plan=plan..encode(s.moleDlc~=false) end
    local options=plan..encode({treeLocks=filter.policy.treeLocks,moleDlc=s.moleDlc~=false})
    local parts={}
    for i,m in ipairs(s.raw.monsters) do
        if s.idlePulse and i%16==0 then s.idlePulse() end
        -- Even screened-out carriers contribute to species and talent stock.
        -- Wanted routes also consider trainable parents below the level floor.
        local data={id=m.id,kind=m.kind,individual=m.pairIdentity,completed=m.completed,archive=builds and m.archivedBuild or nil,
            token=m.completionToken,unverified=m.completionUnverified,
            eligible=eligible[m.id],allowed=s.input.roster[i].allowed,skills={}}
        if eligible[m.id] or #s.wanted>0 or s.goal or builds then
            data.level,data.plus=m.level,m.plus
            data.free,data.effective=m.unspent,s.byId[m.id].unspent
            data.team,data.reserve,data.favorite,data.protected=m.party,m.reserve,m.favorite,m.protected
            data.skills=m.skills
            if builds then
                data.buildIdentity,data.baseStats=m.buildIdentity,m.baseStats
                data.size,data.personality=m.size,m.personality
                data.parents,data.grandparents=m.parents,m.grandparents
            end
        else
            for i,skill in ipairs(m.skills) do data.skills[i]=skill.id end
        end
        parts[#parts+1]=encode(data)
    end
    table.sort(parts)
    local order={}
    for i,m in ipairs(s.queryParents or s.eligible) do order[i]=encode(m.id) end
    return scope..table.concat(parts),options,plan..table.concat(order)
end

local function copy(value,seen,progress)
    if type(value)~="table" then return value end
    if seen[value] then return seen[value] end
    local result={}
    seen[value]=result
    for key,item in pairs(value) do
        if progress then
            progress.n=progress.n+1
            if progress.n%256==0 then progress.pulse() end
        end
        result[key]=copy(item,seen,progress)
    end
    return result
end

function M.clear(cache)
    cache.warm,cache.idle=nil,nil
    cache.last,cache.variants,cache.matches,cache.travel=nil,nil,nil,nil
end

-- A map transition drops all live search/UI state. Quarantine just the
-- completed index until a new, visible room proves the same native roster.
function M.afterTravel(cache)
    cache.serial=(cache.serial or 0)+1
    local bank=cache.variants
    if not bank or not bank.continuity or bank.size==0 then return {warm=cache.warm,arrivalBaseline=cache.arrivalBaseline} end
    return {serial=cache.serial,variants=bank,matches=cache.matches,edges=cache.edges,travel=true,warm=cache.warm,arrivalBaseline=cache.arrivalBaseline}
end

function M.lookup(s,cache,roomKey,continuity)
    cache.serial=(cache.serial or 0)+1
    -- F5 verifies saved individual pairs against the game every time.
    if s.resume or s.onlyPairs or not roomKey or (s.raw.nativeRoster and not s.raw.pairSession) then
        s.reuseReason=(s.resume or s.onlyPairs) and "restricted" or "unverified"
        M.clear(cache)
        cache.edges=nil
        return false
    end
    -- An unreadable native identity never authorises an unchanged full replay.
    -- Other individual pairs with complete evidence can still be reused.
    local complete=true
    if s.raw.pairSession then
        for _,m in ipairs(s.queryParents or s.eligible) do
            if not m.pairIdentity then complete=false;break end
        end
    end
    local scope,key,routeKey=signature(s)
    local bank=cache.variants
    local travel=cache.travel
    cache.travel=nil
    if not (s.raw.nativeRoster or s.planningOnly) or not s.raw.pairSession then continuity=nil end
    if continuity then
        for _,m in ipairs(s.raw.monsters) do
            if not m.pairIdentity then continuity=nil;break end
        end
    end
    local reason
    if not complete then reason="partial-identity"
    elseif not bank then reason=cache.edges and "fresh-plan" or "cold"
    elseif travel and (not continuity or bank.continuity~=continuity) then reason="travel-session"
    elseif not travel and bank.room~=roomKey then reason="session"
    elseif bank.db~=s.db or bank.index~=s.index or bank.children~=s.children or
        bank.childrenBatch~=s.childrenBatch or bank.readSkills~=s.readSkills then reason="database"
    elseif bank.scope~=scope then reason=travel and "travel-roster" or "roster" end
    if travel then
        if reason then
            cache.matches,cache.edges=nil,nil
        else
            for _,name in ipairs({"matches","edges"}) do
                local part=cache[name]
                if part and part.room==bank.room then part.room=roomKey else cache[name]=nil end
            end
            bank.room=roomKey
        end
    end
    if reason then
        cache.last,cache.variants=nil,nil
        bank={scope=scope,room=roomKey,continuity=continuity,db=s.db,index=s.index,children=s.children,
            childrenBatch=s.childrenBatch,readSkills=s.readSkills,entries={},size=0}
    end
    local saved=bank.entries[key]
    -- A field result is speculative. The regular index wins. Require the
    -- exact input, parent order, previous route choice and current holds
    -- before restoring a preview. Execution never consumes this object.
    local warm=cache.warm
    cache.warm=nil
    if not saved and bank.size==0 and warm and complete and continuity and not s.goal then
        local candidate=warm.variants
        local entry=candidate.entries[key]
        if entry and candidate.continuity==continuity and candidate.scope==scope and entry.routeKey==routeKey
            and candidate.db==s.db and candidate.index==s.index and candidate.children==s.children
            and candidate.childrenBatch==s.childrenBatch and candidate.readSkills==s.readSkills
            and warm.hint==require("species_routes").idleHint(s.db) then
            candidate.room=roomKey
            if warm.edges then warm.edges.room=roomKey end
            if warm.matches then warm.matches.room=roomKey end
            cache.variants,cache.edges,cache.matches=candidate,warm.edges,warm.matches
            saved,reason=entry,"field-ready"
        end
    end
    s.reuseReason=reason or (saved and (travel and "travel-hit" or "hit") or "rules")
    if not saved then
        cache.last=nil
        if complete then
            if not cache.matches or cache.matches.room~=roomKey or cache.matches.save~=s.raw.saveKey
                or cache.matches.session~=s.raw.pairSession or cache.matches.db~=s.db then
                cache.matches={room=roomKey,save=s.raw.saveKey,session=s.raw.pairSession,db=s.db,entries={},order={},bytes=0}
            end
            s.input.matchIndex={bank=cache.matches,hits=0}
        end
        s.savePreview={cache=cache,serial=cache.serial,key=key,bank=bank,complete=complete,routeKey=routeKey}
        s.edgeWork=pairCache.begin(s,cache,roomKey)
        return false
    end
    cache.last,saved.used=saved,cache.serial
    local data=copy(saved.data,{})
    s.wantedRoute,s.withheld,s.exchange,s.discovery=data.route,data.withheld,data.exchange,data.discovery
    s.buildReport=data.buildReport
    s.input.parentContext.policy.buildFallback=data.buildFallback
    if data.bridgeOffers then
        local p=s.input.parentContext.policy
        p.bridgeOffers,p.bridgeHolds,p.bridgeDb=data.bridgeOffers,data.bridgeHolds,s.db
    end
    if data.autoFresh then s.input.parentContext.policy.autoFresh=data.autoFresh end
    if data.hint then require("species_routes").rememberHint(s,data.hint) end
    s.materialReuse,s.refill=data.materialReuse,data.refill
    if s.filterCounts then s.filterCounts.pairStats=data.stats end
    if s.goal then
        s.goal.reportOffers=saved.goalOffers
        for k,v in pairs(data.goal) do s.goal[k]=v end
    end
    for id,points in pairs(data.inherited) do s.inherited[id]=points end
    s.preparedScope=require("selection_scope").restore(s,data.base,data.selected)
    s.checked,s.reused=s.total,true
    return true
end

-- Only the verified pre-lock plan is shared. Never replay a sparse
-- shortlist's scoredEdge or the mutable reservations of another variant.
function M.checkedRoute(s,routes,planner)
    local req=s.savePreview
    if not req or not req.complete or s.goal or s.input.sparseCleanup then
        return routes.checked(s,planner)
    end
    for _,v in pairs(req.bank.entries) do
        if v.routeKey==req.routeKey and v.checked then
            req.checked,req.hint=v.checked,v.hint
            if v.hint then routes.rememberHint(s,copy(v.hint,{})) end
            s.routeReused=true
            return copy(v.checked,{})
        end
    end
    local route,err=routes.checked(s,planner)
    if route then req.checked,req.hint=copy(route,{}),copy(s.routeHint,{}) end
    return route,err
end

function M.store(s)
    local request,scope=s.savePreview,s.preparedScope
    s.savePreview=nil
    if not request or not scope or request.cache.serial~=request.serial then return end
    if not request.complete then
        pairCache.finish(s,request.cache)
        return
    end
    local g=s.goal
    local data={base=scope.base,selected=scope.rows,route=s.wantedRoute,hint=s.routeHint,
        buildReport=s.buildReport,autoFresh=s.input.parentContext.policy.autoFresh,
        buildFallback=s.input.parentContext.policy.buildFallback,
        bridgeOffers=s.input.parentContext.policy.bridgeOffers,bridgeHolds=s.input.parentContext.policy.bridgeHolds,
        materialReuse=s.materialReuse,refill=s.refill,
        withheld=s.withheld,exchange=s.exchange,discovery=s.discovery,
        stats=s.filterCounts and s.filterCounts.pairStats,inherited={},
        goal=g and {materialPaths=g.materialPaths,route=g.route,reserved=g.reserved,withheld=g.withheld}}
    for _,row in ipairs(scope.base) do data.inherited[row.a]=s.inherited[row.a] end
    local goalOffers=g and require("goal_planner").reportOffers(g,s.input.pulse)
    if request.cache.serial~=request.serial then return end
    local progress=s.input.pulse and {n=0,pulse=s.input.pulse}
    local saved={used=request.serial,routeKey=request.routeKey,checked=request.checked,hint=request.hint,
        data=copy(data,{},progress),goalOffers=goalOffers}
    if request.cache.serial~=request.serial then return end
    pairCache.finish(s,request.cache)
    local bank=request.bank
    if bank.continuity and not g then
        bank.observed=require("idle_planner").observe(s.raw)
    end
    if bank.size>=maxVariants then
        local oldest
        for k,v in pairs(bank.entries) do
            if not oldest or v.used<bank.entries[oldest].used then oldest=k end
        end
        bank.entries[oldest]=nil
        bank.size=bank.size-1
    end
    bank.entries[request.key],bank.size=saved,bank.size+1
    request.cache.variants,request.cache.last=bank,saved
end
return M
