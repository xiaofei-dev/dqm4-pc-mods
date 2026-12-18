-- Labels for the six stat targets, six optimal personalities and eight monster families.
local lang=require("synth_locale")
local text={
    ["zh-Hans"]={
        {"HP","MP","攻击力","防御力","敏捷","智力"},
        {"努力家","热情","勇敢","不服输","勇往直前","冷静"},
        {"史莱姆","龙","自然","魔兽","物质","恶魔","不死","？？？"},
        "毕业要求","裸属性上限","血统","双亲均选自下列四系，祖父母各一系","性格书","调整体型","需改善血统","待核验","强化","本批配齐技能，出生后核验","已达标",
        "自动满足主血统、已选副血统和评级强化上限。关闭后暂停这些合成，仍保留本体。","父母","祖父母","血统与强化合成已暂停","需用两只符合要求的亲本重新配种","性格","体型","已达强化上限，需保留目标血统",
    },
    ["zh-Hant"]={
        {"HP","MP","攻擊力","守備力","速度","智力"},
        {"努力家","熱情","勇敢","不服輸","勇往直前","冷靜"},
        {"史萊姆","龍","自然","魔獸","物質","惡魔","不死","？？？"},
        "畢業條件","裸屬性上限","血統","雙親均選自下列四系，祖父母各一系","性格書","調整體型","需改善血統","待核對","強化","本批備齊技能，出生後核對","已達標",
        "自動達成主血統、已選副血統和評級強化上限。關閉後暫停這些合成，仍保留本體。","父母","祖父母","血統與強化合成已暫停","需用兩隻符合條件的親本重新配種","性格","體型","已達強化上限，需保留目標血統",
    },
    en={
        {"HP","MP","Attack","Defence","Agility","Wisdom"},
        {"Hardworking","Passionate","Brave","Competitive","Headstrong","Calm"},
        {"Slime","Dragon","Nature","Beast","Material","Demon","Undead","???"},
        "Build requirements","Unbuffed cap","Lineage","Both parents from these families, one grandparent per family","Personality book","Change size","Improve lineage","Verify","Enhance","Talents ready this batch. Verify after birth","Complete",
        "Aim for the best primary lineage, any selected secondary goal and the rank’s enhancement cap. Turning this off pauses breeding for those goals and keeps the monster reserved.","Parents","Grandparents","Lineage and enhancement paused","Breed again with two eligible parents","Personality","Size","At cap, preserve target lineage",
    },
    ja={
        {"HP","MP","攻撃力","守備力","すばやさ","かしこさ"},
        {"がんばりや","じょうねつか","ゆうかん","まけずぎらい","ちょとつもうしん","れいせい"},
        {"スライム","ドラゴン","自然","魔獣","物質","悪魔","ゾンビ","？？？"},
        "完成条件","素の上限","血統","両親は次の4系統から選び、祖父母は各系統1体ずつ","性格の本","サイズ変更","血統を改善","要確認","強化","今回スキル完成。誕生後に確認","達成",
        "主血統と指定した副血統の目標を達成し、プラス値をランク上限まで伸ばします。オフで配合を止め、個体は確保します。","両親","祖父母","血統とプラス値の配合を停止中","条件を満たす両親で再配合","性格","サイズ","プラス値上限。目標の血統を維持",
    },
    ko={
        {"HP","MP","공격력","수비력","민첩함","총명함"},
        {"노력가","열정가","용감함","승부욕","저돌적","냉정함"},
        {"슬라임","드래곤","자연","마수","물질","악마","좀비","？？？"},
        "완성 조건","기본 상한","혈통","부모는 아래 계통 중 선택, 조부모는 각 계통 한 마리","성격 책","크기 변경","혈통 개선","확인 필요","강화","이번에 스킬 완성 후 확인","달성",
        "주 혈통과 선택한 보조 혈통 목표를 달성하고 강화를 랭크 상한까지 올립니다. 끄면 배합을 멈추고 개체를 보존합니다.","부모","조부모","혈통과 강화 배합 중지","조건에 맞는 부모로 재배합","성격","크기","최대 강화. 목표 혈통 유지",
    },
    fr={
        {"PV","PM","Attaque","Défense","Agilité","Sagesse"},
        {"Assidu","Passionné","Brave","Compétitif","Fonceur","Calme"},
        {"Gluant","Dragon","Nature","Bête","Matière","Démon","Mort-vivant","???"},
        "Conditions","Plafond de base","Lignée","Parents de ces familles, un grand-parent par famille","Livre de personnalité","Changer la taille","Améliorer la lignée","À vérifier","Renforcer","Talents réunis. Vérifier à la naissance","Terminé",
        "Vise la meilleure lignée principale, l’objectif secondaire choisi et le renforcement maximal du rang. Désactiver suspend ces synthèses et garde le monstre.","Parents","Grands-parents","Lignée et renforcement en pause","Utiliser deux parents compatibles","Personnalité","Taille","Renforcement maximal, conserver la lignée visée",
    },
    it={
        {"PV","PM","Attacco","Difesa","Agilità","Saggezza"},
        {"Diligente","Passionale","Coraggioso","Competitivo","Impulsivo","Calmo"},
        {"Slime","Drago","Natura","Bestia","Materia","Demone","Non morto","???"},
        "Requisiti","Limite di base","Stirpe","Genitori di queste famiglie e un nonno per famiglia","Libro del carattere","Cambia taglia","Migliora stirpe","Da verificare","Potenzia","Talenti riuniti. Verifica alla nascita","Completo",
        "Punta al massimo della stirpe primaria, all’obiettivo secondario scelto e al limite del rango per il bonus. Disattiva per sospendere queste sintesi e tenere il mostro.","Genitori","Nonni","Stirpe e potenziamento in pausa","Abbina due genitori idonei","Carattere","Taglia","Bonus massimo, mantieni la stirpe richiesta",
    },
    de={
        {"LP","MP","Angriff","Abwehr","Flinkheit","Weisheit"},
        {"Fleißig","Leidenschaftlich","Mutig","Ehrgeizig","Stürmisch","Ruhig"},
        {"Schleim","Drache","Natur","Bestie","Materie","Dämon","Untot","???"},
        "Anforderungen","Grundwertlimit","Abstammung","Eltern aus diesen Familien, je ein Großelternteil pro Familie","Wesensbuch","Größe ändern","Abstammung verbessern","Prüfen","Verstärken","Talente vereint. Nach Geburt prüfen","Fertig",
        "Zielt auf die beste primäre Abstammung, den gewählten Zweitwert und die maximale Verstärkung des Rangs. Ausschalten pausiert diese Zuchten und reserviert das Monster.","Eltern","Großeltern","Abstammung und Verstärkung pausiert","Mit zwei geeigneten Eltern neu züchten","Wesen","Größe","Bonus maximal, Zielabstammung erhalten",
    },
    es={
        {"PV","PM","Ataque","Defensa","Agilidad","Sabiduría"},
        {"Tenaz","Apasionado","Valiente","Competitivo","Impetuoso","Sereno"},
        {"Limo","Dragón","Naturaleza","Bestia","Materia","Demonio","No muerto","???"},
        "Requisitos","Tope natural","Linaje","Padres de estas familias y un abuelo por familia","Libro de personalidad","Cambiar tamaño","Mejorar linaje","Por verificar","Mejorar","Talentos reunidos. Verificar al nacer","Completado",
        "Busca el mejor linaje principal, el objetivo secundario elegido y el refuerzo máximo del rango. Desactivarlo pausa estas síntesis y reserva el monstruo.","Padres","Abuelos","Linaje y refuerzo en pausa","Usa dos padres compatibles","Personalidad","Tamaño","Refuerzo máximo, conserva el linaje elegido",
    }
}
return function() return text[lang.current()] or text.en end
