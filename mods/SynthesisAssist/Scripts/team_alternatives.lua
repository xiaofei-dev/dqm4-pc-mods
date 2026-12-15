-- The guides specify core talents. The other slots and sizes are suggested builds.
local locale=require("synth_locale")
local tr=locale.t
local function move(code)
    return require("talent_unlocks").labels[locale.current()][code][1]
end
local lineupGuide="https://game8.jp/dqm4/841344"
local physical={"キラーマジンガ","攻撃力アップ4","攻撃力アップ3"}
local blades={"剣闘士","攻撃力アップ4","すばやさアップ4"}

return {
    {id="argon",mode="coop",guide="https://gamewith.jp/monsters4/592203",adapted=true,
        title=function() return tr("大阿尔贡","Great Argon Lizard") end,
        tip=function(m)
            return tr("轮换遇到这只首领时，手动让%s用「%s」直到降防成功，再和%s一起用「%s」。%s平时给全队加攻，首领发怒时优先治疗。","When this boss returns, have %s use %s manually until Defence drops. Then join %s in using %s. Have %s boost team Attack and prioritise healing during rage.")
                :format(m[1],move("a9"),m[2],move("a110"),m[3])
        end,
        {"L","ケイローン",physical},{"S","キラーマシン2",physical},
        {"S","ほうおう",{"賢者","神秘","MPアップ4"}}},
    {id="rebirth",mode="pve",guide=lineupGuide,adapted=true,
        title=function() return tr("双大复生","Double L revival") end,
        tip=function(m)
            return tr("适合通关后的持久战。%s优先击倒残血敌人，争取追加行动。%s负责治疗和复活。它倒下两轮后会以 1 HP 复活，回来先给自己回血。","For long postgame fights, have %s finish weakened foes for extra actions. Use %s to heal and revive allies. If the healer falls, it returns with 1 HP after two rounds. Heal it first.")
                :format(m[1],m[2])
        end,
        {"L","ダークドレアム",{"戦鬼","攻撃力アップ4","攻撃力アップ3"}},
        {"L","ラーミア",{"超回復SP","ラーミア","かしこさアップ4"}}},
    {id="duo",mode="pvp",guide=lineupGuide,adapted=true,
        title=function() return tr("双剑速攻","Twin blades") end,
        tip=function(m,talent)
            return tr("争取前三轮取胜。%s用替身，%s给全队加攻。前两只都用「%s」（%s 100 SP）。四只都是小体型，要提防异常状态。","Aim to win in three rounds. Use %s for cover and %s to boost team Attack. Both lead attackers use %s (100 SP in %s). All four are S-size, so watch for ailments.")
                :format(m[4],m[3],move("a183"),talent)
        end,
        {"S","ギュメイ将軍",blades},{"S","キラーマジンガ",blades},
        {"S","ぴぴぼう",{"わたぼう","すばやさアップ4","HPアップ4"}},
        {"S","ゴールデンスライム",{"ジャスティス","HPアップ4","爆風ガードSP"}}},
    {id="stun",mode="pvp",guide=lineupGuide,adapted=true,
        title=function() return tr("双大麻痹战","Double L paralysis") end,
        tip=function(m)
            return tr("L 型%s练到 60 级，才能用「%s」尝试麻痹全体。遇到倒下后会反击的敌人，改用「%s」无视特性。%s负责治疗和复活。","Raise L-size %s to level 60 so %s can paralyse the whole enemy team. Switch to %s to bypass traits that trigger on defeat. Use %s to heal and revive.")
                :format(m[1],move("a174"),move("a183"),m[2])
        end,
        {"L","ケイローン",{"サムライ","攻撃力アップ4","攻撃力アップ3"}},
        {"L","聖鳥エルロ",{"超回復SP","聖鳥エルロ","かしこさアップ4"}}},
}
