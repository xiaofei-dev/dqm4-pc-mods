"""Build read-only talent detail data. Source URLs are credited in THIRD_PARTY.md.

The runtime joins by normalized game talent name. Public IDs only join the
offline tables. Effects use concise, independently formatted summaries, never
the source's prose. No lookup is required while playing.
"""
from concurrent.futures import ThreadPoolExecutor
import json
import re
import unicodedata
from urllib.request import urlopen

from build_local_names import FLIGHT, OUTPUT, URL, WIDTH, checked_names, fetch

CODES = ("zh-Hans", "zh-Hant", "en", "fr", "it", "de", "es", "ja", "ko")
# Small vocabulary shared across abilities. Each line follows CODES order.
WORDS = """
turns|回合|回合|turns|tours|turni|Runden|turnos|ターン|턴
next|下回合|下回合|Next turn|Tour suivant|Turno dopo|Nächste Runde|Siguiente turno|次ターン|다음 턴
chance|概率|機率|Chance|Chance|Probabilità|Chance|Posible|確率で|확률
scales|取决于|取決於|Scales with|Selon|In base a|Abhängig von|Según|依存|비례
success|成功率|成功率|Success|Réussite|Successo|Erfolg|Éxito|成功率|성공률
heal|回复|回復|Restore|Soigne|Recupera|Heilt|Recupera|回復|회복
level|等级|等級|Level|Niveau|Livello|Stufe|Nivel|レベル|레벨
cost|消耗|消耗|Cost|Coût|Costo|Kosten|Coste|消費|소모
damage|伤害|傷害|Damage|Dégâts|Danni|Schaden|Daño|ダメージ|피해
small|小|小|low|faibles|lievi|gering|leve|小|소
medium|中|中|medium|moyens|medi|mittel|medio|中|중
large|大|大|high|élevés|alti|hoch|alto|大|대
huge|特大|特大|huge|énormes|enormi|enorm|enorme|特大|특대
extreme|极大|極大|extreme|extrêmes|estremi|extrem|extremo|極大|극대
res|抗性|抗性|Resistance|Résistance|Resistenza|Resistenz|Resistencia|耐性|내성
foe|敌方|敵方|Foe|Ennemi|Nemico|Gegner|Rival|敵|적
allySide|我方|我方|Ally|Allié|Alleato|Verbündeter|Aliado|味方|아군
direct|直接攻击|直接攻擊|Direct hits|Coups directs|Colpi diretti|Direkttreffer|Golpes directos|直接攻撃|직접 공격
regen|行动后少量回复|行動後少量回復|After action, small recovery|Léger soin après action|Lieve recupero dopo azione|Etwas Erholung nach Aktion|Recuperación leve tras actuar|行動後に少し回復|행동 후 소량 회복
sum|累计|累計|Total|Total|Totale|Gesamt|Total|合計|누적
blind|命中|命中|Accuracy|Précision|Precisione|Trefferquote|Precisión|命中|명중
evade|闪避|閃避|Evasion|Esquive|Schivata|Ausweichen|Evasión|回避|회피
crit|会心|會心|Crit|Critique|Critico|Kritisch|Crítico|会心|회심
metal|金属系至少 1 伤害|金屬系至少 1 傷害|Metal ≥ 1 damage|Métal ≥ 1 dégât|Metalli ≥ 1 danno|Metall ≥ 1 Schaden|Metal ≥ 1 daño|メタルに1以上|메탈에 최소 1
slime|史莱姆系|史萊姆系|Slimes|Gluants|Slime|Schleime|Limos|スライム系|슬라임계
material|物质系|物質系|Material|Matières|Materiali|Materie|Materiales|物質系|물질계
demon|恶魔系|惡魔系|Demons|Démons|Demoni|Dämonen|Demonios|悪魔系|악마계
beast|魔兽系|魔獸系|Beasts|Bêtes|Bestie|Bestien|Bestias|魔獣系|마수계
nature|自然系|自然系|Nature|Nature|Natura|Natur|Naturaleza|自然系|자연계
undead|僵尸系|殭屍系|Undead|Mort-vivant|Non morti|Untote|No muertos|ゾンビ系|좀비계
dragon|龙系|龍系|Dragons|Dragons|Draghi|Drachen|Dragones|ドラゴン系|드래곤계
bonus|增伤|增傷|Bonus|Bonus|Bonus|Bonus|Bonus|特効|추가 피해
seal|封印|封印|Seal|Scelle|Blocca|Sperrt|Sella|封じ|봉인
ward|免疫异常|免疫異常|Status immunity|Immunité aux états|Immunità agli stati|Statusimmunität|Inmunidad a estados|状態異常防止|상태 이상 방지
cure|解除|解除|Cure|Soigne|Cura|Heilt|Cura|解除|해제
status|异常状态|異常狀態|Ailments|Altérations|Alterazioni|Zustände|Estados|状態異常|상태 이상
reflect|反弹|反彈|Reflect|Renvoi|Riflette|Reflektiert|Refleja|反射|반사
late|最后行动|最後行動|Acts last|Agit en dernier|Agisce per ultimo|Zuletzt|Actúa al final|最後に行動|마지막 행동
first|先制|先制|First strike|Priorité|Priorità|Erstschlag|Prioridad|先制|선제
fall|靠右减伤|靠右減傷|Weaker to right|Réduit à droite|Meno a destra|Nach rechts schwächer|Menos a la derecha|右ほど減衰|오른쪽일수록 약화
ignore|无视|無視|Ignore|Ignore|Ignora|Ignoriert|Ignora|無視|무시
traits|对方特性|對方特性|Enemy traits|Traits ennemis|Tratti nemici|Gegnereigenschaften|Rasgos rivales|敵の特性|적 특성
guard|防御、替身、闪避|防禦、替身、閃避|Guard, cover, dodge|Garde, protection, esquive|Difesa, copertura, schivata|Schutz, Deckung, Ausweichen|Defensa, cobertura, evasión|防御・身代わり・回避|방어, 대신 맞기, 회피
cover|代全队承伤，受伤增加|代全隊承傷，受傷增加|Cover party, take more damage|Protège le groupe, dégâts subis ↑|Difende il gruppo, danni subiti ↑|Gruppe schützen, erlittener Schaden ↑|Cubre al grupo, daño recibido ↑|全員をかばい被ダメージ増|모두 감싸기, 받는 피해 ↑
nextHit|下次攻击|下次攻擊|Next hit|Prochain coup|Prossimo colpo|Nächster Treffer|Próximo golpe|次の攻撃|다음 공격
breathUp|下次吐息增伤|下次吐息增傷|Next breath ↑|Souffle suivant ↑|Prossimo soffio ↑|Nächster Atem ↑|Siguiente aliento ↑|次のブレス強化|다음 브레스 강화
once|每战 1 次|每戰 1 次|Once per battle|1 fois par combat|1 volta a battaglia|1× pro Kampf|1 vez por combate|戦闘中1回|전투당 1회
block|抵挡一次，部分无效|抵擋一次，部分無效|Block 1 hit, exceptions apply|Bloque 1 coup sauf exceptions|Para 1 colpo salvo eccezioni|Blockt 1 Treffer mit Ausnahmen|Bloquea 1 golpe salvo excepciones|一部を除き1回無効|일부 제외 1회 무효
both|敌我均可能|敵我均可能|Friend or foe|Allié ou ennemi|Alleato o nemico|Freund oder Feind|Aliado o rival|敵味方不問|피아 무관
absorb|吸取|吸取|Drain|Absorbe|Assorbe|Entzieht|Absorbe|吸収|흡수
revive|复活|復活|Revive|Réanime|Rianima|Wiederbelebung|Revive|蘇生|부활
auto|死亡时复活|死亡時復活|Revive on death|Réanime à la mort|Rianima alla morte|Bei Tod wiederbeleben|Revive al morir|死亡時に蘇生|사망 시 부활
deny|禁止复活|禁止復活|Prevent revival|Bloque la réanimation|Blocca rianimazione|Wiederbelebung gesperrt|Impide revivir|蘇生不可|부활 불가
sacrifice|牺牲自身，本战无法复活|犧牲自身，本戰無法復活|Sacrifice, no revival this battle|Sacrifice, sans retour au combat|Sacrificio, niente ritorno in battaglia|Opfer, im Kampf nicht belebbar|Sacrificio, sin revivir en combate|自身は死亡し戦闘中蘇生不可|자신 사망, 전투 중 부활 불가
bench|含后备|含後備|Incl. reserves|Réserve incluse|Riserve incluse|Inkl. Reserve|Incluye reservas|控え含む|대기 포함
all|全部|全部|All|Tous|Tutti|Alle|Todo|全て|전부
dispel|消除多数增益|消除多數增益|Remove most buffs|Dissipe la plupart des bonus|Rimuove quasi tutti i bonus|Meiste Boni entfernen|Disipa casi todas las mejoras|強化をほぼ解除|대부분의 강화 해제
venom|猛毒|猛毒|Severe poison|Poison grave|Veleno grave|Starkes Gift|Veneno grave|猛毒|맹독
weak|取弱点属性|取弱點屬性|Lower resistance|Résistance la plus basse|Resistenza minore|Niedrigere Resistenz|Menor resistencia|低い耐性を選択|낮은 내성 적용
"""


def vocabulary(code):
    column = CODES.index(code)
    words = {}
    for line in WORDS.strip().splitlines():
        key, *translations = line.split("|")
        if len(translations) != len(CODES) or key in words:
            raise ValueError(key)
        words[key] = translations[column]
    return words


def page(locale, catalog):
    url = URL.format(locale).replace("/talents", "/" + catalog)
    with urlopen(url, timeout=20) as stream:
        html = stream.read().decode()
    payload = "".join(json.loads(part) for part in FLIGHT.findall(html))
    return json.JSONDecoder().raw_decode(payload[payload.index('{"rows":'):])[0]


def download(code):
    return fetch(code.lower()), page(code.lower(), "abilities")


RESIST = {
    124: "mp-drain", 146: "paralysis", 147: "stun", 148: "light", 149: "death",
    150: "earth", 161: "seal", 162: "dazzle", 163: "debuff", 195: "poison",
    196: "water", 197: "ice", 198: "confusion", 199: "fire", 200: "explosion",
    201: "sleep", 204: "dark", 205: "electric", 206: "wind",
}
STRENGTH = {"小": "small", "中": "medium", "大": "large", "特大": "huge", "极大": "extreme"}
HITS = {28: "3–4", 50: "3–7", 55: 2, 56: 4, 80: 2, 88: 4, 100: "4–12",
        115: "2–6", 168: 4, 177: 2, 179: 2, 188: 4, 220: 4}


def trait(number, w):
    if number in RESIST:
        return w[RESIST[number]] + " " + w["res"] + " +25"
    if number == 135:
        return "MP " + w["cost"] + " −50%"
    if number in (202, 203):
        return w["regen"] + (" HP" if number == 202 else " MP")
    kind = {234: "direct", 235: "spell", 236: "dance", 237: "breath"}[number]
    return w[kind] + " · " + w["foe"] + " " + w["res"] + " −10"


def effects(w):
    # Symbols remain identical in all languages. A doubled arrow indicates a
    # stronger buff/debuff, not a specific numerical multiplier.
    result = {}

    def assign(ids, text):
        for number in ids:
            if number in result:
                raise ValueError(number)
            result[number] = text

    for number, hp in {2: 28, 7: 76, 68: 300, 135: 285, 136: 76, 212: 237}.items():
        assign([number], f"{w['heal']} HP ≥{hp}")
    for number, family in {3: "slime", 11: "material", 24: "demon", 35: "beast", 40: "nature",
                           108: "undead", 110: "dragon", 195: "undead"}.items():
        assign([number], w[family] + " " + w["bonus"])
    for positive, negative, wide_up, wide_down, stat in [
            (5, 18, 127, 137, "agi"), (106, 161, 13, 160, "def"),
            (78, 130, 79, 144, "wis"), (117, 131, 118, 132, "atk")]:
        assign([positive], w[stat] + " ↑↑")
        assign([negative], w[stat] + " ↓↓")
        assign([wide_up], w[stat] + " ↑")
        assign([wide_down], w[stat] + " ↓")
    for number, status in {81: "confusion", 82: "paralysis", 83: "poison", 97: "sleep", 57: "status"}.items():
        assign([number], w["cure"] + " " + w[status])
    assign([6, 46, 91], w["blind"] + " ↓")
    assign([9, 85], w["def"] + " ↓")
    assign([10], w["metal"])
    assign([14, 70], w["seal"] + " " + w["spell"])
    assign([15], w["ignore"] + " " + w["def"])
    assign([16], w["death"] + " · " + w["sacrifice"])
    assign([27], w["heal"] + " HP (" + w["random"] + ")")
    assign([33], w["reflect"] + " " + w["breath"] + " ×1")
    assign([34], w["seal"] + " " + w["breath"])
    assign([39], w["fall"])
    assign([41], w["first"] + " · " + w["damage"] + " ↓")
    assign([47], w["nextHit"] + " · " + w["damage"] + " ↑ " + w["blind"] + " ↑")
    assign([48], w["damage"] + " ×1/10 · " + w["once"])
    assign([53], w["stun"] + " · " + w["def"] + " ↓")
    assign([60], w["stun"] + " · " + w["def"] + " →1")
    assign([61], "MP ↓")
    assign([62], w["block"])
    assign([63], w["ignore"] + " " + w["def"] + " · " + w["fall"])
    assign([64], w["evade"] + " ↑")
    assign([65], w["cover"])
    assign([67], w["both"] + " · " + w["crit"])
    assign([69], w["atk"] + " ↓")
    assign([73], w["late"])
    assign([84], w["ward"])
    assign([88, 146, 147], w["absorb"] + " MP")
    assign([92], w["revive"])
    assign([107], w["res"] + " ↑")
    assign([109, 189], w["poison"] + "/" + w["paralysis"] + " " + w["bonus"])
    assign([115], w["heal"] + " HP")
    assign([123], w["breath"] + " " + w["damage"] + " ↓↓")
    assign([126, 209], w["sleep"] + "/" + w["confusion"] + " " + w["bonus"])
    assign([128], w["breath"] + " " + w["damage"] + " ↓")
    assign([145], w["reflect"] + " " + w["spell"])
    assign([148], "HP +50% " + w["damage"] + " (≤200)")
    assign([149, 150], w["revive"] + " + HP ↑ · " + w["bench"] + " · " + w["sacrifice"])
    assign([164], w["seal"] + " " + w["crit"])
    assign([166], w["breathUp"])
    assign([176, 188], w["crit"] + " ↑ " + w["blind"] + " ↓")
    assign([178], w["revive"] + " 100%")
    assign([183], w["ignore"] + " " + w["traits"])
    assign([185], w["ignore"] + " " + w["guard"])
    assign([187], w["auto"])
    assign([191], w["agi"] + " ↓")
    assign([192, 227], w["dispel"])
    assign([196, 218], w["res"] + " ↓")
    assign([204], w["reflect"] + " " + w["dance"] + " ×1")
    assign([213], w["venom"])
    assign([215], w["blind"] + " ↓ " + w["res"] + " ↓")
    assign([219], w["deny"])
    assign([220], w["status"])
    return result


def ability(r, w, overrides):
    n = int(r["id"][1:])
    parts = [w[r["target"]]]
    if r["target"] == "random" and n != 67:
        parts[0] += " " + w["allySide" if n == 115 else "foe"]
    if n in (15, 27, 102, 103, 104, 105, 222):
        parts.append(w["next"])
    if r["type"] == "attack":
        elements = r.get("elements", [r["element"]] if r.get("element") else [])
        damage = ["/".join(w[e] for e in elements), w[r["attackType"]]]
        match = re.search(r"（(小|中|大|特大|极大)）", r["effect"])
        if match:
            damage.append("(" + w[STRENGTH[match[1]]] + ")")
        else:
            damage.append(w["damage"])
        parts.append(" ".join(filter(None, damage)))
        if n in HITS:
            parts[-1] += " ×" + str(HITS[n])
        if len(elements) > 1:
            parts.append(w["weak"])
    extra = overrides.get(n) or "/".join(w[key] for key in r.get("statuses", []))
    if not extra and r["type"] != "attack":
        raise ValueError(f"No summary for {r['id']}")
    if extra:
        if "有时" in r["effect"] or n in (16, 23, 197, 198):
            extra = w["chance"] + " " + extra
        parts.append(extra)
    if n in HITS and r["type"] != "attack":
        parts[-1] += " ×" + str(HITS[n])
    duration = re.search(r"(2～5|4～7|1)回合", r["effect"])
    if duration:
        parts[-1] += " " + duration[1].replace("～", "–") + " " + w["turns"]
    if n == 218:
        parts.append(w["ignore"] + " " + w["guard"])
    scale = {"agility": w["agi"], "level": w["level"], "mp": "MP"}.get(r.get("damageStat"))
    if "智力" in r["effect"] and "成功" in r["effect"]:
        parts.append(w["wis"] + " ↑ " + w["success"] + " ↑")
    elif n == 16:
        parts.append("MP ↑ " + w["success"] + " ↑")
    elif scale:
        parts.append(w["scales"] + " " + scale)
    # A nonnumeric cost and encoded cost flags cannot be interpreted as flat MP.
    mp = r.get("mp")
    if n in (16, 216):
        parts.append(w["all"] + " MP")
    elif n == 138:
        parts.append("25% MP")
    elif n != 146 and isinstance(mp, int):
        parts.append(str(mp) + " MP")
    return " · ".join(parts)


def dump(obj):
    if isinstance(obj, list):
        return "{" + ",".join(map(dump, obj)) + "}"
    return json.dumps(obj, ensure_ascii=False)


def concise(code, summary):
    if code.startswith("zh"):
        summary = re.sub(r"(?<=[一-龥]) (?=[一-龥])", "", summary)
        summary = re.sub(r" \(([小中大特极極]+)\)", r"（\1）", summary)
        summary = summary.replace("休息", "无法行动" if code == "zh-Hans" else "無法行動")
    if any(unicodedata.category(c) == "Cc" for c in summary):
        raise ValueError("Control character in summary")
    return summary


def render(tables, traits):
    jp = tables["ja"][0]
    cn = tables["zh-Hans"][0]
    reference = {r["id"]: r for r in tables["zh-Hans"][1]["rows"]}
    trait_rows = {str(r["id"]): r for r in traits["rows"]}
    if len(reference) != 227 or len(cn["traits"]) != 26:
        raise ValueError("Check the new ability or trait list")
    for key, (_, slug) in cn["traits"].items():
        if trait_rows[key]["slug"] != slug or (int(key) in RESIST and "+25" not in trait_rows[key]["effect"]):
            raise ValueError(f"Check trait {key}")
    lines = ["-- Offline SP unlocks and effect summaries. See tools/build_talent_unlocks.py.",
             "return {", "    trees = {"]
    for tree in sorted(jp["rows"], key=lambda r: r["id"]):
        items = []
        last = 0
        for sp, kind, item, *amount in tree["learns"]:
            if sp <= last or kind not in ("a", "t", "s") or (kind == "s") != bool(amount):
                raise ValueError(f"Invalid unlock in {tree['id']}")
            last = sp
            key = "t" + str(item) if kind == "t" else item
            items.append([sp, key, *amount])
        lines.append(f'        [{dump(tree["name"].translate(WIDTH))}] = {dump(items)},')
    lines.extend(["    },", "    labels = {"])
    for code in CODES:
        talents, abilities = tables[code]
        checked_names(jp, talents)
        if set(talents["abilities"]) != set(reference) or set(talents["traits"]) != set(cn["traits"]):
            raise ValueError(f"Unmatched unlock IDs for {code}")
        if any(talents["abilities"][r["id"]] != [r["name"], r["slug"]] for r in abilities["rows"]):
            raise ValueError(f"Unmatched localized names for {code}")
        labels = abilities["labels"]
        w = vocabulary(code)
        w.update(talents["stats"])
        w.update(labels["target"])
        w.update(labels["attackType"])
        w.update({k: v[0] for k, v in labels["element"].items() if k != "seal"})
        overrides = effects(w)
        display = {"sum": w["sum"], **talents["stats"]}
        for key, row in sorted(reference.items(), key=lambda kv: int(kv[0][1:])):
            name, slug = talents["abilities"][key]
            if slug != row["slug"]:
                raise ValueError(f"Check ability {key}")
            display[key] = [name.translate(WIDTH), concise(code, ability(row, w, overrides))]
        for key, (name, slug) in sorted(talents["traits"].items(), key=lambda kv: int(kv[0])):
            if slug != cn["traits"][key][1]:
                raise ValueError(f"Check trait {key}")
            display["t" + key] = [name.translate(WIDTH), trait(int(key), w)]
        lines.append(f'        ["{code}"] = {{')
        lines.extend(f'            {key} = {dump(value)},' for key, value in display.items())
        lines.append("        },")
    lines.extend(["    },", "}"])
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    with ThreadPoolExecutor(5) as pool:
        data = dict(zip(CODES, pool.map(download, CODES)))
    output = OUTPUT.with_name("talent_unlocks.lua")
    output.write_text(render(data, page("zh-hans", "traits")), encoding="utf-8", newline="\n")
