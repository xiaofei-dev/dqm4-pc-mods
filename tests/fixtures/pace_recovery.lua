-- Exercise the production game-thread callback, including its retry gate.
local function noop() end
local function object(fields)
    function fields:IsValid() return true end
    return fields
end
local function movement(id, speed)
    return object({
        _dash_speed=speed, _walk_speed=240, _move_speed=600,
        GetAddress=function() return id end,
        GetFullName=function() return "Movement." .. id end,
    })
end

local first, second, third = movement(1,700), movement(2,750), movement(3,800)
local current = first
local pawn = object({GetComponentByClass=function() return current end, IsA=function() return false end})
local gameplay = object({GetPlayerPawn=function() return pawn end})
local fail, reads, scans = false, 0, 0
package.loaded.UEHelpers = {
    GetGameplayStatics=function() return gameplay end,
    GetGameViewportClient=function()
        reads = reads + 1
        if fail then error("transient viewport error") end
        return gameplay
    end,
}
function StaticFindObject() return object({}) end
function FindAllOf(name)
    assert(name=="FieldPlayerMovementComponent")
    scans = scans + 1
    return {{IsValid=function() error("expired wrapper") end}, first, second, third}
end
local apply, travel, tick
package.loaded["modhub.client"] = {
    register=noop, tick=noop, connected=function() return true end,
    onApply=function(callback) apply=callback end,
}
package.loaded["mh.store"] = {readFile=noop}
for _, mod in ipairs({"tempo.battle","tempo.encounter","tempo.doors","scout_movement"}) do
    package.loaded[mod] = {tick=noop, reset=noop, onStart=noop, arm=noop}
end
local attempts = 0
local function tempoTick()
    attempts = attempts + 1
    if attempts <= 3 then error("outgoing world unavailable") end
end
for _, mod in ipairs({"tempo.battle","tempo.encounter","tempo.doors"}) do
    package.loaded[mod].tick = tempoTick
end
function RegisterLoadMapPreHook(callback) travel=callback end
EngineTickAvailable=true
function LoopInGameThreadAfterFrames(_, callback) tick=callback end
require("main")
local function advance(count)
    for _=1,count do assert(tick()==false) end
end

apply({runEnabled=true, ["movement.runSpeed"]=2, scoutEnabled=false},true)
advance(1)
assert(first._dash_speed==1400)
assert(first._walk_speed==240 and first._move_speed==600)
travel()
current=second
advance(1)
assert(first._dash_speed==700 and second._dash_speed==1500 and scans==1)

-- The outgoing pawn can briefly remain current or disappear before the
-- replacement is ready. Preserve a third-party write on the outgoing pawn.
travel()
advance(1)
second._dash_speed=1600
current=nil
advance(3)
current=third
advance(2)
assert(second._dash_speed==1600 and third._dash_speed==1600)
advance(30)
local baseline=reads
advance(120)
assert(reads-baseline==10 and scans==2, "steady polling changed after travel")

-- A failed disable must retry restoring the owned speed even though the
-- setting already reads 1x when the retry fires.
fail=true
apply({runEnabled=false, scoutEnabled=false},true)
advance(1)
fail=false
advance(60)
assert(third._dash_speed==800)

apply({runEnabled=false, scoutEnabled=true, speed=3},true)
reads,fail=0,true
advance(1)
fail=false
advance(59)
assert(reads==1, "scout retried before its backoff elapsed")
advance(1)
assert(reads==2, "scout waited a second time after the outer retry")
fail=true
advance(8)
assert(reads==3)
travel()
fail=false
advance(1)
assert(reads==4, "old map's scout failure delayed the next world")

-- A controller-level cooldown must not suppress the first encounter after travel.
apply({tempoEnabled=true, encounter=2, doors=2, battle=2}, true)
advance(2)
assert(attempts==3, "tempo controls retried before travel")
travel()
advance(1)
assert(attempts==6, "old tempo backoff crossed travel")
