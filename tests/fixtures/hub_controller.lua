-- Use the installed Hub's own menu, navigation and model. Only the engine,
-- hardware samples and storage are stand-ins. No files in the game are written.
local props,top={},{}
local function widget(kind)
    return setmetatable({kind=kind,children={},Font={},text="",value=0}, {__index=function(_,k)
        if props[k] then return props[k] end
        if k:match("^Set") or k=="AddToViewport" or k=="RemoveFromParent" or k=="ClearChildren" then return noop end
        if k:match("^AddChild") then return function(self,child)
            self.children[#self.children+1]=child
            return widget("Slot")
        end end
    end})
end
function props:IsValid() return true end
function props:GetAddress() return self end
function props:IsInViewport() return true end
function props:IsHovered() return false end
function props:IsPressed() return false end
function props:HasKeyboardFocus() return false end
function props:Create(pc)
    local w=widget("UserWidget")
    w.WidgetTree=widget("WidgetTree")
    w.owner=pc
    top[#top+1]=w
    return w
end
function props:GetClass() return self end
function props:GetFName() return self.kind:match("([%w_]+)$") end
function props:GetChildAt(index) return self.children[1+index] end
function props:GetOwningPlayer() return self.owner end
function props:GetAllWidgetsOfClass(pc,out,cls,onlyTop)
    assert(onlyTop and cls:GetFName()=="UserWidget")
    for i,v in ipairs(top) do out[i]={get=function() return v end} end
end
function props:SetContent(w) self.child=w; self.children={w}; return widget("Slot") end
function props:SetVisibility(v) self.visibility=v end
function props:IsVisible() return self.visibility~=1 and self.visibility~=2 end
function props:GetViewportSize() return {X=1280,Y=800} end
function props:GetViewportScale() return 1 end
function props:SetIsChecked(v) self.checked=v end
function props:IsChecked() return self.checked==true end
function props:SetText(v) self.text=v end
function props:GetText() return self.text end
function props:SetValue(v) self.value=v end
function props:GetValue() return self.value end
function props:SetIgnoreMoveInput(v) self.block=v end
function props:ScrollWidgetIntoView(w) assert(w); self.last=w end
function StaticFindObject(p) return widget(p) end
function StaticConstructObject(c) return widget(c.kind) end
function FText(v) return v end
function FName(v) return v end
local buttons,clock,changes,errors=0,0,0,{}
function MH_Pad() return buttons,true end
local native=widget("PlayerController")
local Model=require("mh.model")
local function newModel(s,data) return Model.new(assert(Model.check(s)),data) end
for _,opt in ipairs(schema.options) do
    assert(opt.help and #opt.help>0, 'Missing help for '..opt.id)
end
local function checkTabs()
    assert(#schema.tabs==(schema.id=="MinimapExplorer" and 3 or 4))
    assert(schema.options[1].id=="language" and schema.options[1].global)
    assert(schema.tabs[1]==require("ui_locale").t("通用","General"))
    for _,opt in ipairs(schema.options) do
        local general=opt.id=="language" or (schema.id=="MinimapExplorer" and
            (opt.id=="medalDisplay" or opt.id=="mapLootPotsOnly"))
        assert((opt.tab==schema.tabs[1])==general,opt.id)
    end
end
checkTabs()
assert(newModel(schema,{tab="Settings"}).state.tab==schema.tabs[1])
if schema.id=="MinimapExplorer" then
    -- Loading an earlier menu must keep existing values. Newly split
    -- categories have independent defaults and survive a cold restart.
    local legacy=newModel(schema,{tab="Area map",values={zoom=1.8,mapIconSize=2.75,chests=false,gather=true,mapChests=false}})
    assert(legacy.state.tab==((hasTabAliases or schema.tabs[3]=="Area map") and schema.tabs[3] or schema.tabs[1]))
    assert(math.abs(legacy:get("zoom")-1.8)<1e-6 and legacy:get("mapIconSize")==2.75)
    assert(not legacy:get("chests") and legacy:get("gather") and not legacy:get("mapChests"))
    for _,id in ipairs({"medals","wood","containers","mapMedals","mapWood","mapContainers","mapGather"}) do
        assert(legacy:get(id)==true,id)
    end
    local ids={"medals","chests","wood","gather","containers"}
    for i,id in ipairs(ids) do
        local area="map"..id:sub(1,1):upper()..id:sub(2)
        legacy:set(id,i%2==0)
        legacy:set(area,i%2==1)
    end
    assert(legacy:get("medalDisplay")=="always")
    legacy:set("medalDisplay","focus")
    assert(legacy:get("mapLootPotsOnly")==true)
    legacy:set("mapLootPotsOnly",false)
    local restored=newModel(schema,legacy:dump())
    assert(restored:get("medalDisplay")=="focus")
    assert(restored:get("mapLootPotsOnly")==false and restored:payload().values.mapLootPotsOnly==false)
    for i,id in ipairs(ids) do
        local area="map"..id:sub(1,1):upper()..id:sub(2)
        assert(restored:get(id)==(i%2==0) and restored:get(area)==(i%2==1),id)
    end
end
local entry={id=schema.id,name=schema.name,version=schema.version,description=schema.description,schema=schema,
    model=newModel(schema,{active=true,values=values})}
local registry={entries={[entry.id]=entry},list=function() return {entry} end,flush=noop,
    -- This replay models the offline settings screen. Hub 1.2+ queries this
    -- even offline. The real pause/resume protocol is tested separately.
    pausedOnline=function(e) assert(e==entry); return false end,
    stateOf=function() return "on" end}
local refresh
function registry.changed(e)
    assert(e==entry)
    changes=changes+1
    local p=e.model:payload()
    local old=schema
    apply(p.values,p.active)
    if schema~=old then refresh=true end
end
package.loaded["mh.registry"]=registry
local U=require("mh.ui")
U.log=function(fmt,...)
    if fmt:find("could not be built") or fmt:find("action failed") then
        errors[#errors+1]=fmt:format(...)
    end
end
local menu=require("mh.menu")
local pad=require("mh.pad")
menu.hub={id="ModHub",model={state={},get=function(_,id) return id=="menu.size" and 1 or 115 end}}
if package.preload["mh.display_language"] then
    require("mh.display_language").attach(menu.hub.model)
end
menu.playerController=function() return native end
menu.clock=function() return clock end
local function frame(mask)
    clock=clock+.016
    buttons=mask
    pad.poll(nil,false)
    menu.tick()
    if refresh then
        refresh=nil
        entry.model=newModel(schema,entry.model:dump())
        entry.schema=schema
        entry.description=schema.description
        menu.schemaChanged()
    end
    assert(#errors==0,table.concat(errors," / "))
end
local function tap(mask) frame(mask); frame(0) end
local function value(id) return entry.model:get(id) end
local A,B,LB,RB,up,down,left,right=0x1000,0x2000,0x100,0x200,1,2,4,8
frame(0); frame(RB|0x40)
assert(pad.comboPressed() and pad.hasDll())
pad.consume(); menu.open(true); frame(0)
assert(menu.isOpen() and native.block and U.padCursor)
package.preload.mating_actions=assert(load(actionSource))
local room=assert(load(roomSource))()
assert(room.hubVisible(native,true),"the installed Hub window was not detected")
assert(not room.hubVisible(widget("foreign controller"),true))
if testSharedPad then
    -- A separate Lua VM runs the synthesis loop against the same samples.
    return {frame=frame,open=menu.isOpen,active=function() return entry.model.state.active end,
            visible=function(discover) return room.hubVisible(native,discover) end}
end
tap(A) -- mod list to its page
tap(A); assert(not entry.model.state.active)
tap(A); assert(entry.model.state.active)
tap(down) -- tabs
local original=value("language")
local function verifyLanguage(code)
    checkTabs()
    assert(value("language")==code and require("ui_locale").current()==code)
    assert(entry.model.state.tab==schema.tabs[1] and menu.cursorHelp()==schema.options[1].help)
    for _,opt in ipairs(schema.options) do
        if opt.id~="language" then assert(value(opt.id)==values[opt.id],opt.id) end
    end
end
local function exerciseOption(d)
    local initial=value(d.id)
    assert(not entry.model:isDisabled(d.id),d.id)
    if d.kind=="bool" then
        frame(A); frame(A); frame(0)
        assert(value(d.id)==not initial,d.id)
        tap(A)
    elseif d.kind=="range" then
        local delta=initial==d.max and -1 or 1
        tap(delta==1 and right or left)
        assert(math.abs(value(d.id)-initial-delta*d.step)<1e-6,d.id)
        tap(delta==1 and left or right)
    elseif d.id=="language" then
        assert(menu.cursorHelp()==d.help and d.help:find("LB/RB",1,true),d.id)
        local step=initial=="ko" and -1 or 1
        local expected=entry.model:stepped(d.id,step)
        tap(step==1 and right or left)
        verifyLanguage(expected)
        tap(step==1 and left or right)
        verifyLanguage(original)
    elseif d.id=="medalDisplay" then
        assert(initial=="always")
        tap(right); assert(value(d.id)=="focus")
        tap(left); tap(left); assert(value(d.id)=="manual")
        tap(right)
    else error("Unverified controller option "..d.id) end
    local restored=value(d.id)
    assert(restored==initial or (type(initial)=="number" and math.abs(restored-initial)<1e-6),d.id)
end
local checked=0
for i=1,#schema.tabs do
    if i>1 then tap(RB) end
    local tab=schema.tabs[i]
    assert(entry.model.state.tab==tab,"tab "..i)
    local before=checked
    for _,d in ipairs(schema.options) do
        if d.tab==tab then
            tap(down)
            exerciseOption(d)
            checked=checked+1
        end
    end
    assert(checked>before,"empty tab "..tab)
end
assert(checked==#schema.options and changes>=2*checked)
tap(RB); assert(entry.model.state.tab==schema.tabs[1])
tap(LB); assert(entry.model.state.tab==schema.tabs[#schema.tabs])
for i=#schema.tabs-1,1,-1 do
    tap(LB)
    assert(entry.model.state.tab==schema.tabs[i])
end
tap(down)
verifyLanguage(original)
tap(B); assert(menu.isOpen() and native.block)
tap(B); assert(not menu.isOpen() and not native.block)
assert(not room.hubVisible(native,true),"a collapsed Hub must not block synthesis")
