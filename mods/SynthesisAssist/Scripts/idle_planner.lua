-- Read-only field precomputation after an explicit planning session.
-- Keep at most one speculative result. A foreground search validates it
-- against a new snapshot. No controller, UI, training or journal writes.
local M={}
local routes=require("species_routes")
-- A compact baseline for the field watcher. No native handles or user
-- selections. The game can enumerate the same individuals in another order.
function M.observe(raw)
    local byId={}
    for _,m in ipairs(raw.monsters) do
        byId[m.id]={kind=m.kind,level=m.level,party=m.party,reserve=m.reserve,favorite=m.favorite}
    end
    local registered={}
    for id,value in pairs(raw.registered) do registered[id]=value end
    return {pairSession=raw.pairSession,saveKey=raw.saveKey,registered=registered,count=#raw.monsters,byId=byId}
end
-- Start with IDs only. A saved, enabled build can receive a recruit
-- before F6 has initialized the catalog. Do not query pairs on startup.
function M.arrived(cache,prefs,roster,field,reads)
    local now=os.time()
    if cache.coldOff or cache.coldDue and now<cache.coldDue and cache.coldDue-now<=5 then return end
    cache.coldDue=now+3
    if not field(true) then return end
    local last=cache.arrivalBaseline
    if not last then
        local rules=prefs:read()
        if not rules then return end
        if not rules.monsterConsent or not rules.buildMaxPlus or rules.onlyTwoSkills
            or rules.buildAutoNature==false and rules.buildAutoSize==false
            or not next(require("parent_policy").activeBuilds(rules)) then
            cache.coldOff=true
            require("decision_log").emit("material","result","skip","source","cold",
                "reason",not rules.monsterConsent and "no_consent" or not rules.buildMaxPlus and "build_max_off"
                or rules.onlyTwoSkills and "two_skills" or rules.buildAutoNature==false and rules.buildAutoSize==false
                and "auto_off" or "no_active_build")
            return
        end
    end
    local sample=roster.scoutSnapshot(nil,reads)
    if not sample or not sample.pairSession then return end
    if last and last.pairSession==sample.pairSession and last.saveKey==sample.saveKey
        and last.count<#sample.monsters then return true end
    cache.arrivalBaseline=M.observe(sample)
end

local function changed(a,b)
    if not a or not b or a.pairSession~=b.pairSession or a.count~=#b.monsters then return true end
    if a.saveKey and b.saveKey and a.saveKey~=b.saveKey then return true end
    for id in pairs(a.registered) do if not b.registered[id] then return true end end
    for id in pairs(b.registered) do if not a.registered[id] then return true end end
    for _,m in ipairs(b.monsters) do
        local n=a.byId[m.id]
        if not n or m.kind~=n.kind or m.level~=n.level or m.party~=n.party
            or m.reserve~=n.reserve or m.favorite~=n.favorite then return true end
    end
    return false
end

-- A session can change while the field is hidden, including during a
-- failed full read. Check each bank independently of the current worker.
local function foreign(bank,sample)
    local last=bank.variants and bank.variants.observed
    if last and (last.pairSession~=sample.pairSession or
        (last.saveKey and sample.saveKey and last.saveKey~=sample.saveKey)) then return true end
    local edges,matches=bank.edges,bank.matches
    return (edges and edges.session~=sample.pairSession) or (matches and matches.session~=sample.pairSession)
end
local function discardForeign(cache,sample)
    if cache.warm and foreign(cache.warm,sample) then cache.warm=nil end
    if foreign(cache,sample) then
        cache.serial=(cache.serial or 0)+1
        cache.variants,cache.last,cache.matches,cache.edges,cache.travel=nil,nil,nil,nil,nil
    end
end

-- A world or actor reference must not outlive a single frame.
local function build(state,db,index,prefs,held,dlc,roster,sameRoster)
    local raw=roster.taskSnapshot(true)
    if not raw or not raw.pairSession or raw.pairSession~=state.session then return end
    state.witness=M.observe(raw)
    coroutine.yield()
    local settings=prefs:read()
    if not settings then return end
    local policy=require("synthesis_settings").policy(settings,db,index,raw.registered)
    require("rework_inventory").scan(policy,settings,raw)
    local blocked=held(raw,policy)
    if not blocked then return end
    coroutine.yield()
    local plan={raw=raw,idlePulse=function()
        if os.clock()>=state.deadline then coroutine.yield() end
    end}
    require("field_planner").start(plan,db,index,settings,policy,blocked,dlc,nil,state.key,state)
    local j=plan.job
    if not j then return end
    local search=require("pair_search")
    coroutine.yield("dispatch")
    repeat
        local done,why=search.step(j.s,48,0.0015)
        if done==nil then return nil,why end
        if not done then coroutine.yield() end
    until done
    coroutine.yield("publish")
    local fresh=prefs:read()
    if not fresh or fresh.generation~=settings.generation then return end
    local live=roster.taskSnapshot(true)
    if not live or not sameRoster(raw,live) then return end
    if j.cache.variants and j.cache.variants.continuity==state.key then
        j.cache.hint=state.hint
        return j.cache,j.s
    end
end

-- The tracker may also need an inventory on this callback. Tell it which
-- levels to request before either reader crosses the native boundary.
function M.levelWatch(cache)
    local state=cache.idle
    if not state then return end
    if state.job then
        if state.stage=="dispatch" or ((state.frames or 0)+1)%60==0 then return state.witness.byId end
        return
    end
    local now=os.time()
    if now<state.due and state.due-now<=5 then return end
    local source=cache.warm or cache
    local watch=state.failed or source.variants and source.variants.observed or cache.arrivalBaseline
    return watch and watch.byId
end

function M.tick(cache,db,index,prefs,held,dlc,roster,sameRoster,field,log,reads)
    local state=cache.idle
    local now=os.time()
    if not state then
        cache.idle={due=now+2}
        return
    end
    if not state.job and now<state.due and state.due-now<=5 then return end
    -- Even a very short job must check for a new Hub window before
    -- starting queries and again before publishing its result.
    state.frames=(state.frames or 0)+1
    local owner,world=field(not state.job or state.stage~=nil or state.frames%6==0)
    if not owner or not world then
        cache.idle={due=now+2}
        return
    end
    if state.world and (world~=state.world or state.dlc~=dlc or routes.idleHint(db)~=state.hint) then
        cache.idle={due=now+2}
        return
    end
    if state.job and (state.stage=="dispatch" or state.frames%60==0) then
        local sample=roster.scoutSnapshot(state.witness.byId,reads)
        if sample and sample.pairSession then discardForeign(cache,sample) end
        if changed(state.witness,sample) or require("room_view").planningKey(owner,state.session)~=state.key then
            cache.idle={due=now+2}
            return
        end
    elseif not state.job then
        state.due=now+3
        -- A completed F6 or field preview already covered this roster.
        -- Query levels on the first poll too, so closing and reopening
        -- a menu doesn't schedule another full pass over identical inputs.
        local source=cache.warm or cache
        local last=source.variants and source.variants.observed
        local watch=state.failed or last or cache.arrivalBaseline
        local sample=roster.scoutSnapshot(watch and watch.byId,reads)
        if not sample or not sample.pairSession then return end
        discardForeign(cache,sample)
        source=cache.warm or cache
        last=source.variants and source.variants.observed
        if changed(state.failed,sample) then
            state.failed,state.delay,state.retry=nil,nil,nil
        elseif now<state.retry and state.retry-now<=60 then
            return
        end
        if not changed(last,sample) then return end
        local key=require("room_view").planningKey(owner,sample.pairSession)
        if not key then return end
        -- Report only new identities in the same saved roster. The caller
        -- must revalidate the full result before acting on a new arrival.
        state.baseline=cache.arrivalBaseline or last
        state.world,state.session,state.key=world,sample.pairSession,key
        state.dlc,state.hint=dlc,routes.idleHint(db)
        state.frames,state.edges,state.witness=0,source.edges,M.observe(sample)
        state.job=coroutine.create(build)
    end
    state.deadline=os.clock()+0.0015
    local ok,result,report=coroutine.resume(state.job,state,db,index,prefs,held,dlc,roster,sameRoster)
    if ok and coroutine.status(state.job)~="dead" then
        state.stage=result
        return
    end
    state.job,state.stage,state.edges,state.due=nil,nil,nil,now+3
    if ok and result then
        state.failed,state.delay,state.retry=nil,nil,nil
        cache.warm,cache.arrivalBaseline=result,nil
        if report and report.buildReport then
            local scope=report.preparedScope
            require("plan_diagnostics").publish("background",report,scope and scope.rows or {})
            local tracker=package.loaded.scout_tracker
            if tracker and tracker.seedTasks then tracker.seedTasks(report,sameRoster) end
        end
        log("field precomputation ready for roster and settings recheck")
    else
        -- Keep polling for changes. Only repeated work on the same
        -- failing input backs off. An explicit F6 never waits on this.
        if not state.delay then
            log("field precomputation deferred: "..tostring(report or result or "snapshot or plan unavailable"))
        end
        state.delay=math.min(60,state.delay and state.delay*2 or 3)
        state.failed,state.retry=state.witness,now+state.delay
    end
    local before,after=state.baseline,state.witness
    state.witness,state.baseline=nil,nil
    if ok and result and report and before and before.pairSession==after.pairSession
        and before.saveKey==after.saveKey and before.count<after.count then
        local added={}
        for id in pairs(after.byId) do if not before.byId[id] then added[id]=true end end
        if next(added) then return report,added,state.world end
    end
end
return M
