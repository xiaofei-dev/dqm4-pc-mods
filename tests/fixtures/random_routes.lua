-- Only the ranch, native offers, and field display are simulated. Build
-- the oracle from numbered recipe facts, independent of the route graph.
package.path=scripts.."/?.lua;"..package.path
local data=require("species_recipes")
local tasks=require("scout_tasks")
local search=require("pair_search")
local tracker=require("scout_tracker")
local function kind(n) return data.species[n][1] end
local db={species={},skills={t={name="t"},u={name="u"}}}
local four,chains,direct={},{},{}
for _,entry in pairs(data.species) do
    db.species[entry[1]]={name=entry[1],catalogId=entry[1],rank=entry[3]}
end
for _,r in ipairs(data.recipes) do
    if r[6] then
        four[r[1]]={r[3],r[4],r[5],r[6]}
        if data.species[r[1]][3]=="S" then direct[#direct+1]=r[1] end
    end
end
for _,r in ipairs(data.recipes) do
    if r[6] and data.species[r[1]][3]=="X" then
        for i=3,6 do
            if four[r[i]] then chains[#chains+1]={r[1],r[i]} end
        end
    end
end
local function shuffle(list)
    for i=#list,2,-1 do
        local j=roll(1,i)
        list[i],list[j]=list[j],list[i]
    end
    return list
end
local counts={}
local function count(k,n) counts[k]=(counts[k] or 0)+(n or 1) end
local root,mid=table.unpack(chains[roll(1,#chains)])
count("root_"..root)
count("mid_rank_"..data.species[mid][3])
local leaves=shuffle(four[mid])
local others={}
for _,n in ipairs(four[root]) do if n~=mid then others[#others+1]=n end end
shuffle(others)
local minimum=roll(10,50)
local settings={wantedEnabled=true,wantedSpecies={kind(root)},protectTeam=true,protectFavorite=true,
    minLevel=minimum,maxPlus=100,protectMaxPlus=false,wantedIgnoreLimits=true,thresholds={}}
local raw={monsters={},registered={},pedigree={},pairSession="offline"}
local function add(id,n,level,parents)
    local m={id=id,kind=kind(n),level=level or roll(minimum,100),party=false,reserve=false,
        protected=false,favorite=false,plus=0,unspent=0,skills={{id="t",points=0},{id="u",points=0}}}
    raw.monsters[#raw.monsters+1]=m
    raw.registered[m.kind]=true
    raw.pedigree[id]=parents
    return m
end
trace(("root %d via %d, Lv%d, [%s] + [%s]"):format(root,mid,minimum,
    table.concat(leaves,","),table.concat(others,",")))
local function checkDue(items,n,trainee)
    if not n then
        assert(#items==0,"unexpected tasks: "..#items.." "..tostring(items[1] and items[1].kind))
        return
    end
    local item=items[1]
    assert(#items==1 and item.kind==kind(n) and item.count==1,
        ("expected %d x1, got %d tasks, first %s"):format(n,#items,tostring(item and item.kind)))
    if trainee then
        assert(item.mode=="training" and item.uid==trainee.id and item.threshold==minimum,
            "training must follow "..trainee.id)
        count("training_tasks")
    else
        assert(item.mode=="required" and item.mole,"expected one registered DLC ingredient")
        count("catch_tasks")
    end
end
local function field(n,trainee,locks)
    local p=tasks.forecast(raw,db,settings,locks or {})
    local active={}
    for _,id in ipairs(settings.wantedSpecies) do
        if not raw.registered[id] then
            active[id]=true
            assert(p.wantedRoute.goals[id],"missing active goal "..id)
            if db.species[id].rank=="X" then
                assert(p.policy.xGoals[id] and p.policy.treeLocks[id],"missing X protection")
            end
        end
    end
    for id in pairs(p.wantedRoute.goals) do assert(active[id],"stale goal "..id) end
    for id in pairs(p.policy.treeLocks) do assert(active[id],"stale lock "..id) end
    local claims,items={},{}
    for _,group in ipairs(tasks.sections(raw,db,p.wanted,p.wantedRoute,true,claims)) do
        assert(p.wantedRoute.goals[group.portraitKind],"inactive task owner")
        for _,item in ipairs(group.members) do items[#items+1]=item end
    end
    for uid,owner in pairs(claims.owners or {}) do
        assert(active[owner.target] and not (locks and locks[uid]),"invalid claim "..uid)
    end
    assert(not claims.incomplete,"unresolved field recipe")
    checkDue(items,n,trainee)
    count("field_scans")
    return p,claims.owners or {}
end

for i,n in ipairs(others) do add("r"..i,n) end
for i=1,3 do add("p"..i,leaves[i]) end
local missing=leaves[4]
raw.registered[kind(missing)]=true
trace("missing "..missing)
field(missing)
settings.wantedSpecies=shuffle({kind(mid),kind(root)})
field(missing)
local fresh=add("p4",missing,roll(1,minimum-1))
trace("young catch")
field(missing,fresh)
fresh.level=minimum
field()
local flag=({"party","reserve","favorite"})[roll(1,3)]
count("excluded_"..flag)
trace("protect "..flag)
fresh[flag],fresh.protected=true,true
local _,held=field(missing)
assert(not held.p4,"protected ingredient was spent")
fresh[flag],fresh.protected=false,false
_,held=field(missing,nil,{p4=true})
assert(not held.p4,"locked ingredient was spent")
settings.wantedSpecies={kind(root)}
count("target_edits",2)

local function scan(a,b,out)
    trace(("offer %s + %s = %d"):format(a,b,out))
    local function offer(x,y)
        if x==a and y==b or x==b and y==a then return {kind(out)} end
        return {}
    end
    local function skills() return {slots=2,skills={{id="t",points=0},{id="u",points=0}}} end
    local filter=assert(search.prepare(raw,settings))
    local s=assert(search.begin(raw,db,nil,offer,skills,nil,filter))
    s.moleDlc=true
    for _=1,5000 do
        local done,rows=search.step(s,100,0.1)
        assert(done~=nil,rows)
        if done then
            count("workshop_scans")
            local row=rows[1]
            assert(#rows==1 and row.species==kind(out) and offer(row.a,row.b)[1],"missing approved pair")
            assert(row.wantedTarget==kind(root),"lost route")
            if out~=root then assert(row.xRouteGoal==kind(root),"lost X route") end
            assert((not not row.wantedFinal)==(out==root),"incorrect final registration")
            assert(not raw.registered[kind(root)],"preview registered a goal")
            return
        end
    end
    error("workshop search stalled")
end
local function birth(a,b,id,n)
    shuffle(raw.monsters)
    scan(a,b,n)
    local parents={}
    for i=#raw.monsters,1,-1 do
        local m=raw.monsters[i]
        if m.id==a or m.id==b then
            parents[#parents+1]=m.kind
            raw.pedigree[m.id]=nil
            table.remove(raw.monsters,i)
        end
    end
    assert(#parents==2,"reused parent")
    local child=add(id,n,1,parents)
    count("births")
    if n~=root then
        trace("train "..id)
        field(n,child)
        child.level=minimum
        field()
    end
end
birth("p1","p2","i1",leaves[roll(1,2)])
birth("p3","p4","i2",leaves[roll(3,4)])
birth("i1","i2","mid",mid)
birth("r1","r2","o1",others[roll(1,2)])
birth("r3","mid","o2",others[3])
birth("o1","o2","final",root)
local p=field()
assert(not p.wanted[1] and not next(p.policy.xGoals) and not next(p.policy.treeLocks),"stale X lock")
count("completed_chains")

-- An equivalent existing adult should avoid a training task, even when
-- the younger sibling sorts first by UID. S goals lack automatic X pins.
local target=direct[roll(1,#direct)]
local a,b,c,d=table.unpack(shuffle(four[target]))
trace(("duplicate lineage %d [%d,%d] + [%d,%d]"):format(target,a,b,c,d))
settings.wantedSpecies={kind(target)}
raw={monsters={},registered={},pedigree={},pairSession="offline"}
for _,n in ipairs({a,b,c,d}) do raw.registered[kind(n)]=true end
local young=add("a",a,roll(1,minimum-1),{kind(a),kind(b)})
local adult=add("z",a,minimum,{kind(b),kind(a)})
add("other",c,minimum,{kind(c),kind(d)})
local _,owners=field()
assert(owners.z and owners.other and not owners.a,"failed to use adult carrier")
adult[flag],adult.protected=true,true
field(a,young)
count("duplicate_carriers")

-- Without the DLC the intermediate expands into a potentially long list.
-- Simulate actual field ticks. Returning this protected copy must collapse
-- the whole shopping list, then training it must retire the last task.
trace("field refresh without DLC via "..mid)
settings.wantedSpecies={kind(root)}
raw={monsters={},registered={},pedigree={},pairSession="field"}
for i,n in ipairs(others) do add("r"..i,n) end
local returned=add("back",mid,roll(1,minimum-1))
returned[flag],returned.protected=true,true
local display,reads,now=nil,0,0
local prefs={read=function() return settings end}
local locks={inspect=function() return {held={}} end}
local owner={IsValid=function() return true end}
package.loaded.UEHelpers={GetPlayerController=function() return owner end}
package.loaded.game_language={inField=function() return true end}
package.loaded.scout_overlay={
    show=function(_,model) display=model;return true end,
    close=function() display=nil end}
package.loaded.roster={
    taskSnapshot=function()
        reads=reads+1
        return raw
    end,
    scoutSnapshot=function(watch)
        local live={monsters={},registered=raw.registered,pairSession=raw.pairSession}
        for i,m in ipairs(raw.monsters) do
            live.monsters[i]={id=m.id,kind=m.kind,party=m.party,reserve=m.reserve,
                favorite=m.favorite,level=watch[m.id] and m.level}
        end
        return live
    end}
os.time=function() return now end
local function tick()
    now=now+1
    tracker.tick(true,false,function() return false end,error,"right",prefs,locks,locks)
    count("field_ticks")
end
assert(tracker.command("refresh",true,prefs,locks,locks,db,false,function() end))
tick()
local total=0
for _,row in ipairs(assert(display and display.items,"missing initial deep catch tasks")) do
    assert(row.kind~=kind(mid) and not row.mole and row.count>0,"unavailable DLC shortcut")
    total=total+row.count
end
assert(reads==1 and total>=4 and total<=100,"invalid initial list: "..total)
count("deep_catches",total)
if display.note then count("deferred_batches") end
returned[flag],returned.protected=false,false
tick()
checkDue(assert(display and display.items,"missing returned parent"),mid,returned)
returned.level=minimum
for _=1,3 do tick() end
assert(not display and reads==2,"expected one refresh and no stale tasks")
count("automatic_replans")
return counts
