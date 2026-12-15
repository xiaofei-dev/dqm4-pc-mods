local tr = require("synth_locale").t
-- Count original living carriers once per individual. A child born in this batch
-- never creates extra permission to consume another original carrier.
local M={}
local buildRoster=require("build_roster")
local priorities=require("synthesis_priorities")
-- Rebind to a full live snapshot even on resume. Never persist individual
-- IDs in shared preferences or derive completion from filtered parents.
function M.bindBuilds(p,monsters,raw)
    local previous=p.buildMaxPlus and p.buildAnchors
    p.buildAnchors=nil
    if raw then p.buildAncestry=nil end
    if not (p.builds and next(p.builds)) then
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
    local pending={}
    local function cost(m)
        if p.buildCarriers and p.buildAncestry and p.buildAncestry[m.id] and M.flags(m,ordinary) then return 3 end
        if M.eligible(m,ordinary) then return 2 end
        if route and M.eligible(m,route) then return 1 end
        return 0
    end
    local finished,locked=buildRoster.match(p.builds,monsters,function(m,slot)
        local target=p.buildMaxPlus and p.buildCaps and p.buildCaps[slot]
        if not target or not m.plus or m.plus>=target.cap then
            -- An existing favorite already fills this slot. Reordering the
            -- roster must not gradually star each equivalent spare.
            return m.favorite and -1 or cost(m)
        end
        pending[m.id]=true
        if p.buildCarriers and p.buildAncestry and p.buildAncestry[m.id] then return 2000+target.cap-m.plus end
        -- Keep a fully enhanced match first. Otherwise prefer a usable
        -- body to a protected one, then the closest to its own rank cap.
        local protected=not M.flags(m,ordinary) or not M.validTrees(m.skills,p.onlyTwoSkills)
        return (protected and 1000 or 10)+(target.cap-m.plus)*4+cost(m)
    end,previous)
    for uid,slot in pairs(locked) do
        if pending[uid] then
            -- Once the requested talents are together, this individual can
            -- only move forward on its own slot, never become an X donor.
            p.buildAnchors=p.buildAnchors or {}
            p.buildAnchors[uid]=slot
            locked[uid],finished[slot]=nil,nil
        end
    end
    p.buildLocks=locked
    return finished
end
-- The executable cap is 100 only for the explicitly enabled top setting.
function M.effectiveMax(p)
    return math.min(p.maxPlus or 0,p.protectMaxPlus==false and 100 or 99)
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
        (p.buildMaxPlus~=nil and type(p.buildMaxPlus)~="boolean") or
        (p.buildCaps~=nil and type(p.buildCaps)~="table") or
        (p.buildAnchors~=nil and type(p.buildAnchors)~="table") or
        (p.buildLocks~=nil and type(p.buildLocks)~="table") or
        (p.thresholds~=nil and type(p.thresholds)~="table") then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
    max=M.effectiveMax(p)
    local result={minLevel=minLevel,maxPlus=max,maxPointGap=gap,onlyTwoSkills=p.onlyTwoSkills==true,protectTeam=p.protectTeam~=false,
        protectFavorite=p.protectFavorite~=false,protectMaxPlus=max<100,
        thresholds={},wantedSpecies=not p.onlyTwoSkills and p.wantedSpecies or {},
        wantedIgnoreLimits=p.wantedIgnoreLimits==true and not p.onlyTwoSkills}
    result.treeLocks,result.xGoals,result.coopRare={},{},{}
    result.builds,result.buildLocks=buildRoster.copy(p.builds or {}),{}
    result.buildMaxPlus=p.buildMaxPlus==true
    if result.buildMaxPlus then
        if p.buildCaps then
            result.buildCaps={}
            for slot,target in pairs(p.buildCaps) do
                local rank=type(target)=="table" and target.rank
                local cap=priorities.cap(rank)
                if not cap then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
                result.buildCaps[slot]={rank=rank,cap=cap}
            end
        end
        if p.buildAnchors then
            result.buildAnchors={}
            for uid,slot in pairs(p.buildAnchors) do
                if not (result.buildCaps and result.buildCaps[slot] and result.builds and result.builds[slot]) then
                    return nil,tr("亲本保护设置无效", "Invalid parent protection settings.")
                end
                result.buildAnchors[uid]=slot
            end
        end
    end
    result.buildCarriers=p.buildCarriers
    if not result.builds then return nil,tr("毕业怪物或技能无效。","Invalid monster or talents for this build.") end
    for uid,slot in pairs(p.buildLocks or {}) do result.buildLocks[uid]=slot end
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
    if p.buildLocks and p.buildLocks[m.id] then return false end
    if p.buildAnchors and p.buildAnchors[m.id] and
        (p.buildAnchor~=m.id or (p.buildAncestry and p.buildAncestry[m.id])) then return false end
    if m.protected~=false and not (m.protected==true and (m.party or m.reserve or m.favorite)) then return false end
    return not (p.protectTeam and (m.party or m.reserve)) and not (p.protectFavorite and m.favorite)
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
        and not (row.wantedTarget or row.wantedFinal or row.xRouteGoal or row.carrySkills
            or row.goalSkill or row.materialParent)
        and (not row.buildFinal or row.species==goal.species)
end
-- Only a same-slot, same-species enhancement may consume a correct build.
-- Its own plus can exceed the cleanup limit. All donor filters still apply.
local function anchorFor(p,row)
    if not (p.buildMaxPlus and p.buildAnchors and row.buildFinal and M.isBuild(p,row)) then return end
    local slot=row.buildSlot
    for _,id in ipairs(p.builds[slot].skills) do if not row.buildRequired[id] then return end end
    if p.buildAnchors[row.a]==slot then return row.a end
    if p.buildAnchors[row.b]==slot then return row.b end
end
function M.validBuildGain(p,row,a,b)
    if (p.buildLocks or {})[row.a] or (p.buildLocks or {})[row.b] then return false end
    if not p.buildAnchors then return true end
    local left,right=p.buildAnchors[row.a],p.buildAnchors[row.b]
    if not left and not right then
        if row.buildSlot then
            for _,slot in pairs(p.buildAnchors) do if slot==row.buildSlot then return false end end
        end
        return true
    end
    if not a or not b or (left and right) or a.id~=row.a or b.id~=row.b then return false end
    local target=p.buildCaps and p.buildCaps[left or right]
    local anchor=left and a or b
    if not target or anchorFor(p,row)~=anchor.id or anchor.kind~=row.species
        or (p.buildAncestry and p.buildAncestry[anchor.id]) then return false end
    local _,_,after=priorities.enhancement(a,b,target.rank)
    return after~=nil and after>anchor.plus
end
function M.anchorEligible(m,p)
    return p.buildAnchors and p.buildAnchors[m.id] and M.eligible(m,setmetatable({buildAnchor=m.id},{__index=p}))
end
function M.forRow(p,row)
    if M.isBuild(p,row) then return setmetatable({buildUse=true,buildAnchor=anchorFor(p,row)},{__index=p}) end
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
function M.structural(m,p)
    return m and math.type(m.level)=="integer" and m.level>=(p.minLevel or 10) and math.type(m.plus)=="integer"
        and m.plus>=0 and (m.plus<=M.effectiveMax(p) or (p.buildAnchor~=nil and m.id==p.buildAnchor and m.plus<100))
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
        elseif m.level<c.minLevel then reason="level"
        elseif p.protectTeam and (m.party or m.reserve) then reason="team"
        elseif p.protectFavorite and m.favorite then reason="favorite"
        elseif m.plus==100 and p.protectMaxPlus then reason="maxed"
        elseif m.plus>M.effectiveMax(p) then reason="maxPlus"
        elseif not M.validTrees(m.skills,p.onlyTwoSkills) then reason="trees"
        elseif (p.buildLocks and p.buildLocks[m.id]) or (p.buildAnchors and p.buildAnchors[m.id]) then reason="locked"
        elseif not M.flags(m,p) then reason="other"
        elseif blocked and blocked[m.id] then reason="locked"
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
