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

    def test_reference_charts_and_effects_cover_the_playable_catalog(self):
        self.vm.execute("""
            local profile=require('monster_profile')
            local descriptions=require('monster_effects')
            local db={species={}}
            for _,entry in pairs(require('species_recipes').species) do
                db.species[entry[1]]={name=entry[1]}
            end
            local caps={}
            for id in pairs(db.species) do
                local t=traits.get(id)
                caps[id]=t.stats
                caps[id][7]=t.sum
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local copy=descriptions.copy(code)
                assert(copy.caption:find('%S') and copy.title:find('%S'))
                for id,values in pairs(caps) do
                    local out={}
                    profile.species(out,db,id)
                    local chart=out[1]
                    local total=0
                    for col,value in ipairs(values) do
                        local c=chart.stats[col] or chart.sum
                        assert(c.value==value and c.total==580 and c.label:find('%S'))
                        if col<=6 then total=total+value end
                        if code=='en' then
                            local rank,high=1,0
                            for _,other in pairs(caps) do
                                if other[col]>value then rank=rank+1 end
                                high=math.max(high,other[col])
                            end
                            assert(c.rank==rank and c.peak==high)
                        end
                    end
                    assert(total==chart.sum.value)
                    for i=2,3 do
                        assert(#out[i].traits==3)
                        for _,t in ipairs(out[i].traits) do
                            assert(t.effect and utf8.len(t.effect)>0 and t.effect~=copy.unavailable,code..'/'..t.id)
                        end
                    end
                end
            end
        """)

    def test_sheet_uses_selected_species_and_existing_page_or_bloodline(self):
        self.vm.execute("""
            locale.set('zh-Hans')
            local profile=require('monster_profile')
            local species={
                bird={name='真邪黑鸟提佩尔',catalogId='真邪黒鳥テペル'},
                slime={name='黄金史莱姆',catalogId='ゴールデンスライム'},
                hidden={name='Other',catalogId='スライム'},
                unknown={name='Unknown'}
            }
            local row={id='a',portraitKind='bird',routePicture={kind='bird',first={kind='slime'},second={kind='slime'}}}
            local model={monsterCatalog={species=species},rows={row,{id='b',portraitKind='hidden'}}}
            local report=profile.report(model,row,{a=true})
            assert(report.monsterSheet and #report.rows==2 and report.rows[1].id=='bird')
            local sections=report.rows[1].sections
            local values={1300,450,610,430,650,600}
            for i,v in ipairs(sections[1].stats) do assert(v.value==values[i]) end
            assert(sections[1].sum.value==4040)
            assert(sections[2].traits[1].id==239 and sections[2].traits[2].id==73 and sections[2].traits[3].id==103)
            assert(sections[3].traits[1].id==61 and sections[3].traits[2].id==221 and sections[3].traits[3].id==46)
            assert(report.rows[2].sections[1].stats[6].value==1020)
            assert(#profile.report(model,{team={'slime','slime','bird'}},{a=true,b=true}).rows==2)
            assert(#profile.report(model,row,{a=true,b=true}).rows==3)
            local fallback=profile.report(model,{portraitKind='unknown'})
            assert(fallback.rows[1].sections[1].text==require('monster_effects').copy('zh-Hans').unavailable)
            assert(not profile.report({},row))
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
