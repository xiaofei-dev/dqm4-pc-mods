-- Only saved build slots own an automatic favorite. Browsing a preset,
-- tracking a field task, or seeing a projected child never marks anything.
local roster=require("roster")
local builds=require("build_roster")
local safety=require("parent_policy")
local M={}

local function mark(raw,m,p,db,log)
    local slot=p.buildLocks and p.buildLocks[m.id]
    local b=slot and p.builds[slot]
    if not b or b.species~=m.kind or m.favorite~=false then return false end
    if p.buildMaxPlus then
        local target=p.buildCaps and p.buildCaps[slot]
        if not target or not m.plus or m.plus<target.cap then return false end
    end
    -- Reject invalidated catalogue entries and partial matches, even if
    -- someone calls this with the locks from a previous snapshot.
    local single=builds.copy({[slot]=b},db)
    if not single or builds.match(single,{m})[slot]~=m.id then return false end
    local ok,result=pcall(roster.favoriteBuild,raw,m)
    if not ok or result~=true then
        log("favorite verification failed for build "..slot..", retaining the build lock")
        return false
    end
    m.favorite,m.protected=true,true
    log("favorite confirmed for completed build "..slot)
    return true
end

function M.refresh(raw,policy,db,log)
    if not (raw and raw.nativeRoster and raw.pairSession and next(policy.builds or {})) then return end
    local p={}
    for k,v in pairs(policy) do p[k]=v end
    safety.bindBuilds(p,raw.monsters,raw)
    for _,m in ipairs(raw.monsters) do
        if p.buildLocks[m.id] then mark(raw,m,p,db,log) end
    end
end

function M.newborn(raw,job,db,log)
    -- Only called after the game's choice and placement have been verified.
    -- Keep all other fingerprints intact for the next pair's safety checks.
    local uid=job.lastBornId
    if not (uid and raw and raw.nativeRoster and raw.pairSession and raw.pairSession==job.pairSession
        and job.policy.buildLocks and job.policy.buildLocks[uid]) then return end
    local fingerprint=require("batch").fingerprint
    for _,m in ipairs(raw.monsters) do
        if m.id==uid and job.expected[uid]==fingerprint(m) and mark(raw,m,job.policy,db,log) then
            job.expected[uid]=fingerprint(m)
            return
        end
    end
end

return M
