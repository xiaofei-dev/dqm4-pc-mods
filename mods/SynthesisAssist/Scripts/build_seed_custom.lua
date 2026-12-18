-- Try retained crosses before alternate recipes for a custom goal absent
-- from the precomputed catalog. Reuse measured adults and check
-- native offers later, under exactly the same rules as a catalog route.
local birth=require("build_birth")
local peak=require("build_peak")
local limits=require("build_limits")
local ranks=require("synthesis_priorities")
local replay=require("build_seed_replay")
local forecast=require("build_growth").forecast
local M={}

-- Rank founders by useful contribution to the six deficits, independent of
-- grade. Never grant these model values to a real monster in the ranch.
local founders
local function catalog(pulse)
    if founders then return founders end
    local items={}
    for id,s in pairs(require("species_recipes").species) do
        local kind=s[1]
        local m=replay.founder(kind,"L")
        if m then
            m.family,m.catalogId=peak.family(nil,kind),id
            local plus=ranks.cap(limits.rank(kind))
            m.candidate={{},{}}
            for i=1,6 do
                m.candidate[1][i]=peak.limit(kind,i,"S",plus,10,"普通")
                m.candidate[2][i]=peak.limit(kind,i,"L",plus,10,"普通")
            end
            items[#items+1]=m
            if #items%24==0 then pulse() end
        end
    end
    table.sort(items,function(a,b) return a.catalogId<b.catalogId end)
    founders=items
    return items
end

local function donors(kind,need,body,pulse)
    local ranked={}
    for n,m in ipairs(catalog(pulse)) do
        if n%64==0 then pulse() end
        if m.kind~=kind then
            local score=0
            for i=1,6 do
                local left=math.max(0,need[i]-body.low[i])
                score=score+left*math.min(m.low[i],left)
            end
            local f=m.family
            ranked[f]=ranked[f] or {}
            local group=ranked[f]
            local row={m=m,score=score}
            group[#group+1]=row
            if not ranked[0] or score>ranked[0].score then ranked[0]=row end
        end
    end
    for i=1,8 do table.sort(ranked[i],function(a,b)
        return a.score>b.score or a.score==b.score and a.m.catalogId<b.m.catalogId
    end) end
    return ranked
end

-- At a retained final cross the four grandparents are (self, f, g, h).
-- Both pedigree maxima must hold simultaneously. A branch that needs an
-- unrelated direct recipe stays with the regular recipe solver.
local function branches(kind,focus,secondary,primary,second)
    local own=peak.family(nil,kind)
    local function score(stat,f,g,h)
        local function points(v) return peak.included(stat,v) and 1 or 0 end
        return 3*points(own)+points(f)+3*points(g)+points(h)+2
    end
    local list={}
    for f=1,8 do for g=1,8 do for h=1,8 do
        if f~=g and f~=h and g~=h and own~=f and own~=g and own~=h
            and score(focus,f,g,h)==primary and (not secondary or score(secondary,f,g,h)==second) then
            local r={f=f,g=g,h=h}
            for i=1,6 do r[i]=score(i,f,g,h) end
            list[#list+1]=r
        end
    end end end
    return list
end

local function flatten(steps,m)
    if not m.left then return m.kind end
    local left=flatten(steps,m.left)
    local right=flatten(steps,m.right)
    steps[#steps+1]={kind=m.kind,size=m.size,nature=m.nature,left=left,right=right,
        leftSize=type(left)=="string" and "L" or nil,rightSize=type(right)=="string" and "L" or nil}
    return #steps
end

-- Evaluate a family of alternative training profiles on the same branch.
-- Share calculations only inside this search. Repeated founder appearances
-- are separate physical individuals when the route is expanded.
local profiles=require("build_seed_profiles")
local function preparations(filler,pulse,stat,nature,shared,pool)
    local boosted,ready=shared or {},{}
    local function boost(m,n,last)
        if n==0 then return m end
        local batch=boosted[m]
        if not batch then batch={};boosted[m]=batch end
        local key=n*1000+(last and last.catalogId or 0)
        if not batch[key] then
            local extra=boost(last or filler,n-1)
            batch[key]=profiles(boost(m,n-1),extra,nil,nature or "積極的")[1]
        end
        return batch[key]
    end
    return function(m,mate,n)
        local first,second
        if stat then
            local function pick(other)
                local best,choice
                for f,row in ipairs(pool) do
                    if f~=m.family and f~=mate.family and row.m~=other then
                        local score=row.score+(peak.included(stat,f) and 10000 or 0)
                        if not best or score>best then best,choice=score,row.m end
                    end
                end
                return choice
            end
            first=pick();second=pick(first)
        end
        local a,b=boost(m,n,first),boost(mate,n,second)
        local byMate=ready[a]
        if not byMate then byMate={};ready[a]=byMate end
        if byMate[b] then return byMate[b] end
        pulse()
        local list=profiles(a,b)
        byMate[b]=list
        return list
    end
end

-- Order profile pairs cheaply using an upper estimate that permits a
-- different adverse birth roll per stat. It cannot approve any route.
local function closest(goal,r,left,right,pulse,onlyZero,hopeful)
    local need,divisor={},{}
    for i=1,6 do
        local cap=peak.limit(goal.kind,i,goal.size,goal.cap,r[i],goal.nature)
        need[i]=cap-forecast(0,cap,i,goal.rank,1)
        divisor[i]=hopeful and 2*(peak.limit(goal.kind,i,goal.native,goal.cap,r[i],"普通")-100)
            or 2*peak.limit(goal.kind,i,goal.native,goal.cap,r[i],peak.targetNature(i))
    end
    local price,bestA,bestB=onlyZero and 1 or math.huge
    for j,a in ipairs(left) do
        if j%8==1 then pulse() end
        for _,b in ipairs(right) do
            local total=0
            for i=1,6 do
                local bonus=goal.cap*(a.caps[i]+b.caps[i])//divisor[i]
                local gap=need[i]-math.max(10,(a.low[i]+b.low[i])//4)-bonus
                if gap>0 then total=total+(gap+2)//3 end
                if total>=price then break end
            end
            if total<price then
                if total==0 then return a,b end
                price,bestA,bestB=total,a,b
            end
        end
    end
    return bestA,bestB
end

-- Order potential final donors by the residual across all six stats at
-- full parental caps. Try both sizes independently for each parent.
local function shortlist(body,options,goal,pool,pulse,width)
    local list={}
    for _,r in ipairs(options) do
        local rows={}
        local need,divisor={},{}
        for i=1,6 do
            local cap=peak.limit(goal.kind,i,goal.size,goal.cap,r[i],goal.nature)
            need[i]=cap-forecast(0,cap,i,goal.rank,1)
            divisor[i]=2*peak.limit(goal.kind,i,goal.native,goal.cap,r[i],peak.targetNature(i))
        end
        pulse()
        for idx,row in ipairs(pool[r.g]) do
            local best=math.huge
            for _,a in ipairs(body.candidate) do for _,d in ipairs(row.m.candidate) do
                local gap=0
                for i=1,6 do
                    local sum=a[i]+d[i]
                    local delta=need[i]-sum//4-goal.cap*sum//divisor[i]
                    gap=gap+math.max(delta,-60)+math.max(0,delta)*30
                end
                best=math.min(best,gap)
            end end
            rows[#rows+1]={m=row.m,cost=best,order=idx,r=r}
        end
        table.sort(rows,function(a,b)
            return a.cost<b.cost or a.cost==b.cost and a.order<b.order
        end)
        for j=1,math.min(#rows,width) do list[#list+1]=rows[j] end
    end
    for j,row in ipairs(list) do row.index=j end
    table.sort(list,function(a,b)
        return a.cost<b.cost or a.cost==b.cost and a.index<b.index
    end)
    return list
end

local function retained(kind,size,focus,secondary,pulse)
    local rank=limits.rank(kind)
    local b={species=kind,focus=focus,secondary=secondary}
    local primary=limits.score(b)
    local second=secondary and require("build_dual").target(b)
    if not primary or secondary and not second then return end
    local options=branches(kind,focus,secondary,primary,second)
    if #options==0 then return end
    local body
    for _,v in ipairs(catalog(pulse)) do if v.kind==kind then body=v;break end end
    if not body then return end
    local cap=ranks.cap(rank)
    local goal={kind=kind,size=size,nature=peak.targetNature(focus),
        native=birth.size(kind),cap=cap,rank=rank}
    local need={}
    for i=1,6 do
        local v=peak.limit(kind,i,size,cap,options[1][i],goal.nature)
        need[i]=4*(v-forecast(0,v,i,rank,1))
    end
    local pool=donors(kind,need,body,pulse)
    local hpm,leaders=nil,{}
    for _,v in ipairs(catalog(pulse)) do
        local score=v.candidate[2][1]+v.candidate[2][2]//2
        if not leaders[v.family] or score>leaders[v.family].score then leaders[v.family]={m=v,score=score} end
        if not hpm or v.candidate[2][1]>hpm.candidate[2][1] then hpm=v end
    end
    local build=preparations(pool[0].m,pulse)

    local floor,best,fallback
    local function candidate(a,d)
        if not a or not d then return end
        local out,lo,hi=replay.cross(a,d,goal,true)
        if not out or out.plus~=cap then return end
        if hi>0 then
            -- Preserve an attainable fallback without letting a nonzero
            -- estimate displace any route that can finish naturally.
            if not floor then floor=require("build_seed_floor").model(kind,size,focus,secondary,pulse) end
            if lo<floor then return end
            if floor==0 and lo>0 and (best or fallback and
                (hi>fallback.high or hi==fallback.high and lo>fallback.low)) then return end
            if best and (hi>best.high or hi==best.high and lo>best.low) then return end
        end
        local row={rank=rank,cap=cap,primary=primary,secondary=second,steps={}}
        flatten(row.steps,{kind=kind,size=size,nature=goal.nature,left=a,right=d})
        if best and hi==best.high and lo==best.low and #row.steps>=#best.steps then return end
        row.low,row.high=lo,hi
        if lo>0 and floor==0 then
            if not fallback or hi<fallback.high or hi==fallback.high and
                (lo<fallback.low or lo==fallback.low and #row.steps<#fallback.steps) then fallback=row end
            return
        end
        if lo==0 and hi>0 then row.conditional=true end
        best=row
        return hi==0
    end
    -- Spend the budget breadth first, then build up the donors further.
    -- A guaranteed zero is final. No partial estimate is ever returned.
    local function attempt(r,f,g,h,n,left,right)
        local a=(left or build)(body,pool[r.f][f].m,math.max(n,(cap-21)//20))
        local d=(right or build)(g,pool[r.h][h].m,n)
        -- Several donor rankings can choose the very same prepared
        -- parents. Re-evaluate them only when the pedigree differs.
        r.seen=r.seen or setmetatable({},{__mode="k"})
        local seen=r.seen[a]
        if not seen then seen=setmetatable({},{__mode="k"});r.seen[a]=seen end
        if seen[d] then return end
        seen[d]=true
        candidate(closest(goal,r,a,d,pulse,floor==0 and best~=nil))
        return best and best.high==0
    end

    for n=0,3 do
        for _,r in ipairs(options) do
            if attempt(r,1,pool[r.g][1].m,1,n) then return best end
        end
    end
    local list=shortlist(body,options,goal,pool,pulse,8)
    -- For hard targets vary both bloodlines in the penultimate generation.
    -- Rotate parent ranks independently. The descendant with the highest
    -- deficit can need a donor different from the best all-rounder.
    local strong
    local used,healthy,balanced={},{},{}
    local first,secondChoice={1,2,1,2,3,3,4,5},{1,1,2,2,3,2,1,2}
    local function round(left,right,passes,depth)
        local limit=math.min(#list,left==build and 24 or 20)
        for j=1,passes do
            local f,h=first[j],secondChoice[j]
            for idx=1,limit do
                local row=list[idx]
                if attempt(row.r,f,row.m,h,depth or 3,left,right) then return true end
            end
        end
    end
    if round(build,build,8) then return best end
    for _,stat in ipairs({1,focus,secondary or 6,3}) do
        if not used[stat] then
            used[stat]=true
            local hp=preparations(hpm,pulse,stat,"頑張り屋",healthy,leaders)
            local both=preparations(pool[0].m,pulse,stat,"積極的",balanced,leaders)
            strong=strong or hp
            if round(hp,hp,4) or round(both,both,4) or round(hp,both,1)
                or floor==0 and round(strong,both,1,4) then return best end
        end
    end
    if floor==0 then
        local refine=require("build_seed_fit")
        local function search(rows,wide)
            if not refine(body,rows,goal,pool,hpm,leaders,pulse,closest,candidate,false,wide) then
                refine(body,rows,goal,pool,hpm,leaders,pulse,closest,candidate,true,wide)
            end
        end
        search(list,false)
        if not best then
            search(shortlist(body,options,goal,pool,pulse,64),true)
        end
        if not best and fallback then
            local key=table.concat({kind,size,focus,secondary or 0},"/")
            local tune=require("build_seed_tune")
            local seed=fallback
            for _,adverse in ipairs({false,true}) do
                local tuned=tune(seed,goal,pool,pulse,adverse)
                if tuned then
                    local lo,hi=replay.range(key,tuned,nil,nil,pulse)
                    if lo and (lo==0 or hi<fallback.high or hi==fallback.high and lo<fallback.low) then
                        tuned.low,tuned.high=lo,hi
                        if lo==0 then return tuned end
                        fallback=tuned
                    end
                end
            end
        end
    end
    return best or fallback
end
M.closest=closest
function M.solve(kind,size,focus,secondary,pulse)
    if not limits.rank(kind) or not peak.targetNature(focus) or size~="S" and size~="L"
        or secondary and (focus==secondary or not peak.targetNature(secondary)) then return end
    pulse=pulse or function() end
    local best=retained(kind,size,focus,secondary,pulse)
    if best then
        local id=table.concat({kind,size,focus,secondary or 0},"/")
        local lo,hi=replay.range(id,best,nil,nil,pulse)
        if lo~=best.low or hi~=best.high then best=nil
        elseif hi==0 then return best end
    end
    local floor=require("build_seed_floor").model(kind,size,focus,secondary,pulse)
    local other=require("build_seed_recipe").solve(kind,size,focus,secondary,pulse)
    -- A route with a possible natural finish always beats an unproved
    -- positive estimate. Compare adverse outcomes within each class.
    local function consider(row)
        if not row then return end
        if best and (row.low==0)~=(best.low==0) then
            if row.low==0 then best=row end
            return
        end
        if not best or row.high<best.high or row.high==best.high
            and (row.low<best.low or row.low==best.low and #row.steps<#best.steps) then best=row end
    end
    consider(other)
    if best and best.high>0 then
        local key=table.concat({kind,size,focus,secondary or 0},"/")
        local wasJoint=best.joint
        best.joint=true
        local lo,hi=replay.range(key,best,nil,nil,pulse)
        if not lo or not hi or lo<best.low or hi>best.high or lo>hi then return end
        if lo==best.low and hi==best.high and not wasJoint then best.joint=nil end
        best.low,best.high=lo,hi
        best.conditional=lo==0 and hi>0 or nil
        best.provisional=lo>0 and floor==0 or nil
    end
    return best
end
return M
