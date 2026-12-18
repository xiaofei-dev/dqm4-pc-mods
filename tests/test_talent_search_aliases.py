"""The shared talent picker and build editor find the requested booster tier."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class TalentSearchAliases(unittest.TestCase):
    def test_exact_tier_in_all_catalogue_languages(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require('synth_locale')
            local panel=require('mouse_panel')
            local builds=require('build_view')
            local goals=require('goal_view')
            local names=require('local_names_world')
            names.en=require('local_names_en')
            names['zh-Hans']=require('local_names')
            local stems={'HP','MP','攻撃力','守備力','すばやさ','かしこさ'}
            local raw={monsters={}}
            for _,lang in ipairs({'en','fr','it','de','es','zh-Hans','zh-Hant','ja','ko'}) do
                locale.set(lang)
                local statNames=require('build_peak_text')()[1]
                local items={}
                local db={species={s={name='Slime',rank='G'}},skills={},maxPoints={}}
                local index={caps=db.maxPoints,recipes={nextSkills={},special={}}}
                local policy={configuredThresholds={},family={},families={}}
                for _,stem in ipairs(stems) do
                    local final=stem..'アップ4'
                    policy.families[final]={}
                    policy.configuredThresholds[final]=2
                    for tier=1,4 do
                        local id=stem..'アップ'..tier
                        local title=assert(names[lang].skills[id])
                        db.skills[id]={name=title}
                        db.maxPoints[id]=100
                        items[#items+1]={id=id,name=title}
                        policy.family[id]=final
                        policy.families[final][tier]=id
                    end
                end
                local picker=goals.reserves(items,raw,db,index,policy)
                local build=builds.model({slot=1,draft={species='s',skills={}}},raw,db,index,{})
                for _,model in ipairs({picker,build}) do
                    local state=panel.bind(nil,model,function() end)
                    local function check(query,id)
                        panel.filter(state,query)
                        local matches=panel.page(state)
                        assert(#matches==1 and matches[1].id==id,lang..' '..model.screen..' '..query)
                        if model==picker then assert(matches[1].shared and matches[1].quota==2) end
                    end
                    for i,stem in ipairs(stems) do
                        for tier=1,4 do check(statNames[i]..tier,stem..'アップ'..tier) end
                    end
                    check('ｈｐ４','HPアップ4')
                    check('mp3','MPアップ3')
                    if lang=='en' then check('Wisdom Booster 3','かしこさアップ3') end
                end
            end
        """)
