local function obj(t)
    t=t or {}
    function t:IsValid() return not self.invalid end
    return t
end
local time = 100
os.time=function() return time end
FName=function(n) assert(n=="None"); return n end
local level=obj({bIsVisible=true, GetAddress=function() return 1 end})
local world=obj()
local scene={world=world, scope={sheet="wm005_field_00"}, visible={}}
local actor=obj({position={X=0,Y=0,Z=100}})
function actor:K2_GetActorLocation() return self.position end
local calls, scans, mode=0,0,"normal"
local brush=obj()
function brush:GetClosestPointOnCollision(p,out,bone)
    calls=calls+1
    assert(type(out)=="table" and bone=="None")
    if mode=="missing" then error("missing binding") end
    if mode=="nonconvex" then return 0 end
    if mode=="nophysics" then return -1 end
    -- Diagonal footprint. A box test alone would include its far corners.
    return math.max(0,math.abs(p.X-p.Y)-35,math.abs(p.X)-300,
        math.abs(p.Y)-300,-p.Z,p.Z-170)
end
local volume=obj({BrushComponent=brush})
function volume:GetLevel() return level end
function volume:IsActorBeingDestroyed() return self.dying end
function volume:GetActorBounds(collision,c,e,children)
    assert(not collision and not children)
    c.X,c.Y,c.Z=0,0,85; e.X,e.Y,e.Z=300,300,85
end
local volumes={volume}
package.loaded.field_sources={actors=function(w,name,s)
    assert(w==world and name=="UnderRoofVolume" and s==scene.scope)
    scans=scans+1
    return volumes
end}
local roof=require("forest_roof")
scene.scope.sheet="wm001_field_00"
assert(roof.snapshot(scene,actor)==nil and scans==0)
scene.scope.sheet="wm005_field_00"
local classify=assert(roof.snapshot(scene,actor))
assert(classify(40,30,100)==true)
assert(classify(20,20,600)==false)              -- Upper terrace above same underground corridor.
assert(classify(150,0,600)==nil)                -- Inside bounds, outside real trigger footprint.
assert(classify(500,0,600)==nil)
assert(classify(10,10,180)==nil)                 -- Small boundary/actor-pivot difference.
assert(classify(10,10,nil)==nil)
actor.position.Z=600
classify=assert(roof.snapshot(scene,actor))
assert(classify(20,20,60)==false)               -- Underground pin viewed from the terrace.
assert(classify(150,0,60)==nil)
actor.position.X=160
classify=assert(roof.snapshot(scene,actor))
assert(classify(10,10,60)==nil)                 -- Player's projected XY is outside the roof.
brush.invalid=true
assert(classify(10,10,60)==nil)
brush.invalid=false
level.bIsVisible=false
assert(roof.snapshot(scene,actor)==nil)
level.bIsVisible=true
volume.dying=true
assert(roof.snapshot(scene,actor)==nil)
volume.dying=false
mode="nophysics"; assert(roof.snapshot(scene,actor)==nil)
mode="nonconvex"; assert(roof.snapshot(scene,actor)==nil)
mode="missing"; assert(roof.snapshot(scene,actor)==nil)
local prior=calls
for _=1,50 do assert(roof.snapshot(scene,actor)==nil) end
assert(calls==prior)
time=time+12; mode="normal"; assert(roof.snapshot(scene,actor))

-- A bag sits on the upper terrace beyond the tunnel brush's XY bounds.
-- Its 400-unit rise at a 900-unit horizontal distance passes the old slope
-- allowance. The roof at the player's own point identifies the lower path.
function actor:IsOverlappingActor(other)
    assert(other==volume)
    local p=self.position
    return math.abs(p.X-p.Y)<=35 and math.abs(p.X)<=300 and math.abs(p.Y)<=300
        and p.Z>=0 and p.Z<=170
end
actor.position={X=0,Y=0,Z=100}
classify=assert(roof.snapshot(scene,actor))
assert(classify(900,64,500)==false, "upper bag leaked onto the lower forest path")
assert(classify(20,20,100)~=false, "same tunnel pickup disappeared")
actor.position={X=900,Y=64,Z=500}
classify=roof.snapshot(scene,actor)
assert(classify and classify(0,0,100)==false, "lower pickup leaked onto the forest terrace")
assert(classify(900,64,500)~=false, "upper terrace bag disappeared alongside the player")

-- Adjacent brush volumes can describe successive pieces of the same
-- sloping tunnel. The item lies above the first brush's ceiling but is
-- positively inside the second one, only 110 units higher than the player.
local nextBrush=obj()
function nextBrush:GetClosestPointOnCollision(p)
    return math.max(0,300-p.X,p.X-700,math.abs(p.Y-250)-150,170-p.Z,p.Z-310)
end
local nextVolume=obj({BrushComponent=nextBrush,GetLevel=volume.GetLevel,
    IsActorBeingDestroyed=volume.IsActorBeingDestroyed})
function nextVolume:GetActorBounds(_,c,e)
    c.X,c.Y,c.Z=500,250,240; e.X,e.Y,e.Z=200,150,70
end
volumes[2]=nextVolume
actor.position={X=0,Y=0,Z=150}
function actor:IsOverlappingActor(other) return other==volume end
classify=assert(roof.snapshot(scene,actor))
assert(classify(500,250,260)~=false, "a connected lower passage was treated as the upper terrace")

-- No roof trigger at a bridge. Project onto the native walkable surfaces
-- near the bag and the player. A simple ramp also spans 400 units in Z,
-- but has only one navigable surface at each XY.
local navMode,navCalls,navLookups="bridge",0,0
world.GetAddress=function() return 41 end
local navigation=obj()
function StaticFindObject(name)
    assert(name=="/Script/NavigationSystem.Default__NavigationSystemV1")
    navLookups=navLookups+1
    if navMode~="missing" then return navigation end
end
function navigation:K2_ProjectPointToNavigation(w,p,out,navData,filter,extent)
    assert(w==world and navData==nil and filter==nil and type(out)=="table")
    assert(extent.X==45 and extent.Y==45 and extent.Z==140)
    navCalls=navCalls+1
    local floors={}
    if navMode=="bridge" then floors={0,400}
    elseif navMode=="single-slope" then floors={p.X*0.4}
    elseif navMode=="player-column" and p.X==0 then floors={0,400} end
    for _,height in ipairs(floors) do
        if math.abs(p.Z-height)<=extent.Z then
            out.X,out.Y,out.Z=p.X,p.Y,height
            return true
        end
    end
    return false
end
local function testWalkways(playerHeight)
    local lookup=assert(roof.stackedPaths(scene,0,0,playerHeight,2000))
    assert(lookup(1000,0,400-playerHeight), "stacked upper/lower paths were not distinguished")
    local before=navCalls
    assert(lookup(1000,0,400-playerHeight) and navCalls==before)
    assert(not lookup(4000,0,400-playerHeight) and not lookup(1000,0,playerHeight) and navCalls==before)
end
testWalkways(0)
testWalkways(400)
-- The same persistent world can swap a stacked bridge for an ordinary
-- ramp in one frame. Navigation hits must belong to the active sheet.
scene.scope.sheet="wm005_dungeon01_00"
navMode="single-slope"
assert(not roof.stackedPaths(scene,0,0,0,2000)(1000,0,400))
scene.scope.sheet="wm005_dungeon01_01"
navMode="bridge"
testWalkways(0)
time=time+6; navMode="player-column"; testWalkways(0)
time=time+6; navMode="single-slope"
local slope=assert(roof.stackedPaths(scene,0,0,0,2000))
assert(not slope(1000,0,400), "normal slope with only one walkable plane was hidden")
local before=navCalls
time=time+6; navMode="bridge"
local capped=assert(roof.stackedPaths(scene,0,0,0,2000))
for i=1,35 do capped(300+i*10,0,400) end
assert(navCalls>before and navCalls-before<=12, "uncapped navigation calls per snapshot")
time=time+6; navMode="missing"; navigation.invalid=true
local unavailable=assert(roof.stackedPaths(scene,0,0,0,2000))
local lookupCount=navLookups
assert(not unavailable(900,0,400))
assert(roof.stackedPaths(scene,0,0,0,2000)==nil and navLookups==lookupCount+1)
time=time+11; navMode="bridge"; navigation.invalid=false
testWalkways(0)
