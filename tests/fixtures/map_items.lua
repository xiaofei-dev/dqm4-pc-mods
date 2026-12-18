local module_path = scripts .. "/mapitems.lua"
local info,roofResult = {}
package.loaded.fullmap_chests = {collectibleInfo=function(key) return info[key] end, areaFor=function() end}
package.loaded.forest_roof={snapshot=function(scene,player)
    assert(scene.scope.sheet=="wm005_field_00" and player)
    if roofResult=="unavailable" then error("fixture: streaming roof registry") end
    return roofResult
end}
local M = dofile(module_path)
local registered, class, live, queryCount = {}, {}, {}, {}
local world
local parents = {FieldTresureBoxObject="FieldExamineBase", FieldBookshelfObject="FieldExamineBase",
    FieldClosetObject="FieldExamineBase", FieldPotObject="FieldExamineBase",
    FieldFlower="FieldPlantBase", FieldCampRoot="FieldPlantBase"}
PropertyTypes = {IntProperty = "int32", ByteProperty = "byte", StrProperty="FString"}
local nextId = 1
local function object(kind, values)
    local v = values or {}
    v.kind, v.id = kind, nextId
    nextId = nextId + 1
    function v:GetAddress() return self.id end
    function v:IsValid() return true end
    function v:IsActorBeingDestroyed() return self.dying end
    function v:IsA(k) return self.kind == k.kind or parents[self.kind] == k.kind end
    function v:GetOuter() return self.outer end
    function v:GetLevel() return self.level or self.outer end
    function v:GetWorld() return self.world or world end
    function v:GetFName() return {ToString=function() return self.name or self.kind end} end
    function v:GetFullName() return self.path or (self.name or self.kind) end
    function v:WasRecentlyRendered() return self.rendered or false end
    function v:GetActorEnableCollision() return self.collision == true end
    function v:K2_GetActorLocation() return self.pos end
    return v
end
function StaticFindObject(path)
    local name = path:match("[^%.]+$")
    if not class[name] then class[name] = object(name) end
    return class[name]
end
function FindAllOf(name)
    queryCount[name]=(queryCount[name] or 0)+1
    local result={}
    for _,obj in ipairs(live) do
        if obj:IsA(class[name]) and not (obj.exactOnly and obj.kind~=name) then result[#result+1]=obj end
    end
    return result
end
function RegisterCustomProperty(spec)
    assert(not registered[spec.Name] and (spec.Type == "int32" or spec.Type == "byte" or spec.Type=="FString"))
    registered[spec.Name] = spec
end
local function ref(x) return { get = function() return x end } end
local function array(values)
    local list = values or {}
    return setmetatable(list, {__index = {ForEach = function(self, cb)
        for i,v in ipairs(self) do cb(i,ref(v)) end
    end}})
end
local entries = {}
local registry = object("Registry", {_items={ForEach=function(_, cb)
    for k,v in pairs(entries) do cb(ref(k),ref({actor=v})) end
end}})
local manager = object("Manager", {_registory=registry,_drop_items=array()})
local map = object("FieldMapLevel", {_field_map_level_data={field_item_manager=manager}})
local mapLevel = object("Level", {bIsVisible=true,LevelScriptActor=map})
local fieldLevel = object("Level", {bIsVisible=true})
local room = object("Level",{bIsVisible=true})
world = object("World", {Levels=array({mapLevel, fieldLevel, room})})
local function pos(x,y,z) return {X=x,Y=y,Z=z} end
local player = object("Player", {pos=pos(0,0,5)})
local areas = array()
local data = object("FieldData", {player=player, field_area_info=object("Areas",{_area_rect_array=areas})})
fieldLevel.LevelScriptActor = object("LevelField", {_level_field_data=data})
local function actor(kind)
    return object(kind, {outer=room, pos=pos(10,2,6), bHidden=false, collision=true,
        MinimapExplorerExamineState=0,MinimapExplorerContactState=0,MinimapExplorerFieldEligible=1})
end
local function markers(chests,gather)
    return M.snapshot(world,chests~=false,gather~=false)
end
-- The town owns several distinct indoor sheets. A post-story room may
-- reuse the original placement key. Exercise registry and direct discovery.
do
    local names=require("field_map_names")
    local db=package.loaded.fullmap_chests
    local oldArea=db.areaFor
    db.areaFor=function(c) return names[c.mapId] end
    local town=object("World",{name="PL_wm000_Town_After",Levels=array({room})})
    local ctx={fieldWorld=town,sheetKey="wm000_Town_Bar_After",mapId=72,isMinimap=true}
    local function scan() return M.snapshot(world,false,true,ctx) end
    local function potAt(id)
        local p=actor("FieldPotObject")
        p.world=town
        p.MinimapExplorerPlacementId=names[id].."!jar"
        info[p.MinimapExplorerPlacementId]={symbol="ツボ",item="seed"}
        return p
    end
    local bar,shop,stale=potAt(14),potAt(15),potAt(14)
    stale.world=object("World",{name=town.name})
    stale.outer=object("Level",{bIsVisible=true})
    live={bar,shop,stale}
    entries={bar,shop,stale}
    M.reset()
    local rows=scan()
    assert(#rows==1 and rows[1].placementId==names[14].."!jar","postgame bar must retain the original loot key")
    entries={}
    mapLevel.bIsVisible=false
    assert(#scan()==1,"a missing room registry must not hide a live pot")
    bar.MinimapExplorerExamineState=1
    assert(#scan()==0,"a searched pot cannot be restored by the original placement")
    bar.MinimapExplorerExamineState=0
    room.bIsVisible=false
    assert(#scan()==0)
    room.bIsVisible=true
    ctx.sheetKey,ctx.mapId="wm000_Town_Shop_After",73
    assert(#scan()==1 and scan()[1].placementId==names[15].."!jar")
    ctx.sheetKey,ctx.mapId="wm000_Town_Bar_After",72
    bar.MinimapExplorerPlacementId=nil
    player._object_access=object("ObjectAccess",{_colliding_access_actor_list=array({bar})})
    room.path="Level /Game/PL_wm000_Town_Bar_After.PersistentLevel"
    M.reset()
    assert(#scan()==1,"the current room overrides its shared parent")
    room.path="Level /Game/PL_wm000_Town_Shop_After.PersistentLevel"
    M.reset()
    assert(#scan()==0,"the shared parent cannot admit a different room")
    room.path=nil
    M.reset()
    assert(#scan()==1,"allow a local overlapping pot on the shared town level")
    player._object_access=nil
    assert(#scan()==0,"no interaction evidence for an unregistered decoration")
    mapLevel.bIsVisible=true
    entries={bar}
    assert(#scan()==1,"registered keyless pot")
    entries={}
    local farm=potAt(20)
    local arrow=object("NiagaraComponent",{IsActive=function() return true end,IsVisible=function() return true end})
    farm._access_actor_component=object("AccessActorComponent",{_cursor_icon=arrow})
    town.name="PL_wm000_Farm_After"
    ctx.sheetKey,ctx.mapId="wm000_Farm_After",78
    live={farm,shop}
    M.reset()
    assert(#scan()==1 and scan()[1].placementId==names[20].."!jar")
    assert(scan()[1].potPrompt and not scan()[1].potGlow,"the postgame farm keeps the original ID and current prompt")
    arrow.IsVisible=function() return false end
    local distant=scan()[1]
    assert(distant.reusedPot and not distant.potPrompt,"an old reward key is independent of proximity")
    for _,prop in ipairs({"bHidden","collision","MinimapExplorerExamineState"}) do
        local saved=farm[prop]
        farm[prop]=not saved
        if prop=="MinimapExplorerExamineState" then farm[prop]=10 end
        local unavailable=scan()[1]
        assert(not unavailable or not unavailable.reusedPot,"not a live reused pot: "..prop)
        farm[prop]=saved
    end
    farm.MinimapExplorerPlacementId=names[78].."!jar"
    entries={farm}
    assert(not scan()[1].reusedPot,"current reward IDs must still respect their own opened flag")
    entries={}
    town.name="PL_wm001_Field_00_After"
    ctx.sheetKey,ctx.mapId="wm001_Field_00_After",62
    live={potAt(0),farm}
    M.reset()
    assert(#scan()==1 and scan()[1].placementId==names[0].."!jar")
    db.areaFor=oldArea
    live={}
    M.reset()
end
entries[13], entries[99] = actor("FieldTresureBoxObject"), actor("FieldContactGetObject")
assert(#markers()==2)
assert(#markers(false,true)==1 and markers(false,true)[1].kind=="gather")
assert(#markers(true,false)==1 and markers(true,false)[1].kind=="chest")
local id = markers(false,true)[1].id
entries[99].MinimapExplorerContactState=1
assert(#markers()==1)
entries[99]=nil
assert(#markers()==1)
entries[99]=actor("FieldContactGetObject")
assert(#markers()==2 and markers(false,true)[1].id==id)
-- A map reload creates new actors, with chest state reconstructed from the save.
entries[13].MinimapExplorerExamineState=1
assert(#markers()==1)
M.reset()
entries[13]=actor("FieldTresureBoxObject")
entries[13].MinimapExplorerExamineState=10
assert(#markers()==1 and markers()[1].kind=="gather")
-- Stream-out and re-entry. Pending destruction, hidden actors and temporary
-- monster drops must not survive in the snapshot.
mapLevel.bIsVisible=false
assert(#markers()==0)
mapLevel.bIsVisible=true
room.bIsVisible=false
assert(#markers()==0)
room.bIsVisible=true
entries[99].dying=true
assert(#markers()==0)
entries[99].dying=false
entries[99].bHidden=true
assert(#markers()==1) -- ordinary distance culling is independent of availability
entries[99].MinimapExplorerFieldEligible=0
assert(#markers()==0)
entries[99].MinimapExplorerFieldEligible=1
entries[99].bHidden=false
manager._drop_items[1]=entries[99]
assert(#markers()==0)
manager._drop_items[1]=nil
assert(#markers()==1)
-- Two native area volumes with the same footprint but disjoint heights.
local function zone(label,x,z)
    local a=object("Area",{outer=room})
    a._field_map_area_id_str={ToString=function() return label end}
    function a:GetActorBounds(_,c,e)
        c.X,c.Y,c.Z=x,0,z
        e.X,e.Y,e.Z=50,50,20
    end
    return a
end
areas[1],areas[2],areas[3]=zone("lower",0,0),zone("upper",0,100),zone("ridge",100,100)
entries[99].pos=pos(5,0,100)
-- The area list can be rebound during a streamed floor change.
local previousTime,each=os.time,areas.ForEach
local now=100
os.time=function() return now end
areas.ForEach=function() error("area list not ready") end
assert(#markers()==1)
areas.ForEach=each
now=now+3
assert(#markers()==0)
os.time=previousTime
player.pos=pos(0,0,100)
assert(#markers()==1)
player.pos=pos(0,0,0)
entries[99].pos=pos(100,0,100)
assert(#markers()==1) -- adjacent elevated areas are still visible
-- One broad trigger and two sub-volumes can all share the same label.
-- Raw rows are shared with the full map; the mini predicate covers the
-- design/UV rows merged later as well as field actors and gathering spots.
local mini={isMinimap=true, sheetKey="wm005_Field_00", fieldWorld=world,
    minX=-100,maxX=100,minY=-100,maxY=100}
local overview={isFullMap=true, sheetKey=mini.sheetKey,fieldWorld=world}
local function readMini()
    local rows=M.snapshot(world,true,true,mini)
    return assert(mini.onMinimapFloor), rows
end
areas[1],areas[2]=zone("forest",0,0),zone("forest",0,100)
areas[4]=zone("forest",0,50)
areas[4].GetActorBounds=function(self,_,c,e)
    c.X,c.Y,c.Z=0,0,50
    e.X,e.Y,e.Z=300,300,200
end
entries[99].pos=pos(5,0,100)
M.reset()
local allows,raw=readMini()
assert(#raw==1 and #M.snapshot(world,true,true,overview)==1)
assert(allows(5,0,0) and not allows(5,0,100) and not allows(nil,nil,nil,0.5,0.5))
player.pos=pos(0,0,100)
allows=readMini()
assert(allows(5,0,100) and not allows(5,0,0))
areas[4]=nil
areas[1],areas[2]=zone("lower",0,0),zone("upper",0,100)
player.pos=pos(0,0,0)
entries[99].pos=pos(100,0,100)
local broken = zone("unavailable",100,100)
function broken:GetActorBounds() error("simulated missing optional bounds") end
areas[4]=broken
assert(#markers()==1) -- item markers survive a failed optional floor probe
allows=readMini()
assert(not allows(0,0,100))  -- A faulty neighbouring trigger must not disable the pair.
areas[1],areas[2],areas[3],areas[4] = nil,nil,nil,nil
-- Forest case from the report. A path at +1001 cm crosses the low path
-- on the same XY sheet; adjacent hills climb more gradually.
allows=readMini()
assert(not allows(85,40,1001) and not allows(0,0,nil))
assert(allows(150,0,120) and allows(1200,0,600) and allows(3000,0,1001))
player.pos=pos(85,40,1001)
allows=readMini()
assert(not allows(0,0,0) and allows(85,40,1001))
-- Prefer actual brush membership to estimated grade in either direction.
roofResult=function(x) if x==85 then return false elseif x==86 then return true end end
allows=readMini()
assert(not allows(85,40,1001) and allows(86,40,0))
-- A broad area includes both walkways and an unrelated third volume is
-- above it. This makes the generic area heuristic return a false positive.
-- The forest roof's more specific classification must win for the bag.
areas[1],areas[2]=zone("forest",85,500),zone("canopy",85,3000)
areas[1].GetActorBounds=function(self,_,c,e)
    c.X,c.Y,c.Z=85,0,500
    e.X,e.Y,e.Z=100,100,1000
end
allows=readMini()
assert(not allows(85,40,500), "broad area overrode the forest bag's other-floor ownership")
areas[1],areas[2]=nil,nil
roofResult=function() error("fixture: streamed-out roof volume") end
allows=readMini()
assert(not allows(86,40,0) and allows(85,40,1001))
roofResult="unavailable"
allows,raw=readMini()
assert(#raw==1 and not allows(86,40,0) and allows(85,40,1001))
roofResult=nil
mini.sheetKey="wm001_Field_00"
M.snapshot(world,true,true,mini)
assert(mini.onMinimapFloor==nil)                         -- Native-only on an ordinary outdoor map.
-- Temple bridge and lower passage share the same sheet and have no
-- separate area triggers. Test both directions and a heightless placement.
do
    local layer=package.loaded.forest_roof
    mini.sheetKey="wm005_Dungeon01_00"
    overview.sheetKey=mini.sheetKey
    mini.radius,mini.pxX,mini.pxY,mini.zoomX,mini.zoomY=120,.1167,.1167,1/1.8,1/1.8
    layer.stackedPaths=function(scene,x,y,z,radius)
        assert(scene.scope.sheet=="wm005_dungeon01_00" and radius>=1900)
        return function(tx,ty,tz) return tx==950 and tz and math.abs(tz-z)>280 end
    end
    for _,height in ipairs({0,500}) do
        player.pos=pos(0,0,height)
        local allow=readMini()
        assert(allow(40,20,height) and allow(950,20,height))
        assert(not allow(950,20,500-height) and not allow(40,20,500-height))
        assert(allow(900,0,500-height) and allow(10,20,nil))
        M.snapshot(world,true,true,overview)
        assert(overview.onFieldFloor(950,20,height) and not overview.onFieldFloor(950,20,500-height))
    end
    layer.stackedPaths=nil
    mini.radius=nil
    local fallback=readMini()
    assert(fallback(60,0,500) and not fallback(60,0,0) and fallback(800,0,0))
    overview.sheetKey="wm001_Field_00"
    M.snapshot(world,true,true,overview)
    assert(not overview.onFieldFloor)
end
mini.sheetKey="wm005_Field_00"
player.pos=pos(0,0,5)
entries[13], entries[99] = nil,nil
local crate, pot, noteBook, shelf = actor("FieldTresureBoxObject"),actor("FieldPotObject"),actor("FieldBookshelfObject"),actor("FieldBookshelfObject")
crate.level,crate.outer=room,object("SpawnContainer") -- may have a non-Level outer
crate.MinimapExplorerFieldEligible=0
local function key(a, n, symbol, dynamic, item)
    local k="area!"..n
    a.MinimapExplorerPlacementId={ToString=function() return k end}
    info[k]={symbol=symbol,dynamic=dynamic,item=item}
    return k
end
key(crate,"wood","緑宝箱",true,"ちいさなメダル")
key(pot,"pot","タル",false,"ちいさなメダル")
key(shelf,"book","本棚",false,"まじめの本")
key(noteBook,"lore","本棚",false,"")
local leaves,medal,dresser=actor("FieldContactGetObject"),actor("FieldContactGetObject"),actor("FieldClosetObject")
key(leaves,"leaf","葉っぱ",true,nil)
key(medal,"medal","",false,"ちいさなメダル")
key(dresser,"dresser","タンス",false,"やくそう")
-- During travel, two actors can report the same placement on different
-- levels. Check both registration orders before restoring the normal fixture.
do
    local original,oldPosition=registry._items.ForEach,player.pos
    local firstArea,secondArea=areas[1],areas[2]
    areas[1],areas[2]=zone("lower",0,0),zone("upper",0,100)
    local a,b=actor("FieldTresureBoxObject"),actor("FieldTresureBoxObject")
    registry._items.ForEach=function(_,cb)
        cb(ref(1),ref({actor=a}))
        cb(ref(2),ref({actor=b}))
    end
    for _,wood in ipairs({true,false}) do
        local symbol=wood and "茶宝箱" or "宝箱"
        key(a,"stacked",symbol,wood,"item")
        key(b,"stacked",symbol,wood,"item")
        for _,firstZ in ipairs({0,100}) do
            a.pos,b.pos=pos(12,5,firstZ),pos(12,5,100-firstZ)
            M.reset()
            for _,floor in ipairs({0,100}) do
                player.pos=pos(0,0,floor)
                for _,view in ipairs({mini,overview}) do
                    local items=M.snapshot(world,true,true,view)
                    local visible=view.onMinimapFloor or view.onFieldFloor
                    local count=0
                    for _,row in ipairs(items) do
                        if visible(row.x,row.y,row.z) then
                            assert(row.z==floor and row.wood==wood)
                            count=count+1
                        end
                    end
                    assert(count==1,"duplicate from the other floor masked the visible chest")
                end
            end
        end
    end
    registry._items.ForEach,player.pos=original,oldPosition
    areas[1],areas[2]=firstArea,secondArea
    M.reset()
end
local function byId(rows)
    local indexed={}
    for _, r in ipairs(rows) do assert(not indexed[r.id]);indexed[r.id]=r end
    return indexed
end
local function mesh(v)
    local value=object("Mesh",{visible=v})
    function value:IsVisible() return self.visible end
    return value
end
local function plant(name)
    local a=actor(name)
    a._mesh_01,a._mesh_02=mesh(true),mesh(false)
    return a
end
local bud,root=plant("FieldFlower"),plant("FieldCampRoot")
local noLoot=actor("FieldPotObject")
live={crate,pot,shelf,noteBook,bud,root,noLoot}
entries[1],entries[2],entries[3],entries[4] = pot,leaves,medal,dresser
M.reset()
local all=markers()
local found=byId(all)
assert(#all==8 and not found["area!lore"] and found["area!wood"].wood and found["area!wood"].sprite=="crate")
assert(found["area!wood"].placementId=="area!wood" and found["area!wood"].kind=="chest")
assert(found["area!pot"].sprite=="barrel" and found["area!leaf"].sprite=="leaf" and found["area!medal"].sprite=="mini-medal")
-- Placement data can name a medal in a random slot before a roll exists.
-- Keep the real container sprite until a reward is confirmed at merge time.
local medalInfo=info["area!medal"]
medalInfo.dynamic=true
for _,symbol in ipairs({"","ちいさなメダル","袋"}) do
    medalInfo.symbol=symbol
    local r=byId(markers(false,true))["area!medal"]
    assert(r and r.sprite~="mini-medal" and not r.medal)
    if symbol=="袋" then assert(r.sprite=="bag") end
end
medalInfo.dynamic,medalInfo.symbol=false,""
-- A random placement can have a different item/symbol in every slot.
info["area!lore"]={dynamic=true,medalIndices={[1]=true}}
assert(byId(markers(false,true))["area!lore"].sprite=="book")
info["area!lore"]={symbol="本棚",item=""}
local mixed=actor("FieldExamineBase")
key(mixed,"mixed",nil,true)
entries[88]=mixed
assert(not byId(markers(false,true))["area!mixed"])
info["area!mixed"].medalIndices={[3]=true}
assert(byId(markers(false,true))["area!mixed"].medalOnly)
entries[88]=nil
assert(found["area!dresser"].sprite=="dresser" and found["area!book"].sprite=="book")
assert(found["actor/"..bud.id].sprite=="lifebud" and found["actor/"..root.id].sprite=="root")
local q=queryCount.FieldExamineBase
assert(#markers(true,false)==1 and #markers(false,true)==7 and queryCount.FieldExamineBase==q)
crate.MinimapExplorerExamineState=1
assert(#markers(true,false)==0)
crate.MinimapExplorerExamineState=0
crate.bHidden=true
assert(#markers(true,false)==0) -- cannot read as a visible interaction if both native checks reject it
crate.bHidden=false
assert(#markers(true,false)==1)
bud._mesh_01.visible,bud._mesh_02.visible=false,true
root._mesh_01.visible,root._mesh_02.visible=false,true
leaves.MinimapExplorerContactState=1
assert(#markers(false,true)==4)
leaves.MinimapExplorerContactState=0
assert(#markers(false,true)==5) -- game respawned the gathering spot
for id,sprite in pairs({["鉱石"]="ore",["ビン"]="bottle",["袋"]="bag",["ツボ"]="pot"}) do
    info["area!leaf"].symbol=id
    assert(byId(markers())["area!leaf"].sprite==sprite)
end
-- A stall can stream in before its pots reach the item registry. Exercise
-- both kinds of native discovery while other registered items are present.
do
    local fieldPot,contact=actor("FieldPotObject"),actor("FieldContactGetObject")
    fieldPot.exactOnly=true
    key(fieldPot,"stall","ツボ",false,"herb")
    key(contact,"contact-pot","ツボ",true,nil)
    local prompt=object("NiagaraComponent",{active=true,visible=true})
    function prompt:IsActive() return self.active end
    function prompt:IsVisible() return self.visible end
    local indicated=actor("FieldPotObject")
    indicated._access_actor_component=object("AccessActorComponent",{_cursor_icon=prompt})
    local pending=actor("FieldPotObject")
    local access=object("AccessActorComponent")
    function access:GetOwner() return pending end
    local overlapping=array({access,fieldPot,pot,noteBook})
    player._object_access=object("ObjectAccess",{_colliding_access_actor_list=overlapping})
    live={fieldPot,contact,indicated,noLoot,pot}
    M.reset()
    local function scan() return markers(false,true) end
    local function has(row) return byId(scan())["actor/"..row.id] end
    local rows=scan()
    assert(byId(rows)["area!contact-pot"],"a partial registry must not suppress a contact pot")
    assert(byId(rows)["area!stall"] and has(indicated) and has(pending) and not has(noLoot))
    assert(not has(indicated).potGlow and not has(pending).potGlow)
    assert(#rows==8,"registry, prompt, overlap and class scans must not duplicate a pot")
    assert(byId(rows)["area!stall"].potPrompt and has(indicated).potPrompt and has(pending).potPrompt)
    assert(not byId(rows)["area!pot"].potPrompt,"a barrel in the interaction list stays a barrel")
    entries[500]=fieldPot
    rows=scan()
    assert(#rows==8 and byId(rows)["area!stall"].potPrompt,"overlap after registry must reach the same pot")
    assert(#M.snapshot(world,false,false)==0)
    local q=queryCount.FieldPotObject
    overlapping[1]=pending
    assert(has(pending) and queryCount.FieldPotObject==q)
    pending.MinimapExplorerExamineState=1
    assert(not has(pending))
    pending.MinimapExplorerExamineState=0
    pending.bHidden=true
    assert(not has(pending))
    pending.bHidden=false
    pending.collision=false
    assert(not has(pending))
    pending.collision=true
    pending.world=object("World")
    assert(not has(pending))
    pending.world=nil
    player._object_access=nil
    prompt.active=false
    assert(not has(pending) and not has(indicated))
    assert(byId(scan())["area!stall"],"a concrete pot must survive when the base enumeration omits it")
    prompt.active,prompt.visible=true,false
    assert(not has(indicated))
    prompt.visible=true
    local function stall() return byId(scan())["area!stall"] end
    assert(not stall().potPrompt,"overlap must not persist after leaving the pot")
    fieldPot._access_actor_component=object("AccessActorComponent",{_cursor_icon=prompt})
    assert(stall().potPrompt and not stall().potGlow,"registered cursor confirms interaction only")
    fieldPot.bHidden=true
    assert(not stall() or not stall().potPrompt)
    fieldPot.bHidden,fieldPot.collision=false,false
    assert(not stall() or not stall().potPrompt)
    fieldPot.collision=true
    for _,state in ipairs({1,10}) do
        fieldPot.MinimapExplorerExamineState=state
        assert(not stall(),"opening and broken pots cannot be restored")
    end
    fieldPot.MinimapExplorerExamineState=0
    entries[500]=nil
    assert(stall().potPrompt,"world scan should also recognize a known placement's prompt")
    fieldPot._access_actor_component=nil
    indicated._access_actor_component._in_item_icon=prompt
    indicated._access_actor_component._cursor_icon=nil
    assert(has(indicated).potGlow)
    indicated.MinimapExplorerExamineState=10
    assert(not has(indicated))
    fieldPot.MinimapExplorerPlacementId="foreign!stall"
    info["foreign!stall"]=info["area!stall"]
    package.loaded.fullmap_chests.areaFor=function() return "area" end
    M.reset()
    assert(not byId(M.snapshot(world,false,true,{sheetKey="wm005_field_00"}))["foreign!stall"])
    package.loaded.fullmap_chests.areaFor=function() end
end
-- Missing registry, then a streamed-out level and a new world snapshot.
mapLevel.bIsVisible=false
live={leaves,actor("FieldContactGetObject"),crate}
M.reset()
assert(#markers()==2 and M.reason==nil)
room.bIsVisible=false
assert(#markers()==0 and M.reason=="Area object layer not found")
M.reset()
mapLevel.bIsVisible,room.bIsVisible=true,true
assert(#markers()==5)
-- Both level arrays can lack the field map script. A current-world chest
-- which was just rendered must be found without relying on an OUT TArray.
mapLevel.bIsVisible,room.bIsVisible=false,false
local stale=actor("FieldTresureBoxObject")
stale.world=object("World")
crate.rendered=true; stale.rendered=true
live={crate,stale}
M.reset()
local found=markers(true,false)
assert(#found==1 and found[1].id=="area!wood")
local selected="wm003_Dungeon00_01"
local physical=object("World",{name="PL_"..selected,Levels=array({})})
local pawnWorld=object("World",{name="L_Field",Levels=array({})})
local loaded=object("Level",{bIsVisible=true,path=physical.name..".PersistentLevel"})
local foreign=object("World",{name="PL_wm003_Dungeon00_00",Levels=array({})})
local claimed=object("World",{name="L_FieldPlacement_1",Levels=array({})})
crate.world,crate.level,crate.rendered=physical,loaded,false
local other=actor("FieldTresureBoxObject")
other.world,other.level,other.rendered=foreign,room,true
key(other,"other","宝箱",false,"a")
other.MinimapExplorerPlacementId="different floor!other"
local attached=actor("FieldTresureBoxObject")
attached.world=claimed
attached.level=object("Level",{bIsVisible=true,OwningWorld=physical})
key(attached,"second","宝箱",false,"a")
local cached=actor("FieldTresureBoxObject")
cached.world=physical;cached.level=loaded
cached.MinimapExplorerPlacementId="different floor!stale"
live={other,crate,attached,cached}
package.loaded.fullmap_chests.areaFor=function() return "area" end
M.reset()
local selectedRows=byId(M.snapshot(pawnWorld,true,false,{fieldWorld=physical,sheetKey=selected,mapId=30}))
assert(selectedRows["area!wood"] and selectedRows["area!second"] and not selectedRows["different floor!other"]
       and not selectedRows["different floor!stale"])
local ctx={fieldWorld=physical,sheetKey=selected,mapId=30}
local function currentRows() return byId(M.snapshot(pawnWorld,true,false,ctx)) end
local function box() return currentRows()["area!wood"] end
-- Contact/encounter can move the actor without moving its loot placement.
local x,y,z=crate.pos.X,crate.pos.Y,crate.pos.Z
crate.pos.X=x+900 -- mutate the original FVector as well as changing the actor
assert(box().x==x and box().y==y and box().z==z)
local origin={x=42,y=52,z=62}
package.loaded.fullmap_chests.placementAnchor=function(k) return k=="area!wood" and origin end
assert(box().x==42 and box().y==52 and box().z==62)
origin=nil;crate.pos=pos(700,800,20)
assert(box().x==42) -- latest trusted placement survives temporary streaming gaps
crate.MinimapExplorerExamineState=8;assert(not box())
crate.MinimapExplorerExamineState=10;assert(not box())
-- A new, eligible generation after collection can acquire its own position.
crate.MinimapExplorerExamineState=0;assert(box().x==700)
crate.pos=pos(0,0,0);assert(not box()) -- detached, rootless transient
crate.RootComponent=object("SceneComponent");assert(box().x==0 and box().y==0)
-- When two sets of returned actor handles overlap, emit one pin per placement.
local duplicate=actor("FieldTresureBoxObject")
duplicate.world,duplicate.level,duplicate.MinimapExplorerPlacementId=physical,loaded,"area!wood"
live={crate,duplicate,attached};M.reset();assert(#M.snapshot(pawnWorld,true,false,ctx)==2)
-- An actor reusing the address must not inherit the earlier instance's anchor.
crate.name="NewBox";crate.pos=pos(123,456,20);assert(box().x==123)
crate.pos=pos(999,999,0);M.reset();assert(box().x==999)
-- Alternating between the field proxy and the full map must not force a
-- global UObject scan for each view. Visibility still depends on the scope.
local sources=require("field_sources")
local proxyOnly=actor("FieldTresureBoxObject")
proxyOnly.world=pawnWorld
live={crate,proxyOnly}
M.reset()
local priorScans=queryCount.FieldTresureBoxObject
local function countFor(owner)
    return #sources.actors(owner,"FieldTresureBoxObject",sources.scope(owner,ctx))
end
for i=1,10 do assert(countFor(pawnWorld)==2 and countFor(physical)==1) end
assert(queryCount.FieldTresureBoxObject==priorScans+1)
ctx.fieldWorld,ctx.sheetKey=foreign,"wm003_Dungeon00_00"
assert(countFor(foreign)==0 and queryCount.FieldTresureBoxObject==priorScans+2)
print("PASS live registry, categorized resources, native placement keys, unopened crates, plant watering, respawns, streaming and level-scoped discovery")
print("PASS stable chest transforms, corrected placement, post-encounter/respawn state, detached actors and duplicate IDs")
