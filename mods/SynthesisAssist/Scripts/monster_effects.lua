-- Short descriptions of the effects of innate traits. Trait numbers use
-- the same IDs as monster_traits_data. Keep talent unlocks separate.
-- Language order: Simplified, Traditional, English, French, Italian,
-- German, Spanish, Japanese, Korean. Build a dictionary on first view.
local M={}
local language={["zh-Hans"]=1,["zh-Hant"]=2,en=3,fr=4,it=5,de=6,es=7,ja=8,ko=9}
local cache={}
local function dictionary(code)
    if not language[code] then code="en" end
    if cache[code] then return cache[code] end
    local function tr(...) return (select(language[code],...)) end
    local s=require("talent_unlocks").labels[code]
    local t={
        title=tr("能力与特性","能力與特性","Stats & traits","Stats et traits","Statistiche e tratti","Werte und Merkmale","Atributos y rasgos","能力・特性","능력치와 특성"),
        total=tr("合计","合計","Total","Total","Totale","Gesamt","Total","合計","합계"),
        unavailable=tr("暂无该种怪物的资料。","暫無該種怪物的資料。","No data for this species.","Données indisponibles.","Dati non disponibili.","Keine Artendaten verfügbar.","Datos no disponibles.","この種のデータはありません。","해당 종의 정보가 없습니다."),
        caption=tr(
            "条形按每项最高值比较，右侧为排名 / 种类数。仅比较种族基础值，未计体型、行动次数、金属身躯、血统、性格和技能等修正。",
            "長條按每項最高值比較，右側為排名 / 種類數。僅比較種族基礎值，未計體型、行動次數、金屬身軀、血統、性格和技能等修正。",
            "Bars compare each stat to its highest base cap. Rank / species count. Excludes size, actions, Metal Body, lineage, personality and talents.",
            "Barres par rapport au maximum de chaque stat. Rang / espèces. Hors taille, actions, corps métallique, lignée, caractère et talents.",
            "Barre rispetto al massimo di ogni statistica. Posizione / specie. Esclusi taglia, azioni, corpo metallico, stirpe, indole e talenti.",
            "Balken im Vergleich zum höchsten Basiswert. Platz / Arten. Ohne Größe, Aktionen, Metallkörper, Abstammung, Charakter und Talente.",
            "Barras en relación al máximo de cada atributo. Puesto / especies. Sin tamaño, acciones, cuerpo metálico, linaje, carácter ni talentos.",
            "棒は各能力の最高値との比較。順位 / 種類数。サイズ・行動回数・メタルボディ・血統・性格・スキルなどの補正前の種族値。",
            "막대는 능력별 최댓값과 비교한 수치입니다. 순위 / 종 수. 크기, 행동 횟수, 메탈 바디, 혈통, 성격, 스킬 보정 전 기본값입니다.")
    }
    local e={}
    local function group(ids,text)
        for _,id in ipairs(ids) do e[id]=text end
    end
    local damage=tr("伤害","傷害","Damage","Dégâts","Danni","Schaden","Daño","ダメージ","피해")
    local incoming=tr("受到伤害","受到傷害","Damage taken","Dégâts subis","Danni subiti","Erlittener Schaden","Daño recibido","被ダメージ","받는 피해")
    local crit=tr("会心率","會心率","Crit rate","Taux critique","Critici","Krit. Chance","Prob. crítica","会心率","회심률")
    local spell=tr("魔力失控率","魔力失控率","Spell crit rate","Crit. magique","Critici magici","Zauberkrit. Chance","Crítico mágico","呪文暴走率","주문 폭주율")
    local evade=tr("闪避率","閃避率","Evasion","Esquive","Schivata","Ausweichen","Evasión","みかわし率","회피율")
    local chance=tr("偶尔","偶爾","Chance","Parfois","A volte","Manchmal","A veces","時々","가끔").." · "
    local start=tr("开战时","開戰時","Battle start","Début du combat","Inizio scontro","Kampfbeginn","Inicio del combate","戦闘開始時","전투 시작 시").." · "..chance
    local basic=tr("普通攻击","普通攻擊","Basic attack","Attaque normale","Attacco base","Standardangriff","Ataque normal","通常攻撃","일반 공격").." → "
    local direct=chance..tr("对直接攻击者","對直接攻擊者","On direct attacker","Sur l’attaquant direct","Su chi attacca direttamente","Gegen direkte Angreifer","Al atacante directo","直接攻撃してきた相手","직접 공격한 적").." → "
    local ko=tr("倒下时","倒下時","On defeat","Après K.-O.","Quando va KO","Bei K. o.","Al caer","死亡時","쓰러질 때").." · "
    local res=tr("敌方全抗性","敵方全抗性","All enemy resists","Toutes résist. adverses","Tutte le resistenze nemiche","Alle Gegnerresistenzen","Resistencias del rival","敵の全耐性","적 전체 내성")
    local team=tr("我方全体","我方全體","All allies","Tous les alliés","Tutti gli alleati","Alle Verbündeten","Todos los aliados","味方全体","아군 전체")
    local enemy=tr("敌方全体","敵方全體","All enemies","Tous les ennemis","Tutti i nemici","Alle Gegner","Todos los enemigos","敵全体","적 전체")
    local once=tr("每场一次","每場一次","Once per battle","Une fois par combat","Una volta a battaglia","Einmal pro Kampf","Una vez por combate","戦闘中1回","전투당 1회")
    local stats=tr("攻击、防御、敏捷、智力","攻擊、守備、速度、智力","ATK/DEF/AGI/WIS","ATQ/DÉF/AGI/SAG","ATT/DIF/AGI/SAG","ANG/ABW/FLI/WEI","ATQ/DEF/AGI/SAB","攻撃・守備・素早さ・賢さ","공격·수비·민첩함·총명함")
    local turns=tr("回合","回合","turns","tours","turni","Runden","turnos","ターン","턴")
    local stun=tr("休息 1 回合","休息 1 回合","Stun for one turn","Étourdit 1 tour","Stordisce per 1 turno","1 Runde aussetzen","Aturde 1 turno","1ターン休み","1턴 행동 불가")
    local paralysis=tr("麻痹","麻痺","Paralysis","Paralysie","Paralisi","Lähmung","Parálisis","マヒ","마비")
    local sleep=tr("沉睡","沉睡","Sleep","Sommeil","Sonno","Schlaf","Sueño","眠り","수면")
    local poison=tr("毒","毒","Poison","Poison","Veleno","Gift","Veneno","毒","독")
    local confusion=tr("混乱","混亂","Confusion","Confusion","Confusione","Verwirrung","Confusión","混乱","혼란")
    local instant=tr("即死","即死","Instant death","Mort subite","Morte istantanea","Soforttod","Muerte instantánea","即死","즉사")
    local drain=tr("吸收 MP","吸收 MP","Drain MP","Absorbe PM","Assorbe PM","MP entziehen","Absorbe PM","MP吸収","MP 흡수")
    local mist=tr("守护之雾","守護之霧","Mist shield","Brume protectrice","Nebbia protettiva","Schutznebel","Niebla protectora","まもりの霧","수호의 안개")
    local noStack=tr("不叠加","不疊加","No stacking","Non cumulable","Non cumulabile","Nicht stapelbar","No acumulable","重複なし","중첩 불가")
    local resistance=tr("对该类攻击，敌方对应抗性","對該類攻擊，敵方對應抗性","Enemy resistance to this type","Résistance adverse à ce type","Resistenza nemica a questo tipo","Gegnerresistenz gegen diesen Typ","Resistencia rival a este tipo","対象の該当耐性","적의 해당 내성")
    local cure=chance..tr("治愈队友","治癒隊友","Cure allies","Soigne les alliés","Cura gli alleati","Heilt Verbündete","Cura al grupo","味方を治す","아군 치유").." · "
    local negative=poison.." / "..paralysis.." / "..tr("休息","休息","Stun","Étourdissement","Stordimento","Betäubung","Aturdimiento","休み","행동 불가")
    local harmful=sleep.." / "..confusion.." / "..negative
    group({1,2,16,28,44,47,57,109,111},tr("该属性威力","該屬性威力","Element power","Puissance élémentaire","Potenza elementale","Elementstärke","Potencia elemental","該当属性の威力","해당 속성 위력").." ×1.15 · MP ×0.5 · "..noStack)
    e[104]=tr("回复量","回復量","Healing","Soins","Cure","Heilung","Curación","回復量","회복량").." ×1.25 · MP ×0.5 · "..noStack
    group({7,11,19,25,38,39,42,49,62,73,103,105,108,110,112,113,119,120,212},resistance.." −25")
    e[46]=res.." −10"
    group({23,117,118,207,214,215,216,218},tr("对该系敌人","對該系敵人","Against this family","Contre cette famille","Contro questa famiglia","Gegen diese Familie","Contra esta familia","該当系統に","해당 계통").." · "..damage.." ×3 · "..res.." −10")
    e[4],e[89]="L · "..damage.." ×1.2","S · "..damage.." ×1.2"
    for id,n in pairs({[5]="2",[9]="1–3",[59]="1–2",[61]="2–3"}) do
        e[id]=n.." "..tr("次行动，能力上限降低","次行動，能力上限降低","actions, lower stat caps","actions, plafonds réduits","azioni, limiti ridotti","Aktionen, niedrigere Höchstwerte","acciones, límites reducidos","回行動、能力上限低下","회 행동, 능력 상한 감소")
    end
    for id,n in pairs({[36]=4,[82]=2,[83]=3,[84]=6}) do
        e[id]=n.." "..tr("连击，每击伤害降低","連擊，每擊傷害降低","direct hits at reduced damage","coups directs, dégâts réduits par coup","colpi diretti meno potenti","direkte Treffer mit weniger Schaden","golpes directos de menor daño","連続攻撃、1発の威力低下","연속 공격, 타격당 피해 감소")
    end
    e[6],e[79]=evade.." ↑↑",evade.." ↑↑↑"
    e[8],e[101]=crit.." ↑↑",crit.." ↑↑↑"
    e[122],e[123]=spell.." ↑↑",spell.." ↑↑↑"
    e[10]=tr("会心一击","會心一擊","Critical hit","Coup critique","Colpo critico","Kritischer Treffer","Golpe crítico","会心の一撃","회심의 일격").." → "..s.atk.." ↑↑"
    e[96]=tr("魔力失控","魔力失控","Spell crit","Sort critique","Critico magico","Kritischer Zauber","Hechizo crítico","呪文暴走","주문 폭주").." → "..s.wis.." ↑↑"
    for id,key in pairs({[3]="agi",[52]="atk",[63]="wis",[64]="def"}) do e[id]=start..s[key].." ↑↑" end
    for id,key in pairs({[21]="atk",[30]="agi",[31]="def",[71]="wis"}) do e[id]=chance..s[key].." ↑↑" end
    e[35]=start..tr("反射咒文","反射咒文","Reflect spells","Renvoie les sorts","Riflette magie","Zauber reflektieren","Refleja hechizos","呪文反射","주문 반사")
    e[217]=start..tr("奇迹屏障","奇蹟屏障","Miracle barrier","Barrière miracle","Barriera miracolosa","Wunderbarriere","Barrera milagrosa","奇跡のバリア","기적의 장벽").." + "..mist
    e[18]=chance..mist
    e[69]=chance..tr("蓄力","蓄力","Charge up","Accumule de la force","Accumula forza","Kraft sammeln","Acumula fuerza","力をためる","힘 모으기")
    e[106]=chance..stats.." · "..tr("随机一项","隨機一項","One at random","Une au hasard","Una a caso","Ein zufälliger Wert","Uno al azar","どれか1つ","무작위 하나").." ↑↑"
    e[211]=chance..s.agi.." ↑ · "..evade.." ↑"
    for id,status in pairs({[12]=stun,[48]=paralysis,[58]=drain,[68]=confusion,[74]=poison,[75]=sleep,[88]=instant}) do e[id]=basic..chance..status end
    for id,status in pairs({[14]=stun,[50]=drain,[67]=confusion,[72]=poison,[90]=sleep,[93]=paralysis,[213]="HP → 1"}) do e[id]=direct..status end
    group({13,95},chance..stun)
    e[55]=paralysis.." · "..direct..paralysis
    e[92]=basic..chance..tr("偷取一种能力或抗性","偷取一項能力或抗性","Steal a stat or resistance","Vole une stat ou résistance","Ruba un attributo o una resistenza","Wert oder Resistenz stehlen","Roba un atributo o resistencia","能力か耐性を1つ奪う","능력치나 내성 하나 흡수")
    e[97]=basic.."HP +"..damage.." ×0.5"
    e[45]=tr("反弹直接伤害","反彈直接傷害","Reflect direct damage","Renvoie les dégâts directs","Riflette danni diretti","Direktschaden reflektieren","Refleja daño directo","直接ダメージを反射","직접 피해 반사").." ×0.25"
    e[87]=chance..tr("直接攻击无效","直接攻擊無效","Block direct attack","Bloque une attaque directe","Blocca un attacco diretto","Direktangriff blocken","Bloquea un ataque directo","直接攻撃を無効化","직접 공격 무효")
    e[86]=chance..tr("抵挡负面效果","抵擋負面效果","Block harmful effects","Bloque les malus","Blocca effetti negativi","Negative Effekte abwehren","Bloquea efectos negativos","悪い効果を防ぐ","해로운 효과 차단")
    e[29]=tr("把异常状态传给对方","把異常狀態傳給對方","Inflict the same ailment on the attacker","Transmet l’altération à l’attaquant","Trasmette lo stesso stato all’attaccante","Status auf Angreifer übertragen","Contagia el estado al atacante","受けた状態異常を相手にも与える","같은 상태 이상을 적에게도 부여")
    local excess=ko..tr("按溢出伤害反击","按溢出傷害反擊","Counter based on overkill","Riposte selon dégâts excédentaires","Contrattacco secondo danni in eccesso","Konter nach überschüssigem Schaden","Contraataca según el daño sobrante","超過ダメージに応じて反撃","초과 피해량에 따라 반격").." → "
    e[15],e[85]=excess..enemy,excess..tr("攻击者","攻擊者","Attacker","Attaquant","Attaccante","Angreifer","Atacante","攻撃者","공격자")
    local survive=tr("以 1 HP 存活","以 1 HP 存活","Survive with 1 HP","Survit à 1 PV","Sopravvive con 1 PV","Mit 1 LP überleben","Sobrevive con 1 PV","HP1で耐える","HP 1로 생존")
    e[17],e[26]=chance..survive,once.." · "..survive
    e[20]=confusion.." → "..tr("必攻敌人，命中必会心","必攻敵人，命中必會心","Target enemies, all hits critical","Vise les ennemis, coups critiques","Bersaglia nemici, colpi critici","Gegner als Ziel, Treffer immer kritisch","Ataca a enemigos, golpes críticos","敵を攻撃、命中時は必ず会心","적만 공격, 명중 시 확정 회심")
    e[22],e[78]="HP ≤50% · "..damage.." ×1.25","HP ≤50% · "..incoming.." ×0.75"
    e[24]=tr("攻击力型单体招式","攻擊力型單體招式","Single-target ATK moves","Attaques physiques à cible unique","Mosse ATT a bersaglio singolo","ANG-Einzelangriffe","Ataques de ATQ a un rival","攻撃力依存の単体技","공격력 기반 단일기").." → "..enemy
    e[27]=tr("无饰品","無飾品","No accessory","Sans accessoire","Senza accessori","Ohne Accessoire","Sin accesorios","装飾品なし","액세서리 없음").." · "..crit.." ↑ · "..spell.." ↑"
    e[32]=sleep.." → "..basic..enemy
    e[33]=stats.." · "..turns.." 3–5 ×1.2 · 6+ ×1.5"
    e[34]=ko..chance..tr("复活","復活","Revive","Résurrection","Risorge","Wiederbelebung","Revive","復活","부활")
    e[37],e[91],e[102]=cure..sleep.." / "..confusion,cure..negative,cure..harmful
    local crisis=" · HP ≤50% ↑ · HP ≤25% ↑↑"
    e[40],e[94]=crit..crisis,spell..crisis
    e[41]=tr("随等级增伤，对金属身躯也有效","隨等級增傷，對金屬身軀也有效","Level raises damage, even against Metal Body","Dégâts selon niveau, même contre corps métallique","Danni col livello anche contro corpo metallico","Schaden steigt mit Level, auch gegen Metallkörper","Más daño con el nivel, incluso contra cuerpo metálico","レベルで威力上昇、メタルボディにも有効","레벨에 따라 피해 증가, 메탈 바디에도 유효")
    e[98]=tr("无视金属身躯减伤","無視金屬身軀減傷","Bypass Metal Body damage reduction","Ignore la réduction du corps métallique","Ignora la riduzione del corpo metallico","Metallkörper-Schadensreduktion umgehen","Ignora la reducción del cuerpo metálico","メタルボディの軽減を無視","메탈 바디 피해 감소 무시")
    e[210]=incoming.." ×1/3 · MP ×2 · "..tr("全属性抗性","全屬性抗性","Element resists","Résist. élémentaires","Resist. elementali","Elementresistenzen","Resist. elementales","全属性耐性","모든 속성 내성").." +50 · "..confusion.." / "..paralysis.." / "..poison.." / "..instant.." +25"
    e[43]=stats.." ↓ +5 "..turns.." · "..tr("另加一种封印或迷惑","另加一種封印或迷惑","Add a seal or dazzle","Ajoute un sceau ou aveugle","Aggiunge sigillo o abbaglio","Zusätzlich Siegel oder Blendung","Añade sello o ceguera","封じか幻惑を1つ付与","봉인 또는 환혹 추가")
    e[66]=stats.." ↑ +5 "..turns.." · "..tr("另加一种增益","另加一種增益","Add one buff","Ajoute un bonus","Aggiunge un beneficio","Weiterer positiver Effekt","Añade un beneficio","強化効果を1つ追加","강화 효과 하나 추가")
    e[51]=once.." · HP ≤50% · "..chance..s.agi.." ↑↑ · "..evade.." ↑"
    e[54]=ko..team.." · "..stats.." ↑↑"
    e[56],e[121]=chance..team.." · MP +5 (Lv. ↑)",chance..team.." · MP +1 (Lv. ↑)"
    e[114],e[115]=chance..team.." · HP +30 ("..s.wis.." ↑)",chance..team.." · HP +80 ("..s.wis.." ↑)"
    e[65]=harmful.." → "..damage.." ×2"
    e[70]=ko..tr("随机一名队友获得自动复活","隨機一名隊友獲得自動復活","Auto-revive on one random ally","Résurrection automatique sur un allié aléatoire","Autorisveglio su un alleato casuale","Auto-Wiederbelebung für einen zufälligen Verbündeten","Autorresurrección para un aliado al azar","味方1体にランダムでリザオラル","무작위 아군 하나에게 자동 부활 부여")
    e[76]=chance..tr("以光之波动净化我方","以光之波動淨化我方","Radiant wave cleanses allies","Onde de lumière purifiant les alliés","Onda di luce purifica gli alleati","Lichtwelle reinigt Verbündete","Onda de luz purifica al grupo","光の波動で味方を浄化","빛의 파동으로 아군 정화")
    e[77]=once.." · "..tr("复活一名队友","復活一名隊友","Revive one ally","Réanime un allié","Rianima un alleato","Einen Verbündeten wiederbeleben","Revive a un aliado","味方1体を蘇生","아군 하나 부활")
    e[80]=chance..tr("咒文连发两次，MP 消耗增加","咒文連發兩次，MP 消耗增加","Cast twice, extra MP cost","Double sort, coût en PM accru","Doppio incantesimo, più PM","Zweifachzauber, mehr MP","Doble hechizo, mayor coste de PM","呪文2連発、消費MP増加","주문 2연속, MP 소모 증가")
    e[81]=chance..enemy.." · "..stats.." ↓"
    e[53]=evade.." → "..tr("敌方无效","敵方無效","Ignored on enemies","Ignorée chez l’ennemi","Ignorata sui nemici","Beim Gegner ignoriert","Ignorada en el rival","敵のみかわし無効","적 회피 무효")
    e[99]=damage.." · "..turns.." 1–3 ×1.2 · 4+ ×0.9"
    e[100]=tr("免疫会心与魔力失控伤害","免疫會心與魔力失控傷害","Immune to physical and magic crits","Immunité aux critiques physiques et magiques","Immune a critici fisici e magici","Kritischer Schaden von Treffern und Zaubern entfällt","Inmune a críticos físicos y mágicos","会心・呪文暴走ダメージ無効","회심·주문 폭주 피해 무효")
    e[107]=once.." · "..ko..tr("击倒者","擊倒者","Defeating enemy","Ennemi responsable","Nemico che dà il colpo di grazia","Bezwinger","Enemigo que lo derrota","倒した敵","쓰러뜨린 적").." → "..stun.." · "..stats.." ↓↓"
    e[116]="HP ↓ → "..damage.." ↑"
    e[208]=chance..tr("消除敌方全体多数增益","消除敵方全體多數增益","Dispel most enemy buffs","Dissipe la plupart des bonus ennemis","Annulla quasi tutti i bonus nemici","Entfernt die meisten gegnerischen Vorteile","Elimina casi todos los beneficios rivales","敵全体の強化をほぼ解除","적 전체 강화 효과 대부분 제거")
    e[209]=chance..tr("一名队友获得增益","一名隊友獲得增益","Buff one ally","Renforce un allié","Potenzia un alleato","Verstärkt einen Verbündeten","Potencia a un aliado","味方1体を強化","아군 하나 강화")
    e[219]=ko..tr("一名队友回满 HP 并解除异常","一名隊友回滿 HP 並解除異常","Fully heal one ally and clear ailments","Rend tous les PV et soigne les altérations d’un allié","Cura PV e stati di un alleato","Heilt LP und Status eines Verbündeten vollständig","Restaura todos los PV y cura estados de un aliado","味方1体のHP全回復と状態異常解除","아군 하나 HP 전부 회복 및 상태 이상 해제")
    e[220]=tr("击败敌人后再行动，每回合一次","擊敗敵人後再行動，每回合一次","One extra action on a kill, once per turn","Une action après un K.-O. par tour","Un’azione dopo un KO, una volta per turno","Nach K. o. eine weitere Aktion pro Runde","Una acción extra al derrotar, una por turno","敵撃破で追加行動、1ターン1回","적 처치 시 추가 행동, 턴당 1회")
    e[221]=tr("攻击无视防御与替身","攻擊無視防禦與替身","Ignore guard and cover","Ignore garde et protection","Ignora difesa e copertura","Ignoriert Abwehr und Deckung","Ignora defensa y cobertura","防御・みがわりを無視","방어와 대신 맞기 무시")
    e[238]=ko..tr("两回合后回合末以 1 HP 复活","兩回合後回合末以 1 HP 復活","Revive with 1 HP at the end of the second turn after defeat","Revient à 1 PV à la fin du deuxième tour suivant","Risorge con 1 PV alla fine del secondo turno successivo","Nach zwei Runden am Rundenende mit 1 LP auferstehen","Revive con 1 PV al final del segundo turno posterior","2ターン後の終わりにHP1で復活","2턴 후 턴 종료 시 HP 1로 부활")
    e[239]=poison.." · "..damage.." → "..chance..instant
    cache[code]={copy=t,effects=e}
    return cache[code]
end
function M.copy(code) return dictionary(code).copy end
function M.get(id,code) return dictionary(code).effects[id] or M.copy(code).unavailable end
return M
