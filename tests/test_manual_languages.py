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
        texts = {}
        for path in SCRIPTS.glob("*.lua"):
            if path.name == "synth_translations.lua": continue
            for zh, en in CALL.findall(path.read_text("utf-8")):
                texts[json.loads(en)] = json.loads(zh)
        table = self.lua.eval("require('synth_translations')")
        if isinstance(table,tuple): table=table[0]
        missing=sorted(en for en in texts if table[en] is None)
        self.assertEqual(missing,[])
        traditional = self.lua.eval("package.loaded.synth_traditional")
        self.assertEqual(set(texts.values()) - set(traditional.keys()), set())
        for code in CODES:
            locale.set(code)
            self.assertEqual(locale.current(),code)
            self.assertTrue(locale.option("Settings")["names"][code])
            for en,zh in texts.items():
                value=locale.t(zh,en)
                self.assertIsInstance(value,str,(en,code))
                if en.strip(): self.assertTrue(value.strip(),(en,code))
                self.assertEqual(FORMATS.findall(value),FORMATS.findall(en),(en,code))
        self.assertTrue(locale.set("invalid"))
        self.assertEqual(locale.current(),"en")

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
