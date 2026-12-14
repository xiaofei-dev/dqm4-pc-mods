local tr = require("synth_locale").t
-- A confirmed batch advances one birth at a time. Never resubmit a birth
-- while the native screen is animating or while a previous result is unknown.
local safety=require("parent_policy")
local materials=require("reserve_materials")
local M = {}

local function atom(value)
    local s = tostring(value)
    return #s .. ":" .. s
end

local function fingerprint(m)
    local bits = {atom(m.id),atom(m.kind),atom(m.nickname),atom(m.experience),atom(m.plus),atom(m.unspent),
        atom(m.level),atom(m.favorite),atom(m.party),atom(m.reserve),atom(m.protected)}
    for _, sk in ipairs(m.skills) do bits[#bits+1] = atom(sk.id) .. atom(sk.points) end
    return table.concat(bits)
end

local function members(snapshot)
    if type(snapshot) ~= "table" or type(snapshot.monsters) ~= "table" then return end
    local ids, values = {}, {}
    for _, m in ipairs(snapshot.monsters) do
        if type(m.id) ~= "string" or m.id == "" or ids[m.id] or type(m.skills) ~= "table" then return end
        ids[m.id] = m
        values[m.id] = fingerprint(m)
    end
    return ids, values
end

-- Shared with restart reconciliation. Fingerprints include the complete
-- parent budget and slot contents that the native transaction will verify.
M.fingerprint=fingerprint

local function equalMap(a,b)
    for k,v in pairs(a) do if b[k] ~= v then return false end end
    for k,v in pairs(b) do if a[k] ~= v then return false end end
    return true
end

local function treeSet(child, selected, points)
    if #selected ~= #child.skills then return false end
    local ids = {}
    for _, sk in ipairs(child.skills) do ids[sk.id] = sk.points end
    for i, id in ipairs(selected) do
        if ids[id] ~= points[i] then return false end
        ids[id] = nil
    end
    return true
end

-- Seal the allocation shown in the preview and calculate the only two
-- fingerprints that may change before the game's parent-selection step.
local function plannedSpend(row, ids, entry)
    if not row.allocation or not next(row.allocation) then return true end
    local allocation, after, total = {}, {}, 0
    for id in pairs(row.allocation) do
        if id~=row.a and id~=row.b then return false end
    end
    for _,id in ipairs({row.a,row.b}) do
        local m, plan = ids[id], row.allocation[id]
        if not plan or math.type(plan.unspent)~="integer" or plan.unspent~=m.unspent
            or type(plan.skills)~="table" or #plan.skills~=#m.skills then return false end
        local changes, copy, spent = {}, {unspent=m.unspent,skills={}}, 0
        for _,s in ipairs(plan.skills) do
            if changes[s.id] or math.type(s.add)~="integer" or s.add<0 or math.type(s.points)~="integer"
                or s.points<0 or s.points+s.add>999 then return false end
            changes[s.id]={id=s.id,points=s.points,add=s.add}
        end
        local projected=setmetatable({skills={}}, {__index=m})
        for i,s in ipairs(m.skills) do
            local change=changes[s.id]
            if not change or change.points~=s.points then return false end
            copy.skills[i]=change
            projected.skills[i]={id=s.id,points=s.points+change.add}
            spent=spent+change.add
        end
        if spent>m.unspent then return false end
        projected.unspent=m.unspent-spent
        allocation[id],after[id],total=copy,fingerprint(projected),total+spent
    end
    if total>0 then
        for _,id in ipairs({row.a,row.b}) do
            local parent=ids[id]
            if parent.favorite or parent.party or parent.reserve then return false end
        end
    end
    if total>0 then entry.allocation,entry.after,entry.cost=allocation,after,total end
    return true
end

-- Pass the same room identity and freshly read roster at confirmation time.
function M.prepare(rows, snapshot, room, settings, originalStock)
    local ids, values = members(snapshot)
    if not room or not ids or #rows == 0 then return nil, tr("没有可执行的配对", "No pairs selected.") end
    local policy,why=safety.copy(settings)
    if not policy then return nil,why end
    local stock=safety.capStock(safety.stock(snapshot.monsters),originalStock)
    local quota=safety.budget(stock,policy)
    local claimed, entries, registered = {}, {}, {}
    for _, row in ipairs(rows) do
        local rowPolicy=safety.forRow(policy,row)
        if row.a == row.b or claimed[row.a] or claimed[row.b] or type(row.skills)~="table" or #row.skills < 1 or #row.skills > 3 or
            (row.wantedTarget and snapshot.registered[row.wantedTarget]) or
            not safety.pair(ids[row.a],ids[row.b],rowPolicy,quota,true,row.skills) or not row.species then
            return nil, tr("配对或亲本状态已变化", "A pairing or parent has changed.")
        end
        local seen, skills, points = {}, {}, {}
        for i, id in ipairs(row.skills) do
            if seen[id] then return nil, tr("重复的继承技能", "An inherited talent appears twice.") end
            seen[id] = true
            skills[#skills+1] = id
            local n=row.skillPoints and row.skillPoints[i]
            if type(n)~="number" or n<0 or n%1~=0 then return nil,tr("缺少已预览的继承点数", "The preview is missing the inherited skill points.") end
            points[i]=n
        end
        if not materials.permits(policy.materialClaims,ids[row.a],ids[row.b],skills) then
            return nil,tr("所选技能会消耗预留目标的进阶材料", "The selected talents would consume materials reserved for evolution.")
        end
        local entry={a=row.a,b=row.b,policy=rowPolicy,wantedTarget=row.wantedTarget,species=row.species,skills=skills,skillPoints=points}
        if row.carrySkills then
            entry.carrySkills={}
            for id in pairs(row.carrySkills) do
                if not seen[id] then
                    return nil,tr("所选技能会消耗预留目标的进阶材料", "The selected talents would consume materials reserved for evolution.")
                end
                entry.carrySkills[id]=true
            end
        end
        entry.upgradeCount=#(row.upgrades or {})
        if not plannedSpend(row,ids,entry) then return nil,tr("加点计划与亲本技能或可用点数不符", "The point allocation does not match the parent's talents or available points.") end
        entries[#entries+1] = entry
        claimed[row.a],claimed[row.b] = true,true
    end
    for k,v in pairs(snapshot.registered) do registered[k] = v end
    -- These native identity tokens last only until confirmation. Keep them
    -- out of the persistent fingerprints used to resume a batch after a restart.
    local identities={}
    for id,m in pairs(ids) do identities[id]=m.pairIdentity end
    return {state="preview",policy=policy,stock=stock,quota=safety.budget(stock,policy),rows=entries,index=1,
        room=room,expected=values,registered=registered,saveKey=snapshot.saveKey,pairSession=snapshot.pairSession,identities=identities}
end

function M.cancel(job, reason)
    job.state,job.reason = "stopped",reason
    return false,reason
end

function M.confirm(job, snapshot, room)
    if job.state ~= "preview" then return false end
    local ids, values = members(snapshot)
    if room ~= job.room or not values or snapshot.saveKey~=job.saveKey or snapshot.pairSession~=job.pairSession or not equalMap(values,job.expected) or
        not equalMap(snapshot.registered,job.registered) then
        return M.cancel(job,tr("牧场或图鉴已变化，请重新搜索", "The paddock or Monsterpedia changed. Search again."))
    end
    for id,m in pairs(ids) do
        if m.pairIdentity~=job.identities[id] then
            return M.cancel(job,tr("牧场或图鉴已变化，请重新搜索", "The paddock or Monsterpedia changed. Search again."))
        end
    end
    job.identities=nil
    for _,row in ipairs(job.rows) do
        if not ids[row.a] or not ids[row.b] then
            return M.cancel(job,tr("配对或亲本状态已变化", "A pairing or parent has changed."))
        end
    end
    job.state = "ready"
    return true
end

-- Reject a changed roster before moving even the first cursor of the next pair.
local function checkMembers(job,snapshot,ids,values)
    local row=job.rows[job.index]
    if not values or not equalMap(values,job.expected) or not row or not ids[row.a] or not ids[row.b] then return false end
    return materials.permits(job.policy.materialClaims,ids[row.a],ids[row.b],row.skills) and
        safety.pair(ids[row.a],ids[row.b],row.policy,job.quota,false,row.skills) and
        safety.pair(ids[row.a],ids[row.b],row.policy,safety.budget(safety.stock(snapshot.monsters),job.policy),false,row.skills) or false
end

function M.recheck(job,snapshot)
    return checkMembers(job,snapshot,members(snapshot))
end

function M.acceptAllocation(job,snapshot)
    local row=job.rows[job.index]
    local _,actual=members(snapshot)
    if job.state~="ready" or not row.after or not actual then return false end
    local expected={}
    for id,value in pairs(job.expected) do expected[id]=row.after[id] or value end
    if not equalMap(expected,actual) then return false end
    job.expected=actual
    return true
end

-- submit must perform the game's own final validation. It may submit exactly
-- the supplied parents, species and skill IDs, or return false and a reason.
function M.advance(job, snapshot, room, now, submit, deferPlacement, verifiedPlacement)
    if job.state ~= "ready" and job.state ~= "waiting" then return false end
    local ids, values = members(snapshot)
    if room ~= job.room or not ids then return M.cancel(job,tr("合成室或牧场已变化", "The synthesis room or paddock has changed.")) end
    local row = job.rows[job.index]
    if job.state == "ready" then
        local valid,why=checkMembers(job,snapshot,ids,values)
        if not valid then
            return M.cancel(job,why or tr("亲本或牧场已变化，请重新搜索", "A parent or the paddock changed. Search again."))
        end
        job.state,job.started = "waiting",now
        local ok, accepted, message, childId, disposition = pcall(submit,row)
        -- Only the native pre-dispatch path can positively report no submission.
        if ok and accepted==false and disposition=="wait" then
            job.state,job.started="ready",nil
            return true,message,"wait"
        end
        if not ok or not accepted then return M.cancel(job,message or tr("游戏未确认本次合成，请检查牧场", "The game has not confirmed this synthesis. Check the paddock.")) end
        safety.pair(ids[row.a],ids[row.b],row.policy,job.quota,true,row.skills)
        job.receipt=childId
        return true
    end
    if now - job.started >= 60 then return M.cancel(job,tr("等待合成结果超时，请检查牧场", "Timed out waiting for the result. Check the paddock.")) end
    if ids[row.a] or ids[row.b] then return true end
    local born
    for id, m in pairs(ids) do
        if not job.expected[id] then
            if born or (job.receipt and job.receipt~=id) or m.kind ~= row.species or not treeSet(m,row.skills,row.skillPoints) then
                return M.cancel(job,tr("实际子代与预览不符，已停止后续配对", "The offspring differs from the preview. The remaining pairs have been stopped."))
            end
            born = m
        end
    end
    if not born then return true end
    for id, fingerprint in pairs(job.expected) do
        if id ~= row.a and id ~= row.b and values[id] ~= fingerprint then
            return M.cancel(job,tr("其他怪物状态有变化，已停止后续配对", "Another monster changed. The remaining pairs have been stopped."))
        end
    end
    if job.bornId and job.bornId~=born.id then return M.cancel(job,tr("新生怪物的个体编号发生变化", "The newborn monster's individual ID changed.")) end
    job.bornId=born.id
    if deferPlacement then return true end
    -- Only a matching native completion can authorize an automatic placement.
    -- All surviving members, including their party flags, were checked above.
    local destination=born.party and "party" or born.reserve and "reserve" or "ranch"
    if (born.party and born.reserve) or destination~=(verifiedPlacement or "ranch") then
        return M.cancel(job,tr("实际子代与预览不符，已停止后续配对", "The offspring differs from the preview. The remaining pairs have been stopped."))
    end
    job.lastBornDestination=destination
    job.lastBornUnspent,job.lastBornId=born.unspent,born.id
    job.expected,job.index,job.receipt,job.bornId = values,job.index+1,nil,nil
    job.state = job.index > #job.rows and "done" or "ready"
    return true
end

return M
