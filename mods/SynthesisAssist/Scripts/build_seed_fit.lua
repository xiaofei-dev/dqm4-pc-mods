-- Solve the last two generations backwards when a forward donor ranking
-- left a small shortfall. Hypothetical capped adults only select families.
-- The caller must expand and replay the actual, distinct founders.
local birth=require("build_birth")
local peak=require("build_peak")
local limits=require("build_limits")
local ranks=require("synthesis_priorities")
local replay=require("build_seed_replay")
local profiles=require("build_seed_profiles")
local forecast=require("build_growth").forecast

local function divisor(goal,i,score,hopeful)
    if hopeful then
        return 2*(peak.limit(goal.kind,i,goal.native,goal.cap,score,"普通")-100)
    end
    return 2*peak.limit(goal.kind,i,goal.native,goal.cap,score,peak.targetNature(i))
end

-- Screen each legal four-family combination before training its donors.
-- Without a chosen quartet, allow all six grandparent points in every stat.
local function potential(m,mate,u,v)
    local plus=ranks.cap(limits.rank(m.kind))
    local out,score={},{}
    for i=1,6 do
        local function pt(f) return peak.included(i,f) and 1 or 0 end
        local parents=pt(m.family)+pt(mate)
        score[i]=2*parents+(u and parents+pt(u)+pt(v)+2 or 6)
    end
    for _,size in ipairs({"L","S"}) do
        for _,nature in ipairs(birth.natures) do
            local x={caps={},size=size,nature=nature}
            for i=1,6 do x.caps[i]=peak.limit(m.kind,i,size,plus,score[i],nature) end
            x.low=x.caps
            out[#out+1]=x
        end
    end
    return out
end

local function trials(body,list,goal,pulse,closest,hopeful,expand)
    local function families(m,f)
        local t={}
        for u=1,8 do for v=u+1,8 do
            if u~=m.family and v~=m.family and u~=f and v~=f then
                pulse()
                t[#t+1]={profiles=potential(m,f,u,v),u=u,v=v}
            end
        end end
        return t
    end
    local rows,own={},{}
    for j=1,math.min(#list,expand and 64 or 24) do
        local row=list[j]
        local m,r=row.m,row.r
        local function find(a,d) return closest(goal,r,a,d,pulse,true,hopeful) end
        local aa=potential(body,r.f)
        if find(aa,potential(m,r.h)) then
            for _,d in ipairs(families(m,r.h)) do
                if find(aa,d.profiles) then
                    own[r.f]=own[r.f] or families(body,r.f)
                    for _,l in ipairs(own[r.f]) do
                        local x,y=find(l.profiles,d.profiles)
                        if x then
                            rows[#rows+1]={x=x,y=y,m=m,r=r,left=l,right=d}
                            if #rows>=(expand and 96 or 18) then return rows end
                        end
                    end
                end
            end
        end
    end
    return rows
end

-- Spend only the surplus available in this stat. Different generations
-- may use different books, but each adult gets one whole personality.
local function train(filler,leaders,deep,pulse,hopeful)
    local memo={}
    local function trained(m,v)
        local index=m.catalogId*10+v
        if memo[index] then return memo[index] end
        local a,b,extra=m,leaders[v].m,filler
        for n=1,3 do
            a=profiles(a,extra,nil,"頑張り屋")[1]
            b=profiles(b,extra,nil,"頑張り屋")[1]
            if deep and n<3 then extra=profiles(extra,extra,nil,"頑張り屋")[1] end
        end
        memo[index]=profiles(a,b)
        return memo[index]
    end
    local results={}
    return function(a,b,group,size,nature,allow)
        pulse()
        local key=table.concat({a.catalogId,b.catalogId,group.u,group.v,size,nature,table.concat(allow,",")},"/")
        if results[key] then return results[key] end
        local l,d=trained(a,group.u),trained(b,group.v)
        local rank=limits.rank(a.kind)
        local _,_,plus=ranks.enhancement(l[1],d[1],rank)
        local goal={kind=a.kind,native=birth.size(a.kind),cap=plus}
        local gp={a.kind,leaders[group.u].m.kind,b.kind,leaders[group.v].m.kind}
        local need,div={},{}
        for i=1,6 do
            local score=peak.score(i,{a.kind,b.kind},gp)
            local cap=peak.limit(a.kind,i,size,plus,score,nature)
            need[i]=cap-forecast(0,cap,i,rank,1)-allow[i]
            div[i]=divisor(goal,i,score,hopeful)
        end
        local best,left,right=math.huge
        for _,x in ipairs(l) do
            local u=hopeful and x.high or x.low
            for _,y in ipairs(d) do
                local v=hopeful and y.high or y.low
                local price=0
                for i=1,6 do
                    local bonus=plus*(x.caps[i]+y.caps[i])//div[i]
                    price=price+math.max(0,need[i]-math.max(10,(u[i]+v[i])//4)-bonus)
                    if price>=best then break end
                end
                if price<best then left,right,best=x,y,price end
                if best==0 then break end
            end
            if best==0 then break end
        end
        local step={kind=a.kind,size=size,nature=nature}
        local m=replay.cross(left,right,step,false)
        if m then
            m.left,m.right,m.size,m.nature=left,right,size,nature
            results[key]=m
        end
        return m
    end
end

return function(body,list,goal,pool,filler,leaders,pulse,closest,candidate,hopeful,expand)
    local breadth=expand and 4 or 2
    local options=trials(body,list,goal,pulse,closest,hopeful,expand)
    for depth=1,2 do
        local fit=train(filler,leaders,depth==2,pulse,hopeful)
        for _,t in ipairs(options) do
            local margin={}
            for j=1,6 do
                local v=peak.limit(goal.kind,j,goal.size,goal.cap,t.r[j],goal.nature)
                local capacity=t.x.caps[j]+t.y.caps[j]
                local bonus=goal.cap*capacity//divisor(goal,j,t.r[j],hopeful)
                local demand=v-forecast(0,v,j,goal.rank,1)-bonus
                margin[j]=capacity-(demand>10 and 4*demand or 0)
            end
            -- Swapping the two personality offsets preserves their sum,
            -- but can make a low-grade parent's own training achievable.
            local nx,ny=t.x.nature,t.y.nature
            for swap=1,(nx==ny and 1 or 2) do
                for f=1,breadth do
                    local a=fit(body,pool[t.r.f][f].m,t.left,t.x.size,nx,margin)
                    local right,pass={},a~=nil
                    if a then
                        local values=hopeful and a.high or a.low
                        for j=1,6 do
                            right[j]=margin[j]+values[j]-a.caps[j]
                            if right[j]<0 then pass=false;break end
                        end
                    end
                    if pass then
                        for h=1,breadth do
                            local d=fit(t.m,pool[t.r.h][h].m,t.right,t.y.size,ny,right)
                            if candidate(a,d) then return true end
                        end
                    end
                end
                nx,ny=ny,nx
            end
        end
    end
end
