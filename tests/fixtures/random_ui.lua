-- The real Hub dispatches OnClicked through a check box latch.
props.AddChildToOverlay=props.AddChild
function props:SetHorizontalAlignment(n) self.align=n end
function props:SetClickMethod(n) self.method=n end
function props:SetRenderOpacity(n) self.opacity=n end
require('pad_input').pointer=function() return 0 end
math.randomseed(scenarioSeed,0x5549)
local rand=math.random
local function pick(list) return list[rand(#list)] end
local C=require('completed_view')
local skin=require('glass_workshop')
local raw,records,byId={monsters={},registered={}},{},{}
local trace={}
qaCounts={}
local function hit(key) qaCounts[key]=(qaCounts[key] or 0)+1 end
local function log(key) trace[#trace+1]=key end
local width,height=table.unpack(pick({{760,440},{899,549},{900,550},{920,560},
    {1140,670},{rand(760,1190),rand(440,720)}}))
P.window=function(state,_,...) return window(state,{width=width,height=height},...) end
locale.set(pick(locale.option('').values))
skin.dark=rand(2)==1
hit('locale_'..locale.current())
hit(skin.dark and 'dark' or 'light')
hit(width<900 and 'compact' or 'wide')
log(locale.current()..' '..width..'x'..height)
actions={}
for i=1,rand(6,34) do
    local a={}
    for k,v in pairs(m) do a[k]=v end
    a.id,a.favorite,a.skills=('%x'):format(0x32a00+i),true,{}
    a.nickname=pick({'F6','Gold','Gold','Twin','',string.rep('Long name ',6)})
    a.level,a.personality=rand(100),pick(books)
    a.completed=i==1 or (i>2 and rand(2)==1)
    raw.monsters[i],byId[a.id]=a,a
    if a.completed then records[a.id]={} end
end
local function settle() V.tick(); V.tick() end
local function mount(model)
    local ok,why=V.panel(pc,workspace(model,true),dispatch)
    assert(ok,why)
    settle()
end
local function roster(a)
    local model=C.model(raw,records,db,{},a.id)
    model.defaultFacet=a.completed and 'done' or 'add'
    mount(model)
    assert(V.selectedId()==a.id,'wrong individual on return '..a.id..' got '..tostring(V.selectedId()))
end
local function checked()
    local ui=assert(V.padOwner(),'lost panel')
    local id=ui.state.selected
    assert(V.selectedId()==id and not ui.state.confirm,'selection or confirmation stuck')
    local n=0
    for key,b in pairs(ui.visibleRows or {}) do
        if b.padRole=='rowSelected' then
            assert(key==id and (b.rowLook=='selected' or b.rowLook=='pad'),'stale row highlight')
            n=n+1
        else
            assert(b.rowLook~='selected','extra highlight')
        end
    end
    if id then assert(n==1,'missing selected row '..tostring(id)) end
    assert(#actions==0,'unexpected write while browsing')
    hit('checked_'..ui.state.model.screen)
    return ui,id
end
local function click(b)
    b.latch.checked=true
    settle()
end
local function move(ui,id,key)
    local filtered,index={}
    for _,r in ipairs(ui.state.model.rows) do
        local f=ui.state.facet
        if not r.disabled and (not f or f=='all' or r.facets[f]) then
            filtered[#filtered+1]=r.id
            if r.id==id then index=#filtered end
        end
    end
    assert(V.navigate(key))
    settle()
    if index and key~='page' then
        local expected=filtered[(index-1+(key=='up' and -1 or 1))%#filtered+1]
        assert(V.selectedId()==expected,'keyboard expected '..expected..' got '..tostring(V.selectedId()))
    end
    hit('key_'..key)
end
local ok,err=xpcall(function()
    local member=pick(raw.monsters)
    roster(member)
    for _=1,rand(22,38) do
        local ui,id=checked()
        local screen=ui.state.model.screen
        local op=pick({'row','row','facet','key','key','pad','guide','hub','cancel','switch','reopen'})
        log(screen..'/'..tostring(id)..' '..op)
        if op=='row' then
            local buttons={}
            for _,r in ipairs(ui.state.model.rows) do
                local b=ui.visibleRows[r.id]
                if b and b.enabled~=false and b.latch and b.inactiveRole and r.id~=id then
                    buttons[#buttons+1]={b,r.id}
                end
            end
            if #buttons>0 then
                local target=pick(buttons)
                log(target[2])
                click(target[1])
                assert(V.selectedId()==target[2],'single click lost')
                hit('single_click')
            end
        elseif op=='facet' then
            local list=ui.nav.keys.facets
            local ix=rand(#list)
            local b=list[ix]
            local f=ui.state.model.facets[ix].id
            log(f)
            if b.latch and ui.state.facet~=f then
                click(b)
                assert(V.padOwner().state.facet==f,'facet click lost')
                hit('facet_switch')
            end
        elseif op=='key' then
            local key=pick({'up','down','page'})
            log(key)
            move(ui,id,key)
        elseif op=='pad' then
            local key=pick({'up','down','left','right'})
            log(key)
            V.handlePad(key)
            settle()
            hit('pad_'..key)
        elseif op=='guide' then
            assert(V.openGuide())
            settle()
            checked()
            V.navigate(pick({'up','down'}))
            settle()
            checked()
            assert(V.guideKey(0,true))
            settle()
            assert(V.selectedId()==id,'help lost selection')
            hit('guide')
        elseif op=='hub' then
            assert(V.coverForHub(true))
            assert(V.coverForHub(false))
            settle()
            assert(V.selectedId()==id,'Hub lost selection')
            hit('hub')
        elseif op=='cancel' and id then
            assert(V.requestConfirmation({id='probe',destructive=true,label='QA',confirmTitle='QA',confirmText='QA'},id))
            V.navigate('down')
            assert(V.backFromConfirmation())
            settle()
            assert(V.selectedId()==id,'cancel lost selection')
            hit('cancel')
        elseif op=='switch' or op=='reopen' then
            if screen=='completed' then member=assert(byId[id]) end
            if op=='reopen' then
                V.close()
                assert(V.inputRestored(),'input stuck after close')
                roster(member)
            elseif screen=='completed' then
                mount(items.model(member,db,bag,{}))
            else
                roster(member)
            end
            hit(op)
        end
    end
    checked()
end,debug.traceback)
V.close()
assert(ok,table.concat(trace,' > ')..'\n'..tostring(err))
