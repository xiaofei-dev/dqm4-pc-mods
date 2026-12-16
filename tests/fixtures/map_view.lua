local entrypoint = scripts .. "/minimap_view.lua"
local serial, lookups, writes = 0, 0, 0
local function obj(methods)
    serial = serial + 1
    local id = serial
    local res = methods or {}
    res.IsValid = function() return true end
    res.GetAddress = function() return id end
    return res
end
local w = obj()
local playerPos = {X=0, Y=0}
local pawn = obj({GetWorld=function() return w end, K2_GetActorLocation=function() return playerPos end})
local visible = true
local function vec(x,y) return {X=x,Y=y} end
local function slot(x,y) return obj({GetSize=function() return vec(x,y) end}) end
local list, ambiguous, shoreRow = {}, false, nil
local function U(value) return {get=function() return value end} end
function list:ForEach(fn)
    fn(U("Field_A"), U({wide=2000, height=2000,origin=vec(0,0)}))
    fn(U("Field_A_WB"), U({wide=2000,height=2000,origin=vec(4000,4000)}))
    fn(U("Field_B"), U({wide=10000,height=10000,origin=vec(5250,5250)}))
    if ambiguous then fn(U("Other"), U({wide=4000,height=4000,origin=vec(0,0)})) end
    if shoreRow then fn(U("wm002_Field_00"),U(shoreRow)) end
end
local uv, angle = {R=0, G=0}, 0
local midClass = obj()
local texClass=obj()
local atlas=obj({IsA=function(_,c) return c==texClass end})
local material = obj({
    K2_GetVectorParameterValue=function(s,k) assert(k=='UVOffset');return uv end,
    K2_GetScalarParameterValue=function(s,k) assert(k=='MapAngle');return angle end,
    GetFName=function()return {ToString=function()return "M_Minimap_BackgroundScroll_0"end}end,
    IsA=function(s,c) return c==midClass end
})
local nativeRect={Min=vec(0,0),Max=vec(0,0),bIsValid=false}
local childWrites=0
local function rejectChildWrite()
    childWrites=childWrites+1
    error("the terrain, mask, arrow and native icon canvases must keep their own scale")
end
local img=obj({Slot=slot(1000,1000), Brush={ResourceObject=material,UVRegion=nativeRect},opacity=1,
    RenderTransform={Scale=vec(1,1)},RenderTransformPivot=vec(.5,.5),
    SetRenderScale=rejectChildWrite,InvalidateLayoutAndVolatility=rejectChildWrite,
    SetRenderOpacity=function()error("must never hide the game's surface")end})
local function iconPanel()
    local panel=obj({RenderTransform={Scale=vec(1,1)},GetParent=function(s)return s.parent end})
    panel.SetRenderScale=rejectChildWrite
    return panel
end
local sheetName = "W_Field_A_C"
local function name() return {ToString=function() return sheetName end} end
local function sheet()
    local m = obj({_mini_map_param=obj({_list=list}), _map_image=img,Slot=obj({GetZOrder=function() return 7 end}),
                 GetClass=function() return {GetFName=name} end})
    m._map_icon_canvas=iconPanel();m._map_icon_canvas_priority=iconPanel()
    m._map_icon_canvas_priority.parent=m._map_icon_canvas
    m.ExplorerFieldMapIdSet=1;m.ExplorerFieldMapId=23
    m.RenderTransform = {Scale=vec(1,1),Translation=vec(0,0),Angle=0,Shear=vec(0,0)}
    m.RenderTransformPivot = vec(.5,.5)
    function m:SetRenderScale(s) writes=writes+1; self.RenderTransform.Scale=s end
    return m
end
local tree = obj()
local canvas = obj({GetOuter=function() return tree end, GetCachedGeometry=function() return vec(500,500) end})
local paints=0
local mask=obj({RequestRender=function()paints=paints+1 end,SetRenderScale=rejectChildWrite})
function StaticConstructObject()error("do not create replacement map layers")end
local function makeHUD(m)
    return obj({GetWorld=function() return w end, IsVisible=function() return visible end,
            _map_canvas=canvas, _mini_map_mask=mask,_player_icon=iconPanel(),
            _mapframe_actual_size_canvas=obj({Slot=slot(200,200)}), _map_image=m})
end
local map = sheet()
local hud = makeHUD(map)
local game = obj({GetPlayerPawn=function() return pawn end})
local actualWorld, controllerQueries=obj(),0
local playerController=obj({GetWorld=function()return actualWorld end})
package.loaded.UEHelpers={GetPlayerController=function()controllerQueries=controllerQueries+1;return playerController end,GetGameViewportClient=function() return w end,GetGameplayStatics=function() return game end}
local callback, rootCallback, exposedRoot
function NotifyOnNewObject(path, fn)
    if path:find('FieldHUDWidgetMinimap') then callback=fn else rootCallback=fn end
end
function FindAllOf(name)
    if name=='UIFieldHUDWidget' then return {exposedRoot} end
    assert(name=='FieldHUDWidgetMinimap');lookups=lookups+1;return {hud}
end
PropertyTypes={FloatProperty=1,DoubleProperty=2}
local offsets={}
function RegisterCustomProperty(p) offsets[p.Name]=p.OffsetInternal.RelativeOffset end
function FName(name) return name end
local slate, canvasSlot = obj({GetLocalSize=function(_,g) return g end}), obj()
function StaticFindObject(path)
    if path:find('MaterialInstanceDynamic') then return midClass end
    if path:find('Texture2D') then return texClass end
    if path:find('CanvasPanelSlot') then return canvasSlot end
    if not path:find('Slate') then return obj({kind=path:match("%.([^%.]+)$")}) end
    return slate
end
local mod = dofile(entrypoint)
local function xy(context, x,y,ex,ey)
    local a,b=mod.project(context,x,y,5000,10)
    if not ex then assert(not a and not b);return end
    assert(math.abs(a-ex)<.00001 and math.abs(b-ey)<.00001)
end
local c=mod.refresh(1)
assert(c.world==w and c.pinCanvas==canvas and c.tree==tree and writes==0)
assert(c.pinFrameSize.X==200 and c.pinFrameSize.Y==200 and mod.reason==nil)
xy(c,0,0,100,100);xy(c,180,0,190,100);xy(c,181,0)
c=mod.refresh(2)
assert(writes==1 and map.RenderTransform.Scale.X==.5 and map.RenderTransform.Scale.Y==.5)
assert(childWrites==0 and map._map_icon_canvas.RenderTransform.Scale.X==1)
assert(map._map_icon_canvas_priority.RenderTransform.Scale.X==1)
assert(c.fieldWorld==actualWorld and c.world==w and c.mapId==23 and c.pinZOrder==8)
assert(img.Brush.ResourceObject==material and img.opacity==1 and not nativeRect.bIsValid and nativeRect.Min.X==0 and nativeRect.Max.Y==0)
assert(c.actualZoom==2 and c.zoomActive and paints==1 and controllerQueries==1)
-- Markers live outside the composed sheet and inherit its scale exactly once.
xy(c,360,0,190,100);xy(c,361,0);xy(c,255,255)
assert(mod.refresh(2).radius==100 and writes==1)
-- A floor change may reset the composed sheet while its children survive.
do
    local primary, priority = map._map_icon_canvas, map._map_icon_canvas_priority
    map.RenderTransform.Scale=vec(1,1)
    assert(mod.updatePose(c)==nil)
    local beforeWrites, beforePaints = writes, paints
    for i=1,40 do assert(mod.refresh(2).actualZoom==2) end
    assert(map.RenderTransform.Scale.X==.5 and map.RenderTransform.Scale.Y==.5)
    assert(primary.RenderTransform.Scale.X==1 and primary.RenderTransform.Scale.Y==1)
    assert(priority.RenderTransform.Scale.X==1 and priority.RenderTransform.Scale.Y==1)
    assert(nativeRect.Min.X==0 and nativeRect.Max.Y==0 and childWrites==0)
    assert(writes==beforeWrites+1 and paints==beforePaints+1)
end
angle=-math.pi/2; uv={R=.05,G=0}; playerPos=vec(100,0)
c=mod.refresh(2)
xy(c,100,0,100,100);xy(c,300,0,100,150);xy(c,100,200,50,100)
assert(controllerQueries==1 and nativeRect.Min.X==0)
angle=0;uv={R=.475,G=0};playerPos=vec(950,0);c=mod.refresh(2)
xy(c,1000,0,112.5,100);xy(c,1010,0)
local zoomOnly=mod.refresh(1.5,false)
assert(zoomOnly.world==w and not zoomOnly.radius)
mod.clear();assert(map.RenderTransform.Scale.X==1 and img.opacity==1 and not nativeRect.bIsValid and nativeRect.Max.X==0)
c=mod.refresh(2)
do
    local primary=map._map_icon_canvas
    -- Neither a custom scale nor a partial match to the native baseline
    -- should be mistaken for a full reset of the canvas.
    for _,scale in ipairs({vec(.8,.8),vec(1,.8),vec(.8,1)}) do
        primary.RenderTransform.Scale=scale
        local beforeWrites, beforePaints = writes, paints
        for i=1,10 do mod.refresh(2,false) end
        assert(writes==beforeWrites and paints==beforePaints)
    end
    mod.clear()
    assert(primary.RenderTransform.Scale.X==.8 and primary.RenderTransform.Scale.Y==1)
    -- Native anisotropic scale must be retained on both axes, including
    -- after changing range or restoring a previously zoomed sheet.
    map.RenderTransform.Scale=vec(1.2,.8)
    playerPos=vec(0,0);uv={R=0,G=0}
    c=mod.refresh(2)
    xy(c,100,100,130,120)
    c=mod.refresh(1.5)
    xy(c,100,100,140,100+40/1.5)
    mod.clear()
    assert(map.RenderTransform.Scale.X==1.2 and map.RenderTransform.Scale.Y==.8)
    c=mod.refresh(2)
    map.RenderTransform.Scale=vec(.95,.85)
    mod.clear()
    assert(map.RenderTransform.Scale.X==.95 and map.RenderTransform.Scale.Y==.85)
end
map=sheet();hud=makeHUD(map);callback(hud);c=mod.refresh(2)
assert(c.pinCanvas==canvas and map.RenderTransform.Scale.X==0.5)
-- Stale notifications should not block an already attached live minimap.
callback({IsValid=function() error("expired map widget") end})
rootCallback({IsValid=function() error("expired HUD") end})
assert(mod.refresh(2).widget==hud)
local previous=map;map=sheet();hud._map_image=map
c=mod.refresh(2);assert(previous.RenderTransform.Scale.X==1 and map.RenderTransform.Scale.X==.5)
visible=false
local start=lookups
for _=1,600 do assert(not mod.refresh(2)) end
assert(lookups-start==3)
visible=true;assert(mod.refresh(2).radius==100)
-- A newly announced world sheet wins even if an old HUD object survives travel.
local oldMap=map;w=obj();map=sheet();hud=makeHUD(map);callback(hud)
c=mod.refresh(2);assert(c.world==w and oldMap.RenderTransform.Scale.X==1 and map.RenderTransform.Scale.X==.5)
-- If the UE4SS listener is unavailable, timed catch-up still discovers a late HUD.
mod.clear()
NotifyOnNewObject=function() error('not installed') end
mod=dofile(entrypoint);visible=false;start=lookups
for _=1,500 do assert(not mod.refresh(2)) end
assert(lookups-start>=3 and lookups-start<=6)
visible=true
for _=1,160 do c=mod.refresh(2);if c then break end end
assert(c and c.radius==100)
-- Nonstandard sheet classes require a unique match. Identically centered
-- maps with different scales cannot be distinguished while standing still.
mod.clear();sheetName="UnusualMap_C";playerPos=vec(0,0);uv={R=0,G=0}
assert(mod.refresh(1).radius==100)
mod.clear();ambiguous=true;c=mod.refresh(1);assert(not c.radius)
playerPos=vec(600,0);uv={R=.3,G=0}
for _=1,12 do c=mod.refresh(1) end
assert(c.radius==100)
slate.GetLocalSize=function() error("opaque FGeometry") end
canvas.Slot=slot(0,0)
canvas.Slot.IsA=function(s,cls) return cls==canvasSlot end
canvas.Slot.GetAnchors=function() return {Minimum=vec(.5,.5),Maximum=vec(.5,.5)} end
canvas.Slot.GetAutoSize=function() return false end
c=mod.refresh(1);assert(c.cx==100 and c.cy==100 and c.radius==100)
canvas.Slot.GetAnchors=function() return {Minimum=vec(0,0),Maximum=vec(1,1)} end
c=mod.refresh(2);assert(c.radius==100 and c.cx==100 and map.RenderTransform.Scale.X==.5)
-- No reflected geometry, no usable brush MID and no direct UWorld on the
-- nested map: the current field HUD and native last-painted pose still work.
mod.clear();ambiguous=false;sheetName="W_fIEld_A_C";img.Brush.ResourceObject=material
hud.GetWorld=function() return nil end;hud.GetOwningPlayer=function() return nil end
exposedRoot=obj({GetWorld=function() return nil end,GetOwningPlayer=function() return pawn end,
    IsInViewport=function() return true end, IsVisible=function()return true end,_minimap=hud})
hud.MinimapExplorerViewAngle=90;hud.MinimapExplorerViewX=0;hud.MinimapExplorerViewY=0
playerPos=vec(0,0)
c=mod.refresh(2);assert(c and c.sheetKey=="Field_A" and not mod.reason)
xy(c,0,0,100,100);xy(c,200,0,100,150)
local u,v=mod.project(c,nil,nil,nil,0,{u=.6,v=.5});assert(math.abs(u-100)<.001 and v==150)
assert(offsets.MinimapExplorerViewAngle==8 and offsets.MinimapExplorerViewX==16 and offsets.MinimapExplorerViewY==24)
hud.MinimapExplorerViewAngle=99999;img.Brush.ResourceObject=nil
c=mod.refresh(2);assert(c and not c.radius and mod.reason=="Waiting for the map center and heading")
hud.MinimapExplorerViewAngle=0
assert(mod.refresh(1).radius and mod.reason==nil)
-- An unrecognized brush must stay byte-for-byte native; report 1x honestly.
mod.clear();img.Brush.ResourceObject=atlas
c=mod.refresh(2);assert(not c.zoomActive and c.zoomReason and c.actualZoom==1 and not nativeRect.bIsValid)
-- Preserve custom base regions, including their original center and flag.
mod.clear();img.Brush.ResourceObject=material
nativeRect.Min=vec(.1,.2);nativeRect.Max=vec(.7,.8);nativeRect.bIsValid=true
c=mod.refresh(2,false)
assert(c.zoomActive and nativeRect.Min.X==.1 and nativeRect.Max.Y==.8)
mod.clear();assert(math.abs(nativeRect.Min.X-.1)<.0001 and math.abs(nativeRect.Max.Y-.8)<.0001 and nativeRect.bIsValid)
-- Preserve an external rewrite when disabling the mod.
c=mod.refresh(2,false);nativeRect.Max.X=.123;mod.clear();assert(nativeRect.Max.X==.123)
-- A native layer can replace the UV crop on the same image and material.
-- At the same selected zoom, the application owns the new crop.
c=mod.refresh(1.8,false)
nativeRect.Min=vec(.1,.25);nativeRect.Max=vec(.7,.75);nativeRect.bIsValid=true
c=mod.refresh(1.8)
assert(c.actualZoom==1.8 and nativeRect.Min.X==.1 and nativeRect.Max.Y==.75)
xy(c,108,90,150,150)
local layerWrites=writes
c=mod.refresh(1.8,false);assert(writes==layerWrites)
-- Replace just the icon canvases, keeping the native image, MID and crop.
local oldPanel = map._map_icon_canvas
map._map_icon_canvas, map._map_icon_canvas_priority = iconPanel(), iconPanel()
map._map_icon_canvas_priority.parent = map._map_icon_canvas
c=mod.refresh(1.8,false)
assert(oldPanel.RenderTransform.Scale.X==1)
assert(math.abs(map.RenderTransform.Scale.X-1/1.8)<.00001)
assert(map._map_icon_canvas.RenderTransform.Scale.X==1)
assert(map._map_icon_canvas_priority.RenderTransform.Scale.X==1)
assert(nativeRect.Min.X==.1 and nativeRect.Max.Y==.75 and childWrites==0)
layerWrites=writes
c=mod.refresh(1.8,false);assert(writes==layerWrites)
mod.clear()
assert(nativeRect.Min.X==.1 and nativeRect.Max.Y==.75)
-- Off-centre, unavailable or ignored outer transforms must leave the circle
-- and marker projection at the game's native range. Never edit a child.
nativeRect.Min=vec(0,0);nativeRect.Max=vec(0,0);nativeRect.bIsValid=false
do
    local setter=map.SetRenderScale
    for _,failure in ipairs({"pivot","no-pivot","no-setter","ignored","rejected","partial"}) do
        map.RenderTransformPivot=vec(.5,.5)
        map.SetRenderScale=setter
        if failure=="pivot" then map.RenderTransformPivot=vec(.5,.3)
        elseif failure=="no-pivot" then map.RenderTransformPivot=nil
        elseif failure=="no-setter" then map.SetRenderScale=nil
        elseif failure=="ignored" then map.SetRenderScale=function() end
        elseif failure=="rejected" then map.SetRenderScale=function() error("unavailable") end
        elseif failure=="partial" then
            map.SetRenderScale=function(self,s)
                self.RenderTransform.Scale.X=s.X
                self.SetRenderScale=setter
                error("second axis unavailable")
            end
        end
        c=mod.refresh(2)
        assert(c.actualZoom==1 and c.zoomReason and not c.zoomActive, failure)
        assert(map.RenderTransform.Scale.X==1 and map.RenderTransform.Scale.Y==1, failure)
        assert(not nativeRect.bIsValid and childWrites==0, failure)
        xy(c,100,0,150,100)
        mod.clear()
    end
    map.SetRenderScale=setter
    map.RenderTransformPivot=vec(.5,.5)
end
-- The controller lookup is bounded when the live controller is not available.
playerController=nil;local q=controllerQueries
for i=1,50 do c=mod.refresh(1,false) end
assert(c.fieldWorld==w and controllerQueries==q+1)
-- Independently cross-check the signed native transform against three logged
-- coastal chests and their published top-left map markers. Estimate the
-- rectangle from the first and third, then verify the held-out second chest.
local w2=(31349-13413)/(.7410-.1914)
local h2=(35394-10199)/(.8737-.1010)
shoreRow={wide=w2,height=h2,origin=vec(13413+(.5-.1914)*w2,10199+(.5-.1010)*h2)}
sheetName="W_wm002_Field_00_C";mod.clear()
local function checkShore(x,y,uGuide,vGuide,fromNative)
    playerPos=vec(x+223,y)
    local rawU,rawV=(playerPos.X-shoreRow.origin.X)/w2,(playerPos.Y-shoreRow.origin.Y)/h2
    uv={R=rawU,G=rawV};angle=0
    hud.MinimapExplorerViewX=rawU*1000;hud.MinimapExplorerViewY=rawV*1000
    hud.MinimapExplorerViewAngle=fromNative and 0 or 99999
    c=mod.refresh(1)
    assert(c.sheetKey=="wm002_Field_00" and math.abs(c.playerX-playerPos.X)<.001 and math.abs(c.playerY-y)<.001)
    assert(math.abs((x-c.minX)/w2-uGuide)<.001 and math.abs((y-c.minY)/h2-vGuide)<.001)
    xy(c,x,y,100-223*1000/w2,100)
    local gx,gy=mod.project(c,nil,nil,nil,0,{u=(x-c.minX)/w2,v=(y-c.minY)/h2})
    assert(math.abs(gx-(100-223*1000/w2))<.001 and math.abs(gy-100)<.001)
end
for _,fromNative in ipairs({true,false}) do
    checkShore(13413,10199,.1914,.1010,fromNative)
    checkShore(24830,17924,.5413,.3379,fromNative)
    checkShore(31349,35394,.7410,.8737,fromNative)
end
-- Real field layout: the native destination/marker canvas encloses the
-- terrain retainer. Keep the 200-unit circle in its native anchored center.
local overlay=obj({GetOuter=function()return tree end})
mask.GetParent=function()return overlay end
mask.Slot=obj({GetZOrder=function()return 12 end})
canvas.GetParent=function()return mask end
hud._minimap_canvas=overlay
hud.MinimapExplorerViewAngle=0;hud.MinimapExplorerViewX=0;hud.MinimapExplorerViewY=0
c=mod.refresh(2)
assert(c.pinCanvas==overlay and c.pinFrameSize.X==200 and c.pinZOrder==13)
assert(mod.updatePose(c)==false)
local scansBefore,controllerBefore,paintsBefore,writesBefore=lookups,controllerQueries,paints,writes
local sample=shoreRow.origin
-- At 120 fps every painted substep (including rotation) must move a marker
-- without forcing the map material or the retained terrain to redraw.
for step=1,120 do
    hud.MinimapExplorerViewX=step*.05
    hud.MinimapExplorerViewY=-step*.1
    hud.MinimapExplorerViewAngle=step*.3
    assert(mod.updatePose(c)==true and mod.updatePose(c)==false)
    local spin=math.rad(step*.3)
    xy(c,sample.X,sample.Y,100+(-step*.05*math.cos(spin)-step*.1*math.sin(spin))*.5,
        100+(-step*.05*math.sin(spin)+step*.1*math.cos(spin))*.5)
end
assert(lookups==scansBefore and controllerQueries==controllerBefore and paints==paintsBefore and writes==writesBefore)
-- Bridge fallback reads the two current material values, without rediscovery.
hud.MinimapExplorerViewAngle=99999;uv={R=.01,G=-.02};angle=-.1
c=mod.refresh(2)
uv={R=.02,G=-.01};assert(mod.updatePose(c) and not mod.updatePose(c))
local addr=map
hud._map_image=sheet();assert(mod.updatePose(c)==nil)
hud._map_image=addr
visible=false;assert(mod.updatePose(c)==nil);visible=true
local oldContext=c;c=mod.refresh(2);assert(mod.updatePose(oldContext)==nil)
-- The same HUD widget may be rebound to another native map-parameter asset.
-- Discard old rectangles and atlas rows; preserve a genuine world point when
-- a record also contains cached UVs from the previous rectangle.
local oldRow=c.sheetRow
local newKey=sheetName:match("^W_(.+)_C$")
hud.MinimapExplorerViewAngle=0;hud.MinimapExplorerViewX=0;hud.MinimapExplorerViewY=0
local rebinding=obj({_list={ForEach=function(_,fn)
    fn(U(newKey), U({wide=5000,height=5000,origin=vec(12000,-13000)}))
end}})
map._mini_map_param=rebinding
playerPos.Z=1001
c=mod.refresh(1)
assert(c.pawnX==playerPos.X and c.pawnY==playerPos.Y and c.playerZ==1001)
assert(c.sheetRow~=oldRow and c.sheetRow==mod.refresh(1).sheetRow)
local x,y=mod.project(c,12100,-13000,0,0,{sheetKey=newKey:upper(),u=.5,v=.5})
assert(x==120 and y==100)
assert(mod.project(c,12100,-13000,0,0,{sheetKey="OtherFloor",u=.5,v=.5})==nil)
assert(mod.project(c,nil,nil,nil,0,{sheetKey="OtherFloor",u=.5,v=.5})==nil)
map._mini_map_param=nil
assert(not mod.refresh(1).radius)
map._mini_map_param=rebinding
c=mod.refresh(1)
assert(c.radius==100 and c.sheetRow~=oldRow)
-- Reproduce a shared field widget whose native player UV switches rectangles.
-- These are synthetic dimensions: the captured forest log identifies the
-- base widget but does not contain the authored dimensions of its two paths.
sheetName="W_wm005_Field_00_C"
local baseKey, upperKey="wm005_Field_00","wm005_Field_01"
local base={wide=8000,height=8000,origin=vec(6000,-2000)}
local upper={wide=4000,height=4000,origin=vec(5500,-2250)}
map._mini_map_param=obj({_list={ForEach=function(_,fn)
    fn(U("wm001_Field_01"),U(upper)) -- Other fields may have the same extents.
    fn(U(baseKey),U(base))
    fn(U(upperKey),U(upper))
end}})
playerPos={X=6300,Y=-1600,Z=500}
local function checkLayer(rectangle, key)
    hud.MinimapExplorerViewX=(playerPos.X-rectangle.origin.X)*1000/rectangle.wide
    hud.MinimapExplorerViewY=(playerPos.Y-rectangle.origin.Y)*1000/rectangle.height
    for i=1,15 do c=mod.refresh(1) end
    assert(c and c.sheetKey==key, "Expected current forest rectangle "..key..", got "..tostring(c and c.sheetKey))
    assert((c.physicalSheetKey or c.sheetKey):lower()==baseKey:lower(), "lost the physical field on a chart-layer switch")
    xy(c,playerPos.X,playerPos.Y,100,100)
    xy(c,playerPos.X+100,playerPos.Y,100+100*1000/rectangle.wide,100)
end
checkLayer(base,baseKey)
checkLayer(upper,upperKey)
checkLayer(base,baseKey)
-- Native brush crop is deliberately off center and asymmetric. The
-- rendered pawn stays at the arrow while X/Y world distances use the
-- respective sampled spans. Reversing the crop must restore both axes.
nativeRect.Min=vec(.1,.15);nativeRect.Max=vec(.7,.65);nativeRect.bIsValid=true
for _,zoom in ipairs({1,1.8}) do
    c=mod.refresh(zoom)
    assert(c.actualZoom==zoom and c.sheetKey==baseKey)
    xy(c,playerPos.X,playerPos.Y,100,100)
    xy(c,playerPos.X+100,playerPos.Y,100+12.5/(.6*zoom),100)
    xy(c,playerPos.X,playerPos.Y+100,100,100+12.5/(.5*zoom))
end
nativeRect.Min=vec(0,0);nativeRect.Max=vec(1,1);nativeRect.bIsValid=false
c=mod.refresh(1.8)
xy(c,playerPos.X+100,playerPos.Y+100,100+12.5/1.8,100+12.5/1.8)
c=mod.refresh(1)
xy(c,playerPos.X+100,playerPos.Y+100,112.5,112.5)
mod.clear();assert(mod.updatePose(c)==nil)
-- A native failure may mention a local path. The menu shows a localized
-- retry state that can change language during the same backoff interval.
local wasIsA=material.IsA
material.IsA=function() error("private-native-detail") end
local failed=assert(mod.refresh(2,false))
assert(failed.actualZoom==1 and failed.zoomReason=="Minimap range unavailable; retrying")
local language=require("ui_locale")
assert(language.set("ja"))
failed=assert(mod.refresh(2,false))
assert(failed.zoomReason=="ミニマップの表示範囲を取得できません。再試行中です。")
material.IsA=wasIsA
mod.clear()
local restored=assert(mod.refresh(2,false))
assert(restored.actualZoom==2 and restored.zoomReason==nil)
mod.clear()
assert(map.RenderTransform.Scale.X==1 and childWrites==0)
