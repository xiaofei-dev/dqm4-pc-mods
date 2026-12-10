"""Replay a circular-map HUD that persists across floors. Sizes are synthetic."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import MAP_SCRIPTS


class MinimapLayerTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = MAP_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            print=function() end
            local serial=0
            local function obj(t)
                serial=serial+1
                local addr=serial
                t=t or {}
                function t:GetAddress() return addr end
                function t:IsValid() return true end
                return t
            end
            function vec(x,y) return {X=x,Y=y} end
            local function ref(x) return {get=function() return x end} end
            local function name(x) return {ToString=function() return x end} end
            local function slot(w,h) return obj({GetSize=function() return vec(w,h) end}) end
            local function canvas()
                return obj({GetParent=function() end,RenderTransform={Scale=vec(1,1)},
                    SetRenderScale=function(self,v) self.RenderTransform.Scale=v end})
            end
            keys={[38]='wm005_Dungeon00_00',[39]='wm005_Dungeon00_01',[30]='wm003_Dungeon00_01'}
            function sheetForMap(id) return keys[id] end
            local world=obj({GetFName=function() return name('L_Field') end})
            local field=obj({GetFName=function() return name('PL_'..keys[38]) end})
            local pc=obj({GetWorld=function() return field end})
            local pawn=obj({GetWorld=function() return world end,K2_GetActorLocation=function() return pos end})
            local gameplay=obj({GetPlayerPawn=function() return pawn end})
            package.loaded.UEHelpers={GetGameplayStatics=function() return gameplay end,
                GetGameViewportClient=function() return world end,GetPlayerController=function() return pc end}
            local mid=obj()
            function StaticFindObject(path) if path:find('MaterialInstanceDynamic') then return mid end end
            PropertyTypes={FloatProperty=1,DoubleProperty=2,IntProperty=3,ByteProperty=4}
            function RegisterCustomProperty() end
            function FName(x) return x end
            function NotifyOnNewObject() end
            function FindAllOf(k) return k=='FieldHUDWidgetMinimap' and {hud} or {} end
            local material=obj({IsA=function(_,class) return class==mid end,
                GetFName=function() return name('MID_M_Minimap_BackgroundScroll') end,
                K2_GetVectorParameterValue=function() return uv end,
                K2_GetScalarParameterValue=function() return -math.rad(hud.MinimapExplorerViewAngle) end})
            region={Min=vec(0,0),Max=vec(1,1),bIsValid=false}
            local image=obj({Slot=slot(1000,800),Brush={ResourceObject=material,UVRegion=region},
                InvalidateLayoutAndVolatility=function() end})
            rows={[38]={wide=8000,height=6400,origin=vec(1000,-500)},
                  [39]={wide=4000,height=3200,origin=vec(1000,-500)},
                  [30]={wide=6000,height=4800,origin=vec(1000,-500)}}
            local asset=obj({_list={ForEach=function(_,visit)
                for _,id in ipairs({38,39,30}) do visit(ref(keys[id]),ref(rows[id])) end
            end}})
            base=38
            local class=obj({GetFName=function() return name('W_'..keys[base]..'_C') end})
            map=obj({_map_image=image,_mini_map_param=asset,RenderTransform={Scale=vec(1,1)},
                _map_icon_canvas=canvas(),_map_icon_canvas_priority=canvas(),
                GetClass=function() return class end,ExplorerFieldMapIdSet=1})
            map.RenderTransformPivot=vec(.5,.5)
            function map:SetRenderScale(scale) self.RenderTransform.Scale=vec(scale.X,scale.Y) end
            local tree=obj()
            hud=obj({GetWorld=function() return world end,IsVisible=function() return true end,
                _map_image=map,_map_canvas=obj({GetOuter=function() return tree end}),
                _mapframe_actual_size_canvas=obj({Slot=slot(200,200)})})
            function move(id,x,y,degrees)
                map.ExplorerFieldMapId=id
                local r=rows[id]
                pos={X=x,Y=y,Z=id==39 and 600 or 100}
                uv={R=(x-r.origin.X)/r.wide,G=(y-r.origin.Y)/r.height}
                hud.MinimapExplorerViewX=uv.R*1000
                hud.MinimapExplorerViewY=uv.G*800
                hud.MinimapExplorerViewAngle=degrees or 0
            end
            view=require('minimap_view')
            function refresh(zoom)
                local c=view.refresh(zoom,true,sheetForMap)
                assert(c and c.radius and c.actualZoom==zoom,view.reason or 'missing map geometry')
                return c
            end
            function near(x,y) return x and math.abs(x-y)<0.0001 end
            function check(c,x,y,ex,ey)
                local a,b=view.project(c,x,y,pos.Z,0)
                assert(near(a,ex) and near(b,ey),
                    ('expected %.3f,%.3f got %s,%s'):format(ex,ey,tostring(a),tostring(b)))
            end
        """)

    def test_shared_widget_follows_id_even_at_an_identical_center(self):
        self.lua.execute("""
            local names=require('field_map_names')
            assert(names[38]=='フルーツダンジョン_1F' and names[39]=='フルーツダンジョン_2F')
            for _,zoom in ipairs({1,1.8,2}) do
                local previous
                for _,id in ipairs({38,39,38}) do
                    move(id,1000,-500)
                    if previous then assert(view.updatePose(previous)==nil,'reused pose across floors') end
                    local c=refresh(zoom)
                    previous=c
                    assert(c.mapId==id and c.sheetKey:lower()==keys[id]:lower(),'stale dungeon sheet')
                    local scale=(id==38 and .125 or .25)/zoom
                    check(c,1160,-420,100+160*scale,100+80*scale)
                    local foreign={sheetKey=keys[id==38 and 39 or 38],u=.5,v=.5}
                    assert(not view.project(c,1000,-500,pos.Z,0,foreign))
                    for i=1,12 do
                        move(id,1000+i*8,-500+i*3)
                        assert(view.updatePose(c))
                        check(c,1160,-420,100+(160-i*8)*scale,100+(80-i*3)*scale)
                        check(c,pos.X,pos.Y,100,100)
                    end
                end
            end
        """)

    def test_stale_pose_and_reused_artwork_wait_for_new_geometry(self):
        self.lua.execute("""
            move(38,1800,-500)
            local old=refresh(1)
            map.ExplorerFieldMapId=39
            assert(view.updatePose(old)==nil)
            local loading=view.refresh(1,true,sheetForMap)
            assert(not loading or not loading.radius)
            move(39,1800,-500)
            local current=refresh(1)
            check(current,1960,-420,140,120)
            map.RenderTransform.Scale=vec(1.5,1.5)
            assert(view.updatePose(current)==nil)
            current=refresh(1)
            check(current,1960,-420,160,130)
            region.bIsValid=true
            region.Max=vec(.8,.8)
            assert(view.updatePose(current)==nil)
            current=refresh(1)
            check(current,1960,-420,175,137.5)
            map._map_image.Slot.GetSize=function() return vec(500,400) end
            assert(view.updatePose(current)==nil)
            move(39,1000,-500)
            current=refresh(1)
            check(current,1160,-420,137.5,118.75)
            map._mini_map_param=nil
            assert(view.updatePose(current)==nil)
        """)

    def test_streaming_floor_waits_for_its_own_rectangle_then_recovers(self):
        self.lua.execute("""
            move(38,1000,-500)
            local old=refresh(1.8)
            move(39,1000,-500)
            rows[39].wide=0
            assert(not view.updatePose(old))
            local loading=view.refresh(1.8,true,sheetForMap)
            assert((not loading or not loading.radius) and view.reason,
                'fell back to the previous floor while loading')
            rows[39].wide=4000
            local fresh
            for i=1,21 do
                fresh=view.refresh(1.8,true,sheetForMap)
                if fresh and fresh.radius then break end
            end
            assert(fresh and fresh.sheetKey==keys[39])
            check(fresh,1160,-420,100+40/1.8,100+20/1.8)
        """)

    def test_native_map_table_resolves_placement_area_and_displayed_sheet_together(self):
        self.lua.execute("""
            local names=require('field_map_names')
            local find=StaticFindObject
            local function tableWith(rows)
                return {IsValid=function() return true end, ForEachRow=function(_,visit)
                    for i,row in ipairs(rows) do visit(i,row) end
                end}
            end
            local fields,items={},{}
            for _,id in ipairs({39,38}) do
                fields[#fields+1]={id=names[id],asset_identifier=keys[id]}
                items[#items+1]={field_map_id=names[id],id='box',symbol='宝箱',item='Gold',num=1}
            end
            function StaticFindObject(path)
                if path:find('DT_FieldMap',1,true) then return tableWith(fields) end
                if path:find('DT_FieldFixedItemPlacement',1,true) then return tableWith(items) end
                if path:find('DT_FieldRandomItemPlacement',1,true) then return tableWith({}) end
                return find(path)
            end
            local chests=require('fullmap_chests')
            sheetForMap=assert(chests.sheetForMap)
            assert(not sheetForMap(9999))
            for _,id in ipairs({38,39,38}) do
                move(id,1032,-484)
                local c=refresh(1.8)
                assert(c.sheetKey:lower()==keys[id]:lower())
                assert(chests.areaFor(c)==names[id],'item scope stayed on the previous floor')
                check(c,pos.X,pos.Y,100,100)
            end
        """)

    def test_nonforest_crop_is_applied_once_during_motion_rotation_and_zoom(self):
        self.lua.execute("""
            base=30
            move(30,1000,-500)
            region.Min,region.Max,region.bIsValid=vec(.1,.15),vec(.7,.65),true
            for _,zoom in ipairs({1,1.8,2,1}) do
                move(30,1000,-500)
                local c=refresh(zoom)
                check(c,1120,-440,100+20/(.6*zoom),100+10/(.5*zoom))
                move(30,1060,-470,90)
                assert(view.updatePose(c))
                check(c,1120,-440,100-5/(.6*zoom),100+10/(.5*zoom))
                assert(near(region.Max.X-region.Min.X,.6))
                assert(near(region.Max.Y-region.Min.Y,.5))
            end
            assert(near(region.Min.X,.1) and near(region.Max.Y,.65))
        """)

    def test_invalid_pose_during_travel_cannot_move_markers_to_nan(self):
        self.lua.execute("""
            move(38,1000,-500)
            local c=refresh(1.8)
            assert(not view.project(c,0/0,20,0,0))
            hud.MinimapExplorerViewX,uv.R=0/0,0/0
            assert(view.updatePose(c)==nil)
            local loading=view.refresh(1.8,true,sheetForMap)
            assert(not loading or not loading.radius)
            move(39,1050,-490)
            check(refresh(1.8),1050,-490,100,100)
        """)

    def test_in_place_rectangle_change_without_a_new_widget_or_material(self):
        self.lua.execute("""
            base=30
            move(30,1000,-500)
            local c=refresh(1.8)
            check(c,1120,-440,100+20/1.8,100+10/1.8)
            rows[30].wide,rows[30].height=3000,2400
            for i=1,21 do c=refresh(1.8) end
            check(c,1120,-440,100+40/1.8,100+20/1.8)
            move(30,1060,-470)
            assert(view.updatePose(c))
            check(c,1120,-440,100+20/1.8,100+10/1.8)
        """)

    def _bridge_material(self):
        self.lua.execute("""
            -- The temple uses a 2042 px image over a 17500 unit square.
            -- Its scrolling material can ignore even a readable UVRegion.
            base=40
            keys[40],keys[41]='wm005_Dungeon01_00','wm005_Dungeon01_01'
            for _,id in ipairs({40,41}) do
                rows[id]={wide=17500,height=17500,origin=vec(1000,-500)}
            end
            function map._mini_map_param._list:ForEach(visit)
                for _,id in ipairs({40,41}) do
                    visit({get=function() return keys[id] end},{get=function() return rows[id] end})
                end
            end
            terrain=map._map_image
            function terrain.Slot:GetSize() return vec(2042,2042) end
            terrain.RenderTransform={Scale=vec(1,1),Translation=vec(0,0),Angle=0,Shear=vec(0,0)}
            terrain.RenderTransformPivot=vec(.5,.5)
            function terrain:SetRenderScale(v) self.RenderTransform.Scale=vec(v.X,v.Y) end
            function terrain:GetParent() return nil end
            function bridgeMove(id,x,y,angle)
                move(id,x,y,angle)
                pos.Z=id==40 and 100 or 610
                hud.MinimapExplorerViewX=uv.R*2042
                hud.MinimapExplorerViewY=uv.G*2042
            end
            function checkBridge(c,zoom)
                local scale=map.RenderTransform.Scale
                assert(terrain.RenderTransform.Scale.X==1 and terrain.RenderTransform.Scale.Y==1)
                assert(near(scale.X,1/zoom) and near(scale.Y,1/zoom),'terrain did not follow range')
                for _,canvas in ipairs({map._map_icon_canvas,map._map_icon_canvas_priority}) do
                    local icons=canvas.RenderTransform.Scale
                    assert(icons.X==1 and icons.Y==1,'native pins drifted')
                end
                assert(not region.bIsValid and region.Min.X==0 and region.Min.Y==0
                    and region.Max.X==1 and region.Max.Y==1,'changed native material crop')
                -- Derive the landmark's actual rendered position independently
                -- from the material pose and the image transform, never from
                -- the mod's projection, requested zoom or modified brush UVs.
                local size=terrain.Slot:GetSize()
                local dx=(1380-pos.X)*size.X/17500
                local dy=(-400-pos.Y)*size.Y/17500
                local angle=math.rad(hud.MinimapExplorerViewAngle)
                local x=100+(math.cos(angle)*dx-math.sin(angle)*dy)*scale.X
                local y=100+(math.sin(angle)*dx+math.cos(angle)*dy)*scale.Y
                check(c,1380,-400,x,y)
            end
        """)

    def test_temple_bridge_landmark_follows_rendered_image_as_player_moves(self):
        self._bridge_material()
        self.lua.execute("""
            for _,zoom in ipairs({1,1.8,2,1}) do
                bridgeMove(40,1000,-500,0)
                local c=refresh(zoom)
                checkBridge(c,zoom)
                for _,angle in ipairs({0,45,90,-90}) do
                    bridgeMove(40,1550,-425,angle)
                    assert(view.updatePose(c))
                    checkBridge(c,zoom)
                end
                for i=1,24 do checkBridge(refresh(zoom),zoom) end
            end
        """)

    def test_reused_temple_image_recovers_scale_after_switching_floors(self):
        self._bridge_material()
        self.lua.execute("""
            bridgeMove(40,1050,-520,0)
            local c=refresh(1.8)
            checkBridge(c,1.8)
            for _,id in ipairs({41,40,41}) do
                bridgeMove(id,1100,-450,0)
                map.RenderTransform.Scale=vec(1,1)
                map._map_icon_canvas.RenderTransform.Scale=vec(1,1)
                assert(view.updatePose(c)==nil,'stale pose across a floor change')
                c=refresh(1.8)
                assert(c.sheetKey==keys[id])
                checkBridge(c,1.8)
            end
            checkBridge(refresh(1),1)
        """)

    def test_bridge_render_scale_failure_and_small_replacement_restore_every_panel(self):
        self._bridge_material()
        self.lua.execute("""
            bridgeMove(40,1000,-500,0)
            local setter=map.SetRenderScale
            map.SetRenderScale=function() end
            local c=view.refresh(1.8,true,sheetForMap)
            assert(c.actualZoom==1 and c.zoomReason)
            checkBridge(c,1)
            map.SetRenderScale=setter
            view.clear()
            checkBridge(refresh(2),2)
            function terrain.Slot:GetSize() return vec(300,300) end
            c=view.refresh(2,true,sheetForMap)
            assert(c.actualZoom==1 and c.zoomReason)
            checkBridge(c,1)
        """)

    def test_bridge_corner_replay_at_both_old_ranges_and_native_scale(self):
        self._bridge_material()
        self.lua.execute("""
            function hud._mapframe_actual_size_canvas.Slot:GetSize() return vec(644,644) end
            -- Full-size captures, relative to the circle center. Wall positions
            -- are measured on the original unscaled background. The old pin
            -- tracked 1/range of the travel. Undo that factor to replay the pose.
            local frames={{1.8,-111,-62,-23.64,27},{1.8,173.5,-40,135.01,39},{2,111,2,90,56}}
            for _,zoom in ipairs({1,1.8,2}) do
                local c
                for _,f in ipairs(frames) do
                    local x0,y0=f[4]*f[1],f[5]*f[1]
                    bridgeMove(40,1000-x0*17500/2042,-500-y0*17500/2042,0)
                    pos.Z=740
                    if c then assert(view.updatePose(c)) else c=refresh(zoom) end
                    local x,y=view.project(c,1000,-500,pos.Z,0)
                    local composite=map.RenderTransform.Scale
                    assert(near(composite.X,1/zoom) and near(composite.Y,1/zoom))
                    -- The MID ignores writes to its own image. Only the outer
                    -- widget affects the measured native brick edges.
                    assert(math.abs((x-c.cx)/composite.X-f[2]-69)<2)
                    assert(math.abs((y-c.cy)/composite.Y-f[3]-110)<2)
                end
            end
        """)

    def test_composite_reset_nonunit_baseline_and_partial_write(self):
        self._bridge_material()
        self.lua.execute("""
            bridgeMove(40,1000,-500,0)
            map.RenderTransform.Scale=vec(1.25,.9)
            local c=refresh(2)
            check(c,1175,-500,100+20.42*1.25/2,100)
            map.RenderTransform.Scale=vec(1.2,1.1)
            assert(view.updatePose(c)==nil)
            c=refresh(1.8)
            check(c,1175,-500,100+20.42*1.2/1.8,100)
            view.clear()
            assert(near(map.RenderTransform.Scale.X,1.2) and near(map.RenderTransform.Scale.Y,1.1))
            local set=map.SetRenderScale
            map.SetRenderScale=function(self,v)
                if v.X==.6 then self.RenderTransform.Scale.X=v.X else set(self,v) end
            end
            c=view.refresh(2,true,sheetForMap)
            assert(c.actualZoom==1 and c.zoomReason)
            check(c,1175,-500,100+20.42*1.2,100)
            assert(near(map.RenderTransform.Scale.Y,1.1))
            view.clear()
            map.RenderTransformPivot=vec(0,.5)
            c=view.refresh(1.8,true,sheetForMap)
            assert(c.actualZoom==1 and c.zoomReason)
            check(c,1175,-500,100+20.42*1.2,100)
        """)
