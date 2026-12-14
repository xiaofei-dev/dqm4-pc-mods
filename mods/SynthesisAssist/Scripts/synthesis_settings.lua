local tr = require("synth_locale").t
-- Quotas are a workshop preference shared by saves. The number of holders is
-- always measured from the currently loaded save, including team and reserves.
local M={}
local priorities=require("synthesis_priorities")
local speciesGraph=require("species_route_graph")
local parentPolicy=require("parent_policy")
local Store={}
Store.__index=Store
-- The v1 reader preserves unknown named overrides. This reserved key lets
-- both plugin versions share the same atomic settings file across a rollback.
local onlyTwoKey="@settings.onlyTwoSkills"
local allowMaxPlusKey="@settings.allowMaxPlus"
local retiredRankKey="@settings.protectX"
local minLevelKey="@settings.levelAbove10"
local pauseKey="@settings.quotasPaused"
local priorityKey="@settings.priority."
-- Older builds reject a fifth @settings.priority.* entry. They preserve this
-- separate insertion point when they save other settings after a rollback.
local enhancementKey="@settings.enhancementPosition"
local treeKey="@settings.treeLock."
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
        onlyTwoSkills=false,overrides={},generation=0,
        priorities=priorities.normalize(),wantedEnabled=false,wantedIgnoreLimits=false,wantedSpecies={},treeLocks={}}
end
function M.policy(settings,db,index,registered)
    local p={minLevel=settings.minLevel or 10,maxPlus=settings.maxPlus,maxPointGap=settings.maxPointGap,protectTeam=settings.protectTeam,
        protectFavorite=settings.protectFavorite,protectMaxPlus=settings.protectMaxPlus~=false,
        onlyTwoSkills=settings.onlyTwoSkills==true,thresholds={},
        priorities=priorities.normalize(settings.priorities),wantedIgnoreLimits=false,wantedSpecies={},treeLocks={}}
    if settings.wantedEnabled and not p.onlyTwoSkills then
        p.wantedSpecies=speciesGraph.goals(db,settings.wantedSpecies,registered)
        for _,id in ipairs(p.wantedSpecies) do
            if (settings.treeLocks or {})[id] then p.treeLocks[id]=true end
        end
        p.wantedIgnoreLimits=settings.wantedIgnoreLimits==true
    end
    p.suggested,p.reserveDetails=endgame.minimums(db,index)
    for id in pairs(db.skills) do
        local n=settings.overrides[id]
        if n==nil then n=p.suggested[id] end
        if n and n>0 then p.thresholds[id]=n end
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
    if s.protectMaxPlus==false then lines[#lines+1]="1\t"..allowMaxPlusKey end
    if s.minLevel>10 then lines[#lines+1]=(s.minLevel-10).."\t"..minLevelKey end
    if s.quotasPaused then lines[#lines+1]="1\t"..pauseKey end
    if s.wantedEnabled or s.legacyWanted then lines[#lines+1]="1\t"..wantedEnabledKey end
    if s.wantedEnabled then lines[#lines+1]="1\t"..rareConsentKey end
    if s.wantedIgnoreLimits then lines[#lines+1]="1\t"..wantedLimitsKey end
    for _,id in ipairs(s.legacyWanted or s.wantedSpecies) do
        lines[#lines+1]="1\t"..wantedKey..id
        if s.wantedEnabled and (s.treeLocks or {})[id] then lines[#lines+1]="1\t"..treeKey..id end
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
local function decode(data)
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
    local wantedFlag,consent=s.overrides[wantedEnabledKey],s.overrides[rareConsentKey]
    if (wantedFlag and wantedFlag~=1) or (consent and consent~=1) then return end
    s.wantedEnabled=wantedFlag==1 and consent==1 and not s.onlyTwoSkills
    s.overrides[wantedEnabledKey],s.overrides[rareConsentKey]=nil,nil
    if s.overrides[wantedLimitsKey] then
        if s.overrides[wantedLimitsKey]~=1 then return end
        s.wantedIgnoreLimits=true
        s.overrides[wantedLimitsKey]=nil
    end
    local order,wanted={},{}
    for id,n in pairs(s.overrides) do
        if id:sub(1,#priorityKey)==priorityKey then
            if n<1 or n>4 or order[n] then return end
            order[n]=id:sub(#priorityKey+1)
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
    if not s.wantedEnabled then
        -- Only a previously active list can be carried across first consent.
        -- Older builds also wrote goals while switched off. Discard those.
        if wantedFlag and not s.onlyTwoSkills then s.legacyWanted=s.wantedSpecies end
        s.wantedSpecies={}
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
function Store:read()
    if not self.path then return nil,tr("无法定位合成偏好文件", "Could not locate the synthesis preferences file.") end
    local latest
    for slot=0,1 do
        local f,err,code=io.open(self.path.."."..slot,"rb")
        if f then
            local data=f:read(262145)
            f:close()
            local s=data and #data<=262144 and decode(data)
            if not s then return nil,tr("合成偏好校验失败，已暂停搜索", "Synthesis preferences failed verification. Search paused.") end
            if not latest or latest.generation<s.generation then latest=s end
        elseif code~=2 then return nil,tr("无法读取合成偏好 ", "Could not read synthesis preferences: ")..tostring(err) end
    end
    return latest or fresh()
end
local function publish(self,s)
    s.generation=s.generation+1
    local path=self.path.."."..(s.generation%2)
    local staging=path..".tmp"
    local f,why=io.open(staging,"wb")
    if not f then return nil,tr("无法保存合成偏好 ", "Could not save synthesis preferences: ")..tostring(why) end
    local data=encode(s)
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
    if values.onlyTwoSkills and s.wantedEnabled then
        return nil,tr("请先关闭开放稀有图鉴。","Turn off Unlock Rare Entries first.")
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
    if values.onlyTwoSkills~=nil then s.onlyTwoSkills=values.onlyTwoSkills end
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
function Store:enableWanted(enabled,expectedGeneration)
    local s,err=self:read()
    if not s then return nil,err end
    if type(enabled)~="boolean" or s.generation~=expectedGeneration then
        return nil,tr("设置已变化，请重新打开目标列表。","Settings changed. Reopen the monster goal list.")
    end
    if enabled and s.onlyTwoSkills then
        return nil,tr("请先关闭配对规则中的「只考虑两条技能树」。","Turn off Exactly two talent trees in Pairing rules first.")
    end
    if s.wantedEnabled==enabled and not s.legacyWanted then return s end
    s.wantedSpecies=enabled and (s.legacyWanted or s.wantedSpecies) or {}
    s.legacyWanted=nil
    if not enabled then s.treeLocks={} end
    s.wantedEnabled=enabled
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
function Store:quota(id,value)
    if not validId(id) or id==onlyTwoKey or id==allowMaxPlusKey or id==retiredRankKey or id==minLevelKey or id==pauseKey or id==enhancementKey or id:sub(1,#priorityKey)==priorityKey or
        id==wantedEnabledKey or id==rareConsentKey or id==wantedLimitsKey or id:sub(1,#treeKey)==treeKey or id:sub(1,#wantedKey)==wantedKey or id:sub(1,#retiredKeptKey)==retiredKeptKey or (value~=nil and not range(value,99)) then return nil,tr("技能预留数值无效", "Invalid talent reserve quantity.") end
    local s,err=self:read()
    if not s then return nil,err end
    s.overrides[id]=value
    return publish(self,s)
end
function Store:pauseQuotas(paused)
    if type(paused)~="boolean" then return nil,tr("技能预留状态无效", "Invalid talent reserve state.") end
    local s,err=self:read()
    if not s then return nil,err end
    s.quotasPaused=paused
    return publish(self,s)
end
return M
