-- The same DB, ranch and rule edits reach a long-running menu and a fresh scan.
-- Mock only child offers and the game's talent list. F6, filtering and F9 are real.
local scope=require('selection_scope')
local reuse=require('scan_reuse')
local rand=math.random
math.randomseed(scenarioSeed,17)
local function pick(t) return t[rand(#t)] end
local function copy(t)
    if type(t)~='table' then return t end
    local out={}
    for k,v in pairs(t) do out[k]=copy(v) end
    return out
end
local counts={}
local function mark(k,n) counts[k]=(counts[k] or 0)+(n or 1) end
db.species.T={rank='X',innate='plain',name='Target',catalogId=require('species_recipes').species[35][1]}
db.wantedGraph={rules={T={{'P','Q'}}},carriers={},outputs={'T'},rank={T=9,P=2,Q=2,Z=2,D=2}}
local function children(x,y)
    local l,r=lookup[x].kind,lookup[y].kind
    if (l=='P' and r=='Q') or (l=='Q' and r=='P') then return {'P','D','T'} end
    return l==r and {'P','Z'} or {'D','Z'}
end
local list={a,b}
local raw={monsters=list,registered={P=true,Q=true,Z=true},saveKey='slot',pairSession='1',
    nativeRoster=true,pedigree={}}
local settings={minLevel=10,maxPlus=50,protectFavorite=true,protectTeam=true,
    builds={goalD},thresholds={rare=1},wantedSpecies={'T'}}
local function add(kind,level)
    local x=pick({'a','b','c','other','extra'})
    local y=pick({'rare','plain'})
    local m=mon(tostring(#list+1),kind,x,y)
    m.level=level
    m.skills[1].points=rand(0,100)
    m.unspent=rand(0,30)
    m.plus=rand(0,15)
    m.pairIdentity='generation'..m.id
    list[#list+1]=m
    return m
end
a.pairIdentity,b.pairIdentity='one','two'
for i=1,rand(5,9) do add(pick({'P','Q','Z'}),rand(10,70)) end
local cache,room={},'workshop'
local seq={}
local function render(rows)
    local lines={}
    for _,r in ipairs(rows) do
        local ids={r.a,r.b}
        table.sort(ids)
        lines[#lines+1]=table.concat({ids[1],ids[2],r.species,r.buildSlot or '_',r.wantedTarget or '_',
            table.concat(r.skills,','),table.concat(r.skillPoints or {},',')},'/')
    end
    table.sort(lines)
    return table.concat(lines,';')
end
local function scan(cold,interrupt)
    local snap=copy(raw)
    local filter=assert(Search.prepare(snap,copy(settings)))
    lookup=filter.byId
    local idx=cold and assert(require('upgrade_plan').new(db)) or index
    local s=assert(Search.begin(snap,db,idx,children,native,nil,filter))
    s.policy=filter.policy
    s.preparePreview=scope.new
    local hit=Search.reuse(s,cold and {} or cache,room,'same-save')
    local limit=cold and 20000 or rand(1,15)
    for step=1,10000 do
        local done,result=Search.step(s,limit,1)
        assert(done~=nil,result)
        if interrupt and not done then mark('interrupted');return end
        if done then
            if not cold then mark(hit and 'reused' or 'recomputed') end
            return s.preparedScope,snap,filter.policy,hit
        end
    end
    error('search did not terminate')
end
local function review(sc,snap,policy)
    if #sc.rows==0 then return end
    local used={}
    for _,row in ipairs(sc.rows) do
        for _,id in ipairs({row.a,row.b}) do
            local m=sc.scan.byId[id]
            assert(not used[id] and not m.favorite and not m.party and not m.reserve and m.level>=10,id)
            used[id]=true
        end
        if row.wantedTarget then mark('routed') end
        if row.buildSlot then mark('built') end
    end
    local job=assert(B.prepare(sc.rows,snap,room,policy))
    assert(B.confirm(job,snap,room))
    assert(B.recheck(job,snap))
    mark('confirmed')
    local changed=copy(snap)
    for _,m in ipairs(changed.monsters) do
        if m.id==sc.rows[1].a then m.pairIdentity=m.pairIdentity..'-replaced' end
    end
    assert(not B.recheck(job,changed),'stale parent identity accepted')
    mark('stale_rejected')
end
local function compare(label,interrupt)
    seq[#seq+1]=label
    if interrupt then scan(false,true) end
    local live,snap,policy,hit=scan(false)
    local cold=scan(true)
    local function check(stage)
        local a,b=render(live.rows),render(cold.rows)
        assert(a==b,('%s %s (reuse=%s) %s vs %s'):format(table.concat(seq,'-'),stage,tostring(hit),a,b))
        mark('comparisons')
    end
    check('default')
    review(live,snap,policy)
    if #live.base>0 then
        live.cursor=rand(#live.base)
        cold.cursor=live.cursor
        assert(scope.change(live,'toggle'))
        assert(scope.change(cold,'toggle'))
        check('toggle')
        mark('edited')
        assert(scope.change(live,'all'))
        assert(scope.change(cold,'all'))
        check('restore')
    end
end
compare('open')
compare('repeat')
local young=add(pick({'P','Q'}),rand(1,9))
compare('capture',true)
young.level=rand(15,75)
compare('level')
local m=list[rand(3,#list)]
local edits={
    {'party',function() m.party=true end},
    {'reserve',function() m.reserve=true;m.party=false end},
    {'favorite',function() m.favorite=true;m.party=false;m.reserve=false end},
    {'points',function() young.skills[1].points=100;young.unspent=0 end},
    {'reserve_tree',function() settings.thresholds.rare=2 end},
    {'goal',function() settings.builds={goal('D','other','c','rare')} end},
    {'registered',function() raw.registered.T=true end},
    {'identity',function() young.pairIdentity='replacement' end},
}
while #edits>0 do
    local e=table.remove(edits,rand(#edits))
    e[2]()
    compare(e[1],rand(2)==1)
end
m.party,m.favorite,m.reserve=false,false,false
settings.builds,settings.wantedSpecies={},{}
compare('ordinary')
settings.builds,settings.wantedSpecies={goalD},{'T'}
raw.registered.T=nil
compare('reactivate')
reuse.afterTravel(cache)
room='back'
compare('travel')
raw.pairSession='2'
compare('reload')
return counts
