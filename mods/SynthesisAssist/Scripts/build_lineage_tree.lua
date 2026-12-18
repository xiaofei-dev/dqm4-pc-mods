-- The diagram describes one stat's last two generations, not the special
-- recipe used to unlock a species. A future pairing is never a verified birth.
local locale=require("synth_locale")
local tr=locale.t
local peak=require("build_peak")
local labels=require("build_peak_text")
local grade=require("species_route_graph").grade
local enhancement=require("synthesis_priorities").enhancement
local M={}

local text={
    ["zh-Hans"]={"当前","本批预计","后续预计","四系加成","祖父母缺少","搭档","先让本体与另一个目标系配对，再补齐另两系。","仅计算属性血统，四体配方另行核验。","不计入本体血统"},
    ["zh-Hant"]={"目前","本批預計","後續預計","四系加成","祖父母缺少","搭檔","先讓本體與另一個目標系配對，再補齊另兩系。","只計算屬性血統，四體配方另行核對。","不計入本體血統"},
    en={"Current","This batch · estimate","Later · estimate","Four-family bonus","Missing grandparents","Partner","Pair the build with a different eligible family. Then prepare the other two.","Stat lineage only. Four-grandparent recipes are checked separately.","Does not change the build’s lineage"},
    ja={"現在","今回の予測","次回以降の予測","4系統ボーナス","祖父母に不足","相手","対象の別系統と配合し、残る2系統を揃えます。","能力値の血統です。4体配合の条件は別に判定します。","本体の血統は変化なし"},
    ko={"현재","이번 예상","이후 예상","4계통 보너스","부족한 조부모","상대","다른 대상 계통과 배합한 뒤 나머지 두 계통을 준비하세요.","능력치 혈통입니다. 4체 배합 조건은 별도로 확인합니다.","본체 혈통은 그대로 유지"},
    fr={"Actuel","Estimation du lot","Estimation ultérieure","Bonus des quatre familles","Grands-parents manquants","Partenaire","Associez une autre famille admissible, puis préparez les deux autres.","Lignée de la stat. Les recettes à quatre grands-parents sont vérifiées séparément.","La lignée de la cible ne change pas"},
    it={"Attuale","Stima del lotto","Stima successiva","Bonus per quattro famiglie","Nonni mancanti","Partner","Scegli un’altra famiglia valida, poi prepara le due rimanenti.","Stirpe della statistica. Le ricette con quattro nonni sono verificate separatamente.","La stirpe dell’obiettivo non cambia"},
    de={"Aktuell","Prognose für diese Runde","Spätere Prognose","Bonus für vier Familien","Fehlende Großeltern","Partner","Zuerst mit einer anderen geeigneten Familie paaren, dann die übrigen zwei vorbereiten.","Abstammung für diesen Wert. Rezepte mit vier Großeltern werden separat geprüft.","Abstammung des Ziels unverändert"},
    es={"Actual","Previsión del lote","Previsión posterior","Bonificación de cuatro familias","Abuelos pendientes","Pareja","Usa otra familia válida como pareja y prepara las dos restantes.","Linaje del atributo. Las recetas con cuatro abuelos se verifican aparte.","El linaje del objetivo no cambia"},
}

local function fraction(score,goal) return (score or "?").."/"..goal end
local function name(db,id)
    return db.species[id] and db.species[id].name or id or "–"
end

-- Keep sparse pedigree positions. A confirmed wild founder is worth zero,
-- whereas a failed read or an unknown family cannot be graded.
local function ancestry(db,spec,map,who,phase,child,state,states)
    local c,l=text[locale.current()] or text.en,labels()
    local stat=spec.focus
    local parents,grand=child.parents,child.grandparents
    local score=peak.score(stat,parents,grand,map)
    local goal=peak.goalScore(spec,map)
    local title=phase.." · "..l[1][stat].." · "..l[6].." "..fraction(score,goal)
    local extra=require("build_secondary").describe(spec,map,child)
    local met=not extra or extra.met
    local summary={label=title,mark="target",role=score and score>=goal and met and "ok" or "warn"}
    if not score then
        summary.text=extra and extra.line.."\n"..l[11] or l[11]
        return summary,nil,score
    end
    local seen,num={},0
    local function relative(kind,weight,status)
        local family=peak.family(map,kind)
        local points=peak.included(stat,family) and weight or 0
        local caption=(l[3][family] or "–").." +"..points
        if weight==1 and family and not seen[family] then
            seen[family],num=true,num+1
        end
        return {kind=kind,name=name(db,kind),state=status,caption=caption}
    end
    local p,g={},{}
    for i=1,4 do g[i]=relative(grand[i],1) end
    for i=1,2 do
        p[i]=relative(parents[i],2,states and states[i])
        if grand[2*i-1] or grand[2*i] then p[i].first,p[i].second=g[2*i-1],g[2*i] end
    end
    local missing={}
    for f,n in ipairs(l[3]) do
        if peak.included(stat,f) and not seen[f] then missing[#missing+1]=n end
    end
    if score<goal or not met then summary.label=title.." · "..l[10]
    elseif state=="history" then summary.label=title.." · "..l[14] end
    summary.text=l[16].." · "..p[1].caption.." / "..p[2].caption.."\n"..
        l[17].." · "..g[1].caption.." / "..g[2].caption.." / "..g[3].caption.." / "..g[4].caption.."\n"..
        c[4].." +"..(num==4 and 2 or 0)
    if extra then summary.text=extra.line.."\n"..summary.text end
    if #missing>0 and score<goal and goal==10 then summary.text=summary.text.."\n"..c[5].." · "..table.concat(missing," / ") end
    local pic
    if parents[1] or parents[2] then
        pic={kind=spec.species,name=who,caption=phase.." · "..fraction(score,goal),state=state,first=p[1],second=p[2]}
    end
    return summary,pic,score
end

local function birth(db,a,b,kind)
    local grand
    if a.parents and b.parents then
        grand={a.parents[1],a.parents[2],b.parents[1],b.parents[2]}
    end
    local _,_,value=enhancement(a,b,grade(db.species[kind] and db.species[kind].rank))
    return {kind=kind,parents={a.kind,b.kind},grandparents=grand,plus=value,level=1}
end

local function heldMate(spec,branch,report,byId,map,p,slot,pair)
    for id in pairs(report.held or {}) do
        local m=byId[id]
        local owner=(p.buildUnavailable or {})[id]
        if m and m~=branch and (not owner or owner==slot)
            and not (pair and (pair.a==id or pair.b==id)) and (peak.predict(spec,branch,m,map) or -1)>=peak.goalScore(spec,map)
            and require("build_dual").canPair(spec,branch,m,map) and peak.partnerLevels(p,slot,branch,m) then return m end
    end
end

-- A founder needs two branches plus the final cross. An existing
-- complementary branch saves a birth even before this slot is schedulable.
-- The estimate may consider a free donor but never claim it in the diagram.
local function needsPartner(spec,branch,byId,p,slot,pair,map,prepared)
    local own=peak.family(map,branch.kind)
    local need=peak.complement(spec,branch,map)
    local safety=require("parent_policy")
    local function usable(m)
        local part=peak.branch(spec,m,map)
        return part and ((peak.fits(need,part) and require("build_dual").canPair(spec,branch,m,map) and peak.partnerLevels(p,slot,branch,m)) or
            not need and own and part&(1<<own)==0)
    end
    -- A talent-carrying birth can simultaneously prepare the other
    -- lineage branch. Do not count its consumed parents again.
    if prepared and usable(prepared) then return false end
    for id,m in pairs(byId) do
        local owner=(p.buildUnavailable or {})[id]
        if id~=branch.id and (not owner or owner==slot) and not (pair and (pair.a==id or pair.b==id))
            and safety.flags(m,p) and (m.plus or 0)<=safety.effectiveMax(p) and usable(m) then return false end
    end
    return true
end

local function step(m,db,minLevel)
    local line=name(db,m.kind)
    if m.id then line=line.." · ID "..m.id
    else line=line.." · "..tr("本批产出","This batch") end
    if m.level then line=line.." · Lv."..m.level end
    if minLevel and m.level and m.level<minLevel then line=line.." → Lv."..minLevel end
    if m.plus then line=line.." · +"..m.plus end
    if m.favorite then line=line.." · "..tr("已收藏","Favorite") end
    return line
end

function M.project(db,spec,p,slot,body,anchor,finished,pair,a,b,report,byId)
    local c,l=text[locale.current()] or text.en,labels()
    local map=p.buildFamilies or peak.families(db)
    local goal=peak.goalScore(spec,map)
    local who=name(db,spec.species)
    local r={sections={}}
    local function add(s) r.sections[#r.sections+1]=s end
    local title=l[1][spec.focus].." · "..l[6]
    local current,currentPic,score
    if body then
        current,currentPic,score=ancestry(db,spec,map,who,c[1],body,"history")
        current.text=step(body,db).."\n"..current.text
    end
    local second=pair and not pair.final and anchor and body and peak.partner(p,slot,body,a,b,pair.species,
        grade(db.species[pair.species] and db.species[pair.species].rank))
    local selected=pair and pair.species==spec.species and not second
    r.changesBody=selected
    local branch=selected and birth(db,a,b,spec.species) or body
    -- A reservation alone does not make a rejected parent a valid mate.
    local blocked=report.condition and report.condition.blocked
    local mate
    if second then mate=birth(db,a,b,pair.species)
    elseif not blocked and (selected or anchor) and branch and peak.branch(spec,branch,map) and not finished then
        mate=heldMate(spec,branch,report,byId,map,p,slot,pair)
    end
    local projected,after
    if selected then
        projected,r.picture,after=ancestry(db,spec,map,who,c[2],branch,"batch")
        r.pairPicture=r.picture
    elseif mate then
        projected,r.picture,after=ancestry(db,spec,map,who,c[3],birth(db,body,mate,spec.species),"later",
            {"held",second and "batch" or "held"})
    end
    if current or projected then
        r.heading=title.." "..(current and fraction(score,goal) or "")..
            (current and projected and " → " or "")..(projected and fraction(after,goal) or "")
    end
    if projected then
        add(projected)
        r.currentPage=current
        r.currentPicture=currentPic
        if second or selected then r.pair=projected end
    elseif current then
        r.picture=currentPic
    end
    if finished and body and p.builds and p.builds[slot] then
        local check=peak.check(p,slot,body)
        if report.secondaryPending then
            local w=require("build_secondary").words()
            add({label=w[5],mark="lock",role="warn",text=w[6]})
        elseif check.met then
            local tasks={}
            if not check.nature then tasks[#tasks+1]=peak.book(spec.focus) end
            if not check.size then tasks[#tasks+1]=l[9].." · "..(body.size or "?").." → "..(spec.size or "?") end
            if #tasks==0 then tasks[1]=peak.title(spec,db) end
            add({label=report.status or tr("已完成并锁定","Completed and protected"),mark="lock",role="ok",text=table.concat(tasks,"\n")})
        end
    end
    if current and not projected then add(current) end
    local steps=pair and 1 or 0
    -- Talent transfers can advance the same family tree. Include a
    -- partially equipped body in the minimum too, without reserving it.
    if (body or selected) and not finished and not blocked then
        local check=anchor and not selected and peak.check(p,slot,body)
        local points=score
        if selected then points=after end
        local cap=p.buildCaps and p.buildCaps[slot]
        local belowCap=cap and branch.plus and branch.plus<cap.cap
        if not points or (check and not check.known) then r.uncertain=true
        elseif (check and check.breed and not check.direct) or (points>=goal and belowCap and not peak.branch(spec,branch,map))
            or (points<goal and goal~=7 and not peak.included(spec.focus,peak.family(map,spec.species)) and not peak.branch(spec,branch,map)) then
            local example=require("build_progress").example(spec,db)
            local repl=report.replacement
            if repl and byId[repl.a] and byId[repl.b] then
                local left,right=byId[repl.a],byId[repl.b]
                local future,pic=ancestry(db,spec,map,who,c[3],birth(db,left,right,spec.species),"later",{"held","held"})
                future.text=step(left,db,(report.training or {})[repl.a]).."\n"..step(right,db,(report.training or {})[repl.b]).."\n"..future.text
                add(future)
                r.currentPage,r.currentPicture,r.picture=current,currentPic,pic
                r.minimum,r.replacement=1,true
            else
                r.minimum=steps+1
                add({label=l[10],text=l[19]..(example and ("\n"..example) or ""),role="warn"})
            end
        elseif points<goal or not require("build_dual").met(spec,branch,map) or belowCap or check and check.reworking then
            local left,right=peak.sides(spec,branch,map)
            local prepared=pair and not selected and birth(db,a,b,pair.species)
            local prepare=not mate and needsPartner(spec,branch,byId,p,slot,pair,map,prepared)
            local plan
            if left then
                if mate and (anchor or pair and pair.final) then
                    r.leftLevel,r.rightLevel=peak.partnerLevels(p,slot,branch,mate)
                    plan=c[6].." · "..step(mate,db,r.rightLevel).."\n"
                    if r.leftLevel and branch.level and branch.level<r.leftLevel then
                        plan=step(branch,db,r.leftLevel).."\n"..plan
                    end
                    r.nextMate=mate
                end
                plan=(plan or "").."("..left..") × ("..right..") → "..who
                r.minimum=steps+(prepare and 2 or 1)
            else
                plan=goal==7 and require("build_progress").seven() or c[7]
                r.minimum=steps+(prepare and 3 or 2)
            end
            add({label=tr("后续合成计划","Planned later steps").." · "..l[6].." "..fraction(goal,goal),mark="target",text=plan})
        end
    end
    if current and projected then add(current) end
    if anchor and not pair and report.note and not report.condition then
        add({label=report.status or l[6],text=report.note,mark="flag"})
    end
    if anchor and not pair and not p.buildMaxPlus then add({label=l[12],text=l[18],mark="flag"}) end
    if pair and not r.pair then
        r.pair={label=title,mark="target",text=c[9]..(score and " · "..fraction(score,goal) or "")}
    end
    add({label=peak.hint(),text=peak.detail(spec,db).."\n"..c[8],mark="target"})
    return r
end
return M
