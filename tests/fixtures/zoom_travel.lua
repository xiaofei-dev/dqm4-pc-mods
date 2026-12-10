local callbacks, records, messages = {}, {}, {}
local time, serial = 0, 0
os.clock = function() return time end
function NotifyOnNewObject(path, callback) callbacks[path:match("([^%.]+)$")] = callback end
function FindFirstOf(name) return records[name] end
function StaticFindObject(path) return records[path] end
print = function(line) assert(not line:find("unavailable"), line); messages[#messages + 1] = line end

local function object(name, rate, world)
    serial = serial + 1
    local address = serial
    local value = {CustomTimeDilation = rate}
    function value:GetAddress() return address end
    function value:IsValid() return true end
    function value:GetClass() return {GetFName=function() return {ToString=function() return name end} end} end
    function value:GetWorld() return world end
    function value:GetFullName() return name .. " " .. name end
    return value
end
local world = object("World", 1)
local field, player, fade = object("LevelField", 0.5, world), object("FieldPlayer", 1.5, world), object("UIFadeActor", 0.75, world)
records.LevelField, records.UIFadeActor = field, fade
local data, changer, manager = object("LevelFieldData"), object("FieldLevelChanger"), object("LevelFieldStateManager")
data.player, data.field_level_changer, data.level_field_state_manager = player, changer, manager
field._level_field_data = data
local travel = require("tempo.doors")
local function tick(door, rula) time=time+1/60; travel.tick(door, rula) end
local function state(kind) manager._level_field_state=object("LevelFieldState_" .. kind) end
local function announce(kind)
    local play=object("FieldLevelChangeShortPlay_" .. kind)
    callbacks.FieldLevelChangeShortPlayBase(play)
    return play
end
local function clocks(rate)
    assert(field.CustomTimeDilation==0.5*rate and player.CustomTimeDilation==1.5*rate and fade.CustomTimeDilation==0.75*rate)
    assert(world.CustomTimeDilation==1)
end

tick(nil, 2)
state("MapJump")
changer._field_level_change_short_play=announce("DoorOutLevel")
tick(nil, 2); clocks(1)
changer._field_level_change_short_play=announce("WarpOutLevel")
tick(3, 2); clocks(1)
local outbound = announce("RulaOutLevel")
tick(3, 2); clocks(1) -- constructor precedes assignment
changer._field_level_change_short_play = outbound
tick(3, 2); clocks(2)
local fx=object("AppEffect", 0.75, world)
outbound._rula_effect=fx
tick(3, 2); assert(fx.CustomTimeDilation==1.5)
tick(3, 3); clocks(3); assert(fx.CustomTimeDilation==2.25)
local secondFx=object("AppEffect", 0.5, world)
outbound._rula_effect=secondFx
tick(3, 3); assert(fx.CustomTimeDilation==0.75 and secondFx.CustomTimeDilation==1.5)
secondFx.CustomTimeDilation=0.9 -- another owner changes its own effect
state("Loading"); tick(3, 3); clocks(1); assert(secondFx.CustomTimeDilation==0.9)
travel.reset()
state("MapIn")
local arrival=announce("RulaInLevel")
changer._field_level_change_short_play=arrival
arrival._rula_effect=object("AppEffect", 1, object("OtherWorld"))
tick(nil, 2); clocks(2); assert(arrival._rula_effect.CustomTimeDilation==1)
tick(3, nil); clocks(1)
changer._field_level_change_short_play=announce("InsideMapInLevel")
tick(3, nil); clocks(3)
travel.reset(); clocks(1)
world.NetDriver=object("NetDriver")
changer._field_level_change_short_play=announce("RulaInLevel")
tick(3, 2); clocks(1)
world.NetDriver=nil
changer._field_level_change_short_play=announce("RulaInLevel")
tick(nil, 2); clocks(2)
world.NetDriver=object("NetDriver")
tick(nil, 2); clocks(1)

-- A stale effect wrapper cannot prevent cleanup of the other three clocks.
world.NetDriver=nil
local travelFx=object("AppEffect", 1, world)
arrival._rula_effect=travelFx
changer._field_level_change_short_play=arrival
callbacks.FieldLevelChangeShortPlayBase(arrival)
tick(nil, 2); clocks(2)
function travelFx:IsValid() error("destroyed during travel") end
travel.reset(); clocks(1)
world.NetDriver=nil
changer._field_level_change_short_play=announce("RulaOutLevel")
tick(nil, 1); clocks(1)
tick(nil, 2)
changer._field_level_change_short_play=announce("RulaOutLevel")
tick(nil, 2); clocks(2)
travel.reset(); clocks(1)
assert(#messages==6)
