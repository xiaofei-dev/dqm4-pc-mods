local locale=require("synth_locale")
local band=require("build_seed_band")
local M={}
local labels={
    ["zh-Hans"]={"目标最佳档（模拟）%s 颗","优先零种子 · 最低用量待核实","本次配对预计 %s 颗","本次配对预计无需种子","已在最佳档 · 无需继续合成","参考亲本","本次尚未达到最佳档","按出生性格估算，合成后核对。",
        "当前可行档 %s 颗 · 最低用量未确定","已达到可行档 · 最低用量未确定"},
    ["zh-Hant"]={"目標最佳範圍（模擬）%s 顆","優先零種子 · 最低用量待確認","本次配種預估 %s 顆","本次配種預估無需種子","已達最佳範圍 · 無需繼續配種","參考親代","本次尚未達最佳範圍","依出生性格預估，配種後確認。",
        "目前可行範圍 %s 顆 · 最低用量未確定","已達可行範圍 · 最低用量未確定"},
    en={"Best modeled range · %s items","Aim for zero · minimum unverified","This pair · %s items expected","This pair should need no seeds","Within the best range · stop breeding","Example parents","Outside the best range","Varies with birth personality. Check after synthesis.",
        "Feasible range · %s items · minimum unverified","Within range · minimum unverified"},
    ja={"目標の最少範囲（予測）%s個","種なし優先 · 最少数は未確認","今回の配合予測 %s個","この配合では種が不要な見込み","最適範囲内 · 配合終了","親の例","最適範囲外","生まれた性格により変動します。配合後に確認してください。",
        "実現可能な範囲 %s個 · 最少数は未確認","範囲内 · 最少数は未確認"},
    ko={"목표 최소 범위(예측) %s개","씨앗 0개 우선 · 최소량 미확인","이 배합은 %s개 예상","이 배합은 씨앗이 필요 없을 전망","최적 범위 도달 · 배합 종료","부모 예시","최적 범위 밖","타고난 성격에 따라 달라집니다. 배합 후 확인하세요.",
        "가능한 범위 %s개 · 최솟값 미확인","범위 도달 · 최솟값 미확인"},
    fr={"Meilleure plage estimée · %s objets","Zéro en priorité · minimum inconnu","Ce duo · %s objets prévus","Aucune graine prévue pour ce duo","Plage optimale atteinte · arrêter les synthèses","Exemple de parents","Hors plage optimale","Dépend du caractère de naissance. Vérifier après synthèse.",
        "Plage réalisable · %s objets · minimum inconnu","Plage atteinte · minimum inconnu"},
    de={"Bester Modellbereich · %s Stück","Ziel null · Minimum offen","Für dieses Paar etwa %s Stück","Dieses Paar braucht voraussichtlich keine Samen","Zielbereich erreicht · Zucht beenden","Beispieleltern","Außerhalb des Zielbereichs","Hängt vom Geburtswesen ab. Nach der Synthese prüfen.",
        "Erreichbar · %s Stück · Minimum offen","Ziel erreicht · Minimum offen"},
    it={"Intervallo ottimale stimato · %s oggetti","Obiettivo zero · minimo ignoto","Questa coppia · %s oggetti previsti","Nessun seme previsto per questa coppia","Intervallo ottimale raggiunto · fine sintesi","Esempio di genitori","Fuori intervallo ottimale","Dipende dal carattere alla nascita. Verifica dopo la sintesi.",
        "Intervallo possibile · %s oggetti · minimo ignoto","Obiettivo raggiunto · minimo ignoto"},
    es={"Mejor intervalo estimado · %s objetos","Objetivo cero · mínimo sin verificar","Esta pareja · %s objetos previstos","No se prevén semillas para esta pareja","Intervalo óptimo alcanzado · fin de la síntesis","Ejemplo de progenitores","Fuera del intervalo óptimo","Depende del carácter al nacer. Comprueba tras la síntesis.",
        "Rango viable · %s objetos · mínimo desconocido","Objetivo alcanzado · mínimo desconocido"},
}
local function words() return labels[locale.current()] or labels.en end
local function range(low,high)
    return low==high and tostring(high) or low.."–"..high
end
function M.target(p,slot)
    local r=band.target(p,slot)
    if not r then return words()[2] end
    return words()[r.provisional and 9 or 1]:format(range(r.low,r.high))
end
function M.pair(child)
    if child.seedLow==nil then return end
    return child.seedTotal==0 and words()[4] or words()[3]:format(range(child.seedLow,child.seedTotal))
end
function M.blocked(c)
    return c.ceiling and words()[7] or words()[2]
end
function M.note() return words()[8] end
function M.summary(p,slot,view,card,report,db)
    if not (p and p.buildSeedMode=="best" and p.buildMaxPlus and p.builds
        and p.builds[slot] and p.builds[slot].focus) then return end
    local r=band.target(p,slot)
    local l=words()
    if report and report.finished then
        local g=card.growth and card.growth.growth
        local t=g and g.target
        if r and not report.secondaryPending and not report.adjust and not card.secondaryPending
            and t and t.seedTotal and t.seedTotal>0 and t.seedTotal<=r.high then
            view.seedBand=l[r.provisional and 10 or 5]
        end
        return
    end
    if r then
        view.seedBand=M.target(p,slot)
        -- Show the reference separately from a recipe in the current ranch.
        if not view.batch and r.steps then
            local last=r.steps[#r.steps]
            local function parent(source,size)
                local step=r.steps[source]
                local key=step and step.kind or source
                size=step and step.size or size
                if not key or not size then return end
                for _,entry in pairs(db.species) do
                    if entry.catalogId==key and entry.name then return size.." "..entry.name end
                end
                local entry=db.species[key]
                if entry and entry.name then return size.." "..entry.name end
            end
            local a,b=parent(last.left,last.leftSize),parent(last.right,last.rightSize)
            if a and b then view.seedBand=view.seedBand.."\n"..l[6].." · "..a.." × "..b end
        end
    elseif not view.seedHint then
        view.seedBand=l[2]
    end
end
return M
