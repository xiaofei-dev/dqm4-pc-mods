-- Legacy rebuild fields are read for historical receipts only. Starting
-- a new copy reuses the ordinary planner and grants no archive permission.
local intent=require("build_intent")
local M={clearBridge=intent.clearBridge}
local labels={["zh-Hans"]="制作中",["zh-Hant"]="製作中",en="In progress",fr="En cours",it="In corso",
    de="In Arbeit",es="En curso",ja="育成中",ko="육성 중"}
function M.label() return labels[require("synth_locale").current()] or labels.en end
-- Retain the recipe, never the exclusive claim on a parent, return pair,
-- or old progress estimate. Older copies stay eligible as donors when free.
function M.restart(item,old,raw,db,reported)
    local prior=item.rework or intent.preserved(item)
    local ignored=item.redo or {}
    intent.clear(item)
    item.legacySecondary=nil
    local function exclude(m)
        local key=m.completionToken or require("completed_store").identityToken(raw,m)
        if key then ignored[key]=true end
        return key
    end
    if prior then ignored[prior]=true end
    if old then prior=exclude(old) or prior end
    -- An inferred body can be excluded from a repeat match. A cached
    -- report cannot express the player's choice of a particular archive.
    if reported and reported.kind==item.species and not reported.completed then exclude(reported) end
    -- A duplicate already in Completed must not complete the new request
    -- on the very first rescan. Other targets retain their own assignments.
    if raw then
        local roster=require("build_roster")
        local recipe={species=item.species,skills=item.skills}
        for _,m in ipairs(raw.monsters or {}) do
            if m.completed and m.kind==item.species and roster.match({recipe},{m})[1] then
                exclude(m)
            end
        end
    end
    intent.assign(item,ignored,prior)
    return item
end

-- This checks only the shape of a reviewed round trip. The pairing gate
-- independently verifies the actual parents, spare, forecast and recipe.
local function identifier(s)
    return type(s)=="string" and #s>0 and #s<=440 and not s:find("%c") and not s:match("^@settings%.")
end
function M.validBridge(goal,row)
    local t=row and row.bridge
    if not (type(t)=="table" and goal and goal.rework and goal.focus
        and not row.reworkFresh and not row.buildFinal and row.species==t.kind and t.kind~=goal.species
        and identifier(t.kind) and identifier(t.uid) and t.uid~=row.a and t.uid~=row.b
        and identifier(t.key) and t.key~=goal.bridgeTried
        and math.type(t.before)=="integer" and math.type(t.after)=="integer"
        and t.before>0 and t.before<=99999 and t.after>=0 and t.after<=99999) then return false end
    if goal.bridgeKind then
        -- One extra generation may retain the carrier species to repair
        -- lineage. Never recurse or change the approved intermediate.
        -- A fresh review may pin a better returning body from the paddock.
        -- The user may also have relaxed the budget while away. The live
        -- pairing gate still verifies the adjusted final forecast.
        return goal.bridgeVia~=nil and (row.a==goal.bridgeVia or row.b==goal.bridgeVia)
            and t.kind==goal.bridgeKind and t.key~=goal.bridgeKey
            and identifier(t.mateKind) and t.mateKind==goal.bridgeViaKind
            and t.via==nil and t.viaKind==nil
    end
    return t.before>t.after and t.mateKind==nil and (t.via==nil and t.viaKind==nil
        or identifier(t.via) and identifier(t.viaKind) and t.via~=t.uid and t.via~=row.a and t.via~=row.b)
end
function M.matches(b,m)
    return b and b.rework and m and m.completed and m.kind==(b.bridgeKind or b.species)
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
-- A final replacement retains an exclusion for its original. That
-- exclusion must identify the parent reviewed for this exact birth.
function M.finished(goal,row,m)
    if not (goal and row and not row.bridge and row.reworkToken and not goal.rework and m and m.completionToken
        and m.completionToken==row.rebuiltToken and m.completionToken~=row.reworkToken) then return false end
    if not row.reworkFresh then
        return not goal.fresh or goal.redo and goal.redo[goal.fresh] and goal.fresh~=m.completionToken
    end
    return goal.fresh==row.reworkToken and goal.redo and goal.redo[goal.fresh]==true
end
function M.lineageFits(p,slot,a,b)
    local spec,cap=p.builds[slot],p.buildCaps[slot]
    local peak=require("build_peak")
    local map=p.buildFamilies
    if select(3,require("synthesis_priorities").enhancement(a,b,cap.rank))~=cap.cap
        or (peak.predict(spec,a,b,map) or -1)<peak.goalScore(spec,map)
        or spec.secondary and not require("build_dual").canPair(spec,a,b,map) then return false end
    return true
end
function M.freshFits(p,slot,a,b)
    if not M.lineageFits(p,slot,a,b) then return false end
    local spec=p.builds[slot]
    local budget=require("build_seed_mode")
    local mode=budget.mode(p)
    if mode=="ignore" then return true end
    local total,count,largest,fit=require("build_inheritance").cost(spec,a,b,p,slot)
    return total and require("build_seed_band").accepts(p,slot,total,count,largest),total,fit
end
-- A verified child inherits the lock and preferred comparison.
-- Finish only after checking its actual talents, plus and lineage. A branch
-- that still needs a second cross remains tied to the new archive token.
local sameGoal=require("build_recipe").same
-- Keep a measured cost across an optional species detour. The carrier
-- remains free, and the next planner may use an entirely different route.
-- No birth, parent hold, or inference from species alone creates a record.
function M.rememberCost(raw,job,prefs,settings,db)
    local row=job.rows[job.index-1]
    local slot=row and row.buildSlot
    local b=slot and settings.builds[slot]
    if not (row and row.copyBefore and b and b.fresh and not b.rework and raw and raw.nativeRoster
        and raw.pairSession and raw.pairSession==job.pairSession and raw.saveKey==job.saveKey
        and sameGoal(b,job.policy.builds[slot]) and b.fresh==job.policy.builds[slot].fresh) then return end
    for _,m in ipairs(raw.monsters) do
        if m.id==job.lastBornId and m.kind==row.species and m.kind~=b.species
            and m.pairIdentity and m.pairIdentity==job.identities[m.id]
            and require("batch").fingerprint(m)==job.expected[m.id] then
            local token=require("completed_store").identityToken(raw,m)
            local builds=require("build_roster").copy(settings.builds,db)
            if not token or not builds then return end
            builds[slot].copySource,builds[slot].copyCost=token,row.copyBefore
            return prefs:setBuilds(builds,settings.generation,db)
        end
    end
end

local function sameActive(a,b)
    return sameGoal(a,b) and a.rework==b.rework and a.bridgeKind==b.bridgeKind
        and a.bridgeReturn==b.bridgeReturn and a.bridgeKey==b.bridgeKey and a.bridgeTried==b.bridgeTried
        and a.bridgeVia==b.bridgeVia and a.bridgeViaKind==b.bridgeViaKind
end
local function adopt(policy,store,prefs,settings,db,m,row)
    local uid,slot=m.id,row.buildSlot
    local roster=require("build_roster")
    local builds=roster.copy(settings.builds,db)
    if not builds then return nil,"invalid rebuild target" end
    local b=builds[slot]
    local previous,miss=b.reworkBest,b.reworkMiss
    local trip,away=row.bridge,b.bridgeKind
    local tried=b.bridgeTried or b.bridgeKey
    if trip then tried=b.bridgeKey end
    if b.bridgeVia and not trip then return nil,"missing bridge generation" end
    if trip or b.bridgeKind then
        local a,birthMate=b.bridgeViaKind or b.species,b.bridgeKind or trip.kind
        local parents=m.parents
        if not (parents and m.grandparents and (parents[1]==a and parents[2]==birthMate
            or parents[1]==birthMate and parents[2]==a)) then return nil,"bridge ancestry changed" end
    end
    if trip then
        if not (M.validBridge(b,row) and m.kind==trip.kind and row.reworkParent and m.id~=trip.uid
            and m.id~=trip.via and (not trip.via or roster.playable(db,trip.viaKind))
            and roster.playable(db,m.kind) and math.type(trip.rank)=="integer"
            and require("species_route_graph").grade(db.species[m.kind].rank)==trip.rank) then
            return nil,"invalid bridge birth"
        end
        -- Validate the new state before publishing the archive. A return
        -- partner already assigned to another active trip cannot be shared.
        for i,other in pairs(builds) do
            if i~=slot and (other.bridgeReturn==trip.uid or other.bridgeVia==trip.uid
                or trip.via and (other.bridgeReturn==trip.via or other.bridgeVia==trip.via)) then
                return nil,"return partner already assigned"
            end
        end
        previous=math.min(previous or math.huge,trip.before)
    end
    -- A replacement can miss its forecast. Carry every surviving original
    -- across later generations, excluding only the token actually consumed.
    local kept=b.redo or {}
    if not row.reworkFresh then kept[row.reworkToken]=nil end
    intent.clear(b)
    -- Journal recovery still has the consumed parent's token. Evaluate the
    -- child against the goal alone, just as in a normal post-birth recheck.
    local check=setmetatable({builds=builds,
        reworkItems=trip and {} or require("rework_inventory").atBirth(policy,slot,m)},{__index=policy})
    local expected=trip and {species=trip.kind,skills=b.skills} or b
    if roster.match({[slot]=expected},{m})[slot]~=uid then return nil,"rebuild talents changed" end
    local c=not trip and require("build_peak").check(check,slot,m)
    if row.reworkFresh and not (c and c.met) then return nil,"unverified replacement lineage" end
    local mode=require("build_seed_mode")
    local growth=require("build_growth")
    local final=c and c.met
    if final and mode.mode(policy)~="ignore" then
        local target,estimate=growth.reworkTarget(m,check,slot)
        final=target and not estimate and require("build_seed_band").rows(check,slot,target.rows)
    end
    -- A missed return is still an intermediate. Preserve the comparison
    -- choice without enabling automatic training if the next write fails.
    if row.archived then
        local provisional=(trip or away) and store:bridgeReceipt(store.raw,m,row.reworkToken)
        if not (m.completed and store:verified(m) and (provisional or not trip and sameGoal(m.archivedBuild,b))) then
            return nil,"rebuild archive changed"
        end
        if provisional then final=false end
    else
        local ok,why=store:inherit(m,b,row.reworkParent or row.reworkFresh,row.reworkToken,trip or away and not final)
        if not ok then return nil,why end
    end
    if not final then
        -- This birth will not receive a book or a size item. Recalculate
        -- from its native traits before recording any progress.
        check.reworkItems={}
        local progress=type(row.reworkProgress)=="table" and row.reworkProgress
        if c and c.met then
            local actual,estimate=growth.reworkTarget(m,check,slot)
            if actual and not estimate then
                local before=progress and progress.before or math.huge
                previous=math.min(previous or math.huge,before,actual.seedTotal)
                -- One point of native rounding can make the very same
                -- improvement appear on every generation. Require the next
                -- intermediate to beat the failed forecast, but never count
                -- that forecast as an observed result or bar a final birth.
                if progress and actual.seedTotal>=before and progress.after>0 and progress.after<before then
                    miss=math.min(miss or math.huge,progress.after)
                end
            end
        end
        kept[m.completionToken]=true
        b.rework,b.redo=m.completionToken,kept
        -- This flag follows only an adopted birth. Neither an archived
        -- original nor a manually restarted slot receives it.
        b.reworkChild=true
        b.reworkBest,b.reworkMiss=previous,miss
        b.bridgeTried=tried
        if trip then
            b.bridgeKind,b.bridgeReturn,b.bridgeKey=trip.kind,trip.uid,trip.key
            b.bridgeVia,b.bridgeViaKind=trip.via,trip.viaKind
        end
    elseif next(kept) then
        intent.assign(b,kept,row.reworkFresh and row.reworkToken)
    end
    local saved,reason=prefs:setBuilds(builds,settings.generation,db)
    if not saved then return nil,reason end
    require("rework_history").birth(prefs,check,slot,m,row)
    return true,saved,b
end

function M.transfer(raw,job,store,prefs,settings,db)
    local row=job.index and job.rows and job.rows[job.index-1]
    if not (row and row.reworkToken) then return true end
    local uid,slot=job.lastBornId,row.buildSlot
    local goal=settings and settings.builds and settings.builds[slot]
    if not (goal and goal.rework==row.reworkToken and sameGoal(goal,job.policy.builds[slot])
        and raw and raw.nativeRoster and raw.pairSession
        and raw.pairSession==job.pairSession and raw.saveKey==job.saveKey and store and prefs) then return nil,"rebuild context changed" end
    local current=prefs:read()
    local active=current and current.builds and current.builds[slot]
    if not sameActive(active,goal) or current.generation~=settings.generation then
        return nil,"rebuild preferences changed"
    end
    local records,err=store:bind(raw)
    if not records then return nil,err end
    local m=store.live[uid]
    if row.reworkFresh then
        local original=store.live[row.reworkFresh]
        if row.reworkParent or not M.matches(goal,original) or not store:verified(original)
            or job.identities[original.id]~=original.pairIdentity
            or job.expected[original.id]~=require("batch").fingerprint(original) then
            return nil,"replacement original changed"
        end
    end
    if row.bridge and not M.validBridge(goal,row) then return nil,"invalid bridge outcome" end
    if not (m and not store.live[row.reworkParent] and m.kind==(row.bridge and row.bridge.kind or goal.species)
        and job.identities[uid]==m.pairIdentity
        and job.expected[uid]==require("batch").fingerprint(m)) then return nil,"unverified rebuild result" end
    local ok,saved,b=adopt(job.policy,store,prefs,settings,db,m,row)
    if not ok then return nil,saved end
    row.rebuiltToken=m.completionToken
    job.policy.builds[slot]=b
    if job.policy.autoFresh then job.policy.autoFresh[slot]=nil end
    if job.policy.bridgeOffers then job.policy.bridgeOffers[slot]=nil end
    job.policy.buildAnchors=job.policy.buildAnchors or {}
    job.policy.buildAnchors[uid]=slot
    require("parent_policy").bindBuilds(job.policy,raw.monsters)
    return true,saved
end
-- This is an explicit archive repair, never a continuation of the batch.
-- The menu receipt alone gives no authority. Re-read both the preference
-- generation and the journal against the freshly validated roster.
function M.recover(slot,shown,raw,policy,journal,store,prefs,settings,db)
    local goal=settings.builds and settings.builds[slot]
    if not (shown and shown.slot==slot and goal and goal.rework and goal.rework==shown.token
        and settings.monsterConsent and settings.buildsEnabled~=false and not settings.onlyTwoSkills
        and raw and (raw.nativeRoster or raw.itemRoster) and raw.pairSession and store) then return end
    local fresh=prefs:read()
    local active=fresh and fresh.builds and fresh.builds[slot]
    if not sameActive(active,goal) or not sameActive(policy.builds[slot],goal)
        or fresh.generation~=settings.generation or not store:bind(raw) then return end
    local history=journal:inspect(raw,policy,store)
    local found=history and history.rebuilds and history.rebuilds[slot]
    if not (found and found.slot==slot and found.id==shown.id and found.parent==shown.parent
        and found.token==goal.rework and found.fresh==shown.fresh and found.archived==shown.archived
        and (found.fresh or not store.live[found.parent])) then return end
    if found.bridge or shown.bridge then
        local left,right=found.bridge,shown.bridge
        if not (left and right and found.a==shown.a and found.b==shown.b
            and left.kind==right.kind and left.uid==right.uid and left.key==right.key
            and left.before==right.before and left.after==right.after and left.rank==right.rank
            and left.via==right.via and left.viaKind==right.viaKind and left.mateKind==right.mateKind) then return end
    end
    local m=store.live[found.id]
    if not (m and m.pairIdentity and (not m.completed or found.archived)
        and m.kind==(found.bridge and found.bridge.kind or goal.species)) then return end
    local row={buildSlot=slot,reworkToken=found.token,reworkProgress=true,archived=found.archived,
        bridge=found.bridge,species=m.kind,a=found.a,b=found.b}
    if found.fresh then row.reworkFresh=found.parent else row.reworkParent=found.parent end
    local ok,saved,b=adopt(policy,store,prefs,settings,db,m,row)
    if ok then policy.builds[slot]=b end
    return ok,saved,b
end
return M
