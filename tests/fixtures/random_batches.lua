-- Run a fresh preview and an interrupted or successful batch. Only the game
-- responses are simulated. Reopen the production journal after every stop.
package.path=scripts..'/?.lua;'..package.path
local B,D,J=require('batch'),require('batch_driver'),require('resume_journal')
local view=require('recovery_view')
math.randomseed(seed,0)
local rand=math.random
local function choose(t) return t[rand(#t)] end
local function step(s) trace[#trace+1]=s end
local counts={}
local function count(k,n) counts[k]=(counts[k] or 0)+(n or 1) end
local function copy(v)
    if type(v)~='table' then return v end
    local t={}
    for k,x in pairs(v) do t[k]=copy(x) end
    return t
end
local n=rand(2,6)
local fault=choose({'none','identity','after_allocate','incomplete','stale_submit',
    'identity_submit','options','timeout','refused','stop_after','wrong_child','survivor'})
local at=rand(n)
step(('pairs=%d fault=%s@%d'):format(n,fault,at))
local raw={nativeRoster=true,pairSession='session',saveKey='slot',monsters={},registered={P=true}}
local by,rows={},{}
local function member(i)
    local id=('%x'):format(i)
    local m={id=id,kind='P',level=rand(15,90),plus=rand(0,30),unspent=rand(8,70),
        pairIdentity='generation-'..id,protected=false,experience=rand(100,1000),
        skills={{id='X',points=rand(0,60)},{id='Y',points=rand(0,60)}}}
    by[id]=m
    raw.monsters[#raw.monsters+1]=m
    return m
end
local spare=member(2*n+1)
for i=1,n do
    local a,b=member(2*i-1),member(2*i)
    local r={a=a.id,b=b.id,species='birth'..rand(3),skills={'X','Y'},skillPoints={},spend=0}
    if rand(2)==1 or i==at and (fault=='after_allocate' or fault=='incomplete' or fault=='identity') then
        r.allocation={}
        for _,m in ipairs({a,b}) do
            local p={unspent=m.unspent,skills=copy(m.skills)}
            p.skills[1].add,p.skills[2].add=rand(1,4),rand(0,3)
            r.spend=r.spend+p.skills[1].add+p.skills[2].add
            r.allocation[m.id]=p
        end
    end
    for j=1,2 do
        local extra=r.allocation and r.allocation[a.id].skills[j].add+r.allocation[b.id].skills[j].add or 0
        r.skillPoints[j]=(a.skills[j].points+b.skills[j].points+extra)//2
    end
    rows[i]=r
end
-- Two carriers consumed, one returned per pair. The spare is untouched.
assert(not B.prepare(rows,raw,'room',{maxPlus=30,thresholds={X=n+2}}))
local policy={maxPlus=30,thresholds={X=1,Y=1}}
local function plan() return assert(B.prepare(rows,raw,'room',policy)) end
local function change(live,m,kind)
    step(kind..'/'..m.id)
    if kind=='identity' then m.pairIdentity='replacement'
    elseif kind=='session' then live.pairSession='new-session'
    elseif kind=='save' then live.saveKey='new-slot'
    elseif kind=='registration' then live.registered.Q=true
    elseif kind=='points' then m.skills[2].points=m.skills[2].points+1
    elseif kind=='unspent' then m.unspent=m.unspent-1
    elseif kind=='favorite' then m.favorite=true
    elseif kind=='party' then m.party=true
    elseif kind=='membership' then table.remove(live.monsters,1)
    else error(kind) end
end
local stale=copy(raw)
local before=choose({'identity','save','registration','points','unspent','favorite','party','membership','session'})
change(stale,choose(stale.monsters),before)
assert(not D.start(plan(),stale,'room',0,J.open(file)))
assert(not J.open(file):load())
count('rejected_preview_'..before)

-- The mock records irreversible actions independently of the driver's own
-- state. Every expected status below must be observed in order.
local job=plan()
local run=assert(D.start(job,copy(raw),'room',0,J.open(file)))
local now,room,stage=0,'room','parents_and_child'
local r,mode,receipt,placement,wait
local paid,submitted={},{}
local dispatch
local api={
    snapshot=function() return copy(raw) end,
    current=function() return {screen='parents_and_child',ready=true} end,
    parents=function() return 'child_submitted' end,
    skills=function() return 'skills_selected' end,
    previewSkills=function()
        return {slots=2,skills={{id='Y',points=r.skillPoints[2]},{id='X',points=r.skillPoints[1]}}}
    end,
    allocate=function(_,entry)
        assert(entry.a==r.a and entry.b==r.b and not paid[r.a] and entry.cost==r.spend)
        paid[r.a]=true
        count('allocations')
        for _,id in ipairs({r.a,r.b}) do
            local m=by[id]
            for j,s in ipairs(m.skills) do
                local delta=r.allocation[id].skills[j].add
                assert(entry.allocation[id].skills[j].add==delta)
                m.unspent=m.unspent-delta
                s.points=s.points+delta
            end
        end
        if mode=='after_allocate' then change(raw,by[r.b],'identity') end
        if mode=='incomplete' then by[r.a].unspent=by[r.a].unspent+1 end
        return true
    end,
    confirm=function(_,entry)
        -- The driver catches exceptions from native submission. Record the
        -- call here and check its contents outside that protected call.
        dispatch=entry
        if wait then wait=false; return false,'busy',nil,'wait' end
        if mode=='refused' then return false,'uncertain' end
        return true,nil,receipt
    end,
    postBirth=function(_,entry,id,more)
        assert(entry.a==r.a and id==receipt)
        assert(more==(mode~='stop_after' and entry.a~=rows[n].a))
        return placement
    end,
}
local function tick(screen,want,delay)
    stage=screen
    dispatch=nil
    local expected=want=='submitted' or want=='wait_final'
        or want=='stopped' and mode=='refused' and job.state=='ready'
    now=now+(delay or rand(1,3))
    local actual,why=D.tick(run,api,1,room,screen,now)
    step(screen..'='..tostring(actual))
    assert(actual==want,('expected %s, got %s (%s)'):format(want,tostring(actual),tostring(why)))
    assert((dispatch~=nil)==expected,'unexpected native confirmation count')
    if dispatch then
        assert(dispatch.a==r.a and dispatch.b==r.b and dispatch.species==r.species)
        assert(not submitted[r.a] and (not r.allocation or paid[r.a]))
        for j,skill in ipairs(r.skills) do
            assert(dispatch.skills[j]==skill and dispatch.skillPoints[j]==r.skillPoints[j])
        end
        if want=='submitted' then
            submitted[r.a]=true
            count('submitted')
        end
    end
    count('ticks')
end
local done,held=0,0
for i=1,n do
    r=rows[i]
    mode=i==at and fault or 'none'
    receipt=('c%x'):format(i)
    step('pair '..i)
    if i>1 then
        room='room'..i
        tick('parents_and_child','waiting')
    end
    if mode=='identity' then
        change(raw,by[choose({r.a,r.b})],'identity')
        tick('parents_and_child','stopped')
        assert(not paid[r.a])
        break
    end
    if r.allocation then
        if mode=='incomplete' or mode=='after_allocate' then
            tick('parents_and_child','stopped')
            assert(paid[r.a])
            held=mode=='incomplete' and 1 or 0
            break
        end
        tick('parents_and_child','points_allocated')
    end
    tick('parents_and_child','child_submitted')
    if rand(2)==1 then tick('parents_and_child','waiting') end
    tick('skills','skills_selected')
    if rand(2)==1 then
        wait=true
        tick('final_confirm','wait_final')
        assert(not submitted[r.a])
        count('native_wait')
    end
    if mode=='options' then run.verifyOptions=function() return false,'changed' end end
    if mode=='stale_submit' or mode=='identity_submit' or mode=='options' or mode=='refused' then
        -- A transient response must invalidate this dispatch. Restore the
        -- original snapshot before reading the journal in a new session.
        local current=raw
        raw=copy(current)
        if mode=='stale_submit' or mode=='identity_submit' then
            local kind=mode=='identity_submit' and 'identity' or choose({'save','session','points','unspent','favorite','party','membership'})
            local id=choose({r.a,r.b})
            for _,m in ipairs(raw.monsters) do if m.id==id then change(raw,m,kind); break end end
        end
        tick('final_confirm','stopped')
        raw=current
        held=mode=='refused' and 1 or 0
        break
    end
    tick('final_confirm','submitted')
    if mode=='timeout' then tick('outside','stopped',65); held=1; break end
    if mode=='stop_after' then run.stopAfter=true end
    placement='waiting'
    for _=1,rand(0,2) do tick('outside','waiting') end
    local destination=choose({'ranch','party','reserve'})
    placement=destination=='ranch' and 'birth_finished' or 'birth_finished_'..destination
    for k=#raw.monsters,1,-1 do
        local m=raw.monsters[k]
        if m.id==r.a or m.id==r.b then table.remove(raw.monsters,k) end
    end
    local child={id=receipt,kind=r.species,level=1,plus=1,unspent=0,pairIdentity='child-'..receipt,
        party=destination=='party',reserve=destination=='reserve',
        skills={{id='Y',points=r.skillPoints[2]},{id='X',points=r.skillPoints[1]}}}
    table.insert(raw.monsters,rand(#raw.monsters+1),child)
    raw.registered[r.species]=true
    if mode=='wrong_child' then
        child.skills[1].points=child.skills[1].points+1
        tick('outside','stopped')
        held=1
        break
    end
    done=i
    if mode=='survivor' then change(raw,spare,'identity') end
    if mode=='survivor' or mode=='stop_after' then tick('outside','stopped'); break end
    tick('outside',i==n and 'done' or 'born')
    count('placed_'..destination)
end
tick(stage,fault=='none' and 'done' or 'stopped')
count('terminal_'..fault)
assert(run.commits==(counts.submitted or 0))

-- A new process has new generation tokens. F5 must not re-offer an
-- uncertain submission, double-spend a paid pair, or lose an untouched pair.
step('F5')
raw.pairSession='restart'
for _,m in ipairs(raw.monsters) do m.pairIdentity='fresh-'..m.id end
local report=assert(J.open(file):inspect(raw,policy))
local model,_,ready=view.build(report,raw,{species={}})
assert(not report.foreign and report.completed==done and report.uncertain==held)
assert(model.metrics[1].value==('%d / %d'):format(done,n) and model.metrics[4].value==held)
assert(#ready==n-done-held and model.metrics[2].value==#ready and model.metrics[3].value==0)
if held==1 then assert(report.held[r.a] and report.held[r.b]) end
for j,pair in ipairs(ready) do
    local original=rows[j+done+held]
    assert(pair.a==original.a and pair.b==original.b and not submitted[pair.a])
    assert((pair.spent==true)==(paid[pair.a]==true))
end
count('history_ready',#ready)
count('history_held',held)
count('history_done',done)
if #ready>0 then
    local first=ready[1]
    local retry=copy(rows[1+done+held])
    if first.spent then
        retry.spend,retry.allocation=0,nil
        count('paid_resume')
    end
    local resume=assert(B.prepare({retry},raw,'new-room',policy,report.remainingOriginalStock))
    local again=assert(D.start(resume,raw,'new-room',0,J.open(file),{resuming=true}))
    assert(again.commits==0 and (resume.rows[1].resumeSpent==true)==first.spent)
    if first.spent then assert(not resume.rows[1].allocation) end
    count('resumed')
end
return counts
