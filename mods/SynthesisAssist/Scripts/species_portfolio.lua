-- A bestiary entry requires one birth. Its individual can subsequently
-- become the parent of another entry. Each forest below pays for every
-- original individual exactly once and counts each unlocked species once.
local function disjoint(used,held)
    for uid in pairs(used) do if held[uid] then return false end end
    return true
end

local function better(a,b)
    if not b then return true end
    for i=1,#a do if a[i]~=b[i] then return a[i]>b[i] end end
    return false
end

local function assign(options,pop,pulse,budget,incumbent)
    local best=incumbent or {}
    local taken,chosen={},{}
    local visits=0
    local possible={[#options+1]=0}
    for i=#options,1,-1 do
        local mask=possible[i+1]
        for _,o in ipairs(options[i]) do mask=mask|o.covered end
        possible[i]=mask
    end
    local function search(i,covered,now,steps,ready)
        if visits>=budget or (best.score and pop[covered|possible[i]]<best.score[1]) then return end
        visits=visits+1
        if visits%256==0 then pulse() end
        if i>#options then
            local score={pop[covered],pop[now],-steps,ready}
            if better(score,best.score) then best={score=score,order={table.unpack(chosen)}} end
            return
        end
        for _,o in ipairs(options[i]) do
            if visits>=budget then break end
            local p=o.plan
            local nextCovered=covered|o.covered
            if nextCovered~=covered and (not best.score or pop[nextCovered|possible[i+1]]>=best.score[1])
                and disjoint(p.used,taken) then
                for uid in pairs(p.used) do taken[uid]=true end
                chosen[#chosen+1]=o
                search(i+1,nextCovered,now|o.now,steps+p.steps,ready+p.ready)
                chosen[#chosen]=nil
                for uid in pairs(p.used) do taken[uid]=nil end
            end
        end
        search(i+1,covered,now,steps,ready)
    end
    search(1,0,0,0,0)
    return best
end

-- Reopen only full lists for selected goals. Their cheapest trees can all
-- spend the same individual that another goal needs. Share the existing
-- ingredient lists and the rest of the search graph.
local function widenRoots(c,goals,join,width)
    local alternatives,tries={},0
    for _,g in ipairs(goals) do
        local base=c.full[g.id]
        if base and #base>=c.width then
            local list={table.unpack(base)}
            alternatives[g.id]=list
            for _,rule in ipairs(c.rules[g.id] or {}) do
                for _,b in ipairs(c.full[rule[2]] or {}) do
                    for _,a in ipairs(c.full[rule[1]] or {}) do
                        if tries>=6000 then return alternatives,tries end
                        tries=tries+1
                        join(c,g.id,a,b,list,width,rule)
                    end
                end
            end
        end
    end
    return alternatives,tries
end

-- Keep alternatives for each combination of entries when an actual recipe
-- takes a selected species as its parent.
local function crossGoalRecipes(c,goals,bits,births,join,maskMax,width)
    local groups={}
    for _,g in ipairs(goals) do groups[g.id]={} end
    local alternatives,tries={},0
    if width>6 then alternatives,tries=widenRoots(c,goals,join,2*width) end
    local filled=false
    local function ingredients(id)
        local base=alternatives[id] or c.full[id] or {}
        if not groups[id] then return base end
        local list={table.unpack(base)}
        for mask=1,maskMax do
            for _,p in ipairs(groups[id][mask] or {}) do list[#list+1]=p end
        end
        return list
    end
    for depth=1,#goals-1 do
        local changed=false
        for _,g in ipairs(goals) do
            for _,r in ipairs(c.rules[g.id] or {}) do
                if r[2] and (bits[r[1]] or bits[r[2]]) then
                    local left,right=ingredients(r[1]),ingredients(r[2])
                    for _,x in ipairs(left) do
                        local covers=bits[g.id]|births(x.node)
                        for _,y in ipairs(right) do
                            tries=tries+1
                            if tries>24000 then return groups,filled,alternatives end
                            local mask=covers|births(y.node)
                            if mask~=bits[g.id] then
                                local pool=groups[g.id][mask] or {}
                                groups[g.id][mask]=pool
                                if join(c,g.id,x,y,pool,width,r) then changed=true end
                                if #pool==width then filled=true end
                            end
                        end
                    end
                end
            end
        end
        if not changed then break end
    end
    return groups,filled,alternatives
end

return function(c,goals,policy,join,inspectRoute)
    local bits,options,xMask={},{},0
    for i,g in ipairs(goals) do
        bits[g.id]=1<<(i-1)
        if c.xGoals and c.xGoals[g.id] then xMask=xMask|bits[g.id] end
    end
    local maskMax=(1<<#goals)-1
    local pop={[0]=0}
    -- A selected X outweighs every S combined. Use the same weights in
    -- the pruning bound, including X born inside another target's tree.
    for mask=1,maskMax do
        local rest=mask&(mask-1)
        pop[mask]=pop[rest]+1+(((mask~rest)&xMask)~=0 and #goals or 0)
    end
    local memo={}
    local function births(n)
        local cached=memo[n]
        if cached then return cached[1],cached[2] end
        local covered,now=0,0
        if n.offer then
            covered=bits[n.offer.child.species] or 0
            now=covered
        elseif n.first then
            local a,x=births(n.first)
            local b,y=births(n.second)
            covered,now=a|b|(bits[n.id] or 0),x|y
        end
        memo[n]={covered,now}
        return covered,now
    end
    local function addPlan(list,id,p)
        if not p or p.missing~=0 or p.ready==0 then return end
        local covered,now=births(p.node)
        if covered&bits[id]==0 then return end
        local d={}
        inspectRoute(c,p.node,policy,d)
        if not d.manual then
            list[#list+1]={id=id,plan=p,covered=covered,now=now,fixed=true,order=#list+1}
        end
    end
    for i,g in ipairs(goals) do
        local choices={}
        addPlan(choices,g.id,g.plan)
        for _,p in ipairs(c.full[g.id] or {}) do if p~=g.plan then addPlan(choices,g.id,p) end end
        options[i]=choices
    end
    -- Four goals with up to 12 cached trees, one continued tree and a skip
    -- have fewer than 42,000 tree-search nodes. Keep this result on ties.
    local best=assign(options,pop,c.pulse,42000)
    -- When species A is an ingredient for goal B, two ways to make A
    -- unlock the same entries yet may leave different parents for C and D.
    -- Only widen a full shortlist if the cheaper pass left a goal out.
    for _,width in ipairs({6,12}) do
        if best.score[1]>=pop[maskMax] then break end
        local groups,filled,alternatives=crossGoalRecipes(c,goals,bits,births,join,maskMax,width)
        local modified=false
        local expanded={}
        for i,g in ipairs(goals) do
            local extra={}
            for mask=1,maskMax do
                for _,p in ipairs(groups[g.id][mask] or {}) do addPlan(extra,g.id,p) end
            end
            local base=c.full[g.id] or {}
            if #base>=c.width then filled=true end
            if alternatives[g.id] then
                local seen={}
                for _,p in ipairs(base) do seen[p]=true end
                for _,p in ipairs(alternatives[g.id]) do
                    if not seen[p] then addPlan(extra,g.id,p) end
                end
            end
            if #extra>0 then
                modified=true
                table.sort(extra,function(a,b)
                    if pop[a.covered]~=pop[b.covered] then return pop[a.covered]>pop[b.covered] end
                    if a.plan.steps~=b.plan.steps then return a.plan.steps<b.plan.steps end
                    return a.order<b.order
                end)
                for _,o in ipairs(options[i]) do extra[#extra+1]=o end
                expanded[i]=extra
            else
                expanded[i]=options[i]
            end
        end
        if modified then best=assign(expanded,pop,c.pulse,50000,best) end
        if not filled then break end
    end
    if #best.order==0 then return end
    local picked={}
    for _,o in ipairs(best.order) do picked[o.id]=true end
    for _,g in ipairs(goals) do if not picked[g.id] then best.order[#best.order+1]=g end end
    return best.order
end
