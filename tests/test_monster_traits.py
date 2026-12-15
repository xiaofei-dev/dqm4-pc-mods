"""Offline checks against the mod's real playable catalog and Japanese reference rows."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class MonsterTraitsTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            traits=require('monster_traits')
            assert(not package.loaded.monster_traits_data)
            locale=require('synth_locale')
        """)

    def test_all_species_and_all_languages_without_game_assets(self):
        self.vm.execute("""
            local species=require('species_recipes').species
            local expected={S={1,20,40},L={1,1,60}}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local sources={GameWith=0,Game8=0,DQDB=0}
                local names={}
                for _,entry in pairs(species) do
                    local id=entry[1]
                    local row=assert(traits.get(id),code..'/'..id)
                    assert(#row.stats==6)
                    for _,value in ipairs(row.stats) do
                        assert(math.type(value)=='integer' and value>0)
                    end
                    sources[row.statsSource]=sources[row.statsSource]+1
                    local seen={}
                    for size,levels in pairs(expected) do
                        assert(#row[size]==3)
                        for i,t in ipairs(row[size]) do
                            assert(t.level==levels[i] and not seen[t.id])
                            assert(t.name:find('%S') and utf8.len(t.name) and not t.name:find('[%c]'))
                            assert(not names[t.id] or names[t.id]==t.name)
                            names[t.id]=t.name
                            seen[t.id]=true
                        end
                    end
                end
                assert(sources.GameWith==573 and sources.Game8==6 and sources.DQDB==1)
                local total=0
                for _ in pairs(names) do total=total+1 end
                assert(total==139)
            end
        """)

    def test_native_names_and_no_encounter_fallback(self):
        self.vm.execute("""
            for id,key in pairs({
                ['Ｓキラーマシン']='Sキラーマシン', ['キラーマシン２']='キラーマシン2',
                ['Ｖジャンキーマ']='Vジャンキーマ', ['オルゴデミーラ']='オルゴ・デミーラ',
                ['ドンモグーラ']='ドン・モグーラ', ['にせたいこう']='ニセたいこう',
                ['キャットリベリオ']='キャット・リベリオ',
                ['ランディオル大帝＿変身後']='ランディオル大帝',
                ['グルゴーマ_変身後']='凶座長グルゴーマ',
            }) do
                local a,b=traits.get(id),traits.get(key)
                assert(table.concat(a.stats,',')==table.concat(b.stats,','))
                for i=1,3 do
                    assert(a.S[i].id==b.S[i].id and a.L[i].id==b.L[i].id)
                end
            end
            assert(not traits.get(nil) and not traits.get('') and not traits.get(3))
            assert(not traits.get('かんおけ') and not traits.get('共闘ボス_ブオーン'))
            assert(not traits.get('ボス_愁嘆の魔巣_真邪黒鳥テペル'))
        """)

    def test_base_caps_trait_names_and_language_switch(self):
        self.vm.execute("""
            -- https://gamewith.jp/monsters4/575865 and /592082
            locale.set('zh-Hans')
            local slime=traits.get('スライム')
            assert(table.concat(slime.stats,',')=='1420,410,460,380,650,310')
            assert(slime.S[1].name=='电击秘诀' and slime.L[3].name=='战士狂热')
            assert(traits.get('スライム','en').S[1].name=='Zapmeister')
            assert(traits.get('スライム','zh-Hant').S[1].name=='電擊的訣竅')
            locale.set('ja')
            local dragon=traits.get('竜神王')
            assert(table.concat(dragon.stats,',')=='1460,300,650,660,480,440')
            assert(dragon.S[1].name=='会心率アップ超' and dragon.S[2].name=='火ブレイク大')
            assert(dragon.L[1].name=='2回行動' and dragon.L[3].name=='ひかりのはどう')
            local promo=traits.get('コロコロゴン')
            assert(promo.statsSource=='DQDB' and table.concat(promo.stats,',')=='1340,310,520,600,510,670')
            assert(traits.get('ファミリナイト').stats[2]==420)
            slime.stats[1]=0
            slime.S[1].name='changed'
            assert(traits.get('スライム').stats[1]==1420)
            assert(traits.get('スライム').S[1].name=='電撃のコツ')
        """)
