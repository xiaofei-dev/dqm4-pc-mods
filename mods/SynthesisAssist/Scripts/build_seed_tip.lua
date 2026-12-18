-- Only quote a seed budget for a pair that can actually finish the build.
-- A later synthesis would change both its inheritance and its stat caps.
local locale=require("synth_locale")
local peak=require("build_peak")
local inheritance=require("build_inheritance")
local copy={
    ["zh-Hans"]={"子代 Lv.100 预计满值（目标性格与体型）","建议先练亲本再预览"},
    ["zh-Hant"]={"子代 Lv.100 預計滿值（目標性格與體型）","建議先練親本再預覽"},
    en={"Projected caps at Lv.100 with target nature and size","Train first, then preview again"},
    ja={"子のLv.100（目標の性格・サイズ）","先に親を育てて再確認"},
    ko={"자식 Lv.100 (목표 성격 및 크기 기준)","부모를 먼저 키우고 다시 확인"},
    de={"Nachwuchs auf Lv.100 mit Zielcharakter und -größe","Erst trainieren, dann Vorschau aktualisieren"},
    fr={"Enfant au niv. 100 avec le caractère et la taille visés","Entraînez ces parents puis relancez l’aperçu"},
    es={"Cría al niv. 100 con carácter y tamaño previstos","Entrena primero y vuelve a simular"},
    it={"Figlio al liv. 100 con carattere e taglia previsti","Allena prima questi genitori e aggiorna l’anteprima"},
}

-- Do not suggest training a parent whose relevant attributes are capped.
-- Only rank potential here. Intermediate growth curves are not linear.
local function potential(m,map,rows)
    if m.level>=100 then return 0 end
    local values=inheritance.base(m,map)
    local key=peak.catalogKey(m.kind,map)
    local room=0
    for i,r in ipairs(rows) do
        if r.gap>0 then
            local score=peak.score(i,m.parents,m.grandparents,map)
            local cap=peak.limit(key,i,m.size,m.plus,score,m.personality)
            room=room+math.min(r.gap*4,cap-values[i])
        end
    end
    return room
end

return function(p,slot,species,a,b,db)
    local goal=p and p.builds and p.builds[slot]
    local cap=p and p.buildCaps and p.buildCaps[slot]
    if not (goal and goal.focus and goal.species==species and cap and cap.cap) then return end
    local unadjusted=require("build_condition").intermediate(p,slot,a,b)
    local child=inheritance.project(goal,a,b,p,slot,unadjusted)
    if not child or child.plus<cap.cap or child.score<peak.goalScore(goal,p.buildFamilies) then return end
    local l=copy[locale.current()] or copy.en
    local lines={l[1].." · "..child.capped.."/6",require("build_growth_text")().seedTotal:format(child.seedTotal)}
    local budget=require("build_seed_mode")
    local mode=budget.mode(p)
    if mode=="best" and child.seedLow then
        local text=require("build_seed_band_text")
        lines[2]=text.pair(child)
        if child.seedTotal>child.seedLow then lines[2]=lines[2].."\n"..text.note() end
    elseif p.buildSeedMode then lines[2]=budget.title(mode).." · "..lines[2] end
    if not child.full and (not p.buildSeedMode or not require("build_seed_band").accepts(p,slot,child.seedTotal,child.count,child.largest)) then
        local x,y=potential(a,p.buildFamilies,child.rows),potential(b,p.buildFamilies,child.rows)
        if y>x then a,b,x,y=b,a,y,x end
        local function name(m)
            local row=db.species[m.kind]
            return (row and row.name or m.kind).." Lv."..m.level..(m.id and " · ID "..m.id or "")
        end
        if x>0 then lines[3]=l[2].." · "..name(a)..(y>0 and (" / "..name(b)) or "") end
    end
    if child.adjustmentPending then lines[#lines+1]=require("build_condition").adjustmentNote() end
    child.title,child.caption=lines[1],table.concat(lines,"\n",2)
    return table.concat(lines,"\n"),child
end
