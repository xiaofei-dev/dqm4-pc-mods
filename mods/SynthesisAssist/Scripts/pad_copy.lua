-- Short single-line hints. Read the selected mod language on each call so
-- switching languages does not leave stale controller labels on the panel.
local locale=require("synth_locale")
local P={}
local copy={
    en={
        setting="Gamepad controls",
        description="Center both sticks and hold only L3 for 1 second. In the field this toggles tasks. At parent selection with both slots empty it starts a search.",
        normal="LB/RB Tabs   LT/RT Subtabs   A Select   B Back   View Guide",
        preview="X Toggle pair   Y Tips   Menu Review pairs   View Guide",
        review="A Select   B Back   Right stick Scroll   Y Tips",
        edit="Steam Deck: Steam+X Keyboard   B Back",
        guide="D-pad Topics   Right stick Scroll   B Back",
        number="Left/Right -1/+1   A/B Finish",
    },
    fr={
        setting="Commandes à la manette",
        description="Recentrez les sticks et maintenez L3 seul pendant 1 s. Sur le terrain, les tâches s’affichent ou se masquent. Avec les deux cases de parents vides, la recherche démarre.",
        normal="LB/RB Onglets  LT/RT Sections  A Choisir  B Retour  View Guide",
        preview="X Cocher/décocher  Y Aide  Menu Vérifier les paires  View Guide",
        review="A Choisir   B Retour   Stick droit Défiler   Y Aide",
        edit="Steam Deck : Steam+X Clavier   B Retour",
        guide="Croix Rubriques   Stick droit Défiler   B Retour",
        number="Gauche/Droite -1/+1   A/B Terminer",
    },
    it={
        setting="Comandi del controller",
        description="Centra le levette e tieni premuto solo L3 per 1 secondo. Sul campo mostri o nascondi le attività. Con entrambi gli slot dei genitori vuoti avvii la ricerca.",
        normal="LB/RB Schede  LT/RT Sezioni  A Scegli  B Indietro  View Guida",
        preview="X Seleziona/deseleziona  Y Aiuto  Menu Verifica  View Guida",
        review="A Scegli   B Indietro   Levetta destra Scorri   Y Aiuto",
        edit="Steam Deck: Steam+X Tastiera   B Indietro",
        guide="Croce direzionale Temi   Levetta destra Scorri   B Indietro",
        number="Sinistra/Destra -1/+1   A/B Fine",
    },
    de={
        setting="Controller-Steuerung",
        description="Zentriere die Sticks und halte nur L3 1 Sekunde gedrückt. Im Feld blendest du Aufgaben ein oder aus. Bei zwei leeren Elternplätzen startest du die Suche.",
        normal="LB/RB Tabs  LT/RT Untertabs  A Wählen  B Zurück  View Hilfe",
        preview="X Paar umschalten   Y Tipps   Menu Paare prüfen   View Hilfe",
        review="A Wählen   B Zurück   Rechter Stick Scrollen   Y Tipps",
        edit="Steam Deck: Steam+X Tastatur   B Zurück",
        guide="Steuerkreuz Themen   Rechter Stick Scrollen   B Zurück",
        number="Links/Rechts -1/+1   A/B Fertig",
    },
    es={
        setting="Controles del mando",
        description="Centra los sticks y mantén pulsado solo L3 durante 1 segundo. En el campo muestras u ocultas las tareas. Con los dos espacios de progenitores vacíos inicias la búsqueda.",
        normal="LB/RB Pestañas  LT/RT Secciones  A Elegir  B Atrás  View Guía",
        preview="X Marcar/desmarcar  Y Ayuda  Menu Revisar parejas  View Guía",
        review="A Elegir   B Atrás   Stick derecho Desplazar   Y Ayuda",
        edit="Steam Deck: Steam+X Teclado   B Atrás",
        guide="Cruceta Temas   Stick derecho Desplazar   B Atrás",
        number="Izquierda/Derecha -1/+1   A/B Terminar",
    },
    ["zh-Hans"]={
        setting="手柄操作",
        description="摇杆回中，单独长按左摇杆（L3）满 1 秒。大地图上显示或隐藏任务提示，空白选亲页开始搜索配对。",
        normal="LB/RB 主分类  LT/RT 子分类  A 确定  B 返回  View 说明",
        preview="X 切换勾选  Y 提示  Menu 核对配对  View 说明",
        review="A 操作  B 返回  右摇杆 滚动  Y 提示",
        edit="Steam Deck 按 Steam+X 调出键盘  B 返回",
        guide="十字键 切换章节  右摇杆 滚动  B 返回",
        number="左/右 -1/+1  A/B 结束编辑",
    },
    ["zh-Hant"]={
        setting="手把操作",
        description="搖桿回到中央，單獨長按左搖桿（L3）滿 1 秒。大地圖上顯示或隱藏任務提示，空白選親頁開始搜尋配對。",
        normal="LB/RB 主分類  LT/RT 子分類  A 確定  B 返回  View 說明",
        preview="X 切換勾選  Y 提示  Menu 核對配對  View 說明",
        review="A 操作  B 返回  右搖桿 捲動  Y 提示",
        edit="Steam Deck 按 Steam+X 叫出鍵盤  B 返回",
        guide="方向鍵 切換章節  右搖桿 捲動  B 返回",
        number="左/右 -1/+1  A/B 結束編輯",
    },
    ja={
        setting="コントローラー操作",
        description="スティックを中央に戻し、L3 だけを 1 秒間押し込みます。フィールドではタスクの表示切り替え、親の両枠が空のときは配合検索を行います。",
        normal="LB/RB タブ  LT/RT サブタブ  A 決定  B 戻る  View ガイド",
        preview="X ペア選択切替  Y ヒント  Menu ペア確認  View ガイド",
        review="A 決定  B 戻る  右スティック スクロール  Y ヒント",
        edit="Steam Deck：Steam+X キーボード  B 戻る",
        guide="方向キー 項目選択  右スティック スクロール  B 戻る",
        number="左/右 -1/+1  A/B 編集終了",
    },
    ko={
        setting="컨트롤러 조작",
        description="스틱을 중앙에 놓고 L3만 1초간 길게 누르세요. 필드에서는 할 일을 표시하거나 숨기고 부모 두 칸이 비어 있으면 배합 검색을 시작합니다.",
        normal="LB/RB 탭  LT/RT 하위 탭  A 선택  B 뒤로  View 가이드",
        preview="X 조합 선택 전환  Y 도움말  Menu 조합 검토  View 가이드",
        review="A 선택  B 뒤로  오른쪽 스틱 스크롤  Y 도움말",
        edit="Steam Deck: Steam+X 키보드  B 뒤로",
        guide="방향키 항목 선택  오른쪽 스틱 스크롤  B 뒤로",
        number="왼쪽/오른쪽 -1/+1  A/B 편집 종료",
    },
}

local function current()
    return copy[locale.current()] or copy.en
end
function P.setting() return current().setting end
function P.description() return current().description end
function P.fieldHelp()
    return locale.t("大地图上单独长按 L3 满 1 秒或按 F2，显示或隐藏任务提示。选择会保存到 F4。键盘按 F6 打开方案并刷新任务，已隐藏的提示不会重现。PgUp / PgDn 翻页。","In the field, hold L3 alone for 1 second or press F2 to show or hide tasks. This saves your choice in F4. F6 opens plans and refreshes tasks without changing visibility. PgUp / PgDn turn pages.")
end
function P.legend(mode,compact)
    local c=current()
    if compact then
        if mode=="preview" then
            return (c.preview:gsub("%s%s+Y .-  +Menu ","   Menu "):gsub("%s%s+View .*$",""))
        elseif mode~="edit" and mode~="number" then
            return (c.normal:gsub("%s%s+LT/RT .-  +A ","   A "):gsub("%s%s+View .*$",""))
        end
    end
    if mode=="preview" or mode=="review" or mode=="edit" or mode=="guide" or mode=="number" then
        return c[mode]
    end
    return c.normal
end
return P
