-- A receipt grants one passive scan. It owns no controller, reviewed row,
-- actor or write callback. Identity is captured after any verified training.
local M={}
local interval=5

function M.receipt(status,run,report)
    if status~="done" or not run or not run.returnToWorkshop or run.stopAfter then return end
    local job=run.job
    local child=job and job.lastBornId
    if not child or job.state~="done" or job.index~=#job.rows+1 then return end
    local proof=job.expected and job.expected[child]
    if not proof then return end
    return {world=run.world,report=report,fromPad=run.fromPad,delay=interval,child=child,
        save=job.saveKey,session=job.pairSession,identity=job.identities[child],proof=proof}
end

function M.due(r)
    if r.delay>0 then r.delay=r.delay-1; return false end
    r.delay=interval
    return true
end

-- A blocked input surface has no deadline. A missing workshop does.
function M.wait(r,now,reason,inputBlocked)
    r.page=nil
    local announce=r.waiting~=reason and (not r.lastLog or now-r.lastLog>=2)
    if announce then r.waiting,r.lastLog=reason,now end
    if inputBlocked then
        r.unavailableSince=nil
    else
        r.unavailableSince=r.unavailableSince or now
        local elapsed=now-r.unavailableSince
        if elapsed>=5 then r.delay=23 end
        if elapsed>=60 then return true,announce end
    end
    return false,announce
end

function M.stable(r,page)
    if not page or r.page~=page then r.page=page; return false end
    return true
end

-- Native rosters include a generation token. Older readers still need
-- the complete verified fingerprint. A transient old read may catch up.
function M.verify(r,raw,fingerprint)
    if raw.saveKey~=r.save or raw.pairSession~=r.session then
        return "cancel","save or session changed"
    end
    local found
    for _,m in ipairs(raw.monsters or {}) do
        if m.id==r.child then
            if found or m.pairIdentity~=r.identity or type(m.skills)~="table"
                or fingerprint(m)~=r.proof then return "wait","newborn identity" end
            found=true
        end
    end
    if not found then return "wait","last newborn" end
    return "refresh"
end

return M
