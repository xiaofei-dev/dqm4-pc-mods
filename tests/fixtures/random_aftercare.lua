-- Exercise the real full and field snapshot parsers, member proofs, points
-- requests and inventory codes. The fake DLL owns a separate live bank. No
-- write to a Lua snapshot can change the next native read.
local bridge=require("roster")
local training=require("training_items")
local archive=require("completed_store")
local view=require("completed_view")
local favorite=require("build_favorites")
local prefs=require("synthesis_settings")
local rand=math.random
local function pick(a) return a[rand(#a)] end
local function shuffled(a)
    for i=#a,2,-1 do local j=rand(i); a[i],a[j]=a[j],a[i] end
    return a
end
local function hex(s) return (s:gsub(".",function(c) return ("%02x"):format(c:byte()) end)) end
local function bit(x) return x and 1 or 0 end
local function row(m)
    local a={"M",m.id,"44",m.xp,m.plus,m.sp,bit(m.favorite),bit(m.party),bit(m.reserve),"",m.level}
    for _,k in ipairs(m.talents) do a[#a+1]=hex(k)..":"..m.points[k] end
    return table.concat(a,"\t").."\n"
end
local function snapshot(bank,field)
    local wire={field and "SCOUT3\n" or "ROSTER2\n"}
    for _,id in ipairs(bank.order) do
        local m=bank[id]
        if field then
            wire[#wire+1]=table.concat({"M",id,"44","-",bit(m.favorite),bit(m.party),bit(m.reserve)},"\t").."\n"
        else
            wire[#wire+1]=row(m)
            wire[#wire+1]="I\t"..id.."\t"..m.generation.."\n"
            wire[#wire+1]="B\t"..id.."\t"..m.size.."\t"..m.nature.."\t6\t44\t51\t44\t50\t51\t5a\n"
            wire[#wire+1]="V\t"..id.."\t"..table.concat(m.stats,"\t").."\n"
        end
    end
    wire[#wire+1]="K\t44\nS\t"..bank.session.."\n"
    return table.concat(wire)
end

local native={}
package.loadlib=function(_,name)
    return function(request) return native[name](request) end
end
local function adapter(bank,hit)
    native.roster_snapshot=function() return snapshot(bank,false) end
    native.roster_scout_snapshot=function() return snapshot(bank,true) end
    local function verify(request)
        local id=request:match("^%x+\t%x+\tM\t(%x+)\t")
        local m=assert(bank[id],"invalid individual proof")
        local proof=bank.session.."\t"..m.generation.."\t"..row(m)
        assert(request:sub(1,#proof)==proof,"outdated native proof for "..id)
        return m,request:sub(#proof+1)
    end
    function native.roster_favorite_build(request)
        local m,tail=verify(request)
        assert(not m.favorite and tail=="")
        m.favorite=true
        hit("favorites")
        return true
    end
    function native.roster_training_items(request)
        local _,tail=verify(request)
        assert(tail=="")
        local wire={bit(bank.postgame)}
        for i=41,70 do if i~=48 then wire[#wire+1]=bank.stock[i] or 0 end end
        return table.concat(wire,"\t")
    end
    function native.roster_use_training_item(request)
        local m,tail=verify(request)
        local code,expected=tail:match("^(%d+)\t(%d+)$")
        code,expected=tonumber(code),tonumber(expected)
        bank.calls=bank.calls+1
        assert(m.id==bank.authorized,"wrong recipient "..m.id.." for item "..code)
        assert((bank.stock[code] or 0)>0)
        if code==69 or code==70 then
            assert(expected==bit(m.size=="L") and expected~=code-69 and not m.party and not m.reserve)
            m.size=code==69 and "S" or "L"
            m.generation=m.generation+1
        elseif code==56 or code==62 then
            assert(m.nature~=code-56 and m.nature==expected)
            m.nature=code-56
            m.generation=m.generation+1
        elseif code==47 or code==55 then
            assert(m.sp==expected)
            m.sp=m.sp+(code==47 and 3 or 10)
        else
            local i=(code-41)%8+1
            assert(m.stats[i]==expected)
            m.stats[i]=m.stats[i]+(code<47 and 3 or 10)
        end
        bank.stock[code]=bank.stock[code]-1
        hit("item_debits")
        return "ok"
    end
    function native.roster_completed_points(request)
        local m,tail=verify(request)
        assert(m.id==bank.authorized and m.sp>0 and m.favorite)
        local id,sp,rows=tail:match("^(%x+),(%d+),(.+)$")
        assert(id==m.id and tonumber(sp)==m.sp)
        local count=0
        for k,old,add in (rows..","):gmatch("(%x+),(%d+),(%d+),") do
            count=count+1
            local skill=m.goal.skills[count]
            assert(k==hex(skill) and tonumber(old)==m.points[skill])
            assert(tonumber(add)==math.min(m.sp,100-m.points[skill]))
            m.points[skill],m.sp=m.points[skill]+tonumber(add),m.sp-tonumber(add)
        end
        assert(count==3)
        hit("point_writes")
        return true
    end
end

local function run(seed,path)
    math.randomseed(seed,0x4146)
    local counts={}
    local function hit(k) counts[k]=(counts[k] or 0)+1 end
    local saved=prefs.open(path)
    local store=assert(archive.open(path))
    local bank={session="12",save="A",postgame=true,stock={[62]=4,[69]=3,[70]=3},calls=0,
        order=shuffled({"11","22","33","44"})}
    local builds={}
    local slots=shuffled({1,2,3,4})
    local firstSize=pick({"S","L"})
    for i,id in ipairs({"11","22","33","44"}) do
        local skills={"a","b",i==2 and "other" or i==3 and "plain" or "c"}
        local target={species="D",size=i==1 and firstSize or firstSize=="S" and "L" or "S",
            focus=6,skills=shuffled({table.unpack(skills)})}
        local m={id=id,generation=10*i,xp=rand(100,10000),plus=i==4 and 69 or 70,
            level=rand(35,100),sp=rand(20,140),talents=shuffled(skills),points={},stats={},
            size=target.size=="S" and "L" or "S",nature=pick({0,2,3,8,10,11}),goal=target}
        for _,k in ipairs(m.talents) do m.points[k]=rand(0,40) end
        for j=1,6 do m.stats[j]=rand(10,50) end
        bank[id]=m
        if i<=2 then builds[slots[i]]=target end
    end
    local a,b=bank["11"],bank["22"]
    adapter(bank,hit)
    bridge.bindCompleted(function(raw)
        raw.saveKey=bank.save
        return store:bind(raw)
    end)
    local function read(field)
        local raw=assert((field and bridge.taskSnapshot or bridge.snapshot)())
        assert(store.raw==raw)
        return raw
    end
    local function unit(raw,id) return assert(training.member(raw,id)) end
    local function auto(raw,options,id,reader)
        return training.train(raw,store,db,options,nil,id,reader or function() return read(false) end)
    end
    phase="twins archived and comparison switched"
    local settings=assert(saved:setBuilds(builds,0,db))
    local policy=prefs.policy(settings,db,index,{})
    local raw=read(false)
    assert(favorite.refresh(raw,policy,db,nil,store))
    assert(settings.buildSeedMode=="best" and not counts.favorites)
    -- Recreate two weak graduates from a save that ignored seed estimates.
    -- Turning the estimate back on must preserve both identities.
    settings=assert(saved:setSeedMode("ignore",settings.generation))
    assert(favorite.refresh(raw,prefs.policy(settings,db,index,{}),db,nil,store))
    assert(counts.favorites==2)
    settings=assert(saved:setSeedMode("best",settings.generation))
    assert(favorite.refresh(raw,prefs.policy(settings,db,index,{}),db,nil,store))
    assert(favorite.manual(raw,unit(raw,"33"),nil,store))
    assert(not unit(raw,"44").completed and counts.favorites==3)
    local token=unit(raw,a.id).completionToken
    assert(token and token~=unit(raw,b.id).completionToken)
    assert(store.records[a.id].build.size==a.goal.size and store.records[b.id].build.size==b.goal.size)
    hit("archived_twins")
    assert(view.change(store,raw,store.records,unit(raw,a.id),"completedNext",db,builds))
    local choice=assert(store.records[a.id].choice)
    store=assert(archive.open(path))
    raw=read(true)
    assert(store.records[a.id].choice==choice and not store.records[b.id].choice)
    assert(unit(raw,a.id).completionToken==token and not raw.nativeRoster and raw.itemRoster)
    hit("comparison_change")

    phase="manual item and stale stock checks"
    local stat=rand(7)
    local large=rand(2)==1
    local code=(large and 48 or 40)+stat
    local key=stat==7 and (large and "superSkill" or "skill") or (large and "super" or "seed")..stat
    bank.stock[code]=rand(2,6)
    bank.authorized=a.id
    local function sheet(raw)
        local m=unit(raw,a.id)
        local ctx={id=a.id,before=raw,bag=assert(bridge.items(raw,m))}
        local model=training.model(m,db,ctx.bag,ctx,key)
        assert(model.selectedId==key and model.itemTarget==a.id and ctx.keys[key])
        return ctx
    end
    local ctx=sheet(raw)
    local function rejected(expected)
        local count=bank.calls
        local ok,why=training.use(ctx,read(true),key)
        assert(not ok and why==expected and bank.calls==count,"unexpected manual request "..tostring(why))
    end
    bank.stock[code]=bank.stock[code]-1
    rejected("stockChanged")
    hit("changed_stock")
    ctx=sheet(read(true))
    a.generation=a.generation+1
    rejected("stale")
    hit("stale_identity")
    ctx=sheet(read(true))
    bank.save,bank.session="B","13"
    rejected("stale")
    assert(not next(store.records))
    hit("save_switch")
    bank.save,bank.session="A","14"
    ctx=sheet(read(true))
    local used,why,before=training.use(ctx,read(true),key)
    assert(used and bank.calls==1,why)
    raw=read(true)
    local stock=ctx.bag[key]
    local remaining=assert(bridge.items(raw,unit(raw,a.id)))[key]
    assert(remaining==stock-1 and training.receipt(before,unit(raw,a.id),key,stock,remaining))
    assert(not training.receipt(before,unit(raw,b.id),key,stock,remaining))
    assert(not training.receipt(before,unit(raw,a.id),key,stock,remaining-1))
    local replacement=unit(read(true),a.id)
    replacement.pairIdentity=replacement.pairIdentity.."0"
    assert(not training.receipt(before,replacement,key,stock,remaining),"replacement was credited with the item")
    hit("stale_receipt")
    rejected("stale")
    hit("manual_item")

    phase="rebuild suspends training on its individual"
    local rework=assert(R.copy(builds))
    rework[slots[1]].rework=token
    rework[slots[1]].redo={[token]=true}
    settings=assert(saved:setBuilds(rework,settings.generation,db))
    raw=read(false)
    local held=unit(raw,a.id)
    assert(not view.change(store,raw,store.records,held,"completedRemove",db,rework))
    assert(auto(raw,settings,a.id) and not counts.point_writes and bank.calls==1)
    hit("rework_hold")

    phase="interrupted automatic size and points"
    local edited={[slots[2]]=builds[slots[2]]}
    settings=assert(saved:setBuilds(edited,settings.generation,db))
    local function sizeCode(m) return m.goal.size=="S" and 69 or 70 end
    local stopped,reason=auto(read(false),settings,a.id,function()
        if seed%2==0 then return nil end
        bank.save,bank.session="B","15"
        return read(false)
    end)
    assert(not stopped and reason=="stale" and bank.calls==2 and counts.point_writes==1)
    assert(a.sp==0 and a.size==a.goal.size and a.nature~=6 and bank.stock[sizeCode(a)]==2)
    hit("interrupted_auto")
    bank.save,bank.session="A","16"
    store=assert(archive.open(path))

    phase="unrelated pending individual replaced during first book"
    -- The original list is sorted by UID. Only the first member's generation
    -- may change while a verified automatic use is being read back.
    settings.buildAutoPoints=false
    local changed=false
    local success,reason=auto(read(false),settings,nil,function()
        if not changed then b.generation=b.generation+1; changed=true end
        return read(false)
    end)
    assert(changed and not success and reason=="stale","old queue continued after member replacement")
    assert(bank.calls==3 and counts.point_writes==1 and bank.stock[62]==3)
    assert(a.nature==6 and b.nature~=6 and b.size~=b.goal.size)
    hit("queue_revalidation")

    phase="fresh retry after partial completion"
    assert(auto(read(true),settings,a.id))
    assert(bank.calls==3 and bank.stock[sizeCode(a)]==2)
    hit("retry_without_replay")
    settings=assert(saved:read())
    bank.authorized=b.id
    b.party=seed%2==0
    b.reserve=not b.party
    bank.postgame=false
    bank.stock[62]=0
    assert(auto(read(false),settings,nil))
    assert(bank.calls==3 and counts.point_writes==2 and b.sp==0)
    assert(unit(store.raw,b.id).trainingNotice)
    assert(auto(read(false),settings,nil))
    assert(bank.calls==3 and unit(store.raw,b.id).trainingNotice)
    b.party,b.reserve=false,false
    bank.stock[62]=2
    assert(auto(read(false),settings,nil))
    assert(bank.calls==5 and b.nature==6 and b.size==b.goal.size)
    bank.postgame=true
    assert(bank.stock[sizeCode(b)]==2 and bank.stock[62]==1)
    assert(auto(read(false),settings,nil) and bank.calls==5 and counts.point_writes==2)
    assert(bank["33"].sp>0 and bank["33"].nature~=6)
    hit("retry_without_replay")

    phase="manual adjustments and uninterrupted two-member queue"
    -- Both a book and a size change legitimately advance the generation.
    -- A fresh rescan can still apply each archived target once in UID order.
    bank.stock[56]=1
    local sizeTarget=pick({a.id,b.id})
    for _,m in ipairs(shuffled({a,b})) do
        bank.authorized=m.id
        local item=m.id==sizeTarget and (m.size=="L" and "S" or "L") or "普通"
        local old=read(true)
        local target=unit(old,m.id)
        local sheet={id=m.id,before=old,bag=assert(bridge.items(old,target))}
        training.model(target,db,sheet.bag,sheet,item)
        local ok,msg,proof=training.use(sheet,read(true),item)
        assert(ok,msg)
        local current=read(true)
        local updated=unit(current,m.id)
        local left=assert(bridge.items(current,updated))[item]
        assert(target.pairIdentity~=updated.pairIdentity and target.completionToken==updated.completionToken)
        assert(training.receipt(proof,updated,item,sheet.bag[item],left))
        updated.completionToken=unit(current,"33").completionToken
        assert(not training.receipt(proof,updated,item,sheet.bag[item],left))
        hit("manual_adjustment")
    end
    bank.authorized=a.id
    assert(auto(read(false),settings,nil,function()
        bank.authorized=b.id
        return read(false)
    end))
    assert(bank.calls==9 and counts.point_writes==2 and bank.stock[62]==0)
    assert(a.size==a.goal.size and b.size==b.goal.size and a.nature==6 and b.nature==6)
    hit("uninterrupted_queue")

    phase="protect current UIDs after full rescan"
    store=assert(archive.open(path))
    raw=read(false)
    assert(store.records[a.id].choice==choice and unit(raw,a.id).completionToken==token)
    local scan=assert(Search.prepare(raw,{minLevel=10,maxPlus=100,protectMaxPlus=false,
        protectFavorite=false,protectTeam=false,builds={}}))
    assert(#scan.eligible==1 and scan.eligible[1].id=="44")
    for _,id in ipairs({"11","22","33"}) do
        assert(not S.eligible(unit(raw,id),S.routePolicy(scan.policy)))
    end
    hit("protected_rescan")

    return counts
end
return run
