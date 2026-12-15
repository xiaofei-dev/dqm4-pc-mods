-- Display only. Keys refer to the original member order of each preset.
-- Team guides: gamewith.jp/monsters4/594675, 563309 and 592203, game8.jp/dqm4/851704.
-- Complete unspecified slots by role using gamewith.jp/monsters4/589620.
-- Stat bonuses are for two upgrades (game-cap.com/dqm4/accessory-upgrade.html).
local locale=require("synth_locale")
local tr=locale.t
local M={}

-- Item slugs and trait IDs cross-checked in all nine GameWith item and trait
-- catalogs. Reuse the species database for traits also found on monsters.
local names={
    ["zh-Hans"]={
        life="生命王冠", magic="魔力王冠", strength="力量王冠",
        wisdom="智力王冠", agility="敏捷王冠", impulse="力量与敏捷王冠",
        fortitude="生命与防御王冠", [202]="HP自动恢复", [203]="MP自动恢复",
        [225]="节省MP消耗", [226]="史莱姆杀手", [227]="龙杀手",
        [230]="恶魔杀手", [231]="僵尸杀手", [232]="物质杀手",
        [233]="？？？杀手", [249]="驯服提升", [257]="光之破防小",
        [265]="麻痹破防小", [266]="休息破防小",
    },
    ["en"]={
        life="Crown of Life", magic="Crown of Magic", strength="Crown of Strength",
        wisdom="Crown of Wisdom", agility="Crown of Agility", impulse="Crown of Impulse",
        fortitude="Crown of Fortitude", [202]="Auto-Restora", [203]="Auto-Cadabra",
        [225]="Castcutter", [226]="Slimesbane", [227]="Dragonsbane",
        [230]="Demonsbane", [231]="Zombiesbane", [232]="Matterbane",
        [233]="Bossesbane", [249]="Scout's Honour", [257]="Crafty Sizzer",
        [265]="Crafty Paralyser", [266]="Crafty Stunner",
    },
    ["zh-Hant"]={
        life="生命王冠", magic="神奇王冠", strength="力量王冠",
        wisdom="智力王冠", agility="速度王冠", impulse="力量與速度王冠",
        fortitude="生命與守護王冠", [202]="HP自動恢復", [203]="MP自動恢復",
        [225]="節省MP消耗", [226]="史萊姆剋星", [227]="龍族剋星",
        [230]="惡魔剋星", [231]="喪屍剋星", [232]="物質剋星",
        [233]="？？？剋星", [249]="馴服率提升", [257]="光破‧小",
        [265]="麻痺破‧小", [266]="休息破‧小",
    },
    ["fr"]={
        life="Couronne de vie", magic="Couronne de magie", strength="Couronne de force",
        wisdom="Couronne de sagesse", agility="Couronne d'agilité", impulse="Couronne de force & agi.",
        fortitude="Couronne de vie & défense", [202]="Automédication", [203]="Automagication",
        [225]="Promo magique", [226]="Fléau des gluants", [227]="Fléau des dragons",
        [230]="Fléau des démons", [231]="Fléau des zombies", [232]="Fléau des matières",
        [233]="Fléau des ???", [249]="Usage de la force", [257]="Minidécupleur Crame",
        [265]="Minidécupleur Paralysie", [266]="Minidécupleur Étourdis.",
    },
    ["it"]={
        life="Corona della vita", magic="Corona della magia", strength="Corona della forza",
        wisdom="Corona della saggezza", agility="Corona dell'agilità", impulse="Corona forza-agilità",
        fortitude="Corona vita-difesa", [202]="Autocura", [203]="Autoristoro magico",
        [225]="Sconto magico", [226]="Ammazzaslime", [227]="Ammazzadraghi",
        [230]="Ammazzademoni", [231]="Ammazzazombie", [232]="Ammazzamateriali",
        [233]="Ammazzaboss", [249]="Uso della forza", [257]="Ingegno accecante",
        [265]="Ingegno paralizzante", [266]="Ingegno frastornante",
    },
    ["de"]={
        life="Lebenskrone", magic="Magiekrone", strength="Stärkekrone",
        wisdom="Weisheitskrone", agility="Flinkheitskrone", impulse="Stärkekrone der Flinkheit",
        fortitude="Lebenskrone des Schutzes", [202]="Natürliche Gesundung", [203]="Kreatives Comeback",
        [225]="Zauberknauser", [226]="Schleimspalter", [227]="Drachenspalter",
        [230]="Dämonenspalter", [231]="Zombiespalter", [232]="Materialspalter",
        [233]="Bossspalter", [249]="Monsterversteher", [257]="Knister-Profi",
        [265]="Lähmungs-Profi", [266]="Betäubungs-Profi",
    },
    ["es"]={
        life="Corona de vida", magic="Corona de magia", strength="Corona de fuerza",
        wisdom="Corona de sabiduría", agility="Corona de agilidad", impulse="Corona de impulso",
        fortitude="Corona de fortaleza", [202]="Autorrecuperación", [203]="Autocadabra",
        [225]="Oferta mágica", [226]="Dañalimos", [227]="Dañadragones",
        [230]="Dañademonios", [231]="Dañazombis", [232]="Dañamaterias",
        [233]="Dañajefes", [249]="Reclutamiento real", [257]="Pirómano hábil",
        [265]="Paralizador hábil", [266]="Aturdidor hábil",
    },
    ["ja"]={
        life="命のかんむり", magic="不思議のかんむり", strength="力のかんむり",
        wisdom="賢さのかんむり", agility="素早さのかんむり", impulse="力と素早さのかんむり",
        fortitude="命と守りのかんむり", [202]="自動HP回復", [203]="自動MP回復",
        [225]="消費MPせつやく", [226]="スライムキラー", [227]="ドラゴンキラー",
        [230]="悪魔キラー", [231]="ゾンビキラー", [232]="物質キラー",
        [233]="？？？キラー", [249]="スカウト％アップ", [257]="光ブレイク小",
        [265]="マヒブレイク小", [266]="休みブレイク小",
    },
    ["ko"]={
        life="생명의 왕관", magic="신비의 왕관", strength="힘의 왕관",
        wisdom="총명의 왕관", agility="민첩의 왕관", impulse="힘과 민첩의 왕관",
        fortitude="생명과 수호의 왕관", [202]="자동 HP 회복", [203]="자동 MP 회복",
        [225]="소비 MP 절약", [226]="슬라임 킬러", [227]="드래곤 킬러",
        [230]="악마 킬러", [231]="좀비 킬러", [232]="물질 킬러",
        [233]="??? 킬러", [249]="스카우트 성공률 UP", [257]="빛 브레이크(소)",
        [265]="마비 브레이크(소)", [266]="휴식 브레이크(소)",
    },
}
local bonuses={
    life={"hp"}, magic={"mp"}, strength={"atk"}, wisdom={"wis"}, agility={"agi"},
    impulse={"atk","agi"}, fortitude={"hp","def"},
}

-- Each row gives a crown and two craftable traits. A family bonus depends
-- on the boss, so the Magic Burst carry includes an example and a reminder.
local burst={"magic",257,226,boss=true}
local refill={"magic",203,225}
local sharing={"magic",225,121} -- The Intellect talent already restores MP.
local bossAttack={"strength",8,203}
local bossHeal={"magic",203,78}
local dragon={"strength",227,8}
local attack={"strength",8,10}
local speed={"impulse",8,10}
local heal={"wisdom",203,78}
local revive={"wisdom",203,17}
local scout={"wisdom",249,98}
local mage={"wisdom",122,96}
local cover={"life",203,202}
local buff={"agility",17,37}
local teams={
    daily={burst,refill,sharing,sharing},
    sustain={burst,refill,refill,refill},
    kandar={bossAttack,bossHeal},
    rider={bossAttack,bossHeal},
    argon={dragon,dragon,{"agility",17,203}},
    ["break"]={attack,heal},
    rush={speed,speed,speed,{"wisdom",17,37}},
    debuff={attack,heal},
    scout={scout,scout,scout,scout},
    arena={mage,attack,cover,revive},
    echo={{"wisdom",16,116},heal},
    rebirth={attack,revive},
    fast={{"agility",233,231},{"agility",233,230},{"agility",233,232},{"life",29,91}},
    cover={{"strength",233,226},{"agility",266,29},{"magic",203,29}},
    counter={{"strength",22,40},{"agility",266,95},{"life",37,91}},
    reflect={mage,{"fortitude",17,78},buff},
    duo={speed,speed,buff,cover},
    stun={{"strength",265,8},heal},
}

function M.get(team,slot)
    local spec=teams[team] and teams[team][slot]
    if not spec then return end
    local code=locale.current()
    local extra=names[code]
    local innate=require("monster_traits_data").names[code]
    local stat=require("talent_unlocks").labels[code]
    local crown,a,b=table.unpack(spec)
    local keys=bonuses[crown]
    local bonus=stat[keys[1]].." +100"
    if keys[2] then bonus=stat[keys[1]].." +60 / "..stat[keys[2]].." +60" end
    local title=tr("推荐饰品","Suggested accessory").." · "..extra[crown].."++"
    local traits=(innate[a] or extra[a]).."  /  "..(innate[b] or extra[b])
    local note=spec.boss and tr("以史莱姆系为例，打造前按首领系别选杀手。","Slimes are an example. Choose the family bonus for your boss before crafting.")
    return {title=title,bonus=bonus,traits=traits,note=note}
end
return M
