"""Verify every supported manual locale against the real runtime tables."""
import json
from pathlib import Path
import re
from unittest import TestCase

from lupa.lua54 import LuaRuntime


from mod_paths import SYNTH_SCRIPTS as SCRIPTS
LITERAL = r'"(?:\\.|[^"\\])*"'
CALL = re.compile(r'\b(?:tr|locale\.t)\s*\(\s*(' + LITERAL + r')\s*,\s*(' + LITERAL + r')\s*\)')
FORMATS = re.compile(r"%[+0-9.]*[dsif]")
CODES = ("en", "fr", "it", "de", "es", "zh-Hans", "zh-Hant", "ja", "ko")


class ManualLanguageTests(TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().scripts = SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            StaticFindObject=function() error('Unexpected culture lookup') end
            locale=require('synth_locale')
        """)

    def test_schema_names_defaults_and_format_strings_in_every_language(self):
        locale = self.lua.globals().locale
        opt = locale.option("Settings")
        self.assertEqual(list(opt["values"].values()), list(CODES))
        self.assertEqual((opt["default"],locale.current()), ("en","en"))
        self.assertIs(opt["global"], True)
        # "Ingredient", for example, is shared by two different Chinese labels.
        # Check both Traditional variants even when the English lookup is shared.
        texts = set()
        for path in SCRIPTS.glob("*.lua"):
            if path.name == "synth_translations.lua": continue
            for zh, en in CALL.findall(path.read_text("utf-8")):
                texts.add((json.loads(en),json.loads(zh)))
        table = self.lua.eval("require('synth_translations')")
        if isinstance(table,tuple): table=table[0]
        missing=sorted({en for en,_ in texts if table[en] is None})
        self.assertEqual(missing,[])
        traditional = self.lua.eval("package.loaded.synth_traditional")
        self.assertEqual({zh for _,zh in texts} - set(traditional.keys()), set())
        for code in CODES:
            locale.set(code)
            self.assertEqual(locale.current(),code)
            self.assertTrue(locale.option("Settings")["names"][code])
            for en,zh in texts:
                value=locale.t(zh,en)
                self.assertIsInstance(value,str,(en,code))
                if en.strip(): self.assertTrue(value.strip(),(en,code))
                self.assertEqual(FORMATS.findall(value),FORMATS.findall(en),(en,code))
                if code in ("en","fr","it","de","es"):
                    self.assertNotRegex(value,r"[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]",(en,code))
        self.assertTrue(locale.set("invalid"))
        self.assertEqual(locale.current(),"en")

    def test_auto_is_a_hub_preference_and_all_tabs_restore_in_the_new_locale(self):
        locale = self.lua.globals().locale
        tabs = {}
        self.assertEqual(locale.decodeChoice("de/de"), ("auto", "de"))
        self.assertEqual(locale.decodeChoice("ja/en"), ("en", "ja"))
        self.assertIsNone(locale.decodeChoice("invalid/en"))
        for code in CODES:
            locale.set(code)
            tabs[code] = [locale.t(zh,en) for zh,en in (("设置","Settings"),("批量合成","Batch synthesis"),
                                                        ("抓怪指引","Scouting guide"))]
        help_texts = set()
        for code in CODES:
            locale.set(code)
            menu = locale.hubOption(tabs[code][0])
            self.assertEqual(list(menu["values"].values()), ["auto", *CODES])
            self.assertEqual(menu.default, "auto")
            self.assertEqual(locale.decodeChoice(code), code)
            self.assertTrue(menu.names.auto)
            help_texts.add(menu.help)
            aliases = locale.tabAliases()
            for old in tabs.values():
                self.assertEqual([aliases[t] for t in old], tabs[code])
        self.assertEqual(len(help_texts), len(CODES))

    def test_legacy_migration_uses_the_same_settings_root_as_the_hub(self):
        self.lua.execute("""
            local first,second='ue4ss/Mods/ModHub/','Mods/ModHub/'
            local paths,files={},{}
            package.searchpath=function() return second..'Scripts/mh/store.lua' end
            io.open=function(path)
                if paths[path] then return {close=function() end} end
            end
            package.loaded['mh.store']={loadFile=function(path)
                if files[path] then return {values={language=files[path]}} end
            end}
            paths[first..'Scripts/main.lua'],paths[second..'Scripts/main.lua']=true,true
            files[first..'SynthesisAssist.settings.lua']='zh-Hans/fr'
            files[second..'settings/SynthesisAssist.lua']='en/es'
            assert(locale.savedChoice()=='fr')
            files[first..'settings/SynthesisAssist.lua']='ja/ja'
            assert(locale.savedChoice()=='auto')
            paths[first..'Scripts/main.lua']=nil
            assert(locale.savedChoice()=='es')
            paths[second..'Scripts/main.lua']=nil
            assert(locale.savedChoice()=='es')
        """)

    def test_stat_names_and_search_examples_match_the_localized_skill_catalog(self):
        locale = self.lua.globals().locale
        for code in CODES:
            locale.set(code)
            stats = self.lua.eval("require('talent_unlocks').labels[locale.current()]")
            peak = self.lua.eval("require('build_peak_text')()[1]")
            for i, key in enumerate(("atk", "def", "agi", "wis"), 3):
                self.assertEqual(peak[i], stats[key], (code, key))
            examples = (
                locale.t("搜索目标技能，例如「智力」", "Find a talent, e.g. Wisdom"),
                locale.t("搜索技能或系列，如「智力」或「HP4」", "Find a talent or line, e.g. Wisdom or HP4"),
            )
            for text in examples:
                self.assertIn(stats.wis.casefold(), text.casefold(), code)
            names = self.lua.eval("""(require('local_names_world')[locale.current()]
                or (locale.current()=='en' and require('local_names_en') or require('local_names'))).skills""")
            self.assertTrue(any(stats.wis.casefold() in t.casefold() for t in names.values()), code)

    def test_localized_guide_and_collected_descriptions_never_use_english_fallback(self):
        self.lua.execute("""
            local guide=require('workshop_guide')
            local labels=require('talent_unlocks').labels
            local traits=require('monster_traits_data').names
            local effects=require('monster_effects')
            local sites=require('scout_places').species
            local locations=require('scout_locations')
            local source=guide.model('preview').rows
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local function check(value,english,key)
                    assert(value and value:find('%S') and (code=='en' or value~=english),code..' '..key)
                end
                for i,row in ipairs(guide.model('preview').rows) do
                    for j,section in ipairs(row.sections) do
                        check(section.text,source[i].sections[j].text,row.id..'/'..j)
                    end
                end
                for key,entry in pairs(labels.en) do
                    if type(entry)=='table' then check(labels[code][key][2],entry[2],key) end
                end
                for id in pairs(traits.en) do
                    local value=effects.get(id,code)
                    assert(value~=effects.copy(code).unavailable,code..' '..id)
                    check(value,effects.get(id,'en'),id)
                end
                for species in pairs(sites) do
                    local results=locations.lookup(species,code)
                    for i,site in ipairs(locations.lookup(species,'en')) do
                        if site.how then check(results[i].how,site.how,species) end
                    end
                end
            end
        """)

    def test_build_hints_and_favorite_instructions_follow_the_game_language(self):
        self.lua.execute("""
            local hints=require('hover_panel')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local label=locale.t('收藏队伍','Star team')
                local help=locale.t('暂无收藏。选中队伍后点「收藏队伍」。','No favorites yet. Select a team and choose Star team.')
                assert(help:find(label,1,true),code)
                for _,key in ipairs({'facet_builds','facet_magic','facet_stars','buildTeamFavorite','buildTeamGuide'}) do
                    local screen=key=='facet_builds' and 'preview' or 'builds'
                    local hint=hints.resolve({screen=screen},key)
                    assert(hint and #hint.text>0,code..key)
                end
            end
        """)

    def test_build_editor_matches_monster_tab_and_localized_catalog(self):
        self.lua.execute("""
            local editor=require('build_view')
            local workshop=require('workshop_ui')
            local planner=require('build_planner')
            local tips=require('hover_actions')
            local world=require('local_names_world')
            local species,talent='スライム','かしこさアップ3'
            local raw={monsters={{id='one',kind=species,level=1,plus=3,size='S',personality='冷静',
                parents={species,'ナスビナーラ'},grandparents={species,'ナスビナーラ','からくりエッグ','ゾーマ'},
                skills={{id=talent,points=0}}}}}
            local builds={[3]={species=species,skills={talent}},[4]={species=species,skills={talent}}}
            local hints={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local names=world[code] or (code=='en' and require('local_names_en') or require('local_names'))
                local db={species={[species]={name=names.species[species],rank='G',innate=talent}},
                    skills={[talent]={name=names.skills[talent]}},maxPoints={[talent]=200}}
                local state={}
                local function page()
                    local m=workshop.workspace(editor.model(state,raw,db,{},builds,planner.report(builds,raw,db)))
                    local tab=m.subtabs[2]
                    assert(m.tabs[4].active and tab.active and tab.label==m.title,code)
                    return m
                end
                local m=page()
                local slot=m.rows[3]
                assert(not hints[m.description] and #m.description>0,code)
                hints[m.description]=true
                assert(tips.action('builds','builds')==m.description,code)
                assert(slot.cells[1].text==locale.t('已完成并锁定','Completed and protected'),code)
                assert(slot.cells[1].short==locale.t('已完成','Completed') and slot.sections[2].label==slot.cells[1].text,code)
                assert(m.rows[4].cells[1].text==locale.t('待扫描','Scan needed'),code)
                assert(slot.label:find(names.species[species],1,true),code)
                assert(slot.sections[1].talents[1].text==names.skills[talent],code)
                assert(slot.detailActions[1].label==locale.t('复制方案','Duplicate'),code)
                editor.action(state,'buildEdit',3,nil,builds,db)
                m=page()
                assert(m.rows[1].actions[1].label==locale.t('移除技能','Remove talent'),code)
                assert(m.buildHeader.slot==locale.t('制作 #%d','Build #%d'):format(3),code)
                editor.action(state,'buildChange',nil,nil,builds,db)
                m=page()
                assert(m.searchHint:find(locale.t('选择怪物','Choose monster'),1,true),code)
                assert(m.rows[1].sections[2].talents[1].text==names.skills[talent],code)
            end
        """)

    def test_guide_covers_individual_lineage_and_separate_training_in_each_language(self):
        self.lua.execute("""
            local guide=require('workshop_guide')
            local effects=require('monster_effects')
            local peak=require('build_peak_text')
            local seen={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local steps=guide.model('builds').rows[9].sections
                for _,hint in ipairs({locale.t('编辑方案','Edit build')..' → '..peak()[4],
                    effects.copy(code).title,'Lv.1','Lv.100'}) do
                    assert(steps[1].text:find(hint,1,true),code..' '..hint)
                end
                local criteria=steps[3].text
                assert(criteria:find('10/10',1,true) and criteria:find('+100',1,true),code)
                assert(not seen[criteria] and not criteria:find('%s',1,true),code)
                seen[criteria]=true
                if code=='zh-Hans' then
                    assert(criteria:find('自动加入喜爱') and criteria:find('性格书'))
                    assert(criteria:find('无需为此合成') and not criteria:find('只核对种类和技能'))
                end
            end
        """)

    def test_catalog_uses_selected_language_with_another_game_language(self):
        self.lua.execute("""
            local en=require('local_names_en')
            local zh=require('local_names')
            local world=require('local_names_world')
            StaticFindObject=function() end
            LoadAsset=function(path)
                local source=path:find('DT_MonsterSkill.DT_MonsterSkill',1,true) and en.skills or
                    (path:find('DT_MonsterKind.DT_MonsterKind',1,true) and en.species)
                if source then return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    for id in pairs(source) do visit(id,{id=id,name_for_display=id,rank='G',skill='None'}) end
                end} end
            end
            package.loaded.roster={skillCaps=function() return {},nil,{},{} end}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local expected=world[code] or (code=='en' and en or zh)
                local db=require('catalog').load()
                assert(db.counts.skillNames==318 and db.counts.kindNames==580,code)
                for k,v in pairs(expected.skills) do assert(db.skills[k].name==v,code..k) end
                for k,v in pairs(expected.species) do assert(db.species[k].name==v,code..k) end
            end
        """)
