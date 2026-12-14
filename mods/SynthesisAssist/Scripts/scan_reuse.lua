-- One completed search per workshop session. Compare the actual inputs, not a
-- hash. Each hit binds the saved result to a fresh roster and selection scope.
local M={}
local pairCache=require("pair_cache")
local function encode(value)
    local kind=type(value)
    if kind=="table" then
        local parts={}
        for key,item in pairs(value) do parts[#parts+1]=encode(key)..encode(item) end
        table.sort(parts)
        return "{"..table.concat(parts).."}"
    end
    local text=tostring(value)
    return kind:sub(1,1)..#text..":"..text
end

local function signature(s)
    local filter=s.input.parentContext
    local eligible={}
    for _,m in ipairs(s.eligible) do eligible[m.id]=true end
    if #s.wanted>0 and not s.raw.pedigree then
        s.raw.pedigree=require("species_pedigree").known(s.raw)
    end
    local options=encode({save=s.raw.saveKey,session=s.raw.pairSession,registered=s.raw.registered,
        pedigree=s.raw.pedigree,policy=filter.policy,locks=filter.blocked,stock=filter.stock,
        goal=s.goal and {s.goal.target,s.goal.copies},wanted=s.wanted,
        resume=s.resume==true,onlyPairs=s.onlyPairs})
    local parts={}
    for i,m in ipairs(s.raw.monsters) do
        -- Even screened-out carriers contribute to species and talent stock.
        -- Wanted routes also consider trainable parents below the level floor.
        local data={id=m.id,kind=m.kind,individual=m.pairIdentity,eligible=eligible[m.id],allowed=s.input.roster[i].allowed,skills={}}
        if eligible[m.id] or #s.wanted>0 or s.goal then
            data.level,data.plus=m.level,m.plus
            data.free,data.effective=m.unspent,s.byId[m.id].unspent
            data.team,data.reserve,data.favorite,data.protected=m.party,m.reserve,m.favorite,m.protected
            data.skills=m.skills
        else
            for i,skill in ipairs(m.skills) do data.skills[i]=skill.id end
        end
        parts[#parts+1]=encode(data)
    end
    table.sort(parts)
    return options..table.concat(parts)
end

local function copy(value,seen)
    if type(value)~="table" then return value end
    if seen[value] then return seen[value] end
    local result={}
    seen[value]=result
    for key,item in pairs(value) do result[key]=copy(item,seen) end
    return result
end

function M.lookup(s,cache,roomKey)
    cache.serial=(cache.serial or 0)+1
    -- F5 verifies saved individual pairs against the game every time.
    if s.resume or s.onlyPairs or not roomKey or (s.raw.nativeRoster and not s.raw.pairSession) then
        cache.last,cache.edges=nil,nil
        return false
    end
    -- An unreadable native identity never authorises an unchanged full replay.
    -- Other individual pairs with complete evidence can still be reused.
    local complete=true
    if s.raw.pairSession then
        for _,m in ipairs(s.queryParents or s.eligible) do
            if not m.pairIdentity then complete=false;break end
        end
    end
    local key=signature(s)
    local saved=cache.last
    if not complete or not saved or saved.room~=roomKey or saved.db~=s.db or saved.index~=s.index or saved.key~=key
        or saved.children~=s.children or saved.childrenBatch~=s.childrenBatch or saved.readSkills~=s.readSkills then
        cache.last=nil
        s.savePreview={cache=cache,serial=cache.serial,key=key,room=roomKey,complete=complete}
        s.edgeWork=pairCache.begin(s,cache,roomKey)
        return false
    end
    local data=copy(saved.data,{})
    s.wantedRoute,s.withheld,s.exchange,s.discovery=data.route,data.withheld,data.exchange,data.discovery
    if s.filterCounts then s.filterCounts.pairStats=data.stats end
    if s.goal then
        s.goal.reportOffers=saved.goalOffers
        for k,v in pairs(data.goal) do s.goal[k]=v end
    end
    for id,points in pairs(data.inherited) do s.inherited[id]=points end
    s.preparedScope=require("selection_scope").restore(s,data.base,data.selected)
    s.checked,s.reused=s.total,true
    return true
end

function M.store(s)
    local request,scope=s.savePreview,s.preparedScope
    s.savePreview=nil
    if not request or not scope or request.cache.serial~=request.serial then return end
    if not request.complete then
        pairCache.finish(s,request.cache)
        return
    end
    local g=s.goal
    local data={base=scope.base,selected=scope.rows,route=s.wantedRoute,
        withheld=s.withheld,exchange=s.exchange,discovery=s.discovery,
        stats=s.filterCounts and s.filterCounts.pairStats,inherited={},
        goal=g and {materialPaths=g.materialPaths,route=g.route,reserved=g.reserved,withheld=g.withheld}}
    for _,row in ipairs(scope.base) do data.inherited[row.a]=s.inherited[row.a] end
    local goalOffers=g and require("goal_planner").reportOffers(g,s.input.pulse)
    if request.cache.serial~=request.serial then return end
    local saved={room=request.room,key=request.key,db=s.db,index=s.index,
        children=s.children,childrenBatch=s.childrenBatch,readSkills=s.readSkills,
        data=copy(data,{}),goalOffers=goalOffers}
    pairCache.finish(s,request.cache)
    request.cache.last=saved
end
return M
