-- Refine the otherwise unresolved retained route from the final birth
-- backwards. Keep the four grandparents fixed. One generation further
-- back the donor families can change independently without altering either
-- requested lineage. All tentative scores are checked by joint replay.
local birth=require("build_birth")
local peak=require("build_peak")
local profiles=require("build_seed_profiles")
local replay=require("build_seed_replay")
local forecast=require("build_growth").forecast

-- A diverse pool covers individual deficits as well as balanced founders.
-- Rank alone is a poor proxy for any of the six attributes.
local function choices(pool,pulse)
    local out={}
    for _,group in ipairs(pool) do
        local list,seen={},{}
        for j,entry in ipairs(group) do list[j]=entry.m end
        for stat=1,6 do
            pulse()
            table.sort(list,function(a,b)
                local x,y=a.candidate[2][stat],b.candidate[2][stat]
                return x>y or x==y and a.kind<b.kind
            end)
            for j=1,math.min(4,#list) do seen[list[j].kind]=true end
        end
        table.sort(list,function(a,b) return a.kind<b.kind end)
        for _,m in ipairs(list) do if seen[m.kind] then out[#out+1]=m end end
    end
    return out
end

-- Compare the six residuals with one birth personality. The optimistic
-- divisor is only a cheap rejection test. Use raw units to break ties
-- between plans within a single seed of the same threshold.
local function evaluator(goal,r,pulse,adverse)
    local need,divisors,smallest={},{},{}
    for i=1,6 do
        local cap=peak.limit(goal.kind,i,goal.size,goal.cap,r[i],goal.nature)
        need[i]=cap-forecast(0,cap,i,goal.rank,1)
    end
    if adverse then
        -- Use the least favorable divisor per stat only to rank plans.
        -- It may mix mutually exclusive births, so replay before choosing.
        local div={}
        for i=1,6 do
            div[i]=2*peak.limit(goal.kind,i,goal.native,goal.cap,r[i],peak.targetNature(i))
            if div[i]<=0 then return end
        end
        return function(left,right,best)
            local x,y
            for j,a in ipairs(left) do
                if j%8==1 then pulse() end
                for _,b in ipairs(right) do
                    local price=0
                    for i=1,6 do
                        local bonus=goal.cap*(a.caps[i]+b.caps[i])//div[i]
                        local raw=math.max(10,(a.low[i]+b.low[i])//4)
                        price=price+math.max(0,need[i]-raw-bonus)
                        if price>=best then break end
                    end
                    if price<best then best,x,y=price,a,b end
                    if price==0 then return best,x,y end
                end
            end
            return best,x,y
        end
    end
    for j,nature in ipairs(birth.natures) do
        local d={}
        for i=1,6 do
            d[i]=2*peak.limit(goal.kind,i,goal.native,goal.cap,r[i],nature)
            smallest[i]=math.min(smallest[i] or d[i],d[i])
            if smallest[i]<=0 then return end
        end
        divisors[j]=d
    end
    local amount,gap={},{}
    return function(left,right,best)
        local x,y
        for j,a in ipairs(left) do
            if j%8==1 then pulse() end
            for _,b in ipairs(right) do
                local rough=0
                for i=1,6 do
                    amount[i]=goal.cap*(a.caps[i]+b.caps[i])
                    gap[i]=need[i]-math.max(10,(a.high[i]+b.high[i])//4)
                    rough=rough+math.max(0,gap[i]-amount[i]//smallest[i])
                    if rough>=best then break end
                end
                if rough<best then
                    for _,d in ipairs(divisors) do
                        local price=0
                        for i=1,6 do
                            price=price+math.max(0,gap[i]-amount[i]//d[i])
                            if price>=best then break end
                        end
                        if price<best then best,x,y=price,a,b end
                        if best==0 then return best,x,y end
                    end
                end
            end
        end
        return best,x,y
    end
end

return function(row,goal,pool,pulse,adverse)
    local steps={}
    for i,src in ipairs(row.steps) do
        local copy={}
        for k,v in pairs(src) do copy[k]=v end
        steps[i]=copy
    end
    local last=steps[#steps]
    local left,right=last.left,last.right
    local actual,parent={},{}
    local function source(i)
        if type(i)=="number" then return actual[i] end
        return replay.founder(i,"L")
    end
    local function update(i)
        while i do
            pulse()
            local step=steps[i]
            local a,b=source(step.left),source(step.right)
            if not a or not b or step.kind~=a.kind then return false end
            local direct=i==left or i==right
            local list=profiles(a,b,step.kind,not direct and step.nature or nil)
            if not list[1] then return false end
            actual[i]=direct and list or list[1]
            i=parent[i]
        end
        return true
    end
    for i=1,#steps-1 do
        local m=steps[i]
        if not update(i) then return end
        if type(m.left)=="number" then parent[m.left]=i end
        if type(m.right)=="number" then parent[m.right]=i end
    end
    if not actual[left] or not actual[right] then return end
    local child=replay.cross(actual[left][1],actual[right][1],last,false)
    local price=child and evaluator(goal,child.scores,pulse,adverse)
    if not price then return end
    local best,x,y=price(actual[left],actual[right],math.huge)
    local function evaluate(i)
        if not update(i) then return end
        local score,l,r=price(actual[left],actual[right],best)
        if score<best then best,x,y=score,l,r;return true end
    end
    local relatives={}
    for _,i in ipairs({left,right}) do
        for _,j in ipairs({steps[i].left,steps[i].right}) do
            local m=steps[j]
            if not m or not steps[m.left] or not steps[m.right] then return end
            relatives[j],relatives[m.left],relatives[m.right]=true,true,true
        end
    end
    local function substitute(i,k)
        steps[i].kind=k
        if steps[steps[i].left] then return substitute(steps[i].left,k) end
        steps[i].left=k
        return i
    end
    -- Try stronger donors in the same scoring families on a second
    -- pass. The target carrier and both final bloodlines stay fixed.
    if adverse then
        for _,t in ipairs({right,steps[left].right,steps[right].right}) do
            if best==0 then break end
            local keep=steps[t].kind
            for _,v in ipairs(pool[peak.family(nil,keep)]) do
                if evaluate(substitute(t,v.m.kind)) then keep=v.m.kind end
                if best==0 then break end
            end
            if not update(substitute(t,keep)) then return end
        end
    end
    for i=#steps-1,1,-1 do
        if best==0 then break end
        if relatives[i] then
            local m=steps[i]
            local keep=m.nature
            for _,v in ipairs(birth.natures) do
                m.nature=v
                if evaluate(i) then keep=v end
                if best==0 then break end
            end
            m.nature=keep
            if not update(i) then return end
        end
    end
    local donors=choices(pool,pulse)
    for _,i in ipairs({left,right}) do
        for _,j in ipairs({steps[i].left,steps[i].right}) do
            if best==0 then break end
            local t=steps[j].right
            local keep=steps[t].kind
            for _,m in ipairs(donors) do
                if evaluate(substitute(t,m.kind)) then keep=m.kind end
                if best==0 then break end
            end
            if not update(substitute(t,keep)) then return end
        end
    end
    steps[left].size,steps[left].nature=x.size,x.nature
    steps[right].size,steps[right].nature=y.size,y.nature
    return {rank=row.rank,cap=row.cap,primary=row.primary,secondary=row.secondary,steps=steps,joint=true}
end
