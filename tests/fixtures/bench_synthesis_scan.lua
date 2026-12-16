-- Synthetic F6 stress harness. Only the roster and native offers are simulated.
package.path=scripts.."/?.lua;"..package.path
local search=require("pair_search")
local scope=require("selection_scope")
local reuse=require("scan_reuse")
local batch=require("batch")
local now=elapsedMs
local function clone(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=clone(v) end
    return out
end

local db={species={},skills={},maxPoints={},evolutions={},recipeGroups={}}
local raw={monsters={},registered={},pedigree={},nativeRoster=true,pairSession="1",saveKey="paddock"}
local policy={minLevel=10,maxPlus=70,maxPointGap=100,protectTeam=true,protectFavorite=true}
local names={}
for i=1,12 do
    local skill="t"..i
    db.skills[skill]={name=skill,catalogId=skill}
    db.maxPoints[skill]=100
end
for i=1,24 do
    local id="p"..i
    names[i]=id
    db.species[id]={name=id,rank=i%2==0 and "F" or "G",innate="t"..(1+i%12)}
    raw.registered[id]=true
end
local index=assert(require("upgrade_plan").new(db))
math.randomseed(seed,41)
local function add()
    local i=#raw.monsters+1
    local first=math.random(1,12)
    local second=1+(first+math.random(0,10))%12
    local m={id=("%04d"):format(i),kind=names[math.random(24)],level=math.random(10,99),
        plus=math.random(0,40),unspent=math.random(0,22),protected=false,pairIdentity="unit"..i,
        skills={{id="t"..first,points=math.random(0,20)},{id="t"..second,points=math.random(0,20)}}}
    raw.monsters[i]=m
    return m
end
for i=1,size do add() end
for _,tag in ipairs({"favorite","party","reserve"}) do
    local m=add()
    m.protected,m[tag]=true,true
end
local roster,previews
local function offers(x,y)
    local i=(tonumber(x)*7+tonumber(y)*17)%24
    return {names[1+i],names[1+(i+5)%24]}
end
local function offerBatch(pairs)
    local results={}
    for i,p in ipairs(pairs) do results[i]=offers(p[1],p[2]) end
    return results
end
local function talents(x,y,child)
    previews=previews+1
    local skills,points={},{}
    local function addSkill(id,value)
        if not points[id] then skills[#skills+1]={id=id} end
        points[id]=(points[id] or 0)+value
    end
    addSkill(db.species[child].innate,0)
    for _,m in ipairs({roster[x],roster[y]}) do
        for _,skill in ipairs(m.skills) do addSkill(skill.id,skill.points) end
    end
    for _,s in ipairs(skills) do s.points=points[s.id]//2 end
    return {skills=skills,slots=math.min(#skills,3)}
end

local cache,room,previous,original={},"workshop"
local action
local function scan()
    local snap=clone(raw)
    local t0=now()
    local f=assert(search.prepare(snap,policy))
    roster,previews=f.byId,0
    local s=assert(search.begin(snap,db,index,offers,talents,offerBatch,f))
    s.policy,s.originalStock,s.preparePreview=f.policy,f.stock,scope.new
    local hit=search.reuse(s,cache,room,"stable")
    local t1=now()
    local large=#(s.queryParents or s.eligible)>240
    local peak=collectgarbage("count")
    local times,queryEnd,spikes,phase={},nil,0,""
    local slowest=0
    for tick=1,100000 do
        -- Emulate the 60 Hz callback interval for budget selection, without
        -- sleeping between calls. The search uses real time for its deadlines.
        local phaseNow=s.checked==s.total and "plan" or "query"
        local clock=(tick-1)/60
        local budget=large and search.queryBudget(s,clock) or search.frameBudget(s,clock)
        local start=now()
        local done,result=search.step(s,large and 512 or 256,budget)
        local stop=now()
        assert(done~=nil,result)
        s.scanTicks=tick
        local dt=stop-start
        times[tick]=dt
        if dt>slowest then slowest,phase=dt,phaseNow end
        if dt>1000/60 then spikes=spikes+1 end
        peak=math.max(peak,collectgarbage("count"))
        if s.checked==s.total and not queryEnd then queryEnd=stop end
        if done then break end
    end
    local t2=now()
    assert(s.checked==s.total and s.preparedScope,"scan did not finish")
    local selected=s.preparedScope.rows
    assert(#selected>0 and #selected<=#s.eligible//2)
    local used,order={},{}
    for _,r in ipairs(selected) do
        assert(r.a~=r.b and not used[r.a] and not used[r.b])
        assert(not roster[r.a].protected and not roster[r.b].protected)
        local valid=offers(r.a,r.b)
        assert(r.species==valid[1] or r.species==valid[2])
        used[r.a],used[r.b]=true,true
        order[#order+1]=table.concat({r.a,r.b,r.species,table.concat(r.skills,","),table.concat(r.skillPoints,",")},"/")
    end
    local signature=table.concat(order,";")
    if hit then
        local expected=action=="restore" and original or previous
        assert(previews==0 and s.queryCalls==0 and expected==signature,"stale or inconsistent replay")
    end
    if action=="cold" then original=signature end
    previous=signature
    local reviewStart=now()
    local job=assert(batch.prepare(selected,snap,room,f.policy))
    assert(batch.confirm(job,snap,room))
    local reviewMs=now()-reviewStart
    table.sort(times)
    return {eligible=#s.eligible,pairs=s.checked,rows=#selected,hit=hit,reason=s.reuseReason,
        reads=s.nativePairReads or 0,previews=previews,replayed=s.pairCacheHits or 0,
        prep_ms=t1-t0,query_ms=queryEnd-t1,plan_ms=t2-queryEnd,total_ms=t2-t0,
        review_ms=reviewMs,ticks=#times,max_tick_ms=slowest,worst_phase=phase,
        p95_tick_ms=times[math.ceil(#times*.95)],ticks_over_16ms=spikes,
        sampled_lua_mib=peak/1024,edge_mib=(cache.edges and cache.edges.size or 0)/1048576}
end

local function step(request)
    action=request
    if action=="travel" then cache=reuse.afterTravel(cache);room=room.."x"
    elseif action=="threshold" then policy.minLevel=11
    elseif action=="restore" then policy.minLevel=10
    elseif action=="catch" then add()
    elseif action=="party" then
        local m=raw.monsters[#raw.monsters]
        m.protected,m.party=true,true
    elseif action=="replacement" then
        local m=raw.monsters[1]
        m.pairIdentity=m.pairIdentity.."x"
    elseif action=="level" then
        local m=raw.monsters[2]
        m.level=m.level+1
    elseif action=="reset" then
        cache,roster,previous,original={},nil,nil,nil
        return
    else assert(action=="cold" or action=="repeat") end
    local result=scan()
    if action=="repeat" or action=="travel" then assert(result.hit,"unchanged answers were not reused") end
    if action=="replacement" or action=="catch" or action=="level" then
        assert(not result.hit and result.reads>0,"new or changed parent was not queried")
    end
    result.action=action
    return result
end
return step
