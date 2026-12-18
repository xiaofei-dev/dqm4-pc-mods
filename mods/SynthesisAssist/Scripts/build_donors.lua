-- Only the innate talent on a recruit is certain. Random sub-talents and
-- co-op egg rewards must never turn into a request to catch another copy.
local paths=require("scout_path")
local roster=require("build_roster")
local graph=require("species_route_graph")
local locale=require("synth_locale")
local M={}
local catalogs=setmetatable({},{__mode="k"})
local function index(db)
    if catalogs[db] then return catalogs[db] end
    local trees={}
    for kind,row in pairs(db.species or {}) do
        local id=row.innate
        if id and id~="" and id~="None" and roster.playable(db,kind) then
            trees[id]=trees[id] or {}
            table.insert(trees[id],kind)
        end
    end
    catalogs[db]=trees
    return trees
end

function M.sources(db,treeId,raw,moleDlc,context)
    local candidates=index(db)[treeId]
    if not candidates then return {} end
    local c=context or require("wanted_view").guidanceContext(raw,db,nil,nil,nil,moleDlc)
    local result,cost={},{}
    for _,kind in ipairs(candidates) do
        local source=paths.source(c,kind)
        if source then
            cost[kind]=(source.mole and 0 or 10)+graph.grade(db.species[kind].rank)
            result[#result+1]=kind
        end
    end
    table.sort(result,function(a,b)
        if cost[a]~=cost[b] then return cost[a]<cost[b] end
        return a<b
    end)
    return result
end

local messages={
    ["zh-Hans"]={"等待技能","先取得所缺技能，暂缓本体与血统合成。","获取途径待确认"},
    ["zh-Hant"]={"等待技能","先取得所缺技能，暫緩本體與血統合成。","取得途徑待確認"},
    en={"Need talent","Get the missing talents first. Species and lineage synthesis is on hold.","Source unconfirmed"},
    fr={"Talent requis","Obtenez les talents manquants avant de synthétiser le monstre et sa lignée.","Source à confirmer"},
    it={"Serve talento","Ottieni i talenti mancanti prima di sintetizzare il mostro e la sua stirpe.","Fonte da verificare"},
    de={"Talent fehlt","Besorge zuerst die fehlenden Talente. Monster- und Abstammungssynthese pausiert.","Quelle unbekannt"},
    es={"Falta talento","Consigue los talentos que faltan antes de sintetizar el monstruo y su linaje.","Origen sin confirmar"},
    ja={"スキル待ち","不足スキルを先に入手してください。本体と血統の配合は保留中です。","入手先未確認"},
    ko={"스킬 필요","부족한 스킬을 먼저 획득하세요. 본체와 혈통 배합은 보류 중입니다.","획득처 미확인"},
}

function M.title(db,id)
    local row=db.skills and db.skills[id]
    if row and row.name then return row.name end
    local catalog=require("catalog")
    if catalog.skillKey then
        local _,text=catalog.skillKey(db,id)
        if text then return text end
    end
    return id
end

function M.unknown()
    return (messages[locale.current()] or messages.en)[3]
end

-- A booster line can be started from a random secondary talent. These
-- recruits have ordinary, all-day field encounters. Keep them OUT of
-- sources(): owning the species alone cannot pay a talent requirement.
local randomBoosters={
    ["HPアップ"]="コドラ",["MPアップ"]="メーダ",
    ["攻撃力アップ"]="リップス",["守備力アップ"]="ぐんたいガニ",
    ["すばやさアップ"]="ギズモ",["かしこさアップ"]="おおがらす",
}
local randomHint={
    ["zh-Hans"]="捕获%s，核对随机技能",["zh-Hant"]="捕獲%s，核對隨機技能",
    en="Scout %s and check its random talent",fr="Recrutez %s et vérifiez son talent aléatoire",
    it="Recluta %s e verifica il talento casuale",de="%s anwerben und Zufallstalent prüfen",
    es="Recluta a %s y comprueba su talento aleatorio",ja="%sをスカウトし、ランダムスキルを確認",
    ko="%s 스카우트 후 무작위 스킬 확인",
}

function M.booster(db,id)
    local row=db.skills and db.skills[id]
    local key=row and row.catalogId or id
    if type(key)~="string" or not key:find("アップ",1,true) then return end
    local catalog=require("catalog")
    if catalog.skillKey then key=catalog.skillKey(db,id) end
    local stem=key and key:match("^(.-)[1-4]$")
    if randomBoosters[stem] then return stem,tonumber(key:sub(-1)) end
end

-- The workshop stores skill rows, the field tracker stores parallel arrays.
-- Even when the protection switches allow a favourite or a team member to
-- breed, pairing and batch validation never invest SP on that pair.
function M.needsInvestment(db,m,i)
    local skill=m.skills[i]
    local id=type(skill)=="table" and skill.id or skill
    local points=type(skill)=="table" and skill.points or m.points and m.points[i]
    local cap=db.maxPoints and db.maxPoints[id]
    return points==0 or type(points)=="number" and type(cap)=="number" and points<cap
end

function M.randomHint(db,id)
    local stem,tier=M.booster(db,id)
    local kind=randomBoosters[stem]
    local species=kind and db.species[kind]
    if not species then return end
    local code=locale.current()
    local site=require("scout_locations").lookup(kind,code)[1]
    if not site then return end
    local action=(randomHint[code] or randomHint.en):format(species.name or kind)
    return action,site.area,kind,tier>1 and M.title(db,stem.."1") or nil
end

-- A special distribution is a source hint, never a request to recruit
-- its owner. Keep it separate from both the wild and random talent pools.
function M.hint(db,id)
    local hint,area,portrait,root=M.randomHint(db,id)
    if hint then return hint,area,portrait,root end
    for _,kind in ipairs(index(db)[id] or {}) do
        local owner,action=paths.giftHint(db,kind)
        if owner then return owner,action,nil,nil,kind end
    end
    -- Use actual catalog pools when a random tree has no booster alias.
    local best,site
    for kind,s in pairs(db.species or {}) do
        for _,tree in ipairs(s.randomTalents or {}) do
            if tree==id and (not best or kind<best) and roster.playable(db,kind) then
                local loc=require("scout_locations").lookup(s.catalogId or kind,locale.current())[1]
                if loc then best,site=kind,loc.area end
            end
        end
    end
    if best then
        return (randomHint[locale.current()] or randomHint.en):format(db.species[best].name or best),site,best
    end
end

-- A checked report includes the native offspring offers. Do not overwrite
-- it with a roster-only estimate, even if a talent is absent right now.
function M.missing(item,db,index,raw,report,cache)
    if report and (report.missingSkills or not report.needsScan) then
        return report.missingSkills,report.missingSources
    end
    if index and index.recipes and index.recipes.nextSkills
        or not index and db.maxPoints and (db.evolutions or db.recipeGroups) then
        return require("build_skill_gate").check(item,db,index,raw,nil,cache)
    end
    -- A fresh field snapshot has no native synthesis tables. Only the
    -- known co-op trees establish a missing external ingredient here.
    local missing={}
    for _,id in ipairs(item.skills) do
        local tip=require("scout_talents").detail(raw,db,id,1,nil,true)
        if tip and tip.missing>0 then missing[#missing+1]=id end
    end
    if missing[1] then return missing,missing end
end

-- A missing final may have several recipes. Only request the leaves of
-- the selected route. Never describe a final fusion as a direct egg drop.
function M.blocked(ids,db,sourceIds,raw,moleDlc,policy)
    local words=messages[locale.current()] or messages.en
    local names,lines={},{}
    for _,id in ipairs(ids) do names[#names+1]=M.title(db,id) end
    lines[1]=locale.t("还需要技能 %s","Talents needed: %s"):format(table.concat(names," / "))
    local eggs,eggLabel={}
    for _,id in ipairs(sourceIds and sourceIds[1] and sourceIds or ids) do
        local tip=require("scout_talents").detail(raw or {},db,id,1,policy,true)
        if tip and tip.missing>0 then
            eggs[#eggs+1],eggLabel=tip.action,tip.label
        else
            local donor=M.sources(db,id,raw,moleDlc)[1]
            local action=donor and locale.t("捕获 %s × %d","Scout %s × %d"):format(db.species[donor].name,1)
            if not action then
                local hint,area,_,root=M.hint(db,id)
                if hint then action=(root and root.." · " or "")..hint.." · "..area end
            end
            lines[#lines+1]=M.title(db,id).." · "..(action or words[3])
        end
    end
    if #eggs>0 then
        lines[#lines+1]=table.concat(eggs," / ").." · "..eggLabel
    end
    lines[#lines+1]=words[2]
    return words[1],table.concat(lines,"\n")
end

function M.forecast(item,db,index,raw,report,policy,cache)
    if report and not report.needsScan then return report end
    local ids,sources=M.missing(item,db,index,raw,report,cache)
    if not ids then return report end
    local status,detail=M.blocked(ids,db,sources,raw,policy and policy.moleDlc,policy)
    return {missingSkills=ids,missingSources=sources,status=status,detail=detail,
        needsScan=true,body=report and report.body}
end
return M
