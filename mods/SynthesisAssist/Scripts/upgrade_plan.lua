local tr = require("synth_locale").t
local links = require("skills_plan")
local safety = require("parent_policy")
local lineage = require("skill_lineage")
local endgame = require("endgame_skills")
local M, Index = {}, {}
Index.__index = Index

local function pairKey(a,b)
    if a > b then a,b = b,a end
    return a .. "\0" .. b
end

local function number(n)
    return type(n)=="number" and n>=0 and n%1==0
end

function M.new(catalog,caps)
    if caps then
        catalog = {species=catalog.species, skills=catalog.skills,maxPoints=caps,
            recipeGroups=catalog.recipeGroups,evolutions=catalog.evolutions}
    end
    local build = catalog.recipeGroups and links.native or links.new
    local recipes,err = build(catalog)
    if not recipes then return nil,err end
    local ingredients = {}
    local function prerequisite(result,source)
        ingredients[result] = ingredients[result] or {}
        ingredients[result][source] = true
    end
    for source,outputs in pairs(recipes.nextSkills) do
        for _,out in ipairs(outputs) do prerequisite(out,source) end
    end
    for key,outputs in pairs(recipes.special) do
        local a,b = key:match("^([^%z]+)%z([^%z]+)$")
        for _,out in ipairs(outputs) do prerequisite(out,a); prerequisite(out,b) end
    end
    for out,groups in pairs(recipes.groups or {}) do
        for _,group in ipairs(groups) do
            for _,id in ipairs(group) do prerequisite(out,id) end
        end
    end
    local tiers,terminal,battleReady,pending = {},{},{},{}
    for id,skill in pairs(catalog.skills) do
        if ingredients[id] then pending[id]=true else tiers[id]=0 end
        if endgame.recommended(id,skill.name,skill.catalogId) then battleReady[id]=true end
        if (ingredients[id] or battleReady[id]) and not recipes.upgradeable[id] then terminal[id] = true end
    end
    -- Depth is a tie-breaker. A cycle in an optional recipe has no finite
    -- depth and should not prevent unrelated native recipes from being used.
    repeat
        local changed = false
        for id in pairs(pending) do
            local depth = 0
            for input in pairs(ingredients[id]) do
                if not tiers[input] then depth=nil; break end
                depth = math.max(depth,tiers[input]+1)
            end
            if depth then tiers[id],pending[id],changed=depth,nil,true end
        end
    until not changed
    for id in pairs(pending) do tiers[id]=0 end
    -- A step is one generation, even when a recipe allows several alternative
    -- donors. This measures distance only. targetInfo verifies actual partners.
    local distance,nextGraduation={},{}
    for finish in pairs(catalog.skills) do
        if terminal[finish] or battleReady[finish] then
            distance[finish]=0
            local queue,steps,head={finish},{[finish]=0},1
            while head<=#queue do
                local id=queue[head]
                head=head+1
                for input in pairs(ingredients[id] or {}) do
                    if steps[input]==nil then
                        local hops=steps[id]+1
                        steps[input],queue[#queue+1]=hops,input
                        distance[input]=math.min(distance[input] or math.huge,hops)
                        -- A combat-ready ingredient may advance again, but
                        -- returning through a cycle to itself gains nothing.
                        nextGraduation[input]=math.min(nextGraduation[input] or math.huge,hops)
                    end
                end
            end
        end
    end
    return setmetatable({caps=catalog.maxPoints, recipes=recipes, upgradeable=recipes.upgradeable,
        lineage=lineage.build(catalog.skills,recipes),distance=distance,nextGraduation=nextGraduation,battleReady=battleReady,
        tiers=tiers,terminal=terminal,evolved=ingredients,profiles=setmetatable({},{__mode="k"}), cache={},cacheSize=0,cachePlans=0,cacheOrder={},cacheHead=1},Index)
end

-- Terminal copies are counted separately. A usable intermediate may still be
-- spent on a better recipe. Among other trees, prefer fewer generations, then
-- more inherited progress toward the following mastery.
function Index:routeValue(id,points)
    local distance=self.nextGraduation[id]
    if not self.upgradeable[id] or distance==nil then return 0 end
    local cap=self.caps[id]
    local filled=math.min(points or 0,cap)*99//cap
    return 9000//(1+distance)+filled
end

-- A rescan can reuse a member table after training or replacing a tree.
-- Validate its three slots by value without rebuilding a string for every pair.
local function unchanged(profile,member)
    local skills=member.skills
    if profile.unspent~=member.unspent or type(skills)~="table" or profile.count~=#skills then return false end
    for i=1,profile.count do
        local sk=skills[i]
        if type(sk)~="table" or sk.id~=profile[2*i-1] or sk.points~=profile[2*i] then return false end
    end
    return true
end
function Index:profile(mon)
    local cached=self.profiles[mon]
    if cached and unchanged(cached,mon) then return cached.key end
    if not number(mon.unspent) or not safety.validTrees(mon.skills,false) then return nil,tr("亲本技能树或余额无效", "Invalid parent talent tree or unspent points.") end
    local keys = {tostring(mon.unspent)}
    local profile={unspent=mon.unspent,count=#mon.skills}
    for i,s in ipairs(mon.skills) do
        local cap = self.caps[s.id]
        if not number(s.points) or not number(cap) or cap==0 or s.points>cap then
            return nil,tr("无法核实亲本技能的上限：", "Could not verify the parent talent cap: ") .. tostring(s.id)
        end
        keys[#keys+1] = s.id .. ":" .. s.points
        profile[2*i-1],profile[2*i]=s.id,s.points
    end
    local key = table.concat(keys,"\0")
    profile.key=key
    self.profiles[mon]=profile
    return key
end

local function inputs(index,a,b)
    local byId,order = {},{}
    for side,mon in ipairs({a,b}) do
        for _,skill in ipairs(mon.skills) do
            local id = skill.id
            local row = byId[id]
            if not row then
                row = {id=id,points={0,0},holds={false,false},cap=index.caps[id],sum=0}
                byId[id] = row
                if index.upgradeable[id] then order[#order+1] = row end
            end
            row.points[side],row.holds[side] = skill.points,true
            row.sum = row.sum+skill.points
        end
    end
    table.sort(order,function(x,y) return x.id<y.id end)
    return byId,order
end

-- A shared tree needs the missing points only once across both parents.
-- Reserve each parent's exclusive expenses before distributing shared costs.
local function spendFor(order,mask,budgets,free)
    local deltas,balance,cost = {{},{}},{budgets[1],budgets[2]},0
    local mastered,shared = {table.unpack(free)},{}
    for i,row in ipairs(order) do
        if mask & (1 << (i-1)) ~= 0 then
            local need = row.cap-row.sum
            mastered[#mastered+1] = row.id
            cost = cost+need
            if row.holds[1] and row.holds[2] then
                shared[#shared+1] = {id=row.id,need=need}
            else
                local side = row.holds[1] and 1 or 2
                if need>balance[side] then return end
                deltas[side][row.id],balance[side] = need,balance[side]-need
            end
        end
    end
    for _,r in ipairs(shared) do
        local l = math.min(r.need,balance[1])
        local r2 = r.need-l
        if r2>balance[2] then return end
        balance[1],balance[2] = balance[1]-l,balance[2]-r2
        deltas[1][r.id],deltas[2][r.id] = l,r2
    end
    return {delta=deltas,balance=balance,cost=cost},mastered
end

local function groupAvailable(groups,mastered)
    local used = {}
    for _,group in ipairs(groups) do
        local matched
        for _,id in ipairs(group) do
            if mastered[id] and not used[id] then
                matched,used[id] = true,true
                break
            end
        end
        if not matched then return false end
    end
    return true
end

local function targetInfo(index,held,mastered,p)
    local set,targets,combos,direct = {},{},{},{}
    local function add(list)
        for _,id in ipairs(list or {}) do
            if not held[id] and not set[id] then
                set[id],targets[#targets+1] = true,id
            end
        end
    end
    local full,check = {},{}
    for i,id in ipairs(mastered) do
        full[id] = true
        local single=index.recipes.nextSkills[id]
        add(single)
        for _,out in ipairs(single or {}) do direct[out]=true end
        if index.recipes.groups then
            for _,out in ipairs(index.recipes.groupResults[id] or {}) do check[out] = true end
        else
            for j=1,i-1 do
                local pair=index.recipes.special[pairKey(mastered[j],id)]
                add(pair)
                for _,out in ipairs(pair or {}) do combos[out]=true end
            end
        end
    end
    for out in pairs(check) do
        local groups=index.recipes.groups[out]
        if groupAvailable(groups,full) then
            add({out})
            if #groups==2 then combos[out]=true else direct[out]=true end
        end
    end
    for out in pairs(combos) do if direct[out] or held[out] then combos[out]=nil end end
    p.comboSet=combos
    local function priority(a,b)
        if index.terminal[a]~=index.terminal[b] then return index.terminal[a]==true end
        if index.tiers[a]~=index.tiers[b] then return index.tiers[a]>index.tiers[b] end
        return a<b
    end
    table.sort(targets,priority)
    p.targets,p.targetSet,p.count,p.tier,p.finals = targets,set,math.min(#targets,3),0,0
    for i=1,p.count do
        local id = targets[i]
        p.tier = math.max(p.tier,index.tiers[id])
        if index.terminal[id] then p.finals = p.finals+1 end
    end
    return direct
end

local function prefer(x,y)
    if x.finals~=y.finals then return x.finals>y.finals end
    if x.count~=y.count then return x.count>y.count end
    if x.tier~=y.tier then return x.tier>y.tier end
    return x.cost<y.cost
end

local function project(held,plan,budgets)
    -- A shared prerequisite can be funded by either holder. Reserve each
    -- parent's exclusive share before estimating any ONE retained tree.
    local costs,exclusiveA,exclusiveB={},0,0
    for id,row in pairs(held) do
        local required=(plan.delta[1][id] or 0)+(plan.delta[2][id] or 0)
        local roomA=row.holds[1] and row.cap-row.points[1] or 0
        local roomB=row.holds[2] and row.cap-row.points[2] or 0
        local minA,minB=math.max(0,required-roomB),math.max(0,required-roomA)
        exclusiveA,exclusiveB=exclusiveA+minA,exclusiveB+minB
        costs[id]={required=required,roomA=roomA,roomB=roomB,minA=minA,minB=minB}
    end
    local projected={}
    for id,c in pairs(costs) do
        local available=math.min(c.roomA,budgets[1]-exclusiveA+c.minA)+math.min(c.roomB,budgets[2]-exclusiveB+c.minB)
        available=math.min(available,budgets[1]+budgets[2]-plan.cost+c.required)
        projected[id]=(held[id].sum+available)//2
    end
    return projected
end

function Index:options(a,b)
    local left,err = self:profile(a)
    if not left then return nil,err end
    local right,why = self:profile(b)
    if not right then return nil,why end
    local key = left.."\1"..right
    if self.cache[key] then return self.cache[key] end
    local held,order = inputs(self,a,b)
    local free,possible,budgets = {},{},{a.unspent,b.unspent}
    for _,row in ipairs(order) do
        if row.sum>=row.cap then
            free[#free+1]=row.id
        elseif row.cap-row.sum<=(row.holds[1] and a.unspent or 0)+(row.holds[2] and b.unspent or 0) then
            possible[#possible+1]=row
        end
    end
    local distinct,result,otherRoutes = {},{},{}
    for mask=0,(1<<#possible)-1 do
        local plan,mastered = spendFor(possible,mask,budgets,free)
        if plan then
            plan.mask=mask
            local other=targetInfo(self,held,mastered,plan)
            for id in pairs(other) do otherRoutes[id]=true end
            local sig = table.concat(plan.targets,"\0")
            local previous = distinct[sig]
            if not previous or plan.cost<previous[1].cost then
                distinct[sig]={plan}
            elseif plan.cost==previous[1].cost then
                previous[#previous+1]=plan
            end
        end
    end
    result.distinctCount=0
    for _,alternatives in pairs(distinct) do
        -- Credit this pairing only for skills that actually need a two-tree
        -- recipe here. A cheaper single-tree plan may be used on finalization.
        result.distinctCount=result.distinctCount+1
        for _,p in ipairs(alternatives) do
            for id in pairs(p.comboSet) do if otherRoutes[id] then p.comboSet[id]=nil end end
            p.projected=project(held,p,budgets)
            result[#result+1]=p
        end
    end
    table.sort(result,function(x,y)
        if prefer(x,y) then return true elseif prefer(y,x) then return false end
        local left,right=table.concat(x.targets,"\0"),table.concat(y.targets,"\0")
        if left~=right then return left<right end
        return x.mask<y.mask
    end)
    -- Six independent ingredients can produce 64 different investments. Bound
    -- actual cached plans as well as profile keys, evicting oldest entries.
    while self.cacheSize>=1024 or self.cachePlans+#result>4096 do
        local old=self.cacheOrder[self.cacheHead]
        self.cachePlans=self.cachePlans-#self.cache[old]
        self.cache[old],self.cacheOrder[self.cacheHead]=nil,nil
        self.cacheSize=self.cacheSize-1
        self.cacheHead=self.cacheHead%1024+1
    end
    local tail=(self.cacheHead+self.cacheSize-1)%1024+1
    self.cacheOrder[tail],self.cache[key]=key,result
    self.cacheSize,self.cachePlans=self.cacheSize+1,self.cachePlans+#result
    return result
end

-- Build the snapshot expected by the native preview/confirmation. Keep both
-- parents and every occupied slot, even if just one point was assigned.
function Index:allocation(a,b,plan)
    if plan.cost==0 then return nil end
    local result,flat = {},{}
    for side,mon in ipairs({a,b}) do
        local skills = {}
        for _,s in ipairs(mon.skills) do
            local add = plan.delta[side][s.id] or 0
            skills[#skills+1] = {id=s.id,points=s.points,add=add}
            if add>0 then flat[#flat+1]={parent=mon.id,id=s.id,from=s.points,to=s.points+add} end
        end
        result[mon.id] = {unspent=mon.unspent,skills=skills}
    end
    return result,flat
end

local function copyPlan(p)
    local x = {delta={{},{}}, balance={p.balance[1],p.balance[2]},cost=p.cost,tier=p.tier,projected=p.projected,
        targets=p.targets,targetSet=p.targetSet,comboSet=p.comboSet,count=p.count,finals=p.finals}
    for side,adds in ipairs(p.delta) do
        for id,n in pairs(adds) do x.delta[side][id] = n end
    end
    return x
end

local function rebalance(held,required,budgets)
    local delta,left,flexible = {{},{}},{budgets[1],budgets[2]},{}
    for id,n in pairs(required) do
        local row=held[id]
        local roomA=row.holds[1] and row.cap-row.points[1] or 0
        local roomB=row.holds[2] and row.cap-row.points[2] or 0
        local minA,minB=math.max(0,n-roomB),math.max(0,n-roomA)
        delta[1][id],delta[2][id]=minA,minB
        left[1],left[2]=left[1]-minA,left[2]-minB
        if n>minA+minB then flexible[#flexible+1]={id=id,need=n-minA-minB} end
    end
    table.sort(flexible,function(a,b) return a.id<b.id end)
    for _,cost in ipairs(flexible) do
        local payA=math.min(left[1],cost.need)
        local payB=cost.need-payA
        delta[1][cost.id]=delta[1][cost.id]+payA
        delta[2][cost.id]=delta[2][cost.id]+payB
        left[1],left[2]=left[1]-payA,left[2]-payB
    end
    return delta,left
end

local function invest(index,plan,held,wanted,budgets,preferred)
    -- Only the final, inherited tree needs discretionary SP. Moving a shared
    -- prerequisite payment to its other parent can free the right SP for it.
    local costs={}
    for id in pairs(held) do
        costs[id]=(plan.delta[1][id] or 0)+(plan.delta[2][id] or 0)
    end
    local byRoute={}
    for id in pairs(wanted) do
        local row = held[id]
        if row and index.upgradeable[id] and (index.nextGraduation[id] or id==preferred) then
            local current = row.sum+costs[id]
            local projected = plan.projected[id]
            local gain = projected-current//2
            local need = projected*2-current
            local remaining = row.cap-projected
            if gain>0 then
                local route=index.lineage.family[id] or id
                local rank=id==preferred and math.huge or index.lineage.rank[id] or 0
                if not byRoute[route] or rank>byRoute[route].rank then
                    byRoute[route]={id=id,rank=rank,gain=gain,need=need,remaining=remaining,points=projected,cap=row.cap}
                end
            end
        end
    end
    -- Compare independent routes only after choosing each route's most advanced
    -- stage that can actually inherit extra points from these parents.
    local best
    for _,candidate in pairs(byRoute) do
        local hops=index.nextGraduation[candidate.id] or math.huge
        candidate.hops=candidate.id==preferred and -1 or hops
        if not best or candidate.hops<best.hops or (candidate.hops==best.hops and
            (candidate.remaining<best.remaining or (candidate.remaining==best.remaining and
            (candidate.gain>best.gain or (candidate.gain==best.gain and candidate.id<best.id))))) then
            best=candidate
        end
    end
    if best then
        costs[best.id]=costs[best.id]+best.need
        plan.delta,plan.balance=rebalance(held,costs,budgets)
        plan.cost = plan.cost+best.need
        plan.progressSkill,plan.progressGain,plan.progressPoints,plan.progressCap = best.id,best.gain,best.points,best.cap
    end
end

local function inheritedBenefit(index,plan,held,wanted,preferred)
    local bestRoute,bestGain,total=0,0,0
    for id in pairs(wanted) do
        local row=held[id]
        if row and index.upgradeable[id] then
            local invested=(plan.delta[1][id] or 0)+(plan.delta[2][id] or 0)
            local inherited=(row.sum+invested)//2
            local gain=inherited-row.sum//2
            if gain>0 then
                local route=id==preferred and 10001 or index:routeValue(id,inherited)
                if route>bestRoute or (route==bestRoute and gain>bestGain) then bestRoute,bestGain=route,gain end
                total=total+gain
            end
        end
    end
    return bestRoute,bestGain,total
end

function Index:plan(a,b,selected,innate,preferred)
    local options,why = self:options(a,b)
    if not options then return nil,why end
    local held = inputs(self,a,b)
    local wanted,required = {},{}
    for i,id in ipairs(selected or options[1].targets) do
        if selected or i<=3 then
            wanted[id] = true
            if not held[id] and id~=innate then required[id] = true end
        end
    end
    local plan,minimum,bestRoute,bestGain,bestTotal
    for _,p in ipairs(options) do
        local covers = true
        for id in pairs(required) do if not p.targetSet[id] then covers=false; break end end
        if covers and (not minimum or p.cost<=minimum) then
            local candidate=copyPlan(p)
            if selected then invest(self,candidate,held,wanted,{a.unspent,b.unspent},preferred) end
            local route,gain,total=inheritedBenefit(self,candidate,held,wanted,preferred)
            -- Equal-cost alternatives can charge different parents, leaving
            -- different amounts of SP for the skills the child actually takes.
            if not minimum or p.cost<minimum or route>bestRoute or (route==bestRoute and
                (gain>bestGain or (gain==bestGain and (total>bestTotal or (total==bestTotal and candidate.cost<plan.cost))))) then
                plan,minimum,bestRoute,bestGain,bestTotal=candidate,p.cost,route,gain,total
            end
        end
    end
    if not plan then return nil,tr("无法同时解锁所选的技能树", "The selected talents cannot all be unlocked together.") end
    plan.allocation,plan.allocations = self:allocation(a,b,plan)
    plan.allocations = plan.allocations or {}
    return plan
end

return M
