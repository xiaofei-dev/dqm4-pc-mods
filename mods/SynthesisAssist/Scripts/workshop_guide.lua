-- Text only. Each language follows the same topic order and has three
-- labelled steps per topic. Build fresh rows so UI state cannot leak across
-- opens or survive a language change.
local locale=require("synth_locale")
local priorityView=require("priority_view")
local M={}
local topics={"start","rules","goals","reserves","monsters","review","recovery","gamepad","builds"}
local source={
    gamepad="gamepad",builds="builds",completed="builds",trainingItems="builds",
    settings="rules",parents="rules",priorities="rules",
    goals="goals",skills="goals",
    quotas="goals",locks="reserves",
    wanted="monsters",wantedDone="monsters",monsters="monsters",routeReserves="reserves",reserves="reserves",monsterSettings="monsters",
    review="review",confirm="review",batchReview="review",recovery="recovery",
}
local copy={
    en={
        button="Guide",
        start={"Quick start",
            "F6 · Find pairs","Leave both parent slots empty and press F6 or hold L3 for 1 second. You can browse synthesis during the search. The preview opens as soon as the results are ready and both slots are empty. F8 cancels the search.",
            "Choose pairs","Select a row to check parents and inheritance. Exclude any pairs you want to keep out.",
            "F9 · Review selected pairs","Check the totals. Only the final confirmation starts synthesis and consumes the listed parents."},
        rules={"Pairing rules",
            "Parent filters","Set the minimum level and maximum enhancement for both parents. The SP gap compares spent and unspent points combined.",
            "Protect individuals","Favourites and all 8 party and reserve slots are protected by default. To keep a specific monster, mark it as a favourite and leave protection on.",
            "Priorities","Move criteria up or down. Ties go to the next one. Rules save automatically. Press F6 to search again."},
        goals={"Talent reserves",
            "Set a minimum","From the preview, press Home. Use − or + beside a talent, or select the number to edit it. Set it to 0 to remove the minimum. Ordinary pairings protect the copies you have. A shortfall can affect pair ranking but never guarantees extra copies.",
            "Read the list","Owned counts this tier, including protected monsters. The branch marks a shared minimum across all tiers of a direct upgrade. Fusion talents have separate minimums. Select a talent to see its SP costs and effects.",
            "%s","Choose a monster, then select 1–3 talents for that slot. Preview the build to check its pairs and missing materials."},
        reserves={"Reserves and locks",
            "When reserves apply","Pausing reserves keeps the saved numbers. Check these exceptions before you confirm a batch.",
            "F2 · %s","In the pair preview, press F2 to see why parents are protected. Adjust favourite and party protection in Parent filters. Parent locks from earlier versions remain active until released.",
            "%s","Verify the talent and individual IDs. Confirming releases every parent locked for this talent. Other protections still apply."},
        monsters={"Monsterpedia goals",
            "Spoilers and settings","Confirm the spoiler warning once to open Monsters. If you cancel, ordinary pairs can still unlock entries. In %s, “%s” is on by default unless “%s” is active. Turning targeting off pauses saved goals. Turning off “%s” also pauses builds. Use “%s” to relax route limits.",
            "Goals and locks","Filter by multiple ranks or reset with “%s”. Choose up to 4 missing species you can breed, from G to X. Each new entry frees its slot. F6 prioritizes X trees and locks them automatically. Lock other trees manually. See “%s” for the purpose of each reservation.",
            "Scouting guide","The 7 gift species and 2 scout-only species show how to get them and cannot be selected as goals. Enable the guide in F4 to see which monsters to scout or train for entries and builds. Each batch lists up to 100 catches."},
        builds={"Monster builds",
            "Choose a build","In Monsters → Monster builds, select a species and 1–3 talents per slot or duplicate a build. Under “%s”, pick a team. “%s” replaces all 4 slots. Edit each member’s primary stat and size in “%s”. “%s” shows species caps and traits. The slot compares six stats, projected at Lv.1 and measured at Lv.100.",
            "F6 · Find pairs","F6 plans Monsterpedia routes first, then builds and cleanup. “Preview builds” checks only build pairs. Review with F9. If a route unlocks your species, scan again after synthesis to check its talents. Each slot and plan tree counts remaining syntheses including the current batch. ≈ is an estimate and ≥ a minimum.",
            "Lineage and protection","“%s” retains the chosen talents. Turn it off to pause both lineage and enhancement. Each slot locks and favorites a separate monster once its species and talents match, the primary stat reaches the best lineage for its species (e.g. 7/7 or 10/10), and enhancement reaches the rank cap (+100 for X). After each synthesis for a build, including intermediate steps, your settings control the use of personality books and size seeds. At Lv.100, rescan and fill gaps with seeds or fruit. No more synthesis is needed."},
        review={"Review and backup",
            "Net changes","Both + and − columns stay visible even at zero. The same talent gained 4 times and lost 5 times shows a net loss of 1. SP filters keep warnings about spending reserved talents visible.",
            "Inspect a talent","Select a talent to see every contributing pair. Exclude unwanted pairs and check the revised totals.",
            "Save in game first","Auto backup is on by default. Each batch copies the last save on disk and replaces latest.zip after verification. If backup fails, no SP or parents are spent. Turn it off in F4 to keep the old backup without creating a new one."},
        gamepad={"Gamepad",
            "L3 · Open and navigate","With both parent slots empty, center the sticks and hold only L3 for 1 second to search. Release and tap L3 again to cancel. LB/RB switch tabs and LT/RT switch subtabs. Move with the D-pad or left stick. Scroll details with the right stick.",
            "Choose and review","A activates a control. X toggles a pair, Y shows or hides tips, View opens the guide and Menu reviews selected pairs. For a risky action, select Confirm, then press A separately. Holding A never repeats it. B goes back or stops remaining pairs.",
            "Numbers and search","Press A on a number, adjust by 1 with left or right, then press A or B to finish. Use -10 or +10 for larger steps. Press A in the search box to type. On Steam Deck, Steam+X opens the keyboard."},
        recovery={"Last batch",
            "F8 · Stop","Stop remaining pairs. A submitted pair is still checked. Spent points and completed syntheses are not undone.",
            "F5 · Review progress","Check skipped and uncertain pairs in the paddock. Recalculate eligible original pairs, then review and confirm the new preview.",
            "Discard previous list","Confirm only to clear the recovery list. This keeps completed syntheses and does not restore a save."},
    },
    ["zh-Hans"]={
        button="使用说明",
        start={"快速上手",
            "F6 · 搜索配对","在普通配种的空白选亲页按 F6 或单独长按 L3 满 1 秒，开始后台搜索。搜索时可以继续浏览合成界面。完成后，两个亲本栏都空着时自动显示预览。按 F8 取消搜索。",
            "挑选配对","点一行查看亲本和继承技能。不想合成的配对，点「排除」。",
            "F9 · 核对所选配对","查看整批变化。只有点击「确认并开始合成」后，才会开始合成并消耗列出的亲本。"},
        rules={"配对规则",
            "亲本筛选","最低等级和最高强化对双方都生效。技能点差按每只亲本已投入和未分配的点数合计比较。",
            "保护个体","默认保护喜欢的怪物和所有出战、替补成员。要留下某一只，请标为喜欢并保持保护开启。",
            "合成优先级","上下移动各项，前一项相同时才比较下一项。规则自动保存，按 F6 重新搜索。"},
        goals={"技能预留",
            "设置份数","在预览中按 Home。点技能旁的 − 或 + 调整份数，也可以点数字直接修改。填 0 取消预留。普通配对会保护已有份数，缺口会影响配对排序，但不保证补齐。",
            "查看列表","持有只算本阶，含受保护怪物的技能。分支图标表示单线升级各阶共用预留。双材料技能单独计算。点技能查看各档 SP 和效果。",
            "%s","选定怪物后，给每个槽位指定 1–3 条技能。点「预览制作」查看配对和缺少的材料。"},
        reserves={"预留与锁定",
            "预留生效范围","暂停预留会保留设置。确认合成前，请留意以下例外。",
            "F2 · %s","在配对预览中按 F2 查看保护原因。可在「亲本筛选」调整喜爱和队伍保护。旧版本锁定的亲本在解除前仍受保护。",
            "%s","核对技能和个体编号。确认后会解除为这项技能锁定的所有亲本。其他保护仍然有效。"},
        monsters={"图鉴目标",
            "剧透提示与设置","首次打开「怪物」需确认剧透提示，确认后会记住选择。取消后，普通配对仍可顺带开新图鉴。在「%s」中，「%s」默认开启，启用「%s」时除外。关闭定向会暂停并保留已选目标。关闭「%s」还会暂停毕业制作。可按需开启「%s」。",
            "选择目标与锁定","评级可以多选，点「%s」重置。从 G 到 X 最多选 4 种可合成的未获得怪物，登记后腾出名额。F6 扫描时优先安排 X 级并自动锁定整棵树，其他评级可手动锁定。在「%s」查看每只怪物的预留用途。",
            "抓怪指引","7 种赠送怪物和 2 种只能捕获的怪物仅显示获取提示，无法选为合成目标。在 F4 开启常驻指引，合并查看图鉴和毕业制作需要捕获或练级的怪物。每批最多列出 100 只要抓的怪物。"},
        builds={"毕业制作",
            "选择队伍或自选","在「怪物 → 毕业制作」每槽选一种怪物和 1 至 3 条技能，支持复制。在「%s」选队后点「%s」可替换全部 4 槽。套用后在「%s」逐只调整血统主属性和体型。「%s」可查种族上限和特性。槽位内的六维对比在 Lv.1 预测、Lv.100 实测。",
            "F6 · 搜索配对","F6 先排图鉴，再排毕业制作和清理。「预览制作」仅勾选毕业配对。按 F9 核对。本批图鉴会产出同种怪物时，先开图鉴，合成后重扫，再按实际技能继续制作。 槽位和方案树的剩余次数含本批合成。≈ 表示估算，≥ 表示至少还需的次数。",
            "血统与成品保护","「%s」会保留目标技能，关闭后暂停血统和强化合成。每槽独占一只。种类与技能匹配、主属性血统达到该种族可配出的上限（如 7/7 或 10/10）、强化达到评级上限（X 级 +100）即锁定并自动加入喜爱。每次毕业合成（含中间代）后按设置使用性格书和体型种子。练到 Lv.100 后重扫，用种子或果实补足差值，无需为此合成。"},
        review={"核对与备份",
            "查看净变化","增加（+）和减少（−）两栏固定显示，数量为 0 时也保留。同一技能增加 4 份、减少 5 份，汇总为净减少 1 份。切换 SP 筛选时，动用预留的提醒始终可见。",
            "追查技能变化","点技能可查看所有增加和减少它的配对。排除不想做的配对后，再核对新总数。",
            "先在游戏内存档","自动备份默认开启。每批合成前会备份最近写入磁盘的存档，校验通过后替换 latest.zip。备份失败时会停止，不消耗技能点或亲本。在 F4 中关闭后不再新建备份，已有备份会保留。"},
        gamepad={"手柄操作",
            "L3 · 打开与导航","两个亲本栏都空着时，让摇杆回中，单独长按 L3 满 1 秒开始搜索。松开后再短按 L3 可取消搜索。 LB/RB 切换主分类，LT/RT 切换子分类。用十字键或左摇杆移动，右摇杆滚动详情。",
            "选择与核对","A 操作，X 切换配对勾选，Y 显示或隐藏提示，View 打开使用说明，Menu 核对所选配对。涉及消耗等操作时，先选中确认按钮，再单独按一次 A。长按不会重复确认。B 返回，合成中按 B 停止后续配对。",
            "数字与搜索","选中数字框后按 A，左右每次调整 1，按 A 或 B 结束编辑。也可以直接选 -10 或 +10。选中搜索框后按 A 输入。Steam Deck 上按 Steam+X 调出键盘。"},
        recovery={"上次批次",
            "F8 · 停止","停止后续配对。已提交的这一对仍会核对结果。已投入的技能点和已完成的合成不会撤销。",
            "F5 · 核对进度","查看跳过和待核实的配对，先核对牧场。只重算仍符合条件的原配对，看完新预览后再确认。",
            "放弃旧名单","确认后只清除续做名单，已完成的合成会保留，也不会还原存档。"},
    },
    ["zh-Hant"]={
        button="使用說明",
        start={"快速上手",
            "F6 · 搜尋配對","在一般配種的空白選親頁按 F6 或單獨長按 L3 滿 1 秒，開始背景搜尋。搜尋時可以繼續瀏覽合成畫面。完成後，兩個親本欄都空著時自動顯示預覽。按 F8 取消搜尋。",
            "挑選配對","點選一列查看親本與繼承技能。不想合成的配對，請點「排除」。",
            "F9 · 核對所選配對","查看整批變化。只有按下「確認並開始合成」後，才會開始合成並消耗列出的親本。"},
        rules={"配對規則",
            "親本篩選","最低等級與最高強化對雙方都生效。技能點數差會比較兩隻親本各自已投入與未分配的點數總和。",
            "保護個體","預設保護喜歡的怪物與所有出戰、替補成員。要留下特定個體，請標為喜歡並保持保護開啟。",
            "合成優先順序","上下移動各項，前一項相同時才比較下一項。規則會自動儲存，按 F6 重新搜尋。"},
        goals={"技能預留",
            "設定份數","在預覽中按 Home。點技能旁的 − 或 + 調整份數，也可以點數字直接修改。填 0 取消預留。一般配對會保護現有份數，缺額會影響配對排序，但不保證補足。",
            "查看清單","持有只算本階，含受保護怪物的技能。分支圖示表示單線升級各階共用預留。雙材料技能分開計算。點技能查看各階段 SP 和效果。",
            "%s","選定怪物後，為每個欄位指定 1–3 個技能。點「預覽製作」查看配對和缺少的材料。"},
        reserves={"預留與鎖定",
            "預留生效範圍","暫停預留會保留設定。確認合成前，請留意以下例外。",
            "F2 · %s","在配對預覽中按 F2 查看保護原因。可在「親本篩選」調整喜愛和隊伍保護。舊版本鎖定的親本在解除前仍受保護。",
            "%s","核對技能與個體編號。確認後會解除為這項技能鎖定的所有親本。其他保護仍然有效。"},
        monsters={"圖鑑目標",
            "劇透提示與設定","首次開啟「怪物」需確認劇透提示，確認後會記住選擇。取消後，普通配對仍可順便開新圖鑑。在「%s」中，「%s」預設開啟，啟用「%s」時除外。關閉定向會暫停並保留已選目標。關閉「%s」還會暫停畢業製作。可視需要開啟「%s」。",
            "選擇目標與鎖定","評級可多選，選「%s」重設。從 G 到 X 最多選 4 種可合成的未取得怪物，登錄後騰出名額。F6 掃描時優先安排 X 級並自動鎖定整棵樹，其他評級可手動鎖定。在「%s」查看每隻怪物的預留用途。",
            "抓怪指引","7 種贈送怪物和 2 種只能捕獲的怪物僅顯示取得提示，無法選為合成目標。在 F4 開啟常駐指引，合併查看圖鑑和畢業製作需要捕獲或練級的怪物。每批最多列出 100 隻要抓的怪物。"},
        builds={"畢業製作",
            "選擇隊伍或自選","在「怪物 → 畢業製作」每個欄位選一種怪物和 1 至 3 條技能，可複製方案。在「%s」選隊後按「%s」可取代全部 4 個欄位。套用後在「%s」逐隻調整血統主屬性和體型。「%s」可查種族上限和特性。欄位內的六項能力比較在 Lv.1 預測、Lv.100 實測。",
            "F6 · 搜尋配對","F6 先排圖鑑，再排畢業製作和清理。「預覽製作」僅勾選畢業配對。按 F9 核對。本批圖鑑會產出同種怪物時，先開圖鑑，合成後重新掃描，再按實際技能繼續製作。 欄位與方案樹的剩餘次數包含本批合成。≈ 表示預估，≥ 表示至少還需的次數。",
            "血統與成品保護","「%s」會保留目標技能，關閉後暫停血統與強化合成。每個欄位各占一隻。種類與技能符合、主屬性血統達到該種族可配出的上限（如 7/7 或 10/10）、強化達到評級上限（X 級 +100）即鎖定並自動加入最愛。每次畢業配種（含中間代）後依設定使用性格書和體型種子。練到 Lv.100 後重新掃描，用種子或果實補足差額，無需再次合成。"},
        review={"核對與備份",
            "查看淨變化","增加（+）和減少（−）兩欄固定顯示，數量為 0 時也保留。同一技能增加 4 份、減少 5 份，合計為淨減少 1 份。切換 SP 篩選時，動用預留的提醒始終可見。",
            "追查技能變化","點選技能可查看所有增加和減少該技能的配對。排除不想做的配對後，再核對新總數。",
            "先在遊戲內存檔","自動備份預設開啟。每批合成前會備份最近一次寫入磁碟的存檔，驗證通過後取代 latest.zip。備份失敗時會停止，不消耗技能點數或親本。在 F4 中關閉後不再建立新備份，並保留現有備份。"},
        gamepad={"手把操作",
            "L3 · 開啟與導覽","兩個親本欄都空著時，讓搖桿回到中央，單獨長按 L3 滿 1 秒開始搜尋。放開後再短按 L3 可取消搜尋。 LB/RB 切換主分類，LT/RT 切換子分類。用方向鍵或左搖桿移動，右搖桿捲動詳細內容。",
            "選擇與核對","A 執行操作，X 切換配對勾選，Y 顯示或隱藏提示，View 開啟使用說明，Menu 核對所選配對。涉及消耗等操作時，先選取確認按鈕，再單獨按一次 A。長按不會重複確認。B 返回，合成時按 B 可停止後續配對。",
            "數字與搜尋","選取數字欄位後按 A，左右每次調整 1，按 A 或 B 結束編輯。也可直接選 -10 或 +10。選取搜尋欄後按 A 輸入。使用 Steam Deck 時，按 Steam+X 叫出鍵盤。"},
        recovery={"上次批次",
            "F8 · 停止","停止後續配對。已送出的這一對仍會核對結果。已投入的技能點數與已完成的合成不會復原。",
            "F5 · 核對進度","查看跳過與待核實的配對，先核對牧場。只重新計算仍符合條件的原配對，看完新預覽後再確認。",
            "放棄舊名單","確認後只清除續做名單，已完成的合成會保留，也不會還原存檔。"},
    },
    ja={
        button="使い方",
        start={"はじめに",
            "F6 · 組み合わせを探す","通常配合で両親の枠を空けて F6 を押すか、L3 を 1 秒間押し込むと検索します。検索中も配合画面を操作できます。完了すると両枠が空いた親選択画面で候補を自動表示します。F8 で中止します。",
            "組み合わせを選ぶ","行を選ぶと親と引き継ぐスキルが表示されます。配合したくない組は除外してください。",
            "F9 · 選択したペアを確認","全体の変化を確認します。最後に開始を決定すると、表示された親を使って配合が始まります。"},
        rules={"配合ルール",
            "親の絞り込み","最低レベルと強化値の上限は両親に適用されます。ポイント差は使用済みと未使用の合計で比べます。",
            "個体を保護する","初期設定ではお気に入りとスタメン・控えの計 8 枠を保護します。残したい個体はお気に入りにして保護を有効にしてください。",
            "配合の優先順位","項目を並べ替えます。同じ条件なら次の項目で比較します。設定は自動保存されます。F6 で再検索します。"},
        goals={"スキル保護",
            "保護数を設定","プレビューで Home を押し、スキルの横の − と + で数を調整します。数字を選ぶと直接入力できます。0 で解除します。通常の配合では所持分を保護します。不足分は優先順位に影響しますが、必ず補えるとは限りません。",
            "一覧の見方","所持数はその段階のみで、保護中のモンスターも含みます。枝の印は進化前後で保護数を共有することを示します。2 種類のスキルを組み合わせる場合は別に数えます。スキルを選ぶと必要 SP と効果を確認できます。",
            "%s","モンスターを選び、各枠にスキルを 1～3 個指定します。育成プランのプレビューで配合候補と不足素材を確認できます。"},
        reserves={"確保とロック",
            "保護の範囲","保護を一時停止しても設定は残ります。確定前に以下の例外を確認してください。",
            "F2 · %s","配合プレビューで F2 を押すと保護の理由がわかります。お気に入りとパーティーの保護は親の絞り込みで変更できます。旧版でロックした親は解除するまで保護されます。",
            "%s","スキルと個体 ID を確認してください。確定すると、このスキルのためにロックした親をすべて解除します。他の保護は維持されます。"},
        monsters={"図鑑目標",
            "ネタバレの確認と設定","「モンスター」を初めて開く際にネタバレの確認があります。キャンセルしても通常の配合で図鑑を埋められます。「%s」の「%s」は「%s」が有効な場合を除き、初期設定でオンです。オフにすると目標を保存して一時停止します。「%s」をオフにすると育成プランも停止します。条件を緩めるには「%s」を有効にします。",
            "目標の選択とロック","ランクは複数選択でき、「%s」で絞り込みを解除します。G～Xの配合できる未登録種を最大4種選びます。登録後は枠が空きます。F6 で検索するとXランクを優先し、ツリー全体を自動ロックします。他のランクは手動でロックできます。「%s」で各個体の用途を確認できます。",
            "スカウトガイド","プレゼント限定の7種とスカウト限定の2種は入手方法のみ表示され、配合目標には選べません。F4 で常時表示を有効にすると、図鑑と育成プランに必要なスカウトやレベル上げの対象をまとめて確認できます。スカウトは1回に最大100体まで表示します。"},
        builds={"育成プラン",
            "プランを選ぶ","「モンスター → 育成プラン」で種族とスキルを1～3個選ぶか、プランを複製します。「%s」から選び「%s」で全4枠を置き換えます。「%s」で各枠の血統を伸ばす能力とサイズを変更できます。「%s」で種族上限と特性を確認できます。各枠で6能力のLv.1時の予測とLv.100時の実測を確認できます。",
            "F6 · ペアを検索","F6 は図鑑、育成、整理の順に計画します。「プランを確認」では育成用のペアだけを選択します。F9 で確認します。同じ種族を図鑑に登録する場合は、配合後に再検索してスキルを確認します。 各枠とプランツリーの残り配合回数には今回分を含みます。≈ は目安、≥ は最低回数です。",
            "血統と保護","「%s」は指定スキルを残します。オフにすると血統とプラス値を伸ばす配合を停止します。種族とスキルが一致し、目標能力の血統がその種族で可能な最高点（例 7/7、10/10）、プラス値がランク上限（Xは+100）に達すると、各枠に別々の個体を確保してお気に入りに登録します。育成プランでは中間個体も含め、配合のたびに設定に応じて性格の本とサイズのたねを使います。Lv.100で再確認し、種や木の実で不足分を補えば再配合は不要です。"},
        review={"確認とバックアップ",
            "差し引きの変化","増加（+）と減少（−）の両列は 0 件でも表示されます。同じスキルが 4 増え、5 減ると差し引き 1 減です。SP で絞り込んでも確保したスキルを使う警告は残ります。",
            "内訳を見る","スキルを選ぶと増減に関わるすべての組が表示されます。不要な組を除外して合計を確認してください。",
            "先にゲーム内でセーブ","自動バックアップは初期設定でオンです。配合前にディスク上の最新のセーブデータをコピーし、検証後に latest.zip を置き換えます。失敗時はSPや親を消費する前に停止します。F4でオフにすると新しいバックアップは作成せず、既存のものを残します。"},
        gamepad={"コントローラー操作",
            "L3 · 起動と移動","親の両枠を空け、スティックを中央に戻し、L3 だけを 1 秒間押し込むと検索を開始します。一度離してから L3 を短く押すと中止します。 LB/RBでタブ、LT/RTでサブタブを切り替えます。方向キーか左スティックで移動し、右スティックで詳細をスクロールします。",
            "選択と確認","Aで決定、Xでペアの選択を切り替えます。Yでヒントを表示・非表示にし、Viewでガイドを開き、Menuで選んだペアを確認します。親を消費する操作などは、確認ボタンを選んでから改めてAを押します。長押しでは繰り返しません。Bで戻り、配合中は残りのペアを停止します。",
            "数値と検索","数値欄で A を押し、左右で 1 ずつ調整し、A か B で編集を終えます。-10 と +10 も選べます。検索欄で A を押すと入力できます。Steam Deck では Steam+X でキーボードを開きます。"},
        recovery={"前回の一括配合",
            "F8 · 停止","残りの配合を停止します。決定済みの組は結果を確認します。割り振ったポイントや完了した配合は元に戻りません。",
            "F5 · 進行状況","スキップした組と確認が必要な組を牧場で確認します。元の組のうち条件を満たすものだけを再計算し、プレビューを再確認して開始します。",
            "前回のリストを破棄","確認すると再開用のリストだけを消去します。完了した配合は残り、セーブデータは復元されません。"},
    },
    ko={
        button="사용법",
        start={"시작하기",
            "F6 · 배합 검색","일반 배합에서 부모 두 칸을 비우고 F6 키를 누르거나 L3을 1초간 길게 눌러 검색하세요. 검색 중에도 배합 화면을 사용할 수 있습니다. 검색이 끝나면 두 칸이 빈 부모 선택 화면에서 미리보기가 자동으로 열립니다. F8 키로 취소하세요.",
            "조합 선택","행을 선택하면 부모와 계승 스킬을 볼 수 있습니다. 원하지 않는 조합은 제외하세요.",
            "F9 · 선택한 조합 확인","전체 변화를 확인하세요. 마지막으로 시작을 확정해야 표시된 부모를 사용해 배합을 시작합니다."},
        rules={"배합 규칙",
            "부모 필터","최소 레벨과 최대 강화 수치는 부모 양쪽에 적용됩니다. 포인트 차이는 사용한 포인트와 남은 포인트의 합계를 기준으로 비교합니다.",
            "개체 보호","기본적으로 즐겨찾기와 출전 및 대기 8칸의 몬스터를 보호합니다. 특정 개체를 남기려면 즐겨찾기에 등록하고 보호를 켜 두세요.",
            "배합 우선순위","항목 순서를 바꾸세요. 동점이면 다음 항목으로 비교합니다. 규칙은 자동 저장됩니다. F6으로 다시 검색하세요."},
        goals={"스킬 보존",
            "최소 수량 설정","미리보기에서 Home을 누르세요. 스킬 옆의 − 또는 +로 수량을 조절하거나 숫자를 눌러 직접 입력하세요. 0으로 설정하면 해제됩니다. 일반 배합은 현재 보유량을 보호합니다. 부족한 수량은 배합 순위에 영향을 주지만 반드시 채워지지는 않습니다.",
            "목록 읽기","보유량은 보호 중인 몬스터를 포함해 현재 단계만 셉니다. 가지 아이콘은 한 줄로 진화하는 스킬의 모든 단계가 최소 수량을 공유한다는 뜻입니다. 두 재료가 필요한 스킬은 따로 셉니다. 스킬을 선택하면 필요한 SP와 효과를 볼 수 있습니다.",
            "%s","몬스터를 선택하고 슬롯마다 스킬을 1~3개 지정하세요. 육성 계획을 미리 보면 배합과 부족한 재료를 확인할 수 있습니다."},
        reserves={"최소 수량과 잠금",
            "보존 범위","보존을 일시 정지해도 설정은 유지됩니다. 확정하기 전에 다음 예외를 확인하세요.",
            "F2 · %s","배합 미리보기에서 F2를 누르면 보호 이유가 표시됩니다. 부모 필터에서 즐겨찾기와 파티 보호를 변경할 수 있습니다. 이전 버전에서 잠근 부모는 해제할 때까지 보호됩니다.",
            "%s","스킬과 개체 ID를 확인하세요. 확정하면 이 스킬을 위해 잠근 부모가 모두 해제됩니다. 다른 보호 설정은 유지됩니다."},
        monsters={"도감 목표",
            "스포일러 안내 및 설정","몬스터 탭을 처음 열 때만 스포일러 안내를 확인합니다. 취소해도 일반 배합으로 새 종을 등록할 수 있습니다. ‘%s’의 ‘%s’ 옵션은 ‘%s’ 사용 시를 제외하고 기본으로 켜집니다. 끄면 선택한 목표를 저장하고 잠시 멈춥니다. ‘%s’도 끄면 육성 계획까지 멈춥니다. 조건을 완화하려면 ‘%s’ 옵션을 켜세요.",
            "목표 선택과 잠금","여러 랭크를 선택하거나 ‘%s’ 선택으로 필터를 초기화하세요. G부터 X까지 배합 가능한 미등록 종을 최대 4종 고릅니다. 등록하면 자리가 생깁니다. F6 검색 시 X랭크를 우선하며 트리 전체가 자동으로 잠깁니다. 다른 랭크는 직접 잠글 수 있습니다. ‘%s’에서 각 몬스터의 용도를 확인하세요.",
            "스카우트 안내","선물 전용 7종과 스카우트 전용 2종은 입수 방법만 표시되며 배합 목표로 선택할 수 없습니다. F4에서 상시 표시를 켜면 도감과 육성 계획을 위해 스카우트하거나 레벨을 올려야 할 몬스터를 함께 볼 수 있습니다. 스카우트 대상은 한 번에 최대 100마리까지 표시됩니다."},
        builds={"육성 계획",
            "육성 계획 선택","‘몬스터 → 육성 계획’에서 종족과 스킬 1~3개를 고르거나 계획을 복사하세요. ‘%s’에서 팀을 고른 다음 ‘%s’을 누르면 4칸 모두 교체됩니다. ‘%s’에서 각 칸의 혈통 목표 능력과 크기를 바꾸세요. ‘%s’에서 종족 상한과 특성을 확인할 수 있습니다. 각 칸에 6개 능력의 Lv.1 예측치와 Lv.100 실측치가 표시됩니다.",
            "F6 · 조합 검색","F6은 도감, 육성, 정리 순으로 계획합니다. ‘계획 미리 보기’는 육성 조합만 선택합니다. F9로 확인하세요. 같은 종족을 도감에 등록할 때는 배합 후 다시 검색해 실제 스킬을 확인하세요. 각 칸과 계획 트리의 남은 배합 횟수에는 이번 배합도 포함됩니다. ≈는 예상치, ≥는 최소 횟수입니다.",
            "혈통과 보호","‘%s’는 지정한 스킬을 유지합니다. 끄면 혈통과 강화를 위한 배합을 모두 멈춥니다. 종족과 스킬이 일치하고 주 능력치의 혈통이 해당 종족의 최고점(예시 7/7, 10/10), 강화가 랭크 상한(X는 +100)에 도달하면 칸마다 한 마리씩 잠그고 즐겨찾기에 추가합니다. 육성 배합을 할 때마다 중간 개체에도 설정에 따라 성격 책과 크기 씨앗을 사용합니다. Lv.100에 다시 확인하고 부족분을 씨앗이나 열매로 채우면 추가 배합은 필요 없습니다."},
        review={"검토와 백업",
            "순변화 확인","증가(+)와 감소(−) 두 열은 0개일 때도 표시됩니다. 같은 스킬이 4개 늘고 5개 줄면 1개 감소로 표시됩니다. SP 필터를 바꿔도 확보한 스킬 사용 경고는 유지됩니다.",
            "상세 내역","스킬을 누르면 증감에 관련된 모든 조합을 볼 수 있습니다. 원하지 않는 조합을 제외하고 합계를 다시 확인하세요.",
            "먼저 게임에서 저장","자동 백업은 기본적으로 켜져 있습니다. 배합 전 디스크에 마지막으로 저장한 데이터를 복사하고 검증한 뒤 latest.zip을 교체합니다. 백업에 실패하면 SP나 부모를 소모하기 전에 중단합니다. F4에서 끄면 새 백업을 만들지 않고 기존 백업을 유지합니다."},
        gamepad={"컨트롤러 조작",
            "L3 · 열기와 이동","부모 두 칸을 비우고 스틱을 중앙에 놓은 뒤 L3만 1초간 길게 누르면 검색합니다. 손을 뗀 뒤 L3를 짧게 누르면 검색을 취소합니다. LB/RB로 탭을, LT/RT로 하위 탭을 전환합니다. 방향키나 왼쪽 스틱으로 이동하고 오른쪽 스틱으로 상세 내용을 스크롤합니다.",
            "선택 및 검토","A로 실행하고 X로 조합을 선택하거나 해제합니다. Y로 도움말을 켜거나 끄고 View로 가이드를 열며 Menu로 선택한 조합을 검토합니다. 부모를 소모하는 등의 작업은 확인 버튼을 선택한 후 A를 따로 눌러야 합니다. 길게 눌러도 반복되지 않습니다. B로 돌아가거나 남은 배합을 중지합니다.",
            "숫자와 검색","숫자 칸에서 A를 누르고 좌우로 1씩 조정한 뒤 A 또는 B로 편집을 마치세요. -10과 +10 버튼도 선택할 수 있습니다. 검색창에서 A를 누르면 입력할 수 있습니다. Steam Deck에서는 Steam+X로 키보드를 엽니다."},
        recovery={"지난 일괄 배합",
            "F8 · 중지","남은 배합을 중지합니다. 이미 제출한 조합은 결과를 확인합니다. 사용한 포인트나 완료된 배합은 되돌리지 않습니다.",
            "F5 · 진행 상황","건너뛴 조합과 확인이 필요한 조합을 목장에서 확인하세요. 기존 조합 중 조건에 맞는 조합만 다시 계산하고 새 미리보기를 확인한 뒤 확정하세요.",
            "이전 목록 폐기","확정하면 재개 목록만 지웁니다. 완료된 배합은 유지되며 저장 데이터는 복원되지 않습니다."},
    },
    fr={
        button="Guide",
        start={"Premiers pas",
            "F6 · Chercher des paires","Les deux cases vides, appuyez sur F6 ou maintenez L3 pendant 1 s. Vous pouvez parcourir le menu de synthèse. Dès que les résultats sont prêts, l’aperçu s’ouvre sur la sélection des parents si les deux cases sont vides. F8 annule la recherche.",
            "Choisir les paires","Sélectionnez une ligne pour vérifier les parents et les talents transmis. Excluez les paires que vous souhaitez épargner.",
            "F9 · Vérifier la sélection","Examinez le bilan. Seule la confirmation finale lance la synthèse et utilise les parents indiqués."},
        rules={"Règles de synthèse",
            "Filtres des parents","Le niveau minimum et le renforcement maximum concernent les deux parents. L’écart de points tient compte des points attribués et disponibles.",
            "Protéger un individu","Les favoris et les 8 places de l’équipe et de la réserve sont protégés par défaut. Pour garder un individu, ajoutez-le aux favoris et laissez cette protection active.",
            "Priorités","Déplacez les critères. Le suivant départage les ex æquo. Les règles sont enregistrées automatiquement. F6 relance la recherche."},
        goals={"Réserves de talents",
            "Fixer un minimum","Dans l’aperçu, appuyez sur Home. Utilisez − ou + à côté du talent ou sélectionnez le nombre pour le modifier. Saisissez 0 pour supprimer le minimum. Les paires ordinaires protègent le stock existant. Un manque peut influencer le classement sans garantir de nouveaux exemplaires.",
            "Lire la liste","Le nombre possédé ne concerne que ce palier et inclut les monstres protégés. La branche indique un minimum commun à toute la lignée. Les talents de fusion ont leur propre minimum. Sélectionnez un talent pour voir ses coûts en SP et ses effets.",
            "%s","Choisissez un monstre et 1 à 3 talents par emplacement. L’aperçu du profil indique les paires et les ingrédients manquants."},
        reserves={"Réserves et verrous",
            "Portée des réserves","La mise en pause conserve les réglages. Vérifiez les exceptions suivantes avant de confirmer.",
            "F2 · %s","Dans l’aperçu des paires, appuyez sur F2 pour voir les motifs de protection. Réglez la protection des favoris et de l’équipe dans les filtres des parents. Les parents verrouillés dans une version précédente restent protégés jusqu’au déverrouillage.",
            "%s","Vérifiez le talent et les identifiants. La confirmation libère tous les parents verrouillés pour ce talent. Les autres protections restent actives."},
        monsters={"Objectifs du bestiaire",
            "Spoilers et réglages","Confirmez une fois pour afficher les espèces inconnues. Si vous annulez, les synthèses ordinaires peuvent toujours enrichir le bestiaire. Dans %s, « %s » est actif par défaut sauf avec « %s ». Le désactiver suspend les objectifs enregistrés. Désactiver « %s » suspend aussi les profils. Pour assouplir les limites, activez « %s ».",
            "Objectifs et verrouillage","Filtrez plusieurs rangs ou réinitialisez avec « %s ». Choisissez jusqu’à 4 espèces à synthétiser du rang G au rang X encore absentes du bestiaire. Chaque inscription libère une place. F6 donne la priorité aux arbres X et les verrouille. Verrouillez les autres manuellement. « %s » précise le rôle de chaque monstre.",
            "Guide de recrutement","Les 7 espèces offertes et les 2 réservées au recrutement indiquent uniquement comment les obtenir. Activez le guide dans F4 pour voir les monstres à recruter ou à entraîner pour le bestiaire et les profils. Chaque lot compte au plus 100 recrues."},
        builds={"Profils de monstres",
            "Choisir un profil","Dans Monstres → Profils de monstres, choisissez une espèce et 1 à 3 talents ou dupliquez un profil. Choisissez une équipe dans « %s ». « %s » remplace les 4 profils. Modifiez la statistique cible et la taille dans « %s ». « %s » indique les plafonds et traits de l’espèce. Chaque profil compare les six valeurs prévues au Lv.1 ou mesurées au Lv.100.",
            "F6 · Chercher des duos","F6 donne la priorité au bestiaire, puis aux profils et au tri. « Aperçu des profils » coche uniquement les duos des profils. Vérifiez avec F9. Si la même espèce est débloquée, relancez la recherche après la synthèse. Le nombre de synthèses restantes par profil et dans l’arbre inclut ce lot. ≈ indique une estimation et ≥ un minimum.",
            "Lignée et protection","« %s » conserve les talents. Désactivez cette option pour suspendre les synthèses de lignée et de renforcement. Chaque profil protège un monstre distinct et l’ajoute aux favoris quand l’espèce et les talents concordent, que la lignée de l’attribut principal atteint le maximum de l’espèce (7/7 ou 10/10 par exemple) et le renforcement celui du rang (+100 pour X). Après chaque synthèse du profil, même intermédiaire, les livres de personnalité et les graines de taille sont utilisés selon vos réglages. Au niv. 100, vérifiez à nouveau et comblez les écarts avec des graines ou fruits, sans autre synthèse."},
        review={"Bilan et sauvegarde",
            "Variation nette","Les colonnes + et − restent visibles même à zéro. Pour un même talent, 4 gains et 5 pertes donnent une perte nette de 1. Les alertes d’utilisation des réserves restent visibles quel que soit le filtre de SP.",
            "Voir le détail","Sélectionnez un talent pour voir toutes les paires concernées. Excluez les paires indésirables et vérifiez les nouveaux totaux.",
            "Sauvegarder d’abord en jeu","La copie auto est activée par défaut. Avant chaque lot, une copie de la dernière sauvegarde sur disque remplace latest.zip après vérification. En cas d’échec, aucun SP ni parent n’est utilisé. Désactivez la copie dans F4 pour conserver l’ancienne sans en créer de nouvelle."},
        gamepad={"Manette",
            "L3 · Ouvrir et naviguer","Les deux cases de parents vides, recentrez les sticks et maintenez L3 seul pendant 1 s pour lancer la recherche. Relâchez et appuyez brièvement sur L3 pour annuler. LB/RB changent d’onglet et LT/RT de section. Naviguez avec la croix ou le stick gauche. Faites défiler les détails avec le stick droit.",
            "Sélection et vérification","A active une commande, X coche ou décoche une paire et Y affiche ou masque les astuces. View ouvre le guide. Menu vérifie les paires choisies. Pour une action sensible, sélectionnez le bouton de confirmation, puis appuyez à nouveau sur A. Un appui long ne répète pas l’action. B revient en arrière ou arrête les paires suivantes.",
            "Nombres et recherche","Sur un nombre, appuyez sur A, ajustez de 1 avec gauche ou droite puis terminez avec A ou B. Utilisez -10 ou +10 pour aller plus vite. Dans la recherche, appuyez sur A pour saisir du texte. Sur Steam Deck, Steam+X ouvre le clavier."},
        recovery={"Dernier lot",
            "F8 · Arrêter","Arrête les paires suivantes. Le résultat d’une paire déjà soumise reste à vérifier. Les points dépensés et les synthèses terminées sont conservés.",
            "F5 · Vérifier la progression","Vérifiez dans l’enclos les paires ignorées ou incertaines. Recalculez les paires d’origine encore admissibles, puis vérifiez et confirmez le nouvel aperçu.",
            "Effacer la liste précédente","La confirmation efface uniquement la liste de reprise. Elle conserve les synthèses terminées et ne restaure aucune sauvegarde."},
    },
    it={
        button="Guida",
        start={"Primi passi",
            "F6 · Cerca coppie","Con entrambi gli slot vuoti, premi F6 o tieni premuto L3 per 1 secondo. Puoi usare il menu di sintesi durante la ricerca. Al termine, l’anteprima si apre nella scelta dei genitori se entrambi gli slot sono vuoti. F8 annulla la ricerca.",
            "Scegli le coppie","Seleziona una riga per controllare genitori e talenti ereditati. Escludi le coppie che vuoi risparmiare.",
            "F9 · Verifica coppie scelte","Controlla i totali. Solo la conferma finale avvia la sintesi e consuma i genitori indicati."},
        rules={"Regole di sintesi",
            "Filtri genitori","Il livello minimo e il potenziamento massimo valgono per entrambi. La differenza di punti comprende quelli assegnati e quelli disponibili.",
            "Proteggi un individuo","I preferiti e gli 8 posti di squadra e riserva sono protetti di default. Per tenere un individuo, aggiungilo ai preferiti e lascia attiva la protezione.",
            "Priorità","Riordina i criteri. In caso di parità vale il successivo. Le regole si salvano automaticamente. Premi F6 per cercare di nuovo."},
        goals={"Riserve di talenti",
            "Imposta un minimo","Nell’anteprima premi Home. Usa − o + accanto al talento o seleziona il numero per modificarlo. Inserisci 0 per togliere il minimo. Le coppie ordinarie proteggono le copie disponibili. Una carenza può influire sulla priorità senza garantire nuove copie.",
            "Leggi l’elenco","Il conteggio riguarda solo questo livello e include i mostri protetti. Il ramo indica un minimo condiviso da tutti i livelli della stessa linea. I talenti di fusione hanno un minimo separato. Seleziona un talento per vederne i costi in SP e gli effetti.",
            "%s","Scegli un mostro e da 1 a 3 talenti per slot. L’anteprima del profilo mostra le coppie e i materiali mancanti."},
        reserves={"Riserve e blocchi",
            "Quando valgono le riserve","La pausa conserva le impostazioni. Controlla queste eccezioni prima di confermare.",
            "F2 · %s","Nell’anteprima delle coppie premi F2 per vedere i motivi della protezione. Regola la protezione di preferiti e squadra nei filtri dei genitori. I genitori bloccati nelle versioni precedenti restano protetti finché non li sblocchi.",
            "%s","Controlla il talento e gli ID. La conferma sblocca tutti i genitori riservati per questo talento. Le altre protezioni restano attive."},
        monsters={"Obiettivi del bestiario",
            "Spoiler e impostazioni","Conferma una volta per vedere le specie sconosciute. Se annulli, puoi ancora scoprirle con le sintesi normali. In %s, «%s» è attivo di base salvo quando usi «%s». Disattivalo per sospendere gli obiettivi salvati. Disattivando «%s» sospendi anche i profili. Attiva «%s» per allentare i limiti.",
            "Obiettivi e blocco","Seleziona più ranghi o azzera il filtro con «%s». Scegli fino a 4 specie da sintetizzare non ancora registrate, dal rango G a X. Ogni registrazione libera un posto. F6 dà priorità agli alberi X e li blocca automaticamente. Puoi bloccare gli altri a mano. «%s» indica a cosa serve ogni mostro.",
            "Guida al reclutamento","Per le 7 specie in regalo e le 2 esclusive del reclutamento trovi solo le istruzioni per ottenerle. Attiva la guida in F4 per vedere quali mostri reclutare o allenare per il bestiario e i profili. Ogni gruppo elenca fino a 100 mostri da reclutare."},
        builds={"Profili mostri",
            "Scegli un profilo","In Mostri → Profili mostri scegli una specie e da 1 a 3 talenti o duplica un profilo. Seleziona una squadra in «%s». «%s» sostituisce tutti e 4 i profili. Per ciascuno modifica statistica principale e taglia in «%s». «%s» mostra limiti e tratti della specie. Ogni profilo confronta sei statistiche, stimate al Lv.1 ed effettive al Lv.100.",
            "F6 · Cerca coppie","F6 dà priorità al bestiario, poi ai profili e al riordino. «Anteprima profili» seleziona solo le coppie dei profili. Verifica con F9. Se sblocchi la stessa specie, ripeti la ricerca dopo la sintesi. Il totale delle sintesi rimanenti nel profilo e nell’albero include il lotto attuale. ≈ indica una stima e ≥ un minimo.",
            "Stirpe e protezione","«%s» conserva i talenti. Disattivalo per sospendere le sintesi per stirpe e potenziamento. Ogni profilo blocca un mostro distinto e lo aggiunge ai preferiti se specie e talenti corrispondono, la stirpe della statistica principale raggiunge il massimo della specie (ad es. 7/7 o 10/10) e il potenziamento il limite del rango (+100 per X). Dopo ogni sintesi del profilo, anche intermedia, si usano libri e semi di taglia secondo le tue impostazioni. Al liv. 100 ricontrolla e colma le lacune con semi o frutti senza altre sintesi."},
        review={"Verifica e backup",
            "Saldo netto","Le colonne + e − restano visibili anche a zero. Se ottieni 4 copie di un talento e ne perdi 5, il saldo è −1. Gli avvisi sull’uso delle riserve restano visibili con ogni filtro SP.",
            "Esamina un talento","Seleziona un talento per vedere tutte le coppie coinvolte. Escludi quelle indesiderate e ricontrolla i totali.",
            "Salva prima nel gioco","Il backup automatico è attivo di default. Prima di ogni lotto, una copia verificata dell’ultimo salvataggio su disco sostituisce latest.zip. In caso di errore non si consumano SP né genitori. Disattivalo in F4 per tenere il backup esistente senza crearne altri."},
        gamepad={"Controller",
            "L3 · Apri e naviga","Con entrambi gli slot dei genitori vuoti, centra le levette e tieni premuto solo L3 per 1 secondo per cercare. Rilascia e premi brevemente L3 per annullare. LB/RB cambiano scheda e LT/RT cambiano sezione. Usa la croce direzionale o la levetta sinistra per muoverti e la destra per scorrere i dettagli.",
            "Scelta e verifica","A esegue il comando, X seleziona o deseleziona una coppia e Y mostra o nasconde i suggerimenti. View apre la guida e Menu mostra le coppie da verificare. Per le azioni delicate, seleziona il pulsante di conferma e premi di nuovo A. Tenere premuto A non ripete l’azione. B torna indietro o ferma le coppie successive.",
            "Numeri e ricerca","Premi A su un numero, usa sinistra o destra per cambiare di 1 e termina con A o B. Usa -10 o +10 per intervalli maggiori. Premi A nel campo di ricerca per scrivere. Su Steam Deck, Steam+X apre la tastiera."},
        recovery={"Ultimo lotto",
            "F8 · Interrompi","Ferma le coppie successive. L’esito della coppia già inviata viene comunque verificato. I punti spesi e le sintesi completate restano invariati.",
            "F5 · Verifica i progressi","Controlla le coppie saltate o incerte nel recinto. Ricalcola le coppie originali ancora idonee, poi verifica e conferma la nuova anteprima.",
            "Elimina la lista precedente","La conferma cancella solo l’elenco di ripresa. Le sintesi completate restano valide e il salvataggio non viene ripristinato."},
    },
    de={
        button="Anleitung",
        start={"Schnellstart",
            "F6 · Paare suchen","Mit leeren Elternplätzen F6 drücken oder L3 1 Sekunde lang halten. Du kannst das Synthesemenü weiter nutzen. Nach der Suche öffnet sich die Vorschau bei der Elternwahl automatisch, sobald beide Plätze leer sind. F8 bricht die Suche ab.",
            "Paare wählen","Wähle eine Zeile, um Eltern und vererbte Talente zu prüfen. Schließe unerwünschte Paare aus.",
            "F9 · Auswahl prüfen","Prüfe die Gesamtbilanz. Erst die letzte Bestätigung startet die Synthese und verbraucht die aufgeführten Eltern."},
        rules={"Paarungsregeln",
            "Eltern filtern","Mindestlevel und maximale Verstärkung gelten für beide Eltern. Der Punktevergleich zählt verteilte und freie Punkte zusammen.",
            "Einzelne Monster schützen","Favoriten und alle 8 Plätze in Gruppe und Reserve sind standardmäßig geschützt. Markiere einzelne Monster als Favoriten und lass den Schutz aktiv.",
            "Prioritäten","Ordne die Kriterien. Bei Gleichstand zählt das nächste. Die Regeln werden automatisch gespeichert. Mit F6 suchst du erneut."},
        goals={"Talentreserven",
            "Minimum festlegen","Drücke in der Vorschau Home. Nutze − oder + neben dem Talent oder wähle die Zahl zur direkten Eingabe. 0 hebt das Minimum auf. Normale Paarungen schützen vorhandene Exemplare. Fehlende Exemplare können die Rangfolge beeinflussen, werden aber nicht garantiert ergänzt.",
            "Liste lesen","Der Bestand zählt nur diese Stufe und umfasst geschützte Monster. Das Zweigsymbol kennzeichnet ein gemeinsames Minimum für alle Stufen einer Linie. Fusionstalente haben ein eigenes Minimum. Wähle ein Talent für SP-Kosten und Effekte.",
            "%s","Wähle ein Monster und 1 bis 3 Talente pro Platz. Die Profilvorschau zeigt Paarungen und fehlende Zutaten."},
        reserves={"Reserven und Sperren",
            "Geltungsbereich","Beim Pausieren bleiben die Einstellungen erhalten. Prüfe vor der Bestätigung diese Ausnahmen.",
            "F2 · %s","Drücke in der Paarvorschau F2 für die Schutzgründe. Den Schutz für Favoriten und Team änderst du in den Elternfiltern. Eltern aus früheren Versionen bleiben bis zur Freigabe gesperrt.",
            "%s","Prüfe das Talent und die Kennungen. Die Bestätigung gibt alle für dieses Talent gesperrten Eltern frei. Andere Schutzregeln gelten weiter."},
        monsters={"Monsterziele",
            "Spoiler und Einstellungen","Bestätige einmal, um unbekannte Arten zu sehen. Brichst du ab, kannst du sie durch normale Paarungen entdecken. Unter %s ist „%s“ standardmäßig aktiv, außer bei „%s“. Ausschalten pausiert gespeicherte Ziele. Schaltest du „%s“ aus, pausieren auch die Profile. Mit „%s“ lockerst du die Grenzen.",
            "Ziele und Sperren","Filtere mehrere Ränge oder setze den Filter mit „%s“ zurück. Wähle bis zu 4 fehlende Arten der Ränge G bis X, die du züchten kannst. Jeder Eintrag gibt einen Platz frei. F6 bevorzugt X-Bäume und sperrt sie automatisch. Andere Bäume sperrst du selbst. „%s“ zeigt den Zweck jeder Reservierung.",
            "Anwerbehilfe","Bei 7 geschenkten und 2 nur anwerbbaren Arten siehst du lediglich, wie du sie erhältst. Aktiviere die Hilfe unter F4. Sie zeigt gemeinsam, welche Monster du für Bestiarium und Profile anwerben oder trainieren musst. Jede Liste enthält bis zu 100 anzuwerbende Monster."},
        builds={"Monsterprofile",
            "Profil wählen","Wähle unter Monster → Monsterprofile eine Art und 1 bis 3 Talente oder kopiere ein Profil. Wähle unter „%s“ ein Team. „%s“ ersetzt alle 4 Profile. Ändere Hauptwert und Größe je Profil unter „%s“. „%s“ zeigt Artgrenzen und Merkmale. Das Profil vergleicht sechs Werte als Prognose auf Lv.1 und als Messung auf Lv.100.",
            "F6 · Paare suchen","F6 plant zuerst das Bestiarium, dann Profile und Aufräumen. „Profilvorschau“ markiert nur Paare für Profile. Prüfe die Auswahl mit F9. Wird dieselbe Art freigeschaltet, suche nach der Synthese erneut. Die übrigen Synthesen im Profil und im Planbaum enthalten die aktuelle Serie. ≈ steht für eine Schätzung und ≥ für die Mindestzahl.",
            "Abstammung und Schutz","„%s“ erhält die Talente. Abschalten pausiert die Zucht für Abstammung und Verstärkung. Jedes Profil schützt ein eigenes Monster und markiert es als Favorit, wenn Art und Talente stimmen, die Abstammung beim Hauptwert das Artmaximum erreicht (z. B. 7/7 oder 10/10) und die Verstärkung das Ranglimit (+100 bei X). Nach jeder Zucht für das Profil gelten deine Einstellungen für Wesensbücher und Größensamen auch für Zwischenformen. Prüfe auf Stufe 100 erneut und fülle Lücken mit Samen oder Früchten. Keine weitere Zucht nötig."},
        review={"Prüfung und Sicherung",
            "Gesamtbilanz","Die Spalten + und − bleiben auch bei 0 sichtbar. 4 neue und 5 verlorene Exemplare desselben Talents ergeben einen Verlust von 1. Warnungen zum Verbrauch von Reserven bleiben bei jedem SP-Filter sichtbar.",
            "Talent prüfen","Wähle ein Talent, um alle beteiligten Paare zu sehen. Schließe unerwünschte Paare aus und prüfe die neue Bilanz.",
            "Zuerst im Spiel speichern","Das Auto-Backup ist standardmäßig aktiv. Vor jeder Serie ersetzt eine geprüfte Kopie des letzten Spielstands auf der Festplatte die Datei latest.zip. Bei einem Fehler werden weder SP noch Eltern verbraucht. Über F4 kannst du neue Backups ausschalten und das alte behalten."},
        gamepad={"Controller",
            "L3 · Öffnen und bewegen","Zentriere bei leeren Elternplätzen die Sticks und halte nur L3 1 Sekunde gedrückt, um zu suchen. Lass L3 los und drücke es erneut kurz, um die Suche abzubrechen. LB/RB wechseln den Tab, LT/RT den Untertab. Navigiere mit Steuerkreuz oder linkem Stick. Der rechte Stick scrollt durch die Details.",
            "Auswählen und prüfen","A führt eine Aktion aus, X schaltet die Paarauswahl um und Y blendet Tipps ein oder aus. View öffnet die Hilfe, Menu zeigt die gewählten Paare zur Prüfung. Wähle bei kritischen Aktionen die Bestätigung und drücke A separat. Gedrückthalten löst die Aktion nicht erneut aus. B geht zurück oder stoppt weitere Paare.",
            "Zahlen und Suche","Drücke im Zahlenfeld A, ändere den Wert mit links oder rechts um 1 und beende die Eingabe mit A oder B. Für größere Schritte verwende -10 oder +10. Drücke im Suchfeld A zum Tippen. Auf dem Steam Deck öffnet Steam+X die Tastatur."},
        recovery={"Letzte Serie",
            "F8 · Anhalten","Stoppt die übrigen Paare. Ein bereits übermitteltes Paar wird noch geprüft. Ausgegebene Punkte und abgeschlossene Synthesen bleiben bestehen.",
            "F5 · Fortschritt prüfen","Prüfe übersprungene und unklare Paare im Gehege. Berechne die noch zulässigen ursprünglichen Paare neu. Prüfe und bestätige dann die neue Vorschau.",
            "Alte Liste verwerfen","Die Bestätigung löscht nur die Liste zum Fortsetzen. Abgeschlossene Synthesen bleiben erhalten. Es wird kein Spielstand wiederhergestellt."},
    },
    es={
        button="Guía",
        start={"Primeros pasos",
            "F6 · Buscar parejas","Con ambos espacios vacíos, pulsa F6 o mantén pulsado L3 durante 1 segundo. Puedes seguir usando el menú de síntesis. Al terminar, la vista previa se abre en la selección de progenitores cuando ambos espacios están vacíos. F8 cancela la búsqueda.",
            "Elegir parejas","Selecciona una fila para revisar los progenitores y los talentos heredados. Excluye las parejas que quieras conservar.",
            "F9 · Revisar las parejas","Revisa el balance. Solo la confirmación final inicia la síntesis y consume los progenitores indicados."},
        rules={"Reglas de emparejamiento",
            "Filtrar progenitores","El nivel mínimo y la mejora máxima se aplican a ambos progenitores. Para comparar los puntos se suman los asignados y los disponibles.",
            "Proteger individuos","Los favoritos y los 8 puestos del equipo y la reserva están protegidos por defecto. Para conservar un monstruo concreto, márcalo como favorito y mantén la protección activa.",
            "Prioridades","Ordena los criterios. En caso de empate se usa el siguiente. Las reglas se guardan automáticamente. Pulsa F6 para volver a buscar."},
        goals={"Reservas de talentos",
            "Fijar un mínimo","En la vista previa, pulsa Home. Usa − o + junto al talento o selecciona el número para editarlo. Introduce 0 para quitar el mínimo. Las parejas normales protegen las copias disponibles. Una carencia puede influir en el orden sin garantizar nuevas copias.",
            "Leer la lista","El recuento solo incluye este nivel y abarca los monstruos protegidos. La rama indica un mínimo compartido por todos los niveles de una misma línea. Los talentos de fusión tienen su propio mínimo. Selecciona un talento para ver sus costes en SP y sus efectos.",
            "%s","Elige un monstruo y de 1 a 3 talentos por ranura. La vista previa del perfil muestra las parejas y los ingredientes que faltan."},
        reserves={"Reservas y bloqueos",
            "Alcance de las reservas","Al pausar las reservas se conservan los ajustes. Comprueba estas excepciones antes de confirmar.",
            "F2 · %s","En la vista previa de parejas, pulsa F2 para ver los motivos de protección. Ajusta la protección de favoritos y del equipo en los filtros de progenitores. Los progenitores bloqueados en versiones anteriores siguen protegidos hasta que los liberes.",
            "%s","Comprueba el talento y los identificadores. Al confirmar, se liberan todos los progenitores bloqueados para ese talento. Las demás protecciones siguen vigentes."},
        monsters={"Objetivos del bestiario",
            "Aviso y ajustes","Confirma una vez para ver especies desconocidas. Si cancelas, puedes seguir descubriéndolas en las síntesis normales. En %s, «%s» se activa de forma predeterminada salvo si usas «%s». Desactívalo para pausar los objetivos guardados. Al desactivar «%s» también se pausan los perfiles. Activa «%s» para flexibilizar los límites.",
            "Objetivos y bloqueo","Elige varios rangos o restablece el filtro con «%s». Elige hasta 4 especies sin registrar de los rangos G a X que puedas sintetizar. Cada registro libera una plaza. F6 prioriza los árboles X y los bloquea automáticamente. Puedes bloquear los demás a mano. «%s» indica para qué se reserva cada monstruo.",
            "Guía de reclutamiento","Las 7 especies de regalo y las 2 exclusivas de reclutamiento solo muestran cómo conseguirlas. Activa la guía en F4 para ver qué monstruos debes reclutar o entrenar para el bestiario y los perfiles. Cada lote incluye hasta 100 reclutas."},
        builds={"Perfiles de monstruos",
            "Elige un perfil","En Monstruos → Perfiles de monstruos, elige una especie y de 1 a 3 talentos o duplica un perfil. Elige un equipo en «%s». «%s» sustituye los 4 perfiles. Edita el atributo principal y el tamaño de cada uno en «%s». «%s» muestra topes y rasgos de la especie. El perfil compara seis valores, estimados en Lv.1 y reales en Lv.100.",
            "F6 · Buscar parejas","F6 prioriza el bestiario, luego los perfiles y la limpieza. «Ver perfiles» marca solo las parejas de los perfiles. Revisa con F9. Si desbloqueas la misma especie, repite la búsqueda tras la síntesis. Las síntesis pendientes del perfil y del árbol incluyen el lote actual. ≈ indica una estimación y ≥ un mínimo.",
            "Linaje y protección","«%s» conserva los talentos. Desactívalo para pausar las síntesis de linaje y refuerzo. Cada perfil protege un monstruo distinto y lo añade a favoritos si coinciden la especie y los talentos, el linaje del atributo principal alcanza el máximo de la especie (p. ej. 7/7 o 10/10) y el refuerzo llega al tope del rango (+100 para X). Tras cada síntesis del perfil, incluso en pasos intermedios, se usan libros de personalidad y semillas de tamaño según tus ajustes. Al niv. 100, vuelve a comprobar y cubre lo que falte con semillas o frutos sin más síntesis."},
        review={"Revisión y copia",
            "Balance neto","Las columnas + y − siguen visibles incluso con 0. Si ganas 4 copias de un talento y pierdes 5, el saldo es −1. Los avisos de uso de reservas siguen visibles con cualquier filtro de SP.",
            "Revisar un talento","Selecciona un talento para ver todas las parejas que afectan al balance. Excluye las que no quieras y revisa los nuevos totales.",
            "Guarda primero en el juego","La copia automática está activada por defecto. Antes de cada lote, una copia verificada de la última partida guardada en disco sustituye a latest.zip. Si falla, no se gastan SP ni se consumen progenitores. Desactívala en F4 para conservar la copia anterior sin crear otra."},
        gamepad={"Mando",
            "L3 · Abrir y navegar","Con ambos espacios de progenitores vacíos, centra los sticks y mantén pulsado solo L3 durante 1 segundo para buscar. Suelta L3 y vuelve a pulsarlo brevemente para cancelar. LB/RB cambian de pestaña y LT/RT de sección. Muévete con la cruceta o el stick izquierdo. Usa el derecho para desplazarte por los detalles.",
            "Elegir y revisar","A ejecuta una acción, X marca o desmarca una pareja e Y muestra u oculta la ayuda. View abre la guía y Menu permite revisar las parejas elegidas. Para las acciones delicadas, selecciona el botón de confirmación y pulsa A por separado. Mantenerlo pulsado no repite la acción. B vuelve atrás o detiene las parejas pendientes.",
            "Números y búsqueda","Pulsa A sobre un número, ajusta de uno en uno con izquierda o derecha y termina con A o B. Usa -10 o +10 para cambios mayores. Pulsa A en el campo de búsqueda para escribir. En Steam Deck, Steam+X abre el teclado."},
        recovery={"Último lote",
            "F8 · Detener","Se detienen las parejas pendientes y se comprueba la que ya se envió. Se mantienen los puntos gastados y las síntesis completadas.",
            "F5 · Revisar el progreso","Revisa en el cercado las parejas omitidas o dudosas. Vuelve a calcular las parejas originales que sigan siendo aptas. Revisa y confirma la nueva propuesta.",
            "Descartar la lista anterior","Al confirmar se elimina solo la lista para reanudar. Las síntesis completadas se conservan y no se restaura ninguna partida."},
    },
}

function M.button()
    return (copy[locale.current()] or copy.en).button
end

function M.model(screen)
    local c=copy[locale.current()] or copy.en
    local active=source[screen] or (type(screen)=="string" and screen:match("^quota%-") and "goals") or topics[1]
    local rows={}
    for i,id in ipairs(topics) do
        local entry=c[id]
        local sections={}
        for j=2,6,2 do
            sections[#sections+1]={label=locale.keys(entry[j]),text=locale.keys(entry[j+1]),role="value"}
        end
        if id=="start" then
            sections[1].text=locale.t("配种后的命名 → 略过","Naming after synthesis → Skip").."  /  "..
                locale.t("配种后送至寄放所 → 自动","Send to the paddock after synthesis → Auto").."    "..
                sections[1].text.."  "..locale.t("按 F4，进入 Synthesis Assist 即可更改 F6 和 F5。关闭 Mod Hub 后可查看预览。","Change F6 and F5 in F4 → Synthesis Assist. Close Mod Hub to see the preview.")
            sections[2].text=sections[2].text.."  "..locale.t("可用亲本","Eligible parents").." → "..locale.t("详情","Details").." · "..
                locale.t("查看达到所设最低等级的怪物数量和亲本被排除的原因。技能点差只在配对时检查。","Check how many monsters meet your minimum level and why parents were excluded. The SP gap applies to pairs.")
            sections[3].text=sections[3].text.."  "..locale.t("合成完成后回到助手，可修改规则或重新搜索。","After synthesis, you can change the rules or search again in the workshop.")
        elseif id=="goals" then
            sections[1].label=locale.t("持有","Owned").."   −  "..locale.t("预留","Minimum").."  +    ·    "..sections[1].label
            sections[3].label=sections[3].label:format(locale.t("怪物","Monsters").." → "..locale.t("毕业制作","Monster builds"))
        elseif id=="reserves" then
            local words=require("reserve_controls").words()
            sections[1].label=locale.t("技能预留","Talent reserves").." → "..locale.t("预留","Minimum").." · "..sections[1].label
            sections[1].text=sections[1].text.."  "..priorityView.xReserveHelp()
            sections[2].label=sections[2].label:format(locale.t("已锁亲本","Locked parents"))
            sections[3].label=sections[3].label:format(locale.t("解除材料预留","Release materials"))
            sections[3].text=words[1].." → "..locale.t("已锁亲本","Locked parents").."  "..sections[3].text
            sections[1].text=sections[1].text.."  "..locale.t("共斗稀有及衍生技能默认预留 %d 份。普通配对和图鉴路线会保住现有预留。暂停预留也会暂停这项保护。","Rare co-op talents and their evolutions default to %d copies. Regular pairs and Monsterpedia routes protect these reserves unless you pause them."):format(require("endgame_skills").coopMinimum)
            sections[1].text=sections[1].text.."  "..require("reserve_view").buildReserveHelp()
        elseif id=="builds" then
            sections[1].text=sections[1].text:format(locale.t("推荐队伍","Recommended teams"),locale.t("套用队伍","Apply team"),
                locale.t("编辑方案","Edit build").." → "..require("build_peak_text")()[4].." · "..require("build_peak_text")()[6],
                require("monster_effects").copy(locale.current()).title)
            sections[2].text=sections[2].text.."  "..require("reserve_view").buildReserveHelp()
            sections[3].text=sections[3].text:format(locale.t("怪物设置","Monster settings").." → "..
                require("training_text").words().blood)
            sections[2].text=sections[2].text.."  "..require("build_strategy").words()[7]
            local seed=require("build_seed_mode").words()
            sections[#sections+1]={label=seed[9],text=seed[10].."  "..seed[1].." · "..seed[5],role="value"}
            local l=require("training_text").words()
            sections[#sections+1]={label=l.open,text=table.concat({l.note,l.pointHelp,l.autoItems,l.sizeHelp,l.natureHelp,l.buy},"  "),role="value"}
            sections[#sections+1]=require("team_equipment").legend()
        elseif id=="monsters" then
            local settings=locale.t("怪物","Monsters").." → "..locale.t("怪物设置","Monster settings")
            sections[1].text=sections[1].text:format(settings,locale.t("定向开图鉴","Targeted entries"),
                locale.t("只考虑两条技能树","Exactly two talent trees"),locale.t("显示怪物内容","Show monster details"),
                locale.t("图鉴路线忽略强化与技能点差","Ignore enhancement and SP gap for Monsterpedia routes")).."  "..priorityView.xReserveHelp()
            sections[2].text=sections[2].text:format(locale.t("全部评级","All ranks"),
                require("reserve_controls").words()[1].." → "..locale.t("毕业和图鉴预留","Build & dex reserves")).."  "..
                locale.t("配对预览","Pairs").." → "..locale.t("怪物路线","Monster routes")..
                "  ·  "..require("hover_actions").action("facet_monsterRoute","preview")
            sections[3].text=sections[3].text.."  "..require("pad_copy").fieldHelp()
        elseif id=="gamepad" then
            sections[#sections+1]={label=locale.t("抓怪指引","Scouting guide"),text=require("pad_copy").fieldHelp(),role="value"}
        elseif id=="review" then
            sections[2].text=sections[2].text.."  "..locale.t("按技能树点满所需的 SP 筛选，可选 100、150 或 200 起。","Filter by the SP needed to master a tree. Choose a minimum of 100, 150 or 200 SP.")
        elseif id=="rules" then
            local words=require("reserve_controls").words()
            sections[3].text=words[2].." · "..words[7].."  "..words[8].."  "..words[6].." · "..sections[3].text
            local plus=priorityView.options().enhancement
            sections[1].text=sections[1].text.."  "..priorityView.plusCheckboxHelp()
            sections[3].text=sections[3].text.."  "..plus.label.." · "..plus.help
        end
        rows[i]={id=id,label=entry[1],heading=entry[1],sections=sections}
    end
    return {screen="guide",title=c.button,rows=rows,selectedId=active,pageSize=#topics}
end

return M
