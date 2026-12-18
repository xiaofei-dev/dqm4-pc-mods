-- A retained goal can require an unrelated intermediate recipe on the
-- mate's side. Isolate the final four families from the ancestors needed
-- to train those parents. Rank potential donors by useful stat capacity.
local peak=require("build_peak")
local ranks=require("synthesis_priorities")
local limits=require("build_limits")
local forecast=require("build_growth").forecast
local function family(k) return peak.family(nil,k) end

return function(g,lists,goal,target,pulse,node,price)
    if not target.routes or not target.retainedFounder then return end
    local stat,largest=1,0
    for i=1,6 do
        local c=peak.limit(goal.kind,i,goal.size,goal.cap,10,goal.nature)
        local gap=c-forecast(0,c,i,goal.rank,1)
        if gap>largest then stat,largest=i,gap end
    end
    local nature=peak.targetNature(stat)
    local leaders={}
    local scores={}
    for f=0,8 do
        local list={}
        leaders[f]=list
        for _,k in ipairs(lists[f]) do
            scores[k]=scores[k] or peak.limit(k,stat,"L",ranks.cap(limits.rank(k)),10,nature)
            if not list[1] or scores[k]>scores[list[1]] then
                list[2],list[1]=list[1],k
            elseif not list[2] or scores[k]>scores[list[2]] then
                list[2]=k
            end
        end
    end
    local own=family(goal.kind)
    local count=0
    local function try(mate,side,other,first,second)
        for _,donor in ipairs(leaders[first]) do
            local retained=node(goal.kind,goal.kind,donor)
            retained.nature=nature
            local a=node(goal.kind,retained,leaders[other][1])
            local b=node(mate,mate,side)
            local cfg={conditional=true}
            local extra=leaders[second][1]
            for i,k in ipairs({leaders[0][1],extra,extra,donor,donor,donor}) do
                cfg[i]={donor=k,nature=nature}
            end
            local score=price(a,b,2,cfg)
            if score==0 then return true end
            if score then
                -- Strengthen the material feeding the weaker carrier.
                cfg[2].depth,cfg[2].preparation=3,4
                price(a,b,2,cfg)
                return true
            end
            count=count+1
            if count>=96 then return true end
        end
    end
    local function search(side,f,u,v)
        for h=1,8 do
            if h~=f and h~=u and h~=v then
                for other=1,8 do
                    local routes=target.routes[(1<<own)|(1<<other)]
                    local options=routes and routes[(1<<h)|(1<<f)]
                    if options and options&(1<<h)~=0 then
                        for first=1,8 do
                            if first~=own and first~=other and first~=u and first~=v and first~=h
                                and peak.included(stat,first) then
                                local second=(u==own or u==other) and v or u
                                if try(lists[h][1],side,other,first,second) then return true end
                            end
                        end
                    end
                end
            end
        end
    end
    for i,k in ipairs(lists[0]) do
        if i%24==0 then pulse() end
        local f=family(k)
        for _,r in ipairs(g.special[k] or {}) do
            local u,v=family(r[1]),family(r[2])
            if u and v and u~=v and f~=u and f~=v and peak.included(stat,u) and peak.included(stat,v) then
                local side=node(k,r[1],r[2])
                side.nature=nature
                if search(side,f,u,v) then return end
            end
        end
    end
end
