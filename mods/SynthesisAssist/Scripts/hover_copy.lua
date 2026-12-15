-- Read-only talent hints. A recipe index lives as long as the planner's
-- immutable recipe table. Counts always come from the current snapshot.
local locale=require("synth_locale")
local H={}
local copy={
    -- Mastery cost, direct predecessor, direct successor, fusion example.
    en={"Mastery","Evolves from","Evolves into","Fusion example"},
    fr={"Maîtrise","Évolution de","Évolue en","Exemple de fusion"},
    it={"Padronanza","Deriva da","Si evolve in","Esempio di fusione"},
    de={"Beherrschung","Entsteht aus","Entwickelt sich zu","Fusionsbeispiel"},
    es={"Dominio","Evoluciona de","Evoluciona a","Ejemplo de fusión"},
    ["zh-Hans"]={"满树","进化自","可进化为","组合示例"},
    ["zh-Hant"]={"滿樹","進化自","可進化為","組合範例"},
    ja={"マスター","進化元","進化先","組み合わせ例"},
    ko={"마스터","진화 전","진화 후","조합 예시"},
}

local function name(db,id)
    local tree=db and db.skills and db.skills[id]
    local s=type(tree)=="table" and tree.name
    if locale.readableName(s) and s~="None" and not s:match("^%s*$") and not s:match("^#?%d+$") then return s end
end

local function count(n)
    if type(n)=="number" and n>=0 then return math.tointeger(n) end
end

local graphs=setmetatable({},{__mode="k"})
local function graphFor(recipes)
    if not recipes then return end
    if graphs[recipes] then return graphs[recipes] end
    local g={from={},to={},products={},uses={}}
    local function append(map,key,value)
        local list=map[key]
        if not list then list={}; map[key]=list end
        list[#list+1]=value
    end
    local function direct(a,b)
        if a==b then return end
        append(g.from,b,a)
        append(g.to,a,b)
    end
    local function recipe(out,groups)
        if #groups==1 then
            for _,id in ipairs(groups[1]) do direct(id,out) end
        elseif #groups>=2 and #groups<=6 then
            local item={out=out,groups=groups}
            append(g.products,out,item)
            local seen={}
            for _,group in ipairs(groups) do
                for _,id in ipairs(group) do
                    if not seen[id] then append(g.uses,id,item); seen[id]=true end
                end
            end
        end
    end
    for id,outputs in pairs(recipes.nextSkills or {}) do
        for _,out in ipairs(outputs) do direct(id,out) end
    end
    for key,outputs in pairs(recipes.special or {}) do
        local a,b=key:match("^([^%z]+)%z([^%z]+)$")
        if a and a~=b then
            for _,out in ipairs(outputs) do recipe(out,{{a},{b}}) end
        end
    end
    for out,groups in pairs(recipes.groups or {}) do recipe(out,groups) end
    for _,map in ipairs({g.from,g.to}) do
        for _,ids in pairs(map) do table.sort(ids) end
    end
    for _,items in pairs(g.uses) do
        table.sort(items,function(a,b) return a.out<b.out end)
    end
    graphs[recipes]=g
    return g
end

function H.prepare(db,index,stock,policy)
    return {db=db,caps=index and index.caps,graph=graphFor(index and index.recipes),
        stock=stock,policy=policy,routes={}}
end

-- Supply one real example, not the cross product of ingredient groups.
-- The game uses the first mastered, unused ID in each group. Passing over
-- an earlier ID excludes it from later groups, even if it appears again.
-- Stop on a large or ambiguous recipe rather than guessing an ingredient.
local function example(db,item,required)
    local groups=item.groups
    local used,excluded,chosen={},{},{}
    local remaining=128
    local function visit(i)
        if i>#groups then return not required or used[required] end
        for _,id in ipairs(groups[i]) do
            remaining=remaining-1
            if remaining<0 then return false end
            if not used[id] and not excluded[id] then
                local label=name(db,id)
                if label and id~=item.out then
                    used[id],chosen[i]=true,label
                    if visit(i+1) then return true end
                    used[id]=nil
                end
                if id==required then break end
                excluded[id]=i
            end
        end
        for _,id in ipairs(groups[i]) do
            if excluded[id]==i then excluded[id]=nil end
        end
        return false
    end
    if visit(1) then return table.concat(chosen," + ") end
end

local function routes(db,id,g,t)
    local lines={}
    for i,map in ipairs({g.from,g.to}) do
        local labels,seen={},{}
        for _,other in ipairs(map[id] or {}) do
            local label=name(db,other)
            if label and not seen[label] then
                labels[#labels+1]=label
                seen[label]=true
                if #labels==2 then break end
            end
        end
        if #labels>0 then lines[#lines+1]=t[i+1].."  "..table.concat(labels," / ") end
    end
    local function fusion(items,required)
        for _,item in ipairs(items or {}) do
            local target=name(db,item.out)
            local materials=target and example(db,item,required)
            if materials then
                lines[#lines+1]=t[4].."  "..materials.." → "..target
                return
            end
        end
    end
    fusion(g.products[id])
    fusion(g.uses[id],id)
    return table.concat(lines,"\n")
end

-- Pass the existing goal/reserve row or review change as the last argument.
-- A missing stock snapshot is different from a known inventory of zero.
function H.skill(db,id,context,row)
    local title=name(db,id)
    if not title then return end
    local c=context or {}
    if c.db and c.db~=db then c={} end
    if not row or (row.id and row.id~=id) then row={} end
    local lang=locale.current()
    local t=copy[lang] or copy.en
    local lines,stats={},{}
    local cap=count(c.caps and c.caps[id]) or count(db.maxPoints and db.maxPoints[id]) or count(row.cap)
    if cap and cap>0 then stats[#stats+1]=t[1].." "..cap.." SP" end
    local held=count(row.stageHeld) or count(row.held) or count(row.stockBefore)
    if not held and c.stock then held=count(c.stock[id] or 0) end
    if held then stats[#stats+1]=locale.t("持有","Owned").." "..held end
    local policy=c.policy or {}
    local configured=policy.configuredThresholds or policy.thresholds
    local root=policy.family and policy.family[id] or id
    local family=policy.families and policy.families[root]
    local shared=family and #family>1
    local minimum=count(row.quota)
    if not minimum and configured then minimum=count(configured[root] or 0) end
    if minimum and not shared then stats[#stats+1]=locale.t("预留","Minimum").." "..minimum end
    if #stats>0 then lines[#lines+1]=table.concat(stats," · ") end
    if shared then
        local total=row.stageHeld and count(row.held) or (c.stock and require("parent_policy").poolCount(c.stock,policy,id))
        local summary={}
        if total then summary[#summary+1]=locale.t("全线持有","Line total").." "..total end
        if minimum then summary[#summary+1]=locale.t("全线预留","Line minimum").." "..minimum end
        if #summary>0 then lines[#lines+1]=table.concat(summary," · ") end
    end
    if policy.quotasPaused and minimum and minimum>0 then
        lines[#lines+1]=locale.t("预留已暂停。","Reserves are paused.")
    elseif minimum and minimum>0 and policy.coopRare and (policy.coopRare[root] or policy.coopRare[id]) then
        lines[#lines+1]=locale.t("若无法保住预留份数，X 级路线也会跳过该配对。","Even X routes skip a pair if it would cost a protected copy.")
    end
    if c.graph then
        if c.language~=lang then c.routes={}; c.language=lang end
        if not c.routes[id] then c.routes[id]=routes(db,id,c.graph,t) end
        if c.routes[id]~="" then lines[#lines+1]=c.routes[id] end
    end
    if #lines==0 then return end
    return {title=title,text=table.concat(lines,"\n")}
end

return H
