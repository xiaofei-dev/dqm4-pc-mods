-- Field snapshots omit breeding tables. These are the fixed egg trees and
-- their two generations of all-max fusions, not direct drops of the finals.
-- https://gamewith.jp/monsters4/594479 · https://game8.jp/dqm4/851704
local locale=require("synth_locale")
local tr=locale.t
local M={}
local sources={
    ["かけだし術士"]=true,["ダークファイター"]=true,["竜の片鱗"]=true,["風の舞"]=true,
    ["スーパーガードSP"]=true,["ウルトラガードSP"]=true,["ミラクルガードSP"]=true,
}
local recipes={
    ["混沌術士"]={"かけだし術士","ダークファイター"},
    ["黒騎士"]={"ダークファイター","竜の片鱗"},
    ["のぼり竜"]={"竜の片鱗","風の舞"},
    ["光の踊り子"]={"かけだし術士","風の舞"},
    ["覚醒術士"]={"混沌術士","黒騎士"},
    ["剣聖"]={"黒騎士","光の踊り子"},
    ["覇竜"]={"混沌術士","のぼり竜"},
    ["天舞"]={"のぼり竜","光の踊り子"},
}

local messages={
    ["zh-Hans"]={"在线共斗 · 难度 3 或活动","孵化奖励蛋（随机）","材料技能加满 SP 后合成","两条分支都需要，记得保留"},
    ["zh-Hant"]={"線上共鬥 · 難度 3 或活動","孵化獎勵蛋（隨機）","材料技能加滿 SP 後合成","兩條分支都需要，記得保留"},
    en={"Online co-op · Difficulty 3 or events","Hatch reward eggs (random)","Max each ingredient's SP, then synthesise","Keep for both branches"},
    fr={"Coop en ligne · Niveau 3 ou événements","Faites éclore les œufs gagnés (aléatoire)","Maximisez les points de chaque talent avant la synthèse","À garder pour les deux branches"},
    it={"Co-op online · Difficoltà 3 o eventi","Schiudi le uova premio (casuale)","Porta i talenti al massimo prima della sintesi","Conserva per entrambi i rami"},
    de={"Online-Koop · Stufe 3 oder Events","Belohnungseier ausbrüten (zufällig)","Vor der Synthese beide Talente maximieren","Für beide Zweige behalten"},
    es={"Cooperativo en línea · Dificultad 3 o eventos","Incuba los huevos de recompensa (al azar)","Maximiza cada talento antes de sintetizar","Reserva para ambas ramas"},
    ja={"オンライン共闘 · つよさ3 またはイベント","報酬のタマゴを孵化（ランダム）","素材スキルのSPを最大にして配合","両方に必要なため残す"},
    ko={"온라인 협동 · 난이도 3 또는 이벤트","보상 알 부화 (무작위)","재료 스킬의 SP를 최대로 올린 뒤 배합","두 경로 모두에 필요하니 보존"},
}

local function key(db,id)
    local row=db.skills and db.skills[id]
    local k=row and row.catalogId or id
    if type(k)~="string" then return end
    if k:sub(-6)=="ＳＰ" then k=k:sub(1,-7).."SP" end
    if sources[k] or recipes[k] then return k end
end

local function name(db,k)
    local catalog=require("catalog")
    if catalog.skillKey then
        local _,text=catalog.skillKey(db,k)
        if text then return text end
    end
    return db.skills and db.skills[k] and db.skills[k].name or k
end

local function guarded(m,p)
    return not not (p.protectFavorite~=false and m.favorite
        or p.protectTeam~=false and (m.party or m.reserve))
end

local function marked(m)
    return not not (m.favorite or m.party or m.reserve)
end

-- The field's lightweight snapshot has flags, but no talent trees.
-- A party reorder does not matter. A change to automatic SP eligibility
-- matters only for a lower tier that still needs investment.
function M.watch(raw,db,policy,goal,needs)
    local keys,watch,exact,bodies={},{},{},{}
    local function visit(k)
        if not k or keys[k] then return end
        keys[k]=true
        for _,source in ipairs(recipes[k] or {}) do visit(source) end
    end
    for _,b in pairs(policy.builds or {}) do
        if b.species then bodies[b.species]=true end
        for _,id in ipairs(b.skills) do exact[id]=true;visit(key(db,id)) end
    end
    local donors=require("build_donors")
    local lines={}
    for id in pairs(needs or {}) do
        exact[id]=true
        local stem,tier=donors.booster(db,id)
        if stem then lines[stem]=math.max(lines[stem] or 0,tier) end
    end
    local upgrades=next(lines)~=nil
    if goal then visit(key(db,goal.target)) end
    if not (next(keys) or next(bodies) or next(exact)) then return end
    for _,m in ipairs(raw.monsters) do
        -- A spare can have the same species as the proposed donor without
        -- its talent. A different species may carry it as a secondary tree.
        local species=db.species[m.kind]
        local relevant=bodies[m.kind] or (species and exact[species.innate])
        local investment=false
        if upgrades or not relevant then
            for i,t in ipairs(m.skills or {}) do
                local id=type(t)=="table" and t.id or t
                relevant=relevant or exact[id] or keys[key(db,id)]
                if upgrades then
                    local stem,tier=donors.booster(db,id)
                    if lines[stem] and tier<lines[stem] then
                        relevant=true
                        if donors.needsInvestment(db,m,i) then investment=true;break end
                    end
                elseif relevant then break end
            end
        end
        if relevant then
            local held=guarded(m,policy)
            watch[m.id]=investment and {held=held,marked=marked(m)} or held
        end
    end
    if next(watch) then return watch end
end

function M.changed(watch,m,policy)
    if not watch or watch[m.id]==nil or m.favorite==nil and m.party==nil and m.reserve==nil then return false end
    local old=watch[m.id]
    if type(old)=="table" then
        return old.held~=guarded(m,policy) or old.marked~=marked(m)
    end
    return old~=guarded(m,policy)
end

-- Use exact talent IDs. A lower tier can help produce a missing higher
-- one, but sharing a reserve counter does not make them interchangeable.
local function inventory(raw,db,policy,donor)
    local stock,protected,completed={},{},0
    for _,m in ipairs(raw.monsters or {}) do
        -- A protected monster contributes to total ownership, but its
        -- talents cannot supply another build or a missing fusion.
        local held=m.completed or policy and ((policy.buildLocks or {})[m.id] or (policy.buildAnchors or {})[m.id]
            or (policy.blockedParents or {})[m.id]
            or guarded(m,policy)
            or m.protected and not (m.favorite or m.party or m.reserve))
        local pool=held and protected or stock
        for _,t in ipairs(m.skills or {}) do
            local k=key(db,type(t)=="table" and t.id or t)
            if k then pool[k]=(pool[k] or 0)+1 end
            if donor and donor==k and m.completed then completed=completed+1 end
        end
    end
    return stock,protected,completed
end

-- Stop at owned intermediates. Shared base talents can be kept when
-- learning a fusion. Name each missing source once rather than implying a
-- fixed egg yield, or sending the player for a second copy unnecessarily.
local function describe(db,stock,target,n,protected)
    if n<=0 then return end
    local words=messages[locale.current()]
    local missing,lines,seen,shared,steps={},{},{},{},0
    local eggTalents={}
    local blocked,listed={},{}
    local function visit(k,amount)
        local node={name=name(db,k)}
        if amount>0 and protected[k] and not listed[k] then
            blocked[#blocked+1],listed[k]=node.name,true
        end
        if sources[k] then
            if seen[k]~=nil then shared[#shared+1]=node.name end
            if amount>0 and not seen[k] then
                missing[#missing+1],eggTalents[#eggTalents+1]=node.name,k
            end
            seen[k]=seen[k] or amount>0
        end
        if amount<=0 then
            node.state,node.caption="owned",tr("已持有","Owned")
            return node
        elseif sources[k] then
            node.state,node.caption="scout",words[1]
            return node
        end
        local pair=recipes[k]
        node.state="later"
        node.first=visit(pair[1],amount-(stock[pair[1]] or 0))
        node.second=visit(pair[2],amount-(stock[pair[2]] or 0))
        steps=steps+amount
        local sp=sources[pair[1]] and " (100 SP)" or " (200 SP)"
        lines[#lines+1]=node.first.name..sp.." + "..node.second.name..sp.." → "..node.name
        return node
    end
    local picture=visit(target,n)
    local label,action=words[3],lines[1]
    if missing[1] then
        label=words[1].." · "..words[2]
        action=table.concat(missing," / ")
        if lines[1] then table.insert(lines,1,words[3]) end
        table.insert(lines,1,action)
    end
    if shared[1] then lines[#lines+1]=shared[1].." · "..words[4] end
    local reason
    if blocked[1] then
        reason=tr("已保护","Protected parent").." · "..table.concat(blocked," / ")
        lines[#lines+1]=reason
    end
    return {label=label,action=action,text=table.concat(lines,"\n"),missing=#missing,steps=steps,eggTalents=eggTalents,
        reason=reason,picture=picture.first and picture or nil}
end

function M.detail(raw,db,id,copies,policy,forBuild)
    local k=key(db,id)
    if not k then return end
    -- A completed copy counts towards an ownership goal. For a new build,
    -- the very same talent needs another carrier or its own recipe.
    local stock,protected,completed=inventory(raw,db,policy,forBuild and k)
    return describe(db,stock,k,(copies or 1)-(stock[k] or 0)-(protected[k] or 0)+completed,protected)
end

-- Retain only the requested quantity and identity for this play session.
-- Never keep a scan, its closures, or an engine object for a field task.
function M.goal(search)
    local goal=search.talentGoal or search.goal or search.config
    if not goal or not search.raw or type(goal.target)~="string" or not goal.copies then return end
    return {target=goal.target,copies=goal.copies,session=search.raw.pairSession}
end

local function owned(raw,id)
    local n=0
    for _,m in ipairs(raw.monsters or {}) do
        for _,t in ipairs(m.skills or {}) do
            if (type(t)=="table" and t.id or t)==id then n=n+1;break end
        end
    end
    return n
end

-- Keep one task for a co-op final, including its full recipe and the
-- ingredients still missing. Other talents request just the absent leaves
-- of the selected route, never all alternatives or a second body.
function M.waiting(db,ids,leaves,claims)
    claims.buildNeeds=claims.buildNeeds or {}
    claims.buildTalentCounts=claims.buildTalentCounts or {}
    claims.external=claims.external or {}
    local covered={}
    local function include(k)
        if covered[k] then return end
        covered[k]=true
        for _,part in ipairs(recipes[k] or {}) do include(part) end
    end
    local function request(id)
        claims.buildNeeds[id]=true
        claims.buildTalentCounts[id]=(claims.buildTalentCounts[id] or 0)+1
    end
    for _,id in ipairs(ids) do
        local k=key(db,id)
        if k then include(k);request(id) end
    end
    for _,id in ipairs(leaves or ids) do
        local k=key(db,id)
        if not covered[k] then
            request(id)
            if not k then claims.external[id]=(claims.external[id] or 0)+1 end
        end
    end
end

local function addExternal(items,raw,db,demand,moleDlc)
    local donors=require("build_donors")
    local ids,context={}
    for id in pairs(demand) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local title=donors.title(db,id)
        local kind=donors.sources(db,id,raw,moleDlc,context)[1]
        local row
        if kind then
            context=context or require("wanted_view").guidanceContext(raw,db,nil,nil,nil,moleDlc)
            row=require("route_advice").replacements(context,{{id=kind,n=demand[id]}})[1]
        end
        if row then
            row.reason=title
            row.brief=title.." · "..row.brief
            row.text=title.." · "..row.text
        else
            local hint,area,portrait,root,gift=donors.hint(db,id)
            if root then title=root.." → "..title end
            local source=hint or donors.unknown()
            local text=title.." · "..source..(area and " · "..area or "")
            row={kind="\0talent:"..id,mode="talent",count=demand[id],name=title,portraitKind=portrait,giftSource=gift,
                action=source,location=area or tr("技能目标","Talent goal"),brief=text,text=text}
        end
        items[#items+1]=row
    end
end

function M.append(raw,db,policy,goal,claims,sections,moleDlc)
    if not goal and not claims.buildTalentCounts then return end
    local wanted,items={},{}
    for id,n in pairs(claims.buildTalentCounts or {}) do
        local k=key(db,id)
        if k then wanted[k]=n end
    end
    if goal then
        local k=key(db,goal.target)
        -- A standalone goal is a total owned quantity, not an extra copy
        -- on top of every concurrent build which wants the same talent.
        if k then
            local stock,protected=inventory(raw,db)
            local have=(stock[k] or 0)+(protected[k] or 0)
            if goal.copies>have then wanted[k]=math.max(wanted[k] or 0,goal.copies-have) end
        else
            local gap=goal.copies-owned(raw,goal.target)-((claims.buildTalentCounts or {})[goal.target] or 0)
            if gap>0 then
                local sources=require("build_donors").sources(db,goal.target,raw,moleDlc)
                if sources[1] then
                    local c=require("wanted_view").guidanceContext(raw,db,nil,nil,nil,moleDlc)
                    items=require("route_advice").replacements(c,{{id=sources[1],n=gap}})
                end
            end
        end
    end
    if next(wanted) then
        local keys,stock,protected={},inventory(raw,db,policy)
        for k in pairs(wanted) do keys[#keys+1]=k end
        table.sort(keys)
        for _,k in ipairs(keys) do
            local tip=describe(db,stock,k,wanted[k],protected)
            local title=name(db,k)
            local brief=title.." · "..tip.action
            items[#items+1]={kind="\0talent:"..k,mode="talent",count=wanted[k],name=title,
                action=tip.action,location=tip.label,reason=tip.reason,eggTalents=tip.eggTalents,
                brief=brief,text=title.." · "..tip.label.."\n"..tip.text}
        end
    end
    if claims.external then addExternal(items,raw,db,claims.external,moleDlc) end
    if items[1] then
        claims.trackTalents=true
        local pos=#sections+1
        if claims.external and sections[pos-1] and sections[pos-1].buildTasks then pos=pos-1 end
        table.insert(sections,pos,{label=tr("技能目标","Talent goal"),role="gold",scouting=true,talentTasks=true,members=items})
    end
end
return M
