-- A species reference and an individual training check are different
-- views of the same slot. Never infer an individual from the species alone.
local tr=require("synth_locale").t
local peak=require("build_peak")
local M={}
local limitations={
    ["zh-Hans"]="用本体作亲本达不到 10 分。可另配双亲，或改选本系能加分的属性",
    ["zh-Hant"]="用本體作親本無法達到 10 分。可另配雙親，或改選本系能加分的能力",
    en="Breeding this monster again cannot give 10/10. Try two other parents or choose a stat its family boosts",
    fr="Avec ce monstre comme parent, le score reste sous 10. Choisissez deux autres parents ou un attribut favorisé par sa famille",
    de="Mit diesem Monster als Elternteil sind 10 Punkte unmöglich. Wähle zwei andere Eltern oder einen Wert mit Familienbonus",
    it="Con questo mostro come genitore non si arriva a 10. Prova due genitori diversi o una statistica favorita dalla famiglia",
    es="Con este monstruo como progenitor no se llega a 10. Prueba con otros dos o elige un atributo de su familia",
    ja="この種を親にすると10点に届きません。別の親2体を使うか、この系統が得意な能力に変更してください",
    ko="이 몬스터를 부모로 쓰면 10점에 도달할 수 없습니다. 다른 부모 두 마리나 이 계통의 보너스 능력치를 선택하세요",
}
local function limitation(family,focus,words)
    if not family or peak.included(focus,family) then return end
    local alternatives={}
    for i,name in ipairs(words[1]) do
        if peak.included(i,family) then alternatives[#alternatives+1]=name end
    end
    return (limitations[require("synth_locale").current()] or limitations.en).." · "..table.concat(alternatives," / ")
end

function M.make(b,db,m,mode,rebuilding)
    local species=db.species[b.species]
    if not species then return end
    local ref=require("monster_traits").get(species.catalogId or b.species)
    local words=require("build_peak_text")()
    local focus,size=peak.default(b,db)
    local title,lineage=peak.title(b,db),peak.lineageGoal(b,db)
    local card={focus=focus,size=size,goal=title.."\n"..lineage,title=title,lineageGoal=lineage,
        label=tr("基础能力上限","Base stat caps"),stats={},traits={}}
    local map=peak.families(db)
    local family=peak.family(map,b.species)
    local spec={species=b.species,focus=focus,secondary=b.secondary}
    card.goalScore=peak.goalScore(spec,map)
    local extra=require("build_secondary").describe(spec,map,m and m.kind==b.species and m or nil)
    if extra then
        card.secondary,card.secondaryGoal,card.secondaryScore=extra.stat,extra.target,extra.score
        card.secondaryLine,card.secondaryMet=extra.line,extra.met
        card.secondaryPending=m and m.kind==b.species and not extra.met or false
    end
    card.cap=require("synthesis_priorities").cap(require("species_route_graph").grade(species.rank))
    local info=require("build_progress")
    local example=info.example(spec,db)
    if example and extra then card.secondaryExample=info.copy()[5].." · "..example
    elseif example then card.warning=info.copy()[5].." · "..example
    elseif card.goalScore==10 then card.warning=limitation(family,focus,words) end
    if ref then
        for i,v in ipairs(ref.stats) do card.stats[i]={label=words[1][i],value=v} end
        for _,group in ipairs(size=="L" and {ref.S,ref.L} or {ref.S}) do
            for _,trait in ipairs(group) do card.traits[#card.traits+1]=trait.name end
        end
    end
    if m and m.kind==b.species then
        card.uid=m.id
        rebuilding=rebuilding or b.rework
        if not rebuilding then card.trainingNotice=m.trainingNotice end
        -- Display the active rebuild's current stats separately from its item hints.
        card.growth=require("build_growth").section(m,db,b,mode,rebuilding)
        if card.secondaryPending then card.growth.role="warn" end
        card.plus=m.plus
        card.score=peak.score(focus,m.parents,m.grandparents,map)
        if card.score and card.score>=card.goalScore then card.warning=nil end
    end
    return card
end

-- Scale only the contents of individual cells. Long localizations must
-- not change the window's desired width or push later columns offscreen.
local function cells(d,list,values,weights,role,head,attach,horizontal,fit)
    local U=require("mh.ui")
    local line=U.construct("HorizontalBox")
    attach(list,line,head and 3 or 2)
    for i,text in ipairs(values) do
        local ink=role[i] or (head and "hint" or "text")
        local label=d.label(tostring(text),head and 11 or 12,ink)
        if ink=="ok" or ink=="value" then d.strong(label) end
        local aligned=fit(label.w,i==1 and 1 or 3)
        local slot=U.fill(horizontal(line,U.sized(aligned,nil,head and 17 or 19),i==#values and 0 or 4))
        slot:SetSize({SizeRule=1,Value=weights[i] or 1})
    end
end

-- The slot overview, list details and recommendation sheet use identical
-- columns. Keep the digit edge fixed even when a translated name is long.
function M.stats(d,list,card,attach,horizontal,fit)
    local U=require("mh.ui")
    for first=1,4,3 do
        local row=U.construct("HorizontalBox")
        attach(list,row,3)
        for i=first,first+2 do
            local v=card.stats[i]
            local pair=U.construct("HorizontalBox")
            U.fill(horizontal(row,pair,i==first+2 and 0 or 10))
            local label=d.label(v.label,11,"hint")
            local value=d.label(tostring(v.value),12,i==card.focus and "ok" or i==card.secondary and "value" or "text")
            if i==card.focus or i==card.secondary then d.strong(value) end
            U.fill(horizontal(pair,U.sized(fit(label.w,1),nil,19),3)):SetSize({SizeRule=1,Value=1.6})
            U.fill(horizontal(pair,U.sized(fit(value.w,3),nil,19)))
        end
    end
end

function M.draw(d,list,card,showGoal,attach,horizontal,fit,wrap)
    if showGoal then
        attach(list,wrap(d.strong(d.label(card.title,13,"ok"))),3)
        if card.secondaryLine then attach(list,wrap(d.strong(d.label(card.secondaryLine,12,"value"))),3) end
        if card.status then attach(list,wrap(d.strong(d.label(card.status,13,card.trained and "ok" or "value"))),2) end
        if card.nextStep then attach(list,wrap(d.strong(d.label(card.nextStep,13,"gold"))),3) end
    end
    if #card.stats~=6 then
        attach(list,wrap(d.label(require("monster_effects").copy(require("synth_locale").current()).unavailable,12,"hint")),4)
        return
    end
    attach(list,wrap(d.label(card.label,11,"hint")),1)
    M.stats(d,list,card,attach,horizontal,fit)
    if #card.traits>0 then
        attach(list,wrap(d.label(tr("固有特性","Innate traits").." · "..card.size.."   "..table.concat(card.traits," / "),11,"hint")),5)
    end
    if card.growth then
        attach(list,wrap(d.label(card.growth.label,12,card.growth.role)),4)
    end
    if card.warning then attach(list,wrap(d.label(card.warning,12,"warn")),6) end
end

function M.table(d,list,section,attach,horizontal,fit,wrap,width)
    -- At minimum width seven or eight columns leave too little per heading.
    -- Repeat stat names in the second block so the player can still read
    -- each deficit and seed count after scrolling past the first block.
    local forecast=section.levelForecast
    local split=width and width<(forecast and 440 or 380)
    local weights=split and {1.28,1,1,1,1} or forecast and {1.2,.82,.87,1.05,.87,1,1,.91}
        or {1.34,1,.84,1,.84,1,.91}
    local growth=require("build_growth")
    local function values(v,ink,head)
        cells(d,list,v,weights,ink,head,attach,horizontal,fit)
    end
    local h=section.headers
    values(split and {h[1],h[2],h[3],h[4]} or h,{},true)
    local rows,colors={},{}
    for i,r in ipairs(section.growth.rows) do
        local row=growth.cells(section,i)
        local ink={[2]=r.score and r.score>=(r.goal or 10) and "ok" or "hint",[4]="value"}
        local projection=forecast and forecast.rows[i]
        local gap=projection and projection.gap or not forecast and r.gap
        if forecast then ink[6]="hint" end
        ink[#h-1]=not gap and "hint" or gap>0 and "gold" or projection and projection.approx and "value" or "ok"
        rows[i],colors[i]=row,ink
        values(split and {row[1],row[2],row[3],row[4]} or row,ink,false)
    end
    if split then
        values({h[1],table.unpack(h,5)}, {},true)
        for i,row in ipairs(rows) do
            local ink=colors[i]
            values({row[1],table.unpack(row,5)},{[3]=ink[6],[4]=ink[7]},false)
        end
    end
    if section.caption then attach(list,wrap(d.label(section.caption,11,"hint")),6) end
end
return M
