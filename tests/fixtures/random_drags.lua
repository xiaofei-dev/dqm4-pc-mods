-- Keep the real input loop, hit testing, editor, drag preview and modal logic.
-- Only the OS pointer, widget geometry and scheduling are synthetic.
math.randomseed(scenarioSeed,0xd4)
local rand=math.random
qaCounts={}
local function hit(k) qaCounts[k]=(qaCounts[k] or 0)+1 end
local editor,teams=require("build_view"),require("build_teams")
local names=require("local_names")
local db={species={},skills={},maxPoints={}}
for id,n in pairs(names.species) do db.species[id]={name=n,rank="S"} end
for id,n in pairs(names.skills) do db.skills[id]={name=n}; db.maxPoints[id]=200 end
local builds=assert(teams.apply("team-scout",db))
local writes={}
local function dispatch(action,id)
    if action~="select" then writes[#writes+1]={action,id} end
end

props.AddChildToOverlay=props.AddChild
function props:SetHorizontalAlignment(n) self.align=n end
function props:SetClickMethod(n) self.method=n end
function props:SetRenderOpacity(n) self.opacity=n end
function props:HasMouseCapture() return self.capture==true end
function props:SetRenderTranslation(p) self.pos=p end
function props:SetZOrder(n) self.z=n end
local mx,my,physical=0,0,0
local dx,dy=rand(-1920,1920),rand(-500,500)
dpi=({1,1.25,1.5,2})[rand(4)]
function props:GetMousePositionOnPlatform() return {X=mx*dpi+dx,Y=my*dpi+dy} end
function props:GetMousePositionOnViewport() return {X=mx,Y=my} end
function props:GetCachedGeometry() return {} end
function props:IsUnderLocation() return false end
require("pad_input").pointer=function() return physical end
local frame
EngineTickAvailable=true
function LoopInGameThreadAfterFrames(n,callback) assert(n==1); frame=callback end
local window=P.window
local width,height=rand(840,1120),rand(540,720)
P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
local card=editor.model({slot=1},{monsters={}},db,{},builds)
assert(V.panel(pc,require("workshop_ui").workspace(card),dispatch))
local u
local function configure()
    if physical==0 then V.tick(); V.tick() end
    u=assert(V.padOwner())
    local function sized(h) return function() return {Y=h} end end
    u.memberTop.GetDesiredSize=sized(200)
    u.memberBottom.GetDesiredSize=sized(47)
    u.memberHeading.GetDesiredSize=sized(26)
    u.detailBox.GetDesiredSize=function() return {X=u.detailBox.width} end
    for _,row in pairs(u.memberRows) do row.GetDesiredSize=sized(29) end
end
local function sample(x,y,on,callback)
    local r=u.layout
    mx=vw/dpi/2+(r.x-r.width/2+x)*r.unit
    my=vh/dpi/2+(r.y-r.height/2+y)*r.unit
    physical=on
    if callback then return callback() end
    V.tick()
end
local function settle()
    for i=1,3 do sample(110,260,0) end
    assert(not u.memberDrag and not u.memberDrop and not u.dropSlot and not u.group.waitForRelease)
    assert(not u.dragPreview or not u.dragPreview.visible)
end
local function header(n)
    local stride=(u.layout.width-51-u.detailBox.width)/4
    return 22+(n-1)*stride+rand(2,math.floor(stride)-5),rand(219,242)
end
local function row(n)
    return rand(40,200),248+31*(n-1)+rand(1,27)
end
local function same(a,b)
    return a==b or (a and b and a.species==b.species and a.size==b.size and a.focus==b.focus
        and table.concat(a.skills)==table.concat(b.skills))
end
local function afterClick(target)
    -- A new ordinary selection must work and must not apply an old drop.
    local n=target or rand(4)
    local x,y=header(n)
    local button=u.memberHits[n]
    button.hover,button.pressed=true,true
    sample(x,y,1)
    button.checked,button.pressed=true,false
    sample(x,y,0)
    button.hover=false
    configure()
    settle()
    assert(V.selectedId()==n,"next click did not select #"..n)
    hit("next_click")
end
configure()
settle()
-- No idle input tick separates cancellation from the next genuine press.
-- A stale drag latch must be discarded, while the fresh header click selects.
local function immediate(kind)
    step="immediate "..kind
    local from=V.selectedId()
    local to=(from-1+rand(3))%4+1
    local origin=u.memberHits[from]
    local x,y=header(from)
    sample(x,y,0)
    origin.capture=true
    sample(x,y,1)
    sample(10,260,1)
    assert(u.memberDrag and u.memberDrag.moved)
    origin.capture=false
    sample(10,260,kind=="focus" and -1 or 0)
    origin.checked=true
    if kind=="select" then
        afterClick(to)
    else
        local b=u.memberHits[to]
        if kind=="hub" then assert(V.coverForHub(true)) end
        if kind=="action" then
            for _,entry in ipairs(u.group.buttons) do
                if entry.enabled and entry.latch and not entry.dragSource and not entry.pointerSafe then
                    b=entry.latch
                    break
                end
            end
            assert(b~=u.memberHits[to])
        end
        if kind=="stale" then b.checked=true end
        b.hover,b.pressed=true,true
        if kind=="hub" then physical=1; assert(V.coverForHub(false)) end
        sample(120,270,1)
        b.checked,b.pressed=true,false
        sample(120,270,0)
        b.hover=false
        settle()
        assert(V.selectedId()==from,"stale press selected a different row")
    end
    assert(#writes==0 and not V.confirming() and V.padOwner()==u)
    hit("immediate_"..kind)
end
for _,kind in ipairs({"select","focus","hub","action","stale"}) do immediate(kind) end
local modes={"swap","portrait","outside","same","gap","row_gap","focus","stale",
    "superseded","held_outside","unmoved","guide","hub","deferred","team"}
for i=#modes,2,-1 do local j=rand(i); modes[i],modes[j]=modes[j],modes[i] end
for _,mode in ipairs(modes) do
    local from=rand(#builds)
    local to=(from-1+rand(3))%4+1
    step=mode.." "..from.." -> "..to.." dpi "..dpi
    local before=#writes
    V.setHints(rand(2)==1)
    local origin=rand(2)==1 and u.memberHits[from] or u.visibleRows[from].latch
    local src
    if mode=="portrait" then
        local button=u.memberButtons[rand(#u.memberButtons)]
        origin,src=button.latch,button.dragSource
    elseif mode=="team" then origin=u.visibleRows["team-daily"].latch end
    local x,y=(rand(2)==1 and header or row)(to)
    if mode=="same" then x,y=header(from)
    elseif mode=="outside" then x,y=rand(0,18),rand(220,360)
    elseif mode=="gap" then x,y=22+(u.layout.width-51-u.detailBox.width)*rand(1,3)/4-1,230
    elseif mode=="row_gap" then x,y=110,248+31*rand(1,3)-1 end
    sample(320,420,0)
    frame=nil
    if mode=="held_outside" then sample(320,420,1) end
    origin.capture=true
    sample(320,420,1)
    local callback=frame
    if mode=="held_outside" then
        assert(not u.memberDrag)
    else
        assert(callback and u.memberDrag,"no drag on press")
    end
    if mode~="unmoved" then sample(x,y,1) end
    assert(#writes==before and not V.confirming(),"action before release")
    if mode=="guide" then
        assert(V.openGuide())
        assert(callback())
        physical=0
        assert(V.guideKey(nil,true))
        configure()
    elseif mode=="hub" then
        assert(V.coverForHub(true) and callback())
        physical=0
        assert(V.coverForHub(false))
        configure()
    elseif mode=="stale" then
        u.memberDrag.sampleAt=os.clock()-1
        sample(x,y,0)
    elseif mode=="superseded" or mode=="deferred" then
        assert(sample(x,y,0,callback) and u.memberDrop and #writes==before)
        sample(80,231,mode=="superseded" and 1 or 0)
    else
        local cb=rand(2)==1 and callback
        sample(x,y,mode=="focus" and -1 or 0,cb)
        if cb then assert(#writes==before,"frame callback dispatched") end
    end
    origin.capture=false
    physical=0
    V.tick()
    if callback then assert(callback(),"stale frame callback survived") end
    local valid=mode=="swap" or mode=="portrait" or mode=="deferred"
    if mode=="team" then
        assert(V.confirming() and #writes==before,"team overwrite without review")
        assert(V.backFromConfirmation())
    else assert(not V.confirming()) end
    configure()
    settle()
    if valid then
        assert(#writes==before+1,"expected one drop")
        local action,arg=table.unpack(writes[#writes])
        assert(arg.slot==to)
        if src then
            assert(action=="buildApplyMember" and arg.team==src.team and arg.member==src.member)
        else assert(action=="buildSwap" and arg.from==from) end
        local save,new=editor.action({},action,arg,nil,builds,db,{})
        assert(save=="save")
        for n=1,4 do
            local expected=builds[n]
            if n==to then expected=src and teams.apply(src.team,db)[src.member] or builds[from]
            elseif n==from and not src then expected=builds[to] end
            assert(same(new[n],expected),"unexpected build in slot "..n)
        end
        before=before+1
    end
    assert(#writes==before,"cancelled gesture wrote a build")
    afterClick()
    assert(#writes==before and not V.confirming(),"stale drop on next ordinary click")
    hit(mode)
end
V.close()
