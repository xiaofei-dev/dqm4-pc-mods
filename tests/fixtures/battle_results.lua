local clock, callbacks, manager, lookups = 0, {}, nil, 0
os.clock = function() return clock end
local function obj(t)
    t = t or {}
    function t:IsValid() return not self.stale end
    function t:HasAnyFlags() return self.template end
    function t:GetAddress() return tostring(self) end
    function t:IsA(c) return self.class == c.name end
    return t
end
local ws = obj({TimeDilation=2,DemoPlayTimeDilation=1})
local world = obj({PersistentLevel=obj({WorldSettings=ws})})
local function ui(show)
    local w = obj({shown=show,world=world,class="UserWidget"})
    function w:IsVisible() return self.shown end
    function w:IsInViewport() return not self.child end
    function w:GetParent() return self.parent end
    function w:GetOuter() return self.outer end
    function w:GetWorld() return self.world end
    function w:IsAnimationPlaying(a) return a.playing end
    function w:GetAnimationCurrentTime(a) return a.time end
    function w:SetPlaybackSpeed(a, n) a.rate=n end
    return w
end
local function startClip(w,key)
    local a=obj({time=0,playing=true,rate=1})
    w[key]=a
    return a
end
local function array(w)
    return {ForEach=function(_,fn) fn(1,{get=function() return w end}) end}
end
function NotifyOnNewObject(path, fn)
    local name=path:match("%.([^%.]+)$")
    assert(name and not callbacks[name],path)
    callbacks[name]=fn
end
function FindFirstOf(name)
    lookups=lookups+1
    assert(name=="BattleUIManager")
    return manager
end
function StaticFindObject(name)
    if name:find("DT_ConfigBattleSpeed") then return end
    if name:find("GameplayStatics") then return obj({GetRealTimeSeconds=function() return clock end}) end
    return obj({name=name:match("%.([^%.]+)$")})
end
function FindAllOf() error("no global enumerations") end
local battle=require("tempo.battle")
local function step(expected, delta, boost)
    clock=clock+(delta or 0.12)
    battle.tick(boost or 4)
    assert(math.abs(ws.DemoPlayTimeDilation-expected)<0.0001,
        "time "..clock..", expected "..expected..", got "..ws.DemoPlayTimeDilation)
end
local hud, results, finish, verdict, wheel, prize = ui(true),ui(false),ui(false),ui(false),ui(false),ui(false)
local member=ui(true)
local exp=startClip(member,"_exp_info_in_anim")
results._party_monster_panels=array(member)
local spin=startClip(wheel,"_in")
local get=startClip(prize,"_in")
wheel.W_Roulette_ItemPopup=prize
step(1)
callbacks.W_BattleResult_C(results)
callbacks.W_ResultDirection_Finish_C(finish)
callbacks.W_ResultDirection_Result_C(verdict)
callbacks.W_ForeignMasterRoulette_C(wheel)
callbacks.W_Roulette_ItemPopup_C(prize)
-- A late template and a hidden duplicate must not replace the live widget.
local template=ui(true)
template.template=true
callbacks.W_ForeignMasterRoulette_C(template)
callbacks.W_ForeignMasterRoulette_C(ui(false))
results.shown=true
step(1)
results.shown=false
callbacks.W_BattleTop_C(hud)
step(2.4)
callbacks.W_BattleTop_C(ui(false))
step(2.4)
ws.TimeDilation=1.2
step(1)
hud.shown=false
ws.TimeDilation=1
step(1)
results.shown=true
step(4)
exp.time=0.12
step(4)
assert(exp.rate==4)
results.shown=false
step(1)
assert(exp.rate==1)
-- The local result sequence can have a gap while the next screen loads.
finish.shown=true
step(4,1.8)
local draw,rank=ui(true),ui(false)
callbacks.W_ResultDirection_Draw_C(draw)
callbacks.W_ResultDirection_RankFluctuation_C(rank)
finish.shown=false
step(4)
draw.shown,verdict.shown=false,true
step(4)
verdict.shown,rank.shown=false,true
step(4)
rank.shown=false
step(1)
wheel.shown=true
step(4,3)
spin.time=0.48
step(4)
assert(spin.rate==1, "animation already following the accelerated world")
step(4,20)
wheel.shown=false
step(1)
prize.shown=true
step(4)
get.time=0.12
step(4)
assert(get.rate==4)
step(2,0.12,2)
assert(get.rate==2)
prize.shown=false
step(1)
assert(get.rate==1)
step(1,2.1)
wheel.shown=true
step(1)
wheel.shown=false
-- A deliberate switch to Normal, rematch, disabling Tempo and another mod's rate.
hud.shown=true
ws.TimeDilation=2
step(2.4,0.3)
ws.TimeDilation=1.2
step(1)
step(1,1)
results.shown=true
hud.shown=false
ws.TimeDilation=1
step(1)
results.shown=false
hud.shown=true
ws.TimeDilation=2
step(2.4,0.3)
results.shown=true
ws.TimeDilation=1
step(4)
step(1,0.12,1)
step(4)
ws.DemoPlayTimeDilation=0.85
step(0.85)
battle.tick(nil)
assert(ws.DemoPlayTimeDilation==0.85)
ws.DemoPlayTimeDilation=1
hud.shown,results.shown=false,false
battle.reset()
step(1)
-- A previously created roulette can be obtained from the UI manager. It may
-- be nested in a switcher, but must be attached in this world.
local switch=ui(true)
switch.class="WidgetSwitcher"
function switch:GetActiveWidget() return self.selected end
switch.parent=ui(true)
wheel.parent, wheel.child, wheel.shown=switch,true,true
callbacks.BattleUIManager(obj({template=true}))
manager=obj({_network_battle_result=obj({_ui_roulette=obj({_widget={obj=wheel}})})})
hud.shown=true
ws.TimeDilation=2
callbacks.W_BattleTop_C(hud)
step(2.4)
ws.TimeDilation=1
hud.shown=false
step(1)
switch.selected=wheel
switch.shown=false
step(1)
switch.shown=true
wheel.world=obj()
step(1)
wheel.world=world
step(4)
-- A detached wheel may still have the owning WidgetTree as its outer.
local tree=obj({class="WidgetTree",RootWidget=ui(true),host=ui(true)})
function tree:GetOuter() return self.host end
wheel.parent,wheel.outer=nil,tree
step(1)
tree.RootWidget=wheel
step(4)
tree.RootWidget=ui(true)
prize.shown=true
step(4)
prize.shown=false
callbacks.W_ResultDirection_Result_C(ui(true))
step(1) -- A presentation left behind the wheel must not extend it.
wheel.parent=switch
step(4)
world.NetDriver=obj()
step(1)
world.NetDriver=nil
step(1)
assert(lookups>0)
-- No inheritance across map travel, no delayed speed in an unrelated menu.
battle.reset()
manager=nil
step(1)
hud.shown=true
ws.TimeDilation=2
callbacks.W_BattleTop_C(hud)
step(2.4)
hud.shown=false
ws.TimeDilation=1
step(1)
callbacks.W_ForeignMasterRoulette_C(wheel)
step(1,16)
step(1)
hud.shown=true
ws.TimeDilation=2
step(2.4,0.3)
hud.shown=false
ws.TimeDilation=1
step(4)
battle.reset()
assert(ws.DemoPlayTimeDilation==1 and ws.TimeDilation==1)
local before=lookups
for i=1,100 do step(1) end
assert(before==lookups)
-- A pause can coincide with WorldSettings expiring before the result UI.
hud.shown=true
ws.TimeDilation=2
callbacks.W_BattleTop_C(hud)
callbacks.W_BattleResult_C(results)
step(2.4)
hud.shown,results.shown=false,true
ws.TimeDilation=1
exp.time=0
step(4)
exp.time=0.12
step(4)
assert(exp.rate==4)
ws.DemoPlayTimeDilation=nil
setmetatable(ws,{__index=function() error("outgoing WorldSettings") end})
ws.IsValid=function() return true end
battle.tick(nil)
assert(exp.rate==1)
