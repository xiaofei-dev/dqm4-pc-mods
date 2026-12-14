-- Compare this batch's verified offers with one following generation on the
-- assigned trees. A predicted birth never becomes a native offer in this scan.
local grammar=require("species_route_graph")
local M={}

local function size(t)
    local count=0
    for _ in pairs(t) do count=count+1 end
    return count
end

function M.frontier(c,goals,owned,info,predict,breed)
    local complete,stages,work={},{},{}
    local byParent,births,used={},{},{}
    local nodes=0
    local uncertain=false
    for index,row in ipairs(info.rows) do
        local birth={row=row,model=predict(c,{id=row.species,offer={a=row.a,b=row.b,child=row}})}
        births[index]=birth
        byParent[row.a],byParent[row.b]=birth,birth
        if not birth.model then uncertain=true end
        if row.wantedFinal then stages[row.species]=1 end
    end
    local function record(id,generation)
        if not stages[id] or generation<stages[id] then stages[id]=generation end
    end
    -- The current batch has exact native offers. Only those children and
    -- reserved, surviving adults can contribute a distinct next-batch pair.
    -- Later descendants carry a date bound, never an executable token.
    local function walk(n)
        nodes=nodes+1
        if nodes%128==0 then c.pulse() end
        if nodes>1600 then uncertain=true;return end
        if n.stalled or n.missing then return end
        if n.offer then
            local o=n.offer
            local birth=byParent[o.a]
            if birth and birth==byParent[o.b] and birth.row.species==o.child.species then
                if c.g.carriers[n.id] and grammar.carrier(c.live[o.a].kind,c.live[o.b].kind)~=n.id then return end
                record(o.child.species,1)
                return birth,birth.model,1
            end
        elseif n.future then
            local index=tonumber(n.uid:match("^%zbirth(%d+)$"))
            local birth=index and births[index]
            if birth and birth.row.species==n.id then return birth,birth.model,1 end
        elseif n.uid then
            if not byParent[n.uid] and info.held[n.uid] and c.eligible[n.uid] then
                if c.g.carriers[n.id] then
                    for _,m in ipairs(owned[n.id] or {}) do if m.id==n.uid then return n.uid,m,0 end end
                else
                    return n.uid,c.live[n.uid],0
                end
            end
        elseif n.first then
            local a,x,left=walk(n.first)
            local b,y,right=walk(n.second)
            if not left or not right then return end
            local generation=math.max(left,right)+1
            if generation>2 then
                record(n.id,generation)
                return nil,nil,generation
            end
            -- Two present adults require a native offer in this batch.
            -- A virtual carrier beyond the live preview has no proven kind.
            if generation==2 and a and b and a~=b and not used[a] and not used[b] and x and y
                and not c.g.carriers[n.id] then
                local child=breed(c,n.id,x,y)
                if child and not child.gateLevel then
                    used[a],used[b]=true,true
                    record(n.id,2)
                    return nil,nil,2
                end
            end
        end
    end
    for _,goal in ipairs(goals) do
        local desc=info.goals[goal.id]
        if desc and not desc.manual and desc.missing==0 then
            complete[goal.id]=true
            work[goal.id]=desc.remaining
            walk(info.trees[goal.id])
        end
    end
    return {complete=complete,count=size(complete),stages=stages,goals=#goals,work=work,uncertain=uncertain}
end

local function improves(new,old)
    if new.count~=old.count then return new.count>old.count end
    if new.uncertain or old.uncertain or new.count~=new.goals then return false end
    -- A faster intermediate is insufficient. Compare every target's actual
    -- position on its tree, including registrations shared by another tree.
    local earlier=false
    for id in pairs(old.complete) do
        local before,after=old.stages[id],new.stages[id]
        if not before or not after or after>2 or after>before or new.work[id]>old.work[id] then return false end
        if after<before then earlier=true end
    end
    return earlier
end

-- List concrete individuals already committed to a reachable tree that
-- another goal reports as missing. This includes parents held for later
-- generations and pairs beyond the first few executable rows.
local function shortages(info,owned)
    local demand,choices={},{}
    for _,d in pairs(info.goals) do
        if d.manual and d.missing>0 then
            for kind,n in pairs(d.needs or {}) do demand[kind]=(demand[kind] or 0)+n end
        end
    end
    for kind,n in pairs(demand) do
        local stock=owned[kind] or {}
        if #stock<=2 then
            for _,m in ipairs(stock) do
                for i,g in ipairs(info.order) do
                    if g.plan.used[m.id] and g.plan.node==info.trees[g.id] and not info.goals[g.id].manual then
                        choices[#choices+1]={uid=m.id,owner=i,supply=#stock,demand=n}
                        break
                    end
                end
            end
        end
    end
    table.sort(choices,function(a,b)
        if a.supply~=b.supply then return a.supply<b.supply end
        if a.demand~=b.demand then return a.demand>b.demand end
        return a.uid<b.uid
    end)
    return choices
end

function M.choose(c,goals,owned,best,schedule,bind,predict,breed,reallocate)
    local first,claims={},{}
    for _,goal in ipairs(goals) do
        for uid in pairs(goal.plan.used) do
            local m=c.live[uid]
            if m and #(owned[m.kind] or {})<=2 then
                if first[uid] then claims[uid]=true else first[uid]=goal.id end
            end
        end
    end
    local initial=best
    local choices=reallocate and shortages(best,owned) or {}
    if not next(claims) and #choices==0 then return best end
    local oldLimit,oldCut,oldDiagnostic=c.visitLimit,c.cut,c.mayDiagnose
    local oldOwned,oldDraws,oldNewborns,oldHasBirth=c.owned,c.draws,c.newborns,c.hasBirth
    local stop=c.visits+3600
    c.visitLimit=stop
    local rank=M.frontier(c,goals,owned,best,predict,breed)
    local function compare(order)
        local candidate=schedule(order)
        local score=M.frontier(c,goals,owned,candidate,predict,breed)
        local preference=c.preference and c.preference(candidate,best) or 0
        if preference>0 or (preference==0 and improves(score,rank)) then best,rank=candidate,score end
    end
    local function try(ids,skip)
        local left=stop-c.visits
        if left<=0 then return end
        c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
        local plans=bind(c,ids,skip,math.min(700,left),true)
        if not plans then return end
        local order,included={},{}
        for i,id in ipairs(ids) do
            included[id]=true
            order[#order+1]={id=id,plan=plans[i],fixed=true}
        end
        for _,g in ipairs(goals) do if not included[g.id] then order[#order+1]=g end end
        compare(order)
    end
    -- A disjoint three-target forest can survive when insisting on all four
    -- consumes the only individual that can complete its next generation.
    local full=(1<<#goals)-1
    for count=next(claims) and #goals-1 or 0,rank.count+1,-1 do
        for mask=1,full-1 do
            if rank.count>=count or c.visits>=stop then break end
            local subset={}
            for i,g in ipairs(goals) do
                if mask&(1<<(i-1))~=0 then subset[#subset+1]=g.id end
            end
            if #subset==count then try(subset,{}) end
        end
    end
    -- Rebind the spender with the disputed individual withheld. The rest
    -- can claim it now or hold it for a future birth on their concrete tree.
    local tested=0
    local rows=best.rows
    for _,row in ipairs(rows) do
        for _,uid in ipairs({row.a,row.b}) do
            if claims[uid] then
                try({row.wantedTarget},{[uid]=true})
                tested=tested+1
            end
            if tested>=3 or c.visits>=stop then break end
        end
        if tested>=3 or c.visits>=stop then break end
    end
    -- A standalone rebind can discard an intermediate that registers a
    -- second goal. Keep the established tree and reopen its native leaves
    -- when another goal explicitly lacks one of their parent species.
    if reallocate and rank.count<#goals then
        local incumbent=best
        if incumbent~=initial then choices=shortages(incumbent,owned) end
        for i=1,math.min(6,#choices) do
            local q=choices[i]
            local g=incumbent.order[q.owner]
            local busy={[q.uid]=true}
            for other in pairs(incumbent.activeParents) do
                if not g.plan.used[other] then busy[other]=true end
            end
            c.owned,c.draws,c.newborns,c.hasBirth=owned,{},{},false
            c.visitLimit=c.visits+450
            local plan=reallocate(c,g.plan.node,busy)
            if plan and plan.missing==0 then
                local order={table.unpack(incumbent.order)}
                order[q.owner]={id=g.id,plan=plan,fixed=true}
                compare(order)
                if rank.count==#goals then break end
            end
        end
    end
    c.visitLimit,c.cut,c.mayDiagnose=oldLimit,oldCut,oldDiagnostic
    c.owned,c.draws,c.newborns,c.hasBirth=oldOwned,oldDraws,oldNewborns,oldHasBirth
    return best
end
return M
