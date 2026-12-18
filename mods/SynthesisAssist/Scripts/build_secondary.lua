-- The secondary target is conditional on the primary target. Keep that
-- score distinct from the separate six-stat maxima in the growth table.
local locale=require("synth_locale")
local M={}
local words={
    ["zh-Hans"]={"副血统","不指定","先保证主血统满分，再取副属性能达到的最高分。指定后两项都要达标才算完全匹配。","主血统满 10 分时，此项固定为 2 分。","副血统待优化","此个体仍受保护。选择「新做一只」可按原目标继续制作。"},
    ["zh-Hant"]={"副血統","不指定","先確保主血統滿分，再取副屬性可達的最高分。指定後兩項均須達標才算完全符合。","主血統滿 10 分時，此項固定為 2 分。","副血統待改善","此個體仍受保護。選擇「新做一隻」可按原目標繼續製作。"},
    en={"Secondary","None","Keep the primary score at its maximum and aim for the highest compatible secondary score. Both must match when selected.","A primary score of 10 fixes this stat at 2.","Improve secondary lineage","This monster stays protected. Choose New copy to pursue the same target."},
    ja={"副血統","指定なし","主血統の最高点を維持し、両立できる副血統の最高点を目指します。指定時は両方の達成が必要です。","主血統が10点なら、この能力は2点に固定されます。","副血統が未達","この個体は保護されます。「新たに作成」で同じ目標の個体を育成できます。"},
    ko={"보조 혈통","지정 안 함","주 혈통의 최고점을 유지하면서 가능한 보조 혈통의 최고점을 목표로 합니다. 지정하면 두 조건을 모두 충족해야 합니다.","주 혈통이 10점이면 이 능력은 2점으로 고정됩니다.","보조 혈통 개선 필요","이 개체는 보호됩니다. 새로 만들기를 선택해 같은 목표로 육성하세요."},
    fr={"Secondaire","Aucun","La valeur principale reste au maximum. La seconde vise le meilleur score compatible. Les deux sont requis si vous en choisissez une.","Si la valeur principale atteint 10, celle-ci est fixée à 2.","Lignée secondaire à améliorer","Ce monstre reste protégé. Choisissez Nouvel exemplaire pour garder le même objectif."},
    de={"Zweitwert","Keiner","Der Hauptwert bleibt maximal. Für den gewählten Zweitwert gilt der höchstmögliche Wert bei diesem Hauptwert. Beide Ziele müssen erfüllt sein.","Bei 10 Punkten im Hauptwert liegt dieser Wert immer bei 2.","Zweitwert verbessern","Dieses Monster bleibt geschützt. Wähle Neues Exemplar für dasselbe Ziel."},
    it={"Secondaria","Nessuna","Mantieni il punteggio principale al massimo e punta al miglior valore secondario compatibile. Se lo scegli, servono entrambi.","Con 10 punti nel valore principale, questo valore è fisso a 2.","Migliora la stirpe secondaria","Questo mostro resta protetto. Scegli Nuovo esemplare per mantenere lo stesso obiettivo."},
    es={"Secundaria","Ninguna","Se mantiene el máximo principal y se busca el mejor valor secundario compatible. Si eliges uno, se exigen ambos.","Con 10 puntos en el principal, este valor se queda en 2.","Mejora el linaje secundario","Este monstruo sigue protegido. Elige Nuevo ejemplar para mantener el mismo objetivo."},
}
function M.words() return words[locale.current()] or words.en end
local primary={
    ["zh-Hans"]="主血统",["zh-Hant"]="主血統",en="Primary",ja="主血統",ko="주 혈통",
    fr="Principale",de="Hauptwert",it="Primaria",es="Principal",
}
function M.primary() return primary[locale.current()] or primary.en end

-- A guide describes the preset, even if a different individual is selected.
-- Use the compatible target on the card, never the standalone stat maximum.
function M.guide(card,showProgress)
    if not (card and card.focus and card.secondary and card.goalScore and card.secondaryGoal) then return end
    local names=require("build_peak_text")()[1]
    local function points(score,goal)
        if showProgress and card.uid then return (score or "–").."/"..goal end
        return goal
    end
    return M.primary().." "..names[card.focus].." "..points(card.score,card.goalScore)
        .."   ·   "..M.words()[1].." "..names[card.secondary].." "..points(card.secondaryScore,card.secondaryGoal)
end
local tableHints={
    ["zh-Hans"]="下表分母是单项最高分。副血统目标按主血统满分计算。",
    ["zh-Hant"]="下表分母是單項最高分。副血統目標按主血統滿分計算。",
    en="The table shows each stat’s own maximum. The secondary target keeps the primary at its maximum.",
    ja="表の分母は各能力単独の最高点です。副血統は主血統が最高点のときの目標です。",
    ko="표의 분모는 각 능력의 개별 최고점입니다. 보조 혈통 목표는 주 혈통이 최고점일 때를 기준으로 합니다.",
    fr="Le tableau indique chaque maximum individuel. L’objectif secondaire conserve le maximum principal.",
    de="Die Tabelle zeigt die einzelnen Höchstwerte. Das zweite Ziel setzt den maximalen Hauptwert voraus.",
    it="La tabella indica i massimi individuali. Il secondo obiettivo mantiene il primo al massimo.",
    es="La tabla muestra los máximos individuales. El segundo objetivo mantiene el primero al máximo.",
}
function M.tableHint() return tableHints[locale.current()] or tableHints.en end

function M.describe(b,map,m)
    if not (b and b.secondary and b.focus and b.secondary~=b.focus) then return end
    local dual=require("build_dual")
    local target=dual.target(b,map)
    local score=m and dual.score(b,m,map)
    local name=dual.label(b.secondary)
    local n=(m and ((score or "–").."/") or "")..(target or "–")
    return {stat=b.secondary,name=name,target=target,score=score,
        met=score and target and not m.completionUnverified and score>=target,line=M.words()[1].." · "..name.." "..n}
end
function M.line(b,map,m)
    local detail=M.describe(b,map,m)
    return detail and detail.line
end
return M
