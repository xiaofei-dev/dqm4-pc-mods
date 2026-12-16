-- Use two real recipes with exactly one shared species. The other inputs
-- are fully stocked. This makes the required number of individuals known
-- independently of the HUD and the cold field planner.
package.path=scripts.."/?.lua;"..package.path
local data=require("species_recipes")
local tracker=require("scout_tracker")
local tasks=require("scout_tasks")
local function kind(n) return data.species[n][1] end
local function pick(list) return list[roll(1,#list)] end
local function clone(t)
    if type(t)~="table" then return t end
    local copy={}
    for k,v in pairs(t) do copy[k]=clone(v) end
    return copy
end
local counts={}
local function count(k,n) counts[k]=(counts[k] or 0)+(n or 1) end
local db={species={},skills={}}
for _,entry in pairs(data.species) do
    db.species[entry[1]]={name=entry[1],catalogId=entry[1],rank=entry[3]}
end
local x,s,shared=table.unpack(pick({
    {380,530,552},{395,572,573},{486,35,331},{486,520,469},
    {534,469,551},{534,481,533},{576,493,120}}))
local inactive=575
local meeting=kind(shared)
local minimum=roll(10,49)
local goals=roll(0,1)==0 and {kind(x),kind(inactive),kind(s)} or {kind(s),kind(x),kind(inactive)}
local settings={wantedEnabled=true,wantedSpecies=goals,minLevel=minimum,maxPlus=100,protectMaxPlus=false,
    protectTeam=true,protectFavorite=true,wantedIgnoreLimits=true,thresholds={},generation=1}
local raw={pairSession="slotA",registered={[kind(inactive)]=true},monsters={},pedigree={}}
local locks={}
local function set(m,flag)
    m.party,m.reserve,m.favorite=flag=="party",flag=="reserve",flag=="favorite"
    m.protected=m.party or m.reserve or m.favorite
end
local function add(n,level,flag)
    local id=("%x"):format(#raw.monsters+1)
    local m={kind=kind(n),id=id,level=level or roll(minimum,100),plus=0,unspent=0,
        skills={{id="t",points=0}}}
    raw.registered[m.kind]=true
    set(m,flag)
    raw.monsters[#raw.monsters+1]=m
    return m
end
for _,r in ipairs(data.recipes) do
    if r[1]==x or r[1]==s then
        for i=3,#r do if r[i]~=shared then add(r[i]) end end
    end
end
local young=add(shared,roll(1,minimum-2))
local flag=pick({"party","reserve","favorite"})
local adult=add(shared,roll(minimum+1,99),flag)
local held=add(shared,100)
locks[held.id]=true
step(("X%d S%d share %d, Lv%d, %s"):format(x,s,shared,minimum,flag))

-- Every native call returns a separate snapshot. The lightweight poll
-- only supplies levels for individuals already requested by the tracker.
local display,now,hidden=nil,0,false
local prefs={read=function() return clone(settings) end}
local reserve={inspect=function() return {held=clone(locks)} end}
local journal={inspect=function() return {held={}} end}
local owner={IsValid=function() return true end}
package.loaded.UEHelpers={GetPlayerController=function() return owner end}
package.loaded.game_language={inField=function() return true end}
package.loaded.catalog={speciesOnly=function() return db end}
package.loaded.scout_overlay={
    show=function(_,model) display=model;return true end,
    close=function() display=nil end}
package.loaded.roster={
    taskSnapshot=function() count("full_reads");return clone(raw) end,
    scoutSnapshot=function(watch)
        count("light_reads")
        local live={pairSession=raw.pairSession,registered=clone(raw.registered),monsters={}}
        for i,m in ipairs(raw.monsters) do
            live.monsters[i]={id=m.id,kind=m.kind,party=m.party,reserve=m.reserve,favorite=m.favorite,
                level=watch[m.id] and m.level}
        end
        return live
    end}
os.time=function() return now end
local function tick()
    now=now+1
    tracker.tick(true,true,function() return hidden end,error,"right",prefs,reserve,journal)
end
local function refresh()
    assert(tracker.command("refresh",true,prefs,reserve,journal,db,true,function() end))
    count("refreshes")
end

-- Compare obligations, allowing equal-cost training choices in the HUD.
-- The UID still has to be an eligible, under-level member of this roster.
local function obligations(items)
    local need,training,seen=0,0,{}
    for _,r in ipairs(items) do
        assert(r.kind==meeting and r.count>0,"unexpected task "..r.kind)
        if r.mode=="training" then
            local m
            for _,v in ipairs(raw.monsters) do if v.id==r.uid then m=v end end
            assert(m and m.kind==meeting and not m.protected and not locks[r.uid] and not seen[r.uid]
                and m.level<minimum and r.threshold==minimum and r.count==1,"invalid trainee "..r.uid)
            seen[r.uid]=true
            training=training+1
        else
            assert(r.mode=="required" and r.mole,"invalid catch")
            need=need+r.count
        end
    end
    return ("%d catch, %d train"):format(need,training)
end
local function check(label,stockOnly)
    step(label)
    -- Let a just-acquired UID enter the watch list and temporary F6
    -- notices expire. Never perform an implicit refresh in the oracle.
    for _=1,4 do tick() end
    local demand,ready,juveniles=0,0,0
    for _,id in ipairs(settings.wantedSpecies) do
        if not raw.registered[id] then demand=demand+1 end
    end
    for _,m in ipairs(raw.monsters) do
        if m.kind==meeting and not m.protected and not locks[m.id] then
            if m.level>=minimum then ready=ready+1 else juveniles=juveniles+1 end
        end
    end
    local gap=math.max(0,demand-ready)
    local expected=("%d catch, %d train"):format(math.max(0,gap-juveniles),math.min(gap,juveniles))
    if not stockOnly then
        local p,model=tasks.read(prefs,reserve,journal,db,true,nil,nil,clone(raw))
        local rows={}
        if p then
            assert(#p.search.wanted==demand and not model.scoutClaims.incomplete)
            for uid in pairs(model.scoutClaims.owners or {}) do assert(not locks[uid],"spent held copy") end
            for _,group in ipairs(model.routeNotice.sections) do
                for _,r in ipairs(group.members) do rows[#rows+1]=r end
            end
        else assert(demand==0) end
        local cold=obligations(rows)
        assert(cold==expected,"cold planner "..cold.." vs stock "..expected)
        count("cold_checks")
    end
    local hot=obligations(display and display.items or {})
    assert(hot==expected,"HUD "..hot.." vs expected "..expected)
    count("hud_comparisons")
    local reads=counts.full_reads
    tick()
    assert(reads==counts.full_reads,"full rescan on idle tick")
end
refresh()
check("mixed goals and held copy")
count("mixed_goals")
count("held_inputs")
local caught=add(shared,roll(1,minimum-1))
add(3)
check("two captures",true)
count("captures",2)
caught.level=minimum
check("trained catch",true)
count("trained")
set(adult)
check("protected adult returns")
count("protected_returns")
set(caught,"party")
set(adult,"reserve")
check("both adults in team")
count("team_swaps")
set(caught)
set(adult)
set(young,"favorite")
check("team clears and favorite changes",true)
count("team_swaps")
set(young)
set(caught,"reserve")
set(adult,"favorite")
refresh()
check("explicit refresh",true)
settings.wantedSpecies={kind(inactive),kind(x)}
settings.generation=settings.generation+1
tracker.invalidate()
check("remove S",true)
count("goal_edits")
locks[held.id]=nil
refresh()
check("release held adult")
settings.wantedSpecies=goals
settings.generation=settings.generation+1
tracker.invalidate()
check("restore S")
count("goal_edits")
raw.pairSession="slotB"
raw.registered[kind(x)]=true
set(held,"favorite")
set(young,"party")
tick()
assert(not display,"stale HUD on save change")
check("same IDs in another save")
count("save_changes")

-- Train the younger, unassigned copy through a team swap while the
-- overlay is covered. No tracker sample occurs in the middle of this burst.
set(young)
local spare=add(shared,1)
count("captures")
refresh()
check("two juveniles, one slot")
hidden=true
tick()
assert(not display,"HUD should hide under the Hub")
set(spare,"party")
spare.level=minimum
set(spare)
hidden=false
check("unassigned copy reaches the minimum")
count("trained")

-- Vary the order and spacing of player actions without forcing a new
-- roster read. One adult is enough for the remaining S goal in this save.
local pool={young,adult,held,caught,spare}
for burst=1,8 do
    local changes={}
    for _=1,roll(2,5) do
        local m=pick(pool)
        local action=pick({"party","reserve","favorite","return","return","train","catch"})
        if action=="train" then
            m.level=math.max(m.level,roll(minimum,100))
        elseif action=="catch" then
            m=add(shared,roll(1,minimum+5))
            pool[#pool+1]=m
            count("captures")
        else
            local occupied=0
            for _,v in ipairs(pool) do if v[action] then occupied=occupied+1 end end
            if occupied>=4 and action~="favorite" then action="return" end
            set(m,action)
        end
        changes[#changes+1]=action.."/"..m.id.."/"..m.level
        if roll(1,4)==1 then tick() end
    end
    check(table.concat(changes,","),burst~=8)
    count("bursts")
end

-- A spare that only matches the species cannot replace a four-parent
-- lineage. Its arrival must not release or retrain the wrong individual.
if roll(1,3)==1 then
    step("switch to S433, unmatched adult, then matching adult")
    settings.wantedSpecies={kind(433)}
    settings.generation=settings.generation+1
    local left=add(270,minimum-1)
    local right=add(429)
    local alternative=add(270,minimum,"favorite")
    raw.pedigree[left.id]={kind(270),kind(332)}
    raw.pedigree[alternative.id]={kind(332),kind(270)}
    raw.pedigree[right.id]={kind(429),kind(561)}
    raw.registered[kind(332)],raw.registered[kind(561)]=true,true
    tracker.invalidate()
    tick()
    local wrong=add(270,minimum)
    for _=1,3 do tick() end
    assert(display and #display.items==1 and display.items[1].uid==left.id,"lost lineage requirement")
    local reads=counts.full_reads
    for _=1,4 do tick() end
    assert(counts.full_reads==reads,"unchanged incorrect pedigree caused repeated scans")
    if roll(1,2)==1 then
        set(wrong,"party")
        count("equal_count_swaps")
    end
    set(alternative)
    for _=1,3 do tick() end
    assert(not display,"matching adult did not replace young lineage")
    count("lineage_swaps")
    count("goal_edits")
    count("captures")
end
return counts
