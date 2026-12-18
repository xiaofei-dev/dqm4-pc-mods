local tr = require("synth_locale").t
-- A missing reserved copy gets its own material holders for this search.
-- Prefer a later-stage tree already in the ranch over its ingredients. For
-- recipes with alternatives, choose one feasible route, not every branch.
local goals=require("goal_planner")
local M={}

-- Recipe claims guide ordinary pairing. They cannot hide a build material
-- just because it reached the minimum level for the ordinary pool.
-- Reject stale claims, and leave real stock checks to the verified trial.
function M.usableForBuild(m,claim)
    if not claim then return true end
    if type(claim)~="table" or type(claim.trees)~="table" or not next(claim.trees) then return false end
    if not m or type(m.skills)~="table" then return false end
    local held={}
    for _,s in ipairs(m.skills) do held[type(s)=="table" and s.id or s]=true end
    for id in pairs(claim.trees) do if not held[id] then return false end end
    return true
end

function M.assign(index,eligible,thresholds,stock)
    local claims,targets={},{}
    for id,n in pairs(thresholds) do
        if n>(stock[id] or 0) then targets[#targets+1]=id end
    end
    if #targets==0 then return claims end
    if not index or type(index.recipes)~="table" or type(index.recipes.nextSkills)~="table" then
        return nil,tr("缺少游戏进阶配方，无法核对预留材料", "The game's evolution recipes are missing. Could not verify reserved materials.")
    end
    local tiers=index.tiers or {}
    table.sort(targets,function(a,b)
        local x,y=tiers[a] or 0,tiers[b] or 0
        if x~=y then return x>y end
        return a<b
    end)
    local sources,routes={},{}
    for _,m in ipairs(eligible) do
        for _,s in ipairs(m.skills) do
            local list=sources[s.id] or {}
            local cost=math.max(0,(index.caps[s.id] or 0)-s.points)
            list[#list+1]={id=m.id,points=s.points,missingSP=math.max(0,cost-m.unspent),cost=cost}
            sources[s.id]=list
        end
    end
    for _,list in pairs(sources) do
        table.sort(list,function(a,b)
            if a.missingSP~=b.missingSP then return a.missingSP<b.missingSP end
            if a.cost~=b.cost then return a.cost<b.cost end
            if a.points~=b.points then return a.points>b.points end
            return tostring(a.id)<tostring(b.id)
        end)
    end
    local function recipes(id)
        if not routes[id] then routes[id]=goals.routes(index,id) end
        return routes[id]
    end
    local serial=0
    for _,target in ipairs(targets) do
        for copy=1,thresholds[target]-(stock[target] or 0) do
            serial=serial+1
            local added=0
            local function source(id)
                -- The goal itself cannot supply a missing copy. Ingredients
                -- at their floor can still be inherited alongside an upgrade.
                if id==target then return end
                local spare
                for _,m in ipairs(sources[id] or {}) do
                    local held=claims[m.id]
                    if not held then return m end
                    if not held.trees[id] and (not held.units[target] or held.units[target]==serial) then
                        if held.units[target]==serial then return m end
                        -- Separate carriers can evolve independently. Use a second
                        -- tree on the same parent when there is no separate donor.
                        spare=spare or m
                    end
                end
                return spare
            end
            -- Prefer a route with living materials over an entirely absent
            -- alternative, then minimise the missing ingredients and steps.
            local function better(missing,steps,holders,missingSP,cost,best)
                if not best.inputs then return true end
                if (holders>0)~=(best.holders>0) then return holders>0 end
                if missing~=best.missing then return missing<best.missing end
                if steps~=best.steps then return steps<best.steps end
                if missingSP~=best.missingSP then return missingSP<best.missingSP end
                if cost~=best.cost then return cost<best.cost end
                return holders>best.holders
            end
            local function route(id,visiting,memo)
                if visiting[id] then return {missing=math.huge,steps=math.huge} end
                if memo[id] then return memo[id] end
                local donor=source(id)
                if donor then return {missing=0,steps=0,holders=1,missingSP=donor.missingSP,cost=donor.cost} end
                local best={missing=1,steps=0,holders=0,missingSP=0,cost=0}
                visiting[id]=true
                for _,inputs in ipairs(recipes(id)) do
                    local missing,steps,holders,missingSP,cost=0,1,0,0,0
                    for _,item in ipairs(inputs) do
                        local part=route(item,visiting,memo)
                        missing,steps=missing+part.missing,steps+part.steps
                        holders=holders+(part.holders or 0)
                        missingSP,cost=missingSP+(part.missingSP or 0),cost+(part.cost or 0)
                    end
                    if missing<math.huge and better(missing,steps,holders,missingSP,cost,best) then
                        best={inputs=inputs,missing=missing,steps=steps,holders=holders,missingSP=missingSP,cost=cost}
                    end
                end
                visiting[id]=nil
                memo[id]=best
                return best
            end
            local function allocate(id,path,visiting)
                if visiting[id] then return end
                local m=source(id)
                if m and #path>0 then
                    local claim=claims[m.id] or {units={},trees={},items={}}
                    claim.units[target]=serial
                    claim.trees[id]=true
                    claim.items[#claim.items+1]={id=id,path=path,unit=serial}
                    claims[m.id]=claim
                    added=added+1
                    return
                end
                local chosen=route(id,visiting,{})
                if not chosen.inputs then return end
                local nextPath={table.unpack(path)}
                nextPath[#nextPath+1]=id
                visiting[id]=true
                for _,ingredient in ipairs(chosen.inputs) do allocate(ingredient,nextPath,visiting) end
                visiting[id]=nil
            end
            allocate(target,{}, {})
            if added==0 then break end
        end
    end
    return claims
end

-- At most six ingredient trees can come from two parents. Try the highest
-- reachable step first, then earlier steps and finally the original tree.
-- A later claim may need the last free slot, so undo only the choices made
-- by this call; a quota floor or an explicit goal can never be undone.
local function fit(items,i,held,available,required,units,seats)
    local item=items[i]
    if not item then return true end
    local path=item.path
    for j=1,#path+1 do
        local id=path[j] or item.id
        local unit,fixed=units[id],required[id]
        if available[id] and (j>#path or not held[id]) and
            (not unit or unit==item.unit) and (fixed or seats<3) then
            required[id],units[id]=true,item.unit
            if fit(items,i+1,held,available,required,units,seats+(fixed and 0 or 1)) then return true end
            required[id],units[id]=fixed,unit
        end
    end
    return false
end

-- Two independent copies of the same goal cannot collapse into one child.
-- Distinct goals on the same child must retain distinct skill slots.
-- Accept an actual higher-stage option only if the original pair did not
-- already carry it. Otherwise consuming the lower tree would create nothing.
function M.required(claims,a,b,held,available,goal,stock,thresholds,retainFinals)
    local left,right=claims and claims[a],claims and claims[b]
    if not left and not right then return true end
    if left and right then
        for target,unit in pairs(left.units) do
            if right.units[target] and right.units[target]~=unit then return false end
        end
    end
    local required,items={},{}
    if goal then required[goal]=true end
    if stock and thresholds then
        for id,n in pairs(held) do
            if (thresholds[id] and (stock[id] or 0)-n<thresholds[id]) or
                (retainFinals and retainFinals[id]) then required[id]=true end
        end
    end
    local count=0
    for _ in pairs(required) do count=count+1 end
    if count>3 then return false end
    if left then for _,item in ipairs(left.items) do items[#items+1]=item end end
    if right then for _,item in ipairs(right.items) do items[#items+1]=item end end
    if not fit(items,1,held,available,required,{},count) then return false end
    return true,required
end

function M.permits(claims,a,b,selected)
    if not claims or (not claims[a.id] and not claims[b.id]) then return true end
    local held,available={},{}
    for _,m in ipairs({a,b}) do for _,s in ipairs(m.skills) do held[s.id]=true end end
    for _,id in ipairs(selected) do available[id]=true end
    return M.required(claims,a.id,b.id,held,available)
end
return M
