-- Recommendation badges never change the roster, favourites, or a build plan.
-- Compare native IDs only. Never use a localized display name as evidence.
local locale=require("synth_locale")
local M={}

function M.check(m,target)
    if not m then return false,"unknown" end
    local gear=m.accessory
    if gear==false then return false,"empty" end
    if type(gear)~="table" or not target then return false,"unknown" end
    if gear.traits==false or (gear.crown~=nil and gear.crown~=target.crown) or (gear.plus and gear.plus~=target.plus) then
        return false,"wrong"
    end
    local a,b=gear.traits,target.traitsIds
    if not (gear.crown and gear.plus and a and b and a[1] and a[2] and b[1] and b[2]) then
        return false,"unknown"
    end
    if (a[1]==b[1] and a[2]==b[2]) or (a[1]==b[2] and a[2]==b[1]) then
        return true,"match"
    end
    return false,"wrong"
end

-- Keep the short status in reach of both pointer and controller users.
local lines={
    ["zh-Hans"]={"本槽缺少个体","已有同种，技能未齐","技能已齐，培养待核对","技能和属性达标",
        "推荐饰品已配齐","未佩戴饰品","饰品不符","饰品待核实","推荐队伍头像",
        "左上角的加号表示已有同种。橙勾表示技能齐，绿勾还要求血统、强化、性格和体型符合，且 Lv.100 六维满值。右下角金色宝石表示推荐饰品、强化和两条特性都匹配。叉号表示不符，问号表示待核实，已匹配个体没有角标表示未佩戴。每个位置各需一只。"},
    ["zh-Hant"]={"此欄缺少個體","已有同種，技能未齊","技能已齊，培育待核對","技能與能力達標",
        "推薦飾品已配齊","未佩戴飾品","飾品不符","飾品待核實","推薦隊伍頭像",
        "左上角的加號表示已有同種。橘勾表示技能齊，綠勾還要求血統、強化、性格和體型相符，且 Lv.100 六項能力滿值。右下角金色寶石表示推薦飾品、強化和兩項特性都相符。叉號表示不符，問號表示待核實，已配對個體無角標表示未佩戴。每格各需一隻。"},
    en={"No spare monster","Species owned, talents differ","Talents match, check training","Talents and stats match",
        "Recommended gear equipped","No accessory","Gear differs","Gear unverified","Team portraits",
        "Top left: + for the species, orange check for matching talents. Green also requires the target lineage, enhancement, personality, size and six capped stats at Lv.100. Bottom right: a gold gem matches the accessory, upgrades and both traits. × means a mismatch, ? means unverified. A matched monster with no gear mark wears nothing. Each slot needs a separate monster."},
    ja={"この枠の個体なし","同種あり・スキル不足","スキル一致・育成を確認","スキルと能力が一致",
        "推奨アクセサリー装備済み","未装備","装備が不一致","装備未確認","おすすめパーティの顔アイコン",
        "左上の＋は同種を所持、橙のチェックはスキル一致。緑はさらに血統、強化、性格、サイズが一致し、Lv.100で全6能力が上限です。右下の金の宝石は推奨装備、強化、特性2つが一致。×は不一致、？は未確認、所持個体に印がなければ未装備です。各枠に別の個体が必要です。"},
    ko={"해당 칸에 남는 개체 없음","동종 보유, 스킬 불일치","스킬 일치, 육성 확인 필요","스킬과 능력치 일치",
        "추천 장신구 장착","미장착","장비 불일치","장비 미확인","추천 파티 초상화",
        "왼쪽 위 +는 같은 종 보유, 주황 체크는 스킬 일치입니다. 초록 체크는 혈통, 강화, 성격, 크기도 일치하고 Lv.100에서 여섯 능력치가 모두 최대입니다. 오른쪽 아래 금빛 보석은 추천 장신구와 강화, 특성 두 개가 일치합니다. ×는 불일치, ?는 미확인, 보유 개체에 표시가 없으면 미장착입니다. 각 칸에는 별도 개체가 필요합니다."},
    fr={"Aucun monstre disponible","Espèce présente, talents différents","Talents acquis, entraînement à vérifier","Talents et stats conformes",
        "Accessoire recommandé équipé","Sans accessoire","Équipement différent","Équipement à vérifier","Portraits des équipes",
        "En haut à gauche, + indique l’espèce et la coche orange les bons talents. Le vert exige aussi l’ascendance, le renforcement, la personnalité, la taille et les six stats au maximum au niv. 100. En bas à droite, la gemme dorée valide l’accessoire, ses améliorations et les deux traits. × indique un écart, ? un doute. Sans symbole, le monstre associé ne porte rien. Il faut un monstre par place."},
    de={"Kein weiteres Monster","Art vorhanden, Talente abweichend","Talente passend, Training prüfen","Talente und Werte passen",
        "Empfohlenes Zubehör angelegt","Kein Zubehör","Zubehör abweichend","Zubehör ungeprüft","Teamporträts",
        "Oben links steht + für die Art, ein oranger Haken für passende Talente. Grün verlangt auch passende Abstammung, Verstärkung, Persönlichkeit, Größe und sechs Maximalwerte auf Stufe 100. Unten rechts bestätigt ein goldener Edelstein Zubehör, Aufwertung und beide Eigenschaften. × zeigt eine Abweichung, ? fehlende Daten. Ohne Zeichen trägt ein zugeordnetes Monster kein Zubehör. Pro Platz ist ein eigenes Monster nötig."},
    it={"Nessun altro mostro","Specie presente, talenti diversi","Talenti corretti, verifica la crescita","Talenti e statistiche corretti",
        "Accessorio consigliato equipaggiato","Nessun accessorio","Accessorio diverso","Accessorio da verificare","Ritratti delle squadre",
        "In alto a sinistra + indica la specie, la spunta arancione i talenti corretti. La verde richiede anche lignaggio, potenziamento, personalità e taglia corretti e sei statistiche al massimo al liv. 100. In basso a destra la gemma dorata conferma accessorio, potenziamenti e due tratti. × indica una differenza, ? dati mancanti. Senza simbolo il mostro associato non ha accessori. Serve un mostro per posto."},
    es={"No hay otro monstruo","Misma especie, talentos distintos","Talentos correctos, revisa la crianza","Talentos y atributos correctos",
        "Accesorio recomendado equipado","Sin accesorio","Accesorio distinto","Accesorio sin verificar","Retratos de equipo",
        "Arriba a la izquierda, + indica la especie y la marca naranja los talentos correctos. La verde exige también linaje, refuerzo, personalidad y tamaño correctos y seis atributos al máximo en el niv. 100. Abajo a la derecha, la gema dorada confirma accesorio, mejoras y ambos rasgos. × indica diferencia y ? falta de datos. Sin símbolo, el monstruo asignado no lleva accesorio. Cada puesto requiere otro ejemplar."},
}
local kind={missing=1,owned=2,training=3,full=4}
local equipment={match=5,empty=6,wrong=7,unknown=8}

function M.describe(status)
    if not status then return end
    if status.scanned==false then return locale.t("待扫描","Scan needed") end
    local words=lines[locale.current()]
    local text=status.secondaryPending and require("build_secondary").words()[5] or words[kind[status.kind]]
    if status.kind=="missing" then return text end
    return text.." · "..words[equipment[status.gear] or 8]
end

function M.legend()
    local words=lines[locale.current()]
    return {label=words[9],text=words[10],role="value"}
end
return M
