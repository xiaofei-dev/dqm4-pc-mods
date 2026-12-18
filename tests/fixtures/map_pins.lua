local module_path = scripts .. "/map_pins.lua"
local allocated, writes = 0, 0
local widget = {}
widget.__index = widget
function widget:IsValid() return true end
function widget:GetAddress() return self.addr end
function widget:GetParent() return self.parent end
function widget:GetOuter() return self.outer end
function widget:RemoveFromParent()
    if self.parent then
        for i, child in ipairs(self.parent.children) do
            if child == self then table.remove(self.parent.children, i); break end
        end
        self.parent = nil
    end
end
local function make(kind, outer)
    allocated = allocated + 1
    return setmetatable({addr = allocated, children = {}, kind = kind, outer = outer}, widget)
end
function widget:AddChildToCanvas(child)
    child:RemoveFromParent()
    self.children[#self.children + 1] = child
    child.parent = self
    child.slot = make("slot", self)
    return child.slot
end
for _, method in ipairs({"Visibility", "Position", "BrushColor", "RenderScale", "RenderTranslation",
    "RenderTransformAngle", "RenderTransformPivot", "Alignment", "Size", "Anchors", "Offsets", "ZOrder"}) do
    widget["Set" .. method] = function(self, value) self[method] = value; writes = writes + 1 end
end
local resolved = {}
function StaticFindObject(name)
    resolved[name] = make(name)
    return resolved[name]
end
function StaticConstructObject(class, outer) return make(class.kind, outer) end

local pins = dofile(module_path)
local tree = make("WidgetTree")
local canvas = make("CanvasPanel", tree)
local ctx = {tree = tree, pinCanvas = canvas, pinScale = 1, pinAngle = 0}
local function item(id, kind, x, y) return {id = id, kind = kind, x = x, y = y, z = 0} end
local function project(_, x, y, _, padding)
    assert(padding == 10, "reserve enough room for the entire 16 x 12 chest brush")
    if x*x + y*y > (100 - padding)^2 then return end
    return x + 100, y + 100
end
local chest = item("c", "chest", 0, 0)
local gather = item("g", "gather", 90, 0)
local outside = item("o", "chest", 91, 0)
local squareOnly = item("s", "gather", 70, 70)
local records = {chest, gather, outside, squareOnly}
pins.draw(ctx, records, project)
local layer = assert(canvas.children[1])
assert(layer.Anchors == nil and layer.slot.Anchors.Maximum.X == 1 and layer.slot.Offsets.Left == 0)
assert(layer.Visibility == 3 and #layer.children == 2)
local first, second = layer.children[1], layer.children[2]
assert(#first.children == 4 and #second.children == 3)
assert(first.slot.Alignment.X == 0.5 and first.slot.Position.X == 100)
assert(second.slot.Position.X == 190 and second.children[1].RenderTransformAngle == 45)
-- No world means no texture import. The two silhouettes must still differ.
do
    local board = make("CanvasPanel",tree)
    local renderer = pins.new("chest")
    local box = item("wood","chest",35,0)
    box.wood = true
    local count,_,woods = renderer.draw({tree=tree,pinCanvas=board,pinScale=1}, {chest,box}, project)
    local marks = board.children[1].children
    assert(count==2 and woods==1)
    local red,wood=marks[1].children,marks[2].children
    assert(red[1].slot.Size.X > red[1].slot.Size.Y and #red==4)
    assert(wood[1].slot.Size.X == wood[1].slot.Size.Y)
    assert(wood[4].RenderTransformAngle==45 and wood[5].RenderTransformAngle==-45)
end
ctx.pinFrameSize = {X = 200, Y = 200}
local c, g = pins.draw(ctx, records, project)
assert(c == 1 and g == 1 and layer.slot.Alignment.X == 0.5)
assert(layer.slot.Anchors.Minimum.X == 0.5 and layer.slot.Anchors.Maximum.Y == 0.5)
assert(layer.slot.Position.X == 0 and layer.slot.Size.X == 200 and layer.slot.Size.Y == 200)
local lastAllocated, lastWrites = allocated, writes
for i = 1, 50 do pins.draw(ctx, records, project) end
assert(lastAllocated == allocated and lastWrites == writes)

ctx.pinAngle, ctx.pinScale = -48, 2
pins.draw(ctx, records, project)
assert(first.RenderTransformAngle + 48 == 0 and first.RenderScale.X * 0.5 == 1)
assert(second.RenderTransformAngle == -48 and second.RenderScale.Y == 2)
assert(second.children[1].RenderTransformAngle == 45, "shape retains its diagonal")
pins.draw(ctx, {chest}, project)
assert(first.Visibility == 3 and second.Visibility == 1)
pins.draw(ctx, {gather}, project)
assert(first.Visibility == 1 and second.Visibility == 3 and allocated == lastAllocated)

local many = {}
for i = 1, 24 do many[i] = item(tostring(i), "chest", i, 0) end
pins.draw(ctx, many, project)
assert(#layer.children == 8, "at most six new pins on a frame")
for i = 1, 4 do pins.draw(ctx, many, project) end
assert(#layer.children == 25)
layer:RemoveFromParent()
pins.draw(ctx, {chest}, project)
assert(#canvas.children == 1 and canvas.children[1] ~= layer, "reattach after native canvas reset")
local newCanvas = make("CanvasPanel", tree)
ctx.pinCanvas, ctx.tree = newCanvas, nil
pins.draw(ctx, {chest}, function() return 0, 0 end)
assert(#canvas.children == 0 and newCanvas.children[1].children[1].slot.Position.Y == 0)

local full = pins.new('chest')
local fullCanvas = make("UIMapWidget._map_image_canvas", tree)
local sheet = make("NativeSheetAndFogRetainer", tree)
fullCanvas:AddChildToCanvas(sheet):SetZOrder(50)
local fullCtx = {tree = tree, pinCanvas = fullCanvas, pinZOrder = 10000, pinScale = 1,
                 centerX = 40, centerY = 70, magnification = 1}
local function fullProject(c, x, y)
    return c.centerX + x*c.magnification, c.centerY + y*c.magnification
end
local target = item("gold", "chest", 15, 20)
local mixed = {gather, target}
full.draw(fullCtx, mixed, fullProject)
local fullLayer = assert(fullCanvas.children[2])
assert(#newCanvas.children == 1 and #fullLayer.children == 1, "full map and minimap coexist")
assert(fullLayer.slot.ZOrder == 10000 and fullLayer.slot.ZOrder > sheet.slot.ZOrder)
local gold = fullLayer.children[1]
assert(#gold.children == 4 and gold.children[2].BrushColor.G == 0.69)
assert(fullLayer.Visibility == 3 and gold.Visibility == 3 and gold.children[1].Visibility == 3)
assert(gold.slot.Position.X == 55 and gold.slot.Position.Y == 90)
local allocatedWithMaps = allocated
fullCtx.centerX, fullCtx.centerY, fullCtx.magnification = -10, 25, 2
fullCtx.pinScale = 0.5
full.draw(fullCtx, mixed, fullProject)
assert(gold.slot.Position.X == 20 and gold.slot.Position.Y == 65)
assert(gold.RenderScale.X * 2 == 1 and allocatedWithMaps == allocated)
fullCtx.pinZOrder = 10001
full.draw(fullCtx, {gather}, fullProject)
assert(fullLayer.slot.ZOrder == 10001 and gold.Visibility == 1)
full.draw(fullCtx, {target}, fullProject)
assert(gold.Visibility == 3 and allocatedWithMaps == allocated)
-- Slate can resize the native map canvas while the Lua render loop is idle.
-- Compare its artwork point to the live slot centre before either redraws.
local function checkMapCentre(w,h,expectedX,expectedY)
    local slot=gold.slot
    local anchor=slot.Anchors and slot.Anchors.Minimum or {X=0,Y=0}
    local x=anchor.X*w+slot.Position.X
    local y=anchor.Y*h+slot.Position.Y
    assert(math.abs(x-expectedX)<.001 and math.abs(y-expectedY)<.001,
        ("map centre at %.2f,%.2f, expected %.2f,%.2f"):format(x,y,expectedX,expectedY))
end
local function mapPoint(c) return .25*c.anchorWidth,.75*c.anchorHeight end
fullCtx.anchorWidth,fullCtx.anchorHeight=240,120
full.draw(fullCtx,{target},mapPoint)
checkMapCentre(240,120,60,90)
local beforeNativeResize=writes
checkMapCentre(480,360,120,270)
fullCtx.anchorWidth,fullCtx.anchorHeight=480,360
full.draw(fullCtx,{target},mapPoint)
assert(writes==beforeNativeResize and allocated==allocatedWithMaps)
fullCtx.anchorWidth,fullCtx.anchorHeight=nil,nil
full.draw(fullCtx,{target},fullProject)
checkMapCentre(480,360,20,65)
checkMapCentre(240,120,20,65)
-- A mirrored fallback layer is a sibling of the artwork in the same canvas.
-- Its slot and render pivot affect the final position before parent zoom.
local function xy(x,y) return {X=x,Y=y} end
local image={Slot={},RenderTransformPivot=xy(.3,.6),RenderTransform={Scale=xy(1.5,1.2),Translation=xy(-15,30)}}
function image.Slot:GetAnchors() return {Minimum=xy(.5,.25),Maximum=xy(.5,.25)} end
function image.Slot:GetAlignment() return xy(.25,.8) end
function image.Slot:GetOffsets() return {Left=15,Top=-21,Right=400,Bottom=200} end
fullCtx.anchorWidth,fullCtx.anchorHeight,fullCtx.mirrorImage=400,200,image
local function paintedMark()
    local s,m=fullLayer.slot,gold.slot
    local a,p=fullLayer.RenderTransformPivot,fullLayer.RenderTranslation
    local x=s.Anchors.Minimum.X*800+s.Position.X-s.Alignment.X*s.Size.X
    local y=s.Anchors.Minimum.Y*600+s.Position.Y-s.Alignment.Y*s.Size.Y
    return x+s.Size.X*a.X+(m.Anchors.Minimum.X*s.Size.X+m.Position.X-s.Size.X*a.X)*fullLayer.RenderScale.X+p.X,
        y+s.Size.Y*a.Y+(m.Anchors.Minimum.Y*s.Size.Y+m.Position.Y-s.Size.Y*a.Y)*fullLayer.RenderScale.Y+p.Y
end
full.draw(fullCtx,{target},mapPoint)
local mx,my=paintedMark();assert(math.abs(mx-390)<.001 and math.abs(my-155)<.001)
local mirrorWrites=writes
full.draw(fullCtx,{target},mapPoint);assert(writes==mirrorWrites)
image.RenderTransform.Scale.X=2
full.draw(fullCtx,{target},mapPoint)
mx,my=paintedMark();assert(math.abs(mx-380)<.001 and math.abs(my-155)<.001)
fullCtx.anchorWidth,fullCtx.anchorHeight,fullCtx.mirrorImage=nil,nil,nil
full.draw(fullCtx,{target},fullProject)
assert(fullLayer.slot.Anchors.Minimum.X==0 and fullLayer.slot.Anchors.Maximum.Y==1)
assert(fullLayer.slot.Alignment.X==0 and fullLayer.slot.Offsets.Left==0)
assert(fullLayer.RenderScale.X==1 and fullLayer.RenderTranslation.Y==0)
assert(fullLayer.RenderTransformPivot.X==.5 and fullLayer.RenderTransformPivot.Y==.5)
checkMapCentre(480,360,20,65)
full.reset()
assert(#fullCanvas.children == 1 and fullCanvas.children[1] == sheet)
assert(#newCanvas.children == 1, "closing full map preserves the minimap")
full.draw(fullCtx, mixed, fullProject)
local reopened = fullCanvas.children[2]
assert(reopened ~= fullLayer and #reopened.children == 1)
pins.reset()
pins.reset()
assert(#newCanvas.children == 0 and #fullCanvas.children == 2)
full.draw(nil, {}, fullProject)
assert(#fullCanvas.children == 1 and fullCanvas.children[1] == sheet)

-- Exercise the texture-backed rendering branch used in the installed mod.
local imports = 0
function widget:ImportFileAsTexture2D(world, path)
    assert(world:IsValid() and path:match("/Icons/[%w-]+%.png$"))
    local file = assert(io.open(path, "rb"))
    assert(file:read(8) == string.char(137).."PNG"..string.char(13,10,26,10))
    file:close()
    imports = imports + 1
    local texture = make("Texture2D"); texture.path = path
    return texture
end
function widget:SetBrushFromTexture(texture) self.texture = texture end
local iconCanvas = make("CanvasPanel", tree)
local ic = {tree=tree, world=make("World"), pinCanvas=iconCanvas}
local logs = {}
local targets = {
    {kind="chest"}, {kind="chest",wood=true}, {kind="gather",sprite="leaf"},
    {kind="gather",sprite="pot"}, {kind="gather",sprite="ore"}, {kind="gather",sprite="book"}
}
local chestCount, gatherCount, woodCount = pins.draw(ic, targets, function() return 20,20 end)
assert(chestCount==2 and gatherCount==4 and woodCount==1 and imports==6)
local bank = iconCanvas.children[1].children
local expected = {"chest","crate","leaf","pot","ore","book"}
local function assertPassive(layer)
    -- No painted node can intercept the native map's drag, click or focus.
    assert(layer.Visibility==3 or layer.Visibility==1, "marker intercepts native UI input")
    for _, child in ipairs(layer.children) do assertPassive(child) end
end
assertPassive(iconCanvas.children[1])
for i,mark in ipairs(bank) do
    assert(mark.children[1].texture.path:find("/Icons/"..expected[i]..".png", 1, true))
end
pins.draw(ic, {}, function() return 20,20 end)
assert(bank[3].Visibility==1)
pins.draw(ic, {{kind="gather",sprite="leaf"}}, function() return 20,20 end)
assert(bank[3].Visibility==3 and imports==6 and bank[2].Visibility==1)
ic.radius, ic.cx, ic.cy, ic.pinCanvas = 350, 350, 350, make("HudOverlay",tree)
local close = {kind="chest",id="box1",wood=true,x=352,y=350}
local far = {kind="chest",id="box2",wood=true,x=550,y=350}
local scroll = 0
local function markerProject(_,x,y) return x-scroll,y end
pins.draw(ic,{close,far},markerProject)
local moving = ic.pinCanvas.children[1].children
local firstChest, secondChest = moving[1], moving[2]
local base = firstChest.slot.Position
assert(base.X==352 and base.Y==350 and math.abs(firstChest.RenderScale.X-1.2*350/180)<0.001)
local lastAlloc=allocated
for i=1,120 do
    scroll=i/20
    pins.reposition(ic,markerProject)
    assert(firstChest.slot.Position==base and firstChest.Visibility==3)
    assert(math.abs(base.X+firstChest.RenderTranslation.X-(352-scroll))<0.001)
    assert(base.Y+firstChest.RenderTranslation.Y==350)
end
pins.draw(ic,{far,close},markerProject)
assert(allocated==lastAlloc and secondChest.slot.Position.X==550)
assert(firstChest.slot.Position==base and firstChest.Visibility==3)
local fixedWrites=writes
pins.reposition(ic,markerProject)
assert(writes==fixedWrites)
-- In between 50 ms scans, leaving the circle must immediately hide the
-- marker. A turn back towards it reuses the existing slot and position.
local function clipped(_,x,y) if x<500 then return x-scroll,y end end
pins.reposition(ic,clipped)
assert(firstChest.Visibility==3 and secondChest.Visibility==1)
local clippedWrites=writes
pins.reposition(ic,clipped)
assert(writes==clippedWrites)
pins.reposition(ic,markerProject)
assert(secondChest.Visibility==3 and allocated==lastAlloc)
-- A new roll can promote a wooden chest to a medal and back, with no
-- change to the placement ID. Only the current icon may follow the player.
close.medal=true
local boxes,gather,_,medals=pins.draw(ic,{close,far,close},markerProject)
assert(boxes+gather==2 and medals==1,'a promoted marker must count only once')
local gold=moving[3]
assert(gold.children[1].texture.path:find("/Icons/mini-medal.png",1,true))
assert(gold.Visibility==3 and firstChest.Visibility==1 and secondChest.Visibility==3)
assert(gold.slot.ZOrder>secondChest.slot.ZOrder and gold.RenderScale.X>secondChest.RenderScale.X)
pins.reposition(ic,function(_,x,y,_,padding,r)
    local scale=(r==close and gold or secondChest).RenderScale.X
    assert(math.abs(padding-10*scale)<0.001)
    return x-scroll,y
end)
local afterMedal=allocated
close.medal=false
pins.draw(ic,{close,far},markerProject)
pins.reposition(ic,markerProject)
assert(firstChest.Visibility==3 and gold.Visibility==1 and allocated==afterMedal)
local pot={kind="gather",placementId="pot",sprite="pot",medal=true,x=340,y=330}
pins.draw(ic,{pot},markerProject)
assert(gold.Visibility==3 and firstChest.Visibility==1 and secondChest.Visibility==1 and allocated==afterMedal)
-- Passing an adjacent pot must not push it onto a ring around the player.
-- In particular, never jump to the top of the arrow when exactly centred.
local function hudXY(m)
    return m.slot.Position.X+(m.RenderTranslation and m.RenderTranslation.X or 0),
           m.slot.Position.Y+(m.RenderTranslation and m.RenderTranslation.Y or 0)
end
local mx,my=hudXY(gold)
assert(mx==pot.x-scroll and my==pot.y)
assert(pot.x==340 and pot.y==330)
pot.x,pot.y=ic.cx+scroll,ic.cy
pins.reposition(ic,markerProject)
mx,my=hudXY(gold)
assert(mx==ic.cx and my==ic.cy)
for delta=-10,10 do
    scroll=pot.x-ic.cx+delta
    pins.reposition(ic,markerProject)
    mx,my=hudXY(gold)
    assert(mx==ic.cx-delta and my==ic.cy,"a centred pot followed the player")
end
pot.x,pot.y=550,350
pins.reposition(ic,markerProject)
mx,my=hudXY(gold)
assert(mx==550-scroll and my==350 and allocated==afterMedal)
pins.draw(ic,{},markerProject)
pins.reposition(ic,markerProject)
assert(gold.Visibility==1)
pins.draw(ic,{close,far},markerProject)
fullCtx.iconSize, fullCtx.pinScale = 3,1
local hiddenReward = item("pot","gather",8,12)
local bonus = item("box","chest",1,2); bonus.medal=true
local loose = item("bag","gather",3,4); loose.medal=true
local boxes,others,_,medals = full.draw(fullCtx,{target,hiddenReward,bonus,loose},fullProject)
assert(boxes==2 and others==1 and medals==2)
local fullBank=fullCanvas.children[2].children
assert(#fullBank==3 and fullBank[1].RenderScale.X==3)
assert(fullBank[2].RenderScale.X>fullBank[1].RenderScale.X and fullBank[2].slot.ZOrder>fullBank[1].slot.ZOrder)
assert(fullBank[2].children[1].RenderTransformAngle==45 and #fullBank[2].children==3)
local pending=item("pending","gather",10,12)
pending.pendingMedal=true
local _,waiting,_,confirmed=full.draw(fullCtx,{pending},fullProject)
assert(waiting==1 and confirmed==0 and #fullBank==4)
assert(fullBank[4].slot.ZOrder>fullBank[1].slot.ZOrder and fullBank[4].slot.ZOrder<fullBank[2].slot.ZOrder)
assert(#fullBank[4].children==6 and fullBank[4].Visibility==3 and fullBank[2].Visibility==1)
pending.pendingMedal,pending.medal=nil,true
_,waiting,_,confirmed=full.draw(fullCtx,{pending},fullProject)
assert(waiting==1 and confirmed==1 and #fullBank==4)
assert(fullBank[4].Visibility==1 and fullBank[2].Visibility==3)
local encounter=item("enemy","chest",11,12)
encounter.medalEncounter=true
local traps,_,_,rewards=full.draw(fullCtx,{encounter},fullProject)
assert(fullBank[5].slot.ZOrder>fullBank[1].slot.ZOrder and fullBank[5].slot.ZOrder<fullBank[2].slot.ZOrder)
assert(traps==1 and rewards==0 and #fullBank==5 and #fullBank[5].children==4)
assertPassive(fullCanvas.children[2])
assertPassive(ic.pinCanvas.children[1])

-- Travel can retire the old canvas before a Lua wrapper can even be queried.
-- Reset must drop all motion/pool references even when native removal fails.
local staleMini, staleFull = ic.pinCanvas.children[1], fullCanvas.children[2]
local expiredReads = 0
function staleMini:IsValid()
    expiredReads = expiredReads + 1
    error("expired layer")
end
function staleFull:RemoveFromParent() error("parent already retired") end
pins.reset()
full.reset()
assert(staleFull.Visibility == 1, "failed detach left a visible old layer")
pins.reset()
pins.reposition(ic, function() error("stale marker was repositioned") end)
ic.pinCanvas, fullCtx.pinCanvas = make("HudOverlay", tree), make("CanvasPanel", tree)
for _ = 1, 3 do
    assert(pins.draw(ic, {close,far}, markerProject) == 2)
    assert(full.draw(fullCtx, {target}, fullProject) == 1)
end
assert(expiredReads == 1 and #ic.pinCanvas.children == 1 and #fullCtx.pinCanvas.children == 1)
assert(#ic.pinCanvas.children[1].children == 2 and #fullCtx.pinCanvas.children[1].children == 1)

-- Rebuilding the widget must not re-use expired texture, library or class handles.
local function expired() error("discarded map resource") end
local oldTexture = bank[2].children[1].texture
oldTexture.IsValid = expired
resolved["/Script/Engine.Default__KismetRenderingLibrary"].IsValid = expired
resolved["/Script/UMG.CanvasPanel"].IsValid = expired
local beforeReload = imports
for _ = 1, 3 do
    pins.reset()
    assert(pins.draw(ic, {close,far}, markerProject) == 2)
    local texture = ic.pinCanvas.children[1].children[1].children[1].texture
    assert(texture and texture ~= oldTexture and texture.path == oldTexture.path)
end
assert(imports == beforeReload + 1, "replacement texture was not reused")

local icons = require("map_icons")
local render = resolved["/Script/Engine.Default__KismetRenderingLibrary"]
local attempts = 0
function render:ImportFileAsTexture2D()
    attempts = attempts + 1
    error("world unloading")
end
for _ = 1, 3 do assert(not icons.texture("bag", ic.world)) end
assert(attempts == 1, "failed import retried within the same map")
render.ImportFileAsTexture2D = nil
icons.onTravel()
assert(icons.texture("bag", make("World")), "failed import poisoned the next map")
assert(imports == beforeReload + 2)
