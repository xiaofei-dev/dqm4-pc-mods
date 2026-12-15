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

-- Use exact talent IDs. A lower tier can help produce a missing higher
-- one, but sharing a reserve counter does not make them interchangeable.
local function inventory(raw,db,policy)
    local stock={}
    for _,m in ipairs(raw.monsters or {}) do
        if not policy or not ((policy.buildLocks or {})[m.id] or (policy.buildAnchors or {})[m.id]) then
            for _,t in ipairs(m.skills or {}) do
                local k=key(db,type(t)=="table" and t.id or t)
                if k then stock[k]=(stock[k] or 0)+1 end
            end
        end
    end
    return stock
end

-- Stop at owned intermediates. Shared base talents can be kept when
-- learning a fusion. Name each missing source once rather than implying a
-- fixed egg yield, or sending the player for a second copy unnecessarily.
local function describe(db,stock,target,n)
    if n<=0 then return end
    local words=messages[locale.current()]
    local missing,lines,seen,shared,steps={},{},{},{},0
    local function visit(k,amount)
        local node={name=name(db,k)}
        if sources[k] then
            if seen[k]~=nil then shared[#shared+1]=node.name end
            if amount>0 and not seen[k] then missing[#missing+1]=node.name end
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
    return {label=label,action=action,text=table.concat(lines,"\n"),missing=#missing,steps=steps,
        picture=picture.first and picture or nil}
end

function M.detail(raw,db,id,copies,policy)
    local k=key(db,id)
    if not k then return end
    local stock=inventory(raw,db,policy)
    return describe(db,stock,k,(copies or 1)-(stock[k] or 0))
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
            local have=inventory(raw,db)[k] or 0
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
        local keys,stock={},inventory(raw,db,policy)
        for k in pairs(wanted) do keys[#keys+1]=k end
        table.sort(keys)
        for _,k in ipairs(keys) do
            local tip=describe(db,stock,k,wanted[k])
            local title=name(db,k)
            local brief=title.." · "..tip.action
            items[#items+1]={kind="\0talent:"..k,mode="talent",count=wanted[k],name=title,
                action=tip.action,location=tip.label,brief=brief,text=title.." · "..tip.label.."\n"..tip.text}
        end
    end
    if items[1] then
        claims.trackTalents=true
        sections[#sections+1]={label=tr("技能目标","Talent goal"),role="gold",scouting=true,talentTasks=true,members=items}
    end
end
return M
