-- A scout hint is not authority to change a monster. Only a completed
-- pair search can name an individual for a live, exclusive training hold.
local M={}
local same=require("build_recipe").same
local trace=require("decision_log")

local function skipped(slot,t,r,m,slots,used,claimed,arrivals)
    if t.seedSlot~=slot or not t.seedRoute or t.mode~="training" or t.threshold~=100
        or not t.seedSize or not t.seedNature then return "not_training" end
    if not m then return "missing_parent" end
    if r.finished then return "finished" end
    if slots[slot] then return "finishing_pair" end
    if used[t.uid] then return used[t.uid] end
    if claimed[t.uid]~=slot then return "no_exclusive_hold" end
    if arrivals and not arrivals[t.uid] then return "not_new" end
    if m.kind~=t.kind then return "species_changed" end
    if not (m.level and m.level<t.threshold) then return "outside_level_range" end
    if m.completed then return "completed" end
    if m.size==t.seedSize and m.personality==t.seedNature then return "already_matches" end
end

local function explain(t,reason)
    trace.emit("material","slot",t and t.seedSlot,"uid",t and t.uid,"kind",t and t.kind,
        "result","skip","reason",reason)
end

function M.jobs(search,arrivals)
    local slots,used,claimed,by,jobs={},{},{},{},{}
    if not (search and search.buildReport and search.raw and search.raw.pairSession
        and search.preparedScope and not search.resume and not search.onlyPairs) then
        explain(nil,search and (search.resume or search.onlyPairs) and "restricted_search" or "unchecked_search")
        return jobs
    end
    for _,row in ipairs(search.preparedScope.base) do
        used[row.a],used[row.b]="paired","paired"
        local r=row.buildSlot and search.buildReport[row.buildSlot]
        if r and (row.buildFinal or r.pair and r.pair.final) then slots[row.buildSlot]=true end
    end
    for slot,r in pairs(search.buildReport) do
        for id in pairs(r.held or {}) do
            if claimed[id] then used[id]="shared_hold" else claimed[id]=slot end
        end
    end
    for _,m in ipairs(search.raw.monsters) do by[m.id]=m end
    for slot=1,4 do
        local r=search.buildReport[slot]
        local t=r and r.seedTask
        if t then
            local m=by[t.uid]
            local why=skipped(slot,t,r,m,slots,used,claimed,arrivals)
            if not why then jobs[#jobs+1]=t end
            trace.emit("material","slot",slot,"uid",t.uid,"kind",t.kind,"result",why and "skip" or "selected",
                "reason",why or "exclusive_hold","level",m and m.level,"size",m and m.size,"nature",m and m.personality,
                "target_size",t.seedSize,"target_nature",t.seedNature)
        end
    end
    -- A spare recruit may never reach prepareParent. Attribute it to this
    -- scan without walking the entire paddock again or guessing a slot.
    if arrivals and trace.enabled() then
        local n=0
        for uid in pairs(arrivals) do
            n=n+1
            if n>8 then break end
            local assigned=false
            for slot=1,4 do
                local r=search.buildReport[slot]
                if r and r.seedTask and r.seedTask.uid==uid then assigned=true break end
            end
            if not assigned then
                trace.emit("material","uid",uid,"kind",by[uid] and by[uid].kind,
                    "result","skip","reason",used[uid] or "no_item_training_profile")
            end
        end
    end
    return jobs
end

-- Guard the entire pass as well as each individual write. A size seed
-- changes the pair fingerprint, so compare unaffected monsters separately.
function M.apply(search,jobs,store,db,read,prefs,held,sameRoster,active,log)
    local rules=search.policy
    local function current()
        if not active() then return nil,"inactive" end
        local s=prefs:read()
        if not s or s.generation~=search.prefsGeneration then return nil,"settings_changed" end
        if not s.monsterConsent or s.onlyTwoSkills or s.buildsEnabled==false or not s.buildMaxPlus then
            return nil,"builds_disabled"
        end
        if s.buildAutoNature==false and s.buildAutoSize==false then return nil,"items_disabled" end
        return s
    end
    local settings,why=current()
    if not (settings and rules and rules.builds and settings.builds and jobs[1]) then
        for _,t in ipairs(jobs) do explain(t,why or "missing_builds") end
        return search.raw,false
    end
    local raw=read()
    if not raw or not sameRoster(search.raw,raw) then
        for _,t in ipairs(jobs) do explain(t,raw and "roster_changed" or "roster_unavailable") end
        return nil,"stale"
    end
    local changed,refresh=false,false
    for _,t in ipairs(jobs) do
        local before,slot=raw,t.seedSlot
        local goal=rules.builds[slot]
        local function permit(now,task,m)
            local s,reason=current()
            if not s then return false,reason end
            local target=s.builds and s.builds[slot]
            if task~=t or not same(target,goal) or target.fresh~=goal.fresh or target.rework~=goal.rework then
                return false,"goal_changed"
            end
            if now.pairSession~=before.pairSession or now.saveKey~=before.saveKey then return false,"session_changed" end
            local locks=held(now,rules)
            if not locks then return false,"locks_unavailable" end
            if locks[m.id] then return false,"reserved" end
            if rules.blockedParents and rules.blockedParents[m.id] then return false,"blocked" end
            if rules.buildLocks and rules.buildLocks[m.id] then return false,"locked" end
            if rules.buildAnchors and rules.buildAnchors[m.id] and rules.buildAnchors[m.id]~=slot then
                return false,"other_slot"
            end
            return true
        end
        local live,spent,note,refused=require("training_items").prepareParent(raw,store,db,settings,log,t,read,permit)
        if not live then return nil,spent end
        log(("material slot=%d id=%s kind=%s size=%s nature=%s changed=%s note=%s"):format(
            slot,t.uid,t.kind,t.seedSize,t.seedNature,tostring(spent),tostring(note)))
        if spent then
            local check={pairSession=before.pairSession,saveKey=before.saveKey,registered=before.registered,monsters={}}
            for i,m in ipairs(before.monsters) do check.monsters[i]=m.id==t.uid and store.live[t.uid] or m end
            if not sameRoster(check,live) then
                trace.emit("material","slot",slot,"uid",t.uid,"result","stop","reason","roster_changed")
                return nil,"stale"
            end
            changed=true
        end
        refresh=refresh or refused
        raw=live
    end
    return raw,changed,refresh
end

function M.describe(s,source,log)
    if not (s.buildReport and s.preparedScope) then return end
    for _,r in ipairs(s.preparedScope.rows) do
        if r.buildSlot and s.byId and s.byId[r.a] and s.byId[r.b] then
            local a,b=s.byId[r.a],s.byId[r.b]
            log(("plan %s slot=%s parents=%s/%s@%s x %s/%s@%s child=%s final=%s"):format(
                source,r.buildSlot,r.a,a.kind,a.level,r.b,b.kind,b.level,r.species,tostring(r.buildFinal)))
        end
    end
    for slot,r in pairs(s.buildReport) do
        local task=r.seedTask
        if task then log(("plan %s slot=%s mode=%s uid=%s kind=%s level=%s size=%s nature=%s"):format(
            source,slot,task.mode,tostring(task.uid),tostring(task.kind),tostring(task.threshold),
            tostring(task.seedSize),tostring(task.seedNature))) end
    end
end
return M
