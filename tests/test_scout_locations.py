"""Offline field advice must match catalogue identities, not bestiary row numbers."""
from unittest import TestCase
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ScoutLocationTests(TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            lookup=require('scout_locations').lookup
            places=require('scout_places')
        """)

    def test_all_sites_match_real_species_and_support_every_game_language(self):
        self.vm.execute("""
            local kinds={}
            for _,s in pairs(require('species_recipes').species) do kinds[s[1]]=true end
            local seen,sites=0,0
            for id,records in pairs(places.species) do
                assert(kinds[id],id)
                seen=seen+1
                sites=sites+#records
                for _,code in ipairs(require('synth_locale').option('').values) do
                    local results=lookup(id,code)
                    assert(#results==#records and #results>0 and #results<=2)
                    for i,entry in ipairs(results) do
                        assert(entry.region~='' and utf8.len(entry.region)>0)
                        assert(entry.area~='' and utf8.len(entry.area)>0)
                        assert(entry.period=='both' or entry.period=='day' or entry.period=='night')
                        if records[i][3] then
                            assert(entry.how and utf8.len(entry.how)>0 and not entry.how:find('%s',1,true))
                        end
                        if records[i][4] then assert(kinds[records[i][4]]) end
                    end
                end
            end
            assert(seen==205 and sites==284)
        """)

    def test_landmark_timing_interaction_and_allies(self):
        self.vm.execute("""
            local s=lookup('セルゲイナス','zh-Hans')[1]
            assert(s.region=='魔界' and s.area=='愁叹魔巢·15楼' and s.period=='both')
            assert(lookup('セルゲイナス','en')[1].area=="Lament's Roost, Level 15")
            local ice=lookup('ばくだんいわ','zh-Hans')
            assert(ice[1].area=='坚冻冰河' and ice[1].how=='调查冰块')
            assert(ice[2].area=='豪雪岳' and ice[2].how=='调查雪人')
            assert(lookup('ひょうがまじん','ja')[1].period=='night')
            assert(lookup('リザードマン','ja')[1].period=='day')
            assert(lookup('スライム','zh-Hans')[1].how:find('吐砂袋',1,true))
            assert(lookup('メタルスライム','zh-Hans')[1].how:find('原木地区',1,true))
            assert(lookup('グリズリー','zh-Hans')[1].how:find('强敌',1,true))
        """)

    def test_no_guess_for_unlisted_or_high_rank_materials(self):
        self.vm.execute("""
            for _,id in ipairs({'サージタウス','キラーマジンガ','キラーマシン','unknown','',334}) do
                assert(#lookup(id,'zh-Hans')==0)
            end
            local first=lookup('セルゲイナス','zh-Hans')
            first[1].area='bad'
            assert(lookup('セルゲイナス','zh-Hans')[1].area=='愁叹魔巢·15楼')
            assert(lookup('セルゲイナス','?')[1].area==lookup('セルゲイナス','en')[1].area)
        """)
