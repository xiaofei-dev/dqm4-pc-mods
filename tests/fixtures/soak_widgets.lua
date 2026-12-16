-- Exercise the Hub latch and Synthesis Assist view with mock UMG widgets.
print=function(...) end
props.AddChildToOverlay=props.AddChild
function props:SetHorizontalAlignment(n) self.align=n end
function props:SetClickMethod(n) self.method=n end
function props:SetRenderOpacity(n) self.opacity=n end
require('pad_input').pointer=function() return 0 end
local C=require('completed_view')
local skin=require('glass_workshop')
local raw,records={monsters={},registered={}},{}
for i=1,16 do
    local a={}
    for k,v in pairs(m) do a[k]=v end
    a.id,a.favorite,a.skills=('%x'):format(0x32a00+i),true,{}
    a.nickname='Twin'
    a.level=i+79
    a.completed=true
    raw.monsters[i]=a
    records[a.id]={}
end
local function settle() V.tick(); V.tick() end
local function mount(model)
    local ok,why=V.panel(pc,workspace(model,true),dispatch)
    assert(ok,why)
    settle()
end
local function selected(id)
    local ui=assert(V.padOwner(),'no owner')
    assert(ui.state.selected==id and V.selectedId()==id and not ui.state.confirm,'selection lost')
    local n=0
    for key,b in pairs(ui.visibleRows or {}) do
        if b.padRole=='rowSelected' then
            assert(key==id and (b.rowLook=='selected' or b.rowLook=='pad'),'stale row highlight')
            n=n+1
        else
            assert(b.rowLook~='selected','extra highlight')
        end
    end
    assert(n==1 and #actions==0,'wrong row count or unexpected action')
    return ui
end
counts={}
local function hit(key) counts[key]=(counts[key] or 0)+1 end
local languages=locale.option('').values
local stale
function dropProbe() stale=nil end
function cycle(i)
    local mode=i%8
    locale.set(languages[(i-1)%#languages+1])
    skin.dark=(i//8)%2==0
    local small=mode<4
    local width,height=small and 760 or 1190,small and 549 or 720
    P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
    hit("locale_"..locale.current())
    hit(skin.dark and "dark" or "light")
    hit(small and "small" or "large")
    local a,b=raw.monsters[1],raw.monsters[2]
    actions={}
    local model=C.model(raw,records,db,{},a.id)
    model.defaultFacet='done'
    mount(model)
    if stale then stale.checked=true; settle(); hit('stale') end
    local ui=selected(a.id)
    watch(ui)
    watch(ui.state.model)
    local button=assert(ui.visibleRows[b.id],"no second row")
    stale=assert(button.latch)
    stale.checked=true
    settle()
    selected(b.id)
    hit("single")
    if mode%4==0 then
        assert(V.openGuide())
        settle()
        V.navigate("down")
        settle()
        assert(V.guideKey(0,true))
        settle()
        hit("guide")
    elseif mode%4==1 then
        assert(V.requestConfirmation({id='probe',destructive=true,label='QA',confirmTitle='QA',confirmText='QA'},b.id))
        assert(V.backFromConfirmation())
        settle()
        hit("cancel")
    elseif mode%4==2 then
        assert(V.coverForHub(true))
        assert(V.coverForHub(false))
        settle()
        hit("hub")
    else
        mount(items.model(b,db,bag,{}))
        local w=V.padOwner()
        local id=w.state.selected
        assert(V.navigate("down"))
        settle()
        assert(w.state.selected~=id)
        local back=C.model(raw,records,db,{},b.id)
        back.defaultFacet='done'
        mount(back)
        hit("items")
    end
    selected(b.id)
    V.close()
    assert(not V.padOwner() and V.inputRestored() and #actions==0)
    hit('closed')
end
