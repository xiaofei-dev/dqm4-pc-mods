-- A rebuild is permission for one saved slot to breed its own verified
-- individual. A legacy redo (excluded copies) conveys no such permission.
local M={}
local labels={["zh-Hans"]="重做中",["zh-Hant"]="重做中",en="Rebuilding",fr="En cours",it="In corso",
    de="Neuzucht",es="En curso",ja="再育成中",ko="재육성 중"}
function M.label() return labels[require("synth_locale").current()] or labels.en end
function M.matches(b,m)
    return b and b.rework and m and m.completed and m.kind==b.species
        and m.completionToken==b.rework and m.completionUnverified~=true
end
function M.slot(builds,m)
    if not (m and m.completed and m.completionToken) then return end
    for slot,b in pairs(builds or {}) do
        if M.matches(b,m) then return slot end
    end
end
function M.anchor(p,m)
    local slot=m and p.buildAnchors and p.buildAnchors[m.id]
    return slot and p.buildMaxPlus and M.matches(p.builds[slot],m)
end
-- A verified same-species child inherits the lock and preferred comparison.
-- Finish only after checking its actual talents, plus and lineage. A branch
-- that still needs a second cross remains tied to the new archive token.
function M.transfer(raw,job,store,prefs,settings,db)
    local row=job.index and job.rows and job.rows[job.index-1]
    if not (row and row.reworkToken) then return true end
    local uid,slot=job.lastBornId,row.buildSlot
    local goal=settings and settings.builds and settings.builds[slot]
    if not (goal and goal.rework==row.reworkToken and raw and raw.nativeRoster and raw.pairSession
        and raw.pairSession==job.pairSession and raw.saveKey==job.saveKey and store and prefs) then return nil,"rebuild context changed" end
    local records,err=store:bind(raw)
    if not records then return nil,err end
    local m=store.live[uid]
    if not (m and not store.live[row.reworkParent] and m.kind==goal.species
        and job.expected[uid]==require("batch").fingerprint(m)) then return nil,"unverified rebuild result" end
    local roster=require("build_roster")
    local builds=roster.copy(settings.builds,db)
    if not builds then return nil,"invalid rebuild target" end
    local b=builds[slot]
    b.redo,b.rework=nil,nil
    if roster.match({[slot]=b},{m})[slot]~=uid then return nil,"rebuild talents changed" end
    local ok,why=store:inherit(m,b,row.reworkParent,row.reworkToken)
    if not ok then return nil,why end
    local c=require("build_peak").check(job.policy,slot,m)
    local more=false
    if c and c.met and job.policy.buildSeedMode and job.policy.buildSeedMode~="ignore" then
        local t,estimate=require("build_growth").reworkTarget(m,job.policy,slot)
        local mode=require("build_seed_mode")
        if t and t.seedTotal and not estimate then
            more=not mode.accepts(job.policy.buildSeedMode,mode.count(t.rows))
        else
            more=row.reworkProgress~=nil
        end
    end
    if not c or not c.met or more then
        b.rework,b.redo=m.completionToken,{[m.completionToken]=true}
    end
    local saved,reason=prefs:setBuilds(builds,settings.generation,db)
    if not saved then return nil,reason end
    row.rebuiltToken=m.completionToken
    job.policy.builds[slot]=b
    job.policy.buildAnchors=job.policy.buildAnchors or {}
    job.policy.buildAnchors[uid]=slot
    require("parent_policy").bindBuilds(job.policy,raw.monsters)
    return true,saved
end
return M
