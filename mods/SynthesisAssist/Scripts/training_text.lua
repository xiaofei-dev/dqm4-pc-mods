-- Use the same item names in the action sheet, settings and shopping tasks.
local locale=require("synth_locale")
local M={}
local labels={
    ["zh-Hans"]={
        blood="考虑血统与强化上限",points="毕业后自动加点",size="自动调整体型",nature="自动调整性格",
        pointHelp="合成达标并锁定后，按归档方案从上到下分配技能点。点数不足时，下次复查再补。",
        sizeHelp="通关后按归档方案使用 S 或 L 体型种子。队伍和候补中的怪物需先放回牧场。",
        natureHelp="通关后按归档方案使用性格书。缺货时提示购买，不自动购买或使用属性种子。",
        open="使用道具",use="使用 1 个",book="%s之书",seed="%s种子",fruit="%s果实",large="超级%s",sp="技能",
        buy="前往枯木之国道具店购买。未上架时先推进剧情，补货后按 F6。",
        later="自动调整需通关并开启对应设置。也可手动使用。",unsafe="请先将怪物放回牧场再改体型。",sold="未持有",done="已使用",
        check="未能核实结果，请按 F6 重新核对库存和个体。",none="当前不可用或已达上限。",all="全部",bag="持有",
        note="只对当前个体使用，消耗背包中的 1 个道具。",manual="手动改为其他目标前，请先在怪物设置关闭对应的自动调整。",
        empty="背包里没有可用的养成道具。",post="已通关",pre="未确认通关",diff="当前",back="返回怪物"},
    ["zh-Hant"]={
        blood="考慮血統與強化上限",points="畢業後自動加點",size="自動調整體型",nature="自動調整性格",
        pointHelp="達標並鎖定後依封存方案由上而下分配技能點。不足時下次複查再補。",
        sizeHelp="通關後依封存方案使用 S 或 L 體型種子。隊伍及候補須先放回牧場。",
        natureHelp="通關後使用目標性格書。只提示購買，不自動購買或使用能力種子。",
        open="使用道具",use="使用 1 個",book="%s之書",seed="%s種子",fruit="%s果實",large="超級%s",sp="技能",
        buy="請到枯木之國道具店購買。未上架請先推進劇情，補貨後按 F6。",
        later="自動調整需通關並開啟對應設定。也可手動使用。",unsafe="請先將怪物放回牧場再改體型。",sold="未持有",done="已使用",
        check="無法確認結果，請按 F6 核對庫存與個體。",none="現時不可用或已達上限。",all="全部",bag="持有",
        note="僅對此個體使用，消耗背包中的 1 個道具。",manual="手動改為其他目標前，請先關閉對應的自動調整。",
        empty="背包裡沒有可用的養成道具。",post="已通關",pre="未確認通關",diff="目前",back="返回怪物"},
    de={blood="Abstammung und Verstärkung prüfen",points="Nach Abschluss SP verteilen",size="Größe automatisch anpassen",nature="Wesen automatisch anpassen",
        pointHelp="Nach dem Sperren werden SP von oben nach unten auf die gespeicherten Talente verteilt. Fehlende SP folgen bei der nächsten Prüfung.",
        sizeHelp="Nach dem Ende der Story werden je nach Plan S- oder L-Samen verwendet. Bringe Monster aus Team und Reserve zuerst auf die Weide.",
        natureHelp="Nach dem Ende der Story wird das passende Wesensbuch verwendet. Keine automatischen Käufe oder Samen für Statuswerte.",
        open="Gegenstände nutzen",use="1 verwenden",book="Wesensbuch „%s“",seed="%s-Samen",fruit="%s-Frucht",large="Super-%s",sp="Talent",
        buy="Im Gegenstandsladen in Immerwelk erhältlich. Spiele bei Bedarf die Story weiter und drücke nach dem Kauf F6.",
        later="Automatik nach Storyende, wenn aktiviert. Manuell auch vorher möglich.",unsafe="Bringe das Monster vor dem Größenwechsel auf die Weide.",sold="Nicht im Besitz",done="Verwendet",
        check="Ergebnis unklar. Prüfe mit F6 Monster und Inventar.",none="Nicht verfügbar oder Limit erreicht.",all="Alle",bag="Besitz",
        note="Nur dieses Monster erhält einen Gegenstand aus deinem Beutel.",manual="Schalte vor einer abweichenden Wahl die jeweilige Automatik aus.",
        empty="Keine Trainingsgegenstände im Beutel.",post="Story beendet",pre="Storyende unbestätigt",diff="Aktuell",back="Zum Monster"},
    fr={blood="Vérifier lignée et renforcement",points="Répartir les points à la fin",size="Ajuster la taille automatiquement",nature="Ajuster la personnalité automatiquement",
        pointHelp="Une fois le monstre verrouillé, les points vont aux talents enregistrés de haut en bas. La répartition reprend à la prochaine vérification.",
        sizeHelp="Après la fin de l’histoire, utilise les graines S ou L prévues. Renvoie d’abord les monstres de l’équipe et de la réserve à l’enclos.",
        natureHelp="Après la fin de l’histoire, utilise le livre prévu. Aucun achat ni usage de graines de caractéristiques en mode automatique.",
        open="Utiliser un objet",use="Utiliser 1",book="Livre « %s »",seed="Graine de %s",fruit="Fruit de %s",large="Super %s",sp="Talent",
        buy="En vente à la boutique d’objets du Boisflétri. Avance dans l’histoire si nécessaire, puis appuie sur F6 après l’achat.",
        later="Automatique après l’histoire si l’option est activée. Utilisation manuelle possible.",unsafe="Renvoie ce monstre à l’enclos avant de changer sa taille.",sold="Aucun en stock",done="Utilisé",
        check="Résultat incertain. Vérifie le monstre et l’inventaire avec F6.",none="Indisponible ou plafond atteint.",all="Tout",bag="En stock",
        note="Utilise un objet du sac sur ce monstre uniquement.",manual="Pour conserver un autre choix, désactive d’abord le réglage automatique correspondant.",
        empty="Aucun objet d’entraînement dans le sac.",post="Histoire terminée",pre="Fin non confirmée",diff="Actuel",back="Voir le monstre"},
    it={blood="Verifica stirpe e potenziamento",points="Assegna punti al completamento",size="Regola la taglia in automatico",nature="Regola il carattere in automatico",
        pointHelp="Dopo il blocco del mostro, i punti vanno ai talenti salvati dall’alto in basso. L’assegnazione riprende al prossimo controllo.",
        sizeHelp="A storia conclusa usa i semi S o L previsti dal piano. Riporta prima al recinto i mostri del gruppo e delle riserve.",
        natureHelp="A storia conclusa usa il libro previsto. Nessun acquisto automatico né uso automatico di semi per le statistiche.",
        open="Usa oggetti",use="Usane 1",book="Libro «%s»",seed="Seme di %s",fruit="Frutto di %s",large="Super %s",sp="Talento",
        buy="In vendita nel negozio di oggetti di Vizzalbero. Se necessario, prosegui nella storia e premi F6 dopo l’acquisto.",
        later="Automatico dopo la storia se l’opzione è attiva. Puoi anche usarlo a mano.",unsafe="Riporta il mostro al recinto prima di cambiare taglia.",sold="Esaurito",done="Usato",
        check="Esito da verificare. Premi F6 per controllare mostro e inventario.",none="Non disponibile o limite raggiunto.",all="Tutti",bag="Posseduti",
        note="Usa un oggetto della borsa solo su questo mostro.",manual="Per mantenere una scelta diversa, disattiva prima la relativa regolazione automatica.",
        empty="Nessun oggetto per l’allenamento nella borsa.",post="Storia conclusa",pre="Finale non verificato",diff="Attuale",back="Al mostro"},
    es={blood="Comprobar linaje y refuerzo",points="Asignar puntos al completar",size="Ajustar tamaño automáticamente",nature="Ajustar personalidad automáticamente",
        pointHelp="Al bloquear al monstruo, se asignan puntos a los talentos guardados de arriba abajo. Si faltan puntos, se continúa en la siguiente revisión.",
        sizeHelp="Al terminar la historia, usa las semillas S o L del plan. Devuelve antes al corral a los monstruos del equipo y de la reserva.",
        natureHelp="Al terminar la historia, usa el libro del plan. No se compran objetos ni se usan semillas de atributos de forma automática.",
        open="Usar objetos",use="Usar 1",book="Libro «%s»",seed="Semilla de %s",fruit="Fruto de %s",large="Super %s",sp="Talento",
        buy="A la venta en la tienda de objetos de Yermavida. Avanza en la historia si hace falta y pulsa F6 tras la compra.",
        later="Automático tras la historia si activas la opción. También puedes usarlo a mano.",unsafe="Devuelve al monstruo al corral antes de cambiar su tamaño.",sold="Sin existencias",done="Usado",
        check="Resultado sin verificar. Pulsa F6 para revisar el monstruo y el inventario.",none="No disponible o límite alcanzado.",all="Todo",bag="En la bolsa",
        note="Usa un objeto de la bolsa solo en este monstruo.",manual="Para conservar otra opción, desactiva antes el ajuste automático correspondiente.",
        empty="No hay objetos de entrenamiento en la bolsa.",post="Historia terminada",pre="Final sin verificar",diff="Actual",back="Ver monstruo"},
    ko={blood="혈통과 강화 상한 확인",points="완성 후 스킬 포인트 자동 배분",size="크기 자동 조정",nature="성격 자동 조정",
        pointHelp="완성된 몬스터를 잠근 뒤 저장한 스킬에 위에서부터 포인트를 배분합니다. 부족한 포인트는 다음 확인 때 배분합니다.",
        sizeHelp="스토리 클리어 후 저장한 목표에 맞춰 S 또는 L 크기 씨앗을 사용합니다. 파티와 대기 몬스터는 먼저 목장으로 보내세요.",
        natureHelp="스토리 클리어 후 목표 성격에 맞는 책을 사용합니다. 도구를 자동으로 구매하거나 능력치 씨앗을 자동으로 사용하지 않습니다.",
        open="도구 사용",use="1개 사용",book="%s의 책",seed="%s 씨앗",fruit="%s 열매",large="슈퍼 %s",sp="스킬",
        buy="메마른 나라 도구점에서 구매하세요. 아직 판매하지 않으면 스토리를 더 진행하고 구매 후 F6을 누르세요.",
        later="설정을 켜면 스토리 클리어 후 자동 조정됩니다. 직접 사용할 수도 있습니다.",unsafe="크기를 바꾸려면 먼저 목장으로 보내세요.",sold="미보유",done="사용 완료",
        check="결과를 확인할 수 없습니다. F6을 눌러 몬스터와 소지품을 확인하세요.",none="사용할 수 없거나 이미 상한에 도달했습니다.",all="전체",bag="보유",
        note="선택한 몬스터에게만 가방 속 도구 1개를 사용합니다.",manual="다른 목표로 직접 바꾸려면 먼저 해당 자동 조정을 끄세요.",
        empty="가방에 사용할 육성 도구가 없습니다.",post="클리어 완료",pre="클리어 미확인",diff="현재",back="몬스터로 돌아가기"},
    en={blood="Check lineage and enhancement",points="Auto-allocate SP on completion",size="Auto-adjust size",nature="Auto-adjust personality",
        pointHelp="Once locked, fill the saved talents from top to bottom. Unfinished talents resume on the next check.",
        sizeHelp="After story clear, use S or L seeds for the saved build. Return party and standby monsters to the paddock first.",
        natureHelp="After story clear, use the saved build’s book. Never buy items or spend stat seeds automatically.",
        open="Use items",use="Use one",book="%s book",seed="%s seed",fruit="%s fruit",large="Super %s",sp="Talent",
        buy="Buy at the item shop in Witherwood. Advance the story if unavailable, then press F6 after restocking.",
        later="Automatic after story clear if enabled. You can also use it manually.",unsafe="Return this monster to the paddock before changing size.",sold="Out of stock",done="Used",
        check="Result not verified. Press F6 to check the monster and inventory.",none="Unavailable or already at cap.",all="All",bag="Owned",
        note="Use one item from your bag on this monster only.",manual="To keep a different choice, disable the matching auto-adjustment first.",
        empty="No training items in your bag.",post="Story cleared",pre="Story clear unverified",diff="Current",back="Back to monster"},
    ja={blood="血統と強化上限を考慮",points="完成時にSPを自動配分",size="サイズを自動調整",nature="性格を自動調整",
        pointHelp="保護後、保存したスキルを上から順に配分。不足分は次回補います。",
        sizeHelp="クリア後にS・Lサイズのたねを使用。パーティとスタンバイは先に牧場へ。",
        natureHelp="クリア後に目標の性格の本を使用。自動購入と能力のたねの自動使用はしません。",
        open="道具を使う",use="1個使う",book="%sの本",seed="%sのたね",fruit="%sのきのみ",large="超%s",sp="スキル",
        buy="カレキの国の道具屋で購入。未入荷なら物語を進め、購入後にF6。",
        later="設定が有効ならクリア後に自動調整。手動でも使用できます。",unsafe="サイズ変更前に牧場へ戻してください。",sold="未所持",done="使用済み",
        check="結果未確認。F6で所持数と個体を確認してください。",none="使用不可または上限です。",all="すべて",bag="所持",
        note="この個体に所持品を1個使います。",manual="別の目標を維持するには、先に該当の自動調整をオフにしてください。",
        empty="育成用の道具を持っていません。",post="クリア済み",pre="クリア未確認",diff="現在",back="仲間に戻る"},
}
local seeds={["zh-Hans"]="种子与果实",["zh-Hant"]="種子與果實",en="Seeds",ja="たね・きのみ",
    de="Samen",fr="Graines",it="Semi",es="Semillas",ko="씨앗"}
function M.seeds() return seeds[locale.current()] or seeds.en end
function M.words()
    local l=labels[locale.current()] or labels.en
    return setmetatable({buy=locale.keys(l.buy),check=locale.keys(l.check)},{__index=l})
end
M.keys={toggleAutoPoints="buildAutoPoints",toggleAutoSize="buildAutoSize",toggleAutoNature="buildAutoNature"}
function M.settings(fields,settings)
    local l=M.words()
    local function add(action,title,caption)
        local key=M.keys[action]
        fields[#fields+1]={id=key,type="toggle",label=title,value=settings[key]~=false,
            caption=caption,help=caption,onToggle={id=action}}
    end
    add("toggleAutoPoints",l.points,l.pointHelp)
    add("toggleAutoSize",l.size,l.sizeHelp)
    add("toggleAutoNature",l.nature,l.natureHelp)
end
local presets={
    ["zh-Hans"]="变大后已登记的队伍会超过 4 格。请先调整登记队伍。",
    ["zh-Hant"]="變大後已登記的隊伍會超過 4 格。請先調整登記隊伍。",
    en="Size L would exceed four slots in a saved party. Adjust that party first.",
    ja="Lにすると登録パーティが4枠を超えます。先に編成を変更してください。",
    ko="L로 변경하면 등록 파티가 4칸을 초과합니다. 먼저 편성을 변경하세요.",
    fr="La taille L dépasserait quatre places dans un groupe enregistré. Ajustez-le d’abord.",
    de="Größe L würde vier Plätze überschreiten. Passe zuerst das gespeicherte Team an.",
    it="La taglia L supererebbe quattro posti in un gruppo salvato. Modifica prima il gruppo.",
    es="El tamaño L superaría las cuatro plazas de un equipo guardado. Ajusta primero el equipo.",
}
local readOnly={
    ["zh-Hans"]="当前仅可查看库存。回到能自由移动的地图或空白选亲页，按 F6 后再使用。",
    ["zh-Hant"]="目前僅可查看庫存。回到可自由移動的地圖或空白選親頁，按 F6 後再使用。",
    en="Inventory only. Return to free movement or the empty parent selection screen and press F6 to use items.",
    ja="所持数の確認のみ可能です。自由に動ける場所か親を選ぶ前の配合画面に戻り、F6 を押してください。",
    ko="보유 수량만 확인할 수 있습니다. 이동 가능한 필드나 부모 선택 전 화면에서 F6을 누르세요.",
    fr="Consultation uniquement. Revenez sur le terrain ou à la sélection des parents vide et appuyez sur F6.",
    de="Nur Anzeige. Kehre ins freie Spiel oder zur leeren Elternauswahl zurück und drücke F6.",
    it="Solo consultazione. Torna all’esplorazione o alla scelta dei genitori ancora vuota e premi F6.",
    es="Solo consulta. Vuelve al campo o a la selección de progenitores vacía y pulsa F6.",
}
local stockChanged={
    ["zh-Hans"]="库存刚刚变化，已更新数量。这次没有使用道具。",
    ["zh-Hant"]="庫存已變動，數量已更新。本次未使用道具。",
    en="Inventory changed. Quantities refreshed. No item was used.",
    ja="所持数が変わったため更新しました。道具は使っていません。",
    ko="보유 수량이 변경되어 갱신했습니다. 아이템은 사용하지 않았습니다.",
    fr="Stock modifié. Quantités mises à jour. Aucun objet utilisé.",
    de="Bestand geändert und aktualisiert. Kein Gegenstand verwendet.",
    it="Scorte cambiate e aggiornate. Nessun oggetto usato.",
    es="Se han actualizado las cantidades. No se ha usado ningún objeto.",
}
local unavailable={
    ["zh-Hans"]="游戏道具接口暂不可用，请按 F6 重新核对。",
    ["zh-Hant"]="遊戲道具功能暫時無法使用，請按 F6 重新核對。",
    en="The game’s item service is unavailable. Press F6 to check again.",
    ja="現在、道具を使用できません。F6 で再確認してください。",
    ko="현재 아이템을 사용할 수 없습니다. F6으로 다시 확인하세요.",
    fr="Le service des objets du jeu est indisponible. Appuyez sur F6 pour vérifier.",
    de="Die Gegenstandsfunktion ist nicht verfügbar. Mit F6 erneut prüfen.",
    it="Il servizio oggetti del gioco non è disponibile. Premi F6 per ricontrollare.",
    es="El servicio de objetos del juego no está disponible. Pulsa F6 para comprobarlo.",
}
function M.message(code)
    if code=="preset" then return presets[locale.current()] or presets.en end
    if code=="stockChanged" then return stockChanged[locale.current()] or stockChanged.en end
    if code=="readOnly" then return locale.keys(readOnly[locale.current()] or readOnly.en) end
    if code=="unavailable" then return locale.keys(unavailable[locale.current()] or unavailable.en) end
    local l=M.words()
    return code=="unsafe" and l.unsafe or code=="empty" and l.sold
        or code=="noeffect" and l.none or l.check
end
return M
