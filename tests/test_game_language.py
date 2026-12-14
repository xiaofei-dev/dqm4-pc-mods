"""Exercise the shipped text-language adapter at the boundary with UE4SS."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class GameLanguageTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            adapter=require('game_language')
            function expose(value)
                StaticFindObject=function(path)
                    assert(path=='/Script/Engine.Default__KismetInternationalizationLibrary')
                    return {IsValid=function() return true end, GetCurrentLanguage=function() return value end}
                end
            end
        """)

    def test_game_language_tags_fstrings_and_regional_variants(self):
        self.lua.execute("""
            for _,tag in ipairs({'ja','en','fr','it','de','es','zh-Hant','zh-Hans','ko'}) do
                expose(tag)
                assert(adapter.current()==tag,tag)
                expose({ToString=function() return tag end})
                assert(adapter.current()==tag,tag)
            end
            for tag,expected in pairs({
                ['es-419']='es',['fr-CA']='fr',['en_US']='en',['ja-JP']='ja',
                ['zh-CN']='zh-Hans',['zh-SG']='zh-Hans',['zh_TW']='zh-Hant',
                ['zh-HK']='zh-Hant',['zh-MO']='zh-Hant',['ZH_HANT_CN']='zh-Hant',
                ['zh-Hans-TW']='zh-Hans',
            }) do
                expose(tag)
                assert(adapter.current()==expected,tag)
            end
        """)

    def test_library_and_text_can_disappear_and_recover_without_guessing(self):
        self.lua.execute("""
            assert(adapter.current()==nil)
            expose('de')
            assert(adapter.current()=='de')
            StaticFindObject=function() error('engine not initialized') end
            assert(adapter.current()==nil)
            StaticFindObject=function() return {IsValid=function() return false end} end
            assert(adapter.current()==nil)
            StaticFindObject=function() return {IsValid=function() return true end,
                GetCurrentLanguage=function() error('text service unavailable') end} end
            assert(adapter.current()==nil)
            expose({ToString=function() error('stale FString') end})
            assert(adapter.current()==nil)
            expose(nil)
            assert(adapter.current()==nil)
            for _,tag in ipairs({'','zh','pt-BR','en--US','zh-Hans-','zh-ZZ'}) do
                expose(tag)
                assert(adapter.current()==nil,tag)
            end
            expose('zh-Hant')
            assert(adapter.current()=='zh-Hant')
        """)

    def test_startup_requires_a_displayed_title_widget_or_active_field_pawn(self):
        self.lua.execute("""
            local function object(fields)
                fields=fields or {}
                fields.IsValid=function() return true end
                return fields
            end
            local viewport, pawn, movement = object(), nil, object()
            local gameplay=object({GetPlayerPawn=function(_,world,index)
                assert(world==viewport and index==0)
                return pawn
            end})
            package.loaded.UEHelpers={
                GetGameViewportClient=function() return viewport end,
                GetGameplayStatics=function() return gameplay end,
            }
            local mounted,template,visible,opacity,onScreen,width=false,false,true,1,false,0
            local widget=object({
                HasAnyFlags=function(_,flags) assert(flags==0x30); return template end,
                IsVisible=function() return visible end,
                GetRenderOpacity=function() return opacity end,
                IsInViewport=function() return onScreen end,
                GetCachedGeometry=function() return {X=width,Y=700} end,
            })
            local title=object()
            local widgets=object({GetAllWidgetsOfClass=function(_,world,out,cls,topLevelOnly)
                assert(world==viewport and not topLevelOnly)
                if mounted and cls==title then out[1]={get=function() return widget end} end
            end})
            local slate=object({GetLocalSize=function(_,geometry) return geometry end})
            local classes={
                ['/Script/Blossom.UITitleScreenWidget']=title,
                ['/Script/Blossom.FieldPlayerMovementComponent']=object(),
                ['/Script/UMG.Default__WidgetBlueprintLibrary']=widgets,
                ['/Script/UMG.Default__SlateBlueprintLibrary']=slate,
            }
            StaticFindObject=function(path) return classes[path] end
            assert(not adapter.ready(),'Loaded title class without a displayed instance')
            mounted=true
            assert(not adapter.ready(),'Detached widget without layout')
            onScreen=true; template=true
            assert(not adapter.ready(),'Widget template cannot establish a displayed menu')
            template=false; visible=false
            assert(not adapter.ready(),'Hidden title widget')
            visible=true; opacity=0
            assert(not adapter.ready(),'Transparent title widget')
            opacity=1
            assert(adapter.ready(),'Visible title screen in viewport')
            onScreen=false; width=1024
            assert(adapter.ready(),'Visible title widget nested in a laid-out screen')
            mounted=false
            local worldName='PL_Title'
            local world=object({GetFName=function() return {ToString=function() return worldName end} end})
            pawn=object({GetWorld=function() return world end,GetComponentByClass=function(_,cls)
                assert(cls==classes['/Script/Blossom.FieldPlayerMovementComponent'])
                return movement
            end})
            assert(not adapter.ready(),'Title display pawn before the title widget is visible')
            worldName='L_Startup'
            assert(not adapter.ready(),'Startup display pawn')
            worldName='L_Field'
            assert(adapter.ready(),'Loaded into the field without opening title UI')
            worldName='PL_wm04_area'
            assert(adapter.ready(),'Loaded into an area of the world map')
            viewport=nil
            assert(not adapter.ready(),'Stale pawn without a viewport')
        """)
