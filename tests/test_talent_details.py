"""Offline verification of every SP node and the live-to-offline talent join."""
from unittest import TestCase

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS as SCRIPTS


class TalentDetailTests(TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().path = SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=path..'/?.lua;'..package.path
            locale=require('synth_locale')
            details=require('talent_details')
            locale.set('zh-Hans')
        """)

    def test_all_languages_and_all_unlocks_without_engine_calls(self):
        self.lua.execute("""
            assert(not package.loaded.talent_unlocks)
            local world=require('local_names_world')
            local en=require('local_names_en')
            local zh=require('local_names')
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local names=world[code] or (code=='en' and en or zh)
                local count, nodes = 0, {ability=0, trait=0, stat=0}
                for id,name in pairs(names.skills) do
                    local result=assert(details.get({},id),code..'/'..id)
                    assert(result.name==name and #result.rows>=7 and #result.rows<=10,code..'/'..id)
                    local last=0
                    for _,row in ipairs(result.rows) do
                        assert(row.sp>last and row.sp<=200,code..'/'..id..'/'..row.sp)
                        for _,v in ipairs({row.name,row.description}) do
                            assert(v:find('%S') and utf8.len(v) and not v:find('[%c]'))
                        end
                        last=row.sp
                        nodes[row.kind]=nodes[row.kind]+1
                    end
                    count=count+1
                end
                assert(count==318 and nodes.ability==2155 and nodes.trait==180 and nodes.stat==555)
            end
        """)

    def test_examples_defence_sorcery_and_iron_wall(self):
        self.lua.execute("""
            local def=details.get({},'守備力アップ３')
            assert(def.name=='防御力提升3')
            assert(def.rows[1].name=='防御力 +16' and def.rows[9].description=='累计 防御力 +160')
            assert(def.rows[8].description=='累计 最大HP +32')
            assert(def.rows[10].sp==200 and def.rows[10].kind=='trait')
            assert(def.rows[10].description:find('+25',1,true))
            local iron=details.get({},'铁壁')
            assert(#iron.rows==8 and iron.rows[6].name=='大防御')
            assert(iron.rows[6].description:find('1/10',1,true))
            assert(iron.rows[8].sp==100 and iron.rows[8].name=='替身')
            local sorcery=details.get({},'妖术师')
            assert(sorcery.rows[9].name=='扎奥里库' and sorcery.rows[9].sp==120)
            assert(sorcery.rows[9].description:find('复活 100%',1,true))
            local guard=details.get({},'封印防护')
            assert(guard.rows[5].name=='封印防护大' and guard.rows[5].description:find('+25',1,true))
            assert(guard.rows[8].name=='MP自动恢复')
            assert(#details.get({},'诅咒').rows==9)
        """)

    def test_resolved_forms_mixed_languages_changes_and_unknown_ids(self):
        self.lua.execute("""
            local form='グルゴーマ２'
            local db={skills={
                [form]={name='古尔格玛'},
                opaque={name='Strong Speller'},
                known={name='custom label',catalogId='ソーサラー'}
            },maxPoints={known=150}}
            assert(not details.get(db,form))
            db.skills[form].catalogId='凶座長グルゴーマ'
            assert(details.get(db,form).name=='凶团长古尔格玛')
            assert(details.get(db,'opaque').name=='妖术师')
            local previous=details.get(db,'known')
            previous.rows[1].name='changed'
            assert(details.get(db,'known').rows[1].name=='巴依奇尔托')
            locale.set('en')
            assert(details.get(db,'known').name=='Strong Speller')
            assert(db.skills.known.name=='custom label' and db.maxPoints.known==150)
            db.maxPoints.known=200
            assert(not details.get(db,'known'))
            assert(not details.get(db,nil) and not details.get(db,'') and not details.get(db,'unknown'))
        """)
