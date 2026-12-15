-- The arena guide lists roles and core talents. The earth guide covers
-- the lead caster. The PvP lineup also uses the individual talent guides
-- https://gamewith.jp/monsters4/592086 and https://gamewith.jp/monsters4/576119.
local locale=require("synth_locale")
local tr=locale.t
local function move(code)
    return require("talent_unlocks").labels[locale.current()][code][1]
end

return {
    {id="arena",mode="pve",magic=true,guide="https://gamewith.jp/monsters4/592142",adapted=true,
        title=function() return tr("竞技场冰暗双攻","Arena ice and dark") end,
        tip=function(m)
            return tr("S 级竞技场用。让%s只用替身。%s用「%s」打全体，对冰抗高的敌人改用「%s」。%s补刀，%s负责群疗。","For the S-class arena, set %s to cover only. Have %s cast %s on all foes and use %s against ice resistance. Let %s finish off stragglers and %s heal the party.")
                :format(m[3],m[1],move("a141"),move("a113"),m[2],m[4])
        end,
        {"S","ゾーマ",{"ゾーマ","闇の極意","かしこさアップ4"}},
        {"S","キラーマシン2",{"けんごうSP","攻撃力アップ4","攻撃力アップ3"}},
        {"S","ゴールデンスライム",{"守護神","HPアップ4","すばやさアップ4"}},
        {"S","スライムベホマズン",{"全体回復","MPアップ4","かしこさアップ4"}}},
    {id="echo",mode="pve",magic=true,guide="https://gamewith.jp/monsters4/591473",adapted=true,
        title=function() return tr("地咒连发","Earth spell barrage") end,
        tip=function(m,talent)
            return tr("适合多轮群战。L 型%s利用多次行动和回声连放「%s」（%s 150 SP），下轮生效。敌人耐地时改用「%s」。%s负责治疗和复活。","For fights lasting several rounds, L-size %s can repeat %s (150 SP in %s) with extra actions and echoes. It hits next round. Use %s if foes resist earth. Have %s heal and revive allies.")
                :format(m[1],move("a105"),talent,move("a220"),m[2])
        end,
        {"L","ねこまどう",{"グルゴーマ","かしこさアップ4","かしこさアップ3"}},
        {"L","聖鳥エルロ",{"聖鳥エルロ","超回復SP","かしこさアップ4"}}},
    {id="reflect",mode="pvp",magic=true,guide="https://ggene.site/dqm4/dqm4-online-renshou/",adapted=true,
        title=function() return tr("冰法反伤","Ice and retaliation") end,
        tip=function(m)
            return tr("对付近战连击队。%s用替身承伤并反弹部分伤害。%s先提升全队智力，再按需回血。L 型%s用「%s」清场，提防封咒。","Against repeated melee hits, have %s cover allies and reflect part of the damage. Use %s to raise the party’s Wisdom, then heal as needed. L-size %s casts %s on all foes. Watch for spell seals.")
                :format(m[2],m[3],m[1],move("a141"))
        end,
        {"L","ゾーマ",{"ゾーマ","かしこさアップ4","かしこさアップ3"}},
        {"S","アイアンタートル",{"守護神","HPアップ4","守備力アップ4"}},
        {"S","ぴぴぼう",{"わたぼう","超回復SP","すばやさアップ4"}}},
}
