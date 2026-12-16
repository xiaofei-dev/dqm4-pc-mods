-- These are independent policy switches. Only the five ordinary scoring
-- criteria belong to the user-sortable priority list.
local locale=require("synth_locale")
local tr=locale.t
local M={}
local copy={
    ["zh-Hans"]={"预留","固定预留顺序","图鉴预留","怪物预留","技能预留","普通配对排序",
        "图鉴优先分配亲本，未登记的 X 级目标排在最前。毕业制作使用剩余亲本。技能预留按份数检查。",
        "关闭后保留毕业方案，暂停制作和材料预留。已完成个体仍受保护。","毕业制作已暂停","恢复毕业制作"},
    ["zh-Hant"]={"預留","固定預留順序","圖鑑預留","怪物預留","技能預留","一般配對排序",
        "圖鑑優先分配親本，未登錄的 X 級目標排在最前。畢業製作使用剩餘親本。技能預留按份數檢查。",
        "關閉後保留畢業方案，暫停製作和材料預留。已完成個體仍受保護。","畢業製作已暫停","恢復畢業製作"},
    en={"Reserves","Fixed reserve order","Monsterpedia","Builds","Talents","Ordinary pair order",
        "Unregistered X goals lead the Monsterpedia routes. Builds use remaining parents. Talent minimums are checked by copy count.",
        "Pause builds and release their materials. Plans are saved and completed monsters stay protected.","Builds paused","Resume builds"},
    ja={"確保","固定の優先順","図鑑","育成","スキル","通常の配合順",
        "図鑑目標は未登録のXランクが最優先です。残った親を育成に使い、スキルは確保数を確認します。",
        "育成と素材の確保を停止します。プランは保存され、完成した個体は保護されます。","育成を停止中","育成を再開"},
    ko={"확보","고정 우선순위","도감","육성","스킬","일반 배합 순서",
        "미등록 X등급 도감 목표가 최우선입니다. 남은 부모로 육성하며 스킬은 확보 수량을 확인합니다.",
        "육성과 재료 확보를 중지합니다. 계획은 저장되고 완성된 몬스터는 보호됩니다.","육성 중지됨","육성 재개"},
    fr={"Réserves","Ordre fixe","Bestiaire","Profils","Talents","Ordre des paires ordinaires",
        "Le bestiaire privilégie les rangs X manquants. Les profils utilisent les parents restants. Les minima de talents sont vérifiés.",
        "Suspend les profils et libère leurs matériaux. Les plans et les protections des monstres terminés sont conservés.","Profils en pause","Reprendre les profils"},
    de={"Reserven","Feste Reihenfolge","Monsterziele","Profile","Talente","Normale Paarungen",
        "Fehlende X-Einträge haben Vorrang. Die übrigen Eltern stehen Profilen zur Verfügung. Die Mindestzahl je Talent wird geprüft.",
        "Pausiert Profile und gibt Material frei. Pläne bleiben gespeichert und fertige Monster geschützt.","Profile pausiert","Profile fortsetzen"},
    it={"Riserve","Ordine fisso","Bestiario","Profili","Talenti","Ordine coppie normali",
        "Il bestiario dà precedenza al grado X mancante. I profili usano i genitori rimasti. Si controllano le copie dei talenti.",
        "Sospende i profili e libera i materiali. I piani restano salvati e i mostri completati rimangono protetti.","Profili in pausa","Riprendi profili"},
    es={"Reservas","Orden fijo","Bestiario","Perfiles","Talentos","Orden de parejas normales",
        "El bestiario prioriza los objetivos X sin registrar. Los perfiles usan los padres restantes. Se comprueban los mínimos de talentos.",
        "Pausa los perfiles y libera materiales. Se conservan los planes y la protección de los monstruos completados.","Perfiles en pausa","Reanudar perfiles"},
}
function M.words() return copy[locale.current()] or copy.en end

function M.switches(s)
    local t=M.words()
    local visible=s.monsterConsent~=false
    local locked=s.onlyTwoSkills==true
    return {
        {id="reserveDex",name=t[3],on=visible and s.wantedEnabled==true and not locked,disabled=locked,
            help=locked and tr("请先关闭配对规则中的「只考虑两条技能树」。","Turn off Exactly two talent trees in Pairing rules first.")
                or tr("最多指定 4 种怪物。关闭后保留选择，暂停定向路线，普通配对仍可开新图鉴。","Choose up to four species. Turning this off saves your choices and pauses their routes. Ordinary pairs can still unlock entries.")},
        {id="reserveBuild",name=t[4],on=visible and s.buildsEnabled~=false,help=t[8]},
        {id="reserveTalent",name=t[5],on=not s.quotasPaused,help=require("priority_view").xReserveHelp()},
    }
end
function M.caption(i,switch)
    return i..". "..switch.name.."  ·  "..(switch.on and tr("已开启","On") or tr("已关闭","Off"))
end
return M
