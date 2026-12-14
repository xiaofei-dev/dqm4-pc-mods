"""Inspect the actual RGBA data and the brushes supplied to Slate."""
import runpy
import struct
import unittest
import zlib

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS, TESTS


def rgba(blob):
    # Both our glyphs and the glass brushes use unfiltered RGBA scanlines.
    w, h = struct.unpack_from(">II", blob, 16)
    chunks, offset = [], 8
    while offset < len(blob):
        length, name = struct.unpack_from(">I4s", blob, offset)
        if name == b"IDAT":
            chunks.append(blob[offset+8:offset+8+length])
        offset += length+12
    data = zlib.decompress(b"".join(chunks))
    if blob[24:29] != bytes([8, 6, 0, 0, 0]) or len(data) != h*(4*w+1) or any(data[::4*w+1]):
        raise ValueError("Expected unfiltered RGBA PNG")
    return w, h, data


class GlassArtwork(unittest.TestCase):
    def test_generated_art_matches_distribution_and_leaves_the_scene_visible(self):
        generate = runpy.run_path(str(TESTS.parent / "tools" / "glass_brushes.py"))["assets"]
        for name, generated in generate().items():
            with self.subTest(name=name):
                w, h, data = rgba((SYNTH_SCRIPTS / (name+".png")).read_bytes())
                # Compare pixels because zlib implementations can differ across platforms.
                self.assertEqual(rgba(generated), (w, h, data))
                # The crest is an icon. All other fills must cover the entire
                # canvas, since Slate rounds the destination after resizing.
                if name == "glass_crest":
                    self.assertEqual(data[4], 0)
                else:
                    for offset in (4, 4*w, len(data)-4*w+3, len(data)-1):
                        self.assertGreater(data[offset], 0)
                mid = (h//2)*(w*4+1)+1
                centre = mid+(w//2)*4
                if name == "glass_panel":
                    self.assertTrue(199 <= data[centre+3] <= 215)
                    self.assertGreater(data[mid+1], data[centre+1]+40)
                if name == "glass_cream":
                    self.assertEqual(data[centre+3], 255)
                if name == "glass_crest":
                    self.assertEqual((w, h), (224, 176))
                    self.assertGreater(data[centre+3], 250)
                if name == "glass_selected":
                    self.assertGreater(data[mid+1], data[centre+1]+80)
                if name == "glass_tab":
                    tip = (h-1)*(4*w+1)+1+4*(w//2)
                    self.assertGreater(data[tip], data[centre]+80)

    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            skin=require('panel_skin')
            U={COLLAPSED=1,tree={},valid=function(w) return w and not w.invalid end,construct=function(kind)
                if kind=='Image' then return {
                    SetBrushFromTexture=function(self,t) self.texture=t end} end
                assert(kind=='VerticalBox')
                return {SetVisibility=function(self,v) self.visibility=v end,
                    AddChildToVerticalBox=function(self,image)
                        if noSlot then return {invalid=true} end
                        self[#self+1]=image
                        return {}
                    end}
            end}
            layer=assert(skin.beginWindow(U))
            function brush() return setmetatable({OutlineSettings={}}, {
                __newindex=function(t,k,v)
                    assert(k~="ImageSize","unreflected image size")
                    rawset(t,k,v)
                end
            }) end
            frame={Background=brush(),SetBrush=function() end,SetBrushColor=function() end}
            button={WidgetStyle={Normal=brush(),Pressed=brush(),Hovered=brush(),Disabled=brush()},
                SetStyle=function() end,SetBackgroundColor=function() end}
            imports=0
            function StaticFindObject()
                return {IsValid=function() return true end,ImportFileAsTexture2D=function(_,pc,path)
                    imports=imports+1
                    if fail then return nil end
                    local f=assert(io.open(path,'rb'))
                    local w,h=string.unpack('>I4I4',f:read(24),17)
                    f:close()
                    return {name=path:match('([^/]+)%.png$'),w=w,h=h,valid=true,
                        IsValid=function(self) return self.valid end}
                end}
            end
            function check(b,name)
                local t=b.ResourceObject
                assert(t.name==name and b.DrawAs==4)
                assert(b.Margin.Left==0 and b.Margin.Right==0 and b.Margin.Top==0 and b.Margin.Bottom==0)
                local edge=b.OutlineSettings
                local r=edge.CornerRadii
                assert(edge.RoundingType==0 and r.X>0 and r.X==r.Y and r.X==r.Z and r.X==r.W)
                assert(edge.Width>0 and edge.Width<2)
                assert((edge.Color.SpecifiedColor.A==0)==(b.TintColor.SpecifiedColor.A==0))
            end
        """)

    def test_all_glyphs_have_transparency_and_visible_detail_and_survive_page_changes(self):
        names = []
        for path in sorted(SYNTH_SCRIPTS.glob("glyph_*.png")):
            with self.subTest(file=path.name):
                names.append(path.stem[6:])
                w, h, data = rgba(path.read_bytes())
                self.assertEqual((w, h), (64, 64))
                pixels = [data[i:i+4] for row in range(h)
                          for i in range(row*257+1, row*257+257, 4)]
                self.assertTrue(all(pixels[i][3] == 0 for i in (0, 63, -64, -1)))
                self.assertGreater(sum(min(p[:3]) > 224 and p[3] > 240 for p in pixels), 100)
                if path.stem.startswith("glyph_skill_"):
                    self.assertGreater(sum(p[3] > 230 for p in pixels), 3000)
        self.assertEqual({name[6:] for name in names if name.startswith('skill_')},
                         {'shield', 'sword', 'guard', 'heart', 'hp', 'wing', 'gem', 'star'})
        self.vm.globals().names = self.vm.table_from(names)
        self.vm.execute("""
            package.loaded['mh.ui']=U
            local icon=require('offspring_card').iconName
            assert(icon('守備力アップ３')=='skill_shield' and icon('守備力アップ４')=='skill_shield')
            assert(icon('てっぺき')=='skill_shield')
            local shield=skin.glyph({},'skill_shield')
            assert(layer.visibility==U.COLLAPSED and layer[1].texture==shield)
            for i=1,10 do
                U.tree={}
                assert(skin.beginWindow(U,layer)==layer)
                assert(skin.button({},button,'rowSelected'))
                check(button.WidgetStyle.Normal,'glass_selected')
                for _,name in ipairs(names) do
                    assert(skin.glyph({},name).name=='glyph_'..name)
                end
                assert(skin.glyph({},'skill_shield')==shield)
            end
            assert(imports==#names+1 and #layer==imports)
            U.tree={} -- a fresh progress strip must not use the old panel
            assert(skin.glyph({},'skill_shield')~=shield and #layer==#names+1)
            skin.reset(layer)
            -- The engine can now give the same valid pointer to a row backdrop.
            shield.name='glass_selected'
            shield.IsValid=function() error('retired wrapper was queried') end
            local replacement=skin.beginWindow(U)
            skin.reset(layer) -- closing a previous window cannot detach the new one
            local current=assert(skin.glyph({},'skill_shield'))
            assert(#replacement==1 and replacement[1].texture==current)
            assert(current.name=='glyph_skill_shield' and current~=shield)
        """)

    def test_unattached_textures_are_never_reused(self):
        self.vm.execute("""
            noSlot=true
            local t=skin.glyph({},'skill_shield')
            t.name='glass_selected'
            assert(skin.glyph({},'skill_shield').name=='glyph_skill_shield')
            assert(imports==2 and #layer==0)
            assert(not skin.beginWindow({construct=function() error('no holder') end}))
            assert(skin.glyph({},'skill_shield')~=skin.glyph({},'skill_shield'))
            assert(imports==4)
        """)

    def test_all_roles_reuse_textures_and_recover_after_gc(self):
        self.vm.execute("""
            for _=1,3 do
                assert(skin.frame({},frame))
                check(frame.Background,'glass_panel')
                for _,role in ipairs({'night','cream','metrics','strip'}) do
                    assert(skin.section({},frame,role))
                    check(frame.Background,'glass_'..role)
                end
                for role,name in pairs({danger='chip_danger',remove='chip_danger',primary='chip_gold',
                    selected='chip_active',tabActive='chip_idle',button='chip_idle',step='chip_idle',
                    coarse='chip_idle',quiet='chip_idle',off='chip_idle',rowSelected='glass_selected',
                    odd='glass_row',even='glass_row',tab='glass_row'}) do
                    assert(skin.button({},button,role))
                    for _,brush in pairs(button.WidgetStyle) do check(brush,name) end
                end
                assert(skin.crest({}).name=='glass_crest')
                assert(imports==12)
            end
            local old=skin.crest({})
            old.valid=false
            assert(skin.crest({})~=old and imports==13)
            skin.reset()
            assert(skin.crest({}) and imports==14)
        """)

    def test_unavailable_textures_leave_native_colors_and_protection_alone(self):
        self.vm.execute("""
            fail=true
            for _=1,3 do
                assert(not skin.crest({}) and not skin.section({},frame,'cream'))
                assert(not skin.button({},button,'remove'))
                assert(not skin.button({},button,'protectOff') and not skin.button({},button,'green'))
                assert(not skin.section({},frame,'unused'))
                assert(not frame.Background.DrawAs and not button.WidgetStyle.Normal.DrawAs)
                assert(not next(frame.Background.OutlineSettings) and not next(button.WidgetStyle.Normal.OutlineSettings))
                assert(imports==3)
            end
            skin.reset()
            fail=false
            assert(skin.section({},frame,'cream') and skin.crest({}) and skin.button({},button,'remove'))
            assert(imports==6)
            skin.reset()
            StaticFindObject=function() error('rendering library unloaded') end
            assert(not skin.crest({}) and not skin.section({},frame,'night'))
            assert(not skin.button({},button,'danger'))
        """)

    def test_transparent_chrome_hides_outline_and_missing_support_keeps_native_brush(self):
        self.vm.execute("""
            for _,key in ipairs({'ghost','facet','nav','pairRow'}) do
                assert(skin.button({},button,key))
                for state,b in pairs(button.WidgetStyle) do
                    check(b,key=='pairRow' and 'glass_row' or 'chip_idle')
                    assert((b.TintColor.SpecifiedColor.A==0)==(state=='Normal' or state=='Disabled'))
                end
            end
            button.WidgetStyle.Normal=brush()
            button.WidgetStyle.Disabled={}
            assert(not skin.button({},button,'primary'))
            assert(not button.WidgetStyle.Normal.ResourceObject)
            frame.Background={DrawAs=2}
            assert(not skin.frame({},frame) and frame.Background.DrawAs==2)
        """)
