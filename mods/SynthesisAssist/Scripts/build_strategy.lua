-- Copy shared by the build slots, completed archive and review.
local locale=require("synth_locale")
local M={}
local copy={
    ["zh-Hans"]={"逐代改良","预计种子 %d → %d 颗。出生后核对子代实测值，再决定下一步。","本代先减少缺口。练到提示等级后按 F6 复核，仍有改善才合成。","新做一只","原个体继续锁定，此槽培养另一只。","另做预计本批达标","选择「新做一只」会保留当前目标，重新从牧场选择材料。已锁定的个体继续受保护。"},
    ["zh-Hant"]={"逐代改良","預計種子 %d → %d 顆。出生後核對子代實測值，再決定下一步。","本代先減少缺口。練到提示等級後按 F6 複核，仍有改善才配種。","新做一隻","原個體保持鎖定。此欄改用其他親本。","另做預計本批達標","選擇「新做一隻」會保留目前目標，重新從牧場選擇素材。已鎖定的個體繼續受保護。"},
    en={"Improve in stages","Est. seeds %d → %d. Check the child’s actual stats before the next step.","Train to the levels shown and press F6. Continue only if the seed estimate improves.","New copy","The original stays locked. This slot will use other parents.","A new copy may meet the target this batch","New copy keeps your target and selects parents from the current roster. Locked monsters stay protected."},
    ja={"段階的に改良","必要な種の予測 %d → %d個。誕生後の実測値で次の配合を判断します。","表示レベルまで育ててF6で再確認。改善できる場合のみ配合します。","新たに作成","元の個体をロックしたまま別の親を使います。","別個体なら今回で達成見込み","「新たに作成」では目標を変えず、牧場から親を選び直します。ロックした個体は保護されます。"},
    ko={"세대별 개선","예상 씨앗 %d → %d개. 태어난 개체의 실제 능력치를 확인하고 다음 단계를 결정하세요.","표시된 레벨까지 키우고 F6으로 확인하세요. 개선될 때만 배합합니다.","새로 만들기","기존 개체는 잠근 채 다른 부모를 사용합니다.","새 개체로 이번에 달성 가능","새로 만들기를 선택하면 같은 목표로 목장에서 부모를 다시 고릅니다. 잠긴 개체는 보호됩니다."},
    fr={"Par étapes","Graines prévues %d → %d. Vérifiez les stats du petit avant de poursuivre.","Atteignez les niveaux indiqués puis appuyez sur F6. Poursuivez seulement en cas de progrès.","Nouvel exemplaire","L’original reste verrouillé. D’autres parents seront utilisés.","Un autre exemplaire pourrait être prêt dès ce lot","Nouvel exemplaire conserve votre objectif et choisit à nouveau les parents dans votre réserve. Les monstres verrouillés restent protégés."},
    de={"Schrittweise","Samen ca. %d → %d. Prüfe die Werte des Nachwuchses vor dem nächsten Schritt.","Bis zu den gezeigten Stufen trainieren und F6 drücken. Nur bei Verbesserung fortfahren.","Neues Exemplar","Das Original bleibt gesperrt. Andere Eltern werden verwendet.","Neues Exemplar voraussichtlich in diesem Durchgang fertig","Neues Exemplar behält das Ziel bei und wählt die Eltern erneut aus dem Bestand aus. Gesperrte Monster bleiben geschützt."},
    it={"Per gradi","Semi previsti %d → %d. Verifica le statistiche del figlio prima di continuare.","Raggiungi i livelli indicati e premi F6. Continua solo se il fabbisogno cala.","Nuovo esemplare","L’originale rimane bloccato. Si useranno altri genitori.","Un altro esemplare potrebbe essere pronto in questo lotto","Nuovo esemplare mantiene lo stesso obiettivo e sceglie di nuovo i genitori tra i mostri disponibili. I mostri bloccati restano protetti."},
    es={"Por etapas","Semillas previstas %d → %d. Comprueba los atributos de la cría antes de continuar.","Alcanza los niveles indicados y pulsa F6. Continúa solo si mejora el cálculo.","Nuevo ejemplar","El original queda bloqueado. Se usarán otros padres.","Otro ejemplar podría estar listo en este lote","Nuevo ejemplar mantiene el objetivo y vuelve a elegir a los padres entre tus monstruos. Los monstruos bloqueados siguen protegidos."},
}
local original={
    ["zh-Hans"]="最佳预计用量 · %d 颗",["zh-Hant"]="最佳預估用量 · %d 顆",
    en="Best estimate · %d seeds",ja="最少予測 · 種%d個",ko="최저 예상치 · 씨앗 %d개",
    fr="Meilleure estimation · %d graines",de="Beste Schätzung · %d Samen",
    it="Migliore stima · %d semi",es="Mejor estimación · %d semillas",
}
function M.original(n) return (original[locale.current()] or original.en):format(n) end
function M.words() return copy[locale.current()] or copy.en end
function M.step(s)
    local text=M.words()[2]:format(s.before,s.after)
    if s.adjustmentPending then text=text.."\n"..require("build_condition").adjustmentNote() end
    return text
end
local actions={
    ["zh-Hans"]={"准备搭档","已预留材料","选择「新做一只」会保留当前目标，重新从牧场选择材料。已锁定的个体继续受保护。","保留原个体","新个体改良","原个体继续锁定。请复核新个体。","使用 #%s 传承技能。","保留 #%s，使用另一对亲本。"},
    ["zh-Hant"]={"準備搭檔","已預留素材","選擇「新做一隻」會保留目前目標，重新從牧場選擇素材。已鎖定的個體繼續受保護。","保留原個體另做","另做改良","原個體繼續鎖定，新個體接續培育，仍需複核。","使用 #%s 繼承技能。","保留 #%s，改用其他親本。"},
    en={"Prepare mate","Reserved ingredients","New copy keeps your target and selects parents from the current roster. Locked monsters stay protected.","Keep original","New base","The original stays locked. Recheck the new individual before the next step.","Uses #%s to pass on talents.","Keeps #%s locked and uses two other parents."},
    ja={"相手を準備","確保した素材","「新たに作成」では目標を変えず、牧場から親を選び直します。ロックした個体は保護されます。","元を残し新規","別個体育成","元の個体は保護されます。新しい個体を再確認します。","#%s をスキル継承に使います。元に戻せません。","#%s を残し、別の親を使います。"},
    ko={"상대 준비","예약한 재료","새로 만들기를 선택하면 같은 목표로 목장에서 부모를 다시 고릅니다. 잠긴 개체는 보호됩니다.","원본 보존","새 개체 육성","원래 개체는 잠근 채 새 개체를 확인합니다.","#%s 개체를 스킬 계승에 사용합니다. 되돌릴 수 없습니다.","#%s 개체를 보호하고 다른 부모를 사용합니다."},
    fr={"Préparer","Ingrédients réservés","Nouvel exemplaire conserve votre objectif et choisit à nouveau les parents dans votre réserve. Les monstres verrouillés restent protégés.","Garder l’original","Nouvelle base","L’original reste protégé. Vérifiez le nouvel individu.","Le nº %s sera utilisé pour ses talents. Cette opération est irréversible.","Le nº %s reste protégé. Deux autres parents seront utilisés."},
    de={"Partner nötig","Reserviertes Material","Neues Exemplar behält das Ziel bei und wählt die Eltern erneut aus dem Bestand aus. Gesperrte Monster bleiben geschützt.","Original halten","Neue Basis","Das Original bleibt geschützt. Prüfe das neue Monster.","Verbraucht Nr. %s zur Talentvererbung. Nicht rückgängig zu machen.","Nr. %s bleibt geschützt. Zwei andere Eltern werden verwendet."},
    es={"Preparar","Material reservado","Nuevo ejemplar mantiene el objetivo y vuelve a elegir a los padres entre tus monstruos. Los monstruos bloqueados siguen protegidos.","Guardar original","Nueva base","El original sigue protegido. Revisa el nuevo ejemplar.","Se usará el n.º %s para heredar talentos. Es irreversible.","Se protege el n.º %s y se usan otros dos padres."},
    it={"Prepara","Materiali riservati","Nuovo esemplare mantiene lo stesso obiettivo e sceglie di nuovo i genitori tra i mostri disponibili. I mostri bloccati restano protetti.","Tieni originale","Nuova base","L’originale resta protetto. Verifica il nuovo esemplare.","Usa il n. %s per i talenti. Operazione irreversibile.","Il n. %s resta protetto. Si usano altri due genitori."},
}
function M.actions() return actions[locale.current()] or actions.en end
local another={
    ["zh-Hans"]={label="新做一只",full="请先腾出一个制作槽位。"},
    ["zh-Hant"]={label="新做一隻",full="請先空出一個製作欄位。"},
    en={label="New copy",full="Free a build slot first."},
    ja={label="新たに作成",full="先に育成枠を空けてください。"},
    ko={label="새로 만들기",full="먼저 육성 칸을 비우세요."},
    fr={label="Nouvel exemplaire",full="Libérez un emplacement."},
    de={label="Neues Exemplar",full="Zuerst einen Platz freimachen."},
    es={label="Nuevo ejemplar",full="Libera un espacio de cría."},
    it={label="Nuovo esemplare",full="Libera uno spazio di crescita."},
}
function M.another() return another[locale.current()] or another.en end
return M
