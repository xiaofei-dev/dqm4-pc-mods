-- Inspection is read-only. Drops and numbered actions use the same editor.
local M={}

function M.request(row,i)
    local info=row.sections[i+1]
    local badge=require("team_equipment").describe(info.teamStatus)
    local text=badge and (badge.."\n"..info.text) or info.text
    local guide=require("build_secondary").guide(info.card,true)
    if guide then text=text.."\n"..guide end
    if info.card then text=text.."\n"..info.card.title end
    if info.matchText then text=text.."\n"..info.matchText end
    return {team=row.id,member=i,portrait=row.team[i],title=row.label.." · "..info.label,text=text}
end

function M.slot(row)
    if not row.portraitKind then return end
    local talents={}
    for i,item in ipairs(row.sections[1].talents) do talents[i]=item.text end
    return {from=row.id,portrait=row.portraitKind,title=row.label,text=table.concat(talents," / ")}
end

function M.drop(source,n)
    if source.whole then return "buildApplyTeam",source.team end
    if source.from then
        if n~=source.from then return "buildSwap",{from=source.from,slot=n} end
    else
        return "buildApplyMember",{team=source.team,member=source.member,slot=n}
    end
end

-- A precise click lets Slate keep routing hover to drop targets while the
-- pointer moves. Ordinary buttons and confirmation latches stay DownAndUp.
function M.bind(ui,b,source,header)
    if not source then return end
    b.dragSource,b.dragHeader=source,header
    if ui.nativeDrag and b.latch then pcall(function() b.latch:SetClickMethod(3) end) end
    ui.dragSources[#ui.dragSources+1]=b
end

local function held(w) return w:IsPressed() or w:HasMouseCapture() end
local function hover(w) return w:IsHovered() end
local function check(fn,w)
    local ok,result=pcall(fn,w)
    return ok and result==true
end

-- Optional input DLL missing. Only track a press actually received by a
-- draggable widget. A native -1 (window lost focus) must always cancel.
function M.slateButton(ui)
    local previous=ui.memberDown or 0
    local drag=ui.memberDrag
    local down=false
    if drag then
        down=check(held,drag.control)
    else
        for _,b in ipairs(ui.dragSources) do
            if b.enabled and (b.pressed or check(held,b.latch or b.w)) then
                down=true
                break
            end
        end
    end
    ui.memberDown=down and 1 or 0
    return ui.memberDown,previous
end

-- GetMousePositionOnViewport is *viewport* local. The root canvas may be
-- offset and scaled independently. Prefer Slate desktop space throughout.
local function point(ui,library,x,y,platform)
    local slate,layout=library()
    if platform then return slate,platform end
    if layout then
        local valid,viewport=pcall(function() return layout:GetViewportWidgetGeometry(ui.pc) end)
        if valid and viewport then return slate,slate:LocalToAbsolute(viewport,{X=x,Y=y}) end
    end
    return slate,slate:LocalToAbsolute(ui.widget.WidgetTree.RootWidget:GetCachedGeometry(),{X=x,Y=y})
end

local function contains(slate,p,w)
    local g=w:GetCachedGeometry()
    local ok,hit=pcall(function() return slate:IsUnderLocation(g,p) end)
    if ok and type(hit)=="boolean" then return hit end
    local size=slate:GetLocalSize(g)
    local pos=slate:AbsoluteToLocal(g,p)
    return pos.X>=0 and pos.Y>=0 and pos.X<size.X and pos.Y<size.Y
end

local function hitTest(ui,library,x,y,platform)
    local valid,slate,p=pcall(point,ui,library,x,y,platform)
    return function(w)
        if not w then return false end
        if valid and p then
            local ok,hit=pcall(contains,slate,p,w)
            if ok and type(hit)=="boolean" then return hit end
        end
        -- Some UE4SS builds cannot marshal FGeometry. Only use live
        -- widget hover, never a remembered highlight from an earlier tick.
        return check(hover,w)
    end
end

local function origin(ui,inside)
    -- panel.release already sampled these controls on the press frame.
    -- Prefer Slate's actual press over a stale hover during capture.
    for _,b in ipairs(ui.dragSources) do
        if b.enabled and b.pressed and b.armed then return b end
    end
    local inList=inside(ui.listScroll or ui.listViewport)
    local pressed,hovered
    for _,b in ipairs(ui.dragSources) do
        if b.enabled then
            if (b.dragHeader or inList) and inside(b.latch or b.w) then return b end
            if check(held,b.latch or b.w) then pressed=pressed or b
            elseif b.latch and b.mouseState=="hovered" then hovered=hovered or b end
        end
    end
    -- Slate may already have captured the button before our first sample.
    return pressed or hovered
end

-- When a checkbox owns mouse capture, Slate can report only the source as
-- hovered. A cached FGeometry can also arrive as an empty struct in Lua.
-- Reconstruct the slots from the live UMG layout, independently of both.
-- Coordinates below are in design units after removing DPI, window offsets
-- and ScaleBox stretch. No estimates based on the screen resolution.
local function measure(ui)
    local r,v=ui.layout,ui.memberViewport
    local above=ui.memberTop:GetDesiredSize().Y
    local below=ui.memberBottom:GetDesiredSize().Y
    local heading=ui.memberHeading:GetDesiredSize().Y
    local details=ui.detailBox:GetDesiredSize().X
    if above<=0 or below<=0 or heading<=0 or details<=0 or r.unit<=0 or v.dpi<=0 then return end
    -- Outer padding 16/12, card inset 6, pane gap 10 and footer gap 8.
    local x,y=16+6,12+above+6
    local width=r.width-2*x-10-details
    local bottom=r.height-12-below-8-6-4
    if width<120 or bottom<=y+heading then return end
    local area={x=v.width/v.dpi/2+(r.x-r.width/2+x)*r.unit,
        y=v.height/v.dpi/2+(r.y-r.height/2+y)*r.unit,scale=r.unit,dpi=v.dpi,
        width=width,height=bottom-y,heading=heading,rows={}}
    local top=0
    for slot=1,4 do
        local row=ui.memberRows[slot]
        if row then
            local height=row:GetDesiredSize().Y
            if height<=0 then return end
            area.rows[#area.rows+1]={slot=slot,top=top,bottom=top+height}
            top=top+height+2
        end
    end
    return area
end

local function measuredSlot(ui,area,x,y)
    x,y=(x-area.x)/area.scale,(y-area.y)/area.scale
    if x<0 or x>=area.width or y<0 or y>=area.height then return end
    if y<area.heading then
        -- HorizontalBox gives each of the four Fill slots equal width,
        -- reserving the three 3-unit separators before distribution.
        local step=(area.width+3)/4
        if x%step<step-3 then return math.floor(x/step)+1,"header" end
        return
    end
    if y<area.heading+4 or not ui.listScroll or x>=area.width-12 then return end
    local ok,scroll=pcall(function() return ui.listScroll:GetScrollOffset() end)
    if not ok or type(scroll)~="number" then return end
    local offset=y-area.heading-4+scroll
    for _,row in ipairs(area.rows) do
        if offset>=row.top and offset<row.bottom then return row.slot,"row" end
    end
end

local function destination(ui,inside)
    for n,w in ipairs(ui.memberTargets) do
        if inside(ui.memberHits[n]) or inside(w) then return n end
    end
    if inside(ui.listScroll or ui.listViewport) then
        for n=1,4 do if inside(ui.memberRows[n]) then return n end end
    end
    -- Cached geometry can be empty during layout without throwing. In
    -- that case Slate's current hit path still knows which control is hot.
    for n=1,4 do
        local row=ui.visibleRows and ui.visibleRows[n]
        if check(hover,ui.memberHits[n]) or (row and check(hover,row.latch or row.w)) then return n end
    end
end

function M.highlight(ui,n,theme)
    local all=ui.memberDrag and ui.memberDrag.source.whole
    if n and all then n="team" end
    if ui.dropSlot==n then return end
    local old,selected=ui.dropSlot,ui.state.selected
    ui.dropSlot=n
    local function paint(i,on)
        local dest=ui.visibleRows[i]
        if not dest then return end
        if dest.paintRow then dest.paintRow(on and "drop" or n and "idle" or nil) end
        if dest.rail then
            dest.rail:SetBrushColor(on and theme.gold or not n and selected==i and theme.accent or theme.rail)
        end
    end
    for i,target in ipairs(ui.memberTargets) do
        local on=n=="team" or i==n
        if on or i==old or old=="team" then target:SetBrushColor(on and theme.green or theme.groupTitle) end
        if on or i==old or old=="team" or i==selected then paint(i,on) end
    end
    if type(selected)=="string" then paint(selected,false) end
end

-- Sample after panel.release drains click latches. Never begin a drag when
-- crossing a portrait with the button already down or after losing focus.
local function platformPosition(library)
    local _,layout=library()
    local p=layout:GetMousePositionOnPlatform()
    return p.X,p.Y,p
end
local function fromDesktop(ui,library,point)
    local slate,layout=library()
    local view=layout:GetViewportWidgetGeometry(ui.pc)
    local p=slate:AbsoluteToLocal(view,point)
    return p.X,p.Y
end
local function position(ui,pointer,library,drag)
    -- Use the same point for motion and hit testing. A captured viewport
    -- can report a fixed (0,0) while the desktop pointer keeps moving.
    if not drag or drag.platform then
        local ok,x,y,p=pcall(platformPosition,library)
        if ok and x and y then return x,y,p end
        if drag then return end
    end
    return pointer(ui)
end
function M.tick(ui,physical,pointer,slate,previous)
    local drag=ui.memberDrag
    if not drag then
        -- Keep one pre-capture sample. A viewport may lose the cursor on
        -- mouse-down itself, before the first pressed tick is delivered.
        if physical==0 and ui.memberViewport and not ui.padActive and not ui.group.waitForRelease then
            local vx,vy=pointer(ui)
            if vx and vy and (vx~=0 or vy~=0) then
                local ok,x,y=pcall(platformPosition,slate)
                if ok and x and y then
                    local dpi=ui.memberViewport.dpi
                    ui.memberOriginX,ui.memberOriginY=x-vx*dpi,y-vy*dpi
                end
            end
            return
        end
        if physical~=1 then ui.memberOriginX,ui.memberOriginY=nil,nil end
        if physical~=1 or previous~=0 or ui.group.waitForRelease then return end
        local x,y,platform=position(ui,pointer,slate)
        if not x or not y then return end
        local b=origin(ui,hitTest(ui,slate,x,y,platform))
        if b then
            local d={x=x,y=y,platform=platform~=nil,source=b.dragSource,control=b.latch or b.w}
            local v=ui.memberViewport
            if v then
                local ok,area=pcall(measure,ui)
                if ok then d.area=area end
                if platform and v.dpi>0 then
                    local vx,vy=pointer(ui)
                    if vx and vy and (vx~=0 or vy~=0) then
                        d.ox,d.oy=x-vx*v.dpi,y-vy*v.dpi
                    elseif ui.memberOriginX then
                        d.ox,d.oy=ui.memberOriginX,ui.memberOriginY
                    else
                        local mapped,px,py=pcall(fromDesktop,ui,slate,platform)
                        if mapped and px and py and (px~=0 or py~=0) then
                            d.ox,d.oy=x-px*v.dpi,y-py*v.dpi
                        end
                    end
                    d.dpi=v.dpi
                end
            end
            ui.memberDrag=d
        end
        return
    end
    if physical~=1 then ui.memberDrag=nil end
    if physical~=1 and physical~=0 then
        if drag.moved then print("[SynthesisAssist] member drag cancelled: lost pointer\n") end
        return true
    end
    local x,y,platform=position(ui,pointer,slate,drag)
    if not x or not y then
        ui.memberDrag=nil
        return true
    end
    -- A captured viewport can freeze at ANY point. Use one desktop origin
    -- and scale for the icon, highlight and release, even on an unmeasured page.
    local vx,vy=x,y
    if drag.ox then
        vx,vy=(x-drag.ox)/drag.dpi,(y-drag.oy)/drag.dpi
    elseif drag.platform then
        vx,vy=pointer(ui)
        if vx and vy and (vx~=0 or vy~=0) and drag.dpi then
            drag.ox,drag.oy=x-vx*drag.dpi,y-vy*drag.dpi
        end
    end
    local area=drag.area
    local moved=(x-drag.x)^2+(y-drag.y)^2>=36
    if not drag.moved and not moved then return end
    drag.moved=true
    local n,where
    if area and vx and vy and (drag.ox or vx~=0 or vy~=0) then
        n,where=measuredSlot(ui,area,vx,vy)
    else
        n=destination(ui,hitTest(ui,slate,x,y,platform))
        where="Slate"
    end
    if n==drag.source.from then n=nil end
    if physical==0 then
        print(("[SynthesisAssist] member drag %s -> %s (%s, %s)\n"):format(
            drag.source.whole and "team" or drag.source.from and "slot" or "portrait",n or "cancel",
            ui.nativeDrag and "native" or "Slate",where or "outside"))
    end
    -- The floating hint is viewport-local. Never place it in desktop space.
    if drag.platform and physical==1 then
        x,y=vx,vy
        if not x or not y or (not drag.ox and x==0 and y==0) then return true,n end
    end
    return true,n,drag.source,x,y
end
return M
