local assessment=require("build_assessment")
local tr = require("synth_locale").t
-- Count original living carriers once per individual. A child born in this batch
-- never creates extra permission to consume another original carrier.
local M={}
local buildRoster=require("build_roster")
local rework=require("build_rework")
local peak=require("build_peak")
local priorities=require("synthesis_priorities")
-- Field forecasts and recovery may start from raw preferences. Apply the
-- same gate as the workshop, without modifying the user's editable roster.
local function buildsEnabled(p)
    return p and not p.onlyTwoSkills and p.buildsEnabled~=false and p.monsterConsent~=false
end
function M.activeBuilds(p)
    if buildsEnabled(p) then return p.builds or {} end
    return {}
end
-- A saved reservation survives a missing carrier or a proposed substitute.
-- Release it only when the new child is adopted or the slot is cancelled.
-- A hold is never authorization to spend the member.
function M.otherBridgeHold(p,slot,id)
    if not id then return false end
    for other,b in pairs(M.activeBuilds(p)) do
        if other~=slot and (id==b.bridgeReturn or id==b.bridgeVia) then return true end
    end
    return false
end
local function bridgeHolds(p)
    p.bridgeHolds=nil
    local function hold(uid,slot)
        if not uid then return end
        local holds=p.bridgeHolds or {}
        holds[uid]=holds[uid] and holds[uid]~=slot and -1 or slot
        p.bridgeHolds=holds
    end
    for slot,b in pairs(M.activeBuilds(p)) do
        local body=p.buildBodies and p.buildBodies[slot]
        local offer=p.bridgeOffers and p.bridgeOffers[slot]
        hold(b.bridgeReturn,slot)
        hold(b.bridgeVia,slot)
        if offer and rework.matches(b,body) then
            hold(offer.uid,slot)
            hold(offer.via,slot)
        end
    end
end
function M.clearBridge(p,slot)
    if p.bridgeOffers then p.bridgeOffers[slot]=nil end
    bridgeHolds(p)
end
-- Offers exist for one search only, like autoFresh. Copy scalar evidence
-- instead of borrowing editable preview rows or keeping a live monster.
function M.pinBridge(p,slot,a,b,body,spare,plan,db,session,via)
    local goal=p.builds and p.builds[slot]
    if not (plan and goal and goal.rework and a and b and body and spare and db
        and p.buildAnchors and p.buildAnchors[body.id]==slot and rework.matches(goal,body)
        and (a.id==body.id or b.id==body.id) and spare.id==plan.uid
        and not M.otherBridgeHold(p,slot,spare.id) and not M.otherBridgeHold(p,slot,plan.via)
        and (not p.bridgeHolds or not p.bridgeHolds[spare.id] or p.bridgeHolds[spare.id]==slot)) then return end
    if plan.via and (not via or via.id~=plan.via or via.kind~=plan.viaKind or via.id==spare.id
        or via.id==a.id or via.id==b.id
        or p.bridgeHolds and p.bridgeHolds[via.id] and p.bridgeHolds[via.id]~=slot) then return end
    p.bridgeOffers=p.bridgeOffers or {}
    p.bridgeDb=db
    local offer={a=a.id,b=b.id,body=body.id,uid=spare.id,session=session,token=goal.rework,
        first=a.pairIdentity,second=b.pairIdentity,anchor=body.pairIdentity,spare=spare.pairIdentity,
        kind=plan.kind,key=plan.key,before=plan.before,after=plan.after,plus=plan.plus,
        ready=plan.ready,final=plan.final,via=plan.via,viaKind=plan.viaKind,viaPlus=plan.viaPlus,
        viaIdentity=plan.via and via.pairIdentity or nil,mateKind=plan.mateKind}
    p.bridgeOffers[slot]=offer
    bridgeHolds(p)
    return offer
end
-- Rebind to a full live snapshot even on resume. Never persist individual
-- IDs in shared preferences or derive completion from filtered parents.
function M.bindBuilds(p,monsters,raw,birthSlots)
    local previous=p.buildAnchors
    if birthSlots then
        -- Equivalent builds may be submitted in any order. Break ties in
        -- favour of the reviewed slot without promoting a weaker match or
        -- turning the newborn into a persistent lock.
        local retained={}
        for uid,slot in pairs(previous or {}) do retained[uid]=slot end
        previous=retained
        for uid,slot in pairs(birthSlots) do previous[uid]=slot end
    end
    p.buildAnchors,p.buildBodies,p.buildAdjustments,p.bridgeHolds=nil,nil,nil,nil
    p.seedCarriers,p.buildPending=nil,nil
    if raw then p.buildAncestry=nil end
    if not next(M.activeBuilds(p)) then
        p.buildLocks={}
        return {}
    end
    -- Re-evaluate eligibility without the last snapshot's build locks.
    -- A +100 parent may still be usable for a selected bestiary route.
    local ordinary={}
    for k,v in pairs(p) do ordinary[k]=v end
    ordinary.buildLocks=nil
    ordinary.protectTeam,ordinary.protectFavorite=p.protectTeam~=false,p.protectFavorite~=false
    local route
    if p.wantedIgnoreLimits and not p.onlyTwoSkills and p.wantedSpecies and p.wantedSpecies[1] then
        route=M.routePolicy(ordinary)
    end
    -- Keep this lookup local to the working policy. The batch rechecks
    -- survivors after each birth without rereading the on-disk pedigree.
    if raw and p.buildCarriers then
        raw.pedigree=raw.pedigree or require("species_pedigree").known(raw)
        local carrier=require("species_route_graph").carrier
        p.buildAncestry={}
        for uid,parents in pairs(raw.pedigree) do
            if parents[1] and parents[2] and p.buildCarriers[carrier(parents[1],parents[2])] then
                p.buildAncestry[uid]=carrier(parents[1],parents[2])
            end
        end
    end
    local pending,candidates={},{}
    -- A material can already have the requested pedigree but miss the
    -- final stat budget. Keep it in the unfinished assignment if it is
    -- the measured result of a carrier step. Never mark it completed.
    local carriers,progress={},{}
    -- Identify a young material for its training task only. Eligibility
    -- for an actual cross still uses the player's unchanged minimum.
    local training=setmetatable({minLevel=1},{__index=ordinary})
    local function carrierCost(m,slot)
        if not p.buildMaxPlus or not m.parents or not m.parents[2] or not M.eligible(m,training) then return end
        progress[slot]=progress[slot] or {}
        local cache=progress[slot]
        if cache[m]==nil then
            cache[m]=require("build_seed_route").progress(p,slot,m,cache) or false
        end
        -- Rank below a ready final pair and above a fresh founder.
        if cache[m] then return 80000-cache[m] end
    end
    -- Only compare alternate bodies for a contested, unfinished slot.
    -- A higher current score can be a dead end, while a second copy and
    -- a prepared complementary partner can reach the cap in one birth.
    -- This is a preference only. The game offer and F9 still gate use.
    local assigned,partners=nil,{}
    local function canFinish(m,slot)
        local spec,target=p.builds[slot],p.buildCaps[slot]
        local need=peak.complement(spec,m,p.buildFamilies)
        if not need or (m.level or 0)<(p.minLevel or 10) then return end
        local pool=partners[slot]
        if not pool then
            pool={}
            partners[slot]=pool
            for _,other in ipairs(monsters) do
                if (not assigned[other.id] or assigned[other.id]==slot)
                    and not (p.buildAncestry and p.buildAncestry[other.id]) and M.eligible(other,ordinary) then
                    local mask=peak.branch(spec,other,p.buildFamilies)
                    if mask then
                        pool[mask]=pool[mask] or {}
                        table.insert(pool[mask],other)
                    end
                end
            end
        end
        -- Binding also runs synchronously during batch rechecks. Bound
        -- comparisons of duplicate bodies here. The actual offer search
        -- still rates every valid mate for the retained body.
        local compare=candidates[slot]*#monsters<=4096
        local best,primary
        for part,group in pairs(pool) do
            if peak.fits(need,part) then
                for _,mate in ipairs(group) do
                    local _,_,after=priorities.enhancement(m,mate,target.rank)
                    if after==target.cap and (peak.predict(spec,m,mate,p.buildFamilies) or -1)>=peak.goalScore(spec,p.buildFamilies)
                        and (not spec.secondary or require("build_dual").canPair(spec,m,mate,p.buildFamilies)) then
                        local _,gap=M.numericLimits(m,mate,ordinary)
                        if gap==false then
                            if not compare then return true end
                            local quality,focus=peak.quality(spec,m,mate,p,slot)
                            if not best or quality>best or quality==best and focus>primary then
                                best,primary=quality,focus
                            end
                        end
                    end
                end
            end
        end
        return best~=nil,best,primary
    end
    local function cost(m)
        if p.buildCarriers and p.buildAncestry and p.buildAncestry[m.id] and M.flags(m,ordinary) then return 3 end
        if M.eligible(m,ordinary) then return 2 end
        if route and M.eligible(m,route) then return 1 end
        return 0
    end
    local function preference(m,slot)
        local c=peak.check(p,slot,m)
        -- Keep live completions and protected copies authoritative. An
        -- infeasible new birth must not pin an unrelated unfinished parent.
        if not m.completed and (not c or not c.met) and require("build_seed_mode").bound(p,slot) then return nil end
        local facts
        if c and c.met and not m.completed and assessment.budgeted(p) then
            facts=assessment.facts(p,slot,m,c)
            local verdict=assessment.admission(p,slot,m,facts)
            if verdict=="pending" then
                -- Keep one individual for verification. Do not give it
                -- the match bonus ahead of any verified graduate.
                pending[m.id]=pending[m.id] or {}
                pending[m.id][slot]="budget"
                return 0
            elseif verdict=="over" then
                local value=carrierCost(m,slot)
                if value then
                    carriers[m.id]=carriers[m.id] or {}
                    carriers[m.id][slot]=true
                end
                return value
            end
        end
        -- A completed individual can still satisfy a matching plan, including
        -- one that needs a book or training. Never turn it into a breeding
        -- anchor just because the user edited the slot or switched teams.
        if rework.matches(p.builds[slot],m) then
            pending[m.id]=pending[m.id] or {}
            pending[m.id][slot]=true
            return 0,c
        end
        if m.completed and c and not c.met then
            -- A legacy archive can predate the secondary goal. A previously
            -- verified target may also need a recheck after a scoring change.
            -- Neither case authorizes using this UID for a different build.
            local spec,old=p.builds[slot],m.archivedBuild
            if not (old and spec.secondary and (not old.secondary or old.secondary==spec.secondary) and not spec.redo
                and old.species==spec.species and old.focus==spec.focus and old.size==spec.size
                and c.known and c.score>=c.goal and m.plus==c.cap and not m.completionUnverified
                and #old.skills==#spec.skills) then return nil end
            local wanted={}
            for _,id in ipairs(spec.skills) do wanted[id]=true end
            for _,id in ipairs(old.skills) do if not wanted[id] then return nil end end
            return 50000,c
        end
        if c then
            if c.met then
                local edits=(c.nature and 0 or 1)+(c.size and 0 or 1)
                -- Keep a matching protected copy. For otherwise equal new
                -- matches, prefer the one needing fewer ordinary seeds.
                local held=p.buildLocks and p.buildLocks[m.id]==slot
                local seeds
                if facts then
                    if m.level==1 or m.level==100 then seeds=facts.immediateSeedTotal or facts.seedTotal end
                elseif p.buildSeedMode~="ignore" then seeds=require("build_growth").trainingCost(m,p,slot) end
                if seeds then seeds=require("build_seed_band").rank(p,slot,seeds) end
                local tie=held and 0 or .01+(seeds and seeds/(seeds+100) or 1)*.001
                return edits*10+(m.favorite and -1 or cost(m))+tie,c
            end
            pending[m.id]=pending[m.id] or {}
            pending[m.id][slot]=true
            if not c.known then return 180000,c end
            local guarded=not M.flags(m,ordinary) or p.buildAncestry and p.buildAncestry[m.id]
                or not M.validTrees(m.skills,p.onlyTwoSkills)
            local ready=peak.branch(p.builds[slot],m,p.buildFamilies)
            local penalty=guarded and 500 or 0
            if p.buildMaxPlus then
                if guarded or not c.direct then penalty=40000
                elseif not assigned then candidates[slot]=(candidates[slot] or 0)+1
                elseif candidates[slot]>1 then
                    local finish,quality,focus=canFinish(m,slot)
                    if finish then
                        penalty=quality==-math.huge and -30000 or -40000
                        -- A completed cross has the same target pedigree
                        -- and plus cap regardless of the body's old score.
                        if quality and quality>-math.huge then
                            return 60000-quality-focus/(focus+1000),c
                        end
                    end
                end
            end
            -- A future child will take its own book and size adjustment.
            -- Prefer a stronger foundation for equally advanced branches.
            local value=not guarded and c.direct and carrierCost(m,slot)
            if value then return value,c end
            local base=peak.foundation(m,p.buildFamilies)
            return 100000+(c.score>=c.goal and 0 or ready and 10000 or 20000)+(c.goal-c.score)*1000
                +(c.cap-m.plus)*4+penalty-base/(base+1000),c
        end
        local target=p.buildMaxPlus and p.buildCaps and p.buildCaps[slot]
        if m.completed then
            if target and (not m.plus or m.plus<target.cap) then return nil end
            return -2
        end
        if not target or not m.plus or m.plus>=target.cap then
            -- An existing favorite already fills this slot. Reordering the
            -- roster must not gradually star each equivalent spare.
            return m.favorite and -1 or cost(m)
        end
        pending[m.id]=pending[m.id] or {}
        pending[m.id][slot]=true
        if p.buildCarriers and p.buildAncestry and p.buildAncestry[m.id] then return 2000+target.cap-m.plus end
        -- Keep a fully enhanced match first. Otherwise prefer a usable
        -- body to a protected one, then the closest to its own rank cap.
        local protected=not M.flags(m,ordinary) or not M.validTrees(m.skills,p.onlyTwoSkills)
        return (protected and 1000 or 10)+(target.cap-m.plus)*4+cost(m)
    end
    -- The first pass defines which partners the second pass can consider.
    -- Using the previous *final* assignment here changes that pool when
    -- F9 rebinds identical slots. Break ties by UID for this pass, then
    -- prefer the existing slot only among equally good final solutions.
    local finished,locked=buildRoster.match(p.builds,monsters,preference)
    for slot,count in pairs(candidates) do
        local uid=finished[slot]
        if count>1 and uid and pending[uid] and pending[uid][slot] then
            assigned=locked
            finished,locked=buildRoster.match(p.builds,monsters,preference,previous)
            break
        end
    end
    if previous and not assigned then
        -- A single viable candidate or a legacy build needs no partner
        -- comparison. Preserve surviving slots across a verified birth.
        finished,locked=buildRoster.match(p.builds,monsters,preference,previous)
    end
    for uid,slot in pairs(locked) do
        if carriers[uid] and carriers[uid][slot] then
            -- A routing preference only. No exception to normal limits,
            -- no persistent lock, and no permission to use an archive.
            p.seedCarriers=p.seedCarriers or {}
            p.seedCarriers[uid]=slot
            locked[uid],finished[slot]=nil,nil
        elseif pending[uid] and pending[uid][slot] then
            -- Once the requested talents are together, this individual can
            -- only move forward on its own slot, never become an X donor.
            p.buildAnchors=p.buildAnchors or {}
            p.buildAnchors[uid]=slot
            if pending[uid][slot]=="budget" then
                p.buildPending=p.buildPending or {}
                p.buildPending[slot]=uid
            end
            locked[uid],finished[slot]=nil,nil
        end
    end
    p.buildLocks=locked
    if p.buildAnchors then p.buildBodies={} end
    for _,m in ipairs(monsters) do
        local slot=p.buildAnchors and p.buildAnchors[m.id]
        if slot then p.buildBodies[slot]=m end
        local done=locked[m.id]
        local c=done and peak.check(p,done,m)
        if c and c.met and not c.strict then
            p.buildAdjustments=p.buildAdjustments or {}
            p.buildAdjustments[m.id]=done
        end
    end
    bridgeHolds(p)
    if p.buildSeedMode=="best" then require("build_seed_band").refresh(p,monsters) end
    return finished
end
-- The executable cap is 100 only for the explicitly enabled top setting.
function M.effectiveMax(p)
    return math.min(p.maxPlus or 0,p.protectMaxPlus==false and 100 or 99)
end
-- F6 and field forecasts start from live stock. A policy from a previous
-- preview may contain one-scan authorizations and assignments. Rebind them
-- from the roster, keeping manual/recovery blocks, saved return carriers,
-- configured goals and reserve floors. F9 still copies the exact preview.
function M.forScan(p)
    if type(p)=="table" and (p.materialClaims or p.autoFresh or p.bridgeOffers or p.buildAnchors
        or p.buildBodies or p.buildAdjustments or p.buildLocks) then
        local clean={}
        for k,v in pairs(p) do clean[k]=v end
        clean.materialClaims,clean.autoFresh,clean.bridgeOffers=nil,nil,nil
        clean.buildBodies,clean.buildAdjustments,clean.buildPending=nil,nil,nil
        if type(p.buildAnchors)=="table" then clean.buildAnchors=nil end
        if type(p.buildLocks)=="table" then clean.buildLocks=nil end
        p=clean
    end
    return M.copy(p)
end
function M.copy(p)
    if p==nil then p={} end
    if type(p)~="table" then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
    local minLevel=p.minLevel
    if minLevel==nil then minLevel=10 end
    if math.type(minLevel)~="integer" or minLevel<10 or minLevel>100 then return nil,tr("最低亲本等级须为 10 到 100", "Minimum parent level must be between 10 and 100.") end
    local max=p.maxPlus
    if max==nil then max=0 end
    local gap=p.maxPointGap
    if math.type(max)~="integer" or max<0 or max>100 or
        (gap~=nil and (math.type(gap)~="integer" or gap<0 or gap>9999)) or
        (p.onlyTwoSkills~=nil and type(p.onlyTwoSkills)~="boolean") or
        (p.wantedIgnoreLimits~=nil and type(p.wantedIgnoreLimits)~="boolean") or
        (p.protectTeam~=nil and type(p.protectTeam)~="boolean") or
        (p.protectMaxPlus~=nil and type(p.protectMaxPlus)~="boolean") or
        (p.protectFavorite~=nil and type(p.protectFavorite)~="boolean") or
        (p.builds~=nil and type(p.builds)~="table") or
        (p.buildsEnabled~=nil and type(p.buildsEnabled)~="boolean") or
        (p.buildMaxPlus~=nil and type(p.buildMaxPlus)~="boolean") or
        (p.buildTrain~=nil and type(p.buildTrain)~="boolean") or
        -- Zero-only remains a projection for offline bound checks. The
        -- settings reader accepts only the two playable policies.
        (p.buildSeedMode~=nil and p.buildSeedMode~="strict" and not require("build_seed_mode").code[p.buildSeedMode]) or
        (p.buildCaps~=nil and type(p.buildCaps)~="table") or
        (p.buildAnchors~=nil and type(p.buildAnchors)~="table") or
        (p.buildLocks~=nil and type(p.buildLocks)~="table") or
        (p.blockedParents~=nil and type(p.blockedParents)~="table") or
        (p.thresholds~=nil and type(p.thresholds)~="table") then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
    max=M.effectiveMax(p)
    local result={minLevel=minLevel,maxPlus=max,maxPointGap=gap,onlyTwoSkills=p.onlyTwoSkills==true,protectTeam=p.protectTeam~=false,
        protectFavorite=p.protectFavorite~=false,protectMaxPlus=max<100,
        thresholds={},wantedSpecies=not p.onlyTwoSkills and p.wantedSpecies or {},
        wantedIgnoreLimits=p.wantedIgnoreLimits==true and not p.onlyTwoSkills}
    result.treeLocks,result.xGoals,result.coopRare={},{},{}
    if p.blockedParents then
        result.blockedParents={}
        for uid,held in pairs(p.blockedParents) do
            if held then result.blockedParents[uid]=true end
        end
    end
    result.builds,result.buildLocks=buildRoster.copy(M.activeBuilds(p)),{}
    result.buildMaxPlus=p.buildMaxPlus==true
    result.buildTrain=p.buildTrain==true
    result.buildSeedMode=p.buildSeedMode
    -- Availability belongs to the scan. A later inventory check replaces
    -- the table instead of changing the policy behind a reviewed pair.
    result.reworkItems=p.reworkItems
    result.materialItems=p.materialItems
    if buildsEnabled(p) then
        result.buildFamilies=p.buildFamilies
        result.buildBodies=p.buildBodies
        result.buildCarriers=p.buildCarriers
        if p.bridgeOffers then
            result.bridgeDb,result.bridgeOffers=p.bridgeDb,{}
            for slot,offer in pairs(p.bridgeOffers) do
                local copy={}
                for k,v in pairs(offer) do copy[k]=v end
                result.bridgeOffers[slot]=copy
            end
        end
        if p.autoFresh then
            result.autoFresh={}
            for slot,v in pairs(p.autoFresh) do
                result.autoFresh[slot]={a=v.a,b=v.b,original=v.original,token=v.token,session=v.session,
                    first=v.first,second=v.second,anchor=v.anchor,improving=v.improving,before=v.before,after=v.after}
            end
        end
        for uid,slot in pairs(p.buildLocks or {}) do result.buildLocks[uid]=slot end
    end
    if buildsEnabled(p) and (result.buildMaxPlus or p.buildCaps) then
        if p.buildCaps then
            result.buildCaps={}
            for slot,target in pairs(p.buildCaps) do
                local rank=type(target)=="table" and target.rank
                local cap=priorities.cap(rank)
                if not cap then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
                result.buildCaps[slot]={rank=rank,cap=cap,key=target.key}
            end
        end
        if p.buildAnchors then
            result.buildAnchors={}
            for uid,slot in pairs(p.buildAnchors) do
                if not (result.buildCaps and result.buildCaps[slot] and result.builds and result.builds[slot]) then
                    return nil,tr("亲本保护设置无效", "Invalid parent protection settings.")
                end
                result.buildAnchors[uid]=slot
                if p.buildPending and p.buildPending[slot]==uid then
                    result.buildPending=result.buildPending or {}
                    result.buildPending[slot]=uid
                end
            end
        end
    end
    if not result.builds then return nil,tr("毕业怪物或技能无效。","Invalid monster or talents for this build.") end
    if type(p.buildAdjustments)=="table" then
        for uid,slot in pairs(p.buildAdjustments) do
            if result.buildLocks[uid]==slot then
                result.buildAdjustments=result.buildAdjustments or {}
                result.buildAdjustments[uid]=slot
            end
        end
    end
    bridgeHolds(result)
    result.family,result.families,result.custom=p.family,p.families,p.custom
    for _,goal in ipairs(result.wantedSpecies) do
        if type(p.xGoals)=="table" and p.xGoals[goal]==true then result.xGoals[goal]=true end
        if type(p.treeLocks)=="table" and p.treeLocks[goal]==true then result.treeLocks[goal]=true end
    end
    for id,n in pairs(p.thresholds or {}) do
        if type(id)~="string" or id=="" or math.type(n)~="integer" or n<0 then return nil,tr("技能预留设置无效", "Invalid talent reserve settings.") end
        if n>0 then result.thresholds[id]=n end
    end
    -- The co-op badge and the F9 loss report also apply with a zero
    -- reserve. Only positive thresholds enforce a floor.
    if type(p.coopRare)=="table" then
        for id,active in pairs(p.coopRare) do if active then result.coopRare[id]=true end end
    end
    if next(result.thresholds) then result.materialClaims=p.materialClaims end
    return result
end
local function tree(s)
    if type(s)=="table" then return s.id end
    return s
end
function M.validTrees(skills,onlyTwo)
    if type(skills)~="table" then return false end
    local n=#skills
    if n<1 or n>3 or (onlyTwo and n~=2) then return false end
    for i=1,n do
        local id=tree(skills[i])
        if type(id)~="string" and math.type(id)~="integer" then return false end
        if type(id)=="string" and (id=="" or id:find("%z")) then return false end
        for j=1,i-1 do if id==tree(skills[j]) then return false end end
    end
    return true
end
function M.stock(monsters)
    local result={}
    for _,m in ipairs(monsters) do
        local seen={}
        for _,s in ipairs(m.skills) do
            local id=tree(s)
            if id and not seen[id] then result[id]=(result[id] or 0)+1; seen[id]=true end
        end
    end
    return result
end
function M.capStock(stock,original)
    if not original then return stock end
    local capped={}
    for id,n in pairs(stock) do capped[id]=math.min(n,original[id] or 0) end
    return capped
end
function M.key(p,id)
    return p and p.family and p.family[id] or id
end
function M.poolCount(stock,p,id)
    local members=p and p.families and p.families[M.key(p,id)]
    if not members then return stock[id] or 0 end
    local n=0
    for _,member in ipairs(members) do n=n+(stock[member] or 0) end
    return n
end
function M.poolUse(held,p)
    if not p.family or not next(p.family) then return held end
    local totals={}
    for id,n in pairs(held) do
        local key=M.key(p,id)
        totals[key]=(totals[key] or 0)+n
    end
    return totals
end
function M.budget(stock,p)
    local result={}
    for id,n in pairs(p.thresholds) do result[id]=math.max(0,M.poolCount(stock,p,id)-n) end
    return result
end
-- A protected copy may move to a different tier, but each copy still
-- requires a distinct native slot. Exact goals and materials are seated first.
function M.pinFamilies(held,p,quota,required,targets,innate)
    if not p.family or not next(p.family) then return true end
    local seen={}
    for id in pairs(held) do
        local key=p.family[id]
        if key and quota[key] and not seen[key] then
            seen[key]=true
            local members=p.families[key]
            local need=M.poolCount(held,p,key)-quota[key]
            for _,member in ipairs(members) do if required[member] then need=need-1 end end
            for i=#members,1,-1 do
                if need<=0 then break end
                local member=members[i]
                if not required[member] and (held[member] or targets[member] or member==innate) then
                    required[member]=true
                    need=need-1
                end
            end
            if need>0 then return false end
        end
    end
    return true
end
function M.flags(m,p)
    local retry=m.completed and p.buildAnchor==m.id and rework.anchor(p,m)
    if m.completed and not retry then return false end
    if p.bridgeHolds and p.bridgeHolds[m.id] and p.bridgeHolds[m.id]~=p.bridgeSlot then return false end
    if p.blockedParents and p.blockedParents[m.id] then return false end
    if p.buildLocks and p.buildLocks[m.id] then return false end
    if p.buildAnchors and p.buildAnchors[m.id] and
        (p.buildAnchor~=m.id or (p.buildAncestry and p.buildAncestry[m.id])
            or p.buildPending and p.buildPending[p.buildAnchors[m.id]]==m.id) then return false end
    if m.protected~=false and not (m.protected==true and (m.party or m.reserve or m.favorite)) then return false end
    return not (p.protectTeam and (m.party or m.reserve)) and not (p.protectFavorite and m.favorite and not retry)
end
-- Use this wider policy for finding and explaining rare recipes. Only forRow
-- can authorize executing one, and only for a currently selected target.
function M.routePolicy(p)
    local route={}
    for k,v in pairs(p) do route[k]=v end
    route.maxPlus,route.protectMaxPlus,route.maxPointGap=100,false,nil
    return route
end
-- Only the solver's pinned steps can spend a selected X route's talent
-- reserves. A direct shared X birth may have another goal as its owner.
function M.isUnlock(p,row)
    if not (p and p.xGoals and row and row.wantedTarget and not p.onlyTwoSkills) then return false end
    local authorized=row.xRouteGoal
    if authorized then
        if authorized~=row.wantedTarget or not p.xGoals[authorized] then return false end
    elseif not (row.wantedFinal==true and p.xGoals[row.species]) then return false end
    for _,id in ipairs(p.wantedSpecies or {}) do
        if row.wantedTarget==id then return true end
    end
    return false
end
-- For screening candidates only. Execution must still authorize the row.
function M.unlockPolicy(p)
    return setmetatable({xUnlock=true},{__index=p})
end
-- Only an active build can use its allocation. This never grants an X
-- route's numeric overrides or access to its reserved individuals.
function M.isBuild(p,row)
    local goal=row and p.builds and p.builds[row.buildSlot]
    return goal and row.buildTarget==goal.species and type(row.buildRequired)=="table"
        and (not row.bridge or rework.validBridge(goal,row))
        and not (row.wantedTarget or row.wantedFinal or row.xRouteGoal or row.carrySkills
            or row.goalSkill or row.materialParent)
        and (not row.buildFinal or row.species==goal.species)
end
-- An outbound row must identify its retained carrier species and the spare
-- that will restore the target. An inbound row must use the verified child
-- and the live partner selected for this return.
function M.bridgePin(p,row)
    local slot=row and row.buildSlot
    local pin=slot and p.bridgeOffers and p.bridgeOffers[slot]
    local goal=pin and p.builds[slot]
    local body=goal and p.buildBodies and p.buildBodies[slot]
    if not (goal and pin.token==goal.rework and p.buildMaxPlus and goal.focus
        and pin.ready and pin.a==row.a and pin.b==row.b and pin.a~=pin.b
        and body and body.id==pin.body and rework.matches(goal,body)
        and p.buildAnchors and p.buildAnchors[body.id]==slot and body.pairIdentity==pin.anchor
        and not M.otherBridgeHold(p,slot,pin.uid) and not M.otherBridgeHold(p,slot,pin.via)
        and p.bridgeHolds and p.bridgeHolds[pin.uid]==slot and M.isBuild(p,row)) then return end
    local other=body.id==pin.a and pin.b or pin.a
    local bridge=row.bridge
    if goal.bridgeKind and not goal.bridgeVia then
        if not bridge and row.buildFinal and pin.kind==goal.bridgeKind and other==pin.uid then return pin end
    elseif bridge and pin.kind==bridge.kind and pin.key==bridge.key and pin.uid==bridge.uid
        and pin.via==bridge.via and pin.viaKind==bridge.viaKind and pin.mateKind==bridge.mateKind
        and (not pin.via or p.bridgeHolds[pin.via]==slot)
        and (not goal.bridgeVia or goal.bridgeVia==other and p.bridgeHolds[other]==slot
            and pin.kind==goal.bridgeKind and pin.mateKind==goal.bridgeViaKind)
        and pin.before==bridge.before and pin.after==bridge.after and pin.uid~=pin.a and pin.uid~=pin.b then
        return pin
    end
end
-- Only a same-slot improvement may consume a correct build. The native
-- exception for an above-limit enhancement requires the same species.
local function anchorFor(p,row)
    if not (p.buildMaxPlus and p.buildAnchors and (row.buildFinal or row.bridge or row.seedStep) and M.isBuild(p,row)) then return end
    local slot=row.buildSlot
    if (row.bridge or p.builds[slot].bridgeKind) and not M.bridgePin(p,row) then return end
    for _,id in ipairs(p.builds[slot].skills) do if not row.buildRequired[id] then return end end
    if p.buildAnchors[row.a]==slot then return row.a end
    if p.buildAnchors[row.b]==slot then return row.b end
end
-- The only exception to the completion lock is the exact, named body
-- of a reviewed build row. The partner never inherits this permission.
function M.reworkParent(p,row,a,b)
    if not a or not b or a.id~=row.a or b.id~=row.b or a.completed and b.completed then return end
    local m=a.completed and a or b.completed and b
    if not (m and rework.anchor(p,m) and anchorFor(p,row)==m.id) then return end
    if m.kind==row.species and not row.bridge then return m.id end
    local pin=M.bridgePin(p,row)
    if pin and pin.body==m.id and a.pairIdentity==pin.first and b.pairIdentity==pin.second
        and m.plus and m.plus<=M.effectiveMax(p) then
        local other=a==m and b or a
        local goal=p.builds[row.buildSlot]
        if goal.bridgeVia then
            if other.id==goal.bridgeVia and other.kind==goal.bridgeViaKind then return m.id end
        elseif other.kind==row.species then return m.id end
    end
end
-- A checked alternative never gains permission to consume the old copy.
-- Require the exact proposed pair, the locked live original and the full
-- target again at preview, F9 and execution. An unrelated row or an F5
-- receipt has no proposal and cannot authorize a replacement.
function M.freshOriginal(p,row,a,b)
    local slot=row.buildSlot
    local pin=slot and p.autoFresh and p.autoFresh[slot]
    local goal=pin and p.builds[slot]
    local cap=pin and p.buildCaps and p.buildCaps[slot]
    local original=pin and p.buildBodies and p.buildBodies[slot]
    if not (pin and cap and goal and goal.focus and not goal.bridgeKind and p.buildMaxPlus and row.buildFinal and M.isBuild(p,row)
        and a and b and a.id==row.a and b.id==row.b and row.a==pin.a and row.b==pin.b
        and not a.completed and not b.completed and pin.token==goal.rework
        and rework.matches(goal,original) and pin.original==original.id
        and not (p.blockedParents and p.blockedParents[pin.original])
        and pin.anchor and original.pairIdentity==pin.anchor
        and pin.first and pin.second and a.pairIdentity==pin.first and b.pairIdentity==pin.second
        and p.buildAnchors and p.buildAnchors[pin.original]==slot
        and not p.buildAnchors[a.id] and not p.buildAnchors[b.id]) then return end
    for _,id in ipairs(goal.skills) do if not row.buildRequired[id] then return end end
    if pin.improving==true then
        local step=require("build_condition").progress(p,slot,a,b)
        if step and step.before==pin.before and step.after==pin.after then return pin.original end
    elseif pin.improving==nil and rework.freshFits(p,slot,a,b) then return pin.original end
end
function M.validBuildGain(p,row,a,b)
    local held=p.bridgeHolds
    local goal=row.buildSlot and p.builds and p.builds[row.buildSlot]
    if row.buildSlot and p.buildPending and p.buildPending[row.buildSlot] then return false end
    if row.seedStep~=nil and not require("build_seed_step").validate(p,row,a,b) then return false end
    local crossing=row.bridge or goal and goal.bridgeKind
    local completed=(a and a.completed) or (b and b.completed)
    local authorized=completed and M.reworkParent(p,row,a,b)
    if not crossing and goal and p.autoFresh and p.autoFresh[row.buildSlot] and not M.freshOriginal(p,row,a,b) then return false end
    if crossing or held and (held[row.a] or held[row.b]) then
        if not (crossing and authorized and M.bridgePin(p,row)) then return false end
    end
    if completed and not authorized then return false end
    local fresh=goal and goal.rework and row.buildFinal and not authorized
    if fresh and not M.freshOriginal(p,row,a,b) then return false end
    if (p.buildLocks or {})[row.a] or (p.buildLocks or {})[row.b] then return false end
    -- A different recipe earlier in this batch may already have finished
    -- the slot. Its queued pair must not spend two unrelated parents.
    if row.buildSlot then
        for _,slot in pairs(p.buildLocks or {}) do
            if slot==row.buildSlot then return false end
        end
    end
    if fresh or not p.buildAnchors then return true end
    local left,right=p.buildAnchors[row.a],p.buildAnchors[row.b]
    if not left and not right then
        if row.buildSlot then
            for _,slot in pairs(p.buildAnchors) do
                if slot==row.buildSlot then
                    local body=p.buildBodies and p.buildBodies[slot]
                    if row.buildFinal and M.isBuild(p,row) then
                        for _,id in ipairs(p.builds[slot].skills) do if not row.buildRequired[id] then return false end end
                        return peak.replacement(p,slot,body,a,b)
                    end
                    return not row.buildFinal and M.isBuild(p,row) and body and M.anchorEligible(body,p)
                        and (row.seedStep~=nil or peak.partner(p,slot,body,a,b,row.species)) or false
                end
            end
        end
        return true
    end
    if not a or not b or (left and right) or a.id~=row.a or b.id~=row.b then return false end
    local target=p.buildCaps and p.buildCaps[left or right]
    local anchor=left and a or b
    if crossing then
        return target and not (p.buildAncestry and (p.buildAncestry[a.id] or p.buildAncestry[b.id]))
            and not (p.buildAnchors and p.buildAnchors[row.a] and p.buildAnchors[row.b])
    end
    if not target or anchorFor(p,row)~=anchor.id
        or (p.buildAncestry and p.buildAncestry[anchor.id]) then return false end
    if anchor.kind~=row.species then
        return row.seedStep==1 and anchor.plus<=M.effectiveMax(p)
            and not anchor.completed and not anchor.completionUnverified
            and require("build_seed_step").transfer(p,left or right)==peak.catalogKey(row.species,p.buildFamilies)
            or false
    end
    local _,_,after=priorities.enhancement(a,b,target.rank)
    if row.seedStep then return after and after>=anchor.plus and not anchor.completed end
    return peak.gain(p,left or right,anchor,left and b or a,after)
end
function M.anchorEligible(m,p)
    local slot=p.buildAnchors and p.buildAnchors[m.id]
    if not slot or not p.buildMaxPlus then return false end
    local c=peak.check(p,slot,m)
    if c and not (c.breed and (c.direct or c.reworking and p.buildSeedMode and m.plus<=M.effectiveMax(p)
        or not m.completed and not m.completionUnverified and require("build_seed_step").transfer(p,slot))) then return false end
    return M.eligible(m,setmetatable({buildAnchor=m.id},{__index=p}))
end
function M.forRow(p,row)
    if M.isBuild(p,row) then
        local slot=M.bridgePin(p,row) and row.buildSlot
        return setmetatable({buildUse=true,buildAnchor=anchorFor(p,row),bridgeSlot=slot},{__index=p})
    end
    if row and row.wantedTarget and not p.onlyTwoSkills then
        for _,id in ipairs(p.wantedSpecies or {}) do
            if row.wantedTarget==id then
                local rule=p.wantedIgnoreLimits and M.routePolicy(p) or p
                if M.isUnlock(p,row) then return M.unlockPolicy(rule) end
                return rule
            end
        end
    end
    return p
end
local function ownBuildParent(m,p)
    if p.buildAnchor==nil or p.buildAnchor~=m.id then return false end
    if m.plus<100 then return true end
    -- Ordinary +100 protection stays in force for every donor. Only a
    -- verified X build may breed itself at cap to finish its lineage.
    -- validBuildGain checks the exact offer and retained talents again.
    local slot=p.buildMaxPlus and p.buildAnchors and p.buildAnchors[m.id]
    local c=slot and m.plus==100 and peak.check(p,slot,m)
    return c and c.known and c.direct and c.cap==100 and c.breed or false
end
function M.structural(m,p)
    return m and math.type(m.level)=="integer" and m.level>=(p.minLevel or 10) and math.type(m.plus)=="integer"
        and m.plus>=0 and (m.plus<=M.effectiveMax(p) or ownBuildParent(m,p))
        and M.validTrees(m.skills,p.onlyTwoSkills)
end
function M.eligible(m,p,quota)
    -- A talent floor protects copies, not every individual carrying one.
    return M.structural(m,p) and M.flags(m,p)
end

-- Mirrors eligibility in a fixed order so the rows add up to the roster.
-- SP distance is pair-specific and must never count as a rejected monster.
function M.explain(monsters,p,blocked)
    local c={total=#monsters,eligible=0,level=0,atLevel=0,maxPlus=0,maxed=0,favorite=0,
        team=0,trees=0,locked=0,other=0,minLevel=p.minLevel or 10,plusCap=p.maxPlus,gap=p.maxPointGap}
    for _,m in ipairs(monsters) do
        if math.type(m.level)=="integer" and m.level>=c.minLevel then c.atLevel=c.atLevel+1 end
        local reason
        if math.type(m.level)~="integer" or math.type(m.plus)~="integer" or m.plus<0 then reason="other"
        elseif m.completed then reason="locked"
        elseif m.level<c.minLevel then reason="level"
        elseif p.protectTeam and (m.party or m.reserve) then reason="team"
        elseif p.protectFavorite and m.favorite then reason="favorite"
        elseif m.plus==100 and p.protectMaxPlus then reason="maxed"
        elseif m.plus>M.effectiveMax(p) then reason="maxPlus"
        elseif not M.validTrees(m.skills,p.onlyTwoSkills) then reason="trees"
        elseif (p.buildLocks and p.buildLocks[m.id]) or (p.buildAnchors and p.buildAnchors[m.id]) then reason="locked"
        elseif (blocked and blocked[m.id]) or (p.blockedParents and p.blockedParents[m.id]) then reason="locked"
        elseif not M.flags(m,p) then reason="other"
        else reason="eligible" end
        c[reason]=c[reason]+1
    end
    return c
end
local function points(m)
    if math.type(m.unspent)~="integer" or m.unspent<0 or type(m.skills)~="table" then return end
    local sum=m.unspent
    for _,s in ipairs(m.skills) do
        if type(s)~="table" or math.type(s.points)~="integer" or s.points<0 then return end
        sum=sum+s.points
    end
    return sum
end

-- Two distinct parents in the same band always pass the ordinary pair
-- filter, even if both carry the same talent. All other pairs use M.pair.
function M.replayBand(m,p,quota)
    if not M.eligible(m,p,quota) then return end
    for _,skill in ipairs(m.skills) do
        if p.family and p.family[tree(skill)] and quota[p.family[tree(skill)]] then return end
        local available=quota[tree(skill)]
        if available and available<2 then return end
    end
    if not p.maxPointGap then return 0 end
    local sp=points(m)
    if sp then return sp//(p.maxPointGap+1) end
end
function M.numericLimits(a,b,p)
    if not a or not b then return end
    local cap=M.effectiveMax(p)
    local plus
    if p.protectMaxPlus~=false and (a.plus==100 or b.plus==100) then plus="maxed"
    elseif (a.plus and a.plus>cap) or (b.plus and b.plus>cap) then plus="maxPlus" end
    if p.maxPointGap then
        local x,y=points(a),points(b)
        return plus,x and y and math.abs(x-y)>p.maxPointGap
    end
    return plus,false
end
function M.online(p,id)
    return p.coopRare and (p.coopRare[id] or p.coopRare[M.key(p,id)])
end
-- Review the actual IDs separately from the family allowance. An
-- upgrade can preserve the family but consume its last lower tier.
local function onlineLoss(p,a,b,selected)
    if not next(p.coopRare or {}) then return end
    local lost,returned=nil,{}
    for _,s in ipairs(selected) do returned[tree(s)]=true end
    for id,n in pairs(M.stock({a,b})) do
        if M.online(p,id) then
            local used=n-(returned[id] and 1 or 0)
            if used>0 then lost=lost or {}; lost[id]=used end
        end
    end
    return lost
end
function M.pair(a,b,p,quota,debit,selected)
    if not M.eligible(a,p,quota) or not M.eligible(b,p,quota) or a.id==b.id then return false end
    if p.maxPointGap then
        local x,y=points(a),points(b)
        if not x or not y then return false end
        if math.abs(x-y)>p.maxPointGap then return false,"gap" end
    end
    if next(quota) then
        local need={}
        for _,m in ipairs({a,b}) do
            for _,s in ipairs(m.skills) do
                local id=M.key(p,tree(s))
                if quota[id] then
                    need[id]=(need[id] or 0)+1
                end
            end
        end
        -- One return per distinct native tier, up to three slots total.
        -- During verification only the actual child can offset its own
        -- parents' consumption, never an unrelated birth later in the batch.
        local returns,seen={},{}
        if selected then
            for _,s in ipairs(selected) do
                local id=tree(s)
                if not seen[id] then
                    local key=M.key(p,id)
                    returns[key]=(returns[key] or 0)+1
                    seen[id]=true
                end
            end
        end
        local slots,breach=0,nil
        for id,n in pairs(need) do
            local hard=not p.buildUse and (not p.xUnlock or (p.coopRare and p.coopRare[id]))
            if hard then slots=slots+math.max(0,n-quota[id]) end
            local capacity=p.families and p.families[id] and #p.families[id] or 1
            local loss=math.max(0,n-(selected and (returns[id] or 0) or capacity))
            if hard and (loss>quota[id] or slots>3) then return false,"reserve" end
            if loss>quota[id] then
                breach=breach or {}
                local members=p.families and p.families[id]
                if selected and members then
                    -- The review and the last-copy warning use actual lost
                    -- talents. A family key may never have been in the ranch.
                    local held=M.stock({a,b})
                    local left=loss-quota[id]
                    for i=#members,1,-1 do
                        local tier=members[i]
                        local cost=math.min(left,(held[tier] or 0)-(seen[tier] and 1 or 0))
                        if cost>0 then breach[tier]=cost;left=left-cost end
                        if left==0 then break end
                    end
                else breach[id]=loss-quota[id] end
            end
            need[id]=loss
        end
        -- An unlock spends the same surplus as any other row. It can
        -- neither create credit nor make the next pair inherit its debt.
        if debit then for id,n in pairs(need) do quota[id]=math.max(0,quota[id]-n) end end
        return true,nil,breach
    end
    return true
end
function M.limit(rows,context,provisional)
    if not context then return rows end
    local quota=M.budget(context.stock,context.policy)
    local allowed,unlocked={},{}
    local function accept(row)
        -- Releasing a route claim cannot release an independent live lock.
        if context.blocked and (context.blocked[row.a] or context.blocked[row.b]) then return end
        local a,b=context.originalById[row.a],context.originalById[row.b]
        if not a or not b or not M.validBuildGain(context.policy,row,a,b) then return end
        local rule=M.forRow(context.policy,row)
        -- Two unrelated pedigree branches may legitimately produce the
        -- same species. Deduplicate first registrations, never carriers.
        local first=rule.xUnlock and row.wantedFinal and context.policy.xGoals[row.species]
        if first and unlocked[row.species] then return end
        local selected
        if not provisional then selected=row.skills or {} end
        local ok,_,loss=M.pair(a,b,rule,quota,true,selected)
        if ok then
            if first then unlocked[row.species]=true end
            if not provisional then
                row.xReserveLoss=rule.xUnlock and loss or nil
                row.buildReserveLoss=rule.buildUse and loss or nil
                row.buildOnlineLoss=rule.buildUse and onlineLoss(rule,a,b,selected) or nil
            end
            allowed[#allowed+1]=row
        end
    end
    if next(context.policy.xGoals or {}) then
        for _,row in ipairs(rows) do if M.isUnlock(context.policy,row) then accept(row) end end
        for _,row in ipairs(rows) do if not M.isUnlock(context.policy,row) then accept(row) end end
    else
        for _,row in ipairs(rows) do accept(row) end
    end
    return allowed
end
return M
