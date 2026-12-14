local tr = require("synth_locale").t
-- Count original living carriers once per individual. A child born in this batch
-- never creates extra permission to consume another original carrier.
local M={}
-- The executable cap is 100 only for the explicitly enabled top setting.
function M.effectiveMax(p)
    return math.min(p.maxPlus or 0,p.protectMaxPlus==false and 100 or 99)
end
function M.copy(p)
    if p==nil then p={} end
    if type(p)~="table" then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
    local minLevel=p.minLevel
    if minLevel==nil then minLevel=10 end
    if math.type(minLevel)~="integer" or minLevel<10 or minLevel>100 then return nil,tr("最低亲本等级须为 10 到 100", "Minimum parent level must be between 10 and 100.") end
    local max=p.maxPlus
    if max==nil then max=0 end
    local gap=p.maxPointGap
    if math.type(max)~="integer" or max<0 or max>100 or
        (gap~=nil and (math.type(gap)~="integer" or gap<0 or gap>9999)) or
        (p.onlyTwoSkills~=nil and type(p.onlyTwoSkills)~="boolean") or
        (p.wantedIgnoreLimits~=nil and type(p.wantedIgnoreLimits)~="boolean") or
        (p.protectTeam~=nil and type(p.protectTeam)~="boolean") or
        (p.protectMaxPlus~=nil and type(p.protectMaxPlus)~="boolean") or
        (p.protectFavorite~=nil and type(p.protectFavorite)~="boolean") or
        (p.thresholds~=nil and type(p.thresholds)~="table") then return nil,tr("亲本保护设置无效", "Invalid parent protection settings.") end
    max=M.effectiveMax(p)
    local result={minLevel=minLevel,maxPlus=max,maxPointGap=gap,onlyTwoSkills=p.onlyTwoSkills==true,protectTeam=p.protectTeam~=false,
        protectFavorite=p.protectFavorite~=false,protectMaxPlus=max<100,
        thresholds={},wantedSpecies=not p.onlyTwoSkills and p.wantedSpecies or {},
        wantedIgnoreLimits=p.wantedIgnoreLimits==true and not p.onlyTwoSkills}
    for id,n in pairs(p.thresholds or {}) do
        if type(id)~="string" or id=="" or math.type(n)~="integer" or n<0 then return nil,tr("技能预留设置无效", "Invalid talent reserve settings.") end
        if n>0 then result.thresholds[id]=n end
    end
    if next(result.thresholds) then result.materialClaims=p.materialClaims end
    return result
end
local function tree(s)
    if type(s)=="table" then return s.id end
    return s
end
function M.validTrees(skills,onlyTwo)
    if type(skills)~="table" then return false end
    local n=#skills
    if n<1 or n>3 or (onlyTwo and n~=2) then return false end
    for i=1,n do
        local id=tree(skills[i])
        if type(id)~="string" and math.type(id)~="integer" then return false end
        if type(id)=="string" and (id=="" or id:find("%z")) then return false end
        for j=1,i-1 do if id==tree(skills[j]) then return false end end
    end
    return true
end
function M.stock(monsters)
    local result={}
    for _,m in ipairs(monsters) do
        local seen={}
        for _,s in ipairs(m.skills) do
            local id=tree(s)
            if id and not seen[id] then result[id]=(result[id] or 0)+1; seen[id]=true end
        end
    end
    return result
end
function M.capStock(stock,original)
    if not original then return stock end
    local capped={}
    for id,n in pairs(stock) do capped[id]=math.min(n,original[id] or 0) end
    return capped
end
function M.budget(stock,p)
    local result={}
    for id,n in pairs(p.thresholds) do result[id]=math.max(0,(stock[id] or 0)-n) end
    return result
end
function M.flags(m,p)
    if m.protected~=false and not (m.protected==true and (m.party or m.reserve or m.favorite)) then return false end
    return not (p.protectTeam and (m.party or m.reserve)) and not (p.protectFavorite and m.favorite)
end
-- Use this wider policy for finding and explaining rare recipes. Only forRow
-- can authorize executing one, and only for a currently selected target.
function M.routePolicy(p)
    local route={}
    for k,v in pairs(p) do route[k]=v end
    route.maxPlus,route.protectMaxPlus,route.maxPointGap=100,false,nil
    return route
end
function M.forRow(p,row)
    if row and row.wantedTarget and p.wantedIgnoreLimits and not p.onlyTwoSkills then
        for _,id in ipairs(p.wantedSpecies or {}) do
            if row.wantedTarget==id then return M.routePolicy(p) end
        end
    end
    return p
end
function M.structural(m,p)
    return m and math.type(m.level)=="integer" and m.level>=(p.minLevel or 10) and math.type(m.plus)=="integer"
        and m.plus>=0 and m.plus<=M.effectiveMax(p) and M.validTrees(m.skills,p.onlyTwoSkills)
end
function M.eligible(m,p,quota)
    -- A talent floor protects copies, not every individual carrying one.
    return M.structural(m,p) and M.flags(m,p)
end

-- Mirrors eligibility in a fixed order so the rows add up to the roster.
-- SP distance is pair-specific and must never count as a rejected monster.
function M.explain(monsters,p,blocked)
    local c={total=#monsters,eligible=0,level=0,atLevel=0,maxPlus=0,maxed=0,favorite=0,
        team=0,trees=0,locked=0,other=0,minLevel=p.minLevel or 10,plusCap=p.maxPlus,gap=p.maxPointGap}
    for _,m in ipairs(monsters) do
        if math.type(m.level)=="integer" and m.level>=c.minLevel then c.atLevel=c.atLevel+1 end
        local reason
        if math.type(m.level)~="integer" or math.type(m.plus)~="integer" or m.plus<0 then reason="other"
        elseif m.level<c.minLevel then reason="level"
        elseif p.protectTeam and (m.party or m.reserve) then reason="team"
        elseif p.protectFavorite and m.favorite then reason="favorite"
        elseif m.plus==100 and p.protectMaxPlus then reason="maxed"
        elseif m.plus>M.effectiveMax(p) then reason="maxPlus"
        elseif not M.validTrees(m.skills,p.onlyTwoSkills) then reason="trees"
        elseif not M.flags(m,p) then reason="other"
        elseif blocked and blocked[m.id] then reason="locked"
        else reason="eligible" end
        c[reason]=c[reason]+1
    end
    return c
end
local function points(m)
    if math.type(m.unspent)~="integer" or m.unspent<0 or type(m.skills)~="table" then return end
    local sum=m.unspent
    for _,s in ipairs(m.skills) do
        if type(s)~="table" or math.type(s.points)~="integer" or s.points<0 then return end
        sum=sum+s.points
    end
    return sum
end

-- Two distinct parents in the same band always pass the ordinary pair
-- filter, even if both carry the same talent. All other pairs use M.pair.
function M.replayBand(m,p,quota)
    if not M.eligible(m,p,quota) then return end
    for _,skill in ipairs(m.skills) do
        local available=quota[tree(skill)]
        if available and available<2 then return end
    end
    if not p.maxPointGap then return 0 end
    local sp=points(m)
    if sp then return sp//(p.maxPointGap+1) end
end
function M.numericLimits(a,b,p)
    if not a or not b then return end
    local cap=M.effectiveMax(p)
    local plus
    if p.protectMaxPlus~=false and (a.plus==100 or b.plus==100) then plus="maxed"
    elseif (a.plus and a.plus>cap) or (b.plus and b.plus>cap) then plus="maxPlus" end
    if p.maxPointGap then
        local x,y=points(a),points(b)
        return plus,x and y and math.abs(x-y)>p.maxPointGap
    end
    return plus,false
end
function M.pair(a,b,p,quota,debit,selected)
    if not M.eligible(a,p,quota) or not M.eligible(b,p,quota) or a.id==b.id then return false end
    if p.maxPointGap then
        local x,y=points(a),points(b)
        if not x or not y then return false end
        if math.abs(x-y)>p.maxPointGap then return false,"gap" end
    end
    if next(quota) then
        local need={}
        for _,m in ipairs({a,b}) do
            for _,s in ipairs(m.skills) do
                local id=tree(s)
                if quota[id] then
                    need[id]=(need[id] or 0)+1
                end
            end
        end
        -- Before the native preview, assume at most one return per tree.
        -- During verification only the actual child can offset its own
        -- parents' consumption, never an unrelated birth later in the batch.
        local returns={}
        if selected then
            for _,s in ipairs(selected) do returns[tree(s)]=true end
        end
        local slots=0
        for id,n in pairs(need) do
            if n>quota[id] then slots=slots+1 end
            local loss=n-((not selected or returns[id]) and 1 or 0)
            if loss>quota[id] or slots>3 then return false,"reserve" end
            need[id]=loss
        end
        if debit then for id,n in pairs(need) do quota[id]=quota[id]-n end end
    end
    return true
end
function M.limit(rows,context,provisional)
    if not context then return rows end
    local quota=M.budget(context.stock,context.policy)
    local allowed={}
    for _,row in ipairs(rows) do
        local a,b=context.originalById[row.a],context.originalById[row.b]
        local selected
        if not provisional then selected=row.skills or {} end
        if a and b and M.pair(a,b,M.forRow(context.policy,row),quota,true,selected) then
            allowed[#allowed+1]=row
        end
    end
    return allowed
end
return M
