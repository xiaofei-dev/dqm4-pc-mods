import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class CatalogNameTests(unittest.TestCase):
    def test_shared_talent_stem_checks_owners_and_never_reuses_a_claimed_name(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require('synth_locale')
            local catalog=require('catalog')
            local en,world=require('local_names_en'),require('local_names_world')
            local base,other,id='サージタウス','ケイローン','サージタウス２'
            local owner,full,dict
            package.loaded.roster={skillCaps=function() return {[id]=200,[base]=200},nil,{},{} end}
            StaticFindObject=function() end
            LoadAsset=function(path)
                if path:find('DT_MonsterKindName',1,true) then return end
                return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    if path:find('DT_MonsterKind.',1,true) then
                        visit(base,{id=base,name_for_display=base,rank='S',skill=base})
                        if owner then visit(owner,{id=owner,name_for_display=other,rank='X',skill=id}) end
                    elseif path:find('DT_MonsterSkillName',1,true) then
                        visit(id,{id=id,name_for_display=dict.skills[base]})
                    else
                        visit(base,{id=base,name_for_display=base})
                        visit(id,{id=id,name_for_display=dict.skills[base]})
                        if full then
                            for key in pairs(en.skills) do
                                if key~=other and key~=base then visit(key,{id=key,name_for_display=key}) end
                            end
                        end
                    end
                end}
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                dict=world[code] or (code=='en' and en or require('local_names'))
                local function check()
                    local db=catalog.load()
                    assert(db.skills[base].name==dict.skills[base] and db.skills[id].name==dict.skills[other],code)
                    assert(db.skills[id].catalogId==other and not db.skills[other] and db.maxPoints[id]==200)
                    assert(#db.unmatchedSkills==0 and db.counts.skillNames==db.counts.skills)
                end
                full=false
                owner=other
                check()
                owner='ボス_'..other
                local partial=catalog.load()
                assert(partial.unmatchedSkills[1]==id and partial.skills[id].name==id,code)
                owner=nil
                full=true
                check()
            end
        """)

    def test_form_talents_have_localized_names_and_keep_native_ids(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require('synth_locale')
            local catalog=require('catalog')
            local en,world=require('local_names_en'),require('local_names_world')
            local ids={['凶座長グルゴーマ']='グルゴーマ２',['真邪黒鳥テペル']='邪黒鳥テペル２',
                ['サージタウス']='サージタウス２',['かしこさアップ2']='かしこさアップ２'}
            local caps={}
            for _,id in pairs(ids) do caps[id]=200 end
            package.loaded.roster={skillCaps=function() return caps,nil,{},{} end}
            StaticFindObject=function() end
            LoadAsset=function(path)
                local kind=path:find('DT_MonsterKind.',1,true)
                if not kind and not path:find('DT_MonsterSkill',1,true) then return end
                return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    if kind then
                        visit('グルゴーマ_変身後',{id='グルゴーマ_変身後',name_for_display='',
                            rank='S',skill='グルゴーマ２'})
                    else
                        for key in pairs(en.skills) do
                            local id=ids[key] or key
                            visit(id,{id=id,name_for_display=id})
                        end
                    end
                end}
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local dict=world[code] or (code=='en' and en or require('local_names'))
                local db=catalog.load()
                assert(#db.unmatchedSkills==0 and db.counts.skillNames==318,code)
                assert(db.species['グルゴーマ_変身後'].innate=='グルゴーマ２')
                for key,id in pairs(ids) do
                    local label=db.skills[id].name:gsub('２','2')
                    assert(label==dict.skills[key] and db.maxPoints[id]==200,code..id)
                    assert(db.skills[key]==nil)
                end
                assert(db.skills['グルゴーマ'].name==dict.skills['グルゴーマ'])
                assert(db.skills['邪黒鳥テペル'].name==dict.skills['邪黒鳥テペル'])
            end
        """)

    def test_unverified_form_names_require_an_unambiguous_match(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            require('synth_locale').set('zh-Hans')
            local catalog=require('catalog')
            local id='邪黒鳥テペル２'
            local owner='ボス_愁嘆の魔巣_邪黒鳥テペル'
            StaticFindObject=function() end
            package.loaded.roster={skillCaps=function() return {},nil,{},{} end}
            LoadAsset=function(path)
                if path:find('Name',1,true) then return end
                return {IsValid=function() return true end,ForEachRow=function(_,visit)
                    if path:find('DT_MonsterKind.',1,true) then
                        visit(owner,{id=owner,name_for_display='邪黒鳥テペル',rank='S',skill=id})
                    else
                        visit(id,{id=id,name_for_display=id})
                    end
                end}
            end
            local db=catalog.load()
            assert(db.skills[id].name==id and db.unmatchedSkills[1]==id)
            owner='邪黒鳥テペル'
            db=catalog.load()
            assert(db.skills[id].name=='邪黑鸟提佩尔' and #db.unmatchedSkills==0)
            owner='真邪黒鳥テペル'
            db=catalog.load()
            assert(db.skills[id].name=='真邪黑鸟提佩尔' and #db.unmatchedSkills==0)
        """)

    def test_malformed_native_labels_fall_back_without_changing_ids_or_nicknames(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            local locale=require('synth_locale')
            local catalog=require('catalog')
            local dictionaries=require('local_names_world')
            local skill,kind='HPアップ4','スライム'
            local broken
            StaticFindObject=function() end
            LoadAsset=function(path)
                local id=path:find('DT_MonsterSkill',1,true) and skill or kind
                return {IsValid=function() return true end,ForEachRow=function(_,fn)
                    fn(id,{id=id,name_for_display=broken,rank='G',skill=skill})
                end}
            end
            package.loaded.roster={skillCaps=function() return {[skill]=200},nil,{},{} end}
            local option=locale.option('settings')
            assert(option.global and option.default=='en' and #option.values==9)
            for _,code in ipairs(option.values) do
                locale.set(code)
                local names=dictionaries[code] or require(code=='en' and 'local_names_en' or 'local_names')
                for _,bad in ipairs({'HP\255','HP\u{fffd}','智\0力','Name\nNewline'}) do
                    broken=bad
                    local db=catalog.load()
                    assert(db.skills[skill].name==names.skills[skill],code)
                    assert(db.species[kind].name==names.species[kind] and db.species[kind].innate==skill)
                    local parent={nickname=bad,kind=kind}
                    assert(locale.monsterName(parent,'Fallback')=='Fallback' and parent.nickname==bad)
                end
                assert(locale.monsterName({nickname='龍の花'},'Fallback')=='龍の花')
            end
        """)

    def test_default_english_and_explicit_language_for_full_catalog(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local engine='/Script/Engine.Default__KismetInternationalizationLibrary'
        local mockedCulture='en-US'
        local library={GetCurrentLanguage=function() return {ToString=function() return mockedCulture end} end}
        StaticFindObject=function(path) if path==engine then return library end end
        local locale=require('synth_locale')
        assert(locale.current()=='en' and locale.t('甲','English')=='English')
        local names=require('local_names_en')
        local function tableOf(fn) return {IsValid=function() return true end,ForEachRow=fn} end
        LoadAsset=function(path)
            local source=path:find('DT_MonsterSkill.DT_MonsterSkill',1,true) and names.skills or
                (path:find('DT_MonsterKind.DT_MonsterKind',1,true) and names.species)
            if source then return tableOf(function(_,visit)
                for id in pairs(source) do visit(id,{id=id,name_for_display=id,rank='G',skill='None'}) end
            end) end
            if path:find('/L10N/en/',1,true) and path:find('DT_MonsterSkillName',1,true) then
                return tableOf(function(_,visit)
                    visit('HPアップ4',{id='HPアップ4',name_for_display='HP Booster IV (runtime)'})
                end)
            end
        end
        package.loaded.roster={skillCaps=function() return {},nil,{},{} end}
        local db=require('catalog').load()
        assert(db.counts.skillNames==318 and db.counts.kindNames==580)
        assert(db.skills['HPアップ4'].name=='HP Booster IV (runtime)')
        assert(db.skills['かしこさアップ3'].name=='Wisdom Booster III')
        assert(db.species['スライム'].name=='Slime')
        assert(require('endgame_skills').recommended('opaque','Wisdom Booster IV')==14)
        package.loaded.synth_locale=nil
        library.GetCurrentLanguage=nil
        library.GetCurrentCulture=function() return 'zh-Hans' end
        assert(require('synth_locale').current()=='en')
        assert(require('synth_locale').set('zh-Hans'))
        assert(require('synth_locale').current()=='zh-Hans')
        """)

    def test_presentation_uses_game_localization_and_preserves_planner_ids(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        require('synth_locale').set('zh-Hans')
        local jp='/Game/DataTable/Parameter/Monster/MonsterKind/DT_Monster'
        local loc='/DataTable/Localization/PartOfSpeech/DT_Monster'
        local skill='攻撃力アップ４'
        local sources={
            [jp..'Kind.DT_MonsterKind']={{id='スライム',name_for_display='スライム',rank='G',skill=skill}},
            [jp..'Skill.DT_MonsterSkill']={{id=skill,name_for_display=skill},
                {id='HPアップ４',name_for_display='ＨＰアップ４'},
                {id='グランスペルSP',name_for_display='グランスペルSP'},
                {id='けんごうSP',name_for_display='Already localized'},
                {id='runtime_internal',name_for_display='じこぎせい'},
                {id='水ガード',name_for_display='みずガード'},
                {id='plain',name_for_display='Plain'}},
            ['/Game'..loc..'SkillName.DT_MonsterSkillName']={{id=skill,name_for_display='攻击力提升４'},
                {id='plain',name_for_display='默认译名'}, {id='runtime_internal',name_for_display='じこぎせい'}},
            ['/Game/L10N/zh-Hans'..loc..'SkillName.DT_MonsterSkillName']={{id='plain',name_for_display='游戏名称'}},
            ['/Game/L10N/zh-Hans'..loc..'KindName.DT_MonsterKindName']={{id='スライム',name_for_display='史莱姆'}}
        }
        StaticFindObject=function() end
        LoadAsset=function(path)
            local rows=sources[path]
            if not rows then error('not mounted') end
            return {IsValid=function() return true end,ForEachRow=function(_,f)
                for _,r in ipairs(rows) do f(r.id,r) end
            end}
        end
        package.loaded.roster={skillCaps=function() return {[skill]=200},nil,{},{} end}
        local db=require('catalog').load()
        assert(db.species['スライム'].name=='史莱姆' and db.species['スライム'].innate==skill)
        assert(db.skills[skill].name=='攻击力提升４' and db.maxPoints[skill]==200)
        assert(db.skills['HPアップ４'].name=='HP提升4' and db.skills['グランスペルSP'].name=='伟大咒文SP')
        assert(db.skills['けんごうSP'].name=='剑豪SP' and db.skills.plain.name=='游戏名称')
        assert(db.skills.runtime_internal.name=='自我牺牲' and db.skills['水ガード'].name=='水之防护')
        assert(db.counts.skillNames==7 and db.counts.kindNames==1 and db.counts.fallbackSkills==5)
        """)

    def test_all_verified_skills_resolve_with_no_localized_assets(self):
        scripts=SYNTH_SCRIPTS
        vm=LuaRuntime()
        vm.globals().scripts=scripts.as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        require('synth_locale').set('zh-Hans')
        local names=require('local_names')
        StaticFindObject=function() end
        LoadAsset=function(path)
            local source=path:find('DT_MonsterSkill.DT_MonsterSkill',1,true) and names.skills or
                (path:find('DT_MonsterKind.DT_MonsterKind',1,true) and names.species)
            if not source then return nil end
            return {IsValid=function() return true end, ForEachRow=function(_,visit)
                for id in pairs(source) do visit(id,{id=id,name_for_display=id,rank='G',skill='None'}) end
            end}
        end
        package.loaded.roster={skillCaps=function() return {},nil,{},{} end}
        local db=require('catalog').load()
        assert(db.counts.skillNames==318 and db.counts.kindNames==580)
        assert(#db.unmatchedSkills==0 and #db.unmatchedKinds==0)
        for id,zh in pairs(names.skills) do assert(db.skills[id].name==zh,id) end
        for id,zh in pairs(names.species) do assert(db.species[id].name==zh,id) end
        assert(db.species['竜王'].name=='极龙王' and db.species['りゅうおう'].name=='龙王')
        """)

if __name__=="__main__":
    unittest.main()
