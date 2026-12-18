-- Compare a detour of any rank, an optional second retention and a verified return.
-- A forecast is never a substitute for a native offer or an archive token.
-- Each real cross must pass its own normal offer, roster and review checks.
local peak=require("build_peak")
local dual=require("build_dual")
local growth=require("build_growth")
local inherit=require("build_inheritance")
local budget=require("build_seed_mode")
local grade=require("species_route_graph").grade
local limits=require("synthesis_priorities")
local M={}

local function number(n,lo,hi)
    return math.type(n)=="integer" and n>=lo and n<=hi
end

-- Remember the kind of detour, independent of level, translated names,
-- individual IDs and ordering of an equivalent pair of ancestors.
local function signature(retained,spare,before,via,repair)
    local hash=0xcbf29ce484222325
    local function add(value)
        local s=string.pack("<s2",value or "")
        for i=1,#s do hash=(hash~s:byte(i))*0x100000001b3 end
    end
    add(tostring(before))
    if repair then add("return") end
    for _,m in ipairs({retained,spare,via}) do
        add(m.kind)
        add(m.size)
        add(m.personality)
        local a,b=m.parents[1] or "",m.parents[2] or ""
        if a>b then a,b=b,a end
        add(a)
        add(b)
    end
    return ("%016x"):format(hash)
end

local function available(spec,a,b)
    local known={}
    for _,m in ipairs({a,b}) do
        for _,t in ipairs(m.skills) do
            local id=type(t)=="table" and t.id or t
            if id then known[id]=true end
        end
    end
    for _,id in ipairs(spec.skills) do if not known[id] then return false end end
    return true
end

local function valid(m,cap)
    return m and type(m.id)=="string" and m.id~="" and type(m.kind)=="string"
        and number(m.level,1,100) and number(m.plus,0,cap) and type(m.baseStats)=="table"
        and type(m.parents)=="table" and type(m.grandparents)=="table"
        and require("parent_policy").validTrees(m.skills,false)
end

-- Use the same growth curve and usable (clamped) values as ordinary
-- parent training. Level checkpoints never modify the original rows.
local function parent(m,map,rank)
    local base=inherit.base(m,map)
    if not base then return end
    local v={id=m.id,kind=m.kind,size=m.size,personality=m.personality,parents=m.parents,
        grandparents=m.grandparents,plus=m.plus,baseStats={}}
    if m.level==100 then
        v.level,v.baseStats=100,base
        return function() return v end
    end
    local cap,gain={},{}
    local key=peak.catalogKey(m.kind,map)
    for i=1,6 do
        cap[i]=peak.limit(key,i,m.size,m.plus,peak.score(i,m.parents,m.grandparents,map),m.personality)
        gain[i]=growth.forecast(0,cap[i],i,rank,1)
    end
    return function(level)
        if v.level~=level then
            v.level=level
            for i=1,6 do
                v.baseStats[i]=math.min(cap[i],base[i]+gain[i]*(level-m.level)//99)
            end
        end
        return v
    end
end

-- Score each potential carrier using only funded adjustments. Keep all six stats
-- together. The second assessment uses the actual born individual's
-- inherited talents, lineage, enhancement, size and nature.
local function carrier(p,a,b,rank,kind,goal,manual)
    local parents,grand={a.kind,b.kind},{a.parents[1],a.parents[2],b.parents[1],b.parents[2]}
    local key=peak.catalogKey(kind,p.buildFamilies)
    local scores,profiles,bonus={},{},{}
    local previous,leftPlus,rightPlus
    for i=1,6 do
        scores[i]=peak.score(i,parents,grand,p.buildFamilies)
        if not scores[i] then return end
    end
    local function add(m)
        profiles[#profiles+1]={kind=kind,size=m.size,personality=m.personality,source=m,
            parents=parents,grandparents=grand,baseStats={},cap={},gain={}}
    end
    add(a)
    if a.size~=b.size or a.personality~=b.personality then add(b) end
    return function(x,y,level)
        local plus=select(3,limits.enhancement(x,y,rank))
        -- Training can change a carrier's enhancement even at the same
        -- return cap. Reprice its child whenever either parent changes.
        if plus~=previous or leftPlus~=a.plus or rightPlus~=b.plus then
            local l,r=inherit.caps(a,p.buildFamilies),inherit.caps(b,p.buildFamilies)
            for i=1,6 do
                bonus[i]=inherit.bonus(key,i,plus,scores[i],l and l[i],r and r[i])
            end
            previous,leftPlus,rightPlus=plus,a.plus,b.plus
        end
        for _,v in ipairs(profiles) do
            if v.plus~=plus then
                if goal and (p.materialItems or manual) then
                    v.plus,v.size,v.personality=plus,v.source.size,v.source.personality
                    local items=require("rework_inventory")
                    if manual then
                        local plan=items.material(goal,v,p.buildFamilies)
                        v.size,v.personality=plan.size,peak.targetNature(plan.focus)
                    else
                        local size,nature=items.canMaterial(p,goal,v)
                        v.size,v.personality=size or v.size,nature or v.personality
                    end
                end
                for i=1,6 do
                    local cap=peak.limit(key,i,v.size,plus,scores[i],v.personality)
                    if not cap or cap<1 then return end
                    v.cap[i]=cap
                    v.gain[i]=growth.forecast(0,cap,i,rank,1)
                end
                v.plus=plus
            end
            v.level=level
            for i=1,6 do
                local born=inherit.born(x.baseStats[i],y.baseStats[i],bonus[i])
                v.baseStats[i]=math.min(v.cap[i],born+v.gain[i]*(level-1)//99)
            end
        end
        return profiles
    end
end

M.carrier=carrier

local function blocked(reason,plan)
    plan=plan or {}
    plan.reason,plan.blocked=reason,true
    return nil,plan
end

-- Once the current generation's lock has moved, compare to the verified
-- pre-departure budget. The carrier's own stat deficit is irrelevant.
local function baseline(p,slot,spec,body,outbound)
    if not outbound then return spec.reworkBest end
    if spec.fresh and not spec.rework then
        -- The actual union has already passed available() above.
        local profile=setmetatable({skills=spec.skills},{__index=body})
        local best,estimate=growth.progressCost(profile,p,slot)
        if not estimate then return best end
        return
    end
    local best=select(3,growth.reworkTarget(body,p,slot))
    if not best then
        -- A donor can cover a missing target talent. Compute a stat-only
        -- comparison once the actual union has passed available().
        local profile=setmetatable({skills=spec.skills},{__index=body})
        best=select(3,growth.reworkTarget(profile,p,slot))
    end
    return best or spec.reworkBest
end

-- The carrier will itself have to be a parent. When the effective
-- enhancement limit binds, stop the forecast at the highest safe sum.
local function trainingBounds(body,donor,rank,minimum,maximum)
    local x,y=math.max(minimum,body.level),math.max(minimum,donor.level)
    if limits.cap(rank)<=maximum then return 100,100 end
    local left,right={plus=body.plus},{plus=donor.plus}
    for sum=200,x+y,-1 do
        left.level,right.level=math.min(sum-y,100),math.max(sum-100,y)
        if select(3,limits.enhancement(left,right,rank))<=maximum then
            local first=math.max(x,math.min(sum-y,sum//2))
            return first,sum-first
        end
    end
end

-- A different training checkpoint changes the parents' values. Once the
-- child's plus is fixed at the target cap, the six thresholds depend only
-- on the two generations of ancestry and their traits. Obtain them once
-- from build_inheritance and rescore the actual individual values in Lua.
local function cost(profiles,x,y,mode,ceiling)
    local total,count,largest=0,0,0
    for _,rows in ipairs(profiles) do
        local sum,n=0,0
        for i,row in ipairs(rows) do
            local born=inherit.born(x[i],y[i],row.bonus)
            local seeds=(math.max(row.floor,row.minimum-born)+2)//3
            if seeds>0 then
                sum,n=sum+seeds,n+1
                largest=math.max(largest,seeds)
            end
        end
        total,count=math.max(total,sum),math.max(count,n)
    end
    return total,budget.accepts(mode,count,largest,total,ceiling)
end

-- Before searching for a fourth individual, reject branches that can
-- never produce the two required scores. The optional second retention
-- replaces the source species in the return child's grandparents.
local function pedigree(spec,mid,spare,map)
    local score=peak.predict(spec,mid,spare,map)
    local side=dual.predict(spec,mid,spare,map)
    return score and score>=peak.goalScore(spec,map)
        and (not spec.secondary or side and side>=(dual.target(spec,map) or 99)),score,side
end

function M.viable(p,slot,body,donor,spare,via)
    local mid={kind=donor.kind,parents={donor.kind,via and via.kind or body.kind}}
    return (pedigree(p.builds[slot],mid,spare,p.buildFamilies))
end

local function from(m,a,b)
    return m[1]==a and m[2]==b or m[2]==a and m[1]==b
end

local function source(spec,body,repair)
    local k=body.kind
    if from(body.parents,spec.species,k) then return true end
    if repair or not spec.bridgeTried or (body.parents[1]~=k and body.parents[2]~=k) then return false end
    local g=body.grandparents
    return from(g,spec.species,k) or from({g[3],g[4]},spec.species,k)
end

local function calculate(p,slot,body,mate,spare,db,via,repair,scan)
    local spec=p and p.builds and p.builds[slot]
    local cap=p and p.buildCaps and p.buildCaps[slot]
    local outbound=mate~=nil and not repair
    if not (cap and db and db.species and p.buildMaxPlus and not p.onlyTwoSkills
        and spec and spec.focus and spec.skills and #spec.skills>=1 and #spec.skills<=3
        and outbound==(not spec.bridgeKind) and (require("build_rework").matches(spec,body)
            or outbound and not via and spec.fresh and not spec.rework and body and not body.completed
                and body.kind==spec.species)) then
        return blocked("data")
    end
    local mode=budget.mode(p)
    local ceiling=require("build_seed_band").ceiling(p,slot)
    if outbound and mode=="ignore" then return blocked("budget") end
    local minimum,maximum=p.minLevel or 10,require("parent_policy").effectiveMax(p)
    local retained=outbound and mate or body
    if not (valid(body,maximum) and valid(spare,maximum) and spare.kind==spec.species
        and retained.kind~=spec.species and body.id~=spare.id and not spare.completed
        and (not mate or valid(mate,maximum) and mate.id~=spare.id and body.id~=mate.id and not mate.completed))
        then return blocked("data") end
    if via and not (valid(via,maximum) and not via.completed and via.id~=spare.id
        and via.id~=body.id and via.id~=retained.id) then return blocked("data") end
    if repair then
        if mate.kind~=spec.bridgeViaKind or mate.id~=spec.bridgeVia then return blocked("data") end
    elseif spec.bridgeVia then return blocked("data") end
    local function gradeOf(m)
        local t=m and db.species[m.kind]
        if t and not require("species_route_graph").internal(m.kind) then return grade(t.rank) end
    end
    local rank=gradeOf(retained)
    local extra=via or repair and mate
    local extraRank=gradeOf(extra)
    if not (rank and gradeOf(spare)==cap.rank and cap.cap==limits.cap(cap.rank)
        and (not extra or extraRank)) then return blocked("data") end

    local map=p.buildFamilies
    local mid=mate and {kind=retained.kind,parents={retained.kind,extra and extra.kind or body.kind}} or body
    local fits,score,side=pedigree(spec,mid,spare,map)
    local plan={kind=retained.kind,uid=spare.id,training={},score=score,secondary=side}
    if not fits or not outbound and not source(spec,body,repair) then return blocked("lineage",plan) end
    if not available(spec,body,retained) then return blocked("skills",plan) end
    local function forecast(m,r)
        if not scan then return parent(m,map,r) end
        if not scan.parents[m] then scan.parents[m]=parent(m,map,r) end
        return scan.parents[m]
    end
    local start=forecast(body,outbound and cap.rank or rank)
    local train=mate and forecast(mate,repair and extraRank or rank)
    local back=forecast(spare,cap.rank)
    local prepare=via and forecast(via,extraRank)
    if not (start and back and (not mate or train) and (not via or prepare)) then return blocked("data",plan) end
    plan.before=scan and scan.before or baseline(p,slot,spec,body,outbound)
    if not number(plan.before,1,99999) then return blocked("data",plan) end
    if scan then scan.before=plan.before end
    plan.key=mate and signature(retained,spare,plan.before,extra,repair) or spec.bridgeKey
    if not plan.key or mate and plan.key==spec.bridgeTried then return blocked("repeat",plan) end
    if via then plan.via,plan.viaKind=via.id,via.kind end
    if repair then plan.mateKind=mate.kind end
    local threshold=math.min(plan.before,spec.reworkMiss or plan.before)
    local first,second,level,partnerLevel,extraLevel,trainedLevel=100,100,100,100,100,100
    local project
    if mate then
        -- A second retained birth needs room for its own level bonus.
        -- Reserve that headroom before choosing a first training target.
        local ceiling=maximum
        if via and limits.cap(rank)>maximum then
            local bonus=select(3,limits.enhancement({level=minimum,plus=0},
                {level=math.max(minimum,via.level),plus=0},rank))
            ceiling=maximum-bonus
            if via.plus>ceiling then return blocked("enhancement",plan) end
        end
        first,second=trainingBounds(body,mate,rank,minimum,ceiling)
        if not first then return blocked("enhancement",plan) end
        project=scan and scan.carriers[mate] or carrier(p,body,mate,rank,retained.kind,spec.fresh and spec)
        if not project then return blocked("data",plan) end
        if scan then scan.carriers[mate]=project end
        if via then
            local plus=select(3,limits.enhancement(start(first),train(second),rank))
            level,extraLevel=trainingBounds({level=1,plus=plus},via,rank,minimum,maximum)
            if not level then return blocked("enhancement",plan) end
        end
    end
    local verified=p.reworkItems and p or setmetatable({reworkItems={}},{__index=p})
    local target,plain,rebirth,children,pricedPlus={},{},{},{},{}
    local function result(rate)
        local profiles=mate and project(start(first),train(second),level) or nil
        if not mate then profiles={start(level)} end
        local partner=back(partnerLevel)
        if not profiles or profiles[1].plus>maximum then return end
        local initial=profiles[1].plus
        if via then
            local n=0
            for i,m in ipairs(profiles) do
                rebirth[i]=rebirth[i] or carrier(p,m,via,rank,retained.kind,spec.fresh and spec)
                local nextGen=rebirth[i] and rebirth[i](m,prepare(extraLevel),trainedLevel)
                if not nextGen or nextGen[1].plus>maximum then return end
                for _,v in ipairs(nextGen) do n=n+1;children[n]=v end
            end
            profiles=children
        end
        if select(3,limits.enhancement(profiles[1],partner,cap.rank))~=cap.cap then return end
        local worst,final,fit=0,true,0
        for i,v in ipairs(profiles) do
            if pricedPlus[i]~=v.plus then
                local c=inherit.project(spec,v,partner,verified,slot)
                if not c then return end
                target[i]=c.profiles or {c.rows}
                pricedPlus[i],plain[i]=v.plus,nil
            end
            local total,ok=cost(target[i],v.baseStats,partner.baseStats,mode,ceiling)
            if not ok then
                -- An improving return outside the budget is another
                -- intermediate. Price only adjustments available to it.
                if not plain[i] then
                    local c=inherit.material(spec,v,partner,verified,slot)
                    if not c then return end
                    plain[i]=c.profiles or {c.rows}
                end
                total=cost(plain[i],v.baseStats,partner.baseStats,mode,ceiling)
                final=false
            end
            worst=math.max(worst,total)
            if rate then
                fit=math.max(fit,inherit.fit(ok and target[i] or plain[i],v.baseStats,partner.baseStats))
            end
        end
        return worst,final,initial,via and profiles[1].plus or nil,fit
    end
    local after,final,plus=result()
    if not after then return blocked("enhancement",plan) end
    plan.after,plan.final,plan.plus=after,final,plus
    -- Require more than a rounding-only nominal gain before committing
    -- two births. Once away, allow any genuine measured improvement.
    if (not final and after>=threshold-(outbound and 1 or 0)) or (outbound and after>=plan.before) then
        return blocked("budget",plan)
    end

    -- Shorten training for each individual. Each chosen checkpoint has
    -- to pass the complete forecast, including both enhancement gates.
    local function trim(low,upper,set)
        while low<upper do
            local n=(low+upper)//2
            set(n)
            local amount,ok=result()
            if amount and (final and ok and (not outbound or amount<plan.before) or not final and amount<=after)
                then upper=n else low=n+1 end
        end
        set(low)
    end
    if mate then
        if not outbound or final or body.level==100 then
            trim(math.max(body.level,minimum),first,function(n) first=n end)
        end
        trim(math.max(mate.level,minimum),second,function(n) second=n end)
    end
    trim(math.max(spare.level,minimum),partnerLevel,function(n) partnerLevel=n end)
    if via then trim(math.max(via.level,minimum),extraLevel,function(n) extraLevel=n end) end
    trim(mate and minimum or math.max(body.level,minimum),level,function(n) level=n end)
    if via then trim(minimum,trainedLevel,function(n) trainedLevel=n end) end
    plan.after,plan.final,plan.plus,plan.viaPlus,plan.fit=result(true)
    -- Two carriers can hit the same ceiling even when the first one
    -- consumed much larger stats. Break that last tie on usable inputs.
    local function total(m)
        local s=m.baseStats
        return s[1]+s[2]+s[3]+s[4]+s[5]+s[6]
    end
    plan.inputStats=total(back(partnerLevel))+(mate and total(train(second)) or 0)
        +(via and total(prepare(extraLevel)) or 0)
    plan.level,plan.spareLevel,plan.viaLevel=level,partnerLevel,via and trainedLevel or nil
    local function trainTo(m,n)
        if m.level<n then plan.training[m.id]=n end
    end
    if mate then
        trainTo(body,first)
        trainTo(mate,second)
    else trainTo(body,level) end
    if via then trainTo(via,extraLevel) end
    trainTo(spare,partnerLevel)
    plan.ready=not next(plan.training)
    return plan
end

-- One outgoing comparison pass, one fixed body and roster. Reuse growth
-- curves, never an outcome, a reservation or a subsequent F9 assessment.
function M.search(p,slot,body,db)
    local scan={parents={},carriers={}}
    return function(donor,spare,via)
        return calculate(p,slot,body,donor,spare,db,via,nil,scan)
    end
end

function M.evaluate(p,slot,body,donor,spare,db,via)
    if not donor then return blocked("data") end
    return calculate(p,slot,body,donor,spare,db,via)
end

function M.viaPlan(p,slot,body,via,spare,db)
    if not via then return blocked("data") end
    return calculate(p,slot,body,via,spare,db,nil,true)
end

function M.returnPlan(p,slot,body,spare,db)
    return calculate(p,slot,body,nil,spare,db)
end

return M
