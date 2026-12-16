"""Offline checks for mixed game/mod languages and native status messages."""
import os
import subprocess
import sys
from unittest import TestCase, skipUnless
from mod_paths import MODS, SYNTH_SCRIPTS as SCRIPTS
from lupa.lua54 import LuaRuntime



class ReleaseLanguageTests(TestCase):
    def test_game_pace_and_minimap_languages(self):
        command = [sys.executable, "-B", str(MODS.parent / "tools/check_hub_languages.py"),
                   str(MODS / "GamePace"), str(MODS / "MinimapExplorer")]
        hub = os.environ.get("DQM4_HUB_SCRIPTS")
        if hub:
            command.extend(["--hub-scripts", hub])
        run = subprocess.run(command, capture_output=True, text=True, encoding="utf8", errors="replace")
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)

    @skipUnless(os.environ.get("DQM4_HUB_SCRIPTS"), "requires the Mod Hub registry fixture")
    def test_saved_manual_language_and_game_changes_with_real_hub(self):
        checker = SCRIPTS.parents[2] / "tools/check_synthesis_hub.py"
        run = subprocess.run([sys.executable, "-B", str(checker), "--synth-scripts", str(SCRIPTS),
                              "--hub-scripts", os.environ["DQM4_HUB_SCRIPTS"]],
                             capture_output=True, text=True, encoding="utf8", errors="replace")
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)

    def test_all_catalogs_cover_the_same_species_and_talents(self):
        vm = LuaRuntime()
        vm.globals().path = SCRIPTS.as_posix()
        vm.execute("""
            package.path=path..'/?.lua;'..package.path
            local en=require('local_names_en')
            local world=require('local_names_world')
            for _,code in ipairs(require('synth_locale').option('').values) do
                local localized=world[code] or (code=='en' and en or require('local_names'))
                for group,expected in pairs({skills=318,species=580}) do
                    local count=0
                    for id in pairs(en[group]) do
                        local name=localized[group][id]
                        assert(type(name)=='string' and name:find('%S'),code..'/'..id)
                        count=count+1
                    end
                    assert(count==expected,group)
                    for id in pairs(localized[group]) do assert(en[group][id],id) end
                end
            end
        """)

    def test_mixed_language_name_tables_with_opaque_game_ids(self):
        vm=LuaRuntime()
        vm.globals().path=SCRIPTS.as_posix()
        vm.execute("""
            package.path=path..'/?.lua;'..package.path
            local en=require('local_names_en')
            local de=require('local_names_world').de
            local locale=require('synth_locale')
            StaticFindObject=function() end
            package.loaded.roster={skillCaps=function() return {},nil,{},{} end}
            LoadAsset=function(path)
                local rows
                if path:find('DT_MonsterSkill.DT_MonsterSkill',1,true) then
                    rows={{id='opaque',name_for_display=de.skills['かしこさアップ3']}}
                elseif path:find('DT_MonsterKind.DT_MonsterKind',1,true) then
                    rows={{id='opaque',name_for_display=de.species['スライム'],rank='G',skill='opaque'}}
                elseif path:find('DT_MonsterSkillName',1,true) then
                    rows={{id='opaque',name_for_display=de.skills['かしこさアップ3']}}
                elseif path:find('DT_MonsterKindName',1,true) then
                    rows={{id='opaque',name_for_display=de.species['スライム']}}
                end
                if rows then return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    for _,r in ipairs(rows) do visit(r.id,r) end
                end} end
            end
            local names=require('local_names_world')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local expected=names[code] or (code=='en' and en or require('local_names'))
                local db=require('catalog').load()
                assert(db.skills.opaque.name==expected.skills['かしこさアップ3'],code)
                assert(db.species.opaque.name==expected.species['スライム'],code)
                assert(db.species.opaque.innate=='opaque' and db.skills['かしこさアップ3']==nil)
            end
        """)

    def test_native_failure_categories_and_full_string_formatting(self):
        vm=LuaRuntime()
        vm.globals().path=SCRIPTS.as_posix()
        vm.execute("""
            package.path=path..'/?.lua;'..package.path
            local l=require('synth_locale')
            local tr=require('synth_translations')
            local f=require('native_feedback')
            print=function() end
            local reports={}
            for _,code in ipairs(l.option('').values) do
                l.set(code)
                local restored=f.report('allocation failed; original points restored','points')
                local partial=f.report('allocation interrupted; inspect both parents before continuing','points')
                assert(restored~=partial and not reports[restored],code)
                reports[restored]=true
                local unknown=f.report('a diagnostic mentioning C:/example/file.dll','load')
                assert(unknown and not unknown:find('file.dll',1,true))
                assert(f.report('submission result unknown; stop batch','room')~=partial)
            end
            -- Execute the game's Lua 5.4 formatter on every translated template.
            for en,row in pairs(tr) do
                assert(#row==6,'Missing locale for '..en)
                local args={}
                for spec in en:gmatch('%%[+0-9.]*([dsif])') do
                    args[#args+1]=spec=='s' and 'Slime' or 17
                end
                for _,value in ipairs(row) do
                    local ok,formatted=pcall(string.format,value,table.unpack(args))
                    assert(ok and type(formatted)=='string',en..' / '..value)
                end
            end
        """)
