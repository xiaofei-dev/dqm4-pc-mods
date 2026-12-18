-- Real planner and archive, synthetic snapshots. Native writes are simulated.
local Growth=require("build_growth")
local Inherit=require("build_inheritance")
local Condition=require("build_condition")
local Budget=require("build_seed_mode")
local Favorites=require("build_favorites")
local Ledger=require("completed_store")
local Settings=require("synthesis_settings")
local Training=require("training_items")
local bridge=require("roster")
local random=math.random
local function pick(t) return t[random(#t)] end
-- Keep the three historical input codes and RNG sequence for archived
-- scenarios. Only their migrated, selectable values may be written back.
local function savedMode(prefs,settings)
    assert(not prefs:setSeedMode("strict",settings.generation))
    local code=pick({1,2,0})
    local mode=Budget.saved[code]
    assert(mode==(code==0 and "ignore" or "best"))
    return mode
end
local function flip() return random(2)==1 end
local function size() return flip() and "L" or "S" end
local function shuffle(t)
    for i=#t,2,-1 do local j=random(i); t[i],t[j]=t[j],t[i] end
    return t
end
local function copy(t)
    local v={}
    for k,x in pairs(t) do v[k]=type(x)=="table" and copy(x) or x end
    return v
end
local natures={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
local counts={}
local function hit(k,n) counts[k]=(counts[k] or 0)+(n or 1) end
local function vary(m)
    m.level=pick({1,100,random(2,99)})
    m.size,m.personality=size(),pick(natures)
    for i=1,6 do m.baseStats[i]=pick({9999,random(1,1200)}) end
    return m
end
local function talents()
    local pool=shuffle({"a","b","c"})
    return {table.unpack(pool,1,random(3))}
end

-- Score all feasible assignments independently. The four base-five digits
-- count valid births, archived matches, exact size/nature, and bound bodies.
local function assignment()
    local list,builds={},{}
    for i=1,random(4,8) do
        local m=vary(known(mon(tostring(i),"D",table.unpack(talents()))))
        m.favorite,m.completed=flip(),flip()
        m.protected=m.favorite
        if random(3)~=1 then m.parents,m.grandparents={"D","Q"},{"D","P","Q","Z"} end
        m.plus=pick({70,70,69})
        list[i]=m
    end
    for i=1,4 do
        if i==1 or random(5)>1 then
            builds[i]={species="D",size=size(),focus=6,skills=talents()}
        end
    end
    local function score(m,b)
        for _,requested in ipairs(b.skills) do
            local present=false
            for _,s in ipairs(m.skills) do if s.id==requested then present=true end end
            if not present then return end
        end
        local met=#m.grandparents==4 and m.plus==70
        if m.completed and not met then return end
        local strict=met and m.size==b.size and m.personality=="冷静"
        return (met and 125 or 0)+(m.completed and 25 or 0)+(strict and 5 or 0)+1,met,strict
    end
    local used={}
    local function best(i)
        if i>4 then hit("assignments_examined"); return 0 end
        local top=best(i+1)
        if builds[i] then
            for _,m in ipairs(list) do
                local n=score(m,builds[i])
                if n and not used[m] then
                    used[m]=true
                    top=math.max(top,n+best(i+1))
                    used[m]=nil
                end
            end
        end
        return top
    end
    local optimum=best(1)
    local p=goldPolicy()
    p.builds=builds
    R.setCaps(p,db)
    local function check()
        local done=S.bindBuilds(p,list)
        local total,slots=0,{}
        for _,m in ipairs(list) do
            local id=m.id
            local slot=p.buildLocks[id] or (p.buildAnchors or {})[id]
            if slot then
                local n,met,strict=score(m,builds[slot])
                assert(n and not slots[slot] and not S.flags(m,p))
                assert((done[slot]==id)==met and (p.buildLocks[id]==slot)==met)
                assert(((p.buildAdjustments or {})[id]==slot)==(met and not strict))
                assert(((p.buildBodies or {})[slot]==m)==(not met))
                total,slots[slot]=total+n,id
            end
            if m.completed then assert(not S.flags(m,S.routePolicy(p))) end
        end
        assert(total==optimum,("assignment score %d expected %d"):format(total,optimum))
        hit("optimal_bindings")
        return slots
    end
    local first=check()
    shuffle(list)
    local second=check()
    for i=1,4 do assert(first[i]==second[i],"unstable slot "..i) end
    p.buildsEnabled=false
    assert(not next(S.bindBuilds(p,list)) and not p.buildAnchors and not next(p.buildLocks))
    p.buildsEnabled=true
    check()
end

-- Rebuild the infant baseline from the two living reports. Check the new
-- pedigree, rank A growth and item rounding against a separate level-1 report.
local function budget()
    local p=goldPolicy()
    local b=p.builds[1]
    local x,y=vary(copy(body)),vary(copy(matter))
    x.parents,y.parents={"D","P"},{"Q","Z"}
    for round=1,4 do
        phase="inheritance round "..round
        p.buildSeedMode="strict"
        if round==2 then x.baseStats[random(6)]=random(1,100) end
        if round==3 then
            b.size=b.size=="S" and "L" or "S"
            x.size,y.personality=size(),pick(natures)
            x.level,y.level=100,100
        end
        if round==4 then b.focus=random(6); y.parents=shuffle({"P","Z"}) end
        local left,right=Growth.project(x,db),Growth.project(y,db)
        local prediction=assert(Inherit.project(b,x,y,p,1))
        local child=copy(body)
        child.parents,child.grandparents={x.kind,y.kind},{x.parents[1],x.parents[2],y.parents[1],y.parents[2]}
        child.size,child.personality,child.level=b.size,P.targetNature(b.focus),1
        for i=1,6 do
            local score=P.score(i,child.parents,child.grandparents,p.buildFamilies)
            local key=P.catalogKey(child.kind,p.buildFamilies)
            local highest=0
            for _,nature in ipairs(natures) do
                for _,s in ipairs({"S","L"}) do
                    highest=math.max(highest,P.limit(key,i,s,child.plus,score,nature))
                end
            end
            local bonus=child.plus*(left.rows[i].cap+right.rows[i].cap)//(2*highest)
            child.baseStats[i]=math.max(10,(left.rows[i].now+right.rows[i].now)//4)+bonus
        end
        local live=Growth.project(child,db)
        local total,largest,stats=0,0,0
        for i,r in ipairs(live.rows) do
            local gain=math.floor(r.cap*(i==1 and 544 or 680)/1000)
            local n=math.ceil(math.max(0,r.cap-r.now-gain)/3)
            local planned=prediction.rows[i]
            assert(r.score==planned.score and r.cap==planned.cap and r.now==planned.now)
            assert(r.seeds==n and planned.seeds==n)
            total,largest,stats=total+n,math.max(largest,n),stats+(n>0 and 1 or 0)
        end
        assert(prediction.seedTotal==total and Inherit.cost(b,y,x,p,1)==total)
        hit("projected_stats",6)
        local count,maximum,sum=Budget.count(prediction.rows)
        assert(count==stats and maximum==largest and sum==total)
        -- In best range the six bonuses must share a single birth nature.
        -- Independently price all rolls, retaining the highest total.
        local key=P.catalogKey(child.kind,p.buildFamilies)
        local native=assert(require('build_birth').size(key))
        local high,low=0,math.huge
        for _,nature in ipairs(natures) do
            local cost=0
            for i,r in ipairs(live.rows) do
                local initial=P.limit(key,i,native,child.plus,r.score,nature)
                local bonus=child.plus*(left.rows[i].cap+right.rows[i].cap)//(2*initial)
                local now=math.max(10,(left.rows[i].now+right.rows[i].now)//4)+bonus
                local gain=r.cap*(i==1 and 544 or 680)//1000
                cost=cost+(math.max(0,r.cap-now-gain)+2)//3
            end
            high,low=math.max(high,cost),math.min(low,cost)
        end
        for _,mode in ipairs({"ignore","strict","best"}) do
            p.buildSeedMode,p.buildTrain=mode,false
            local expected=mode=="best" and high or total
            local priced=assert(Inherit.project(b,x,y,p,1))
            assert(priced.seedTotal==expected and Inherit.cost(b,y,x,p,1)==expected)
            if mode=="best" then assert(priced.seedLow==low) end
            local ok=mode=="ignore" or expected==0
            assert(Budget.accepts(mode,Budget.count(priced.rows))==ok)
            if round<4 then
                local r=Condition.assess(p,1,x,y,db)
                assert((r==nil)==ok,"incorrect final budget "..mode)
                if r then
                    assert(r.condition.cost==expected)
                    assert(r.condition.blocked==(next(r.training)==nil))
                    for _,m in ipairs({x,y}) do
                        local goal=r.training[m.id]
                        if goal then assert(goal>m.level and goal<=100) end
                    end
                end
                hit(ok and "budget_pass" or r.condition.blocked and "budget_block" or "budget_train")
            end
        end
    end
end

-- Simulate the two permitted item sequences one cap at a time. Compare
-- seed count and then raw deficit, independently of the queue's ordering.
local function saferFirst(m,size,name)
    if m.size==size or m.personality==name then return end
    local row=db.species[m.kind]
    local rank=require("species_route_graph").grade(row.rank)
    local families=P.families(db)
    local function loss(tempSize,tempName)
        local seeds,missing=0,0
        for i=1,6 do
            local score=P.score(i,m.parents,m.grandparents,families)
            local function cap(s,n)
                return assert(P.limit(row.catalogId,i,s,m.plus,score,n))
            end
            -- A newborn's V record still exposes inherited values hidden
            -- by its birth traits. Older bodies use their current limits.
            local v=m.baseStats[i]
            if m.level>1 then v=math.min(v,cap(m.size,m.personality)) end
            v=math.min(v,cap(tempSize,tempName))
            local final=cap(size,name)
            v=math.min(v,final)
            local gap=final-(Growth.forecast(v,final,i,rank,m.level) or v)
            seeds,missing=seeds+math.ceil(gap/3),missing+gap
        end
        return seeds,missing
    end
    local a,b=loss(size,m.personality)
    local c,d=loss(m.size,name)
    if a==c and b==d then return end
    return (a<c or (a==c and b<d)) and size or name
end

local function graduate(path)
    local slot=random(4)
    local b=copy(goalD)
    b.size,b.skills=size(),talents()
    local prefs,store=Settings.open(path),assert(Ledger.open(path))
    local settings=assert(prefs:setBuilds({[slot]=b},0,db))
    local mode=savedMode(prefs,settings)
    settings=assert(prefs:setSeedMode(mode,settings.generation))
    for _,key in ipairs({"buildAutoPoints","buildAutoSize","buildAutoNature"}) do
        settings=assert(prefs:setTraining(key,flip(),settings.generation))
    end
    assert(not prefs:setBuilds({},0,db))
    local function reread()
        local s=assert(prefs:read())
        local goal=s.builds[slot]
        assert(goal.size==b.size and table.concat(goal.skills)==table.concat(b.skills))
        assert(s.buildSeedMode==mode and s.generation==settings.generation)
        for _,k in ipairs({"buildAutoPoints","buildAutoSize","buildAutoNature"}) do
            assert(s[k]==settings[k],"setting lost "..k)
        end
        return s
    end
    settings=reread()
    local m=vary(copy(body))
    m.parents,m.grandparents={"D","Q"},{"D","P","Q","Z"}
    m.pairIdentity,m.nickname,m.experience="91","A",1000
    m.unspent=random(0,360)
    m.party=flip()
    m.protected=m.party
    for _,s in ipairs(m.skills) do s.points=random(0,100) end
    local twin=copy(m)
    twin.id,twin.pairIdentity="07","92"
    local live={monsters=shuffle({m,twin}),nativeRoster=true,pairSession="11",saveKey="replay"}
    local p=Settings.policy(settings,db,index,{})
    local stars=0
    bridge.favoriteBuild=function(_,who)
        assert(who.completed)
        stars=stars+1
        return true
    end
    if mode=="best" then
        local estimate=Growth.reworkTarget(m,p,slot)
        if estimate and estimate.seedTotal>0 and not (m.level==1 and estimate.immediateSeedTotal==0) then
            -- A matching pedigree alone cannot certify this randomized pair.
            assert(Favorites.refresh(live,p,db,nil,store))
            assert(not m.completed and not twin.completed and stars==0)
            -- Also exercise the positive case and the original identity checks.
            for _,v in ipairs({m,twin}) do
                v.size,v.personality,v.level=b.size,"冷静",100
                for i=1,6 do v.baseStats[i]=9999 end
            end
        end
    end
    assert(Favorites.refresh(live,p,db,nil,store))
    assert(m.completed and not twin.completed and stars==1)
    local token=m.completionToken
    assert(store:choose(m,"plan/"..slot))
    assert(Favorites.manual(live,twin,nil,store))
    assert(stars==2 and twin.completionToken~=token)
    local function restart()
        store=assert(Ledger.open(path))
        return assert(store:bind(live))
    end
    phase="cross-save, changed pedigree, and manual twin"
    live.saveKey="other"
    assert(not next(restart()))
    live.saveKey="replay"
    m.grandparents[1]="Q"
    assert(not restart()[m.id] and twin.completed)
    m.grandparents=nil
    assert(restart()[m.id] and m.completionUnverified and not store:verified(m))
    m.grandparents={"D","P","Q","Z"}
    shuffle(m.skills)
    assert(restart()[m.id].choice=="plan/"..slot and m.completionToken==token)
    hit("identity_rechecks",4)

    phase="fresh copy, repeated restart and archived twins"
    local editor=require("build_view")
    local function change(action,report)
        local ok,new=editor.optimize({},action,slot,settings.builds,live,report,nil,db)
        assert(ok=="save")
        settings=assert(prefs:setBuilds(new,settings.generation,db))
        settings=reread()
        p=Settings.policy(settings,db,index,{})
        S.bindBuilds(p,live.monsters)
    end
    assert(not editor.optimize({},"optimizeBuild",slot,settings.builds,live,{[slot]={body=m.id,finished=true}}))
    change("freshBuild",{[slot]={body=m.id,finished=true}})
    assert(not p.buildLocks[m.id] and not p.buildLocks[twin.id] and not S.anchorEligible(twin,p))
    assert(not S.eligible(m,p) and not S.eligible(m,S.routePolicy(p)))
    local bag={postgame=flip(),[b.size]=random(0,2),["冷静"]=random(0,2),seed3=8}
    local calls={}
    bridge.items=function(snapshot,target)
        assert(snapshot==live and target==m)
        return copy(bag)
    end
    bridge.invoke=function(symbol,wire)
        assert(symbol=="roster_completed_points" and wire:find("\n"..m.id..",",1,true))
        calls[#calls+1]="points"
        return true
    end
    bridge.useItem=function(snapshot,target,key)
        assert(snapshot==live and target==m and bag[key]>0)
        calls[#calls+1]=key
        bag[key]=bag[key]-1
        live=copy(live)
        m=Training.member(live,m.id)
        if key==b.size then m.size=key else m.personality=key end
        m.pairIdentity=m.pairIdentity.."a"
        shuffle(live.monsters)
        return true
    end
    local function train()
        local result,changed=Training.train(live,store,db,settings,nil,nil,function() return live end)
        assert(result==live,tostring(changed))
    end
    train()
    assert(#calls==0)
    assert(not editor.optimize({},"cancelOptimizeBuild",slot,settings.builds,live,{}))
    change("freshBuild",{})
    change("freshBuild",{[slot]={body=m.id,finished=true}})
    assert(not S.anchorEligible(m,p) and not p.buildLocks[m.id] and not p.buildLocks[twin.id])
    assert(settings.builds[slot].redo[token] and settings.builds[slot].redo[twin.completionToken])
    change("freshBuild",nil)
    assert(not settings.builds[slot].rework and not S.anchorEligible(m,p))
    assert(settings.builds[slot].redo[token] and settings.builds[slot].redo[twin.completionToken])
    hit("rebuild_switches",4)

    phase="graduation after changing the active build"
    local alternate=copy(b)
    alternate.skills=shuffle({"a","b","c"})
    alternate.focus=random(5)
    settings=assert(prefs:setBuilds({[slot]=alternate},settings.generation,db))
    assert(Favorites.refresh(live,Settings.policy(settings,db,index,{}),db,nil,store))
    local original=copy(m)
    local expected,points={},{}
    local left=m.unspent
    for _,s in ipairs(m.skills) do points[s.id]=s.points end
    if settings.buildAutoPoints then
        for _,k in ipairs(b.skills) do
            local n=math.min(100-points[k],left)
            left,points[k]=left-n,points[k]+n
        end
        if left<m.unspent then expected[#expected+1]="points" end
    end
    local first=saferFirst(original,b.size,"冷静")
    local resized=settings.buildAutoSize and bag[b.size]>0 and m.size~=b.size and not m.party
    local book=settings.buildAutoNature and bag["冷静"]>0 and m.personality~="冷静"
    local stock=copy(bag)
    if first and ((first==b.size and not resized) or (first=="冷静" and not book)) then
        hit(first==b.size and "wait_for_size" or "wait_for_book")
        resized,book=false,false
    end
    if book and first=="冷静" then expected[#expected+1]="冷静" end
    if resized then expected[#expected+1]=b.size end
    if book and first~="冷静" then expected[#expected+1]="冷静" end
    train()
    train()
    assert(table.concat(calls,",")==table.concat(expected,","),"wrong recipients or repeated training")
    assert(bag[b.size]==stock[b.size]-(resized and 1 or 0))
    assert(bag["冷静"]==stock["冷静"]-(book and 1 or 0))
    assert(m.unspent==left and m.size==(resized and b.size or original.size))
    assert(m.personality==(book and "冷静" or original.personality) and bag.seed3==8)
    for _,s in ipairs(m.skills) do assert(s.points==points[s.id]) end
    assert(restart()[m.id].choice=="plan/"..slot and m.completionToken==token and stars==2)
    hit("points_spent",original.unspent-left)
    hit("automatic_items",(book and 1 or 0)+(resized and 1 or 0))
    hit("training_passes",3)
end

-- Execute a real F6 -> F9 -> birth -> transfer. Keep another archived
-- sibling in the same save and exercise stale confirmations before submission.
local function rebuild(path)
    local slot=random(4)
    local b=copy(goalD)
    b.size,b.skills=size(),shuffle(b.skills)
    local m,mate=vary(copy(body)),vary(copy(matter))
    m.parents,m.grandparents={"D","Q"},{"D","P","Q","Z"}
    mate.parents={"P","Z"}
    m.level,mate.level=100,100
    local twin=copy(m)
    twin.id="07"
    m.pairIdentity,mate.pairIdentity,twin.pairIdentity="91","92","93"
    local live={monsters=shuffle({m,twin,mate}),nativeRoster=true,pairSession="11",saveKey="replay"}
    local prefs,store=Settings.open(path),assert(Ledger.open(path))
    bridge.favoriteBuild=function() return true end
    assert(Favorites.manual(live,m,nil,store))
    assert(Favorites.manual(live,twin,nil,store))
    assert(store:choose(m,"main"))
    assert(store:choose(twin,"alternate"))
    -- Only this historical transfer scenario replays the old wire format.
    prefs.read=prefs.readLegacy
    b.rework,b.redo=m.completionToken,{[m.completionToken]=true}
    local settings=assert(prefs:setBuilds({[slot]=b},0,db))
    local mode=savedMode(prefs,settings)
    settings=assert(prefs:setSeedMode(mode,settings.generation))
    local p=Settings.policy(settings,db,index,{})
    local rows,s=scan(live.monsters,p.builds,p)
    live.registered=raw.registered
    local report=assert(s.buildReport[slot])
    if count(rows)==0 then
        local reason=Condition.assess(p,slot,m,mate,db)
        assert(reason and reason.condition.blocked and report.condition.blocked,"ready rebuild missing")
        hit("rebuild_block")
        return
    end
    assert(count(rows)==1 and #rows==1)
    local job=assert(B.prepare(rows,live,"room",s.policy))
    local row=job.rows[1]
    assert(row.reworkParent==m.id and row.buildSlot==slot and row.a~=twin.id and row.b~=twin.id)
    assert(B.confirm(job,live,"room"))
    for _,change in ipairs({"token","pedigree","partner","save"}) do
        local stale=copy(live)
        if change=="token" then Training.member(stale,m.id).completionToken=twin.completionToken
        elseif change=="pedigree" then Training.member(stale,m.id).completionUnverified=true
        elseif change=="partner" then Training.member(stale,mate.id).completed=true
        else stale.saveKey="different" end
        assert(not B.recheck(job,stale),"accepted stale "..change)
        hit("stale_rebuild_rejections")
    end
    assert(B.recheck(job,live))
    local child=vary(known(mon("ab","D"),{"D","Q"},{"D","Q","P","Z"}))
    child.pairIdentity="94"
    child.plus,child.level=70,1
    for i,k in ipairs(row.skills) do child.skills[i]={id=k,points=row.skillPoints[i]} end
    if flip() then child.baseStats={120,120,120,120,120,120} end
    local after={monsters=shuffle({twin,child}),nativeRoster=true,pairSession="11",saveKey="replay"}
    assert(B.advance(job,live,"room",0,function() return true,nil,child.id end))
    assert(B.advance(job,after,"room",1,function() error("unexpected resubmission") end))
    assert(job.state=="done" and job.lastBornId==child.id)
    -- This run has no verified bag. The child trains with its real caps,
    -- then switches to the target traits. Independently compute that gap.
    local liveGrowth=Growth.project(child,db,job.policy.builds[slot])
    local target=assert(liveGrowth.target)
    local rate=50+3*(job.policy.buildCaps[slot].rank-1)
    local total=0
    for i,stat in ipairs(liveGrowth.rows) do
        local grow=stat.cap*rate*(i==1 and 4 or 5)//500
        local value=math.min(stat.cap,stat.now+grow)
        local seeds=(math.max(0,target.rows[i].cap-value)+2)//3
        total=total+seeds
    end
    -- This legacy transfer has no certified nonzero band.
    local again=mode=="best" and total>0
    local transfer=require("build_rework").transfer
    local stale=copy(after)
    stale.saveKey="different"
    assert(not transfer(stale,job,store,prefs,settings,db))
    assert(transfer(after,job,store,prefs,settings,db))
    assert(Favorites.newborn(after,job,db,nil,store))
    local nextBuild=assert(prefs:read()).builds[slot]
    local records=assert(assert(Ledger.open(path)):bind(after))
    assert(child.completed and child.favorite and child.completionToken~=m.completionToken)
    assert(records[child.id].choice=="main" and records[twin.id].choice=="alternate")
    assert(not S.flags(child,job.policy) and not S.flags(twin,job.policy))
    if again then
        assert(nextBuild.rework==child.completionToken and job.policy.buildAnchors[child.id]==slot)
    else
        assert(not nextBuild.rework and not nextBuild.redo)
    end
    hit(again and "rebuild_continue" or "rebuild_finish")
end

return function(seed,path)
    math.randomseed(seed)
    counts={}
    phase="independent assignment"
    assignment()
    budget()
    phase="graduation and settings"
    graduate(path)
    phase="rebuild transfer"
    rebuild(path.."-rework")
    return counts
end
