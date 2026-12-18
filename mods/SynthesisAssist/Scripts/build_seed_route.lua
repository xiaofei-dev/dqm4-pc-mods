-- Advisory only. Reprice a route with real adults before skipping any of
-- its steps. This can never create a native offer or a reservation.
local peak=require("build_peak")
local inherit=require("build_inheritance")
local band=require("build_seed_band")
local locale=require("synth_locale")
local text=require("build_seed_band_text")
local safety=require("parent_policy")
local M={}
local notes={
    ["zh-Hans"]="属性参考路线。每个未编号的亲本各需一只，按 +0、%s 估算。出生即调整，逐代练至 Lv.100。技能、库存和实际配对需另核对。",
    ["zh-Hant"]="能力參考路線。每個未編號的親代各需一隻，依 +0、%s 估算。出生後立即調整，每代練到 Lv.100。另核對技能、庫存和配種。",
    en="Stat example. Each unnumbered parent is a separate +0 %s founder. Adjust at birth and train every generation to Lv.100. Check talents, stock and pairings separately.",
    ja="能力値の参考手順。番号のない親はそれぞれ別個体（+0、%s）です。誕生直後に調整し毎世代Lv.100まで育成。スキル・所持数・配合は別途確認。",
    ko="능력치 예시. 번호 없는 부모는 각각 별도 개체(+0, %s)입니다. 태어나자마자 조정하고 매 세대 Lv.100까지 육성하세요. 특기, 보유 수, 배합은 별도 확인하세요.",
    fr="Exemple pour les stats. Chaque parent sans numéro est distinct (+0, %s). Ajustez dès la naissance et entraînez chaque génération au niv. 100. Vérifiez talents, stock et couples.",
    de="Wertebeispiel. Jeder Elternteil ohne Nummer steht für ein eigenes Monster (+0, %s). Ab Geburt anpassen und jede Generation bis Stufe 100 trainieren. Talente, Bestand und Paare prüfen.",
    it="Esempio di statistiche. Ogni genitore senza numero è distinto (+0, %s). Regola alla nascita e allena ogni generazione al liv. 100. Verifica talenti, scorte e coppie.",
    es="Ejemplo de atributos. Cada progenitor sin número es distinto (+0, %s). Ajusta al nacer y entrena cada generación al nv. 100. Comprueba talentos, existencias y parejas.",
}

local purpose={
    ["zh-Hans"]={"传技能给 #%d","用作 #%d 的亲本","毕业目标"},
    ["zh-Hant"]={"傳技能給 #%d","用作 #%d 的親代","畢業目標"},
    en={"Pass talents to #%d","Parent for #%d","Final build"},
    ja={"#%d にスキル継承","#%d の親","完成目標"},
    ko={"#%d에 특기 계승","#%d의 부모","최종 목표"},
    fr={"Talents pour #%d","Parent de #%d","Objectif final"},
    de={"Talente für #%d","Elternteil für #%d","Endziel"},
    it={"Talenti per #%d","Genitore per #%d","Obiettivo finale"},
    es={"Talentos para #%d","Progenitor de #%d","Objetivo final"},
}

local function profile(m,map)
    local v=inherit.base(m,map)
    if not v then return end
    local parents={}
    for i=1,2 do
        if m.parents[i] then parents[i]=peak.catalogKey(m.parents[i],map) end
    end
    return {id=m.id,kind=peak.catalogKey(m.kind,map),parents=parents,level=100,plus=m.plus,
        caps=inherit.caps(m,map),low=v,high=v}
end

-- Recover a carrier from the live pedigree rather than its UID or its
-- species alone. A side branch may need another copy with the same innate
-- talent. Only give preference to an actual, still affordable spine step.
function M.progress(p,slot,m,cache)
    if m.completed or m.completionUnverified or not m.level or m.level<1 or m.level>100
        or not m.parents or not m.parents[1] or not m.parents[2]
        or p.buildAncestry and p.buildAncestry[m.id] or p.buildUnavailable and p.buildUnavailable[m.id] then return end
    local r,key=band.reference(p,slot)
    if not r or not r.steps or not r.steps[1] then return end
    local stage=require("build_seed_step")
    local row={buildSlot=slot,buildTarget=p.builds[slot].species,buildFinal=false,species=m.kind}
    local i=r.steps[#r.steps].left
    while type(i)=="number" and r.steps[i] do
        row.seedStep=i
        local step=stage.placed(p,row,m)
        if step then
            local a
            if m.level==100 then a=profile(m,p.buildFamilies)
            else a=require("build_seed_training").profile(m,p.buildFamilies,step) end
            if not a then return end
            if require("build_seed_recipe").matches(step,a) then
                local _,high=require("build_seed_replay").range(key,r,{[i]=a},cache)
                if high and high<=r.high then return i end
            end
        end
        if type(r.steps[i].left)=="number" and r.steps[i].left>=i then return end
        i=r.steps[i].left
    end
end

function M.plan(p,slot,db,pool,pulse,body)
    local r,key=band.reference(p,slot)
    if not r then return end
    local steps,map=r.steps,p.buildFamilies
    local names,needed,consumer={},{},{}
    local labels=purpose[locale.current()] or purpose.en
    for i,s in ipairs(steps) do
        needed[s.kind]=true
        if type(s.left)=="number" then consumer[s.left]=i end
        if type(s.right)=="number" then consumer[s.right]=i end
    end
    for id,entry in pairs(db.species) do
        names[entry.catalogId or peak.catalogKey(id,map)]=entry.name
    end
    local candidates,leaves={},{}
    for _,s in ipairs(steps) do
        if type(s.left)=="string" then leaves[s.left]=true end
        if type(s.right)=="string" then leaves[s.right]=true end
    end
    for _,m in ipairs(pool or {}) do
        if m.id and m.level==100 and not m.completed and not m.completionUnverified
            and not (p.seedCarriers and p.seedCarriers[m.id] and p.seedCarriers[m.id]~=slot)
            and (needed[peak.catalogKey(m.kind,map)] or leaves[peak.catalogKey(m.kind,map)])
            and (m.plus and m.plus<=safety.effectiveMax(p) and safety.flags(m,p)
                or m==body and p.buildAnchors and p.buildAnchors[m.id]==slot and safety.anchorEligible(m,p))
            and not (p.buildUnavailable and p.buildUnavailable[m.id])
            and not (p.buildAncestry and p.buildAncestry[m.id]) then
            local a=profile(m,map)
            if a then candidates[#candidates+1]=a end
        end
    end
    table.sort(candidates,function(a,b) return a.id<b.id end)
    local spine,root=require("build_seed_step").branch(steps)
    local picked,used,missing={},{},{}
    local cache={}
    local function visit(i)
        if type(i)~="number" then return end
        local step=steps[i]
        if i<#steps then
            for _,m in ipairs(candidates) do
                if m.kind==step.kind and not used[m.id] and require("build_seed_recipe").matches(step,m)
                    and (not body or (m.id==body.id)==(spine[i]==true)) then
                    if pulse then pulse() end
                    picked[i]=m
                    local _,high=require("build_seed_replay").range(key,r,picked,cache)
                    if high and high<=r.high then used[m.id]=true;return end
                    picked[i]=nil
                end
            end
        end
        visit(step.left)
        visit(step.right)
        missing[i]=true
    end
    visit(#steps)
    -- Only the opening cross can substitute the talent carrier for the
    -- right founder. The spine may reach the target species again before
    -- the final cross. Later branches still need both of their own inputs.
    local transfer=missing[1] and spine[1] and body and root~=steps[#steps].kind
        and body.kind==p.builds[slot].species
    local function name(key) return names[key] or key end
    local nature=require("completed_compare").nature
    local function parent(id,size)
        if type(id)=="string" then return name(id).." "..size end
        return picked[id] and ("ID "..picked[id].id) or ("#"..id)
    end
    local out={sections={},picked=picked,heading=text.target(p,slot),candidates=candidates,used=used,
        spine=spine,transfer=transfer,cache=cache}
    function out.allows(candidate,side)
        if not body then return true end
        if transfer then return (candidate.id==body.id)==(side=="R") end
        return (candidate.id==body.id)==(spine[out.first]==true and side=="L")
    end
    for i,s in ipairs(steps) do
        if missing[i] then
            local mate=transfer and i==1 and ("ID "..body.id) or parent(s.right,s.rightSize)
            local inputs=parent(s.left,s.leftSize).." × "..mate
            local output=name(s.kind).." "..s.size.." · "..nature(s.nature)
            out.first=out.first or i
            out.next=out.next or (inputs.." → "..output)
            local role=consumer[i] and labels[spine[i] and 1 or 2]:format(consumer[i]) or labels[3]
            out.sections[#out.sections+1]={label="#"..i.." · "..inputs,
                text="→ "..output.." · Lv.100 · "..role,mark="target"}
        end
    end
    out.note=(notes[locale.current()] or notes.en):format(nature("積極的"))
    table.insert(out.sections,1,{label=out.heading,text=out.note,mark="book"})
    return out
end

function M.guide(p,slot,db,body,pool,pulse)
    local route=M.plan(p,slot,db,pool,pulse,body)
    if not route then return end
    local action=locale.t("方案树","Plan tree").." · #"..route.first
    return {reference=true,stage=2,held={},used={},name=(db.species[body.kind] or {}).name or body.kind,
        action=action,reason=route.heading,location=route.next,text=route.heading.."\n"..route.next.."\n"..route.note}
end

return M
