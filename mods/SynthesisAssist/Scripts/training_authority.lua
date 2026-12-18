-- Idle SP, books and size items require the same verified graduate.
-- A manual lock, plan match or comparison card alone grants no writes.
local intent=require("build_intent")
local roster=require("build_roster")
local rework=require("build_rework")
local peak=require("build_peak")
local byUid=require("roster_order")
local M={}

-- Talent order affects SP allocation, but a second slot may request the
-- same graduate's talents in another order. Spend only in archived order.
function M.matchesArchive(goal,m)
    local skills=m.archivedBuild.skills
    if not skills or not goal.skills or #skills~=#goal.skills then return false end
    for _,id in ipairs(skills) do
        local found=false
        for _,s in ipairs(goal.skills) do if id==s then found=true break end end
        if not found then return false end
    end
    return true
end

function M.keptOriginal(builds,m)
    local token=m.completionToken
    if not token then return false end
    local excluded,otherTarget=false,false
    for _,goal in pairs(builds or {}) do
        if intent.preserved(goal)==token then return true end
        if goal.redo and goal.redo[token] then
            if token~=goal.rework then excluded=true end
        elseif m.archivedBuild and not goal.rework and goal.species==m.kind
            and goal.focus==m.archivedBuild.focus and goal.size==m.archivedBuild.size
            and goal.secondary==m.archivedBuild.secondary and M.matchesArchive(goal,m) then
            otherTarget=true
        end
    end
    return excluded and not otherTarget
end

-- Preserve the native reader's UID order even after an item readback
-- returns a shuffled snapshot. Never reorder the caller's live roster.
function M.candidates(raw,only)
    local list={}
    for _,m in ipairs(raw.monsters) do
        if only and m.id==only or not only and m.completed and m.favorite then
            list[#list+1]=m
        end
    end
    table.sort(list,byUid)
    return list
end

function M.target(raw,store,m,db,builds)
    local record=store.records[m.id]
    if not (m.completed and m.favorite==true and record and record.build) then return end
    if not (m.pairIdentity and m.completionToken and not m.completionUnverified
        and m.archivedBuild==record.build and (not store.raw or raw==store.raw)
        and store:verified(m) and (not store.receiptMatches or store:receiptMatches(raw,m))) then
        return nil,nil,"unverified completed identity"
    end
    if rework.slot(builds,m) or M.keptOriginal(builds,m) then return end
    local goals=roster.copy({record.build},db)
    if not (goals and record.build.focus and roster.match(goals,{m})[1]==m.id) then
        return nil,"completed skill target is unavailable"
    end
    local policy={builds=goals,buildMaxPlus=true}
    roster.setCaps(policy,db)
    local check=peak.check(policy,1,m)
    if not (check and check.met) then return nil,"completed lineage or enhancement changed" end
    return record.build
end

return M
