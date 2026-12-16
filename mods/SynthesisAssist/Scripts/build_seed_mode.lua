-- One shared budget for preview, parent selection and the last lineage cross.
-- Amounts count ordinary items, rounded up separately for each stat.
local locale=require("synth_locale")
local M={modes={"ignore","strict","light"},code={ignore=0,strict=1,light=2}}
local copy={
    ["zh-Hans"]={"考虑种子用料","不考虑种子","严格不需要","偶尔少量需要",
        "按子代 Lv.100 估算。不考虑时不因种子暂停。严格需 0 颗，少量最多 2 项、每项 1–9 颗。",
        "换亲本","预计超过用量。请换属性更高的亲本，或在怪物设置调整种子用量。",
        "六维数据不足，无法核对种子用量。刷新牧场或调整种子设置。","先练亲本","开启后中途也检查用量。先练亲本有助于子代满六维。底子不足可能让最终合成一直暂停，练满仍超限请换亲本。"},
    ["zh-Hant"]={"考慮種子用量","不限制","嚴格不用","偶爾少量",
        "依子代 Lv.100 估算。不限時不因種子暫停。嚴格為 0 顆，少量最多 2 項、每項 1–9 顆。",
        "換親本","預估超額。請換能力更高的親本，或調整種子用量。","六維資料不足。請重新掃描或調整種子設定。","先練親本","血統完成前也檢查。先練高親本等級，子代六維較易全滿。基礎不足會卡住最終合成，練滿仍超限請換親本。"},
    en={"Seed budget","Ignore","Zero","Small",
        "At Lv.100, Zero allows no seeds. Small allows 1–9 each for up to two stats. Ignore skips all seed checks.",
        "New parent","Over budget. Choose stronger parents or change the seed budget.","Stats unavailable. Rescan or adjust the seed budget.","Train parents first","Check earlier crosses too. Train parents to help max all six stats. Weak parents can stall the final cross. Replace them if needed at Lv.100."},
    ja={"種の使用量","制限なし","不要","少量",
        "子のLv.100で予測。不要は0個、少量は最大2項目で各1～9個。超過時は親を育成するか変更します。",
        "親を変更","予算超過。より強い親を選ぶか種の設定を変更してください。","能力値不明。再検索するか種の設定を変更してください。","親を先に育成","途中の配合も確認。親を育てて子の全能力を伸ばします。上限超過で最終配合は保留。親がLv.100なら変更してください。"},
    ko={"씨앗 사용량","제한 없음","없음","소량",
        "자식 Lv.100 기준. 없음은 0개, 소량은 최대 두 능력치에 각 1–9개. 초과 시 부모를 육성하거나 변경하세요.",
        "부모 교체","한도 초과. 더 강한 부모를 고르거나 씨앗 설정을 바꾸세요.","능력치 정보 부족. 다시 검색하거나 씨앗 설정을 바꾸세요.","부모 먼저 육성","중간 배합도 확인합니다. 모든 능력치를 채우려면 부모를 키우세요. 한도 초과 시 최종 배합을 보류하며 만렙이면 부모를 바꾸세요."},
    fr={"Budget de graines","Libre","Zéro","Faible",
        "Au niv. 100, zéro graine ou 1 à 9 par stat pour deux stats au plus. Sinon, entraînez ou changez les parents.",
        "Autres parents","Budget dépassé. Changez les parents ou le budget.","Stats inconnues. Relancez la recherche ou ajustez le budget.","Entraîner les parents","Vérifiez aussi les étapes précédentes. Entraînez les parents pour maximiser les six stats. Si la synthèse reste en attente au niv. 100, changez-les."},
    de={"Samenbedarf","Egal","Keine","Wenig",
        "Auf Stufe 100 keine Samen oder je 1–9 für höchstens zwei Werte. Sonst Eltern trainieren oder wechseln.",
        "Eltern wechseln","Limit überschritten. Stärkere Eltern wählen oder Limit ändern.","Werte fehlen. Erneut suchen oder Limit ändern.","Eltern trainieren","Auch Zwischenschritte prüfen. Eltern für alle sechs Höchstwerte trainieren. Bleibt die letzte Synthese auf Stufe 100 gesperrt, Eltern wechseln."},
    it={"Limite di semi","Ignora","Zero","Pochi",
        "Al liv. 100, zero semi o 1–9 per statistica per un massimo di due statistiche. Altrimenti allena o cambia i genitori.",
        "Cambia genitori","Limite superato. Cambia genitori o modifica il limite.","Dati mancanti. Ripeti la ricerca o modifica il limite.","Allena i genitori","Controlla anche i passaggi intermedi. Allena i genitori per le sei statistiche. Se la sintesi resta bloccata al liv. 100, cambiali."},
    es={"Límite de semillas","Ignorar","Cero","Pocas",
        "Al niv. 100, cero o 1–9 por atributo en dos atributos como máximo. Si se supera, entrena o cambia los padres.",
        "Cambiar padres","Límite superado. Elige padres más fuertes o ajusta el límite.","Faltan datos. Repite la búsqueda o ajusta el límite.","Entrenar progenitores","Revisa también los pasos previos. Entrena a los padres para maximizar los seis atributos. Si la síntesis sigue en pausa al nivel 100, cámbialos."}
}
function M.words() return copy[locale.current()] or copy.en end
function M.title(mode)
    local l=M.words()
    return l[1].." · "..l[2+M.code[mode]]
end
function M.mode(p)
    return p.buildSeedMode or (p.buildTrain and "light" or "ignore")
end
function M.accepts(mode,count,largest)
    return mode=="ignore" or (count~=nil and
        (count==0 or mode=="light" and count<=2 and largest<10))
end
function M.count(rows)
    local count,largest=0,0
    for i=1,6 do
        local n=rows[i] and rows[i].seeds
        if n==nil then return end
        if n>0 then count=count+1; largest=math.max(largest,n) end
    end
    return count,largest
end
return M
