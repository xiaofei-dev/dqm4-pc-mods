local locale = require("synth_locale")
local tr = locale.t
local planner = require("planner")
local goals = require("goal_planner")
local safety = require("parent_policy")
local preferences=require("synthesis_priorities")
local materials = require("reserve_materials")
local lineage = require("skill_lineage")
local wantedRoutes = require("species_routes")
local speciesGraph = require("species_route_graph")
local reuse=require("scan_reuse")
local pairCache=require("pair_cache")
local seedStep=require("build_seed_step")
local M = {}
-- Rechecking a selection cannot turn a cleanup pair into a build.
-- Keep the exact approved intermediate as well as the finished species.
local function bindBuildPins(s,rows)
    if not s.buildSlots then return end
    s.buildPins={}
    for _,r in ipairs(rows) do
        if r.buildSlot then
            local required={}
            for id in pairs(r.buildRequired) do required[id]=true end
            s.buildPins[r.buildSlot]={a=r.a,b=r.b,species=r.species,final=r.buildFinal,required=required,
                bridgeKey=r.bridge and r.bridge.key,seedStep=r.seedStep}
            -- Only publish inheritance from the checked row for this exact
            -- recipe. A forecast can name a partner without proving a skill.
            local report=s.buildReport and s.buildReport[r.buildSlot]
            local pair=report and report.pair
            if pair and pair.a==r.a and pair.b==r.b and pair.species==r.species and r.skills then
                pair.skills={table.unpack(r.skills)}
            end
        end
    end
end
function M.reuse(s,cache,roomKey,continuity)
    if not reuse.lookup(s,cache,roomKey,continuity) then return false end
    bindBuildPins(s,s.preparedScope.base)
    s.preferTwo=s.input.smart and not (s.goal or s.onlyPairs or s.resume)
    -- The saved scope holds only values. Reattach the extra inheritance
    -- requirements to these exact parent IDs for F9 and filter edits.
    for _,r in ipairs(s.preparedScope.base) do
        if r.carrySkills then
            s.enhancePins=s.enhancePins or {}
            s.enhancePins[r.a]=r
        end
    end
    return true
end

local grade=speciesGraph.grade
M.grade=grade

-- A separate, opt-in preview for the final two living carriers. No other
-- pair may spend the lower defaults. A manual floor and the last copy of
-- each reserved talent are still protected. Nothing is written to prefs.
function M.lineagePair(raw,db,settings,route,id,pedigree)
    local plan=route and route.goals[id]
    if not (plan and plan.finishedLineage and plan.manual and plan.missing==0
        and plan.blockers.reserve and plan.blockedStep and route.scoutPolicy)
        or raw.registered[id] or settings.quotasPaused then return end
    local step=plan.branches[1]
    if not step or step.out~=id or plan.branches[2] then return end
    local a,b=step.leftUid,step.rightUid
    if not (a and b and a~=b and plan.held[a] and plan.held[b] and route.held[a] and route.held[b]) then return end
    local x,y
    for _,m in ipairs(raw.monsters) do
        if m.id==a then x=m elseif m.id==b then y=m end
    end
    if not (x and y) then return end
    local ancestry=pedigree or raw.pedigree or require("species_pedigree").known(raw)
    local function slot(uid)
        local p=ancestry[uid]
        return p and p[1] and p[2] and speciesGraph.carrier(p[1],p[2])
    end
    if slot(a)~=step.a or slot(b)~=step.b then return end
    local valid=false
    for _,r in ipairs(speciesGraph.build(db).rules[id] or {}) do
        if step.a==r[1] and step.b==r[2] then valid=true;break end
    end
    if not valid then return end
    local p=safety.copy(route.scoutPolicy)
    if not p then return end
    local reduce={}
    for _,m in ipairs({x,y}) do
        for _,s in ipairs(m.skills or {}) do
            local skill=type(s)=="table" and s.id or s
            skill=safety.key(p,skill)
            if not p.coopRare[skill] and (p.thresholds[skill] or 0)>1 and (settings.overrides or {})[skill]==nil
                and (p.custom or {})[skill]==nil then
                reduce[skill]=p.thresholds[skill]
                p.thresholds[skill]=1
            end
        end
    end
    if next(reduce) and safety.pair(x,y,safety.forRow(p,{wantedTarget=id}),safety.budget(safety.stock(raw.monsters),p)) then
        return {a=a,b=b,species=id,wantedTarget=id,reduce=reduce}
    end
end

function M.matchesLineage(pair,rows)
    local r=rows and rows[1]
    return r and #rows==1 and r.species==pair.species and r.wantedTarget==pair.species
        and ((r.a==pair.a and r.b==pair.b) or (r.a==pair.b and r.b==pair.a))
end

-- Isolate potential parents before loading recipe tables. Keep all other
-- monsters in the roster for the later "would this skill disappear?" check.
function M.prepare(raw,settings,originalStock,pair)
    local policy,why=safety.forScan(settings)
    if not policy then return nil,why end
    if pair then
        policy.wantedSpecies={pair.species}
        for id,floor in pairs(pair.reduce) do
            if not policy.coopRare[id] and not (policy.custom or {})[id] and policy.thresholds[id]==floor and settings.suggested and settings.suggested[id]==floor then
                policy.thresholds[id]=1
            end
        end
    end
    safety.bindBuilds(policy,raw.monsters,raw)
    policy.priorities=preferences.normalize(settings and settings.priorities)
    local stock=safety.capStock(safety.stock(raw.monsters),originalStock)
    local quota=safety.budget(stock,policy)
    local eligible,byId,originalById,protected = {},{},{},0
    for _,m in ipairs(raw.monsters) do
        if byId[m.id] then return nil,tr("重复的怪物个体编号", "Duplicate monster ID.") end
        originalById[m.id],byId[m.id]=m,m
        if safety.structural(m,policy) then
            if safety.eligible(m,policy,quota) then eligible[#eligible+1]=m
            elseif m.protected then protected=protected+1 end
        end
    end
    return {raw=raw,eligible=eligible,byId=byId,originalById=originalById,policy=policy,stock=stock,quota=quota,protectedTwoPlusZero=protected}
end

local function parentSkills(index,first,second)
    local held,graduates={},0
    for _,m in ipairs({first,second}) do
        for _,sk in ipairs(m.skills) do
            held[sk.id]=(held[sk.id] or 0)+1
            if index.terminal[sk.id] then graduates=graduates+1 end
        end
    end
    return held,graduates
end

local function skillPriority(index,id,goal,made,combo,endangered)
    if id==goal then return 8 end
    if index.terminal[id] then
        if endangered then return 7 end
        return combo and 6 or 5
    end
    if combo then return 4 end
    if made or index.battleReady[id] then return 3 end
    return index.upgradeable[id] and 2 or 1
end

local function routePreference(index,id,points)
    local ready=index.battleReady[id] and not index.terminal[id] and 10000 or 0
    return (ready+index:routeValue(id,points))*1000+(index.tiers[id] or 0)
end

-- Score what can fit on the offspring. Locked materials and an explicit goal
-- occupy real slots, including when they are neither upgrades nor graduates.
local function scoreSlots(index,plan,held,innate,goal,required,stock,survives,thresholds,previous)
    local options,kept,new={},{},{}
    local profile={group={},preference={},required=required,made=new}
    local needed={}
    local coverage=0
    for id,count in pairs(held) do
        if index.terminal[id] or thresholds[id] then
            local before=stock[id] or 0
            local limit=math.max(1,thresholds[id] or 0)
            coverage=coverage+math.min(before-count,limit)-math.min(before,limit)
        end
    end
    local function add(id,isNew)
        local combo=isNew and plan.comboSet and plan.comboSet[id]
        local endangered=held[id] and ((survives and not survives[id]) or
            (not survives and (stock[id] or 0)<=held[id]))
        profile.group[id]=skillPriority(index,id,goal,isNew,combo,endangered)
        local floor=thresholds[id] or (index.terminal[id] and 1 or 0)
        needed[id]=(stock[id] or 0)-(held[id] or 0)<floor
        profile.preference[id]=routePreference(index,id,plan.projected[id])
        new[id]=isNew
        options[#options+1]={id=id}
    end
    for id in pairs(held) do add(id,false) end
    if innate and not held[innate] then add(innate,false) end
    for _,id in ipairs(plan.targets) do if id~=innate then add(id,true) end end
    lineage.orderOptions(index.lineage,options,profile,goal)
    table.sort(options,function(a,b)
        local x,y=a.id,b.id
        if profile.group[x]~=profile.group[y] then return profile.group[x]>profile.group[y] end
        if needed[x]~=needed[y] then return needed[x] end
        if survives and (not survives[x])~=(not survives[y]) then return not survives[x] end
        if profile.preference[x]~=profile.preference[y] then return profile.preference[x]>profile.preference[y] end
        return x<y
    end)
    local finals,fresh,combos,upgrades,route,ready=0,0,0,0,0,0
    local function keep(id)
        kept[id]=true
        if needed[id] then coverage=coverage+1 end
        if index.terminal[id] then
            finals=finals+1
            if survives and not survives[id] then fresh=fresh+1 end
        elseif new[id] then upgrades=upgrades+1 end
        if new[id] and plan.comboSet and plan.comboSet[id] then combos=combos+1 end
        if index.battleReady[id] and not index.terminal[id] then ready=ready+1 end
        -- Discretionary SP trains one tree. Two shallow routes do not
        -- translate into two graduates or earn the same budget twice.
        route=math.max(route,index:routeValue(id,plan.projected[id]))
    end
    local pinned=0
    for id in pairs(required or {}) do keep(id); pinned=pinned+1 end
    for slot=pinned+1,math.min(3,#options) do
        local best
        for _,option in ipairs(options) do
            local id=option.id
            local higher=profile.higher and profile.higher[id]
            if not kept[id] and (not higher or kept[higher]) then
                best=id
                break
            end
        end
        if not best then break end
        keep(best)
    end
    local spare=finals<previous and coverage>=0
    if spare then
        for id,n in pairs(held) do
            local loss=n-(kept[id] and 1 or 0)
            if loss>0 and index.terminal[id] and (not thresholds[id] or (stock[id] or 0)-loss<thresholds[id]) then
                spare=false; break
            end
        end
    end
    return {full=#options>=3,spare=spare,graduates=finals-previous,combos=combos,fresh=fresh,upgrades=upgrades,
        route=route//2+ready*2500,coverage=coverage,cost=plan.cost}
end

local function betterInvestment(a,b)
    if not b then return true end
    if a.graduates~=b.graduates then return a.graduates>b.graduates end
    if a.coverage~=b.coverage then return a.coverage>b.coverage end
    if a.combos~=b.combos then return a.combos>b.combos end
    if a.fresh~=b.fresh then return a.fresh>b.fresh end
    if a.upgrades~=b.upgrades then return a.upgrades>b.upgrades end
    if a.route~=b.route then return a.route>b.route end
    return a.cost<b.cost
end

-- A full-rank skill already carried by both parents costs one copy when they
-- are paired. Count the net change so a spare or a different pairing can save it.
local function bestInvestment(index,plans,held,previous,innate,survives,goalSkill,claims,a,b,stock,thresholds,carry,context,desired)
    local best,bestScore,must
    local grouped=context and context.sharedFloors
    if carry then
        for id in pairs(carry) do
            local n=held[id]
            if not n or (n>1 and not (grouped and context.policy.family[id])
                and (not thresholds[id] or (stock[id] or 0)-n+1<thresholds[id])) then return end
        end
    end
    for _,plan in ipairs(plans) do
        if goalSkill and goalSkill~=innate and not plan.targetSet[goalSkill] then goto nextPlan end
        local required,available
        if claims and (claims[a] or claims[b]) then
            available={}
            if innate then available[innate]=true end
            for id in pairs(held) do available[id]=true end
            for id in pairs(plan.targetSet) do available[id]=true end
            local ok,ids=materials.required(claims,a,b,held,available,goalSkill,stock,thresholds,carry or desired)
            if not ok then goto nextPlan end
            required=ids
        end
        -- The three slots are shared by explicit goals, protected copies and
        -- future recipe materials. Reject an impossible edge before matching.
        if carry or desired or next(thresholds) or grouped then
            required=required or {}
            if desired then
                for id in pairs(desired) do
                    if not held[id] and id~=innate and not plan.targetSet[id] then goto nextPlan end
                    required[id]=true
                end
            end
            if carry then for id in pairs(carry) do required[id]=true end end
            if goalSkill then required[goalSkill]=true end
            for id,n in pairs(held) do
                if thresholds[id] and (stock[id] or 0)-n<thresholds[id] then required[id]=true end
            end
            if grouped and not safety.pinFamilies(held,context.policy,context.quota,required,plan.targetSet,innate) then goto nextPlan end
            local seats=0
            for _ in pairs(required) do seats=seats+1 end
            if seats>3 then goto nextPlan end
        end
        local score=scoreSlots(index,plan,held,innate,goalSkill,required,stock,survives,thresholds,previous)
        -- A mastered ingredient can offer an intermediate upgrade even on
        -- the zero-spend plan. If taking that step displaces a graduate,
        -- first seat the existing graduates and refit the same claims. The
        -- original ingredient can cover its own floor and its future use
        -- in one slot. Keep the fallback only after scoring the actual fit.
        if available and not carry and not desired and score.graduates<0 and previous<=3 then
            local fits,pinned=materials.required(claims,a,b,held,available,goalSkill,stock,thresholds,index.terminal)
            if fits and grouped then
                fits=safety.pinFamilies(held,context.policy,context.quota,pinned,plan.targetSet,innate)
                local seats=0
                for _ in pairs(pinned) do seats=seats+1 end
                fits=fits and seats<=3
            end
            if fits then
                local alternate=scoreSlots(index,plan,held,innate,goalSkill,pinned,stock,survives,thresholds,previous)
                if alternate.graduates>=0 and alternate.coverage>=0 then
                    score,required=alternate,pinned
                end
            end
        end
        if betterInvestment(score,bestScore) then
            best,bestScore,must=plan,score,required
        end
        ::nextPlan::
    end
    if not best then return end
    return best,bestScore,must
end

local function planningParents(scan,a,b)
    local first,second=scan.byId[a],scan.byId[b]
    if first.favorite or first.party or first.reserve or second.favorite or second.party or second.reserve then
        first=setmetatable({unspent=0},{__index=first})
        second=setmetatable({unspent=0},{__index=second})
    end
    return first,second
end

local previewSkills=require("skill_preview").read

-- The matching pass may canonicalize parent order on a fresh F5 scan.
-- Keep the promise on the exact unordered pair and the approved offspring.
local function carryFor(scan,a,b,child)
    local pins=scan.enhancePins
    local pin=pins and (pins[a] or pins[b])
    if pin and pin.species==child and ((pin.a==a and pin.b==b) or (pin.a==b and pin.b==a)) then
        return pin.carrySkills
    end
end

local function smartPreview(scan,a,b,child,retained,goalSkill,unlock,desired)
    local index=scan.index
    local first,second=planningParents(scan,a,b)
    local plans,err=index:options(first,second)
    if not plans or #plans==0 then return nil,err or tr("无法核实配对的技能进阶路线", "Could not verify this pair's talent evolution routes.") end
    local held,previous=parentSkills(index,first,second)
    local innate=scan.db.species[child].innate
    local stock=scan.input.parentContext.stock
    local thresholds=scan.input.parentContext.singleThresholds
    local carry=carryFor(scan,a,b,child)
    local plan,_,required=bestInvestment(index,plans,held,previous,innate,retained,goalSkill,scan.claims,a,b,stock,thresholds,carry,scan.input.parentContext,desired)
    if not plan and desired then
        -- The build consumes the saved materials on purpose. Keep its
        -- exact target IDs pinned even when waiving unrelated reserves.
        plan,_,required=bestInvestment(index,plans,held,previous,innate,retained,nil,nil,a,b,stock,{},nil,nil,desired)
    end
    if not plan and unlock then
        -- Only a pinned first-registration route may outvote reserve claims.
        -- The native preview below still determines the available slots.
        plan,_,required=bestInvestment(index,plans,held,previous,innate,retained,nil,nil,a,b,stock,scan.input.parentContext.unlockThresholds or {})
    end
    if not plan then
        if not goalSkill then return nil,tr("所选配对不能推进预留的技能材料，请重新搜索", "The selected pairs cannot advance reserved talent materials. Search again.") end
        local tree=scan.db.skills[goalSkill]
        return nil,tr("当前亲本无法同时保留进阶材料并产出目标技能 ", "These parents cannot both preserve the materials and produce this target talent: ")..(tree and tree.name or goalSkill)
    end
    local allocation=index:allocation(first,second,plan)
    local native,why=previewSkills(scan,a,b,child,allocation)
    if not native then return nil,why end
    local made,profile={},{group={},preference={},targets={}}
    profile.required,profile.made=required,made
    for _,id in ipairs(plan.targets) do if not held[id] and id~=innate then made[id]=true end end
    local points={}
    for _,sk in ipairs(native.skills) do
        local id=sk.id
        sk.upgradeable=index.upgradeable[id]==true
        points[id]=sk.points
        -- Batch inheritance promotes every possible source of an endangered
        -- graduation together, including a different pair that can recreate it.
        profile.group[id]=skillPriority(index,id,goalSkill,made[id],made[id] and plan.comboSet and plan.comboSet[id])
        -- With no immediate evolution, give inheritance slots to the nearest
        -- trainable route. The final pass only spends on selected routes.
        local depth=index.tiers[id] or 0
        if sk.upgradeable then
            profile.preference[id]=routePreference(index,id,plan.projected[id] or sk.points)
        else
            profile.preference[id]=depth*10000+sk.points
            if index.terminal[id] and (stock[id] or 0)<= (held[id] or 0) then
                profile.preference[id]=profile.preference[id]+1000000
            end
        end
        if made[id] or index.terminal[id] then profile.targets[#profile.targets+1]=id end
    end
    lineage.orderOptions(index.lineage,native.skills,profile,goalSkill)
    for id in pairs(made) do
        if points[id]==nil then return nil,tr("原生预演未提供规划的升级技能 ", "The game preview is missing the planned evolved talent: ") .. id end
    end
    if goalSkill and points[goalSkill]==nil then return nil,tr("游戏预演缺少目标技能 ", "The game preview is missing the target talent: ")..goalSkill end
    for id in pairs(required or {}) do
        if ((desired and desired[id]) or (not desired and
            (not unlock or (scan.input.parentContext.unlockThresholds or {})[id]))) and points[id]==nil then
            if held[id] and (thresholds[id] or (carry and carry[id]) or (scan.input.parentContext.policy.family or {})[id]) then profile.noRoom=true
            else return nil,tr("游戏预演缺少预留材料的进阶技能 ", "The game preview is missing the evolved talent needed for reserves: ")..id end
        end
    end
    native.profile=profile
    scan.projections[a]={partner=b,species=child,points=points,allocation=allocation,slots=native.slots}
    return native
end

function M.begin(raw, db, skillIndex, children, readSkills, childrenBatch, filtered, config, existing)
    local err
    if not filtered then filtered,err=M.prepare(raw) end
    if not filtered then return nil,err end
    if raw~=filtered.raw then return nil,tr("牧场名单已变化，请重新搜索", "The paddock roster changed. Search again.") end
    filtered.policy.buildFallback=nil
    local input = {roster={},ownedSpecies=raw.registered,pairs={},parentContext=filtered,
        priorities=preferences.normalize(filtered.policy.priorities)}
    for _,m in ipairs(raw.monsters) do
        local ids = {}
        for _,sk in ipairs(m.skills) do ids[#ids+1]=sk.id end
        local kind = db.species[m.kind]
        if not kind then return nil,tr("种族资料缺失 ", "Missing species data: ") .. m.kind end
        local entry = {id=m.id,species=m.kind,name=locale.monsterName(m,kind.name),
            level=m.level,plus=m.plus,protected=m.protected,completed=m.completed,
            allowed=safety.eligible(m,filtered.policy,filtered.quota),skills=ids}
        input.roster[#input.roster+1] = entry
    end
    local inherited = {}
    local eligible=filtered.eligible
    local scan={raw=raw,db=db,byId=filtered.byId,input=input,eligible=eligible,species={},inherited=inherited,rankUpKnown=skillIndex~=nil,
        children=children,childrenBatch=childrenBatch,chunkSize=8,queryCalls=0,readSkills=readSkills,index=skillIndex,projections={},
        i=1,j=2,checked=0,ordinaryOffers=0,total=#eligible*(#eligible-1)//2,excluded={gap=0,reserve=0},gapByParent={}}
    if existing then
        -- Refresh the original handle before creating closures. Queries
        -- and preview cache keys from the old parent ordering are invalid.
        existing.queryParents,existing.routeParents,existing.unlockCandidate=nil,nil,nil
        existing.buildSlots,existing.buildExtras,existing.claims=nil,nil,nil
        existing.buildPins,existing.buildFallback=nil,nil
        existing.edgeWork,existing.savePreview=nil,nil
        for k,v in pairs(scan) do existing[k]=v end
        scan=existing
    end
    -- Persisted selections can outlive their entries. The live goal set
    -- also governs subset review, cached policy keys and numeric overrides.
    scan.wanted=speciesGraph.bindGoals(filtered.policy,db,raw.registered)
    filtered.routePolicy,filtered.unlockPolicy,filtered.unlockThresholds=nil,nil,nil
    if #scan.wanted>0 then
        if next(filtered.policy.xGoals) then
            raw.pedigree=raw.pedigree or require("species_pedigree").known(raw)
        end
        filtered.routePolicy=safety.routePolicy(filtered.policy)
        local routeParents={}
        for _,m in ipairs(raw.monsters) do
            if not (filtered.blocked and filtered.blocked[m.id]) and safety.eligible(m,filtered.routePolicy,filtered.quota) then
                routeParents[#routeParents+1]=m
            end
        end
        if next(filtered.policy.xGoals) then
            filtered.unlockPolicy=safety.unlockPolicy(filtered.policy.wantedIgnoreLimits and filtered.routePolicy or filtered.policy)
            filtered.unlockThresholds={}
            for id in pairs(filtered.policy.coopRare or {}) do
                filtered.unlockThresholds[id]=filtered.policy.thresholds[id]
            end
            scan.unlockCandidate=speciesGraph.unlockCandidates(db,filtered.policy.xGoals,raw.pedigree,routeParents)
        end
        scan.queryParents=routeParents
        scan.total=#routeParents*(#routeParents-1)//2
    end
    input.smart=skillIndex and type(skillIndex.plan)=="function" and type(skillIndex.allocation)=="function"
        and type(readSkills)=="function"
    input.terminal=input.smart and skillIndex.terminal
    -- Budgeted spares can make a third slot for a two-talent parent,
    -- an additional enhancement, or a recovery of the approved pair.
    input.spareEnhancement=function(row)
        return carryFor(scan,row.a,row.b,row.species) or (scan.resume and scan.onlyPairs) or
            (scan.preferTwo and #row.skills==3 and (#scan.byId[row.a].skills==2 or #scan.byId[row.b].skills==2))
    end
    -- The quota of a linear family is not a requirement to produce its
    -- highest tier. Reserve specific donors only for independent recipes.
    filtered.singleThresholds,filtered.sharedFloors={},false
    for id,n in pairs(filtered.policy.thresholds) do
        if filtered.policy.families and filtered.policy.families[id] then filtered.sharedFloors=true
        else filtered.singleThresholds[id]=n end
    end
    if input.smart and next(filtered.singleThresholds) then
        local donors=filtered.policy.wantedIgnoreLimits and scan.queryParents or eligible
        scan.claims,err=materials.assign(skillIndex,donors,filtered.singleThresholds,
            safety.stock(raw.monsters))
        if not scan.claims then return nil,err end
        filtered.policy.materialClaims=scan.claims
    end
    if config then
        if not input.smart then return nil,tr("目标模式需要完整的游戏技能预演", "Target mode requires the game's full inheritance preview.") end
        scan.goal,err=goals.inspect(raw,db,skillIndex,config)
        if not scan.goal then return nil,err end
        scan.goal.blocked=filtered.blocked
        scan.goal.eligible={}
        for _,m in ipairs(eligible) do scan.goal.eligible[m.id]=true end
        local available={}
        if scan.goal.before<scan.goal.copies then
            for _,m in ipairs(eligible) do if not scan.goal.protectedTarget[m.id] then available[#available+1]=m end end
        end
        if #scan.wanted==0 then scan.eligible,scan.total=available,#available*(#available-1)//2 end
    end
    if input.smart and not config and next(filtered.policy.builds or {}) then
        local pending={}
        for slot in pairs(filtered.policy.builds) do pending[slot]=true end
        for _,slot in pairs(filtered.policy.buildLocks) do pending[slot]=nil end
        if next(pending) then scan.buildSlots,scan.buildExtras=pending,{} end
        -- Add eligible bodies to the native query only. They stay out of
        -- cleanup, route recipes, and ordinary talent donor selection.
        if filtered.policy.buildAnchors then
            scan.routeParents=scan.queryParents or eligible
            local query={table.unpack(scan.routeParents)}
            local included={}
            for _,m in ipairs(query) do included[m.id]=true end
            for _,m in ipairs(raw.monsters) do
                local held=filtered.policy.bridgeHolds and filtered.policy.bridgeHolds[m.id]
                if not included[m.id] and not (filtered.blocked and filtered.blocked[m.id])
                    and (safety.anchorEligible(m,filtered.policy) or held and
                    safety.eligible(m,setmetatable({bridgeSlot=held},{__index=filtered.policy}))) then
                    query[#query+1]=m
                end
            end
            scan.queryParents,scan.total=query,#query*(#query-1)//2
        end
    end
    if input.smart then
        input.flexibility=function(a,b)
            local plans,why=skillIndex:options(planningParents(scan,a,b))
            if not plans then return nil,why end
            return plans.distinctCount or #plans
        end
    end
    -- A rematch can try a different partner for the same first parent.
    -- Keep the point previews attached to the winning proposal only.
    input.savePreviews=function()
        local a,b={},{}
        for id,v in pairs(inherited) do a[id]=v end
        for id,v in pairs(scan.projections) do b[id]=v end
        return function()
            for id in pairs(inherited) do inherited[id]=nil end
            for id,v in pairs(a) do inherited[id]=v end
            scan.projections=b
        end
    end
    input.resolveSkills = function(a,b,child,retained,goalSkill,unlock,desired)
        if input.smart then return smartPreview(scan,a,b,child,retained,goalSkill,unlock,desired) end
        if readSkills then
            local native,err = previewSkills(scan,a,b,child)
            if not native then return nil,err end
            local points = {}
            for _,option in ipairs(native.skills) do
                option.upgradeable = skillIndex and skillIndex.upgradeable[option.id] == true or false
                points[option.id] = option.points
            end
            inherited[a] = points
            return native
        end
        local choices,err = skillIndex:options(filtered.byId[a],filtered.byId[b],child)
        if not choices then return nil,err end
        return {slots=3,skills=choices}
    end
    return scan
end

local function sameSpend(a,b)
    if a==nil or b==nil then return a==b end
    for id,m in pairs(a) do
        local other=b[id]
        if not other or m.unspent~=other.unspent or #m.skills~=#other.skills then return false end
        for i,s in ipairs(m.skills) do
            local slot=other.skills[i]
            if s.id~=slot.id or s.points~=slot.points or s.add~=slot.add then return false end
        end
    end
    return true
end

local function finalizeRow(s,row)
    if row.buildSlot then
        local inherited={}
        for _,id in ipairs(row.skills) do inherited[id]=true end
        for id in pairs(row.buildRequired) do
            if not inherited[id] then return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.") end
        end
        local p=s.input.parentContext.policy
        local target=row.buildFinal and p.buildCaps and p.buildCaps[row.buildSlot]
        if target then
            local _,_,after=preferences.enhancement(s.byId[row.a],s.byId[row.b],target.rank)
            row.buildNeedsEnhancement=after and after<target.cap or nil
            local goal=p.builds[row.buildSlot]
            if goal.focus then
                row.buildPeakScore=require("build_peak").predict(goal,s.byId[row.a],s.byId[row.b],p.buildFamilies) or "?"
                row.buildPeakGoal=require("build_peak").goalScore(goal,p.buildFamilies)
                if goal.bridgeKind then row.bridgeReturn=true end
                if (goal.rework or goal.fresh) and not goal.bridgeKind then
                    row.buildProgress=require("build_condition").progress(p,row.buildSlot,s.byId[row.a],s.byId[row.b])
                end
            end
        end
    end
    local carry=carryFor(s,row.a,row.b,row.species)
    if carry then
        local inherited={}
        for _,id in ipairs(row.skills) do inherited[id]=true end
        for id in pairs(carry) do
            if not inherited[id] then
                return nil,tr("所选技能会消耗预留目标的进阶材料", "The selected talents would consume materials reserved for evolution.")
            end
        end
        row.carrySkills=carry
    end
    local points=s.inherited[row.a]
    if s.input.smart then
        local first,second=planningParents(s,row.a,row.b)
        local innate=s.db.species[row.species].innate
        local plan,err=s.index:plan(first,second,row.skills,innate,row.goalSkill)
        if not plan then return nil,err end
        local projected=s.projections[row.a]
        if projected and projected.partner==row.b and projected.species==row.species and sameSpend(projected.allocation,plan.allocation) then
            if projected.slots and projected.slots<#row.skills then return nil,tr("原生预演的继承槽位不足", "The game preview has too few inheritance slots.") end
            points=projected.points
        else
            local native,why=previewSkills(s,row.a,row.b,row.species,plan.allocation)
            if not native then return nil,why end
            points={}
            for _,skill in ipairs(native.skills) do points[skill.id]=skill.points end
            if native.slots<#row.skills then return nil,tr("原生预演的继承槽位不足", "The game preview has too few inheritance slots.") end
        end
        row.spend,row.allocation,row.upgrades,row.graduates,row.combinations=plan.cost,plan.allocation,{},{},{}
        row.progressSkill,row.progressGain,row.progressPoints=plan.progressSkill,plan.progressGain,plan.progressPoints
        local held=parentSkills(s.index,first,second)
        for _,id in ipairs(row.skills) do
            if s.index.terminal[id] then row.graduates[#row.graduates+1]=id end
            if not held[id] and id~=innate and plan.targetSet[id] then
                row.upgrades[#row.upgrades+1]=id
                if plan.comboSet and plan.comboSet[id] then row.combinations[#row.combinations+1]=id end
            end
        end
    end
    if points then
        row.skillPoints={}
        for i,id in ipairs(row.skills) do
            if type(points[id])~="number" then return nil,tr("无法读取技能继承点数 ", "Could not read inherited skill points for ") .. tostring(id) end
            row.skillPoints[i]=points[id]
        end
        if row.goalSkill then
            local inherits=false
            for _,id in ipairs(row.skills) do if row.goalSkill==id then inherits=true end end
            if not inherits then return nil,tr("目标树无法在本次子代继承，已停止预览", "The offspring cannot inherit the target talent. Preview stopped.") end
        end
    end
    return row
end

local function leanChildren(s,choices,children)
    children=children or {}
    for i,key in ipairs(choices) do
        local child=s.species[key]
        if not child then
            local kind=s.db.species[key]
            local rank=kind and grade(kind.rank)
            if not rank then return nil,tr("无法识别子代评级 ", "Unrecognized offspring rank: ")..key end
            child={species=key,name=kind.name~="" and kind.name or key,rank=rank}
            s.species[key]=child
        end
        children[i]=child
    end
    return children
end

-- Reserve-only edges are temporary. Reuse repeated native child lists
-- without retaining a second cache or scoring an entire paddock twice.
local function buildOffer(s,pair,choices)
    local list=s.buildExtras
    local previous=list[#list]
    local children=previous and previous.children
    if children and #children==#choices then
        for j,id in ipairs(choices) do
            if children[j].species~=id then children=nil;break end
        end
    else children=nil end
    if not children then
        local why
        children,why=leanChildren(s,choices)
        if not children then return nil,why end
    end
    local e={a=pair[1],b=pair[2],children=children,buildCandidate=true}
    if pair.buildSlot then e.buildSlot=pair.buildSlot end
    list[#list+1]=e
    return true
end

local function enhancementOffer(s,filter,a,b,candidate)
    local p=filter.policy
    local slot=p.buildAnchors[a.id] or p.buildAnchors[b.id]
    local goal=p.builds[slot]
    if not goal or (candidate.buildSlot and candidate.buildSlot~=slot) then return end
    -- Query both possible retained species in one native lookup. The
    -- alternate offspring never enters the ordinary pair/cleanup graph.
    local bridge
    if not (s.onlyPairs or s.resume) and goal.rework and goal.focus and (goal.bridgeKind or p.buildSeedMode~="ignore") then
        local x,y=a,b
        if p.buildAnchors[b.id] then x,y=b,a end
        if (goal.bridgeVia and y.id==goal.bridgeVia and y.kind==goal.bridgeViaKind
            or goal.bridgeKind and not goal.bridgeVia and y.kind==goal.species
            or not goal.bridgeKind and y.kind~=goal.species and require("build_roster").playable(s.db,y.kind))
            and not p.buildAnchors[y.id] and require("build_rework").matches(goal,x)
            and safety.pair(x,y,setmetatable({buildAnchor=x.id,buildUse=true,bridgeSlot=slot},{__index=p}),filter.quota) then
            candidate.bridgeSlot,candidate.bridgeKind=slot,goal.bridgeVia and x.kind or y.kind
            bridge=true
        end
    end
    if goal.bridgeKind then return bridge end
    local row={a=a.id,b=b.id,buildSlot=slot,buildTarget=goal.species,species=goal.species,buildFinal=true,buildRequired={}}
    for _,id in ipairs(goal.skills) do row.buildRequired[id]=true end
    local mate=p.buildAnchors[a.id] and b or a
    local root=require("build_seed_step").transfer(p,slot)
    if root and require("build_peak").catalogKey(mate.kind,p.buildFamilies)==root then
        row.buildFinal,row.seedStep,row.species=false,1,mate.kind
        if not safety.validBuildGain(p,row,a,b) or not safety.pair(a,b,safety.forRow(p,row),filter.quota) then return bridge end
        candidate.buildSlot,candidate.species=slot,mate.kind
        return true
    end
    if not safety.validBuildGain(p,row,a,b) then
        local route=require("build_seed_band").reference(p,slot)
        if not route then return bridge end
        row.buildFinal=false
        for i=1,#route.steps-1 do
            row.seedStep=i
            if safety.validBuildGain(p,row,a,b) then break end
            row.seedStep=nil
        end
        if not row.seedStep then return bridge end
    end
    if not safety.pair(a,b,safety.forRow(p,row),filter.quota) then return bridge end
    candidate.buildSlot,candidate.species=slot,goal.species
    return true
end

-- Keep the exact hard talent rejections until the final route assignments
-- are known. A bit per possible partner avoids a second quadratic pass.
local function rememberReserve(s,pair)
    if not s.filterCounts or s.goal or s.onlyPairs then return end
    if not s.reserveBlocks then
        s.reserveBlocks={}
        for i,m in ipairs(s.eligible) do
            local word,bit=(i-1)//64+1,1<<((i-1)%64)
            -- Include self so the final comparison can use one common mask.
            s.reserveBlocks[m.id]={word=word,bit=bit,[word]=bit}
        end
    end
    local a,b=s.reserveBlocks[pair[1]],s.reserveBlocks[pair[2]]
    if a and b then
        a[b.word]=(a[b.word] or 0)|b.bit
        b[a.word]=(b[a.word] or 0)|a.bit
    end
end

local function record(s, pair, choices, detailed, routeReason, approvedX)
    if #choices==0 then return true end
    if routeReason then s.hasRouteOnly=true end
    local filter=s.input.parentContext
    local a,b=filter.originalById[pair[1]],filter.originalById[pair[2]]
    local talentOffer=not routeReason and not pair.wantedTarget and s.goal and s.goal.before<s.goal.copies and
        not (s.goal.protectedTarget[pair[1]] or s.goal.protectedTarget[pair[2]])
    if s.goal and not talentOffer and #s.wanted==0 then return true end
    local offer={a=pair[1],b=pair[2],children={},routeReason=routeReason,routeOnly=routeReason and true,
        xOnly=routeReason=="unlock" or nil}
    if not detailed and (s.input.sparseCleanup or (routeReason and not filter.policy.wantedIgnoreLimits)) then
        local children,err=leanChildren(s,choices,offer.children)
        if not children then return nil,err end
        offer.children=children
        s.input.pairs[#s.input.pairs+1]=offer
        if not routeReason then s.ordinaryOffers=s.ordinaryOffers+1 end
        return true
    end
    local plans,held,previous
    if s.input.smart then
        local first,second=planningParents(s,pair[1],pair[2])
        local err
        plans,err=s.index:options(first,second)
        if not plans or #plans==0 then return nil,err or tr("无法核实配对的技能进阶路线", "Could not verify this pair's talent evolution routes.") end
        held,previous=parentSkills(s.index,first,second)
    end
    local byInnate,children={},talentOffer and {}
    local missed,goalScores
    local function score(innate,goal)
        -- Normal scans have one value per innate talent. Only explicit
        -- talent previews need a second dimension for the target.
        local cache,k=byInnate,innate or false
        if goal then
            goalScores=goalScores or {}
            if not goalScores[goal] then goalScores[goal]={} end
            cache=goalScores[goal]
        end
        if cache[k]==nil then
            local context=s.input.parentContext
            local _,scored=bestInvestment(s.index,plans,held,previous,innate,nil,goal,s.claims,pair[1],pair[2],context.stock,context.singleThresholds,pair.carrySkills,context)
            cache[k]=scored or false
        end
        return cache[k]
    end
    for _,key in ipairs(choices) do
        local child = s.species[key]
        if not child then
            local kind = s.db.species[key]
            local rank = kind and grade(kind.rank)
            if not rank then return nil,tr("无法识别子代评级 ", "Unrecognized offspring rank: ") .. key .. " " .. tostring(kind and kind.rank) end
            child = {species=key,name=kind.name ~= "" and kind.name or key,rank=rank}
            s.species[key] = child
        end
        if talentOffer then children[#children+1]=child end
        if s.goal and #s.wanted==0 then goto nextChild end
        local candidate={graduates=0,coverage=0,combos=0,upgrades=0,route=0,cost=0,progress=0,
            retainedPlus=0,usablePlus=0}
        if plans then
            local scored=score(s.db.species[key].innate,nil)
            if not scored and (not detailed or approvedX) and s.unlockCandidate and s.unlockCandidate(a,b,key) then
                -- A material claim can also consume a slot before the
                -- normal quota check. Isolate the exceptional child.
                local _,relaxed=bestInvestment(s.index,plans,held,previous,s.db.species[key].innate,
                    nil,nil,nil,pair[1],pair[2],filter.stock,filter.unlockThresholds or {})
                if relaxed and (approvedX or offer.xOnly) then
                    scored=relaxed
                elseif relaxed and not detailed then
                    local extra={a=offer.a,b=offer.b,children={},routeOnly=true,xOnly=true,routeReason=routeReason or "unlock"}
                    goals.offerChild(extra,child,relaxed,nil,a,b)
                    s.input.pairs[#s.input.pairs+1]=goals.finishOffer(extra)
                    s.hasRouteOnly=true
                end
            end
            if not scored then
                -- This pair passed the initial reserves, but an evolution
                -- claim or a particular child's slots failed ordinary scoring.
                if s.buildExtras and not detailed and not routeReason and not s.onlyPairs then
                    if not missed then
                        missed={}
                        s.buildExtras[#s.buildExtras+1]={a=offer.a,b=offer.b,children=missed,buildCandidate=true}
                    end
                    missed[#missed+1]=child
                end
                goto nextChild
            end
            candidate.graduates,candidate.combos,candidate.upgrades=scored.graduates,scored.combos,scored.upgrades
            candidate.route=scored.route or 0
            candidate.coverage=scored.coverage
            if scored.full and (#a.skills==2 or #b.skills==2) then
                candidate.full=true
                candidate.spare=scored.spare
            end
            -- Recovery checks only the original pairs. Let a spare-copy
            -- enhancement reach the native preview and the same quota and
            -- final-copy checks as the original cleanup pass.
            if s.resume and s.onlyPairs and candidate.graduates<0 and not pair.wantedTarget
                and candidate.coverage>=0 then candidate.graduates=0 end
        end
        goals.offerChild(offer,child,candidate,nil,a,b)
        ::nextChild::
    end
    if talentOffer then
        local function allowed(child,id)
            return score(s.db.species[child.species].innate,id)
        end
        goals.record(s,pair,children,held,plans,allowed)
    end
    if detailed then return true,goals.finishOffer(offer) end
    -- Count a parent pair once, before route-only alternatives and build
    -- exceptions enter the graph. Those can also be reserve exclusions.
    if goals.finishOffer(offer) then
        s.input.pairs[#s.input.pairs+1]=offer
        if not routeReason then s.ordinaryOffers=s.ordinaryOffers+1 end
    elseif not routeReason and not s.goal and plans and next(filter.policy.thresholds) then
        rememberReserve(s,pair)
        s.excluded.reserve=s.excluded.reserve+1
    end
    return true
end

-- Keep the complete native offspring inventory for the route solver. Only
-- ordinary cleanup gets a smaller graph. Pick evenly distributed partners
-- for *each* parent and alternatives for every distinct new entry, after
-- taking all current and future route materials out of circulation.
local function shortlist(s,assignments)
    local input,info=s.input,assignments or s.wantedRoute or {}
    local raw,needed,counts,degree,seen=input.pairs,{},{},{},{}
    local known=preferences.known(s.raw,input.previousBirths) or {}
    local held=info.held or {}
    for _,row in ipairs(info.rows or {}) do needed[row.a],needed[row.b]=row,row end
    local function free(e)
        return not (needed[e.a] or needed[e.b] or held[e.a] or held[e.b])
    end
    for i,e in ipairs(raw) do
        if i%256==0 then input.pulse() end
        if free(e) then
            degree[e.a]=(degree[e.a] or 0)+1
            degree[e.b]=(degree[e.b] or 0)+1
            for _,v in ipairs(e.children) do
                if not known[v.species] then counts[v.species]=(counts[v.species] or 0)+1 end
            end
        end
    end
    local function sample(t,id,n,cap)
        if n<=cap then return true end
        local k=t[id] or 0
        t[id]=k+1
        return (k*cap)%n<cap
    end
    -- Stagger partner offsets. Starting every row at zero concentrates
    -- the entire graph on the same small set of low-index parents.
    local offset=0
    for _,m in ipairs(s.eligible) do
        if degree[m.id] then seen[m.id]=-offset;offset=offset+1 end
    end
    local births,kept,covered,probes={},{},{},{}
    local total=#raw
    for i,e in ipairs(raw) do
        if i%128==0 then input.pulse("score",i-1,total) end
        local pin=needed[e.a]
        if pin and pin==needed[e.b] then
            -- Already checked via the native inheritance preview. A pin
            -- with no legal allocation stays withheld, never recycled.
            if pin.scoredEdge then kept[#kept+1]=pin.scoredEdge;pin.scoredEdge=nil end
        elseif free(e) then
            local left=sample(seen,e.a,degree[e.a],16)
            local right=sample(seen,e.b,degree[e.b],16)
            local keep=left or right
            for _,v in ipairs(e.children) do
                local n=counts[v.species]
                if n then
                    if sample(births,v.species,n,16) then keep=true end
                    -- Some sampled partners cannot preserve required talents.
                    if not covered[v.species] and (probes[v.species] or 0)<32 then
                        probes[v.species]=(probes[v.species] or 0)+1
                        keep=true
                    end
                end
            end
            if keep then
                local choices={}
                for j,v in ipairs(e.children) do choices[j]=v.species end
                local ok,edge=record(s,{e.a,e.b},choices,true)
                if not ok then return nil,edge end
                if edge then
                    kept[#kept+1]=edge
                    for _,v in ipairs(edge.children) do covered[v.species]=true end
                end
            end
        end
    end
    s.nativeOffers=total
    input.pairs=kept
    -- Only this invocation may use the unsampled native results. They
    -- are discarded after cleanup, before the preview is cached.
    return true,raw
end

local function scanChunk(s,size)
    local pairs={}
    local filter=s.input.parentContext
    local parents=s.queryParents or s.eligible
    local reasons,builds={}
    for i=1,size do
        local candidate
        if s.onlyPairs then
            candidate=s.onlyPairs[s.checked+i]
        else
            candidate={parents[s.i].id,parents[s.j].id}
            s.j=s.j+1
            if s.j>#parents then s.i=s.i+1; s.j=s.i+1 end
        end
        local a,b=filter.originalById[candidate[1]],filter.originalById[candidate[2]]
        local allowed,reason=safety.pair(a,b,filter.policy,filter.quota)
        if allowed then
            pairs[#pairs+1]=candidate
        else
            if reason then s.excluded[reason]=s.excluded[reason]+1 end
            if reason=="gap" then
                for _,id in ipairs(candidate) do s.gapByParent[id]=(s.gapByParent[id] or 0)+1 end
            elseif reason=="reserve" then
                rememberReserve(s,candidate)
            end
            if filter.routePolicy and (not s.onlyPairs or candidate.wantedTarget) then
                local route,why=false,reason
                if reason~="reserve" then route,why=safety.pair(a,b,filter.routePolicy,filter.quota) end
                if route then
                    pairs[#pairs+1]=candidate
                    reasons[#pairs]=reason or (filter.policy.protectMaxPlus and (a.plus==100 or b.plus==100) and "maxed") or "maxPlus"
                elseif why=="reserve" and (reason=="reserve" or filter.policy.wantedIgnoreLimits)
                    and s.unlockCandidate and s.unlockCandidate(a,b)
                    and (not s.onlyPairs or safety.isUnlock(filter.policy,candidate))
                    and safety.pair(a,b,filter.unlockPolicy,filter.quota) then
                    pairs[#pairs+1]=candidate
                    reasons[#pairs]="unlock"
                end
            end
        end
        -- Reserve is checked only after both parents, level, plus and SP
        -- gap pass. Query once even if X needs a different, filtered subset
        -- of this same offer. F5 build pairs never enter ordinary matching.
        if s.buildExtras and ((filter.policy.buildAnchors and
                (filter.policy.buildAnchors[a.id] or filter.policy.buildAnchors[b.id]) and
                (not s.onlyPairs or (s.resume and candidate.buildSlot)) and enhancementOffer(s,filter,a,b,candidate)) or
            (not s.onlyPairs and reason=="reserve") or
            (s.resume and candidate.buildSlot and (allowed or reason=="reserve"))) then
            if pairs[#pairs]~=candidate then pairs[#pairs+1]=candidate end
            builds=builds or {}
            builds[#pairs]=true
            reasons[#pairs]=reasons[#pairs] or "build"
        end
    end
    if #pairs==0 then s.checked=s.checked+size; return true end
    local results,err=pairCache.query(s,pairs)
    if not results then return nil,err end
    for i,pair in ipairs(pairs) do
        local choices=results[i]
        if pair.bridgeSlot then
            for _,kind in ipairs(choices) do
                if kind==pair.bridgeKind then
                    local children,why=leanChildren(s,{kind})
                    if not children then return nil,why end
                    s.bridgeEdges=s.bridgeEdges or {}
                    local list=s.bridgeEdges[pair.bridgeSlot] or {}
                    s.bridgeEdges[pair.bridgeSlot]=list
                    list[#list+1]={a=pair[1],b=pair[2],children=children,buildCandidate=true,buildSlot=pair.bridgeSlot}
                    break
                end
            end
            if not pair.buildSlot then choices={} end
        end
        if pair.wantedTarget or pair.carrySkills or pair.buildSlot then
            local exact={}
            for _,child in ipairs(choices) do
                if child==pair.species then exact[1]=child;break end
            end
            choices=exact
        end
        if builds and builds[i] and #choices>0 then
            local ok,why=buildOffer(s,pair,choices)
            if not ok then return nil,why end
        end
        if reasons[i]=="unlock" then
            local exact={}
            for _,child in ipairs(choices) do
                local a,b=filter.originalById[pair[1]],filter.originalById[pair[2]]
                if s.unlockCandidate(a,b,child) then exact[#exact+1]=child end
            end
            choices=exact
        end
        if reasons[i]~="build" then
            local ok,why=record(s,pair,choices,nil,reasons[i])
            if not ok then return nil,why end
        end
    end
    s.checked=s.checked+size
    return true
end

-- Recovery authorizes a new preview of exactly the old two individuals.
function M.restrict(s,requested)
    if s.checked~=0 or type(requested)~="table" then return nil,tr("续做范围无效", "Invalid recovery selection.") end
    local eligible,routeParents,used,allowed,wanted={},{},{},{},{}
    for _,m in ipairs(s.eligible) do eligible[m.id]=true end
    for _,m in ipairs(s.queryParents or {}) do routeParents[m.id]=true end
    for _,id in ipairs(s.wanted) do wanted[id]=true end
    for _,p in ipairs(requested) do
        if not p.a or not p.b or p.a==p.b or used[p.a] or used[p.b] then return nil,tr("上次配对名单重复", "A pairing appears twice in the previous list.") end
        used[p.a],used[p.b]=true,true
        local goal=s.goal
        local approved=not p.wantedTarget or (wanted[p.wantedTarget] and p.species)
        if p.carrySkills then approved=s.input.smart and not p.wantedTarget and p.species end
        if p.buildSlot then
            approved=s.buildSlots and s.buildSlots[p.buildSlot] and p.species and safety.isBuild(s.input.parentContext.policy,p)
        end
        local parents=(p.wantedTarget or (p.buildSlot and s.input.parentContext.policy.buildAnchors)) and routeParents or eligible
        if approved and (s.input.parentContext.policy.buildAnchors or p.seedStep~=nil) then
            approved=safety.validBuildGain(s.input.parentContext.policy,p,s.byId[p.a],s.byId[p.b])
        end
        if approved and parents[p.a] and parents[p.b] and (#s.wanted>0 or not goal or (goal.before<goal.copies and
            not goal.protectedTarget[p.a] and not goal.protectedTarget[p.b])) then
            allowed[#allowed+1]={p.a,p.b,wantedTarget=p.wantedTarget,wantedFinal=p.wantedFinal,xRouteGoal=p.xRouteGoal,species=p.species,carrySkills=p.carrySkills,
                buildSlot=p.buildSlot,buildFinal=p.buildFinal,buildRequired=p.buildRequired,seedStep=p.seedStep}
            if p.carrySkills then
                s.enhancePins=s.enhancePins or {}
                s.enhancePins[p.a]=p
            end
        end
    end
    s.onlyPairs,s.total=allowed,#allowed
    return true
end

-- Count individuals once, against the original plan. A rejected combination
-- is not an excluded parent. The same monster can have dozens of offers.
local function unmatched(s,rows,routed,ids,edges)
    local used,offered,free,matchedEdge,openEdge={},{},{},{},{}
    for _,r in ipairs(rows) do used[r.a],used[r.b]=true,true end
    local function available(id) return not used[id] and not routed[id] end
    local remaining,n={},0
    local blocks=s.reserveBlocks
    s.reserveBlocks=nil
    for id,b in pairs(blocks or {}) do
        if available(id) then
            remaining[b.word]=(remaining[b.word] or 0)|b.bit
            n=n+1
        end
    end
    local function allBlockedByReserve(id)
        if n<2 then return false end
        for word,mask in pairs(remaining) do
            if ((blocks[id][word] or 0)&mask)~=mask then return false end
        end
        return true
    end
    for i,p in ipairs(s.input.pairs) do
        if i%256==0 then s.input.pulse() end
        offered[p.a],offered[p.b]=true,true
        if available(p.a) and available(p.b) then free[p.a],free[p.b]=true,true end
    end
    for i,e in ipairs(edges or {}) do
        if i%256==0 then s.input.pulse() end
        local a,b=ids[e.a],ids[e.b]
        matchedEdge[a],matchedEdge[b]=true,true
        if available(a) and available(b) then openEdge[a],openEdge[b]=true,true end
    end
    local twoSkill={}
    local u={total=0,route=0,gap=0,none=0,busy=0,loss=0,batch=0}
    for _,m in ipairs(s.eligible) do
        local id=m.id
        if not used[id] then
            local reason
            if routed[id] then reason="route"
            elseif #s.eligible>1 and s.gapByParent[id]==#s.eligible-1 then reason="gap"
            elseif allBlockedByReserve(id) then reason="loss"
            elseif not offered[id] then reason="none"
            elseif openEdge[id] then reason="batch"
            elseif matchedEdge[id] or not free[id] then reason="busy"
            else reason="loss" end
            u[reason],u.total=u[reason]+1,u.total+1
            -- Cache only the classification. Names and stock belong to the live roster.
            if #m.skills==2 then twoSkill[id]=reason end
        end
    end
    return u,twoSkill
end

-- Cleanup can only see a numeric exception for the exact child pinned by the
-- current route plan. A recovery must also have approved that goal and child.
local function keepRouteOffers(s)
    if not s.hasRouteOnly and not s.onlyPairs then return end
    local pins,recovery={},{}
    for _,r in ipairs(s.wantedRoute.rows) do pins[r.a],pins[r.b]=r,r end
    for _,p in ipairs(s.onlyPairs or {}) do recovery[p[1]],recovery[p[2]]=p,p end
    local function keep(e)
        local previous=recovery[e.a]
        if not e.routeOnly and not (previous and previous.wantedTarget) then return true end
        local pin=pins[e.a]
        if not pin or pins[e.b]~=pin then return false end
        local policy=s.input.parentContext.policy
        if e.xOnly and not safety.isUnlock(policy,pin) then return false end
        if e.routeOnly and e.routeReason~="unlock" and not policy.wantedIgnoreLimits then return false end
        if s.onlyPairs then
            if not previous or previous~=recovery[e.b] or previous.wantedTarget~=pin.wantedTarget or previous.species~=pin.species
                or previous.xRouteGoal~=pin.xRouteGoal then return false end
        end
        for _,child in ipairs(e.children) do
            if child.species==pin.species then e.children={child};return true end
        end
        return false
    end
    local offers,n=s.input.pairs,0
    for i,e in ipairs(offers) do
        if i%256==0 then s.input.pulse() end
        if keep(e) then n=n+1;offers[n]=e end
    end
    for i=#offers,n+1,-1 do offers[i]=nil end
end

-- A resumed donor step bypasses the original F6 material trial. Recheck
-- its actual inheritance after all pairs have shared the current quota.
local function resumeLoss(s,row)
    return s.resume and row.buildReserveLoss and seedStep.optional(row)
end

local function finish(s)
    local rows,err
    local materialPairs,cleanupOffers
    if #s.wanted>0 then
        s.wantedRoute,err=reuse.checkedRoute(s,wantedRoutes,planner)
        if not s.wantedRoute then return nil,err end
        if not s.onlyPairs and not s.resume then
            s.input.pulse("ingredients",0,0)
            require("species_recruit").annotate(s)
            require("route_reservations").commit(s)
        end
        require("tree_lock").apply(s)
        if not s.onlyPairs and not s.resume then require("scout_tasks").protect(s) end
        keepRouteOffers(s)
    end
    local builds
    if next(s.input.parentContext.policy.builds or {}) then
        builds=require("build_planner").plan(s,planningParents,M.subset)
        s.buildExtras,s.bridgeEdges=nil,nil
        seedStep.bindFallback(s,builds)
    end
    local assignments=builds or s.wantedRoute
    if s.input.sparseCleanup then
        if not builds then materialPairs=require("route_materials").sample(s) end
        local ok,offers=shortlist(s,assignments)
        if not ok then return nil,offers end
        cleanupOffers=offers
    end
    -- Only score the ordinary graph once route selection, reservations
    -- and any sparse shortlist are final. Lean native children are shared.
    if s.input.smart and not (s.goal or s.onlyPairs or s.resume) then
        s.preferTwo=true
        for i,edge in ipairs(s.input.pairs) do
            if i%256==0 then s.input.pulse() end
            local a,b=s.byId[edge.a],s.byId[edge.b]
            local left,right=#a.skills,#b.skills
            if left==2 or right==2 then
                for _,child in ipairs(edge.children) do
                    local score=child.score
                    if score and score.full and not edge.routeOnly then
                        if left<=2 and right<=2 then score.twoTwo=(left==2 and right==2) and 2 or 1
                        else score.twoThree=1 end
                        if score.spare and score.graduates<0 then
                            local _,_,plus=preferences.enhancement(a,b,child.rank)
                            if plus and plus>=math.max(a.plus,b.plus) and plus>math.min(a.plus,b.plus) then
                                score.graduates=0
                            end
                        end
                    end
                end
            end
        end
    end
    s.input.pulse("score",0,#s.input.pairs)
    local routed,ids,edges={}
    if (s.filterCounts or s.input.smart) and not s.goal and not s.onlyPairs then
        if assignments then
            for id in pairs(assignments.held) do routed[id]=true end
            for _,r in ipairs(assignments.rows) do routed[r.a],routed[r.b]=true,true end
        end
        s.input.reportGraph=function(order,graph) ids,edges=order,graph end
    end
    if s.goal then
        local seed
        if s.wantedRoute then
            seed,err=wantedRoutes.apply(s.input,s.wantedRoute,planner,true)
            if not seed then return nil,err end
        end
        rows,err=goals.planRows(s,planner.plan,seed,s.wantedRoute and s.wantedRoute.held)
        if rows then
            rows,err=planner.subset(s.input,rows)
            if rows then s.input.withheld=(s.goal.withheld or 0)+(err or 0) end
        end
    elseif assignments then rows,err=wantedRoutes.apply(s.input,assignments,planner)
    else rows,err=planner.plan(s.input) end
    s.input.reportGraph=nil
    if not rows then return nil,err end
    s.finalizing=true
    for i,row in ipairs(rows) do
        s.input.pulse("points",i-1,#rows)
        local done,why=finalizeRow(s,row)
        if not done then return nil,why end
    end
    if not builds and ids and edges and s.input.smart and not s.goal and not s.onlyPairs and not s.resume and #s.eligible>=2*#rows+2 then
        rows,s.exchange=require("pair_exchange").improve(s,rows,ids,edges,routed,M.subset)
        s.input.withheld=math.max(0,(s.input.withheld or 0)-s.exchange.added)
    end
    if not builds and not s.goal and not s.onlyPairs and not s.resume then
        rows,s.discovery=require("pair_exchange").discover(s,rows,M.subset,materialPairs)
    end
    local routeClaims=routed
    if s.wantedRoute then
        if not builds and (not s.input.sparseCleanup or materialPairs) then
            rows=require("route_materials").extend(s,rows,M.subset,materialPairs,record)
        end
        wantedRoutes.finalize(s.wantedRoute,rows)
        routed={}
        for id in pairs(s.wantedRoute.held) do routed[id]=true end
        for _,r in ipairs(s.wantedRoute.rows) do routed[r.a],routed[r.b]=true,true end
    end
    if not builds and s.input.smart and not s.goal and not s.onlyPairs and not s.resume and #s.eligible>2*#rows then
        rows=require("enhancement_pairs").extend(s,rows,M.subset,cleanupOffers or s.input.pairs,routeClaims)
    end
    cleanupOffers=nil
    s.withheld=s.input.withheld or 0
    if seedStep.fallbackConflicts(s.input.parentContext.policy,rows) then
        rows,err=M.subset(s,rows)
        if not rows then return nil,err end
        s.withheld=s.withheld+err
    end
    if s.resume then
        for _,row in ipairs(rows) do
            if resumeLoss(s,row) then
                rows,err=M.subset(s,rows)
                if not rows then return nil,err end
                s.withheld=s.withheld+err
                break
            end
        end
    end
    if s.filterCounts and not s.goal and not s.onlyPairs then
        local counts,twoSkill=unmatched(s,rows,routed,ids,edges)
        s.filterCounts.pairStats={checked=s.checked,gap=s.excluded.gap,reserve=s.excluded.reserve,
            offers=s.ordinaryOffers,sampled=s.nativeOffers and #s.input.pairs,
            planned=#rows,withheld=s.withheld,discovery=s.discovery,
            unmatched=counts,twoSkill=twoSkill}
    end
    -- Scope construction may repeat the native inheritance checks when
    -- reserves withheld a pair. Keep it inside the same cancellable budget.
    bindBuildPins(s,rows)
    if s.preparePreview then
        s.input.pulse("review",0,#rows)
        s.preparedScope,err=s.preparePreview(s,rows)
        if not s.preparedScope then return nil,err end
    end
    s.matchCacheHits=s.input.matchIndex and s.input.matchIndex.hits or 0
    reuse.store(s)
    return rows
end

-- Medium paddocks can still hit the full route search depth. A 3 ms
-- slice per delayed callback spends most of a long search waiting for
-- frames. Ramp up only for sustained work, bounded like a large scan.
function M.frameBudget(s,now)
    if s.reused or s.resume or s.onlyPairs then return 0.003 end
    local dt=s.previousTick and now-s.previousTick
    s.previousTick=now
    if dt and dt>0 and dt<0.080 then
        s.tickInterval=(s.tickInterval or dt)*0.9+dt*0.1
    end
    if not s.tickInterval or (s.scanTicks or 0)<5 then return 0.003 end
    -- Long medium-sized plans can spend hundreds of frames waiting for
    -- the next callback. Grow gradually, leaving short searches unchanged.
    if s.scanTicks>60 and dt and dt>0 and dt<0.080 then
        local ramp=math.min(1,(s.scanTicks-60)/60)
        return math.max(0.003,math.min(0.006+0.003*ramp,s.tickInterval*(0.30+0.06*ramp)))
    end
    return math.max(0.003,math.min(0.006,s.tickInterval*0.3))
end

-- Allow a larger slice only when a long query would otherwise run slowly.
-- Smooth callback intervals and ignore pauses. A slow frame must not grant
-- unlimited work on the next tick. Leave the post-query UI budget unchanged.
function M.queryBudget(s,now)
    if s.checked>=s.total or s.total<200000 then return 0.006 end
    local last=s.lastQueryTick
    s.lastQueryTick=now
    local dt=last and now-last or 0
    if dt>0 and dt<0.080 then
        s.interval=(s.interval or dt)*0.90+dt*0.10
    end
    if s.checked<2048 or not s.interval then return 0.006 end
    local estimated=(s.queryWork or 0)*s.total/s.checked
    local fraction=math.min(0.45,estimated/200)
    return math.max(0.006,math.min(0.013,s.interval*fraction))
end

-- A cold custom search can identify a trained carrier only after initial
-- filtering. Rebuild the affected pools and claims before the first pair
-- query, retaining the same raw snapshot, stock and quota for F9.
local function rebind(s)
    local ctx=s.input.parentContext
    local p=ctx.policy
    local anchors,locks=p.buildAnchors,p.buildLocks
    safety.bindBuilds(p,s.raw.monsters,s.raw)
    local function same(a,b)
        for id,slot in pairs(a or {}) do if not b or b[id]~=slot then return false end end
        for id in pairs(b or {}) do if not a or not a[id] then return false end end
        return true
    end
    if same(anchors,p.buildAnchors) and same(locks,p.buildLocks) then return true end
    ctx.eligible,ctx.protectedTwoPlusZero={},0
    for _,m in ipairs(s.raw.monsters) do
        if not (ctx.blocked and ctx.blocked[m.id]) and safety.eligible(m,p,ctx.quota) then
            ctx.eligible[#ctx.eligible+1]=m
        elseif m.protected and safety.structural(m,p) then
            ctx.protectedTwoPlusZero=ctx.protectedTwoPlusZero+1
        end
    end
    p.materialClaims=nil
    if s.filterCounts then s.filterCounts=safety.explain(s.raw.monsters,p,ctx.blocked) end
    return M.begin(s.raw,s.db,s.index,s.children,s.readSkills,s.childrenBatch,ctx,nil,s)
end

-- Every pair uses two actual parent IDs; the game can consult their ancestry.
-- Amortise the native lookup and version checks while bounding each frame.
function M.step(s,count,budgetSeconds)
    if s.reused then
        s.preparePreview=nil
        return true,s.preparedScope.base
    end
    local startedFrame=os.clock()
    local deadline=startedFrame+budgetSeconds
    if s.checked==0 and not s.seedPrepared and s.raw and s.raw.nativeRoster then
        local ready,why=require("build_seed_band").prepare(s,deadline)
        if not ready then return ready,why end
        if s.seedRebind and s.buildSlots and not (s.onlyPairs or s.resume or s.goal) then
            local bound,err=rebind(s)
            if not bound then return nil,err end
        end
        s.seedPrepared=true
    end
    if s.checked==0 and #(s.queryParents or s.eligible)>240 and s.input.smart and not (s.goal or s.onlyPairs or s.resume) then
        s.input.sparseCleanup=true
        s.verifyRoute=function(r)
            local filter=s.input.parentContext
            local regular,reason=safety.pair(filter.originalById[r.a],filter.originalById[r.b],filter.policy,filter.quota)
            local unlock=safety.isUnlock(filter.policy,r)
            local ok,edge=record(s,{r.a,r.b},{r.species},true,not regular and (unlock and "unlock" or reason or "maxPlus") or nil,unlock)
            if not ok then return nil,edge end
            r.scoredEdge=edge
            return edge~=nil
        end
    end
    -- Native calls cannot yield. Allow several short calls per slice but
    -- stop a dense batch from using an entire frame on one dispatch.
    local batchBudget=math.min(budgetSeconds*0.5,0.002)
    if s.idleIndex then batchBudget=math.min(batchBudget,0.00065) end
    while count>0 and s.checked<s.total do
        local replayed,why=pairCache.replayRun(s,math.min(64,count),leanChildren)
        if not replayed then return nil,why end
        if replayed>0 then
            -- Restoring a verified edge is cheaper than querying it, but
            -- still allocates a candidate and can trigger Lua collection.
            -- Cap even an all-hit frame at twice its regular pair budget.
            count=count-(replayed+1)//2
        else
            local size=math.min(s.childrenBatch and s.chunkSize or 1,count,s.total-s.checked)
            if s.edgeWork and s.edgeWork.through then
                size=math.min(size,#(s.queryParents or s.eligible)-s.j+1)
            end
            local started=os.clock()
            if s.secondsPerPair and s.secondsPerPair>0 then
                size=math.min(size,math.max(1,math.floor((deadline-started)/s.secondsPerPair)))
            end
            local ok,err=scanChunk(s,size)
            if not ok then return nil,err end
            count=count-size
            local elapsed=os.clock()-started
            s.queryWork=(s.queryWork or 0)+elapsed
            if s.childrenBatch then
                s.secondsPerPair=elapsed/size
                local target=elapsed>0 and math.floor(size*batchBudget/elapsed) or 64
                s.chunkSize=math.max(1,math.min(64,size*2,target))
            end
        end
        if os.clock()>=deadline then break end
    end
    if s.checked<s.total then return false end
    -- Start graph construction on a fresh slice after exhausting the query
    -- budget. A zero-budget caller still needs to make forward progress.
    if s.total>0 and budgetSeconds>0 and not s.finisher and not s.queryComplete then
        s.queryComplete=true
        if os.clock()>=deadline then return false end
    end
    s.finishDeadline=deadline
    if not s.finisher then
        s.input.pulse=function(phase,completed,total)
            if phase then
                if phase=="match" and completed==0 then s.matchPass=(s.matchPass or 0)+1 end
                s.phase,s.phaseDone,s.phaseTotal=phase,completed,total
            end
            if os.clock()>=s.finishDeadline then coroutine.yield() end
        end
        s.finisher=coroutine.create(function() return finish(s) end)
    end
    local ok,rows,why=coroutine.resume(s.finisher)
    if ok and coroutine.status(s.finisher)=="suspended" then return false end
    s.finisher,s.input.pulse,s.preparePreview=nil,nil,nil
    if not ok then return nil,tostring(rows) end
    if not rows then return nil,why end
    return true,rows
end

-- A replacement can keep a goal label while changing parents. A numeric
-- exception only follows the exact native recipe verified for this scan.
local function authorizedPin(s,row)
    local filter=s.input.parentContext
    local locked=s.wantedRoute and s.wantedRoute.treeLocksByUid
    local fixed=locked and (locked[row.a] or locked[row.b])
    if row.buildSlot then
        if fixed or not filter or not safety.isBuild(filter.policy,row) then return false end
        if not safety.validBuildGain(filter.policy,row,filter.originalById[row.a],filter.originalById[row.b]) then return false end
        if not s.buildPins then return true end -- During the planner's own native trials.
        local pin=s.buildPins[row.buildSlot]
        if not pin or pin.a~=row.a or pin.b~=row.b or pin.species~=row.species or pin.final~=row.buildFinal
            or pin.seedStep~=row.seedStep or pin.bridgeKey~=(row.bridge and row.bridge.key) then return false end
        for id in pairs(pin.required) do if row.buildRequired[id]~=true then return false end end
        for id in pairs(row.buildRequired) do if not pin.required[id] then return false end end
        return true
    end
    if row.seedStep~=nil then return false end
    if not filter or not row.wantedTarget then return not fixed and not row.xRouteGoal end
    local registered=s.raw.registered
    if not s.wantedRoute or not s.wantedRoute.goals[row.wantedTarget] or registered[row.wantedTarget]
        or (row.wantedFinal and registered[row.species]) then return false end
    if row.xRouteGoal and not safety.isUnlock(filter.policy,row) then return false end
    if not fixed and not safety.isUnlock(filter.policy,row) and (not filter.policy.wantedIgnoreLimits
        or safety.pair(filter.originalById[row.a],filter.originalById[row.b],filter.policy,filter.quota)) then return true end
    for _,pin in ipairs(s.wantedRoute and s.wantedRoute.rows or {}) do
        if row.a==pin.a and row.b==pin.b and row.species==pin.species and row.wantedTarget==pin.wantedTarget
            and row.wantedFinal==pin.wantedFinal and row.xRouteGoal==pin.xRouteGoal then return true end
    end
    return false
end

function M.subset(s,requested)
    local verified,extras={}
    for _,row in ipairs(requested) do
        if authorizedPin(s,row) then verified[#verified+1]=row end
        extras=extras or row.materialParent
    end
    while true do
        local rows,held=planner.subset(s.input,verified)
        if not rows then return nil,held end
        for i,row in ipairs(rows) do
            if s.input.pulse then s.input.pulse("review",i-1,#rows) end
            local done,why=finalizeRow(s,row)
            if not done then return nil,why end
        end
        local invalid=extras and require("route_materials").invalid(s,rows)
        local ctx=s.input.parentContext
        invalid=seedStep.fallbackConflicts(ctx and ctx.policy,rows,invalid)
        if s.resume then
            for _,row in ipairs(rows) do
                if resumeLoss(s,row) then
                    invalid=invalid or {}
                    invalid[row.a]=true
                end
            end
        end
        if not invalid then return rows,held+#requested-#verified end
        verified={}
        for _,row in ipairs(rows) do
            if not invalid[row.a] then verified[#verified+1]=row end
        end
    end
end

function M.firstOnly(s,first)
    if not authorizedPin(s,first) then return nil,tr("此图鉴路线已改变，请重新扫描。","This Monsterpedia route has changed. Search again.") end
    local row,err=planner.firstOnly(s.input,first)
    if not row then return nil,err end
    local done,why=finalizeRow(s,row)
    local ctx=s.input.parentContext
    if done and seedStep.fallbackConflicts(ctx and ctx.policy,{row}) then
        return nil,tr("制作方案已变化，请重新搜索。","The build changed. Search again.")
    end
    if done and (resumeLoss(s,row) or row.materialParent and require("route_materials").invalid(s,{row})) then
        return nil,tr("此图鉴路线已改变，请重新扫描。","This Monsterpedia route has changed. Search again.")
    end
    return done,why
end

return M
