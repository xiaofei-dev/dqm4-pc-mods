-- Member names follow the slot order in team_catalog.lua.
local locale=require("synth_locale")
local tr=locale.t
local function move(code)
    return require("talent_unlocks").labels[locale.current()][code][1]
end
local dailyNote={
    ["zh-Hans"]="MP 过高时，若 AI 跳过「%s」，请手动下令。",
    ["zh-Hant"]="MP 過高時，若 AI 跳過「%s」，請手動下令。",
    en="If high MP makes the AI skip %s, give the order manually.",
    ja="MPが高すぎてAIが「%s」を使わない場合は、手動で指示しましょう。",
    ko="MP가 너무 높아 AI가 %s 기술을 쓰지 않으면 직접 명령하세요.",
    de="Wenn die KI bei hohen MP auf %s verzichtet, gib den Befehl manuell.",
    fr="Si les PM élevés poussent l’IA à ignorer %s, donnez l’ordre vous-même.",
    es="Si la IA omite %s por tener demasiados PM, da la orden manualmente.",
    it="Se i PM elevati inducono l’IA a saltare %s, impartisci il comando a mano."
}
local tips={
    daily=function(m,talent)
        return tr("日常刷蛋，争取首轮打完。%s和%s先强化全队，%s用「%s」，%s最后放「%s」（%s 100 SP）。自动战斗时，主攻手只开这一招。","For daily egg runs, aim to finish in one round. Buff everyone with %s and %s. Have %s use %s, then %s cast %s (100 SP in %s). On auto, enable only that spell for the caster.")
            :format(m[3],m[4],m[2],move("a47"),m[1],move("a216"),talent).." "..dailyNote[locale.current()]:format(move("a47"))
    end,
    sustain=function(m)
        return tr("首轮打不完时选。两只史莱姆先强化，%s用「%s」，%s放「%s」。第二轮手动补强化，靠饰品自动回复 MP，第三轮 MP 足够时再放一次。","For longer fights, buff with both slimes. Have %s use %s, then %s cast %s. In round 2, refresh buffs manually while accessories restore MP. Cast again in round 3 if you have enough MP.")
            :format(m[2],move("a47"),m[1],move("a216"))
    end,
    kandar=function(m,talent,boss)
        return tr("专打%s。L 型%s对？？？系有特攻，利用两次行动连用「%s」（%s 100 SP）。%s先强化队友，血量低时治疗，有队友倒下就复活。","Use against %s. L-size %s deals extra damage to the ??? family. Use both actions for %s (100 SP in %s). Have %s buff allies, heal when HP drops and revive fallen allies.")
            :format(boss,m[1],move("a56"),talent,m[2])
    end,
    rider=function(m,talent,boss)
        return tr("%s光耐性高，改用物理攻击。L 型%s练到 60 级获得史莱姆系特攻，主打「%s」（%s 20 SP）。%s先强化，队友受伤就回血。","%s resists light, so use physical attacks. Raise L-size %s to level 60 for bonus damage against slimes. Use %s (20 SP in %s) while %s buffs the team and heals injured allies.")
            :format(boss,m[1],move("a3"),talent,m[2])
    end,
    ["break"]=function(m)
        return tr("对方用替身保护后排时，靠 L 型%s的心眼绕过掩护，优先击倒治疗手。%s负责回血，提前给主攻手施加自动复活。","Against cover teams, L-size %s can bypass the protector and take out the healer first. Have %s heal and cast auto-revive on the attacker."):format(m[1],m[2])
    end,
    rush=function(m)
        return tr("适合快速清怪。前三只物理打手先用群攻，敌人只剩一两只时集中火力逐个击破。%s负责治疗和复活。","For quick clears, have the first three physical attackers hit the whole group, then focus down the last few enemies one at a time. Use %s for healing and revival."):format(m[4])
    end,
    debuff=function(m)
        return tr("适合对付成群的物理打手。把 L 型%s练到 60 级，用普通攻击连续打击全体，争取吸取敌人的攻击力。%s负责回血和复活。","Against groups of physical attackers, use normal attacks with a level 60 L-size %s to hit all foes repeatedly and try to drain their Attack. Have %s heal and revive allies."):format(m[1],m[2])
    end,
    scout=function(m)
        return tr("专门用来在野外抓怪。四只%s都点满智力提升 2、3、4，再配上提升智力的饰品，提高野外驯服的成功率。","For field scouting, max out all three Wisdom talents on each of the four %s. Equip Wisdom accessories to raise your scouting chances."):format(m[1])
    end,
    fast=function(m)
        return tr("适合抢先手。让%s掩护队友，其余三只先用诡计球施加异常状态。对手开替身时，改用无视掩护的次元风暴。","Aim to act first. Have %s cover the team while the other three use Uncharity Ball to inflict ailments. If the enemy uses cover, switch to Cosmic Breathing to bypass it."):format(m[4])
    end,
    cover=function(m)
        return tr("适合集中保护一名主攻手。把%s的速度调得比%s快，让两只依次用替身扛伤。L 型%s趁机绕过掩护，直击对方主力。","Protect a single attacker. Make %s faster than %s so they take turns covering the team. L-size %s can then bypass enemy cover and target their main threat."):format(m[2],m[3],m[1])
    end,
    counter=function(m)
        return tr("适合打反击。%s用舞蹈让敌人停动，%s负责掩护。L 型%s开场猛攻，若以 1 HP 撑过致命一击，后续伤害更高。","For a comeback, have %s try to stop foes with a dance while %s provides cover. Attack from the start with L-size %s. Surviving a lethal hit at 1 HP boosts its damage."):format(m[2],m[3],m[1])
    end,
}
local titles={
    ["daily"]=function() return tr("玛达恩特速刷","Magic Burst speed farm") end,
    ["sustain"]=function() return tr("玛达恩特续航","Sustained Magic Burst") end,
    ["break"]=function() return tr("双大破掩护","Double L breakthrough") end,
    ["rush"]=function() return tr("四小速攻","Four S rush") end,
    ["debuff"]=function() return tr("全体削攻","Attack debuffs") end,
    ["scout"]=function() return tr("野外驯服","Field scouting") end,
    ["fast"]=function() return tr("四小速控","Fast disruption") end,
    ["cover"]=function() return tr("双掩护","Double cover") end,
    ["counter"]=function() return tr("残血反击","Last stand") end,
}

local copy={}
for id,tip in pairs(tips) do copy[id]={tip=tip,title=titles[id]} end
for _,source in ipairs({require("team_mages"),(require("team_alternatives"))}) do
    for id,entry in pairs(source) do copy[id]=entry end
end
return copy
