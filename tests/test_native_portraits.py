"""No game art or exported table is required. Exercise the runtime joins."""
import unittest
from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class NativePortraitTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            portraits=require('monster_portraits')
            loads,reads=0,0
            U={HIT_TEST_INVISIBLE=3}
            function U.construct(name)
                assert(name=='Image')
                return {SetBrushFromTexture=function(self,t,match)
                    assert(not match)
                    self.path=t.path
                end}
            end
            function U.sized(obj,x,y)
                obj.width,obj.height=x,y
                function obj:SetVisibility(n) self.visibility=n end
                return obj
            end
            local function f(s) return {ToString=function() return s end} end
            function StaticFindObject(path)
                if not path:find('DataTable') then return end
                local t={IsValid=function() return true end}
                function t:ForEachRow(fn)
                    reads=reads+1
                    if path:find('MonsterKind') then
                        fn('2',{id=f('キラーマシン２'),model_id=f('Blue')})
                        fn('3',{id='キラーマシン',model_id='Red'})
                        fn('4',{id='Mismatch',model_id='2'})
                        fn('5',{id='Broken'})
                        fn('6',{id='Unknown',model_id='None'})
                        for i=1,1000 do fn(i,{id='k'..i,model_id='m'..i}) end
                    else
                        fn('1',{id='Blue',model_major_id=9,model_minor_id=1,model_name=f('SameModel')})
                        fn('2',{id=f('Red'),model_major_id=9,model_minor_id=0,model_name='SameModel'})
                        fn('3',{id='Bad',model_major_id=1,model_minor_id=1,model_name='../Elsewhere'})
                        for i=1,1000 do
                            fn(i+10,{id='m'..i,model_major_id=i,model_minor_id=0,model_name='Name'})
                        end
                    end
                end
                return t
            end
            function LoadAsset(path)
                loads=loads+1
                return {IsValid=function() return true end,path=path}
            end
        """)

    def test_exact_keys_only_share_path_within_page(self):
        self.lua.execute("""
            local pick=portraits.page(U)
            for _,v in ipairs({'殺戮機器','Killing Machine','キラーマシン2','Unknown','Broken','Mismatch'}) do
                assert(not pick(v,24))
            end
            assert(reads==2 and loads==0)
            local a=pick('キラーマシン２',26)
            local b=pick('キラーマシン２',60)
            assert(a.path=='/Game/2D/Texture/Icon/IconMonster/IconMons_M009_01_SameModel.IconMons_M009_01_SameModel')
            assert(a.visibility==3 and a.width==26 and b.height==60 and a~=b and loads==1)
            assert(pick('キラーマシン',24).path~=a.path and loads==2)
            for i=1,1000 do pick('k'..i,28) end
            assert(loads==32 and reads==2)
            assert(portraits.page(U)('k45',28) and reads==2)
            portraits.reset()
            assert(portraits.page(U)('k46',28) and reads==4)
        """)

    def test_invalidated_texture_is_not_rebound_to_another_widget(self):
        self.lua.execute("""
            local pick=portraits.page(U)
            local alive=true
            local load=LoadAsset
            LoadAsset=function(path)
                local t=load(path)
                t.IsValid=function() return alive end
                return t
            end
            local first=pick('k3',24)
            alive=false
            LoadAsset=load
            local second=pick('k3',24)
            assert(first and second and first.path==second.path and loads==2 and reads==2)
        """)

    def test_medallion_keeps_row_size_and_never_draws_empty_or_double_frames(self):
        self.lua.execute("""
            package.loaded["mh.ui"]=U
            local draws=0
            function U.pad(slot,l,t,r,b)
                assert(slot and l==t and t==r and r==b and b==slot.pad)
                return slot
            end
            local function panel(role,px,py,radius)
                draws=draws+1
                assert(role=="routeNode" and px==py and radius>px)
                local b={Background={OutlineSettings={}},pad=px}
                function b:SetContent(image) self.image=image;return {pad=self.pad} end
                function b:SetBrush(brush) self.Background=brush end
                function b:SetVisibility(v) self.visibility=v end
                return b
            end
            local art=require("glass_workshop").new({},nil,panel,{sky={R=1,G=1,B=1}})
            assert(not art.medallion("Unknown",26) and draws==0)
            for _,size in ipairs({24,26,38,46,56,78}) do
                local b=art.medallion("k3",size)
                assert(b.width==size and b.height==size)
                assert(b.visibility==3 and b.image.visibility==3 and b.Background.OutlineSettings.Width>0)
                assert(b.image.width==b.image.height and b.image.width+2*b.pad==size)
                assert(art.portrait("k3",size).path==b.image.path)
            end
            assert(draws==6 and loads==1)
        """)

    def test_missing_texture_or_widget_keeps_text(self):
        self.lua.execute("""
            local pick=portraits.page(U)
            local load=LoadAsset
            LoadAsset=function() loads=loads+1; error('missing') end
            assert(not pick('k1',24) and not pick('k1',24) and loads==1)
            LoadAsset=load
            U.construct=function() error('unsupported') end
            assert(not pick('k2',24))
            U.border=function()
                return {Background={},SetBrush=function() end,SetBrushColor=function() end}
            end
            local box=pick('k3',24)
            assert(box.visibility==3 and box.Background.ResourceObject.path:find('M003_00_Name'))
            StaticFindObject=nil
            portraits.reset()
            assert(not portraits.page(U)('k3',24))
        """)
