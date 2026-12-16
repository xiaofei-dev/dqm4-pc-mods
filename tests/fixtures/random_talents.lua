-- Independent accounting for one four-step upgrade family and two single trees.
math.randomseed(scenarioSeed,0x5350)
local rand=math.random
local function pick(t) return t[rand(#t)] end
local function sample(t,n)
    local pool,out={table.unpack(t)},{}
    for _=1,math.min(n,#pool) do out[#out+1]=table.remove(pool,rand(#pool)) end
    return out
end
qaCounts={}
local trace={}
local function hit(k) qaCounts[k]=(qaCounts[k] or 0)+1 end
local function log(k) trace[#trace+1]=k end
local keys={'m4','rare','extra'}
local function zero() return {m4=0,rare=0,extra=0} end
local function credit(count,id)
    if id:match('^m[1234]$') then id='m4' end
    if count[id] then count[id]=count[id]+1 end
end
local function tally(list)
    local count=zero()
    for _,m in ipairs(list) do
        for _,s in ipairs(m.skills) do credit(count,s.id) end
    end
    return count
end
local function loss(a,b,skills)
    local debit,refund=tally({a,b}),zero()
    local ids={}
    for _,id in ipairs(skills) do
        assert(not ids[id],'duplicate child talent slot')
        ids[id]=true
        credit(refund,id)
    end
    for _,k in ipairs(keys) do debit[k]=math.max(0,debit[k]-refund[k]) end
    return debit
end
local raw,by=snapshot(),{}
local function add()
    local skills=sample({'m1','m2','m3','m4','rare','extra','other'},rand(1,3))
    local a=mon('u'..(#raw.monsters+1),table.unpack(skills))
    raw.monsters[#raw.monsters+1],by[a.id]=a,a
    return a
end
for i=1,rand(5,11) do
    local a=add()
    if i>2 then
        local flag=rand(6)
        if flag==1 then a.completed=true
        elseif flag==2 then a.protected,a.favorite=true,true
        elseif flag==3 then a.level=rand(1,29) end
    end
end
local function children() return {'C'} end
local function native(a,b)
    local seen,offer={plain=true},{{id='plain',points=0}}
    for _,uid in ipairs({a,b}) do
        for _,s in ipairs(by[uid].skills) do
            if not seen[s.id] then
                offer[#offer+1]={id=s.id,points=0}
                seen[s.id]=true
            end
        end
    end
    return {slots=math.min(3,#offer),skills=offer}
end
local floors={m4=rand(1,6),rare=rand(1,3),extra=rand(1,3)}
local function budget()
    local count=tally(raw.monsters)
    for _,k in ipairs(keys) do count[k]=math.max(0,count[k]-floors[k]) end
    return count
end
local function audit(rows,filter)
    local used,remaining={},budget()
    for _,r in ipairs(rows) do
        for _,id in ipairs({r.a,r.b}) do
            local a=assert(by[id])
            assert(not used[id] and not a.completed and not a.favorite and a.level>=30,'ineligible parent '..id)
            used[id]=true
        end
        local offer=native(r.a,r.b)
        assert(#r.skills>0 and #r.skills<=offer.slots,'bad slot count')
        local legal={}
        for _,sk in ipairs(offer.skills) do legal[sk.id]=true end
        for _,id in ipairs(r.skills) do assert(legal[id],'unavailable talent '..id) end
        local spent=loss(by[r.a],by[r.b],r.skills)
        for _,k in ipairs(keys) do
            remaining[k]=remaining[k]-spent[k]
            assert(remaining[k]>=0,'reserve overdraw '..k)
        end
        hit('reviewed_pairs')
    end
    if #rows>0 then
        local job=assert(B.prepare(rows,raw,'room',filter.policy))
        assert(B.confirm(job,raw,'room'))
        assert(B.recheck(job,raw))
        hit('confirmed')
    else hit('empty') end
end
local cache={}
local _,index=rules()
local function scan(expectHit)
    local p=rules(floors.m4)
    p.protectFavorite,p.protectTeam=true,true
    p.thresholds.rare,p.thresholds.extra=floors.rare,floors.extra
    local expected=budget()
    local quota=Q.budget(Q.stock(raw.monsters),p)
    for _,k in ipairs(keys) do assert(quota[k]==expected[k],k) end
    local a,b=raw.monsters[1],raw.monsters[2]
    local pool={}
    for _,s in ipairs(native(a.id,b.id).skills) do pool[#pool+1]=s.id end
    for _=1,5 do
        local skills=sample(pool,rand(1,3))
        local spent,legal=loss(a,b,skills),true
        for _,k in ipairs(keys) do if spent[k]>expected[k] then legal=false end end
        local accepted=Q.pair(a,b,p,quota,false,skills)
        assert(not not accepted==legal,'policy disagrees with independent budget '..table.concat(skills,','))
        hit(legal and 'allow' or 'deny')
        for _,k in ipairs(keys) do assert(quota[k]==expected[k],'read debited '..k) end
    end
    local filter=assert(Search.prepare(raw,p))
    local s=assert(Search.begin(raw,db,index,children,native,nil,filter))
    s.preparePreview=require('selection_scope').new
    local reused=Search.reuse(s,cache,'room')
    if expectHit~=nil then assert(expectHit==not not reused,'unexpected cache status') end
    hit(reused and 'reuse' or 'rescan')
    local done,rows
    for _=1,500 do
        done,rows=Search.step(s,rand(1,10),1)
        assert(done~=nil,rows)
        if done then break end
    end
    assert(done,'scan did not terminate')
    audit(rows,filter)
    local subset,requested={},{}
    for _,r in ipairs(rows) do
        if rand(3)>1 then
            subset[#subset+1]=r
            requested[r.a]=r.b
        end
    end
    if #subset>0 then
        -- Dropping a pair can remove a required source of a final talent.
        -- Account for held rows and never allow a new or unchecked pair.
        local checked,held=Search.subset(s,subset)
        assert(checked,held)
        assert(#checked+held==#subset,'held count disagrees with preview')
        if held>0 then hit('subset_held') end
        for _,r in ipairs(checked) do assert(requested[r.a]==r.b,'unrequested pair') end
        audit(checked,filter)
        hit('subset')
    end
    return #rows
end
local ok,err=xpcall(function()
    log('initial')
    local before=scan(false)
    log('unchanged')
    assert(scan(true)==before,'cached result changed')
    for _=1,rand(3,6) do
        local op=pick({'capture','complete','favorite','floor','train','replace'})
        local a=raw.monsters[rand(3,#raw.monsters)]
        log(op..' '..a.id)
        if op=='capture' then add()
        elseif op=='complete' then a.completed=not a.completed
        elseif op=='favorite' then a.favorite=not a.favorite; a.protected=a.favorite
        elseif op=='train' then a.level=rand(10,100)
        elseif op=='floor' then local k=pick(keys); floors[k]=floors[k]%5+1
        elseif op=='replace' then a.skills=mon('tmp',pick({'m3','rare','extra'})).skills end
        hit(op)
        scan()
    end
end,debug.traceback)
assert(ok,table.concat(trace,' > ')..'\n'..tostring(err))
