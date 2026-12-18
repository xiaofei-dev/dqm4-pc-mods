-- Realize the pedigree witness from build_limits when retaining both
-- founders would lose a family. Only a priced tree is cached. The workshop
-- must still offer every child and authorize both live individuals.
local peak=require("build_peak")
local limits=require("build_limits")
local rules=require("species_route_graph")
local replay=require("build_seed_replay")
local ranks=require("synthesis_priorities")
local M={}

local catalog={species={}}
for _,s in pairs(require("species_recipes").species) do catalog.species[s[1]]={rank=s[3]} end
function M.graph(pulse) return rules.build(catalog,pulse) end
local function family(k) return peak.family(nil,k) end
local function cap(k) return ranks.cap(limits.rank(k)) end
local function same(x,y,a,b) return x==a and y==b or x==b and y==a end

-- A ready adult can replace an intermediate only if its exact parents
-- still activate the four-grandparent recipe consuming it.
function M.matches(step,m)
    local pair=step.recipeParents
    return not pair or m.parents and same(m.parents[1],m.parents[2],pair[1],pair[2])
end

local function fits(g,slot,kind)
    if slot==kind then return true end
    local group,grade=rules.familySlot(slot)
    if not group or g.group[kind]~=group then return false end
    if not grade then return true end
    local rank=math.min(6,g.rank[kind])
    if grade:sub(1,1)=="<" then return rank<tonumber(grade:sub(2)) end
    return rank==rules.grade(grade)
end

local function regular(g,k,a,b)
    if k==a or k==b then return true end
    for _,r in ipairs(g.rules[k] or {}) do
        if fits(g,r[1],a) and fits(g,r[2],b) or fits(g,r[1],b) and fits(g,r[2],a) then return true end
    end
end

-- Compare real founders against the useful share of each stat. This is
-- an ordering heuristic only. Every chosen branch is replayed separately.
local function groups(goal,pulse)
    local need={}
    local forecast=require("build_growth").forecast
    for i=1,6 do
        local c=peak.limit(goal.kind,i,goal.size,goal.cap,10,goal.nature)
        need[i]=4*(c-forecast(0,c,i,goal.rank,1))
    end
    local lists,values={[0]={}},{}
    for k in pairs(catalog.species) do
        pulse()
        local m=replay.founder(k,"L")
        if m then
            local f=family(k)
            local score=0
            for i=1,6 do score=score+need[i]*math.min(need[i],m.low[i]) end
            values[k]=score
            lists[f]=lists[f] or {}
            table.insert(lists[f],k)
            table.insert(lists[0],k)
        end
    end
    for _,list in pairs(lists) do
        table.sort(list,function(a,b)
            if values[a]~=values[b] then return values[a]>values[b] end
            return a<b
        end)
    end
    return lists
end

local function node(kind,left,right,fixed)
    return {kind=kind,left=left,right=right,recipeParents=fixed}
end

-- Expand the actual pair attached to a four-ancestor slot. A parent can
-- be retained, or the two exact ancestors can produce another species.
local function sources(g,lists,slot,f)
    local parents=g.carriers[slot]
    local rows={}
    if parents then
        local a,b=parents[1],parents[2]
        for _,k in ipairs(lists[f]) do
            if regular(g,k,a,b) then
                local swap=k==b or k~=a and cap(b)>cap(a)
                rows[#rows+1]=node(k,swap and b or a,swap and a or b,parents)
                if #rows==3 then break end
            end
        end
    else
        for _,k in ipairs(lists[f]) do
            if fits(g,slot,k) then
                rows[#rows+1]=k
                if #rows==3 then break end
            end
        end
    end
    return rows
end

local function branches(g,lists,k,pair,flexible)
    local a,b=pair[1],pair[2]
    local familyOfParent=family(k)
    local out={}
    if familyOfParent==a or familyOfParent==b then
        local mates=lists[familyOfParent==a and b or a]
        local function add(body)
            for t=1,2 do out[#out+1]=node(body,body,mates[t]) end
        end
        if flexible then
            for _,body in ipairs(lists[familyOfParent]) do
                if body~=k and (flexible==true or fits(g,flexible,body)) then add(body) end
                if #out>=6 then break end
            end
        end
        add(k)
        return out
    end
    local function expand(x,y)
        local left,right=sources(g,lists,x,a),sources(g,lists,y,b)
        for _,l in ipairs(left) do for _,r in ipairs(right) do
            out[#out+1]=node(k,l,r)
        end end
    end
    for _,r in ipairs(g.rules[k] or {}) do
        expand(r[1],r[2])
        if a~=b then expand(r[2],r[1]) end
    end
    return out
end

local function witness(g,lists,goal,t)
    local a,b=t.a,t.b or t.partner and lists[t.partner][1]
    if not a or not b or not t.left or not t.right then return end
    if a~=goal.kind and b~=goal.kind and not regular(g,goal.kind,a,b) then
        -- The last cross itself can require four exact grandparents.
        local function exact(slot,k,pair)
            local p=g.carriers[slot]
            if p and same(family(p[1]),family(p[2]),pair[1],pair[2]) and regular(g,k,p[1],p[2]) then
                return node(k,p[1],p[2],p)
            end
        end
        for _,r in ipairs(g.rules[goal.kind] or {}) do
            for j=1,2 do
                local l,d=exact(r[j],a,t.left),exact(r[3-j],b,t.right)
                if l and d then return {l},{d} end
            end
        end
        return
    end
    local x,y
    if a~=goal.kind and b~=goal.kind then
        for _,r in ipairs(g.rules[goal.kind] or {}) do
            if fits(g,r[1],a) and fits(g,r[2],b) then x,y=r[1],r[2]; break end
            if fits(g,r[2],a) and fits(g,r[1],b) then x,y=r[2],r[1]; break end
        end
    end
    local left=branches(g,lists,a,t.left,b==goal.kind or x and rules.familySlot(x) and x)
    local right=branches(g,lists,b,t.right,a==goal.kind or y and rules.familySlot(y) and y)
    if b==goal.kind then return right,left end
    return left,right
end

-- Build enhancement on one side before forming the required family pair.
-- A handoff gets its own retained step, never overwriting a fixed ancestor.
local function expand(g,tree,goal,pulse,depth,filler,settings)
    local steps,index={},0
    local function append(k,a,b,n)
        local plus=rules.plus(a,b,100)
        if not rules.permits(g,k,a.kind,b.kind,plus) then return end
        steps[#steps+1]={kind=k,left=a.source,right=b.source,leftSize="L",rightSize="L",
            size=n.size or "L",nature=n.nature or "積極的",recipeParents=n.recipeParents}
        return {source=#steps,kind=k,plus=rules.birth(g,k,plus)}
    end
    local function take(n,want,spine)
        pulse()
        if type(n)=="string" then
            local m={source=n,kind=n,plus=0}
            if want>cap(n) then return end
            if spine and n~=goal.kind then m=append(n,m,m,{}) end
            index=index+1
            local cfg=settings and settings[index]
            local donor=cfg and cfg.donor or filler
            for _=1,cfg and cfg.depth or depth do
                local source={source=donor,kind=donor,plus=0}
                local adult=source
                if cfg then
                    for _=1,cfg.preparation or 2 do adult=append(donor,adult,source,{nature=peak.targetNature(1)}) end
                end
                m=append(n,m,adult,cfg or {})
            end
            while m.plus<want do m=append(n,m,{source=n,kind=n,plus=0},{}) end
            return m
        end
        if want>cap(n.kind) then return end
        local function capacity(x) return cap(type(x)=="string" and x or x.kind) end
        local need=math.max(0,want-20)
        local l=capacity(n.left)>=need
        local a=take(n.left,l and need or 0,spine)
        local b=take(n.right,l and 0 or need,false)
        if a and b then
            local m=append(n.kind,a,b,n)
            if m and m.plus>=want then return m end
        end
    end
    if take(tree,goal.cap,true) then return steps end
end

-- Price both immediate parents over all training sizes and personalities.
-- A cheap profile comparison only chooses what to replay. It cannot set
-- the budget or establish that any four-ancestor recipe is valid.
local function optimize(steps,goal,pulse)
    local last=steps[#steps]
    local generated={}
    local function parent(x)
        if type(x)=="number" then return generated[x] end
        return replay.founder(x,"L")
    end
    for i=1,#steps-1 do
        pulse()
        local step=steps[i]
        local a,b=parent(step.left),parent(step.right)
        if not a or not b then return end
        if i==last.left or i==last.right then
            generated[i]=require("build_seed_profiles")(a,b,step.kind)
        else
            generated[i]=require("build_seed_profiles")(a,b,step.kind,step.nature)[1]
        end
    end
    local x,y=generated[last.left],generated[last.right]
    local m=replay.cross(x[1],y[1],goal,false)
    if not m then return end
    local l,r=require("build_seed_custom").closest(goal,m.scores,x,y,pulse)
    if not l or not r then return end
    local a,b=steps[last.left],steps[last.right]
    a.size,a.nature,b.size,b.nature=l.size,l.nature,r.size,r.nature
    return l,r
end

-- Two low-grade parents can both be far below cap even at Lv.100.
-- Strengthen each of the four ancestors independently, testing one
-- donor per family, then each training nature. Keep only improvements
-- and admit an outcome only after a complete replay of the chosen tree.
local function refine(tree,lists,goal,price)
    local donors,natures={},require("build_birth").natures
    for i=1,8 do donors[i]=lists[i][1] end
    for _,initial in ipairs({"積極的",goal.nature}) do
        local cfg={}
        for i=1,4 do cfg[i]={donor=lists[0][1],nature=i%2==1 and initial or "積極的"} end
        local best=price(tree.left,tree.right,2,cfg)
        if not best or best==0 then return end
        for _,field in ipairs({"donor","nature"}) do
            for _,branch in ipairs(cfg) do
                local keep=branch[field]
                for _,value in ipairs(field=="donor" and donors or natures) do
                    if value~=keep then
                        branch[field]=value
                        local score=price(tree.left,tree.right,2,cfg)
                        if score==0 then return end
                        if score and score<best then best,keep=score,value end
                    end
                end
                branch[field]=keep
            end
        end
    end
end

function M.solve(kind,size,focus,secondary,pulse)
    local meta={species=kind,focus=focus,secondary=secondary}
    local t=limits.target(meta)
    if not t then return end
    pulse=pulse or function() end
    local goal={kind=kind,size=size,rank=limits.rank(kind),cap=cap(kind),nature=peak.targetNature(focus),
        native=require("build_birth").size(kind)}
    local g=M.graph(pulse)
    local lists=groups(goal,pulse)
    local left,right=witness(g,lists,goal,t)
    local key=table.concat({kind,size,focus,secondary or 0},"/")
    local floor,best,nearest,count=nil,nil,nil,0
    local conditional,fallback
    local function price(a,b,depth,settings)
        local tree=node(kind,a,b)
        tree.size,tree.nature=size,goal.nature
        local steps=expand(g,tree,goal,pulse,depth,lists[0][1],settings)
        if steps then
            local row={rank=goal.rank,cap=goal.cap,primary=t.score,secondary=t.secondary,steps=steps}
            -- Prefer the usual L preparation if already sufficient. A
            -- tied small-size training profile can erase the surplus a
            -- live substitute needs on the next scan.
            if depth==0 and select(2,replay.range(key,row,nil,nil,pulse))==0 then
                row.low,row.high=0,0
                best=row
                return
            end
            local l,r=optimize(steps,goal,pulse)
            if not l then return end
            if settings then
                local _,minimum,score=replay.cross(l,r,goal,true)
                -- A near miss can still improve the retained fallback.
                -- Continue searching for a natural finish in either case.
                if minimum~=0 and (not score or conditional or fallback and score>fallback.high) then
                    if not settings.conditional then return score end
                    return
                end
            end
            local lo,hi=replay.range(key,row,nil,nil,pulse)
            if hi then
                row.low,row.high=lo,hi
                if hi==0 then best=row; return 0 end
                if lo==0 then
                    row.conditional=true
                    if not conditional or hi<conditional.high
                        or hi==conditional.high and #steps<#conditional.steps then conditional=row end
                    if settings then return hi end
                end
                if not nearest or nearest.high>hi then nearest={left=a,right=b,high=hi} end
                floor=floor or require("build_seed_floor").model(kind,size,focus,secondary,pulse)
                if floor==0 and lo>0 and (not fallback or hi<fallback.high or hi==fallback.high and
                    (lo<fallback.low or lo==fallback.low and #steps<#fallback.steps)) then fallback=row end
                if floor>0 and floor<=lo and (not best or hi<best.high or hi==best.high and lo<best.low) then best=row end
                if settings and not settings.conditional then return hi end
            end
        end
    end
    if left and right then
        for _,depth in ipairs({0,2,3}) do
            for _,a in ipairs(left) do
                for _,b in ipairs(right) do
                    price(a,b,depth)
                    count=count+1
                    if best and best.high==0 then return best end
                    if count>=96 then break end
                end
                if count>=96 then break end
            end
            if count>=96 then break end
        end
    end
    local alternatives=require("build_seed_ancestry")(g,lists,goal,t,focus,secondary,fits,pulse)
    for i=1,math.min(#alternatives,20) do
        local x=alternatives[i]
        local a=branches(g,lists,x.a,x.left)[1]
        local b=branches(g,lists,x.b,x.right)[1]
        if a and b then
            for _,n in ipairs({0,3}) do
                price(a,b,n)
                if best and best.high==0 then return best end
            end
        end
    end
    if not best and nearest and floor==0 then refine(nearest,lists,goal,price) end
    if not best and floor==0 then require("build_seed_nested")(g,lists,goal,t,pulse,node,price) end
    return best or conditional or fallback
end

return M
