local clock, onHud, lookups, reads = 0, nil, 0, 0
os.clock = function() return clock end
local function object(t)
    t.IsValid = function(self) reads = reads + 1; return self.live ~= false end
    t.GetAddress = function(self) return tostring(self) end
    return t
end
local settings = object({TimeDilation=2, DemoPlayTimeDilation=1})
local world = object({PersistentLevel=object({WorldSettings=settings})})
local actor = object({GetWorld=function() return world end})
local driver = object({})
local hud = object({
    HasAnyFlags=function() return false end, GetWorld=actor.GetWorld,
    IsInViewport=function() return true end, IsVisible=function() return true end,
})
local state = object({GetClass=function()
    return {GetFName=function() return {ToString=function() return "LevelFieldState_Battle" end} end}
end})
local manager = object({_level_field_state=state})
local field = object({GetWorld=actor.GetWorld, _level_field_data=object({level_field_state_manager=manager})})
function NotifyOnNewObject(name, callback)
    if name:match("W_BattleTop_C$") then assert(not onHud); onHud = callback end
end
function FindFirstOf(name)
    if name=="BattleUIManager" then return nil end
    assert(name=="LevelField"); return field
end
function StaticFindObject() lookups=lookups+1 end
local battle = require("tempo.battle")
local function tick(expected)
    clock = clock + 0.3
    battle.tick(4)
    assert(math.abs(settings.DemoPlayTimeDilation - expected)<0.0001)
end

tick(1)
world.NetDriver = driver
onHud(hud)
tick(1)
battle.reset()
battle.arm(actor)
tick(1)
assert(lookups==0)
world.NetDriver=nil
-- A single failed lookup during travel must not disable all future battles.
local lookup=StaticFindObject
function StaticFindObject(path)
    if path:find("DT_ConfigBattleSpeed",1,true) then
        StaticFindObject=lookup
        error("data table unloading")
    end
    return lookup(path)
end
battle.arm(actor)
tick(1)
assert(StaticFindObject==lookup)
battle.reset()
battle.arm(actor)
tick(2.4)
clock=clock+0.3
battle.tick(1)
assert(math.abs(settings.DemoPlayTimeDilation-0.6)<0.0001, '1x uses normal speed while Fast is selected')
battle.tick(nil)
assert(settings.DemoPlayTimeDilation==1, 'disabling tempo should restore the native fast mode')
battle.tick(4)
battle.arm(actor)
tick(2.4)
world.NetDriver=driver
tick(1)
world.NetDriver=nil
onHud(hud)
tick(2.4)
battle.reset()
assert(settings.DemoPlayTimeDilation==1)
local before = reads
for _=1,120 do tick(1) end
assert(reads==before, "the old world's HUD was polled after travel")
onHud(hud)
tick(2.4)
-- The command HUD can expire while a fresh one is already pending.
hud.IsValid=function() error("previous HUD unloaded") end
onHud(object(setmetatable({}, {__index=hud})))
tick(2.4)
settings.DemoPlayTimeDilation=0.8
battle.reset()
tick(0.8)
