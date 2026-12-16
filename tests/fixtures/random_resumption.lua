-- Real scan, selection, approval, driver and disk-backed recovery. Simulate
-- the native offer/points responses and a player editing the loaded paddock.
package.path=scripts..'/?.lua;'..package.path
local Search,Scope=require('pair_search'),require('selection_scope')
local Batch,Driver=require('batch'),require('batch_driver')
local Journal,Locks=require('resume_journal'),require('goal_reserve')
local Review,History=require('workshop_ui'),require('recovery_view')
local db={species={P={name='Parent',rank='G',innate='Ward'},C={name='Child',rank='B',innate='Ward'}},
    skills={},maxPoints={},recipeGroups={},evolutions={Low='High'}}
for _,name in ipairs({'Ward','Low','High'}) do
    db.skills[name],db.maxPoints[name]={name=name},100
end
local index=assert(require('upgrade_plan').new(db))
local rand=math.random
math.randomseed(seed,save and 1 or 0)
local function pick(t) return t[rand(#t)] end
local function journal() return Journal.open(path..'-history') end
local function locks() return Locks.open(path..'-locks') end
local function clone(t)
    if type(t)~='table' then return t end
    local result={}
    for k,v in pairs(t) do result[k]=clone(v) end
    return result
end
local state=save or {n=rand(8,10),prefix=rand(1,2),mode=pick({'paid','wait','unknown','receipt','edited'}),
    raw={nativeRoster=true,pairSession='one',registered={P=true},monsters={}},
    order={},due={},paid={},sent={},born={},counts={}}
local raw,counts=state.raw,state.counts
local function hit(id,n) counts[id]=(counts[id] or 0)+(n or 1) end
local function uid(i) return ('%02x'):format(i) end
local function group(id) return (tonumber(id,16)+1)//2 end
local function member(id)
    for _,m in ipairs(raw.monsters) do if m.id==id then return m end end
    error('missing individual '..id)
end
local function parent(id,low)
    return {id=id,kind='P',level=rand(40,65),plus=rand(0,15),unspent=rand(20,40),
        protected=false,experience=rand(500,1000),pairIdentity='one-'..id,
        skills={{id='Low',points=low},{id='Ward',points=rand(0,50)}}}
end
local function offers(a,b)
    -- A tempting new recruit makes every cross possible after restart.
    if group(a)==group(b) or a=='ef' or b=='ef' then return {'C'} end
    return {}
end
local function preview(a,b,kind,allocation)
    assert(kind=='C' and #offers(a,b)==1)
    local points={Low=0,Ward=0}
    for _,id in ipairs({a,b}) do
        for j,s in ipairs(member(id).skills) do
            points[s.id]=points[s.id]+s.points+(allocation and allocation[id].skills[j].add or 0)
        end
    end
    local options={{id='Low',points=points.Low//2},{id='Ward',points=points.Ward//2}}
    if points.Low>=100 then options[3]={id='High',points=0} end
    return {skills=options,slots=#options}
end
local function scan(policy,report)
    local held=assert(locks():inspect(raw)).held
    if report then for id in pairs(report.held) do held[id]=true end end
    policy.blockedParents=held
    local filter=assert(Search.prepare(raw,policy,report and report.remainingOriginalStock))
    filter.blocked=held
    local s=assert(Search.begin(raw,db,index,offers,preview,nil,filter))
    if report then
        assert(Search.restrict(s,report.pairs))
        -- Mirror main.lua's F5 handling. Only the planner sees zero free
        -- points. F9 must use the real balance in the original snapshot.
        for _,p in ipairs(report.pairs) do
            if p.spent then
                for _,id in ipairs({p.a,p.b}) do
                    filter.byId[id]=setmetatable({unspent=0},{__index=filter.originalById[id]})
                end
            end
        end
        s.resume=true
    end
    s.policy,s.originalStock=filter.policy,filter.stock
    local done,rows
    repeat done,rows=Search.step(s,rand(5,25),1); assert(done~=nil,rows) until done
    return assert(Scope.new(s,rows))
end
local function pair(r)
    local i=group(r.a)
    assert(i==group(r.b) and r.a~=r.b and i<=state.n,'unexpected mate or recruit')
    return i
end
local function rejectExtraSpend(r,scope)
    -- An independent reprice could try to spend the last unused point
    -- on another talent. The journal must reject even a balanced request.
    local retry=clone(r)
    retry.spend,retry.allocation=1,{}
    local owed=1
    for _,id in ipairs({r.a,r.b}) do
        local m=member(id)
        local pay=math.min(owed,m.unspent)
        retry.allocation[id]={unspent=m.unspent,skills={
            {id='Low',points=m.skills[1].points,add=0},
            {id='Ward',points=m.skills[2].points,add=pay}}}
        owed=owed-pay
    end
    assert(owed==0)
    for _,option in ipairs(preview(r.a,r.b,r.species,retry.allocation).skills) do
        for j,id in ipairs(r.skills) do
            if id==option.id then retry.skillPoints[j]=option.points end
        end
    end
    local s=scope.scan
    local job=assert(Batch.prepare({retry},raw,'room',s.policy,s.originalStock))
    local previous=assert(journal():load())
    assert(not Driver.start(job,raw,'room',0,journal(),{resuming=true}))
    assert(journal():load().gen==previous.gen)
    hit('rejected_spend')
end
local function start(scope,allow,resuming)
    local s,rows=scope.scan,scope.rows
    local review=assert(Review.batchConfirmation(s,rows))
    assert(review.reviewRows==rows and review.offspring.total==#rows)
    local seen={}
    for _,r in ipairs(rows) do
        local i=pair(r)
        assert(allow[i] and not seen[i] and not state.sent[i],'unreviewed or repeated pair '..i)
        assert(r.spend==(state.paid[i] and 0 or state.due[i]),'wrong point cost '..i)
        assert(#r.skills==3 and r.species=='C')
        if state.paid[i] then rejectExtraSpend(r,scope) end
        seen[i]=true
    end
    for i in pairs(allow) do assert(seen[i],'lost eligible pair '..i) end
    local function prepare()
        return assert(Batch.prepare(rows,raw,'room',s.policy,s.originalStock))
    end
    local opts={mode='cleanup',resuming=resuming}
    local stale=clone(raw)
    local id=pick(rows).b
    for _,m in ipairs(stale.monsters) do if m.id==id then m.pairIdentity='replaced' end end
    local old=journal():load()
    assert(not Driver.start(prepare(),stale,'room',0,journal(),opts))
    local after=journal():load()
    assert((old and old.gen)==(after and after.gen))
    hit('stale_confirmations')
    return assert(Driver.start(prepare(),raw,'room',0,journal(),opts))
end

local clock,mode=0
local api={snapshot=function() return clone(raw) end,previewSkills=preview,
    current=function() return {screen='parents_and_child',ready=true} end,
    parents=function() return 'child_submitted' end,skills=function() return 'skills_selected' end}
function api.allocate(_,r)
    local i=pair(r)
    assert(not state.paid[i] and not state.sent[i] and r.cost==state.due[i])
    local total=0
    for _,id in ipairs({r.a,r.b}) do
        local m,p=member(id),r.allocation[id]
        assert(p.unspent==m.unspent and p.skills[2].add==0)
        local add=p.skills[1].add
        m.unspent,m.skills[1].points=m.unspent-add,m.skills[1].points+add
        assert(m.unspent>=0)
        total=total+add
    end
    assert(total==state.due[i])
    state.paid[i]=total
    hit('points_assigned',total)
    return true
end
function api.confirm(_,r)
    local i=pair(r)
    if mode=='wait' then return false,'busy',nil,'wait' end
    if state.sent[i] or not state.paid[i] then state.badDispatch=true; return false,'invalid' end
    state.sent[i]=true
    if mode=='unknown' then return false,'interrupted' end
    return true,nil,uid(128+i)
end
local function tick(run,screen,want)
    clock=clock+1
    local status,why=Driver.tick(run,api,1,'room',screen,clock)
    assert(not state.badDispatch and status==want,screen..' expected '..want..', got '..status..' '..tostring(why))
end
local function execute(run,k,interrupt)
    local r=run.job.rows[k]
    local i=pair(r)
    mode=interrupt
    step(('pair %d %s'):format(i,mode or 'complete'))
    if k>1 then tick(run,'parents_and_child','waiting') end
    if state.paid[i] then
        assert(r.resumeSpent and not r.allocation)
        hit('paid_resumes')
    else tick(run,'parents_and_child','points_allocated') end
    if mode=='paid' or mode=='edited' then return end
    tick(run,'parents_and_child','child_submitted')
    tick(run,'skills','skills_selected')
    if mode=='wait' then tick(run,'final_confirm','wait_final'); return end
    if mode=='unknown' then tick(run,'final_confirm','stopped'); assert(state.sent[i]); return end
    tick(run,'final_confirm','submitted')
    local child=parent(uid(128+i),0)
    child.kind,child.level,child.plus,child.skills='C',1,20,preview(r.a,r.b,'C').skills
    for j=#raw.monsters,1,-1 do
        local id=raw.monsters[j].id
        if id==r.a or id==r.b then table.remove(raw.monsters,j) end
    end
    table.insert(raw.monsters,child)
    raw.registered.C,state.born[i]=true,true
    if mode=='receipt' then return end
    tick(run,'outside',k==#run.job.rows and 'done' or 'born')
    hit('verified_births')
end

local n,k=state.n,state.prefix
step(('%d pairs, interrupt %s at %d'):format(n,state.mode,k+1))
if not save then
    if rand(2)==1 then raw.saveKey='slot' end
    for i=1,n do
        local first=rand(25,50)
        local second=100-first-rand(2,19)
        local a,b=parent(uid(2*i-1),first),parent(uid(2*i),second)
        if (first+second+a.unspent+b.unspent)%2==0 then a.unspent=a.unspent-1 end
        -- Both the evolution and its source fit. Spend only enough for
        -- the maximum whole inherited points, accounting for each cap.
        local total=math.min(100,first+a.unspent)+math.min(100,second+b.unspent)
        state.due[i]=2*(total//2)-first-second
        table.insert(raw.monsters,a)
        table.insert(raw.monsters,b)
    end
    step('F6 scan and uncheck')
    local scope=scan({maxPlus=20,thresholds={Ward=n}})
    assert(#scope.rows==n,'initial scan size '..#scope.rows)
    scope.cursor=rand(n)
    state.excluded=pair(scope.base[scope.cursor])
    assert(Scope.change(scope,'toggle') and #scope.rows==n-1)
    local allow={}
    for i=1,n do if i~=state.excluded then allow[i]=true end end
    for j,r in ipairs(scope.rows) do state.order[j]=pair(r) end
    local run=start(scope,allow,false)
    hit('initial_pairs',n-1)
    hit('excluded_pairs')
    for i=1,k do execute(run,i) end
    hit('births_before_restart',k)
    execute(run,k+1,state.mode)
    hit('interrupted_'..state.mode)
    -- The player reserves one unfinished individual for an unrelated goal.
    state.lock=uid(2*state.order[k+2])
    assert(locks():saveMaterials(raw,'OtherGoal',{[state.lock]=true}))
    return state
end

step('F5 after process restart')
hit('restarts')
raw.pairSession='two'
for _,m in ipairs(raw.monsters) do m.pairIdentity='two-'..m.id end
local interrupted=state.order[k+1]
local uncertain=state.mode=='unknown' or state.mode=='edited'
local receipt=state.mode=='receipt'
local done=k+(receipt and 1 or 0)
local held=uncertain and 1 or 0
if state.mode=='edited' then member(uid(2*interrupted)).experience=3000 end
if receipt then hit('receipt_reconciled') end
local favourite,team=state.order[k+3],state.order[k+4]
local f=member(uid(2*favourite))
f.favorite,f.protected=true,true
local teammate=member(uid(2*team))
teammate[pick({'reserve','party'})],teammate.protected=true,true
-- Training one pending parent gives a different optimum on the new scan.
local training=state.order[k+5]
local student=member(uid(2*training-1))
student.experience,student.level,student.unspent=student.experience+100,student.level+1,student.unspent+2
state.due[training]=state.due[training]+2
hit('trained_parents')
-- The new recruit and prior newborns are current stock, but cannot fund
-- another withdrawal from the original batch's talent reserve.
local recruit=parent('ef',50)
table.insert(raw.monsters,recruit)
local original=2*(n-done)
local allow={}
for j=k+1,n-1 do
    if j>k+4 or j==k+1 and not (receipt or uncertain) then allow[state.order[j]]=true end
end
local expected=n-1-done-held-3
local policy={maxPlus=20,minLevel=30,thresholds={Ward=original-expected}}
hit('changed_rules')
local record=assert(journal():inspect(raw,policy))
local reserved=assert(locks():inspect(raw))
assert(reserved.held[state.lock] and reserved.heldCount==1)
hit('manual_locks')
local model,_,ready=History.build(record,raw,db,reserved.held)
assert(not record.foreign and record.completed==done and record.uncertain==held)
assert(record.remainingOriginalStock.Ward==original)
assert(model.metrics[3].value==3 and #ready==expected)
for _,p in ipairs(ready) do assert(allow[pair(p)]) end
if uncertain then assert(record.held[uid(2*interrupted)]); hit('held_pairs') end
hit('protected_pairs',3)
local tooStrict=clone(policy)
tooStrict.thresholds.Ward=original
assert(#assert(journal():inspect(raw,tooStrict)).pairs==0,'new recruits funded recovery')
local foreign=clone(raw)
foreign.monsters[1].kind='Other'
local log=print
print=function() end
local mismatch=assert(journal():inspect(foreign,policy))
print=log
assert(mismatch.foreign and #mismatch.pairs==0)
hit('foreign_roster')

step('F6 restricted recalculation')
local remaining=scan(policy,record)
assert(#remaining.rows==expected,'resume size '..#remaining.rows..' expected '..expected)
local run=start(remaining,allow,true)
for j=1,expected do execute(run,j) end
hit('resumed_pairs',expected)
local finished=assert(journal():inspect(raw,policy))
assert(not finished.foreign and finished.total==n-1 and finished.completed==done+expected)
assert(finished.uncertain==held and not next(finished.spentIds) and #finished.pairs==0)
assert(finished.remainingOriginalStock.Ward==original-2*expected)
if uncertain then
    assert(finished.held[uid(2*interrupted)] and finished.held[uid(2*interrupted-1)])
end
assert(locks():inspect(raw).held[state.lock])
assert(member(f.id).favorite and member(teammate.id).protected)
assert(member('ef') and member(uid(2*state.excluded)))
for i=1,n do
    if state.born[i] then
        assert(state.paid[i]==state.due[i] and state.sent[i])
    elseif i~=interrupted then
        assert(not state.paid[i] and not state.sent[i])
    end
end
return counts
