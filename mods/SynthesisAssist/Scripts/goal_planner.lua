local preferences=require("synthesis_priorities")
local safety=require("parent_policy")
local locale = require("synth_locale")
local tr = locale.t
local M={}

local function label(db,id)
    local row=db.skills[id]
    return row and row.name~="" and row.name or id
end

function M.targets(index,db)
    local out={}
    for id in pairs(index.caps) do
        if db.skills[id] then out[#out+1]={id=id,name=label(db,id),terminal=index.terminal[id]==true} end
    end
    table.sort(out,function(a,b)
        if a.terminal~=b.terminal then return a.terminal end
        if a.name~=b.name then return a.name<b.name end
        return a.id<b.id
    end)
    return out
end

-- Each route is a set of distinct mastered ingredients. Native recipes pick
-- the first unused mastered tree in each ordered group. Replay that rule on
-- every candidate set; an overlapping choice cannot satisfy two groups.
function M.routes(index,target)
    local byKey={}
    local function insert(ids)
        table.sort(ids)
        byKey[table.concat(ids,"\0")]=ids
    end
    for id,list in pairs(index.recipes.nextSkills) do
        for _,out in ipairs(list) do if out==target then insert({id}) end end
    end
    for key,list in pairs(index.recipes.special or {}) do
        for _,out in ipairs(list) do
            if out==target then local a,b=key:match("^([^%z]+)%z([^%z]+)$"); insert({a,b}) end
        end
    end
    local groups=index.recipes.groups and index.recipes.groups[target]
    -- Two parents can carry at most six distinct trees in a future manual pairing.
    if groups and #groups<=6 then
        local held={}
        local function visit(i)
            if i>#groups then
                local used,ids={},{}
                for _,g in ipairs(groups) do
                    local chosen
                    for _,id in ipairs(g) do if held[id] and not used[id] then chosen=id; break end end
                    if not chosen then return end
                    used[chosen]=true
                    ids[#ids+1]=chosen
                end
                insert(ids)
                return
            end
            for _,id in ipairs(groups[i]) do
                if not held[id] then
                    held[id]=true
                    visit(i+1)
                    held[id]=nil
                end
            end
        end
        visit(1)
    end
    local keys={}
    for k in pairs(byKey) do keys[#keys+1]=k end
    table.sort(keys)
    local routes={}
    for i,k in ipairs(keys) do routes[i]=byKey[k] end
    return routes
end

function M.inspect(raw,db,index,config)
    if not config or not index or not index.caps or not index.caps[config.target] or
        not db.skills[config.target] or math.type(config.copies)~="integer" or config.copies<1 or config.copies>99 then
        return nil,tr("请选择有效的目标树与 1–99 份", "Select a valid target talent and 1–99 copies.")
    end
    local g={target=config.target,copies=config.copies,routes=M.routes(index,config.target),before=0,
        offers={},needs={[config.target]=true},index=index,db=db,raw=raw,protectedTarget={},reserved={}}
    g.materialRoutes,g.dependents={},{}
    local function visit(id,routes)
        if g.materialRoutes[id] then return end
        routes=routes or M.routes(index,id)
        g.materialRoutes[id]=routes
        for _,route in ipairs(routes) do
            for _,ingredient in ipairs(route) do
                g.needs[ingredient]=true
                g.dependents[ingredient]=g.dependents[ingredient] or {}
                g.dependents[ingredient][id]=true
                visit(ingredient)
            end
        end
    end
    visit(g.target,g.routes)
    -- A single-input chain can start several generations below the target.
    -- Only current parents ever enter a proposal. Each new generation is replanned.
    g.chain={}
    local alternatives,seen=g.routes,{[g.target]=true}
    while #alternatives==1 and #alternatives[1]==1 do
        local id=alternatives[1][1]
        if seen[id] then break end
        seen[id],g.needs[id]=true,true
        g.chain[#g.chain+1]=id
        alternatives=g.materialRoutes[id]
    end
    for _,m in ipairs(raw.monsters) do
        for _,sk in ipairs(m.skills) do
            if sk.id==g.target then g.before=g.before+1; g.protectedTarget[m.id]=true; break end
        end
    end
    return g
end

-- The requested tree is mandatory. Compare the remaining benefit of each
-- feasible investment for a species. Different offspring may rank differently
-- once the player’s species and talent preferences are applied across the batch.
local function compareOffers(a,b)
    if a.graduates~=b.graduates then return a.graduates-b.graduates end
    if (a.coverage or 0)~=(b.coverage or 0) then return (a.coverage or 0)-(b.coverage or 0) end
    if a.combos~=b.combos then return a.combos-b.combos end
    if a.upgrades~=b.upgrades then return a.upgrades-b.upgrades end
    if a.route~=b.route then return (a.route or 0)-(b.route or 0) end
    return b.cost-a.cost
end
M.compareOffers=compareOffers

-- Retain each legal species with its own score. A rare child can justify a
-- talent trade once; other pairs can then choose a better inheritance again.
function M.offerChild(offer,child,score,goal,a,b)
    score.retainedPlus,score.usablePlus=preferences.enhancement(a,b,child.rank)
    offer.children[#offer.children+1]={species=child.species,name=child.name,rank=child.rank,
        score=score,goalSkill=goal}
    if not offer.best or compareOffers(score,offer.best)>0 then offer.best=score end
end

function M.finishOffer(offer)
    local best=offer.best
    if not best then return nil end
    offer.graduates,offer.coverage,offer.combos=best.graduates,best.coverage,best.combos
    offer.upgrades,offer.route,offer.cost,offer.progress=best.upgrades,best.route,best.cost,best.progress
    offer.best=nil
    return offer
end

function M.record(scan,pair,children,held,plans,allowed)
    local g=scan.goal
    local parents=scan.input.parentContext.originalById
    if g.before>=g.copies or g.protectedTarget[pair[1]] or g.protectedTarget[pair[2]] then return end
    local feasible={}
    for _,plan in ipairs(plans) do
        for _,id in ipairs(plan.targets) do
            if g.needs[id] and not held[id] then feasible[id]=math.min(feasible[id] or math.huge,plan.cost) end
        end
    end
    local offers={}
    local function add(id,child,cost)
        local candidate={rank=child.rank,cost=cost,graduates=0,coverage=0,combos=0,upgrades=0,route=0}
        if allowed then
            local actual=allowed(child,id)
            if not actual then return end
            if type(actual)=="table" then
                candidate.cost,candidate.graduates=actual.cost,actual.graduates
                candidate.combos,candidate.upgrades=actual.combos,actual.upgrades
                candidate.route=actual.route or 0
                candidate.coverage=actual.coverage or 0
            elseif type(actual)=="number" then candidate.cost=actual end
        end
        candidate.progress=999-candidate.cost
        local offer=offers[id] or {a=pair[1],b=pair[2],children={}}
        offers[id]=offer
        M.offerChild(offer,child,candidate,id,parents[pair[1]],parents[pair[2]])
    end
    for _,child in ipairs(children) do
        local innate=scan.db.species[child.species].innate
        for id,cost in pairs(feasible) do add(id,child,innate==id and 0 or cost) end
        if innate and g.needs[innate] and not held[innate] and not feasible[innate] then add(innate,child,0) end
    end
    for id,offer in pairs(offers) do
        local list=g.offers[id] or {}
        list[#list+1]=M.finishOffer(offer)
        g.offers[id]=list
    end
end

local function stock(g,rows)
    local used,monsters,byTree={}, {}, {}
    local function add(m)
        monsters[#monsters+1]=m
        for _,s in ipairs(m.skills) do
            if g.needs[s.id] then
                local list=byTree[s.id] or {}
                list[#list+1]={m=m,points=s.points or 0}
                byTree[s.id]=list
            end
        end
    end
    for i,row in ipairs(rows) do
        used[row.a],used[row.b]=true,true
        local m={row=i,id=false,nickname=row.name or row.species,skills={},level=1}
        for j,id in ipairs(row.skills) do
            m.skills[j]={id=id,points=row.skillPoints and row.skillPoints[j] or 0}
            if id==g.target then m.finished=true end
        end
        add(m)
    end
    for _,m in ipairs(g.raw.monsters) do if not used[m.id] then add(m) end end
    local function order(x,y)
        if x.m.protected~=y.m.protected and (x.m.protected or y.m.protected) then return not x.m.protected end
        local xp=x.points+(x.m.unspent or 0)
        local yp=y.points+(y.m.unspent or 0)
        if xp~=yp then return xp>yp end
        if x.points~=y.points then return x.points>y.points end
        return tostring(x.m.id or x.m.row)<tostring(y.m.id or y.m.row)
    end
    for _,list in pairs(byTree) do table.sort(list,order) end
    return byTree,used,monsters
end

local function canUse(g,m)
    return not m.completed and not m.finished and (not m.id or (g.eligible and g.eligible[m.id]) or (not g.eligible and not m.protected))
        and not g.protectedTarget[m.id] and not (g.blocked and g.blocked[m.id])
end

-- Holding a donor for a later generation consumes no copies. The actual
-- mating and inheritance checks enforce shared floors across the batch.
local function donors(g,quota)
    return function(m)
        if not canUse(g,m) then return false end
        -- Three mandatory returns leave no slot for the next upgrade.
        local slots=0
        for _,s in ipairs(m.skills) do
            local key=safety.key(g.index.lineage,s.id)
            -- A direct promotion can use the protected ingredient's slot.
            if quota and quota[key]==0 and not (g.index.lineage and g.index.lineage.family[s.id] and g.needs[s.id]) then slots=slots+1 end
        end
        return slots<3
    end
end

local function holders(g,byTree,id,quota,alreadyHeld)
    local take=donors(g,quota,alreadyHeld)
    local n=0
    for _,entry in ipairs(byTree[id] or {}) do if take(entry.m) then n=n+1 end end
    return n
end

-- The post-search report can change when a player checks or unchecks a
-- pair. Keep just the endpoints needed to test the remaining alternatives.
-- The native roster reader supports at most 8192 members.
function M.reportOffers(g,pulse)
    if #g.routes<=1 then return end
    local ids,position,trees={},{},{}
    for i,m in ipairs(g.raw.monsters) do ids[i],position[m.id]=m.id,i end
    for id,edges in pairs(g.offers) do
        local chunks,block={},{}
        for _,edge in ipairs(edges) do
            block[#block+1]=string.pack("<I2I2",position[edge.a],position[edge.b])
            if #block==256 then
                chunks[#chunks+1]=table.concat(block)
                block={}
                if pulse then pulse() end
            end
        end
        chunks[#chunks+1]=table.concat(block)
        trees[id]=table.concat(chunks)
    end
    return {ids=ids,trees=trees}
end

local function hasFreeOffer(edges,used,ids)
    if ids then
        for pos=1,#edges,4 do
            local a,b=string.unpack("<I2I2",edges,pos)
            if not used[ids[a]] and not used[ids[b]] then return true end
        end
    else
        for _,edge in ipairs(edges) do
            if not used[edge.a] and not used[edge.b] then return true end
        end
    end
    return false
end

local function chooseRoute(g,byTree,used,routes,quota,alreadyHeld)
    routes=routes or g.routes
    if #routes<=1 then return routes[1] end
    -- When two ingredient choices are equally far from being made directly,
    -- prefer the branch on which a real pair can produce an earlier tier.
    local depth,queue={},{}
    local compact=g.reportOffers
    for id,edges in pairs(compact and compact.trees or g.offers) do
        if hasFreeOffer(edges,used,compact and compact.ids) then
            depth[id]=1; queue[#queue+1]=id
        end
    end
    local i=1
    while i<=#queue do
        local id=queue[i]; i=i+1
        for output in pairs((g.dependents and g.dependents[id]) or {}) do
            if not depth[output] then depth[output]=depth[id]+1; queue[#queue+1]=output end
        end
    end
    local best,missingCount,birthCount,distance,gap
    for _,route in ipairs(routes) do
        local missing,births,steps,points=0,0,0,0
        local take=donors(g,quota,alreadyHeld)
        for _,id in ipairs(route) do
            local carried
            for _,entry in ipairs(byTree[id] or {}) do if take(entry.m) then carried=entry; break end end
            if not carried then
                if depth[id]==1 then births=births+1
                else missing=missing+1; steps=steps+(depth[id] or (#queue+1)) end
            end
            points=points+math.max(0,g.index.caps[id]-(carried and (carried.points+(carried.m.unspent or 0)) or 0))
        end
        local better
        if not best or missing~=missingCount then better=not best or missing<missingCount
        elseif births~=birthCount then better=births<birthCount
        elseif steps~=distance then better=steps<distance
        else better=points<gap end
        if better then
            best,missingCount,birthCount,distance,gap=route,missing,births,steps,points
        end
    end
    return best
end

-- Plan only edges that add a requested copy. Reuse the ranch matcher including
-- its duplicate-species and last-graduation safeguards for each stage.
function M.planRows(scan,planBatch,seed,heldSpeciesMaterials)
    local g=scan.goal
    local results=seed or {}
    if #results==0 and g.before>=g.copies then return results end
    local blocked,previousBirths={},{}
    local context=scan.input.parentContext
    local remainingStock
    if context and next(context.policy.thresholds) then
        remainingStock={}
        for id,n in pairs(context.stock) do remainingStock[id]=n end
        context=setmetatable({stock=remainingStock},{__index=context})
    end
    local function budget()
        return remainingStock and safety.budget(remainingStock,context.policy)
    end
    local function hold(m)
        if m.id and not g.reserved[m.id] then
            blocked[m.id],g.reserved[m.id]=true,true
        end
    end
    local function account(row)
        blocked[row.a],blocked[row.b]=true,true
        previousBirths[row.species]=(previousBirths[row.species] or 0)+1
        if remainingStock then
            local held=safety.stock({context.originalById[row.a],context.originalById[row.b]})
            local consumed=safety.poolUse(held,context.policy)
            for id,n in pairs(held) do remainingStock[id]=(remainingStock[id] or 0)-n end
            for _,id in ipairs(row.skills or {}) do
                local key=safety.key(context.policy,id)
                if (consumed[key] or 0)>0 then
                    remainingStock[id]=(remainingStock[id] or 0)+1
                    consumed[key]=consumed[key]-1
                end
            end
        end
    end
    for uid in pairs(heldSpeciesMaterials or {}) do blocked[uid]=true end
    for _,row in ipairs(results) do account(row) end
    local function stage(id,n)
        if n<=0 then return true end
        local edges={}
        for _,edge in ipairs(g.offers[id] or {}) do
            if not blocked[edge.a] and not blocked[edge.b] then edges[#edges+1]=edge end
        end
        if #edges==0 then return true end
        local input=setmetatable({pairs=edges,parentContext=context,prioritizeCopies=true,maxPairs=n,
            previousBirths=previousBirths,previousParents=blocked},{__index=scan.input})
        local rows,err=planBatch(input)
        if not rows then return nil,err end
        g.withheld=(g.withheld or 0)+(input.withheld or 0)
        if n<#rows then
            -- Choose only the requested copies. A species gets discovery credit
            -- once across both previous ingredient stages and this shortlist.
            local byParent,quality,counts={},{},{}
            for species,count in pairs(previousBirths) do counts[species]=count end
            for _,row in ipairs(rows) do byParent[row.a],byParent[row.b]=row,row end
            for _,edge in ipairs(edges) do
                local row=byParent[edge.a]
                if row and byParent[edge.b]==row then
                    for _,child in ipairs(edge.children) do
                        if child.species==row.species then quality[row]=child.score or edge; break end
                    end
                end
            end
            local registered={}
            for species,value in pairs(scan.raw.registered or {}) do if value then registered[species]=true end end
            for _,m in ipairs(scan.input.roster or {}) do registered[m.species]=true end
            local order=preferences.normalize(scan.input.priorities)
            local stock={}
            local function prefer(a,b)
                return preferences.precedes(a,b,counts,registered,stock,quality[a],order,quality[b])
            end
            local selected={}
            for i=1,n do
                local best=1
                for j=2,#rows do if prefer(rows[j],rows[best]) then best=j end end
                local row=table.remove(rows,best)
                selected[i]=row
                counts[row.species]=(counts[row.species] or 0)+1
            end
            rows=selected
        end
        for i=1,math.min(n,#rows) do
            local row=rows[i]
            row.goalSkill=id
            results[#results+1]=row
            account(row)
        end
        return true
    end
    local before=g.before
    if #results>0 then before=#(stock(g,results)[g.target] or {}) end
    local ok,err=stage(g.target,g.copies-before)
    if not ok then return nil,err end
    local byTree,used=stock(g,results)
    local remaining=g.copies-#(byTree[g.target] or {})
    if remaining<=0 then return results end
    g.route=chooseRoute(g,byTree,used,nil,budget(),g.reserved)
    if not g.route then return results end
    local path={g.target}
    g.materialPaths={}
    if g.chain and #g.chain>1 then
        -- Cover missing copies from the highest available tier down. A child
        -- carrying two tiers is still a single future parent.
        local counted={}
        for _,entry in ipairs(byTree[g.target] or {}) do
            local m=entry.m
            counted[m.id or ("child:"..m.row)]=true
        end
        for _,id in ipairs(g.chain) do
            path[#path+1]=id
            local take=donors(g,budget(),g.reserved)
            for _,entry in ipairs(byTree[id] or {}) do
                local m=entry.m
                local key=m.id or ("child:"..m.row)
                if not counted[key] and not blocked[m.id] and take(m) then
                    counted[key]=true
                    hold(m)
                    remaining=remaining-1
                    if remaining==0 then return results end
                end
            end
            local previous=#results
            ok,err=stage(id,remaining)
            if not ok then return nil,err end
            for i=previous+1,#results do counted["child:"..i]=true end
            remaining=remaining-(#results-previous)
            if remaining==0 then return results end
            byTree=stock(g,results)
        end
    end
    local ancestors={}
    for _,id in ipairs(path) do ancestors[id]=true end
    local function planIngredients(output,demand)
        local routes=g.materialRoutes[output]
        if not routes or #routes==0 or demand<=0 then return true end
        byTree=stock(g,results)
        local route=chooseRoute(g,byTree,blocked,routes,budget(),g.reserved)
        local order={table.unpack(route)}
        -- A prepared sibling ingredient must survive as a future parent.
        local take=donors(g,budget(),g.reserved)
        for _,id in ipairs(order) do
            local n=0
            for _,entry in ipairs(byTree[id] or {}) do
                local m=entry.m
                if (not blocked[m.id] or g.reserved[m.id]) and take(m) then
                    hold(m)
                    n=n+1
                    if n>=demand then break end
                end
            end
        end
        table.sort(order,function(a,b)
            local l,r=#(g.offers[a] or {}),#(g.offers[b] or {})
            return l==r and a<b or l<r
        end)
        local function need(id)
            byTree=stock(g,results)
            return math.min(demand,g.copies-#(byTree[g.target] or {}))-holders(g,byTree,id,budget(),g.reserved)
        end
        -- Prefer making the direct ingredients. Only then descend into a
        -- missing ingredient's recipe. Every stage uses original roster offers.
        for _,id in ipairs(order) do
            if not ancestors[id] then
                local previous=#results
                local ready,why=stage(id,need(id))
                if not ready then return nil,why end
                for i=previous+1,#results do
                    local steps={id}
                    for j=#path,1,-1 do steps[#steps+1]=path[j] end
                    g.materialPaths[results[i].a]=steps
                end
            end
        end
        for _,id in ipairs(order) do
            local missing=need(id)
            if missing>0 and not ancestors[id] then
                ancestors[id]=true
                path[#path+1]=id
                local ready,why=planIngredients(id,missing)
                path[#path],ancestors[id]=nil,nil
                if not ready then return nil,why end
            end
        end
        return true
    end
    ok,err=planIngredients(path[#path],remaining)
    if not ok then return nil,err end
    return results
end

local function parentName(g,m)
    if m.row then return (tr("第%d对子代 %s", "Offspring of pair %d: %s")):format(m.row,m.nickname) end
    local kind=g.db.species[m.kind]
    return (tr("%s（个体编号 %s）", "%s (ID %s)")):format(locale.monsterName(m,kind and kind.name or m.kind),m.id)
end

local function points(m,id)
    for _,s in ipairs(m.skills) do if s.id==id then return s.points or 0 end end
end

local function shortfall(g,a,b,route)
    local ea,eb,shared=0,0,0
    for _,id in ipairs(route) do
        local x,y=points(a,id),points(b,id)
        if x==nil and y==nil then return end
        local need=math.max(0,g.index.caps[id]-(x or 0)-(y or 0))
        if not y then ea=ea+need elseif not x then eb=eb+need else shared=shared+need end
    end
    local l,r=(a.unspent or 0)-ea,(b.unspent or 0)-eb
    return math.max(0,-l)+math.max(0,-r)+math.max(0,shared-math.max(0,l)-math.max(0,r))
end

function M.report(scan,rows)
    local g=scan.goal
    if not g then return end
    local byTree,used,all=stock(g,rows)
    local after=#(byTree[g.target] or {})
    local lines={}
    local text=label(g.db,g.target)
    lines[1]=(tr("%s　%d → %d / 目标 %d 份", "%s: %d → %d copies (target %d)")):format(text,g.before,after,g.copies)
    for i,row in ipairs(rows) do
        if row.goalSkill and row.goalSkill~=g.target then
            lines[#lines+1]=(tr("第%d对先培育 %s，子代练级后可继续向 %s 进阶。", "Pair %d produces %s. Once the offspring levels up, work toward %s.")):format(i,label(g.db,row.goalSkill),text)
            local route=g.materialPaths and g.materialPaths[row.a]
            if route and route[1]==row.goalSkill and #route>2 then
                local names={}
                for _,id in ipairs(route) do names[#names+1]=label(g.db,id) end
                lines[#lines+1]=tr("进阶路线　", "Evolution path: ")..table.concat(names," → ")
            end
        end
    end
    local ownedStart=#lines+1
    local reserved={}
    local existing={}
    for _,v in ipairs(byTree[g.target] or {}) do
        if v.m.id and not (g.blocked and g.blocked[v.m.id]) then
            reserved[v.m.id]=true
            existing[#existing+1]=parentName(g,v.m)
        end
    end
    for i=1,#existing,3 do
        lines[#lines+1]=tr("已有成品　", "Already own: ")..table.concat(existing,tr("、",", "),i,math.min(i+2,#existing))
    end
    local materialStart,followStart=#lines+1,nil
    if after<g.copies then
        local policy=scan.input and scan.input.parentContext and scan.input.parentContext.policy or scan.policy
        -- The follow-up is a new generation. Its inventory includes the
        -- projected offspring; it never adds credit to this batch's budget.
        local quota=policy and safety.budget(safety.stock(all),policy)
        local route=chooseRoute(g,byTree,used,nil,quota)
        if route and g.chain and #g.chain>1 and holders(g,byTree,route[1],quota)==0 then
            for i=2,#g.chain do
                if holders(g,byTree,g.chain[i],quota)>0 then
                    route={g.chain[i]}
                    lines[#lines+1]=tr("下一步进化　", "Next evolution: ")..label(g.db,g.chain[i]).." → "..label(g.db,g.chain[i-1])
                    break
                end
            end
        end
        if route then
            local candidate,fillers,needed={},{},{}
            for _,id in ipairs(route) do needed[id]=true end
            for _,m in ipairs(all) do
                if canUse(g,m) then
                    local relevant=false
                    for _,s in ipairs(m.skills) do if needed[s.id] then relevant=true; break end end
                    local group=relevant and candidate or fillers
                    group[#group+1]=m
                end
            end
            local relevantCount=#candidate
            for _,m in ipairs(fillers) do candidate[#candidate+1]=m end
            local materials=require("reserve_materials")
            local function allowed(a,b)
                if not policy then return true end
                local held=safety.stock({a,b})
                local available,needed={[g.target]=true},{[g.target]=true}
                for id,n in pairs(held) do
                    available[id]=true
                    if not (policy.family and policy.family[id]) and quota[id] and n>quota[id] then
                        if n-1>quota[id] then return false end
                        needed[id]=true
                    end
                end
                local valid,must=materials.required(policy.materialClaims,a.id,b.id,held,available,g.target)
                if not valid then return false end
                for id in pairs(must or {}) do needed[id]=true end
                if not safety.pinFamilies(held,policy,quota,needed,available) then return false end
                local slots=0
                for _ in pairs(needed) do slots=slots+1 end
                if slots>3 then return false end
                if not a.row and not b.row then return safety.pair(a,b,policy,quota) end
                -- A proposed child's level, plus and free points need a fresh
                -- check after birth. Its inherited trees are already known.
                if not safety.validTrees(a.skills,policy.onlyTwoSkills) or not safety.validTrees(b.skills,policy.onlyTwoSkills) then return false end
                return true
            end
            local best,first,second,blocked
            for i=1,relevantCount do
                for j=i+1,#candidate do
                    local a,b=candidate[i],candidate[j]
                    local deficit=shortfall(g,a,b,route)
                    if deficit and (not best or deficit<best) then
                        if allowed(a,b) then best,first,second=deficit,a,b else blocked=true end
                    end
                    if best==0 then break end
                end
                if best==0 then break end
            end
            local names={}
            for _,id in ipairs(route) do names[#names+1]=("%s %d"):format(label(g.db,id),g.index.caps[id]) end
            lines[#lines+1]=tr("材料路线　", "Materials: ")..table.concat(names,tr(" ＋ "," + "))
            local take=donors(g,quota)
            for _,id in ipairs(route) do
                local entry,n=nil,0
                local entries=byTree[id] or {}
                if best then
                    -- Reserve the actual recommended material holders first.
                    local preferred,others={},{}
                    for _,v in ipairs(entries) do
                        local group=(v.m==first or v.m==second) and preferred or others
                        group[#group+1]=v
                    end
                    for _,v in ipairs(others) do preferred[#preferred+1]=v end
                    entries=preferred
                end
                for _,v in ipairs(entries) do
                    if take(v.m) then
                        entry=entry or v
                        if v.m.id then reserved[v.m.id]=true end
                        lines[#lines+1]=(tr("%s　%s 已投 %d，%s", "%s: %s has %d points invested, %s")):format(parentName(g,v.m),label(g.db,id),v.points,
                            v.m.row and tr("余额待出生核实", "unspent points to verify after birth") or (tr("余额 ", "unspent points: ")..tostring(v.m.unspent or 0)))
                        n=n+1
                        if n>=g.copies-after then break end
                    end
                end
                if not entry then
                    lines[#lines+1]=tr("待补材料　", "Missing material: ")..label(g.db,id)..(#(byTree[id] or {})>0 and tr("（现有持有者已保护）", " (current holders are protected)") or "")
                end
            end
            followStart=#lines+1
            if best then
                lines[#lines+1]=(tr("后续候选　%s × %s　按已知余额还差 %d 点", "Next pairing: %s × %s. Still short %d points based on known balances.")):format(parentName(g,first),parentName(g,second),best)
                lines[#lines+1]=(first.row or second.row) and (tr("子代出生并练到%d级后，请按实际强化和点数差复核。", "Once the offspring reaches level %d, check its actual plus value and point gap.")):format(policy and policy.minLevel or 10) or tr("可在普通配种页复核子代与技能。", "Check the offspring and its talents on the standard synthesis screen.")
            elseif blocked then
                lines[#lines+1]=tr("材料已有，但目前的亲本组合不满足配对或预留条件。", "You have the materials, but no current pair meets the pairing and reserve requirements.")
            end
        else lines[#lines+1]=tr("未找到这棵树的进阶材料，可留意自带它的子代或野怪。", "No material for this talent was found. Look for an offspring or wild monster that starts with it.") end
    end
    return {target=g.target,before=g.before,after=after,wanted=g.copies,lines=lines,reserved=reserved,
        ownedStart=ownedStart,materialStart=materialStart,followStart=followStart}
end

return M
