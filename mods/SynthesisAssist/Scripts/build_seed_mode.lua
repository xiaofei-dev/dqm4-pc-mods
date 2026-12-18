-- One shared budget for preview, parent selection and the last lineage cross.
-- Amounts count ordinary items, rounded up separately for each stat.
local locale=require("synth_locale")
-- The display order is independent of the on-disk codes. Read the
-- retired zero-only choice as Best range without rewriting the file.
local M={modes={"ignore","best"},code={ignore=0,best=2},
    saved={[0]="ignore",[1]="best",[2]="best"}}
local copy={
    ["zh-Hans"]={"考虑种子用料","不考虑种子","0 颗","最佳档",
        "按毕业个体 Lv.100 估算。最佳档优先选不需要属性种子或果实的路线。找不到时，采用已验证路线中用量最低的一档，达到这档就停。性格书和体型道具另算。",
        "换亲本","这组亲本超出种子限制，无法直接毕业。请查看下一步的练级或配对任务。",
        "六维数据不足，无法核对种子用量。刷新牧场或调整种子设置。","先练亲本","开启后也会估算中间代的成长。先练亲本有助于子代满六维。需要继续合成时，会按当前牧场重新规划。"},
    ["zh-Hant"]={"考慮種子用量","不限制","0 顆","最佳範圍",
        "依成品 Lv.100 估算。優先選不需要能力種子或果實的路線。找不到時，採用已驗證路線中用量最低的範圍，達標即停。性格書和體型道具另計。",
        "換親本","這組親本超出種子限制，無法直接畢業。請查看下一步的練級或配對任務。","六維資料不足。請重新掃描或調整種子設定。","先練親本","血統完成前也檢查。先練高親本等級，子代六維較易全滿。基礎不足會卡住最終合成，練滿仍超限請換親本。"},
    en={"Seed budget","Ignore","Zero","Best range",
        "Best range prioritizes zero stat seeds or fruit at Lv.100. Otherwise breeding stops within the lowest verified range. Books and size items are separate.",
        "New parent","This pair exceeds the seed limit for graduation. Check the next training or pairing task.","Stats unavailable. Rescan or adjust the seed budget.","Train parents first","Check earlier crosses too. Train parents to help max all six stats. Weak parents can stall the final cross. Replace them if needed at Lv.100."},
    ja={"種の使用量","制限なし","不要","最適範囲",
        "完成時のLv.100で予測。能力の種や木の実が不要な配合を優先し、見つからなければ確認済みの最少範囲に入った時点で配合を終えます。性格の本とサイズの種は別扱いです。",
        "親を変更","予算超過。より強い親を選ぶか種の設定を変更してください。","能力値不明。再検索するか種の設定を変更してください。","親を先に育成","途中の配合も確認。親を育てて子の全能力を伸ばします。上限超過で最終配合は保留。親がLv.100なら変更してください。"},
    ko={"씨앗 사용량","제한 없음","없음","최적 범위",
        "완성 개체 Lv.100 기준으로 능력치 씨앗과 열매가 필요 없는 경로를 우선합니다. 없으면 확인된 최소 사용 범위에 도달할 때 배합을 마칩니다. 성격 책과 크기 도구는 제외합니다.",
        "부모 교체","한도 초과. 더 강한 부모를 고르거나 씨앗 설정을 바꾸세요.","능력치 정보 부족. 다시 검색하거나 씨앗 설정을 바꾸세요.","부모 먼저 육성","중간 배합도 확인합니다. 모든 능력치를 채우려면 부모를 키우세요. 한도 초과 시 최종 배합을 보류하며 만렙이면 부모를 바꾸세요."},
    fr={"Budget de graines","Libre","Zéro","Optimal",
        "Au niv. 100, Optimal privilégie les parcours sans graines ni fruits. Sinon, la synthèse s’arrête dans la plage vérifiée la plus basse. Livres et objets de taille à part.",
        "Autres parents","Budget dépassé. Changez les parents ou le budget.","Stats inconnues. Relancez la recherche ou ajustez le budget.","Entraîner les parents","Vérifiez aussi les étapes précédentes. Entraînez les parents pour maximiser les six stats. Si la synthèse reste en attente au niv. 100, changez-les."},
    de={"Samenbedarf","Egal","Keine","Optimal",
        "„Optimal“ bevorzugt Wege ohne Samen und Früchte auf Stufe 100. Sonst endet die Zucht im niedrigsten geprüften Bereich. Bücher und Größenobjekte zählen separat.",
        "Eltern wechseln","Limit überschritten. Stärkere Eltern wählen oder Limit ändern.","Werte fehlen. Erneut suchen oder Limit ändern.","Eltern trainieren","Auch Zwischenschritte prüfen. Eltern für alle sechs Höchstwerte trainieren. Bleibt die letzte Synthese auf Stufe 100 gesperrt, Eltern wechseln."},
    it={"Limite di semi","Ignora","Zero","Ottimale",
        "Al liv. 100, Ottimale privilegia i percorsi senza semi né frutti. Altrimenti la sintesi termina nell’intervallo verificato più basso. Libri e oggetti per la taglia sono separati.",
        "Cambia genitori","Limite superato. Cambia genitori o modifica il limite.","Dati mancanti. Ripeti la ricerca o modifica il limite.","Allena i genitori","Controlla anche i passaggi intermedi. Allena i genitori per le sei statistiche. Se la sintesi resta bloccata al liv. 100, cambiali."},
    es={"Límite de semillas","Ignorar","Cero","Óptimo",
        "En el niv. 100, Óptimo prioriza las rutas sin semillas ni frutas. De lo contrario, la síntesis termina en el rango verificado más bajo. Los libros y objetos de tamaño van aparte.",
        "Cambiar padres","Límite superado. Elige padres más fuertes o ajusta el límite.","Faltan datos. Repite la búsqueda o ajusta el límite.","Entrenar progenitores","Revisa también los pasos previos. Entrena a los padres para maximizar los seis atributos. Si la síntesis sigue en pausa al nivel 100, cámbialos."}
}
function M.words() return copy[locale.current()] or copy.en end
local blocked={
    ["zh-Hans"]="这组亲本超出种子限制，无法毕业",["zh-Hant"]="這組親本超出種子限制，無法畢業",
    en="This pair exceeds the seed limit and cannot finish the build",
    ja="この両親では種の上限を超えて完成できません",ko="이 부모 조합은 씨앗 한도를 넘어 완성할 수 없습니다",
    fr="Ce duo dépasse la limite de graines et ne peut pas terminer la formation",
    de="Dieses Paar überschreitet das Samenlimit und kann das Ziel nicht erreichen",
    it="Questa coppia supera il limite di semi e non può completare il progetto",
    es="Esta pareja supera el límite de semillas y no puede completar el objetivo",
}
function M.blocked() return blocked[locale.current()] or blocked.en end
local terminal={
    ["zh-Hans"]={"无法完成","超出种子限制，按当前成长估算无法完成",
        "即使双亲六维已满，使用体型种子和性格书后，子代练到 100 级仍无法在指定双血统下同时满六维。继续合成或补抓无法补足。可调整毕业目标或属性种子限制。"},
    ["zh-Hant"]={"無法完成","超出種子限制，依目前成長估算無法完成",
        "即使雙親能力全滿，使用體型種子和性格書後，子代練到 100 級仍無法在指定雙血統下同時滿六項能力。繼續配種或捕捉也無法補足。可調整目標或能力種子限制。"},
    en={"Cannot finish","Seed limit prevents completion at projected growth",
        "Even capped parents, size seeds and personality books cannot fill all six stats at Lv.100 with both lineages in this model. More breeding or scouting will not close the gap. Review the goal or the stat seed limit."},
    ja={"完成不可","成長予測では種の上限を超えるため完成できません",
        "両親が全能力上限でも、サイズの種と性格の本を使っても、指定の両血統でLv.100時に全能力を満たせない予測です。配合・スカウトを繰り返すより、目標や種の上限を見直してください。"},
    ko={"완성 불가","예상 성장량으로는 씨앗 한도를 넘어 완성할 수 없습니다",
        "부모 능력치가 최대이고 크기 씨앗과 성격 책을 써도 지정한 두 혈통에서 레벨 100에 여섯 능력치를 모두 채울 수 없습니다. 추가 배합이나 포획 대신 목표나 능력치 씨앗 한도를 확인하세요."},
    fr={"Impossible","La croissance prévue ne suffit pas avec cette limite de graines",
        "Même avec les parents au maximum, les graines de taille et les livres de personnalité, les six stats ne peuvent pas atteindre leur plafond au niv. 100 avec ces deux lignées. Revoyez la cible ou la limite de graines."},
    de={"Nicht erreichbar","Das Samenlimit reicht laut Wachstumsprognose nicht aus",
        "Auch mit maximalen Elternwerten, Größensamen und Persönlichkeitsbüchern erreichen bei diesen beiden Blutlinien nicht alle sechs Werte auf Stufe 100 ihr Maximum. Ziel oder Samenlimit prüfen."},
    it={"Impossibile","Il limite di semi impedisce di completare la crescita prevista",
        "Anche con genitori al massimo, semi di taglia e libri di personalità, con queste due linee le sei statistiche non raggiungono il massimo al liv. 100. Rivedi la meta o il limite di semi."},
    es={"Imposible","Con el crecimiento previsto se supera el límite de semillas",
        "Incluso con padres al máximo, semillas de tamaño y libros de personalidad, estos dos linajes impiden maximizar las seis estadísticas al nivel 100. Revisa el objetivo o el límite de semillas."},
}
-- A live first build also has a review inventory, possibly empty.
-- Legacy offers without one cannot promise a new material adjustment.
function M.stages(p,b)
    return b and (b.fresh or not b.rework and p and p.reworkItems and p.buildMaxPlus
        and (p.buildSeedMode=="strict" or p.buildSeedMode=="best")
        and b.focus and not b.redo)
end
-- Recomputed against the full template and recipe catalog by
-- tools/seed_bounds.lua. Never infer global infeasibility from one pairing.
function M.evidence(p,slot)
    local b=p.builds and p.builds[slot]
    local cap=p.buildCaps and p.buildCaps[slot]
    if not (b and cap and p.buildMaxPlus and b.secondary
        and b.focus and b.size and not b.rework and not b.bridgeKind) then return end
    local key=require("build_peak").catalogKey(b.species,p.buildFamilies)
    if type(key)~="string" then return end
    local evidence=require("seed_certificates")[table.concat({key,b.size,b.focus,b.secondary},"/")]
    if evidence and cap.rank==evidence.rank and cap.cap==evidence.cap
        and require("build_limits").score(b,p.buildFamilies)==evidence.primary
        and require("build_dual").target(b,p.buildFamilies)==evidence.secondary then return evidence end
end
function M.bound(p,slot)
    if p.buildSeedMode=="strict" then return M.evidence(p,slot) end
end
function M.terminal()
    local t=terminal[locale.current()] or terminal.en
    return {short=t[1],status=t[2],detail=t[2].."\n"..t[3],seedLimit=true}
end
function M.title(mode)
    local l=M.words()
    return l[1].." · "..l[mode=="strict" and 3 or 2+M.code[mode]]
end
function M.mode(p)
    return p.buildSeedMode or (p.buildTrain and "best" or "ignore")
end
function M.accepts(mode,count,largest,total,ceiling)
    -- Only a verified range for this build can authorize a nonzero result.
    if mode=="best" then
        return total==0 or math.type(total)=="integer" and total>0
            and math.type(ceiling)=="integer" and total<=ceiling
    end
    return mode=="ignore" or mode=="strict" and count==0
end
function M.count(rows)
    local count,largest,total=0,0,0
    for i=1,6 do
        local n=rows[i] and rows[i].seeds
        if n==nil then return end
        if n>0 then count=count+1; largest=math.max(largest,n); total=total+n end
    end
    return count,largest,total
end
return M
