-- Keep the rebuild comparison visible at selection, review and after birth.
local locale=require("synth_locale")
local M={}
local copy={
    ["zh-Hans"]={"逐代改良","预计种子 %d → %d 颗。子代继承锁定，按实测值复核后再决定下一代。","本代先减少缺口。练到提示等级后按 F6 复核，仍有改善才合成。","另做一只","原个体保持锁定。此槽改用其他亲本。","另做预计本批达标","优化属性会逐代比较种子缺口。仅明确重做的个体可在超限时继续改良。每代单独核对，若另做更快，可保留原个体并切换亲本。"},
    ["zh-Hant"]={"逐代改良","預計種子 %d → %d 顆。子代繼承鎖定，依實測值再決定下一代。","本代先減少缺口。練到提示等級後按 F6 複核，仍有改善才配種。","另做一隻","原個體保持鎖定。此欄改用其他親本。","另做預計本批達標","最佳化屬性會逐代比較種子缺口。僅指定重做的個體可在超限時繼續改良。每代分別核對，若另做更快，可保留原個體並切換親本。"},
    en={"Improve in stages","Est. seeds %d → %d. The child inherits the lock. Check its actual stats before the next step.","Train to the levels shown and press F6. Continue only if the seed estimate improves.","Start fresh","The original stays locked. This slot will use other parents.","A new copy may meet the target this batch","Only a requested rebuild may exceed the seed budget while reducing the shortfall. Review each generation separately. If starting fresh is faster, you can keep the original locked and switch parents."},
    ja={"段階的に改良","必要な種の予測 %d → %d個。子はロックを引き継ぎ、実測値で次を判断します。","表示レベルまで育ててF6で再確認。改善できる場合のみ配合します。","新たに作成","元の個体をロックしたまま別の親を使います。","別個体なら今回で達成見込み","作り直しを指定した個体のみ、必要な種が減る場合に上限超過でも段階的に改良できます。毎回確認し、新規作成が早ければ元の個体を残して親を変更できます。"},
    ko={"세대별 개선","예상 씨앗 %d → %d개. 자식이 잠금을 이어받으며 실제 능력치로 다음 단계를 결정합니다.","표시된 레벨까지 키우고 F6으로 확인하세요. 개선될 때만 배합합니다.","새로 만들기","기존 개체는 잠근 채 다른 부모를 사용합니다.","새 개체로 이번에 달성 가능","다시 만들기를 지정한 개체만 씨앗이 줄어들 경우 한도를 넘어도 개선할 수 있습니다. 매 세대를 확인하세요. 새로 만드는 편이 빠르면 기존 개체를 남기고 부모를 바꿀 수 있습니다."},
    fr={"Par étapes","Graines prévues %d → %d. Le petit hérite du verrou. Vérifiez ses stats avant de poursuivre.","Atteignez les niveaux indiqués puis appuyez sur F6. Poursuivez seulement en cas de progrès.","Repartir à zéro","L’original reste verrouillé. D’autres parents seront utilisés.","Un autre exemplaire pourrait être prêt dès ce lot","Seule une reprise demandée peut dépasser le seuil en réduisant les graines requises. Vérifiez chaque génération. Si repartir à zéro est plus rapide, changez de parents en gardant l’original verrouillé."},
    de={"Schrittweise","Samen ca. %d → %d. Der Nachwuchs übernimmt die Sperre. Vor dem nächsten Schritt die Werte prüfen.","Bis zu den gezeigten Stufen trainieren und F6 drücken. Nur bei Verbesserung fortfahren.","Neu beginnen","Das Original bleibt gesperrt. Andere Eltern werden verwendet.","Neues Exemplar voraussichtlich in diesem Durchgang fertig","Nur bei gewünschter Neuzucht darf der sinkende Samenbedarf über dem Limit liegen. Jede Generation einzeln prüfen. Ist ein Neustart schneller, bleiben beim Elternwechsel die Originale geschützt."},
    it={"Per gradi","Semi previsti %d → %d. Il figlio eredita il blocco. Verifica i valori reali prima di continuare.","Raggiungi i livelli indicati e premi F6. Continua solo se il fabbisogno cala.","Ricomincia","L’originale rimane bloccato. Si useranno altri genitori.","Un altro esemplare potrebbe essere pronto in questo lotto","Solo una ricostruzione richiesta può superare la soglia se i semi necessari diminuiscono. Controlla ogni generazione. Se è più rapido, cambia genitori e conserva l’originale."},
    es={"Por etapas","Semillas previstas %d → %d. La cría hereda el bloqueo. Comprueba sus atributos antes de continuar.","Alcanza los niveles indicados y pulsa F6. Continúa solo si mejora el cálculo.","Empezar de cero","El original queda bloqueado. Se usarán otros padres.","Otro ejemplar podría estar listo en este lote","Solo una reconstrucción solicitada puede superar el límite si se reduce la cantidad de semillas. Comprueba cada generación. Si es más rápido, cambia de padres y conserva el original."}
}
local original={
    ["zh-Hans"]="原个体按目标配置预计需 %d 颗",["zh-Hant"]="原個體依目標配置預計需 %d 顆",
    en="Original at target settings, approx. %d seeds",ja="元の個体の目標設定での予測は種%d個",
    ko="목표 설정 기준 기존 개체 예상 씨앗 %d개",fr="Original avec les réglages cibles, environ %d graines",
    de="Original mit Zielwerten, ca. %d Samen",it="Originale con le impostazioni previste, circa %d semi",
    es="Original con la configuración objetivo, unas %d semillas",
}
function M.original(n) return (original[locale.current()] or original.en):format(n) end
function M.words() return copy[locale.current()] or copy.en end
function M.step(s) return M.words()[2]:format(s.before,s.after) end
return M
