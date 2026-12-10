import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RoomViewTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.install_room(self.lua)

    @staticmethod
    def install_room(lua):
        lua.globals().mods = (SYNTH_SCRIPTS/"?.lua").as_posix()
        lua.execute("""
            package.path = mods .. ';' .. package.path
            R = require('room_view')
            local nextId = 0
            function obj()
                nextId = nextId+1
                return { id=nextId, IsValid=function(s) return not s.dead end,
                    GetAddress=function(s) return s.id end, HasAnyFlags=function(s) return s.cdo==true end,
                    GetWorld=function(s) return s.world end }
            end
            local classes = {}
            function StaticFindObject(path)
                if not classes[path] then classes[path]=obj(); classes[path].path=path end
                return classes[path]
            end
            things,found,queries,scans = {},{},{},0
            function FindAllOf(n) queries[#queries+1]=n; return things[n] end
            local lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
            function lib:GetAllWidgetsOfClass(pc,out,cl,top)
                scans=scans+1
                assert(cl.path=='/Script/UMG.UserWidget' and not top)
                for _,v in ipairs(found) do out[#out+1]={get=function() return v end} end
            end
            local gs=StaticFindObject('/Script/Engine.Default__GameplayStatics')
            function gs:GetGameInstance(o) return o.world.instance end
            gm,localWorld,subWorld,pc = obj(),obj(),obj(),obj()
            localWorld.instance,subWorld.instance,pc.world = gm,gm,localWorld
            function widget(name)
                local w=obj()
                w.world,w.name,w.open=subWorld,name,true
                w.GetClass=function(s) return {GetFName=function() return s.name end} end
                w.IsVisible=function(s) return not s.hidden end
                w.IsInViewport=function(s) return s.open end
                w.GetRenderOpacity=function(s) return 1 end
                w.IsA=function(s,c) return c.path=='/Script/UMG.UserWidget' end
                w.GetParent=function(s) return s.parent end
                w.GetOuter=function() return nil end
                w.GetOwningPlayer=function(s) return s.owner end
                w.GetOwningLocalPlayer=function() return nil end
                return w
            end
            w=widget('W_MonsterMating_SelectParentAndChild_C')
            root,owner,level=obj(),obj(),obj()
            owner._widget={obj=w};root._select_parent_and_child=owner;level._monster_mating=root
            level.world=subWorld
        """)

    def test_hotkeys_never_walk_all_user_widgets_in_an_unrelated_or_hidden_room(self):
        self.lua.execute("""
            -- A full traversal would even find this unrelated parent widget.
            found={widget(w.name)}
            assert(not R.resolveOpen(nil,false,true))
            pc.dead=true
            assert(not R.resolveOpen(pc,false,true) and #queries==0)
            pc.dead=nil
            assert(not R.resolveOpen(pc,false,true))
            things.LevelMonsterMating={level}
            w.hidden=true
            assert(not R.resolveOpen(pc,false,true))
            w.hidden=false; w.open=false
            assert(not R.resolveOpen(pc,true,true))
            assert(scans==0,'shortcut enumerated UserWidget')
        """)

    def test_hotkey_read_only_lookup_requires_owned_visible_parent_and_never_grants_pad_control(self):
        for class_name in ("W_MonsterMating_SelectParentAndChild_C", "UIMonsterMating_SelectParentAndChildWidget"):
            with self.subTest(class_name=class_name):
                self.lua.globals().className = class_name
                self.lua.execute("""
                    R.reset(); things={[className]={w}}
                    w.owner=obj()
                    assert(not R.resolveOpen(pc,false,true))
                    w.owner=pc; w.open=false
                    assert(not R.resolveOpen(pc,false,true))
                    w.open=true
                    local view,page=R.resolveOpen(pc,false,true)
                    assert(view and page.stage=='parents_and_child' and not R.canAct(view))
                    assert(not R.resolveOpen(pc,true,true),'cached read-only page was used by gamepad')
                    assert(scans==0)
                """)

    def test_stale_read_only_preview_does_not_block_a_fresh_native_room(self):
        self.lua.execute("""
            things={[w.name]={w}}
            local preview=assert(R.resolveOpen(pc,false,true))
            assert(not R.canAct(preview))
            w.open=false
            owner._widget.obj=widget(w.name)
            things.LevelMonsterMating={level}
            assert(not R.resolveOpen(pc,true,true,preview))
            assert(R.resolveOpen(pc,true,true)==level)
            assert(R.canAct(level) and scans==0)
        """)

    def test_hotkey_rechecks_cached_room_visibility_and_world_before_reuse(self):
        self.lua.execute("""
            things.LevelMonsterMating={level}
            assert(R.resolveOpen(pc,true,true)==level)
            w.hidden=true
            assert(not R.resolveOpen(pc,false,true))
            w.hidden=false
            assert(R.resolveOpen(pc,false,true)==level)
            pc.world=obj(); pc.world.instance=obj()
            assert(not R.resolveOpen(pc,false,true))
            pc.world=localWorld
            assert(R.resolveOpen(pc,true,true)==level)
            owner._widget.obj=nil
            assert(not R.resolveOpen(pc,false,true) and scans==0)
        """)

    def test_hub_probe_never_indexes_an_empty_container_along_the_title_path(self):
        self.lua.execute("""
            local lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
            local window=widget('UserWidget')
            window.WidgetTree={RootWidget=widget('CanvasPanel')}
            function lib:GetAllWidgetsOfClass(_,out,_,top)
                if top then out[1]=window end
            end
            local node=window.WidgetTree.RootWidget
            for _,name in ipairs({'ScaleBox','SizeBox','Overlay','Border','VerticalBox','SizeBox','HorizontalBox','TextBlock'}) do
                local checked,indexed=false,false
                node.GetChildrenCount=function() checked=true; return 0 end
                node.GetChildAt=function() indexed=true; error('empty panel') end
                assert(not R.hubVisible(pc,true))
                assert(checked and not indexed,'unsafe access to '..node.name)
                local child=widget(name)
                node.GetChildrenCount=function() return 1 end
                node.GetChildAt=function() return child end
                node=child
            end
            node.GetText=function() return 'Mod Hub 1.1.0' end
            assert(R.hubVisible(pc,true))
        """)

    def test_failed_widget_unwrap_does_not_treat_a_temporary_parameter_as_a_widget(self):
        self.lua.execute("""
            local lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
            local reads,touches=0,0
            local function expired(throws)
                return setmetatable({get=function()
                    reads=reads+1
                    if throws then error('expired') end
                    return nil
                end},{__index=function()
                    touches=touches+1
                    error('parameter accessed after unwrap failed')
                end})
            end
            function lib:GetAllWidgetsOfClass(_,out)
                out[1],out[2]=expired(false),expired(true)
            end
            assert(not R.hubVisible(pc,true))
            assert(reads==2 and touches==0)
            assert(not R.resolve(pc))
            assert(reads==4 and touches==0)
        """)

    def test_background_search_requires_a_visible_owned_synthesis_page(self):
        self.lua.execute("""
            things.LevelMonsterMating={level}
            local scene=R.resolve(pc)
            assert(R.searchVisible(scene))
            w.hidden=true
            assert(R.searchVisible(scene)==false)
            local details=widget('W_MonsterMating_SelectSkill_C')
            root._select_skill={IsValid=function() return true end,_select_skill_widget={obj=details}}
            assert(R.searchVisible(scene))
            details.owner=obj()
            assert(R.searchVisible(scene)==false)
            details.owner=pc
            assert(R.searchVisible(scene))
            level._monster_mating=obj()
            assert(R.searchVisible(scene)==nil)
            level._monster_mating=root
            pc.world=obj()
            assert(R.searchVisible(scene)==nil)
        """)

    def test_streamed_crossworld_level_and_parent_detach(self):
        self.lua.execute("""
            things.LevelMonsterMating={level};things.UIMonsterMating={root}
            local scene,r=R.resolve(pc)
            assert(scene==level and r:find('source=level') and R.canAct(scene))
            assert(R.resolveOpen(pc)==scene)
            assert(R.observe(scene).stage=='parents_and_child')
            assert(R.identity(scene)=='root:'..root.id)
            w.open=false
            assert(not R.canAct(scene) and not R.resolveOpen(pc))
        """)

    def test_pad_identity_tracks_the_native_page_even_in_the_same_world(self):
        self.lua.execute("""
            things.LevelMonsterMating={level}
            local scene=R.resolveOpen(pc,true)
            local id=assert(R.identity(scene,true))
            local room=R.identity(scene)
            owner._widget.obj=widget(w.name)
            assert(R.resolveOpen(pc,true)==scene)
            assert(R.identity(scene,true)~=id and R.identity(scene)==room)
            pc.world=obj()
            assert(not R.identity(scene,true))
            R.reset()
            things={};found={w}
            local queries={}
            function FindAllOf(n) queries[#queries+1]=n end
            assert(not R.resolveOpen(pc,true) and #queries==2)
            assert(R.resolveOpen(pc),'read-only keyboard fallback must stay available')
        """)

    def test_f6_requires_one_visible_synthesis_page(self):
        self.lua.execute("""
            found={widget('W_Field_C'),widget('W_FieldHUD_C')}
            things.LevelMonsterMating={level}
            w.hidden=true
            assert(not R.resolveOpen(pc))
            w.hidden=false
            local owner2=obj()
            owner2._widget={obj=widget('W_MonsterMating_FinalConfirm_C')}
            root._final_confirm=owner2
            assert(not R.resolveOpen(pc))
            w.hidden=true
            assert(R.resolveOpen(pc)==level)
            assert(not R.inputTargets(pc),'a visible final confirmation cannot be frozen')
        """)

    def test_standalone_root_active_page_resident_overlay_and_foreign_owner(self):
        self.lua.execute("""
            things.UIMonsterMating={root}
            w.owner=pc
            local resident=widget('W_MonsterMating_ResidentInfo_C')
            root._resident_info=obj();root._resident_info._widget={obj=resident}
            local scene,r=R.resolve(pc)
            assert(scene._monster_mating==root and r:find('source=root') and R.canAct(scene))
            assert(R.observe(scene).stage=='parents_and_child')
            w.owner=obj()
            assert(R.observe(scene).stage=='resident_info' and not R.canAct(scene))
            assert(not R.resolveOpen(pc))
            resident.hidden=true
            assert(not R.resolve(pc))
        """)

    def test_blueprint_only_nested_view_and_hidden_switcher(self):
        self.lua.execute("""
            local canvas=widget('Container')
            local switch=widget('Switcher')
            switch.open=false; switch.parent=canvas
            switch.IsA=function(s,c) return c.path=='/Script/UMG.WidgetSwitcher' end
            switch.GetActiveWidget=function(s) return s.active end
            w.open=false; w.parent=switch; switch.active=w
            found={w,widget('W_FieldHUD_C')}
            local scene,r=R.resolve(pc)
            assert(scene and r:find('source=visible%-widget') and R.observe(scene).stage=='parents_and_child')
            assert(R.resolveOpen(pc)==scene)
            assert(not R.canAct(scene))
            switch.active=obj()
            assert(not scene:IsValid() and not R.resolve(pc))
        """)

    def test_global_bp_fallback_checks_owning_game_instance(self):
        self.lua.execute("""
            things['W_MonsterMating_SelectParentAndChild_C']={w}
            local scene,r=R.resolve(pc)
            assert(scene and r:find('directStageWidgets=1'))
            w.world={instance=obj()}
            assert(not scene:IsValid() and not R.resolve(pc))
            w.world=subWorld;w.cdo=true
            assert(not R.resolve(pc))
        """)

    def test_input_guard_only_receives_this_controllers_active_room_and_page(self):
        self.lua.execute("""
            things.LevelMonsterMating={level}; things.UIMonsterMating={root}
            assert(R.resolve(pc))
            local actor,page=R.inputTargets(pc)
            assert(actor==level and page==w)
            assert(not R.inputTargets(obj()))
            level._monster_mating=obj()
            local stale=R.inputTargets(pc)
            assert(stale==nil,'detached actor must never be disabled')
            R.reset(); things={}; found={w}
            assert(R.resolve(pc))
            actor,page=R.inputTargets(pc)
            assert(actor==nil and page==w)
            w.hidden=true
            assert(not R.inputTargets(pc))
        """)

    def test_viewport_query_identifies_controller_by_exact_widget_address(self):
        self.lua.execute("""
            things.UIMonsterMating={root}; w.world=nil; found={w}
            local scene,r=R.resolve(pc)
            assert(scene and r:find('root%-via%-widget') and scene._monster_mating==root)
            assert(R.canAct(scene))
            owner._widget={obj=widget('W_MonsterMating_SelectParentAndChild_C')}
            owner._widget.obj.world=nil
            assert(not R.canAct(scene))
        """)


if __name__ == "__main__":
    unittest.main()
