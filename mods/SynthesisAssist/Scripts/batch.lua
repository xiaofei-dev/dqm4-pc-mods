local stages=require("build_seed_mode").stages
local tr = require("synth_locale").t
-- A confirmed batch advances one birth at a time. Never resubmit a birth
-- while the native screen is animating or while a previous result is unknown.
local safety=require("parent_policy")
local materials=require("reserve_materials")
local seedStep=require("build_seed_step")
local M = {}

local function atom(value)
    local s = tostring(value)
    return #s .. ":" .. s
end

local function fingerprint(m)
    local bits = {atom(m.id),atom(m.kind),atom(m.nickname),atom(m.experience),atom(m.plus),atom(m.unspent),
        atom(m.level),atom(m.favorite),atom(m.party),atom(m.reserve),atom(m.protected)}
    for _, sk in ipairs(m.skills) do bits[#bits+1] = atom(sk.id) .. atom(sk.points) end
    if m.buildIdentity then bits[#bits+1]=atom(m.buildIdentity) end
    return table.concat(bits)
end

local function members(snapshot)
    if type(snapshot) ~= "table" or type(snapshot.monsters) ~= "table" then return end
    local ids, values = {}, {}
    for _, m in ipairs(snapshot.monsters) do
        if type(m)~="table" or type(m.id) ~= "string" or m.id == "" or ids[m.id] or type(m.skills) ~= "table" then return end
        ids[m.id] = m
        values[m.id] = fingerprint(m)
    end
    return ids, values
end

local function hasGeneration(m)
    return type(m.pairIdentity)=="string" and m.pairIdentity~=""
end

-- Shared with restart reconciliation. Fingerprints include the complete
-- parent budget and slot contents that the native transaction will verify.
M.fingerprint=fingerprint

local function equalMap(a,b)
    if type(a)~="table" or type(b)~="table" then return false end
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
    if row.allocation~=nil and type(row.allocation)~="table" then return false end
    if not row.allocation or not next(row.allocation) then return true end
    local allocation, after, total = {}, {}, 0
    for id in pairs(row.allocation) do
        if id~=row.a and id~=row.b then return false end
    end
    for _,id in ipairs({row.a,row.b}) do
        local m, plan = ids[id], row.allocation[id]
        if type(plan)~="table" or math.type(plan.unspent)~="integer" or plan.unspent~=m.unspent
            or plan.unspent<0 or plan.unspent>999
            or type(plan.skills)~="table" or #plan.skills~=#m.skills then return false end
        local changes, copy, spent = {}, {unspent=m.unspent,skills={}}, 0
        for _,s in ipairs(plan.skills) do
            if type(s)~="table" or not s.id or changes[s.id] or math.type(s.add)~="integer" or s.add<0
                or math.type(s.points)~="integer" or s.points<0 or s.add>999-s.points then return false end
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

-- A pedigree carrier can be an already registered species. Two different
-- branches may even need the same offspring species with different parents.
-- The selected goal must still be open, as must any actual final birth.
function M.activeRoute(row,rule,registered,born)
    if row.xRouteGoal and (not rule.xUnlock or row.xRouteGoal~=row.wantedTarget
        or rule.xGoals[row.species] or row.carrySkills) then return false end
    if not row.wantedTarget then return true end
    -- A verified birth can precede the Monsterpedia refresh. Check both the
    -- owner and a shared final, without closing other steps on the owner.
    local function completed(id) return registered[id] or (born and born[id]) end
    if not registered or completed(row.wantedTarget) or row.wantedFinal and completed(row.species) then return false end
    for _,id in ipairs(rule.wantedSpecies or {}) do
        if row.wantedTarget==id then return true end
    end
    return false
end

-- A build step has no right to spend a rare route's talent allowance.
-- Check the exact inherited IDs even when the child is an intermediate.
function M.validBuild(row,policy,inherited,finished)
    local slot=row.buildSlot
    if slot==nil then return row.seedStep==nil and not (row.buildFinal or row.buildRequired or row.buildTarget or row.bridge) end
    if math.type(slot)~="integer" then return false end
    local goal=policy.builds[slot]
    if not goal or finished[slot] or row.wantedTarget or row.wantedFinal or row.xRouteGoal or row.carrySkills
        or (row.buildTarget~=nil and not safety.isBuild(policy,row))
        or (row.buildFinal~=nil and type(row.buildFinal)~="boolean")
        or (row.buildRequired~=nil and type(row.buildRequired)~="table") then return false end
    if row.seedStep~=nil and (math.type(row.seedStep)~="integer" or row.seedStep<1
        or row.buildFinal~=false or row.bridge or not safety.isBuild(policy,row)) then return false end
    for id,v in pairs(row.buildRequired or {}) do if v~=true or not inherited[id] then return false end end
    if row.bridge or goal.bridgeKind then
        if not safety.bridgePin(policy,row) then return false end
    end
    if row.buildFinal or row.bridge then
        if row.buildFinal and row.species~=goal.species then return false end
        for _,id in ipairs(goal.skills) do if not inherited[id] then return false end end
    end
    return true
end

-- The game can display the two parents in either order. Keep each
-- grandparent pair with its own branch when checking a native rebuild.
local function rebuildLine(plus,a,b,aa,ab,ba,bb)
    local left=atom(a)..atom(aa or "")..atom(ab or "")
    local right=atom(b)..atom(ba or "")..atom(bb or "")
    if left>right then left,right=right,left end
    return atom(plus)..left..right
end
local function agreesWithBirth(row,m)
    if not row.rebuildLine then return true end
    local p,g=m.parents,m.grandparents
    return p and g and row.rebuildLine==rebuildLine(m.plus,p[1],p[2],g[1],g[2],g[3],g[4])
end

-- Even a different pair that could make the same build was never approved.
-- Seal both individual IDs and the specific child between F9 and submission.
local function planSeal(row)
    if type(row.skills)~="table" or type(row.skillPoints)~="table" or #row.skills~=#row.skillPoints then return end
    if row.seedStep~=nil and math.type(row.seedStep)~="integer" then return end
    local bits={atom(row.buildSlot),atom(row.buildTarget),atom(row.buildFinal),atom(row.reworkParent),atom(row.reworkFresh),atom(row.rebuildLine),atom(row.intermediate),
        atom(row.wantedTarget),atom(row.wantedFinal),atom(row.xRouteGoal),atom(row.a),atom(row.b),
        atom(row.species),atom(row.cost),atom(#row.skills),atom(row.copyBefore),atom(row.copyReturn),atom(row.seedStep),atom(row.seedStats)}
    if row.seedStep then
        if type(row.buildRequired)~="table" then return end
        for _,id in ipairs(row.skills) do bits[#bits+1]=atom(row.buildRequired[id]) end
    end
    if row.reworkProgress then
        if type(row.reworkProgress)~="table" then return end
        local step=row.reworkProgress
        bits[#bits+1]=atom(step.before)..atom(step.after)..atom(step.adjustmentPending)
    end
    if row.bridge then
        local r=row.bridge
        if type(r)~="table" then return end
        bits[#bits+1]=atom(r.kind)..atom(r.uid)..atom(r.key)..atom(r.before)..atom(r.after)..atom(r.rank)
            ..atom(r.via)..atom(r.viaKind)..atom(r.mateKind)
    end
    for i,id in ipairs(row.skills) do bits[#bits+1]=atom(id)..atom(row.skillPoints[i]) end
    if row.allocation then
        if type(row.allocation)~="table" or not row.after then return end
        for id in pairs(row.allocation) do if id~=row.a and id~=row.b then return end end
        for _,id in ipairs({row.a,row.b}) do
            local p=row.allocation[id]
            if type(p)~="table" or type(p.skills)~="table" then return end
            bits[#bits+1]=atom(p.unspent)..atom(#p.skills)..atom(row.after[id])
            for _,s in ipairs(p.skills) do
                if type(s)~="table" then return end
                bits[#bits+1]=atom(s.id)..atom(s.points)..atom(s.add)
            end
        end
    end
    return table.concat(bits)
end

-- A resumed or edited batch cannot bypass the last-cross budget.
-- The planner owns the training estimates. At execution only the actual
-- six stats can authorize a final birth, never a future level projection.
local function validParents(policy,row,ids,snapshot)
    local a,b=ids[row.a],ids[row.b]
    if row.seedStats and row.seedStats~=seedStep.measure(a,b) then return false end
    if not safety.validBuildGain(policy,row,a,b) then return false end
    local goal=row.buildSlot and policy.builds[row.buildSlot]
    local proof=goal and policy.bridgeOffers and policy.bridgeOffers[row.buildSlot]
    if row.copyReturn or proof and proof.fresh then
        -- A free detour is an ordinary material birth. If the spare that
        -- justified it is gone, locked, or no longer improves the return,
        -- replan before consuming the first parent. Never authorize a lock.
        local spare=proof and ids[proof.uid]
        if not (goal and goal.fresh and not goal.rework and not row.bridge and not row.buildFinal
            and proof and proof.fresh==goal.fresh and policy.bridgeDb and snapshot.nativeRoster
            and snapshot.pairSession and snapshot.pairSession==proof.session
            and row.a==proof.a and row.b==proof.b and a.pairIdentity==proof.first and b.pairIdentity==proof.second
            and spare and hasGeneration(spare) and spare.pairIdentity==proof.spare
            and not spare.completed and not spare.completionUnverified and safety.eligible(spare,policy)
            and not (policy.buildAncestry and policy.buildAncestry[spare.id])
            and (not row.copyReturn or row.copyReturn==spare.id and row.copyBefore==proof.before)) then return false end
        local body=ids[proof.body]
        local mate=body==a and b or body==b and a
        if not mate or mate.kind~=row.species then return false end
        local plan=require("build_bridge").evaluate(policy,row.buildSlot,body,mate,spare,policy.bridgeDb)
        return plan and plan.ready and plan.key==proof.key and plan.before==proof.before and plan.after==proof.after
    end
    if row.bridge or goal and goal.bridgeKind then
        local slot,db=row.buildSlot,policy.bridgeDb
        local pin=safety.bridgePin(policy,row)
        local body=pin and ids[pin.body]
        local spare=pin and ids[pin.uid]
        local held=setmetatable({bridgeSlot=slot},{__index=policy})
        local function verified(m,identity)
            return m and hasGeneration(m) and m.pairIdentity==identity and not m.completed
                and not (policy.buildAncestry and policy.buildAncestry[m.id]) and safety.eligible(m,held)
        end
        if not (db and snapshot.nativeRoster and snapshot.pairSession and pin and pin.session==snapshot.pairSession
            and body and hasGeneration(a) and hasGeneration(b) and verified(spare,pin.spare)
            and (not pin.via or verified(ids[pin.via],pin.viaIdentity))) then return false end
        -- Reprice with every verified participant. A route from a previous
        -- search cannot authorize a changed return or a different carrier.
        local bridge=require("build_bridge")
        local current
        local mate=body==a and b or a
        if goal.bridgeVia then
            current=bridge.viaPlan(policy,slot,body,mate,spare,db)
        elseif row.bridge then
            current=bridge.evaluate(policy,slot,body,mate,spare,db,ids[pin.via])
        else
            current=bridge.returnPlan(policy,slot,body,spare,db)
        end
        if not (current and current.ready and current.uid==pin.uid and current.kind==pin.kind
            and current.key==pin.key and current.plus==pin.plus and current.final==pin.final
            and current.via==pin.via and current.viaKind==pin.viaKind and current.viaPlus==pin.viaPlus
            and current.mateKind==pin.mateKind
            and current.before==pin.before and current.after==pin.after) then return false end
        return true,current
    end
    if row.reworkFresh then
        local pin=policy.autoFresh and policy.autoFresh[row.buildSlot]
        local live=ids[row.reworkFresh]
        if not (pin and snapshot.nativeRoster and snapshot.pairSession and pin.session==snapshot.pairSession
            and live and hasGeneration(live) and live.pairIdentity==pin.anchor and require("build_rework").matches(goal,live)) then return false end
        if pin.improving then
            local step=require("build_condition").freshProgress(policy,row.buildSlot,live,a,b)
            if not step or step.before~=pin.before or step.after~=pin.after then return false end
        end
    end
    if not row.buildFinal or not policy.buildSeedMode or not row.buildSlot then return true end
    return not require("build_condition").assess(policy,row.buildSlot,a,b)
end

-- A manually requested rebuild can involve a favorite even with ordinary
-- favorite protection on. Never extend that exception to the donor or a
-- second completed monster. Recheck the archived token before each action.
local function allowedParents(p,row,a,b,session)
    if not a or not b or type(row.policy)~="table" then return false end
    local pin=row.buildSlot and p.autoFresh and p.autoFresh[row.buildSlot]
    if pin and (not row.reworkFresh or not session or pin.session~=session
        or (pin.improving==true)~=(row.intermediate==true)) then return false end
    local retry=safety.reworkParent(p,row,a,b)
    if row.reworkParent~=retry then return false end
    if row.reworkFresh~=safety.freshOriginal(p,row,a,b) then return false end
    if (a.completed or b.completed) and not retry then return false end
    if p.protectFavorite~=false or row.policy.protectFavorite~=false then
        if (a.favorite and retry~=a.id) or (b.favorite and retry~=b.id) then return false end
    end
    return true
end

-- Pass the same room identity and freshly read roster at confirmation time.
function M.prepare(rows, snapshot, room, settings, originalStock)
    local ids, values = members(snapshot)
    if not room or not ids or type(snapshot.registered)~="table" or #rows == 0 then return nil, tr("没有可执行的配对", "No pairs selected.") end
    local policy,why=safety.copy(settings)
    if not policy then return nil,why end
    if seedStep.fallbackConflicts(settings,rows) then
        return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
    end
    local finished,seals=safety.bindBuilds(policy,snapshot.monsters,snapshot),{}
    local stock=safety.capStock(safety.stock(snapshot.monsters),originalStock)
    -- In a session-aware ROSTER2, a missing individual record means the
    -- native reader could not verify that member. Legacy rosters lack S.
    local requireGeneration=snapshot.nativeRoster and snapshot.pairSession~=nil
    local claimed, entries, registered, planned, favorites = {}, {}, {}, {}, {}
    for _, row in ipairs(rows) do
        local rowPolicy=safety.forRow(policy,row)
        if row.a == row.b or claimed[row.a] or claimed[row.b] or type(row.skills)~="table" or #row.skills < 1 or #row.skills > 3 or
            not M.activeRoute(row,rowPolicy,snapshot.registered) or
            (rowPolicy.xUnlock and not row.xRouteGoal and planned[row.species]) or
            not ids[row.a] or not ids[row.b] or not row.species or
            (requireGeneration and (not hasGeneration(ids[row.a]) or not hasGeneration(ids[row.b]))) then
            return nil, tr("配对或亲本状态已变化", "A pairing or parent has changed.")
        end
        local seen, skills, points = {}, {}, {}
        for i, id in ipairs(row.skills) do
            if seen[id] then return nil, tr("重复的继承技能", "An inherited talent appears twice.") end
            seen[id] = true
            skills[#skills+1] = id
            local n=row.skillPoints and row.skillPoints[i]
            if math.type(n)~="integer" or n<0 or n>999 then return nil,tr("缺少已预览的继承点数", "The preview is missing the inherited skill points.") end
            points[i]=n
        end
        if not (rowPolicy.xUnlock or rowPolicy.buildUse) and not materials.permits(policy.materialClaims,ids[row.a],ids[row.b],skills) then
            return nil,tr("所选技能会消耗预留目标的进阶材料", "The selected talents would consume materials reserved for evolution.")
        end
        local entry={a=row.a,b=row.b,policy=rowPolicy,wantedTarget=row.wantedTarget,wantedFinal=row.wantedFinal,
            xRouteGoal=row.xRouteGoal,species=row.species,skills=skills,skillPoints=points}
        if not M.validBuild(row,policy,seen,finished) then
            return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
        end
        local valid,trip=validParents(policy,row,ids,snapshot)
        if not valid then return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.") end
        if row.buildSlot then
            finished[row.buildSlot]=true
            entry.buildSlot,entry.buildFinal,entry.buildTarget=row.buildSlot,row.buildFinal==true,row.buildTarget
            entry.seedStep=row.seedStep
            entry.buildRequired={}
            for id in pairs(row.buildRequired or {}) do entry.buildRequired[id]=true end
            if row.bridge then
                local rank=require("species_route_graph").grade(policy.bridgeDb.species[row.species].rank)
                entry.bridge={kind=trip.kind,uid=trip.uid,key=trip.key,before=trip.before,after=trip.after,rank=rank,
                    via=trip.via,viaKind=trip.viaKind,mateKind=trip.mateKind}
            end
        end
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
        if not plannedSpend(row,ids,entry) or row.spend~=nil and row.spend~=(entry.cost or 0) then
            return nil,tr("加点计划与亲本技能或可用点数不符", "The point allocation does not match the parent's talents or available points.")
        end
        entry.reworkParent=safety.reworkParent(policy,entry,ids[row.a],ids[row.b])
        entry.reworkFresh=safety.freshOriginal(policy,entry,ids[row.a],ids[row.b])
        if entry.seedStep then
            entry.intermediate=true
            entry.seedStats=seedStep.measure(ids[row.a],ids[row.b])
            if not entry.seedStats then return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.") end
            -- The controller needs the reviewed mate to check an anchored
            -- intermediate again. Never accept this proof from the UI row.
            if rowPolicy.buildAnchor then
                rowPolicy.seedMate=ids[rowPolicy.buildAnchor==row.a and row.b or row.a]
            end
            if requireGeneration then
                local a,b=ids[row.a],ids[row.b]
                local rank=require("build_limits").rank(entry.species,policy.buildFamilies)
                local _,_,plus=require("synthesis_priorities").enhancement(a,b,rank)
                if not (plus and a.parents and b.parents) then
                    return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
                end
                entry.rebuildLine=rebuildLine(plus,a.kind,b.kind,a.parents[1],a.parents[2],b.parents[1],b.parents[2])
            end
        elseif requireGeneration and (entry.reworkParent or entry.reworkFresh) then
            local a,b=ids[row.a],ids[row.b]
            local cap=policy.buildCaps and policy.buildCaps[entry.buildSlot]
            if cap and cap.rank and a.parents and b.parents then
                local rank=entry.bridge and entry.bridge.rank or cap.rank
                local _,_,plus=require("synthesis_priorities").enhancement(a,b,rank)
                entry.rebuildLine=rebuildLine(plus,a.kind,b.kind,a.parents[1],a.parents[2],b.parents[1],b.parents[2])
            end
        end
        if entry.reworkFresh and (not requireGeneration or policy.autoFresh[entry.buildSlot].session~=snapshot.pairSession) then
            return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
        end
        local copy=entry.buildSlot and policy.builds and policy.builds[entry.buildSlot]
        if copy and copy.fresh and copy.focus and not entry.buildFinal and entry.species~=copy.species then
            local a,b=ids[row.a],ids[row.b]
            local body=a.kind==copy.species and a or b.kind==copy.species and b
            if body and not body.completed then
                local profile=setmetatable({skills=copy.skills},{__index=body})
                local cost,estimated=require("build_growth").progressCost(profile,policy,entry.buildSlot)
                if cost and cost>0 and not estimated then entry.copyBefore=cost end
                local proof=policy.bridgeOffers and policy.bridgeOffers[entry.buildSlot]
                if proof and proof.fresh then
                    if claimed[proof.uid] or entry.copyBefore~=proof.before then
                        return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
                    end
                    entry.copyReturn,claimed[proof.uid]=proof.uid,true
                end
                entry.intermediate=true
            end
        end
        if trip then
            entry.intermediate=entry.bridge~=nil or not trip.final
            if not entry.bridge then entry.reworkProgress={before=trip.before,after=trip.after} end
        elseif entry.reworkParent or entry.reworkFresh or entry.buildFinal
            and policy.builds and stages(policy,policy.builds[entry.buildSlot]) then
            local condition=require("build_condition")
            entry.reworkProgress=condition.progress(policy,entry.buildSlot,ids[row.a],ids[row.b])
            entry.intermediate=condition.intermediate(policy,entry.buildSlot,ids[row.a],ids[row.b])
        end
        if not allowedParents(policy,entry,ids[row.a],ids[row.b],snapshot.pairSession) then
            return nil,tr("配对或亲本状态已变化", "A pairing or parent has changed.")
        end
        if ids[row.a].favorite or ids[row.b].favorite then
            favorites[#entries+1]={a=row.a,b=row.b}
        end
        if entry.buildFinal and entry.intermediate then
            entry.cycleReview=require("build_cycle").review(snapshot,policy,entry,ids[row.a],ids[row.b])
        end
        entries[#entries+1] = entry
        seals[#entries]=planSeal(entry)
        claimed[row.a],claimed[row.b] = true,true
        planned[row.species]=true
    end
    -- Price the same selected X route steps first as the planner, even when
    -- the preview sorted an ordinary pair ahead of them. Keep execution
    -- in the confirmed order and reject any unapproved loss of surplus.
    if #safety.limit(entries,{originalById=ids,stock=stock,policy=policy})~=#entries then
        return nil,tr("配对或亲本状态已变化", "A pairing or parent has changed.")
    end
    for _,entry in ipairs(entries) do
        if entry.buildReserveLoss and seedStep.optional(entry) then
            return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
        end
    end
    for k,v in pairs(snapshot.registered) do registered[k] = v end
    -- A UID can be reused for another individual with identical stats.
    -- Keep native generations for the entire live batch, but never include
    -- them in the persistent fingerprints used to resume after a restart.
    local identities={}
    for id,m in pairs(ids) do identities[id]=m.pairIdentity end
    return {state="preview",policy=policy,stock=stock,quota=safety.budget(stock,policy),rows=entries,index=1,planSeals=seals,
        room=room,expected=values,registered=registered,saveKey=snapshot.saveKey,pairSession=snapshot.pairSession,identities=identities,
        requireGeneration=requireGeneration,favorites=favorites}
end

function M.cancel(job, reason)
    job.state,job.reason = "stopped",reason
    return false,reason
end

local function sameSession(job,snapshot)
    return snapshot and snapshot.saveKey==job.saveKey and snapshot.pairSession==job.pairSession
end

local function sameIndividuals(job,ids)
    for id,m in pairs(ids) do
        if m.pairIdentity~=job.identities[id] then return false end
    end
    return true
end

-- The roster folds party and reserve membership into "protected". Only
-- the destination acknowledged for this birth can explain that flag.
local function materialBlock(job,m,row)
    if m.favorite then return "favorite" end
    if m.completed or m.completionUnverified or m.completionToken then return "completion_lock" end
    if m.party and m.reserve then return "ambiguous_team" end
    local destination=m.party and "party" or m.reserve and "reserve" or "ranch"
    if job.lastBornDestination~=destination then return "placement_changed" end
    if destination=="ranch" then
        if m.protected then return "protected" end
    else
        local policy=job.policy
        if not policy or policy.protectTeam~=false then return "team_protected" end
        -- bindBuilds can assign this birth to its own slot before the
        -- book check. Give only this check the slot's anchor context.
        local owner=policy.buildAnchors and policy.buildAnchors[m.id]
        if owner then
            if owner~=row.buildSlot or job.lastBornId~=m.id then return "other_slot" end
            policy=setmetatable({buildAnchor=m.id},{__index=policy})
        end
        if not safety.flags(m,policy) then return "parent_protected" end
    end
end

-- An unarchived build material can be adjusted only in the placement
-- callback for its own sealed F9 row. An idle search grants no permission.
function M.materialGoal(job,raw,m)
    local i=job and job.index and job.index-1
    local row=i and job.rows and job.rows[i]
    if not (row and row.buildSlot and job.policy and job.planSeals and job.planSeals[i]
        and job.planSeals[i]==planSeal(row) and safety.isBuild(job.policy,row)
        and not row.reworkToken and not row.bridge and not row.reworkParent
        and (job.state=="ready" or job.state=="done") and sameSession(job,raw)
        and raw.nativeRoster and raw.pairSession and m and m.level==1 and m.kind==row.species
        and m.id==job.lastBornId and hasGeneration(m) and m.buildIdentity
        and not materialBlock(job,m,row) and agreesWithBirth(row,m)) then return end
    local goal=job.policy.builds[row.buildSlot]
    if row.seedStep~=nil then
        local step=job.requireGeneration and row.rebuildLine and row.intermediate
            and require("build_seed_step").placed(job.policy,row,m)
        if step then return goal,row.buildSlot,step end
        return
    end
    if goal.focus and not goal.rework then return goal,row.buildSlot end
end

-- Trait changes legitimately replace pairIdentity and buildIdentity. The
-- underlying birth, pedigree and talent allocation must survive each write.
function M.materialProof(m)
    local bits={atom(m.id),atom(m.kind),atom(m.plus),atom(m.nickname),atom(m.level),
        atom(m.experience),atom(m.unspent),atom(m.party),atom(m.reserve),atom(m.favorite),
        atom(m.protected),atom(m.accessory)}
    for i=1,2 do bits[#bits+1]=atom(m.parents and m.parents[i]) end
    for i=1,4 do bits[#bits+1]=atom(m.grandparents and m.grandparents[i]) end
    for _,v in ipairs(m.skills or {}) do bits[#bits+1]=atom(v.id)..atom(v.points) end
    return table.concat(bits)
end

-- Only a verified size seed or book changes a newborn's generation. A
-- no-op or SP-only training pass returns the original roster. Never adopt
-- another member's generation from the training readback.
function M.trainNewborn(job,raw,store,train)
    local row=job.rows and job.index and job.rows[job.index-1]
    local id=job.lastBornId
    local m=raw and store and store.live and store.live[id]
    local material=M.materialGoal(job,raw,m)
    if not material then
        if not (m and m.completed) or row and row.bridge then
            require("decision_log").emit("item","stage","birth","uid",id,"slot",row and row.buildSlot,
                "result","skip","reason",not m and "missing_child" or row and row.bridge and "bridge"
                or row and row.buildSlot and (materialBlock(job,m,row) or "not_verified_material") or "ordinary_pair",
                "destination",job.lastBornDestination,"size",m and m.size,"nature",m and m.personality)
            return raw
        end
        -- The forecast may have considered both possible birth profiles.
        -- A better actual birth can already qualify for its own slot.
        -- Surface the Lv.1 item task before the player starts levelling.
        if row and row.intermediate and not row.reworkToken then
            if not (row.buildFinal and row.buildSlot and not row.reworkFresh and not row.reworkParent
                and job.policy.buildLocks and job.policy.buildLocks[id]==row.buildSlot
                and job.planSeals and job.planSeals[job.index-1]==planSeal(row)
                and m.level==1 and m.kind==row.species and agreesWithBirth(row,m)
                and store.verified and store:verified(m)) then
                require("decision_log").emit("item","stage","birth","uid",id,"slot",row.buildSlot,
                    "result","skip","reason","unverified_intermediate")
                return raw
            end
        end
    end
    local function stale(reason)
        require("decision_log").emit("item","stage","birth","slot",row and row.buildSlot,
            "uid",id,"result","stale","reason",reason)
        return nil,tr("实际子代与预览不符，已停止后续配对", "The offspring differs from the preview. The remaining pairs have been stopped.")
    end
    if store.raw~=raw or not sameSession(job,raw) or job.expected[id]~=fingerprint(m)
        or job.identities[id]~=m.pairIdentity then return stale("before_adjustment") end
    local token,size,nature=m.completionToken,m.size,m.personality
    local stable=material and M.materialProof(m)
    local live,why=train(raw,id)
    if not live then return nil,why end
    local after=store.live and store.live[id]
    if store.raw~=live or not sameSession(job,live) or not after
        or (material and (M.materialGoal(job,live,after)~=material or stable~=M.materialProof(after)))
        or (not material and not after.completed)
        or after.completionToken~=token then return stale("after_adjustment") end
    if after.pairIdentity~=job.identities[id] then
        if live==raw or not hasGeneration(after) or not material and (not token or not store:verified(after))
            or (size==after.size and nature==after.personality) then return stale("unexpected_identity_change") end
        job.identities[id]=after.pairIdentity
    end
    job.expected[id]=fingerprint(after)
    return live
end

function M.confirm(job, snapshot, room)
    if job.state ~= "preview" then return false end
    local ids, values = members(snapshot)
    if room ~= job.room or not values or #job.rows~=#job.planSeals or not sameSession(job,snapshot) or not equalMap(values,job.expected) or
        not equalMap(snapshot.registered,job.registered) or not sameIndividuals(job,ids) then
        return M.cancel(job,tr("牧场或图鉴已变化，请重新搜索", "The paddock or Monsterpedia changed. Search again."))
    end
    local finished=safety.bindBuilds(job.policy,snapshot.monsters)
    local reviewedQuota
    for i,row in ipairs(job.rows) do
        if not allowedParents(job.policy,row,ids[row.a],ids[row.b],snapshot.pairSession)
            or job.policy.buildLocks[row.a] or job.policy.buildLocks[row.b] then
            return M.cancel(job,tr("配对或亲本状态已变化", "A pairing or parent has changed."))
        end
        local pair=job.favorites[i]
        if pair or ids[row.a].favorite or ids[row.b].favorite then
            if not pair or pair.a~=row.a or pair.b~=row.b then
                return M.cancel(job,tr("配对或亲本状态已变化", "A pairing or parent has changed."))
            end
        end
        if job.planSeals[i]~=planSeal(row) or not validParents(job.policy,row,ids,snapshot)
            or row.buildFinal and not row.intermediate and not require("rework_inventory").valid(job.policy,snapshot,row.buildSlot,job) then
            return M.cancel(job,tr("制作方案已变化，请重新搜索。","The build changed. Search again."))
        end
        if seedStep.optional(row) and not reviewedQuota then
            if not equalMap(job.quota,safety.budget(job.stock,job.policy)) then
                return M.cancel(job,tr("制作方案已变化，请重新搜索。","The build changed. Search again."))
            end
            reviewedQuota=true
        end
        if row.buildSlot then
            local inherited={}
            for _,id in ipairs(row.skills) do inherited[id]=true end
            if not M.validBuild(row,job.policy,inherited,finished) then
                return M.cancel(job,tr("制作方案已变化，请重新搜索。","The build changed. Search again."))
            end
            finished[row.buildSlot]=true
        end
    end
    -- Scope the extra native selection to the reviewed pair. Never import
    -- approval from a preview row or a previous session's journal.
    for i,pair in pairs(job.favorites) do
        local row=job.rows[i]
        row.approvedFavoriteA=ids[pair.a].favorite==true and pair.a or nil
        row.approvedFavoriteB=ids[pair.b].favorite==true and pair.b or nil
    end
    job.state = "ready"
    return true
end

-- Reject a changed roster before moving even the first cursor of the next pair.
local function checkMembers(job,snapshot,ids,values)
    local row=job.rows[job.index]
    if not sameSession(job,snapshot) or not values or not equalMap(values,job.expected)
        or not sameIndividuals(job,ids) or not row or not ids[row.a] or not ids[row.b] then return false end
    if not allowedParents(job.policy,row,ids[row.a],ids[row.b],snapshot.pairSession) then return false end
    -- Recheck before SP allocation as well as the later birth submission.
    if row.buildFinal and not row.intermediate and not require("rework_inventory").valid(job.policy,snapshot,row.buildSlot,job) then return false end
    if job.state~="preview" then
        local pair=job.favorites[job.index]
        if pair and (pair.a~=row.a or pair.b~=row.b) then return false end
        if row.approvedFavoriteA~=(ids[row.a].favorite==true and row.a or nil)
            or row.approvedFavoriteB~=(ids[row.b].favorite==true and row.b or nil) then return false end
    end
    if job.policy.buildLocks[row.a] or job.policy.buildLocks[row.b] or #job.rows~=#job.planSeals
        or job.planSeals[job.index]~=planSeal(row) then return false end
    if not validParents(job.policy,row,ids,snapshot) then return false end
    -- Recheck route eligibility before spending points and again at submit.
    if not M.activeRoute(row,row.policy,snapshot.registered,job.bornSpecies)
        or row.policy.xUnlock and not safety.isUnlock(job.policy,row) then return false end
    if row.policy.buildUse and not safety.isBuild(job.policy,row) then return false end
    local stock=safety.stock(snapshot.monsters)
    local rule=seedStep.optional(row) and job.policy or row.policy
    return (row.policy.xUnlock or row.policy.buildUse or materials.permits(job.policy.materialClaims,ids[row.a],ids[row.b],row.skills)) and
        safety.pair(ids[row.a],ids[row.b],rule,job.quota,false,row.skills) and
        safety.pair(ids[row.a],ids[row.b],rule,safety.budget(stock,job.policy),false,row.skills) or false
end

function M.recheck(job,snapshot)
    return checkMembers(job,snapshot,members(snapshot))
end

function M.acceptAllocation(job,snapshot)
    local row=job.rows[job.index]
    local ids,actual=members(snapshot)
    if job.state~="ready" or not sameSession(job,snapshot) or not row or not row.after or not actual then return false end
    if row.seedStats and row.seedStats~=seedStep.measure(ids[row.a],ids[row.b]) then return false end
    if not allowedParents(job.policy,row,ids[row.a],ids[row.b],snapshot.pairSession) then return false end
    local expected={}
    for id,value in pairs(job.expected) do expected[id]=row.after[id] or value end
    if not equalMap(expected,actual) or not sameIndividuals(job,ids) then return false end
    job.expected=actual
    return true
end

-- submit must perform the game's own final validation. It may submit exactly
-- the supplied parents, species and skill IDs, or return false and a reason.
function M.advance(job, snapshot, room, now, submit, deferPlacement, verifiedPlacement)
    if job.state ~= "ready" and job.state ~= "waiting" then return false end
    local ids, values = members(snapshot)
    if room ~= job.room or not ids or not sameSession(job,snapshot) then return M.cancel(job,tr("合成室或牧场已变化", "The synthesis room or paddock has changed.")) end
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
    if job.planSeals[job.index]~=planSeal(row) then
        return M.cancel(job,tr("制作方案已变化，请重新搜索。","The build changed. Search again."))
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
        if id ~= row.a and id ~= row.b and (values[id] ~= fingerprint or ids[id].pairIdentity~=job.identities[id]) then
            return M.cancel(job,tr("其他怪物状态有变化，已停止后续配对", "Another monster changed. The remaining pairs have been stopped."))
        end
    end
    if job.bornId and job.bornId~=born.id then return M.cancel(job,tr("新生怪物的个体编号发生变化", "The newborn monster's individual ID changed.")) end
    -- The native birth dialog may rename or place this child between
    -- snapshots. Neither operation replaces its object or pedigree.
    if (job.requireGeneration and not hasGeneration(born)) or
        (job.bornId and job.identities[born.id]~=born.pairIdentity) then
        return M.cancel(job,tr("实际子代与预览不符，已停止后续配对", "The offspring differs from the preview. The remaining pairs have been stopped."))
    end
    job.bornId,job.identities[born.id]=born.id,born.pairIdentity
    if deferPlacement then return true end
    -- Only a matching native completion can authorize an automatic placement.
    -- All surviving members, including their party flags, were checked above.
    local destination=born.party and "party" or born.reserve and "reserve" or "ranch"
    if (born.party and born.reserve) or destination~=(verifiedPlacement or "ranch") or not agreesWithBirth(row,born) then
        return M.cancel(job,tr("实际子代与预览不符，已停止后续配对", "The offspring differs from the preview. The remaining pairs have been stopped."))
    end
    if row.buildSlot then require("build_cycle").observe(snapshot,job.policy,row,born) end
    if row.cycleReview then require("build_cycle").birth(row,born) end
    job.lastBornDestination=destination
    job.lastBornUnspent,job.lastBornId=born.unspent,born.id
    job.bornSpecies=job.bornSpecies or {}
    job.bornSpecies[born.kind]=true
    -- Do not release the original before a verified birth. The live archive
    -- transfer is handled by build_rework.transfer after placement.
    if row.reworkParent or row.reworkFresh then
        local goal=job.policy.builds[row.buildSlot]
        row.reworkToken=goal.rework
        if row.reworkFresh then goal.fresh=goal.rework else goal.redo=nil end
        goal.rework,goal.reworkBest,goal.reworkChild,goal.reworkMiss=nil,nil,nil,nil
        require("build_rework").clearBridge(goal)
        safety.clearBridge(job.policy,row.buildSlot)
    end
    if row.buildSlot then
        job.birthSlots=job.birthSlots or {}
        job.birthSlots[born.id]=row.buildSlot
    end
    if next(job.policy.builds) then safety.bindBuilds(job.policy,snapshot.monsters,nil,job.birthSlots) end
    job.identities[row.a],job.identities[row.b]=nil,nil
    job.expected,job.index,job.receipt,job.bornId = values,job.index+1,nil,nil
    job.state = job.index > #job.rows and "done" or "ready"
    return true
end

return M
