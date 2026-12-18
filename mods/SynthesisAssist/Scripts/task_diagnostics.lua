-- Observe only published task ledgers. Keep scalar row fields and the
-- tracker's ID-to-species map, never a scan, inventory or widget.
local log=require("decision_log")
local key=require("scout_limit").key
local M={}
local previous

function M.reset(reason)
    if previous then log.emit("task","action","reset","reason",reason or "tracker_reset") end
    previous=nil
end

function M.invalidate()
    if previous and not previous.invalid then
        previous.invalid=true
        log.emit("task","action","invalidate","reason","await_refresh")
    end
end

local function phase(r)
    -- The plan tree can point to a carrier before a mate is available.
    -- Only an explicit, distinct partner makes this a pairing.
    if r.nextPair then
        if r.uid and r.mateUid and r.uid~=r.mateUid then return "pair" end
        return "plan_step"
    end
    if r.adjustment then return "item" end
    return r.mode or "required"
end

local function add(d,r)
    local id=key(r)
    local old=d.rows[id]
    if old then old.count=old.count+r.count;return end
    local slot=r.seedSlot or r.checkSlot
    local t={kind=r.kind,uid=r.uid,mate=r.mateUid,slot=slot,count=r.count,phase=phase(r),
        threshold=r.threshold,action=r.action,name=r.name,target=r.portraitKind}
    d.rows[id]=t
    -- Intermediate pairs can have two parents too. Only the checked
    -- finish receipt from scout_builds can displace other work in a slot.
    if r.seedFinish and r.seedSlot and t.phase=="pair" then
        t.finish=true
        d.finish[slot]=t
    end
    if t.uid then d.byUid[t.uid]=t end
end

local function changed(a,b)
    return a.count~=b.count or a.phase~=b.phase or a.finish~=b.finish or a.mate~=b.mate or a.threshold~=b.threshold
        or a.uid~=b.uid or a.slot~=b.slot or a.kind~=b.kind or a.target~=b.target or a.action~=b.action
end

-- A full replan can retire many tasks together. Index the read once on
-- demand. Ambiguous arrivals never get attributed to a particular UID.
local function index(now,old,live)
    if now.live then return end
    now.live,now.arrivals={},{}
    for _,m in ipairs(live.monsters) do
        now.live[m.id]=m
        if old.original[m.id]~=m.kind then
            now.arrivals[m.kind]=now.arrivals[m.kind]==nil and m.id or false
        end
    end
end

local function explain(now,old,a,b,live,delta)
    if b and b.phase=="plan_step" and (not a or a.phase~=b.phase) then return "plan_step" end
    if b and b.finish and (not a or not a.finish) then return "checked_finish",b end
    if not a then
        if b.phase=="pair" then return "pair_ready" end
        if b.uid and old and not old.original[b.uid] then return "new_roster_uid" end
        return old and "new_requirement" or "initial"
    end
    local pair=a.slot and now.finish[a.slot]
    if pair and not a.finish and not b then return "checked_finish",pair end
    if b then
        if a.mate~=b.mate then return "mate_changed" end
        if a.count~=b.count then return "quantity_changed" end
        return "instruction_changed"
    end
    if a.uid then
        local nextRow=now.byUid[a.uid]
        if nextRow then return "step_changed",nextRow end
        if not delta then index(now,old,live) end
        local m=(delta and delta.seen or now.live)[a.uid]
        if not m or m.kind~=a.kind then return "uid_no_longer_matches" end
        if a.phase=="training" and a.threshold and m.level and m.level>=a.threshold then
            return "threshold_reached",nil,m.level
        end
        if delta and delta.blocked[a.uid] then return "uid_blocked" end
        if m.completed then return "archived" end
        if a.mate and not now.original[a.mate] then return "mate_missing" end
    end
    if now.generation~=old.generation then return "settings_changed" end
    if old.invalid then return "fresh_forecast" end
    return "replanned"
end

local function publish(s,live,source,items,delta,dropped)
    local save=live.saveKey or s.traceSave
    if previous and (s.session~=previous.session or previous.save and save and save~=previous.save) then
        M.reset("session_changed")
    end
    local d={session=s.session,save=save,generation=s.generation,original=s.original,rows={},finish={},byUid={}}
    if items then
        for _,row in ipairs(items) do add(d,row) end
    else
        for _,section in ipairs(s.sections) do
            for _,row in ipairs(section.members or {}) do add(d,row) end
        end
    end
    local function emit(a,b)
        local row=b or a
        local reason,nextRow,level=explain(d,previous,a,b,live,delta)
        local rejected=dropped and a and a.finish and dropped[a.slot]
        if rejected then reason=rejected.reason end
        local arrival
        if a and not a.uid and (not b or b.count<a.count) and a.kind then
            local ids=delta and delta.fresh[a.kind]
            if ids and #ids==1 and not delta.blocked[ids[1]] then arrival=ids[1]
            elseif not delta then
                index(d,previous,live)
                arrival=d.arrivals[a.kind] or nil
            end
            if arrival and (reason=="quantity_changed" or reason=="replanned") then reason="new_matching_uid" end
        end
        log.emit("task","action",not a and "add" or b and "change" or "remove","source",source,
            "reason",reason,"slot",row.slot,"phase",row.phase,"kind",row.kind,"name",row.name,
            "instruction",row.action,"previous",b and a and a.action,
            "uid",row.uid,"mate",row.mate,"target",row.target,"level",level,"threshold",row.threshold,
            "from",a and a.count or 0,"to",b and b.count or 0,"new_uid",arrival,
            "next_uid",nextRow and nextRow.uid,"next_mate",nextRow and nextRow.mate,
            "invalid_uid",rejected and rejected.uid)
    end
    local old=previous and previous.rows or {}
    for id,a in pairs(old) do if not d.rows[id] then emit(a,nil) end end
    for id,b in pairs(d.rows) do if not old[id] or changed(old[id],b) then emit(old[id],b) end end
    d.live,d.arrivals,d.byUid,d.finish=nil,nil,nil,nil
    previous=d
end

function M.publish(s,live,source,items,delta,dropped)
    if not log.enabled() then previous=nil;return end
    if not pcall(publish,s,live,source,items,delta,dropped) then M.reset("trace_unavailable") end
end
return M
