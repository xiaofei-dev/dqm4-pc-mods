-- Indexed by the stable preset and the original 1-based slot, never by the
-- position in a filtered list. Resolve names on demand after locale changes.
-- Co-op roles: https://gamewith.jp/monsters4/594675 and /563309
-- Longer battles and rotation bosses: https://game8.jp/dqm4/851704
local tr=require("synth_locale").t
local M={}

local function burst()
    return tr("光系特性让玛达恩特打得更痛，等队友强化后再放。","Light traits boost Magic Burst, so cast it after allies buff the team.")
end
local function seethe()
    return tr("MP 高，先用热血沸腾提高下一击的伤害。","Adds plenty of MP and uses Seethe to boost the next hit.")
end
local function metal()
    return tr("速刷选它拉高共享 MP、强化全队，缺它可换带同样技能的鬼王。","For fast runs, it adds shared MP and buffs everyone. Wight King can fill in with the same talents.")
end
local function bonus()
    return tr("MP 充足，首轮再给全队加状态，叠高共斗加成。","Adds MP and stacks another team buff in round one for a larger co-op bonus.")
end
local function repeatBurst()
    return tr("自带光系增伤，靠封印防护里的自动回蓝再放一次。","Boosts light damage and uses automatic MP recovery to cast again.")
end
local function time()
    return tr("天生能学热血沸腾，每轮有机会行动两次。","Learns Seethe naturally and can act twice in a round.")
end
local function refill()
    return tr("增加共享 MP，戴上自动回复 MP 的饰品为下一发蓄力。","Adds shared MP. Equip an MP recovery accessory to fuel the next cast.")
end
local function cleanse()
    return tr("第二轮补全队强化，遇到异常状态还能帮忙解除。","Refreshes buffs in round two and can clear ailments.")
end
local function skeleton()
    return tr("对？？？系有特攻，每轮能打两次。","Deals extra damage to the ??? family and attacks twice per round.")
end
local function support()
    return tr("大体型每轮行动 2～3 次，强化主攻手后还能治疗。","With 2–3 actions per round at L size, it can buff the attacker and heal.")
end
local function wolf()
    return tr("60 级解锁史莱姆系特攻，用物理攻击避开首领的高光抗。","At level 60, its anti-slime attacks get past the boss’s high light resistance with physical damage.")
end
local function armour()
    return tr("先削弱首领防御，让两名物理打手都能打得更痛。","Lowers the boss’s Defence so both physical attackers hit harder.")
end
local function machine()
    return tr("小体型也能行动两次，趁敌人防御下降时追击。","Can act twice even at S size to exploit lowered Defence.")
end
local function phoenix()
    return tr("同时给两名打手加攻，首领发怒时转为治疗。","Boosts both attackers at once and switches to healing when the boss enrages.")
end
local function pierce()
    return tr("大体型的心眼能绕过替身，直接打对方主力。","At L size, bypasses cover to hit a key enemy directly.")
end
local function heal()
    return tr("治疗省 MP，还能复活倒下的主攻手。","Heals efficiently and can revive the main attacker.")
end
local function finish()
    return tr("优先击倒残血敌人，争取追加行动。","Finishes weakened enemies for extra actions.")
end
local function survive()
    return tr("有机会扛住致命一击，保住下一次出手机会。","Can survive a lethal hit and act again.")
end
local function twice()
    return tr("只占一个位置，每轮有机会出手两次。","Takes just one slot and can act twice per round.")
end
local function drain()
    return tr("普攻能连打全体，增加吸取敌方攻击力的机会。","Repeated hits on all foes give more chances to drain Attack.")
end
local function scout()
    return tr("智力上限高，四只一起堆智力更容易在野外抓怪。","High Wisdom caps on all four improve field scouting odds.")
end
local function zoma()
    return tr("冰咒清场，遇到冰抗高的对手能换暗咒。","Clears groups with ice and switches to dark against ice resistance.")
end
local function cover()
    return tr("用替身挡住集火，给队友争取出手时间。","Draws focused attacks with cover so allies can act.")
end
local function partyHeal()
    return tr("MP 多，能连续群疗应对全队受伤。","Has enough MP to keep healing the entire party.")
end
local function echo()
    return tr("多次行动配合回声，能让下一轮落下多发地咒。","Extra actions and echoes can set up several earth spells for next round.")
end
local function revive()
    return tr("治疗手倒下两轮后能自行复活，适合持久战。","This healer revives itself after two rounds in long fights.")
end
local function first()
    return tr("先替身护住主攻手，倒下时还能强化队友。","Covers first and buffs allies upon defeat.")
end
local function second()
    return tr("接替第一只承伤，必要时解除全队异常状态。","Takes over cover and can clear party ailments.")
end
local function last()
    return tr("能以 1 HP 扛住一次致命伤，残血时输出更高。","Can survive one lethal hit at 1 HP and hits harder at low HP.")
end
local function dance()
    return tr("开场提速，抢先跳舞让对方错过行动。","Starts with a speed boost to try disabling foes with a dance.")
end
local function ice()
    return tr("两条智力提升配合冰系群攻，一次压低敌方全队血量。","Two Wisdom boosts power up ice spells against the whole enemy team.")
end
local function reflect()
    return tr("替身接下近战连击，能把部分伤害弹回去。","Intercepts melee combos and reflects some damage.")
end
local function wisdom()
    return tr("抢先给冰法加智力，之后负责治疗。","Boosts the ice caster’s Wisdom early, then heals.")
end
local function attack()
    return tr("抢在两名剑士出手前给全队加攻。","Raises team Attack before the two blade users strike.")
end
local function stun()
    return tr("60 级后能用全体攻击尝试麻痹多个敌人。","From level 60, group attacks can paralyse several enemies.")
end

local roles={
    burst=burst,
    seethe=seethe,
    metal=metal,
    bonus=bonus,
    repeatBurst=repeatBurst,
    time=time,
    refill=refill,
    cleanse=cleanse,
    skeleton=skeleton,
    support=support,
    wolf=wolf,
    armour=armour,
    machine=machine,
    phoenix=phoenix,
    pierce=pierce,
    heal=heal,
    finish=finish,
    survive=survive,
    twice=twice,
    drain=drain,
    scout=scout,
    zoma=zoma,
    cover=cover,
    partyHeal=partyHeal,
    echo=echo,
    revive=revive,
    first=first,
    second=second,
    last=last,
    dance=dance,
    ice=ice,
    reflect=reflect,
    wisdom=wisdom,
    attack=attack,
    stun=stun,
}

local teams=require("team_catalog")
function M.reason(teamId,slot)
    local id=type(teamId)=="string" and teamId:match("^team%-(.+)$")
    local team=teams[id]
    local role=team and team.members[slot] and team.members[slot].role
    if type(role)=="table" then return role[require("synth_locale").current()] end
    if role and roles[role] then return roles[role]() end
end
return M
