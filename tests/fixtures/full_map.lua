local function vec(x,y) return {X=x,Y=y} end
local nextId, searches = 0, 0
local function object(kind)
    nextId=nextId+1
    local o={id=nextId,kind=kind, visible=true, opacity=1, children={}, scale=1}
    function o:GetAddress() return self.id end
    function o:GetFName() return {ToString=function() return self.kind end} end
    function o:GetClass() return self end
    function o:IsValid() return true end
    function o:IsA(c) return self.kind==c.kind or self.user and c.kind=="UserWidget" end
    function o:IsVisible() return self.visible end
    function o:GetParent() return self.parent end
    function o:GetOuter() return self.outer end
    function o:GetChildrenCount() return #self.children end
    function o:GetChildAt(i) return self.children[i+1] end
    function o:GetRenderOpacity() return self.opacity end
    function o:GetCachedGeometry() return self.geo end
    o.RenderTransform={Translation=vec(0,0), Scale=vec(1,1),Shear=vec(0,0),Angle=0}
    o.RenderTransformPivot=vec(.5,.5)
    return o
end
local function slot(w,h,x,y,z)
    local s=object("CanvasPanelSlot")
    function s:GetSize() return vec(w,h) end
    function s:GetOffsets() return {Left=x or 0,Top=y or 0,Right=w,Bottom=h} end
    function s:GetAnchors() return {Minimum=vec(0,0),Maximum=vec(0,0)} end
    function s:GetAlignment() return vec(0,0) end
    function s:GetAutoSize() return false end
    function s:GetZOrder() return z or 0 end
    return s
end
local function attach(parent,child)
    parent.children[#parent.children+1]=child;child.parent=parent
end
local world, viewport, controller = object("World"), object("Viewport"), object("Controller")
function viewport:GetWorld() error("viewport world is unavailable") end
function controller:GetWorld() return world end
local gameplay = object("GameplayStatics")
local detail, directQueries = nil,0
function gameplay:GetActorOfClass(w,c) assert(w==world and c.kind=="UIMapDetailActor");directQueries=directQueries+1;return detail end
function gameplay:GetPlayerPawn(view, i) assert(view == viewport and i==0); return nil end
function gameplay:GetPlayerController(view, i) assert(view == viewport and i==0); return controller end
local game={GetGameViewportClient=function() return viewport end,GetGameplayStatics=function() return gameplay end}
package.loaded.UEHelpers=game
local function G(x,y,w,h,s) return {x=x,y=y,w=w,h=h,s=s or 1} end
local slate=object("SlateBlueprintLibrary")
function slate:GetLocalSize(g) return vec(g.w,g.h) end
function slate:LocalToAbsolute(g,p) return vec(g.x+p.X*g.s,g.y+p.Y*g.s) end
function slate:AbsoluteToLocal(g,p) return vec((p.X-g.x)/g.s,(p.Y-g.y)/g.s) end
local class={}
local widgetLibrary=object("WidgetBlueprintLibrary")
local nestedHits={}
function widgetLibrary:GetAllWidgetsOfClass(w,out,c,topLevel)
    assert(w==world and c.kind=="UIMapWidget" and topLevel==false)
    for _,v in ipairs(nestedHits) do out[#out+1]={get=function() return v end} end
end
PropertyTypes={IntProperty=1,ByteProperty=2}
local native={}
function RegisterCustomProperty(p) native[p.Name]=p end
function StaticFindObject(p)
    if p:find("SlateBlueprint") then return slate end
    if p:find("Default__WidgetBlueprintLibrary") then return widgetLibrary end
    local name=p:match("%.([^%.]+)$")
    if not class[name] then class[name]=object(name) end
    return class[name]
end
local tree=object("WidgetTree")
local function param(value) return {get=function() return value end} end
local function tmap(data)
    return {ForEach=function(_,fn) for k,v in pairs(data) do fn(param(k),param(v)) end end}
end
local menu=object("Menu")
menu.user=true;menu.viewport=true
function menu:IsInViewport() return self.viewport end
function menu:GetWorld() return world end
function menu:GetOwningPlayer() return nil end
local range, canvas = object("CanvasPanel"),object("CanvasPanel")
menu._map_range,menu._map_image_canvas=range,canvas
range.Slot=slot(400,400);range.geo=G(100,100,400,400)
canvas.Slot=slot(400,400);canvas.geo=G(100,100,400,400)
attach(menu,range);attach(range,canvas);canvas.outer=tree
local function sheet(name, left, width,z)
    local sheet=object("UIMapImageWidget")
    sheet.Slot=slot(1000,1000,-300,-300,z)
    function sheet:GetClass() return {GetFName=function() return {ToString=function()return 'W_'..name..'_C'end}end} end
    local image=object("Image");image.Slot=slot(1000,1000);image.geo=G(-200,-200,1000,1000)
    sheet._map_image=image
    local fog=object("RetainerBox");fog.Slot=slot(1000,1000)
    attach(canvas,sheet);attach(sheet,fog);attach(fog,image)
    local asset=object("MiniMapParameterData")
    local center=left+width/2
    asset._list=tmap({[name]={origin=vec(center,center),wide=width,height=width}})
    sheet._mini_map_param=asset
    return sheet
end
local lower=sheet("Forest_B1",0,2000,1)
local upper=sheet("Forest_1F",5000,4000,2)
local decoration=object("CanvasPanel");decoration.Slot=slot(0,0,0,0,9999);attach(canvas,decoration)
upper.visible=false
menu._map_images=tmap({[12]=lower,[14]=upper})
local callback
function NotifyOnNewObject(k,fn) callback=fn end
local foundMenus,components={menu},{}
function FindAllOf(name)
    if name=="UIMap" then return components end
    assert(name=="UIMapWidget");searches=searches+1;return foundMenus
end
local full=require("fullmap_view")
local function check(c,x,y,ex,ey, rec)
    local x1,y1=full.project(c,x,y,0,10,rec)
    if ex==nil then assert(x1==nil and y1==nil);return end
    assert(x1 and math.abs(x1-ex)<.001 and math.abs(y1-ey)<.001,
        string.format("got %s,%s wanted %s,%s",x1,y1,ex,ey))
end
local c=full.refresh()
assert(c and c.world==world and c.mapId==12 and c.sheetKey=="Forest_B1")
assert(c.pinCanvas==canvas and c.tree==tree and c.pinZOrder>2)
-- A queued wrapper may expire between construction and the first poll.
callback({IsValid=function() error("expired map menu") end})
assert(full.refresh().mapId==12)
check(c,1000,1000,200,200);check(c,0,0,nil,nil)
check(c,nil,nil,200,200,{u=.5,v=.5})
check(c,nil,nil,nil,nil,{u=-.01,v=.5})
check(c,nil,nil,nil,nil,{u=0/0,v=.5})
-- Pan and double zoom on the map image. The independent overlay is stationary.
lower._map_image.geo=G(-510,-590,1000,1000,2)
c=full.refresh();check(c,800,900,190,210);check(c,nil,nil,190,210,{u=.4,v=.45})
-- The map container can itself be scaled and offset; preserve 18x16 screen icons.
canvas.geo=G(68,90,400,400,2)
c=full.refresh();check(c,800,900,111,110);assert(math.abs(c.pinScale-.5)<.001)
canvas.geo=G(100,100,400,400)
upper.visible=true;c=full.refresh();assert(c.mapId==14 and c.sheetKey=="Forest_1F")
check(c,7000,7000,200,200);check(c,1000,1000,nil,nil)
upper.opacity=0;c=full.refresh();assert(c.mapId==12)
menu.viewport=false;assert(not full.refresh());menu.viewport=true
for _=1,700 do assert(full.refresh()) end
assert(searches==1)
-- A tab switch may hide the whole map in a WidgetSwitcher while its own
-- visibility flag stays true. A cached inactive page must not draw markers.
do
    local host, tabs, other = object("UserWidget"), object("WidgetSwitcher"), object("Inventory")
    function host:IsInViewport() return true end
    function tabs:GetActiveWidget() return self.active end
    menu.viewport=false
    attach(host,tabs); attach(tabs,menu); attach(tabs,other)
    tabs.active=other
    assert(not full.refresh() and full.stage=="no-menu", "inactive map page still drawing")
    tabs.active=menu
    assert(full.refresh().mapId==12)
    menu.parent=nil; menu.viewport=true
end
-- During a page change the sheet can already have its new ID while the
-- reverse index still refers to the previous map. Wait for a consistent ID.
lower.MinimapExplorerFullMapIdSet,lower.MinimapExplorerFullMapId=1,17
assert(not full.refresh() and full.stage=="no-map-id", "old page markers on a reused sheet")
menu._map_images=tmap({[17]=lower,[14]=upper})
assert(full.refresh().mapId==17)
do
    local oldClass,oldList=lower.GetClass,lower._mini_map_param._list
    local keys={[38]='wm005_Dungeon00_00',[39]='wm005_Dungeon00_01',[30]='wm003_Dungeon00_01'}
    local function key(id) return keys[id] end
    function lower:GetClass() return {GetFName=function() return {ToString=function()return 'W_'..keys[38]..'_C'end}end} end
    lower._mini_map_param._list=tmap({
        [keys[38]]={origin=vec(1000,1000),wide=2000,height=2000},
        [keys[39]]={origin=vec(1000,1000),wide=4000,height=4000}})
    for _,stored in ipairs({1,0}) do
        lower.MinimapExplorerFullMapIdSet=stored
        for _,id in ipairs({38,39,38,30}) do
            menu._map_images=tmap({[id]=lower})
            lower.MinimapExplorerFullMapId=id
            local page=full.refresh(key)
            if id==30 then assert(not page)
            else
                assert(page.sheetKey==keys[id] and page.sheetBaseKey==keys[id])
                assert(page.sheetRows[1].w==(id==39 and 4000 or 2000))
            end
        end
    end
    lower.GetClass,lower._mini_map_param._list=oldClass,oldList
end
-- Reopen the same canvas on another page without an optional native ID.
menu.viewport=false; assert(not full.refresh())
lower.MinimapExplorerFullMapIdSet=0
menu._map_images=tmap({[12]=lower,[14]=upper})
menu.viewport=true
assert(full.refresh().mapId==12, "closed map retained its previous page ID")
-- A zero-sized transition frame should not incur the full unsupported-
-- geometry cooldown. Once the map has a size, resume panning immediately.
do
    local oldSlot, oldGeo = range.Slot, lower._map_image.geo
    range.Slot=nil; lower._map_image.geo=G(0,0,0,0)
    assert(not full.refresh() and full.stage=="no-layout")
    lower._map_image.geo=oldGeo
    c=assert(full.refresh(), "usable geometry ignored after the transition")
    check(c,800,900,190,210)
    range.Slot=oldSlot
end
-- Native UV records still work when a sheet has ambiguous before/after rows.
lower._mini_map_param._list=tmap({Forest_B1={origin=vec(1000,1000),wide=2000,height=2000},
    Forest_B1_WB={origin=vec(2000,2000),wide=4000,height=4000}})
full.clear();lower._map_image.geo=G(-200,-200,1000,1000)
c=full.refresh();assert(c.sheetKey==nil and c.sheetBaseKey=="Forest_B1")
check(c,1000,1000,nil,nil);check(c,nil,nil,200,200,{u=.5,v=.5})
c.sheetKey="forest_b1_wB";check(c,2000,2000,200,200)
check(c,1000,1000,nil,nil,{sheetKey="FOREST_B1"})
c.sheetKey=nil;check(c,2000,2000,200,200,{sheetKey="FOREST_B1_wb"})
-- A native class and its FName DA and DT keys need not use identical spelling.
local mixed=sheet("wm001_Field_00",0,3000,3)
local fkey={ToString=function() return "wm001_field_00_wB" end}
mixed._mini_map_param._list=tmap({[fkey]={origin=vec(2000,2000),wide=3000,height=2000}})
menu._map_images=tmap({[12]=lower,[14]=upper,[16]=mixed})
c=full.refresh();assert(c.mapId==16 and c.sheetKey=="wm001_field_00_wB" and c.sheetBaseKey=="wm001_Field_00")
check(c,2000,2000,200,200,{sheetKey="WM001_FIELD_00_WB"})
mixed.visible=false
-- Unsupported geometry bridge uses the actual slots of this clipped panel.
slate.GetLocalSize=function() error("unsupported geometry") end
c=full.refresh();assert(c and c.pinCanvas==canvas)
check(c,nil,nil,200,200,{u=.5,v=.5});check(c,nil,nil,nil,nil,{u=0,v=0})
lower.RenderTransform.Translation=vec(40,15)
c=full.refresh();check(c,nil,nil,240,215,{u=.5,v=.5})
-- No map data is necessary for a pre-normalized location on an identified sheet.
lower._mini_map_param=nil;full.clear()
c=full.refresh();assert(c and c.mapId==12);check(c,nil,nil,240,215,{u=.5,v=.5})
assert(not full.project(c,1000,1000,0,0))
lower._mini_map_param=upper._mini_map_param;assert(full.refresh())
full.clear();foundMenus={};local before=searches
for _=1,700 do assert(not full.refresh()) end
assert(searches>=before+2 and searches<=before+8 and not full.reason)
menu.GetWorld=function() return nil end
callback(menu);assert(not full.refresh())
menu.GetOwningPlayer=function() return controller end;assert(full.refresh().mapId==12)
-- Never tag one sheet's records with an arbitrary ID if the menu's table
-- temporarily aliases two IDs to exactly the same widget.
full.clear();foundMenus={menu};menu._map_images=tmap({[12]=lower,[13]=lower,[14]=upper})
assert(not full.refresh() and full.stage=="no-map-id" and full.reason)
lower.MinimapExplorerFullMapIdSet,lower.MinimapExplorerFullMapId=1,13
assert(full.refresh().mapId==13)
assert(native.MinimapExplorerFullMapId.OffsetInternal.RelativeOffset==-48
   and native.MinimapExplorerFullMapIdSet.OffsetInternal.RelativeOffset==-44)
-- Native map owner uses a Slate layer that can bypass UUserWidget:AddToViewport.
full.clear();foundMenus={};menu.viewport=false
detail=object("UIMapDetailActor")
detail._ui_map=object("UIMap");detail._ui_map._widget={obj=menu}
local beforeQueries=directQueries
for _=1,80 do assert(full.refresh().mapId==13) end
assert(directQueries==beforeQueries+1)
menu.visible=false;assert(not full.refresh() and not full.reason);menu.visible=true
-- The same UMG widget can remain after streaming, with no second Notify event.
full.clear();detail=nil;nestedHits={};menu.viewport=true
for _=1,5 do assert(not full.refresh()) end
-- The first UObject call can invalidate ALL borrowed UFunction out params.
local foreign=object("Menu")
local otherWorld=object("OtherWorld")
local expired=false
function foreign:GetWorld() expired=true;return otherWorld end
function foreign:GetOwningPlayer() return nil end
local query=widgetLibrary.GetAllWidgetsOfClass
function widgetLibrary:GetAllWidgetsOfClass(w,out,c,topLevel)
    expired=false
    query(self,w,out,c,topLevel)
    for _,ref in ipairs(out) do
        local unwrap=ref.get
        ref.get=function() assert(not expired,"borrowed menu reference expired");return unwrap() end
    end
end
nestedHits={foreign,menu}
for _=1,200 do c=full.refresh() end
assert(c and c.mapId==13)
-- A stale query result from a different world must not mask the fallback.
full.clear()
foundMenus,nestedHits={menu},{foreign}
assert(full.refresh().mapId==13)
widgetLibrary.GetAllWidgetsOfClass=query
foundMenus,nestedHits={},{menu}
-- Hidden inactive WidgetSwitcher children can retain locally Visible visibility.
local wrapper=object("WidgetSwitcher")
wrapper.Slot=slot(1000,1000);canvas.children={wrapper}
wrapper.parent=canvas;lower.parent=wrapper;upper.parent=wrapper
upper.visible,upper.opacity=true,1
function wrapper:GetActiveWidget() return upper end
menu._map_images=tmap({[12]=lower,[14]=upper})
c=full.refresh();assert(c and c.mapId==14)
-- When a new page is attached above a still-fading direct sheet, the
-- active switcher child wins. Switching back must follow the paint order.
do
    local previous=sheet("Previous",0,2000,1)
    wrapper.Slot=slot(1000,1000,0,0,2)
    menu._map_images=tmap({[12]=lower,[14]=upper,[18]=previous})
    assert(full.refresh().mapId==14,"fading direct sheet covered the active switcher page")
    wrapper.opacity=0
    assert(full.refresh().mapId==18)
    wrapper.opacity=1
    assert(full.refresh().mapId==14)
    previous.visible=false
    wrapper.Slot=nil
    assert(not full.refresh() and full.stage=="no-sheet","detached page still has markers")
    wrapper.Slot=slot(1000,1000)
    menu._map_images=tmap({[12]=lower,[14]=upper})
end
-- Empty FGeometry marshalling and no fixed layout ancestor. Native UMG
-- priority-layer sizes still carry the map coordinates and pan/zoom/clip.
local priority=object("CanvasPanel");priority.Slot=slot(1000,1000);priority.outer=tree
upper._map_icon_canvas_priority=priority
attach(upper,priority)
upper.RenderTransform.Scale=vec(2,2)
range.Slot=nil;canvas.Slot=nil
full.clear();c=full.refresh()
assert(c and c.pinCanvas==priority and full.stage=="native-icons" and c.pinScale==.5)
check(c,nil,nil,250,750,{u=.25,v=.75})
-- Compare the painted mark and artwork, rather than asserting the local
-- slot offset. The supported no-FGeometry path must keep an off-centre
-- mark over its map point even when the two branches zoom independently.
local artwork=upper._map_image
local function paintedInSheet(widget,x,y)
    while widget~=upper do
        local t,p=widget.RenderTransform,widget.RenderTransformPivot
        local size=widget.Slot:GetSize()
        local offsets=widget.Slot:GetOffsets()
        x=offsets.Left+t.Translation.X+p.X*size.X+(x-p.X*size.X)*t.Scale.X
        y=offsets.Top+t.Translation.Y+p.Y*size.Y+(y-p.Y*size.Y)*t.Scale.Y
        widget=widget.parent
    end
    return x,y
end
local function comparePainted(u,v)
    c=assert(full.refresh())
    local x,y=full.project(c,nil,nil,nil,0,{u=u,v=v})
    local imageSize=artwork.Slot:GetSize()
    local ax,ay=paintedInSheet(artwork,u*imageSize.X,v*imageSize.Y)
    local px,py=paintedInSheet(c.pinCanvas,x,y)
    assert(math.abs(ax-px)<.001 and math.abs(ay-py)<.001,
        ("zoomed marker at %.2f,%.2f; painted map point %.2f,%.2f"):format(px,py,ax,ay))
    local right=paintedInSheet(c.pinCanvas,x+18*c.pinScale,y)
    assert(math.abs((right-px)*upper.RenderTransform.Scale.X-18)<.001,
        "zoom changed the painted width of an 18-unit marker")
end
priority.RenderTransformPivot=vec(.5,.25)
artwork.RenderTransformPivot=vec(.2,.7)
for _,frame in ipairs({
    {1,1,0,0,0,0,1}, {1.25,1.5,12,-30,-21,18,2},
    {1.75,.75,-43,26,35,-17,1.5}, {1,1,0,0,0,0,1},
}) do
    upper.RenderTransform.Scale=vec(frame[7],frame[7])
    upper.RenderTransform.Translation=vec(15*frame[7],-20*frame[7])
    artwork.RenderTransform.Scale=vec(frame[1],frame[1])
    priority.RenderTransform.Scale=vec(frame[2],frame[2])
    artwork.RenderTransform.Translation=vec(frame[3],frame[4])
    priority.RenderTransform.Translation=vec(frame[5],frame[6])
    comparePainted(.23,.71)
    comparePainted(.68,.35)
end
artwork.Slot=slot(920,780,20,30)
priority.Slot=slot(640,580,-60,22)
comparePainted(.35,.48)
artwork.Slot,priority.Slot=slot(1000,1000),slot(1000,1000)
-- On the forest map the game reads _retainer_box's scale for the artwork.
-- The retainer and collection overlay may share a stretched canvas whose
-- allocation is unreadable, with both branches centred on that canvas.
local retainer,previousChildren=artwork.parent,upper.children
upper._retainer_box=retainer
local stretched=object("CanvasPanel")
stretched.Slot=slot(0,0)
function stretched.Slot:GetAnchors() return {Minimum=vec(0,0),Maximum=vec(1,1)} end
upper.children={};attach(upper,stretched);attach(stretched,retainer);attach(stretched,priority)
local function centreSlot()
    local s=slot(1000,1000)
    function s:GetAnchors() return {Minimum=vec(.5,.5),Maximum=vec(.5,.5)} end
    function s:GetAlignment() return vec(.5,.5) end
    return s
end
retainer.Slot,priority.Slot=centreSlot(),centreSlot()
stretched.RenderTransform.Scale,stretched.RenderTransform.Translation=vec(1.7,1.7),vec(47,-16)
retainer.RenderTransformPivot=vec(.25,.75)
c=assert(full.refresh());check(c,nil,nil,230,710,{u=.23,v=.71})
retainer.RenderTransform.Scale=vec(1.4,1.4)
c=assert(full.refresh());check(c,nil,nil,222,694,{u=.23,v=.71})
retainer.RenderTransform.Scale,retainer.RenderTransform.Translation=vec(1.4,1.7),vec(-14,32)
c=assert(full.refresh())
assert(c.pinCanvas==priority and math.abs(c.pinScale*1.7-1)<.001)
check(c,nil,nil,208,714,{u=.23,v=.71});check(c,nil,nil,838,102,{u=.68,v=.35})
upper.children,retainer.parent,priority.parent=previousChildren,upper,upper
retainer.RenderTransform.Scale,retainer.RenderTransform.Translation=vec(1,1),vec(0,0)
retainer.Slot,priority.Slot=slot(1000,1000),slot(1000,1000)
-- A native ScaleBox can arrange its child without exposing that child's
-- allocation to Lua. The image still has an authoritative, fixed canvas slot.
local middle,imageCanvas=object('ScaleBox'),object('CanvasPanel')
middle.Slot=slot(1000,1000);imageCanvas.outer=tree
-- The player's slider updates only the retainer's uniform scale, between
-- Lua draws. A perfectly measurable priority canvas still lies outside that
-- retainer. The chosen render layer must inherit the exact paint-frame zoom.
retainer.children={};attach(retainer,imageCanvas);attach(imageCanvas,artwork)
imageCanvas.Slot=slot(1000,1000)
local function checkRetainerFrames()
    local markX,markY=full.project(c,nil,nil,0,0,{u=.23,v=.71})
    for _,zoom in ipairs({1,1.2,1.8,1.4,1}) do
        retainer.RenderTransform.Scale=vec(zoom,zoom)
        retainer.RenderTransform.Translation=vec((zoom-1)*97,(1-zoom)*54)
        local ax,ay=paintedInSheet(artwork,230,710)
        local px,py=paintedInSheet(c.pinCanvas,markX,markY)
        assert(math.abs(ax-px)<.001 and math.abs(ay-py)<.001,
            'collection point escaped the painted map before Lua could redraw')
    end
end
c=assert(full.refresh());assert(c.pinCanvas==imageCanvas and c.mirrorImage==artwork)
checkRetainerFrames()
upper.children={retainer};attach(imageCanvas,priority)
c=assert(full.refresh());assert(c.pinCanvas==priority and c.mirrorImage==nil)
checkRetainerFrames()
upper.children=previousChildren;priority.parent=upper
imageCanvas.Slot=nil;imageCanvas.children={}
retainer.children={};attach(retainer,middle);attach(middle,imageCanvas);attach(imageCanvas,artwork)
artwork.Slot=slot(920,780,20,30)
artwork.RenderTransform.Scale,artwork.RenderTransform.Translation=vec(1.6,1.6),vec(-13,27)
retainer.RenderTransform.Scale=vec(1.3,1.3)
c=assert(full.refresh());assert(full.stage=='image-sibling' and c.pinCanvas==imageCanvas and c.tree==tree)
assert(c.mirrorImage==artwork and c.anchorWidth==920 and c.anchorHeight==780)
assert(math.abs(c.pinScale*1.6*1.3-1)<.001);check(c,nil,nil,230,585,{u=.25,v=.75})
retainer.children={};attach(retainer,artwork)
retainer.RenderTransform.Scale,artwork.RenderTransform.Scale=vec(1,1),vec(1,1)
artwork.RenderTransform.Translation,artwork.Slot=vec(0,0),slot(1000,1000)
c=assert(full.refresh());assert(c.pinCanvas==priority and c.mirrorImage==nil)
-- Three observed world positions from wm002_Field_00. The synthetic native
-- sheet deliberately has a nonzero center and uses a top-left anchored overlay.
upper._mini_map_param._list=tmap({Forest_1F={origin=vec(23000,25000),wide=40000,height=40000}})
full.clear();c=full.refresh()
assert(c.sheetRows[1].x==3000 and c.sheetRows[1].y==5000)
check(c,13413,10199,260.325,129.975)
check(c,24830,17924,545.75,323.1)
check(c,31349,35394,708.725,759.85)
check(c,23000,25000,500,500)
check(c,3000,5000,0,0);check(c,43000,45000,1000,1000)
check(c,2999,5000,nil,nil);check(c,43000,45001,nil,nil)
check(c,nil,nil,250,750,{u=.25,v=.75})
priority.visible=false;assert(not full.refresh() and full.stage=="no-layout" and full.reason)
priority.visible=true
-- A delayed DA can fill its existing empty table instead of replacing its UObject.
upper._mini_map_param._list=tmap({})
full.clear();assert(full.refresh().sheetKey==nil)
upper._mini_map_param._list=tmap({Forest_1F={origin=vec(2000,2000),wide=4000,height=4000}})
for _=1,22 do c=full.refresh() end
assert(c.sheetKey=="Forest_1F")
-- During sheet creation the selected leaf can already store its authoritative
-- map ID even though the reverse lookup table has not received its entry.
canvas.children={upper};upper.parent=canvas;menu._map_images=tmap({})
upper.MinimapExplorerFullMapIdSet,upper.MinimapExplorerFullMapId=1,14
full.clear();assert(full.refresh().mapId==14)
-- The controller belongs to the streamed physical map, but the game's
-- pawn and its detached detail-menu actor can be in a different UWorld.
local fieldWorld, containerWorld, transient=object("PL_wm003_Dungeon00_01"),object("L_Field"),object("Pawn")
function controller:GetWorld() return fieldWorld end
function transient:GetWorld() return containerWorld end
local controllerSearches=0
function game.GetPlayerController() controllerSearches=controllerSearches+1;return controller end
function gameplay:GetPlayerController() error("expected UEHelpers' local controller") end
function gameplay:GetPlayerPawn() return transient end
local proxyActor=object("UIMapDetailActor")
proxyActor._ui_map=object("UIMap");proxyActor._ui_map._widget={obj=menu}
local queried={}
function gameplay:GetActorOfClass(which)
    queried[which.kind]=(queried[which.kind] or 0)+1
    if which==containerWorld then return proxyActor end
end
full.clear();menu.viewport=false;foundMenus={};nestedHits={}
for _=1,90 do
    c=full.refresh()
    assert(c and c.mapId==14 and c.fieldWorld==fieldWorld and c.world==fieldWorld)
end
assert(controllerSearches==1 and queried.PL_wm003_Dungeon00_01<=3 and queried.L_Field==1)
-- UI can also report an unrelated widget world, while its owning player
-- identifies it as the live controller's menu at the same floor.
full.clear();proxyActor._ui_map=nil;menu.viewport=true
function menu:GetWorld() return object("TransientUIWorld") end
function menu:GetOwningPlayer() return controller end
foundMenus={menu}
function widgetLibrary:GetAllWidgetsOfClass() end
assert(full.refresh().fieldWorld==fieldWorld)
-- The first native map detail actor can be a stale actor whose controller is
-- not bound. A second, active UIMap component still exposes its map widget.
full.clear();menu.viewport=false;foundMenus={}
local component=object("UIMap")
component._widget={obj=menu}
function component:GetWorld() return containerWorld end
components={component}
assert(full.refresh().widget==menu)
