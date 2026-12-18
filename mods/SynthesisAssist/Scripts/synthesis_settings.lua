local tr = require("synth_locale").t
-- Quotas are a workshop preference shared by saves. The number of holders is
-- always measured from the currently loaded save, including team and reserves.
local M={}
local priorities=require("synthesis_priorities")
local speciesGraph=require("species_route_graph")
local parentPolicy=require("parent_policy")
local buildRoster=require("build_roster")
local Store={}
Store.__index=Store
-- The v1 reader preserves unknown named overrides. This reserved key lets
-- both plugin versions share the same atomic settings file across a rollback.
local onlyTwoKey="@settings.onlyTwoSkills"
local resumeRoutesKey="@settings.resumeRoutes"
local allowMaxPlusKey="@settings.allowMaxPlus"
local retiredRankKey="@settings.protectX"
local minLevelKey="@settings.levelAbove10"
local pauseKey="@settings.quotasPaused"
local priorityKey="@settings.priority."
-- Older builds reject a fifth @settings.priority.* entry. They preserve this
-- separate insertion point when they save other settings after a rollback.
local enhancementKey="@settings.enhancementPosition"
local treeKey="@settings.treeLock."
local buildKey=buildRoster.key
-- Inactive slots are unknown to older readers, so a rollback cannot start
-- working on hidden builds. This key has the same length as buildKey.
local pausedBuildKey="@settings.slots."
local buildsEnabledKey="@settings.buildsEnabled"
local peakKey="@settings.peak."
local secondaryKey="@settings.secondary."
local reworkKey="@settings.rework."
local childKey="@settings.reworkChild."
local bestKey="@settings.best."
local missKey="@settings.reworkMiss."
local bridgeKey="@settings.roundTrip."
local bridgeFields={"bridgeKind","bridgeReturn","bridgeKey","bridgeTried","bridgeVia","bridgeViaKind"}
local costKey="@settings.copyCost."
local freshKey="@settings.fresh."
-- Legacy fresh rows keep their conservative protection. Only a matching
-- annotation distinguishes a new, anonymous set of exclusions on reload.
local setKey="@settings.exclusionsOnly."
local redoKey="@settings.optimize."
local buildCapKey="@settings.buildMaxPlus"
local buildTrainKey="@settings.buildTrain"
local seedModeKey="@settings.buildSeedMode"
local seedBudget=require("build_seed_mode")
local trainingKeys={"buildAutoPoints","buildAutoSize","buildAutoNature"}
local monsterConsentKey="@settings.monsterConsent"
local wantedKey="@settings.wanted."
local wantedEnabledKey="@settings.enableWanted"
local rareConsentKey="@settings.rareEntryConsent"
local wantedLimitsKey="@settings.wantedIgnoreLimits"
local retiredKeptKey="@settings.keepSpecies."

-- Suggested copy counts for one roster supporting several modes. Based on
-- gamewith.jp/monsters4/563309 (PvE, PvP) and game8.jp/dqm4/851704 (joint).
local endgame=require("endgame_skills")
local function fresh()
    return {minLevel=30,maxPlus=50,maxPointGap=100,protectTeam=true,protectFavorite=true,protectMaxPlus=true,
        onlyTwoSkills=false,overrides={},generation=0,builds={},buildsEnabled=true,buildMaxPlus=true,buildTrain=true,buildSeedMode="best",monsterConsent=false,
        buildAutoPoints=true,buildAutoSize=true,buildAutoNature=true,
        priorities=priorities.normalize(),wantedEnabled=false,wantedIgnoreLimits=false,wantedSpecies={},treeLocks={}}
end
-- Keep dormant data out of every consumer of the live fields, including
-- automatic favorites, scouting tasks and old previews. Unrelated settings
-- writes still round-trip these plans without exposing any species names.
local function pauseTargets(s)
    s.pausedWanted,s.pausedLocks=s.wantedSpecies,s.treeLocks
    s.wantedEnabled,s.wantedSpecies,s.treeLocks=false,{},{}
end
local function revealMonsters(s,directed)
    s.monsterConsent=true
    s.builds,s.pausedBuilds=s.pausedBuilds or s.builds,nil
    if directed then
        s.wantedSpecies=s.pausedWanted or s.legacyWanted or s.wantedSpecies
        s.treeLocks=s.pausedLocks or s.treeLocks
        s.wantedEnabled,s.pausedWanted,s.pausedLocks,s.legacyWanted=true,nil,nil,nil
    end
end
-- Save the two switches independently. The live fields stay off even for
-- consumers that read preferences directly (including older versions).
local function twoTreeMode(s,enabled)
    if enabled==s.onlyTwoSkills then return end
    s.onlyTwoSkills=enabled
    if enabled then
        s.resumeRoutes=(s.wantedEnabled and 1 or 0)+(s.buildsEnabled and 2 or 0)
        if s.wantedEnabled then pauseTargets(s) end
        s.buildsEnabled=false
    else
        local previous=s.resumeRoutes or 0
        s.resumeRoutes=nil
        if previous&1~=0 and s.monsterConsent then revealMonsters(s,true) end
        s.buildsEnabled=previous&2~=0
    end
end
local function twoTreeError()
    return nil,tr("请先关闭配对规则中的「只考虑两条技能树」。","Turn off Exactly two talent trees in Pairing rules first.")
end
-- Leaving the planning switch off must still allow editing the saved slots.
-- The separate spoiler gate owns pausedBuilds and cannot be opened here.
M.activeBuilds=parentPolicy.activeBuilds
function M.policy(settings,db,index,registered)
    local p={minLevel=settings.minLevel or 10,maxPlus=settings.maxPlus,maxPointGap=settings.maxPointGap,protectTeam=settings.protectTeam,
        builds=buildRoster.copy(M.activeBuilds(settings)),buildMaxPlus=settings.buildMaxPlus==true,
        buildTrain=settings.buildTrain~=false,buildSeedMode=settings.buildSeedMode,
        protectFavorite=settings.protectFavorite,protectMaxPlus=settings.protectMaxPlus~=false,
        onlyTwoSkills=settings.onlyTwoSkills==true,thresholds={},coopRare={},
        priorities=priorities.normalize(settings.priorities),wantedIgnoreLimits=false,wantedSpecies={},treeLocks={}}
    buildRoster.setCaps(p,db)
    for _,b in pairs(p.builds or {}) do
        -- No unverified inventory may imply access to automatic training.
        if b.focus or b.rework or b.fresh then p.reworkItems={} break end
    end
    if settings.wantedEnabled and not p.onlyTwoSkills then
        p.wantedSpecies,p.treeLocks=settings.wantedSpecies,settings.treeLocks
        p.wantedIgnoreLimits=settings.wantedIgnoreLimits==true
        speciesGraph.bindGoals(p,db,registered)
    end
    p.suggested,p.reserveDetails=endgame.minimums(db,index)
    -- Only native, unambiguous one-to-one upgrades share a floor. Never
    -- infer a family from translated names or a recipe's display order.
    local lineage=index and (index.lineage or (index.recipes and require("skill_lineage").build(db.skills,index.recipes)))
    p.family,p.families,p.custom,p.stageSuggestions={},{},{},{}
    for id,last in pairs(lineage and lineage.family or {}) do
        p.stageSuggestions[id]=p.suggested[id] or 0
        p.family[id]=last
        local members=p.families[last] or {}
        members[lineage.rank[id]]=id
        p.families[last]=members
    end
    for id in pairs(db.skills) do
        -- Keep the native classification independent of edits and pauses.
        local detail=p.reserveDetails[id]
        if detail and detail.coopRare then p.coopRare[id]=true end
        local key=p.family[id] or id
        if p.suggested[id] then p.suggested[key]=math.max(p.suggested[key] or 0,p.suggested[id]) end
        -- Retain legacy edits (including zero) until the next shared edit.
        if settings.overrides[id]~=nil then p.custom[key]=math.max(p.custom[key] or 0,settings.overrides[id]) end
    end
    for id in pairs(db.skills) do
        if not p.family[id] or p.family[id]==id then
            local n=p.custom[id] or p.suggested[id]
            if n and n>0 then p.thresholds[id]=n end
        end
    end
    p.configuredThresholds=p.thresholds
    p.quotasPaused=settings.quotasPaused==true
    if p.quotasPaused then p.thresholds={} end
    return p
end
local function range(n,maximum) return math.type(n)=="integer" and n>=0 and n<=maximum end
local function validId(id) return type(id)=="string" and #id>0 and #id<=512 and not id:find("[%c]") end
local function hash(data)
    local n=2166136261
    for i=1,#data do n=((n~data:byte(i))*16777619)&0xffffffff end
    return ("%08x"):format(n)
end
local function encode(s)
    local ids={}
    for id in pairs(s.overrides) do ids[#ids+1]=id end
    table.sort(ids)
    local lines={("DQMSET1 %d %d %s %d %d"):format(s.generation,s.maxPlus,s.maxPointGap or "*",
        s.protectTeam and 1 or 0,s.protectFavorite and 1 or 0)}
    if s.onlyTwoSkills then lines[#lines+1]="1\t"..onlyTwoKey end
    if s.resumeRoutes then lines[#lines+1]=s.resumeRoutes.."\t"..resumeRoutesKey end
    if s.protectMaxPlus==false then lines[#lines+1]="1\t"..allowMaxPlusKey end
    if s.minLevel>10 then lines[#lines+1]=(s.minLevel-10).."\t"..minLevelKey end
    if s.quotasPaused then lines[#lines+1]="1\t"..pauseKey end
    if s.buildsEnabled==false then lines[#lines+1]="0\t"..buildsEnabledKey end
    lines[#lines+1]=(s.monsterConsent and "1" or "0").."\t"..monsterConsentKey
    if s.wantedEnabled or s.legacyWanted then lines[#lines+1]="1\t"..wantedEnabledKey end
    if s.wantedEnabled then lines[#lines+1]="1\t"..rareConsentKey end
    if s.wantedIgnoreLimits then lines[#lines+1]="1\t"..wantedLimitsKey end
    lines[#lines+1]=(s.buildMaxPlus and "1" or "0").."\t"..buildCapKey
    if s.buildTrain==false then lines[#lines+1]="0\t"..buildTrainKey end
    lines[#lines+1]=seedBudget.code[s.buildSeedMode].."\t"..seedModeKey
    for _,key in ipairs(trainingKeys) do
        if s[key]==false then lines[#lines+1]="0\t@settings."..key end
    end
    local locks=s.pausedLocks or s.treeLocks
    for _,id in ipairs(s.pausedWanted or s.legacyWanted or s.wantedSpecies) do
        lines[#lines+1]="1\t"..wantedKey..id
        if locks[id] then lines[#lines+1]="1\t"..treeKey..id end
    end
    -- Older DQMSET1 readers preserve these as unknown overrides. The
    -- explicit positions survive reordering when rolling back and forward.
    for slot=1,4 do
        local b=(s.pausedBuilds or s.builds)[slot]
        if b then
            local prefix="1\t"..(s.pausedBuilds and pausedBuildKey or buildKey)..slot.."."
            lines[#lines+1]=prefix.."0."..b.species
            for i,id in ipairs(b.skills) do lines[#lines+1]=prefix..i.."."..id end
            -- S uses 1–6 and L uses 7–12. This scalar travels with the slot
            -- even while the monster menu is hidden. Keep talent IDs intact.
            if b.fresh then lines[#lines+1]="1\t"..freshKey..slot.."."..b.fresh end
            if b.exclusionsOnly then lines[#lines+1]="1\t"..setKey..slot.."."..b.fresh end
            if b.copySource then
                lines[#lines+1]="1\t"..costKey..slot.."."..b.fresh.."."..b.copySource.."."..b.copyCost
            end
            if b.rework then
                lines[#lines+1]="1\t"..reworkKey..slot.."."..b.rework
                for i,field in ipairs(bridgeFields) do
                    if b[field] then
                        lines[#lines+1]="1\t"..bridgeKey..slot.."."..b.rework.."."..i.."."..b[field]
                    end
                end
            end
            if b.rework and b.reworkChild then
                lines[#lines+1]="1\t"..childKey..slot.."."..b.rework
            end
            if b.rework and b.reworkBest then
                lines[#lines+1]="1\t"..bestKey..slot.."."..b.rework.."."..b.reworkBest
            end
            if b.rework and b.reworkMiss then
                lines[#lines+1]="1\t"..missKey..slot.."."..b.rework.."."..b.reworkMiss
            end
            local excluded={}
            for token in pairs(b.redo or {}) do excluded[#excluded+1]=token end
            table.sort(excluded)
            for _,token in ipairs(excluded) do lines[#lines+1]="1\t"..redoKey..slot.."."..token end
            if b.focus then
                lines[#lines+1]=(b.focus+(b.size=="L" and 6 or 0)).."\t"..peakKey..slot
                lines[#lines+1]=(b.secondary or 0).."\t"..secondaryKey..slot
            end
        end
    end
    local defaults=priorities.normalize()
    for i,id in ipairs(s.priorities) do
        if id~=defaults[i] then
            local legacyPos=0
            for pos,criterion in ipairs(s.priorities) do
                if criterion=="enhancement" then
                    lines[#lines+1]=pos.."\t"..enhancementKey
                else
                    legacyPos=legacyPos+1
                    lines[#lines+1]=legacyPos.."\t"..priorityKey..criterion
                end
            end
            break
        end
    end
    for _,id in ipairs(ids) do lines[#lines+1]=s.overrides[id].."\t"..id end
    local data=table.concat(lines,"\n").."\n"
    return data..hash(data).."\n"
end
local function decode(data,historical)
    local body,check=data:match("^(.-\n)(%x+)\n$")
    if not body or hash(body)~=check then return end
    local gen,plus,gap,team,fav,rest=body:match("^DQMSET1 (%d+) (%d+) ([%d%*]+) ([01]) ([01])\n(.*)$")
    if not gen then return end
    local s=fresh()
    s.generation,s.maxPlus,s.maxPointGap=tonumber(gen),tonumber(plus),tonumber(gap)
    if math.type(s.generation)~="integer" or s.generation<1 or not range(s.maxPlus,100) or
        (gap~="*" and not range(s.maxPointGap,9999)) then return end
    s.protectTeam,s.protectFavorite=team=="1",fav=="1"
    for line in rest:gmatch("([^\n]+)\n") do
        local n,id=line:match("^(%d+)\t(.+)$")
        n=tonumber(n)
        if not validId(id) or not range(n,99) or s.overrides[id]~=nil then return end
        s.overrides[id]=n
    end
    if s.overrides[onlyTwoKey]~=nil then
        if s.overrides[onlyTwoKey]~=1 then return end
        s.onlyTwoSkills=true
        s.overrides[onlyTwoKey]=nil
    end
    if s.overrides[allowMaxPlusKey]~=nil then
        if s.overrides[allowMaxPlusKey]~=1 then return end
        s.protectMaxPlus=false
        s.overrides[allowMaxPlusKey]=nil
    end
    -- Older versions saved the two controls independently. Preserve which
    -- parents were actually eligible, including on the next rollback.
    s.maxPlus=parentPolicy.effectiveMax(s)
    s.protectMaxPlus=s.maxPlus<100
    s.overrides[retiredRankKey]=nil -- Discard the old filter after verifying the original checksum.
    -- DQMSET1 omits levelAbove10 for level 10, even on a newly saved file.
    -- Only a missing preferences file should inherit the first-run minimum.
    local extra=s.overrides[minLevelKey] or 0
    if extra>90 then return end
    s.minLevel=10+extra
    s.overrides[minLevelKey]=nil
    if s.overrides[pauseKey] then
        if s.overrides[pauseKey]~=1 then return end
        s.quotasPaused=true
        s.overrides[pauseKey]=nil
    end
    local enabled=s.overrides[buildsEnabledKey]
    if enabled~=nil and enabled~=0 and enabled~=1 then return end
    s.buildsEnabled=enabled~=0
    s.overrides[buildsEnabledKey]=nil
    local previous=s.overrides[resumeRoutesKey]
    s.overrides[resumeRoutesKey]=nil
    if previous and previous>3 then return end
    if s.onlyTwoSkills then
        -- Before this preference existed, two-tree mode only paused the dex.
        s.resumeRoutes=previous or (s.buildsEnabled and 2 or 0)
        s.buildsEnabled=false
    end
    local gate=s.overrides[monsterConsentKey]
    if gate~=nil and gate~=0 and gate~=1 then return end
    s.overrides[monsterConsentKey]=nil
    local wantedFlag,consent=s.overrides[wantedEnabledKey],s.overrides[rareConsentKey]
    if (wantedFlag and wantedFlag~=1) or (consent and consent~=1) then return end
    s.wantedEnabled=gate~=0 and wantedFlag==1 and consent==1 and not s.onlyTwoSkills
    s.overrides[wantedEnabledKey],s.overrides[rareConsentKey]=nil,nil
    if s.overrides[wantedLimitsKey] then
        if s.overrides[wantedLimitsKey]~=1 then return end
        s.wantedIgnoreLimits=true
        s.overrides[wantedLimitsKey]=nil
    end
    local secondary,best,children,miss={},{},{},{}
    local bridges={}
    local comparison={}
    local order,wanted,peaks,redo,rework,fresh,sets={},{},{},{},{},{},{}
    for id,n in pairs(s.overrides) do
        if id:sub(1,#priorityKey)==priorityKey then
            if n<1 or n>4 or order[n] then return end
            order[n]=id:sub(#priorityKey+1)
            s.overrides[id]=nil
        elseif id:sub(1,#buildKey)==buildKey or id:sub(1,#pausedBuildKey)==pausedBuildKey then
            if id:sub(1,#pausedBuildKey)==pausedBuildKey and gate~=0 then return end
            local slot,pos,key=id:sub(#buildKey+1):match("^([1-4])%.([0-3])%.(.+)$")
            if not key or n~=1 then return end
            slot,pos=tonumber(slot),tonumber(pos)
            local b=s.builds[slot] or {skills={}}
            if pos==0 then
                if b.species then return end
                b.species=key
            else
                if b.skills[pos] then return end
                b.skills[pos]=key
            end
            s.builds[slot]=b
            s.overrides[id]=nil
        elseif id:sub(1,#costKey)==costKey then
            local slot,key,source,cost=id:sub(#costKey+1):match("^([1-4])%.([0-9a-f]+)%.([0-9a-f]+)%.(%d+)$")
            if not slot or #key~=16 or #source~=16 or #cost>5 or tonumber(cost)<1 or n~=1
                or comparison[tonumber(slot)] then return end
            comparison[tonumber(slot)]={key=key,source=source,cost=tonumber(cost)}
            s.overrides[id]=nil
        elseif id:sub(1,#freshKey)==freshKey or id:sub(1,#setKey)==setKey then
            local key=id:sub(1,#freshKey)==freshKey and freshKey or setKey
            local records=key==freshKey and fresh or sets
            local slot,token=id:sub(#key+1):match("^([1-4])%.([0-9a-f]+)$")
            if not token or #token~=16 or n~=1 or records[tonumber(slot)] then return end
            records[tonumber(slot)]=token
            s.overrides[id]=nil
        elseif id:sub(1,#bridgeKey)==bridgeKey then
            local slot,token,pos,value=id:sub(#bridgeKey+1):match("^([1-4])%.([0-9a-f]+)%.([1-6])%.(.+)$")
            if not token or #token~=16 or n~=1 then return end
            slot,pos=tonumber(slot),tonumber(pos)
            bridges[slot]=bridges[slot] or {}
            local fields=bridges[slot][token] or {}
            if fields[pos] then return end
            fields[pos]=value
            bridges[slot][token]=fields
            s.overrides[id]=nil
        elseif id:sub(1,#childKey)==childKey then
            local slot,token=id:sub(#childKey+1):match("^([1-4])%.([0-9a-f]+)$")
            if not token or #token~=16 or n~=1 or children[tonumber(slot)] then return end
            children[tonumber(slot)]=token
            s.overrides[id]=nil
        elseif id:sub(1,#bestKey)==bestKey or id:sub(1,#missKey)==missKey then
            local key=id:sub(1,#bestKey)==bestKey and bestKey or missKey
            local records=key==bestKey and best or miss
            local slot,token,value=id:sub(#key+1):match("^([1-4])%.([0-9a-f]+)%.(%d+)$")
            if not token or #token~=16 or #value>5 or n~=1 or records[tonumber(slot)]
                or records==miss and tonumber(value)==0 then return end
            records[tonumber(slot)]={token=token,value=tonumber(value)}
            s.overrides[id]=nil
        elseif id:sub(1,#reworkKey)==reworkKey then
            local slot,token=id:sub(#reworkKey+1):match("^([1-4])%.([0-9a-f]+)$")
            if not token or #token~=16 or n~=1 or rework[tonumber(slot)] then return end
            rework[tonumber(slot)]=token
            s.overrides[id]=nil
        elseif id:sub(1,#redoKey)==redoKey then
            local slot,token=id:sub(#redoKey+1):match("^([1-4])%.([0-9a-f]+)$")
            if not token or #token~=16 or n~=1 then return end
            slot=tonumber(slot)
            redo[slot]=redo[slot] or {}
            redo[slot][token]=true
            s.overrides[id]=nil
        elseif id:sub(1,#secondaryKey)==secondaryKey then
            local slot=id:sub(#secondaryKey+1):match("^[1-4]$")
            if not slot or n>6 then return end
            secondary[tonumber(slot)]=n
            s.overrides[id]=nil
        elseif id:sub(1,#peakKey)==peakKey then
            local slot=id:sub(#peakKey+1):match("^[1-4]$")
            if not slot or n<1 or n>12 then return end
            peaks[tonumber(slot)]=n
            s.overrides[id]=nil
        elseif id:sub(1,#treeKey)==treeKey then
            local species=id:sub(#treeKey+1)
            if not validId(species) or n~=1 then return end
            s.treeLocks[speciesGraph.selectionId(species)]=true
            s.overrides[id]=nil
        elseif id:sub(1,#wantedKey)==wantedKey then
            local species=id:sub(#wantedKey+1)
            if not validId(species) or n~=1 then return end
            species=speciesGraph.selectionId(species)
            if not wanted[species] then
                s.wantedSpecies[#s.wantedSpecies+1]=species
                wanted[species]=true
            end
            s.overrides[id]=nil
        elseif id:sub(1,#retiredKeptKey)==retiredKeptKey then
            local species=id:sub(#retiredKeptKey+1)
            if not validId(species) or n~=1 then return end
            -- Retired species lists are validated, then omitted on the next save.
            s.overrides[id]=nil
        end
    end
    -- A rolled-back reader may have deleted a build but kept its unknown
    -- preference. Never create a slot from the leftover number alone.
    for slot,code in pairs(peaks) do
        local b=s.builds[slot]
        if b then b.focus,b.size=(code-1)%6+1,code>6 and "L" or "S" end
    end
    -- Migrate even hidden or disabled recipes before any policy can see
    -- them. A retired route or cost alone cannot create a new slot.
    for slot,b in pairs(s.builds) do
        local token=rework[slot]
        if token and fresh[slot] then return end
        if not historical then
            b.rework,b.fresh,b.redo=token,fresh[slot],redo[slot]
            buildRoster.migrateRequest(b)
        elseif token and redo[slot] and redo[slot][token] then
            -- Exact receipt replay only. Never restore routes during play.
            b.rework,b.redo=token,redo[slot]
            local fields=bridges[slot] and bridges[slot][token]
            if fields then
                for i,field in ipairs(bridgeFields) do b[field]=fields[i] end
            end
            if children[slot]==token then
                b.reworkChild=true
                if miss[slot] and miss[slot].token==token then b.reworkMiss=miss[slot].value end
            end
            if best[slot] and best[slot].token==token then b.reworkBest=best[slot].value end
        elseif fresh[slot] and redo[slot] and redo[slot][fresh[slot]] then
            b.fresh,b.redo=fresh[slot],redo[slot]
        end
        if sets[slot] and sets[slot]==fresh[slot] and b.fresh==sets[slot] then b.exclusionsOnly=true end
    end
    for slot,entry in pairs(comparison) do
        local b=s.builds[slot]
        if not b or fresh[slot]~=entry.key or b.fresh~=entry.key then return end
        b.copySource,b.copyCost=entry.source,entry.cost
    end
    if not buildRoster.copy(s.builds) then return end
    for slot,b in pairs(s.builds) do
        local stat=secondary[slot]
        if stat and stat>0 then
            if not b.focus or stat==b.focus then return end
            b.secondary=stat
        elseif stat==nil and b.focus then
            b.secondary=require("build_teams").legacySecondary(b)
            b.legacySecondary=b.rework and b.secondary or nil
        end
    end
    -- A previous explicit rare-entry opt-in or saved custom team establishes
    -- consent on migration. Never infer consent just from a stale target ID.
    s.monsterConsent=gate==1 or (gate==nil and (s.wantedEnabled or next(s.builds)~=nil))
    if not s.monsterConsent and next(s.builds) then s.pausedBuilds,s.builds=s.builds,{} end
    -- Prior versions have no flag. The default applies to existing slots too.
    local cap=s.overrides[buildCapKey]
    if cap~=nil and cap~=0 and cap~=1 then return end
    s.buildMaxPlus=cap~=0
    s.overrides[buildCapKey]=nil
    local train=s.overrides[buildTrainKey]
    if train~=nil and train~=0 and train~=1 then return end
    s.buildTrain=train~=0
    s.overrides[buildTrainKey]=nil
    local mode=s.overrides[seedModeKey]
    if mode~=nil then
        s.buildSeedMode=seedBudget.saved[mode]
        if not s.buildSeedMode then return end
    else
        -- Keep legacy opt-outs, including when settings are next saved.
        s.buildSeedMode=s.buildTrain and "best" or "ignore"
    end
    s.overrides[seedModeKey]=nil
    for _,key in ipairs(trainingKeys) do
        local field="@settings."..key
        local n=s.overrides[field]
        if n~=nil and n~=0 and n~=1 then return end
        s[key]=n~=0
        s.overrides[field]=nil
    end
    local position=s.overrides[enhancementKey]
    s.overrides[enhancementKey]=nil
    if next(order) and not priorities.legacy(order) then return end
    if position then
        if position<1 or position>5 then return end
        -- A rollback can remove all four rows when resetting to its defaults.
        if not next(order) then
            for _,id in ipairs(s.priorities) do
                if id~="enhancement" then order[#order+1]=id end
            end
        end
        table.insert(order,position,"enhancement")
        s.priorities=order
    elseif next(order) then
        s.priorities=priorities.normalize(order)
    end
    -- Older preferences stored up to eight sorted goals, with no selection
    -- timestamps. Keep their first four in that same deterministic order.
    if #s.wantedSpecies>8 then return end
    table.sort(s.wantedSpecies)
    while #s.wantedSpecies>speciesGraph.maxGoals do table.remove(s.wantedSpecies) end
    if not s.wantedEnabled and gate~=nil and not wantedFlag then
        pauseTargets(s)
    elseif not s.wantedEnabled then
        -- Only a previously active list can be carried across first consent.
        -- Older builds also wrote goals while switched off. Discard those.
        if wantedFlag and not s.onlyTwoSkills then s.legacyWanted=s.wantedSpecies end
        s.wantedSpecies,s.treeLocks={},{}
    end
    return s
end
function M.open(path)
    if not path then
        local src=package.searchpath("synthesis_settings",package.path)
        local parent=src and src:gsub("\\","/"):match("^(.*)Mods/SynthesisAssist/Scripts/[^/]+$")
        if parent then path=parent.."SynthesisAssist-settings" end
    end
    return setmetatable({path=path},Store)
end
local function readSlots(self,historical)
    if not self.path then return nil,tr("无法定位合成偏好文件", "Could not locate the synthesis preferences file.") end
    local latest
    for slot=0,1 do
        local f,err,code=io.open(self.path.."."..slot,"rb")
        if f then
            local data=f:read(262145)
            f:close()
            local s=data and #data<=262144 and decode(data,historical)
            if not s then return nil,tr("合成偏好校验失败，已暂停搜索", "Synthesis preferences failed verification. Search paused.") end
            if not latest or latest.generation<s.generation then latest=s end
        elseif code~=2 then return nil,tr("无法读取合成偏好 ", "Could not read synthesis preferences: ")..tostring(err) end
    end
    return latest or fresh()
end
function Store:read()
    return readSlots(self,false)
end
function Store:readLegacy()
    return readSlots(self,true)
end
local function publish(self,s)
    s.generation=s.generation+1
    local data=encode(s)
    if s.generation<1 or #data>262144 then return nil,tr("合成偏好写入失败", "Could not write synthesis preferences.") end
    local path=self.path.."."..(s.generation%2)
    local staging=path..".tmp"
    local f,why=io.open(staging,"wb")
    if not f then return nil,tr("无法保存合成偏好 ", "Could not save synthesis preferences: ")..tostring(why) end
    local written=f:write(data)
    local closed=f:close()
    if not written or not closed then return nil,tr("合成偏好写入失败", "Could not write synthesis preferences.") end
    local probe=io.open(staging,"rb")
    local recheck=probe and probe:read("*a")
    if probe then probe:close() end
    if recheck~=data then return nil,tr("合成偏好写入校验失败", "Could not verify the saved synthesis preferences.") end
    -- The other slot is the last successful generation throughout publication.
    local removed,removeErr,code=os.remove(path)
    if not removed and code~=2 then return nil,tr("无法更新偏好 ", "Could not update preferences: ")..tostring(removeErr) end
    local ok,reason=os.rename(staging,path)
    if not ok then return nil,tr("无法发布合成偏好 ", "Could not publish preferences: ")..tostring(reason) end
    return s
end
function Store:filters(values)
    if type(values)~="table" then return nil,tr("亲本设置无效", "Invalid parent settings.") end
    if values.priorities~=nil and not priorities.valid(values.priorities) and not priorities.legacy(values.priorities) then
        return nil,tr("优先级顺序无效","Invalid priority order.")
    end
    if not values or (values.minLevel~=nil and (not range(values.minLevel,100) or values.minLevel<10)) or
        not range(values.maxPlus,values.allowMaxPlus==nil and 100 or 99) or (values.maxPointGap~=nil and not range(values.maxPointGap,9999)) or
        type(values.protectFavorite)~="boolean" or type(values.protectTeam)~="boolean" or
        (values.protectMaxPlus~=nil and type(values.protectMaxPlus)~="boolean") or
        (values.allowMaxPlus~=nil and type(values.allowMaxPlus)~="boolean") or
        (values.onlyTwoSkills~=nil and type(values.onlyTwoSkills)~="boolean") then return nil,tr("亲本设置无效", "Invalid parent settings.") end
    local s,err=self:read()
    if not s then return nil,err end
    if values.generation~=nil and values.generation~=s.generation then
        return nil,tr("亲本设置或技能预留已修改，请重新搜索", "Parent settings or talent reserves changed. Search again.")
    end
    if values.priorities then s.priorities=priorities.normalize(values.priorities) end
    s.minLevel,s.maxPointGap=values.minLevel or s.minLevel,values.maxPointGap
    s.protectFavorite,s.protectTeam=values.protectFavorite,values.protectTeam
    if values.allowMaxPlus~=nil then
        s.maxPlus=values.maxPlus==99 and values.allowMaxPlus and 100 or values.maxPlus
    else
        -- Direct calls and existing drafts may still use the pre-slider pair.
        s.maxPlus=values.maxPlus
        if values.protectMaxPlus~=nil then s.protectMaxPlus=values.protectMaxPlus end
        s.maxPlus=parentPolicy.effectiveMax(s)
    end
    s.protectMaxPlus=s.maxPlus<100
    if values.onlyTwoSkills~=nil then twoTreeMode(s,values.onlyTwoSkills) end
    return publish(self,s)
end
-- Sort the IDs to make the file deterministic without assigning
-- any preference to an earlier selection.
function Store:setWanted(id,state,expectedGeneration,db,registered)
    if not validId(id) or #wantedKey+#id>512 or (state~="add" and state~="remove") then
        return nil,tr("无效的怪物目标。","Invalid monster goal.")
    end
    id=speciesGraph.selectionId(id)
    local s,err=self:read()
    if not s then return nil,err end
    if expectedGeneration and s.generation~=expectedGeneration then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if not s.wantedEnabled then return nil,tr("请先启用怪物目标。","Enable monster goals first.") end
    if db then
        if (registered and registered[id]) or (state=="add" and not speciesGraph.canPlan(db,id)) then
            return nil,tr("无效的怪物目标。","Invalid monster goal.")
        end
        s.wantedSpecies=speciesGraph.goals(db,s.wantedSpecies,registered)
    end
    local active
    for i,value in ipairs(s.wantedSpecies) do if value==id then active=i; break end end
    if state=="add" then
        if active then return s end
        if #s.wantedSpecies>=speciesGraph.maxGoals then return nil,tr("最多选择 4 个怪物目标。","Choose up to four monster goals.") end
        table.insert(s.wantedSpecies,id)
        table.sort(s.wantedSpecies)
    else
        if not active then return s end
        s.treeLocks[id]=nil
        table.remove(s.wantedSpecies,active)
    end
    return publish(self,s)
end
function Store:setTreeLock(id,enabled,generation,db,registered)
    local s,err=self:read()
    if not s then return nil,err end
    if generation~=s.generation then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if s.wantedEnabled and type(enabled)=="boolean" and validId(id) and #treeKey+#id<=512 then
        for _,goal in ipairs(speciesGraph.goals(db,s.wantedSpecies,registered)) do
            if id==goal then
                s.treeLocks[id]=enabled or nil
                return publish(self,s)
            end
        end
    end
    return nil,tr("无效的怪物目标。","Invalid monster goal.")
end
function Store:setMonsterConsent(enabled,generation,source)
    local s,err=self:read()
    if not s then return nil,err end
    if type(enabled)~="boolean" or s.generation~=generation
        or (source~=nil and (not enabled or (source~="builds" and source~="dex"))) then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if source and s.onlyTwoSkills then return twoTreeError() end
    if s.monsterConsent==enabled then return s end
    if enabled then
        -- Restore only the selected route on a reserve-switch reveal. Opening
        -- the Monsters tab directly keeps the usual consent defaults.
        revealMonsters(s,source~="builds" and not s.onlyTwoSkills)
        if source then s.buildsEnabled=source=="builds" end
    else
        if s.wantedEnabled then pauseTargets(s) end
        s.monsterConsent,s.pausedBuilds,s.builds=false,s.builds,{}
    end
    return publish(self,s)
end
function Store:enableWanted(enabled,expectedGeneration)
    local s,err=self:read()
    if not s then return nil,err end
    if type(enabled)~="boolean" or s.generation~=expectedGeneration then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if s.onlyTwoSkills then return twoTreeError() end
    if s.wantedEnabled==enabled then return s end
    if enabled then revealMonsters(s,true) else pauseTargets(s) end
    return publish(self,s)
end
function Store:setWantedIgnoreLimits(enabled,expectedGeneration)
    local s,err=self:read()
    if not s then return nil,err end
    if type(enabled)~="boolean" or s.generation~=expectedGeneration then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if not s.wantedEnabled then return nil,tr("请先启用怪物目标。","Enable monster goals first.") end
    if s.wantedIgnoreLimits==enabled then return s end
    s.wantedIgnoreLimits=enabled
    return publish(self,s)
end
local function setBuildToggle(self,field,enabled,generation)
    local s,err=self:read()
    if not s then return nil,err end
    if type(enabled)~="boolean" or s.generation~=generation then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if s.onlyTwoSkills and (field=="buildsEnabled" or field=="buildMaxPlus" or field=="buildTrain") then return twoTreeError() end
    if s[field]==enabled then return s end
    s[field]=enabled
    return publish(self,s)
end
function Store:setTraining(key,enabled,generation)
    for _,name in ipairs(trainingKeys) do
        if name==key then return setBuildToggle(self,key,enabled,generation) end
    end
    return nil,"Unknown training setting"
end
function Store:setBuildMaxPlus(enabled,generation)
    return setBuildToggle(self,"buildMaxPlus",enabled,generation)
end
function Store:setBuildsEnabled(enabled,generation)
    return setBuildToggle(self,"buildsEnabled",enabled,generation)
end
function Store:setSeedMode(mode,generation)
    local s,err=self:read()
    if not s then return nil,err end
    if not seedBudget.code[mode] or s.generation~=generation then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if s.onlyTwoSkills then return twoTreeError() end
    if s.buildSeedMode==mode then return s end
    s.buildSeedMode=mode
    return publish(self,s)
end
function Store:setBuildTrain(enabled,generation)
    return setBuildToggle(self,"buildTrain",enabled,generation)
end
function Store:setBuilds(builds,generation,db)
    local s,err=self:read()
    if not s then return nil,err end
    if math.type(generation)~="integer" or s.generation~=generation then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if s.onlyTwoSkills then return twoTreeError() end
    local checked=type(db)=="table" and type(db.species)=="table" and type(db.skills)=="table"
        and (db.maxPoints==nil or type(db.maxPoints)=="table") and buildRoster.copy(builds,db)
    if not checked then return nil,tr("毕业怪物或技能无效。","Invalid monster or talents for this build.") end
    if s.pausedBuilds then return nil,tr("请先启用怪物目标。","Enable monster goals first.") end
    -- The editor can still hold a pre-upgrade draft. Normalize the copy
    -- before publication so the returned policy and the next read agree.
    if self.read~=Store.readLegacy then
        for _,b in pairs(checked) do buildRoster.migrateRequest(b) end
    end
    if next(checked) then s.monsterConsent=true end
    s.builds=checked
    return publish(self,s)
end
function Store:quota(id,value,members,generation)
    if type(id)=="string" and (id:sub(1,#bridgeKey)==bridgeKey or id:sub(1,#setKey)==setKey) then
        return nil,tr("技能预留数值无效", "Invalid talent reserve quantity.")
    end
    if not validId(id) or id:match("^@settings%.buildAuto") or id:sub(1,#costKey)==costKey or id:sub(1,#freshKey)==freshKey or id:sub(1,#redoKey)==redoKey or id:sub(1,#reworkKey)==reworkKey or id==seedModeKey or id==buildTrainKey or id==monsterConsentKey or id:sub(1,#pausedBuildKey)==pausedBuildKey or id:sub(1,#peakKey)==peakKey or id:sub(1,#secondaryKey)==secondaryKey or id:sub(1,#bestKey)==bestKey or id:sub(1,#missKey)==missKey or id:sub(1,#childKey)==childKey or id==buildCapKey or id==onlyTwoKey or id==allowMaxPlusKey or id==retiredRankKey or id==minLevelKey or id==pauseKey or id==enhancementKey or id:sub(1,#priorityKey)==priorityKey or
        id:sub(1,#buildKey)==buildKey or id==buildsEnabledKey or id==resumeRoutesKey or id==wantedEnabledKey or id==rareConsentKey or id==wantedLimitsKey or id:sub(1,#treeKey)==treeKey or id:sub(1,#wantedKey)==wantedKey or id:sub(1,#retiredKeptKey)==retiredKeptKey or (value~=nil and not range(value,99)) then return nil,tr("技能预留数值无效", "Invalid talent reserve quantity.") end
    local s,err=self:read()
    if not s then return nil,err end
    if generation and generation~=s.generation then
        return nil,tr("亲本设置或技能预留已修改，请重新搜索", "Parent settings or talent reserves changed. Search again.")
    end
    if members then
        if type(members)~="table" or members[#members]~=id then return nil,tr("技能预留数值无效", "Invalid talent reserve quantity.") end
        for _,member in ipairs(members) do
            if not validId(member) or member:match("^@settings%.") then return nil,tr("技能预留数值无效", "Invalid talent reserve quantity.") end
            s.overrides[member]=nil
        end
    end
    s.overrides[id]=value
    return publish(self,s)
end
function Store:pauseQuotas(paused,generation)
    if type(paused)~="boolean" then return nil,tr("技能预留状态无效", "Invalid talent reserve state.") end
    local s,err=self:read()
    if not s then return nil,err end
    if generation and generation~=s.generation then
        return nil,tr("亲本设置或技能预留已修改，请重新搜索", "Parent settings or talent reserves changed. Search again.")
    end
    s.quotasPaused=paused
    return publish(self,s)
end
return M
