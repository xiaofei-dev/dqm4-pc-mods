-- Keep breeding completion, manual finishing work and the player's current
-- stats separate. A trained stat cannot compensate for a missing ancestor.
local peak=require("build_peak")
local locale=require("synth_locale")
local tr=locale.t
local M={}
local texts={
 ["zh-Hans"]={"合成达标","完美毕业","剩余","从四系中选三系，另加本体系，四系各一只","参考双亲","按当前牧场初估，预览制作后重新核算。","目标上限","先备齐两支，再核对最终配方"},
 ["zh-Hant"]={"合成達標","完美畢業","剩餘","從四系選三系，另加本體系，四系各一隻","參考雙親","依目前牧場初估，預覽製作後重新計算。","目標上限","先備齊兩支，再確認最終配方"},
 en={"Bred","Fully trained","Left","Pick three different families below, plus the build’s own family","Example parents","Paddock estimate. Preview builds to recalculate.","Target cap","Prepare both lines and verify the final recipe"},
 ja={"配合完了","育成完了","残り","次の4系統から3系統と本体の系統を1体ずつ","親の例","牧場からの概算です。プレビューで再計算します。","目標上限","両方の系統をそろえ、最終配合を確認"},
 ko={"배합 완료","육성 완료","남음","아래 네 계통 중 세 계통과 본체 계통에서 한 마리씩 선택","부모 예시","목장 기준 예상치입니다. 미리보기에서 다시 계산합니다.","목표 상한","두 계통을 준비한 후 최종 배합을 확인하세요"},
 de={"Zucht fertig","Voll trainiert","Übrig","Eigene Familie und drei verschiedene Familien aus der Liste","Elternbeispiel","Schätzung nach Stallbestand. Die Vorschau berechnet sie neu.","Zielwert","Beide Linien vorbereiten und die letzte Synthese prüfen"},
 fr={"Synthèse finie","Entraînement fini","Reste","La famille du monstre et trois familles différentes de la liste","Exemple de parents","Estimation selon l’enclos. Ouvrez l’aperçu pour la recalculer.","Plafond visé","Préparez les deux lignées puis vérifiez la synthèse finale"},
 it={"Sintesi finita","Allenamento finito","Restano","La famiglia del mostro e tre famiglie diverse tra le seguenti","Esempio di genitori","Stima dal recinto. Ricalcola con l’anteprima.","Limite obiettivo","Prepara entrambe le linee e verifica la sintesi finale"},
 es={"Síntesis lista","Entrenamiento completo","Quedan","La familia del monstruo y tres familias distintas de la lista","Ejemplo de padres","Estimación según el recinto. Abre la vista previa para actualizarla.","Límite objetivo","Prepara ambas ramas y verifica la síntesis final"},
}
function M.copy() return texts[locale.current()] or texts.en end
function M.seven() return M.copy()[4] end

function M.example(b,db)
    local t=require("build_limits").target(b,peak.families(db))
    if not (t and t.left) then return end
    local l=require("build_peak_text")()
    local function side(id,pair,partner)
        local row=db.species[id]
        if not row and id then
            for _,v in pairs(db.species) do if v.catalogId==id then row=v;break end end
        end
        local name=partner and l[3][partner] or row and row.name or "?"
        return name.." ("..l[3][pair[1]].." × "..l[3][pair[2]]..")"
    end
    return side(t.a,t.left).." × "..side(t.b,t.right,t.partner)
end

function M.training(g)
    local t=g and g.target
    if not t then return end
    local words=M.copy()
    local parts={}
    if t.needsBook then parts[#parts+1]=peak.book(t.focus) end
    if t.needsSize then parts[#parts+1]=require("build_peak_text")()[9].." → "..t.size end
    if #parts==0 and not g.partial then
        if g.level==100 and t.full then return words[2],true end
        if g.level and g.level<100 then
            parts[1]=tr("练到 %d 级","Train to level %d"):format(100)
        elseif g.level==100 and t.seedTotal and t.seedTotal>0 then
            parts[1]=require("build_growth_text")().measuredTotal:format(t.seedTotal)
        end
    end
    return table.concat(parts," · "),false
end

function M.status(card,complete)
    card.trained,card.nextStep=nil,nil
    local growth=card.growth and card.growth.growth
    local score=card.score or growth and growth.rows[card.focus].score
    local l=require("build_peak_text")()
    local parts={l[6].." "..(score and score.."/"..card.goalScore or l[11])}
    if card.secondary and card.secondaryGoal then
        parts[#parts+1]=l[1][card.secondary].." "..(card.secondaryScore or "?").."/"..card.secondaryGoal
    end
    if card.plus and card.cap then parts[#parts+1]="+"..card.plus.."/"..card.cap end
    if complete and (not card.secondary or card.secondaryMet) then
        local nextStep,full=M.training(growth)
        parts[#parts+1]=full and M.copy()[2] or M.copy()[1]
        card.trained=full==true
        if not full and nextStep and nextStep~="" then card.nextStep=nextStep end
    end
    return table.concat(parts," · ")
end
return M
