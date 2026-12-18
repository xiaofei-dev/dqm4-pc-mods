-- Only a verified individual can enter the completion archive. Browsing a
-- preset or seeing a projected child must never mark another copy.
local roster=require("roster")
local builds=require("build_roster")
local safety=require("parent_policy")
local assessment=require("build_assessment")
local M={}

local function finished(m,p,db)
    local slot=p.buildLocks and p.buildLocks[m.id]
    local b=slot and p.builds[slot]
    if not b or b.species~=m.kind then return end
    if p.buildMaxPlus then
        local target=p.buildCaps and p.buildCaps[slot]
        if not target or not m.plus or m.plus<target.cap then return end
    end
    -- Reject invalidated catalogue entries and partial matches, even if
    -- someone calls this with the locks from a previous snapshot.
    local single=builds.copy({[slot]=b},db)
    if not single or builds.match(single,{m})[slot]~=m.id then return end
    -- A prior assignment is not proof that today's six stats still fit.
    local facts=assessment.facts(p,slot,m)
    if facts and assessment.admission(p,slot,m,facts)~="admit" then return end
    return single[slot],facts
end

local function favorite(raw,m,log,store)
    if not (raw.nativeRoster and raw.pairSession and m.favorite==false) then return end
    if store and not (m.completed and store:verified(m)) then return end
    local ok,result=pcall(roster.favoriteBuild,raw,m)
    if not ok or result~=true then
        if log then log("favorite verification failed, retaining the completion lock") end
        return
    end
    m.favorite,m.protected=true,true
    if log then log("favorite confirmed for completed individual") end
end

local function mark(raw,m,p,db,log,store)
    if not (store and m.completed) then
        local build,facts=finished(m,p,db)
        if not build then return true end
        if store then
            -- Book, size and training can follow an admitted birth.
            -- Never archive a legacy match with unverified lineage.
            if not facts then return true end
            local ok,err=store:add(m,build)
            if not ok then return nil,err end
        end
    end
    favorite(raw,m,log,store)
    return true
end

function M.manual(raw,m,log,store)
    local records,err=store:bind(raw)
    if not records then return nil,err end
    local ok,why=store:add(m)
    if not ok then return nil,why end
    favorite(raw,m,log,store)
    return true
end

function M.refresh(raw,policy,db,log,store)
    if store then
        local records,err=store:bind(raw)
        if not records then return nil,err end
    elseif not (raw and raw.nativeRoster and raw.pairSession) then return true end
    local p={}
    if policy and next(policy.builds or {}) and (not policy.buildMaxPlus or policy.buildCaps) then
        for k,v in pairs(policy) do p[k]=v end
        builds.setCaps(p,db)
        safety.bindBuilds(p,raw.monsters,raw)
    end
    for _,m in ipairs(raw.monsters) do
        if (store and m.completed) or (p.buildLocks and p.buildLocks[m.id]) then
            local ok,err=mark(raw,m,p,db,log,store)
            if not ok then return nil,err end
        end
    end
    return true
end

function M.newborn(raw,job,db,log,store)
    -- Only called after the game's choice and placement have been verified.
    -- Keep all other fingerprints intact for the next pair's safety checks.
    local uid=job.lastBornId
    local row=job.rows and job.index and job.rows[job.index-1]
    -- Another completed copy may score higher after the retry has finished.
    -- Only the child verified by the transfer inherits the favorite.
    local rebuilt=row and row.reworkToken and row.rebuiltToken
    if not (uid and raw and raw.nativeRoster and raw.pairSession and raw.pairSession==job.pairSession
        and (job.policy.buildLocks and job.policy.buildLocks[uid] or rebuilt and store)) then return true end
    if store then
        local records,err=store:bind(raw)
        if not records then return nil,err end
    end
    local fingerprint=require("batch").fingerprint
    for _,m in ipairs(raw.monsters) do
        if m.id==uid and job.expected[uid]==fingerprint(m) then
            if rebuilt and not (m.completed and m.completionToken==rebuilt and store and store:verified(m)) then
                return nil,"rebuilt individual changed"
            end
            local ok,err=mark(raw,m,job.policy,db,log,store)
            if not ok then return nil,err end
            job.expected[uid]=fingerprint(m)
            break
        end
    end
    return true
end

return M
