-- A single hit-test-invisible tile travels above the whole workspace. Keep it
-- separate from help text: switching hints off must not hide drag feedback.
local U=require("mh.ui")
local M={}
local function build(ui)
    local art=ui.art
    local face=art.surface("panel",3,3,8)
    local line=U.construct("HorizontalBox")
    local icons=U.construct("SizeBox")
    U.vcenter(line:AddChildToHorizontalBox(icons))
    local badge=art.surface("off",0,0,5)
    local text=art.label("×",15,"title",true)
    badge:SetContent(text.w)
    U.pad(U.vcenter(line:AddChildToHorizontalBox(U.sized(badge,40,32))),4,0,0,0)
    face:SetContent(line)
    local scale=U.construct("ScaleBox")
    scale:SetStretch(2)
    scale:SetContent(face)
    scale:SetVisibility(U.COLLAPSED)
    local slot=ui.widget.WidgetTree.RootWidget:AddChildToCanvas(scale)
    slot:SetAutoSize(false)
    slot:SetAnchors({Minimum={X=0,Y=0},Maximum={X=0,Y=0}})
    slot:SetAlignment({X=0,Y=0})
    slot:SetPosition({X=0,Y=0})
    pcall(function() slot:SetZOrder(100) end)
    return {root=scale,slot=slot,icons=icons,text=text,badge=badge}
end

local function faces(ui,c,source)
    local list=source.portraits or {source.portrait}
    local count=math.min(4,math.max(1,#list))
    local size=source.whole and 30 or 40
    local line=U.construct("HorizontalBox")
    for i=1,count do
        local ok,icon=pcall(ui.art.portrait,list[i],size)
        if not ok or not icon then
            local index=source.from or source.member or i
            icon=U.sized(ui.art.label("#"..index,12,"sky",true).w,size,size)
        end
        U.vcenter(line:AddChildToHorizontalBox(icon))
    end
    c.icons:SetContent(line)
    c.width,c.height=(count*size+50)*ui.layout.unit,(math.max(size,32)+6)*ui.layout.unit
    c.slot:SetSize({X=c.width,Y=c.height})
    c.source,c.target=source,nil
end

local function move(c,x,y)
    if c.x==x and c.y==y then return end
    local point={X=x,Y=y}
    if c.translate~=false then
        c.translate=pcall(function() c.root:SetRenderTranslation(point) end)
    end
    if not c.translate then c.slot:SetPosition(point) end
    c.x,c.y=x,y
end

local function paint(ui,source,n,x,y,theme)
    local c=ui.dragPreview
    if not c then
        c=build(ui)
        ui.dragPreview=c
    end
    if c.source~=source then faces(ui,c,source) end
    local target=n and (source.whole and "1–4" or "#"..n) or "×"
    if c.target~=target then
        U.setText(c.text,target)
        c.badge:SetBrushColor(n and theme.green or theme.off)
        c.target=target
    end
    local v=ui.memberViewport
    local w,h=v.width/v.dpi,v.height/v.dpi
    local gap=12*ui.layout.unit
    -- Keep the pointer tip and the row under it unobstructed at all edges.
    local left=x+gap+c.width<=w and x+gap or x-gap-c.width
    local top=y+gap+c.height<=h and y+gap or y-gap-c.height
    move(c,math.max(0,math.min(w-c.width,left)),math.max(0,math.min(h-c.height,top)))
    if not c.visible then
        c.root:SetVisibility(U.HIT_TEST_INVISIBLE)
        c.visible=true
    end
end

function M.hide(ui)
    local c=ui.dragPreview
    if c then
        if c.visible then pcall(function() c.root:SetVisibility(U.COLLAPSED) end) end
        c.visible,c.source=false,nil
    end
end

function M.show(ui,source,n,x,y,theme)
    if not (x and y and source) then return M.hide(ui) end
    local drag=ui.memberDrag
    if drag.previewFailed then return end
    local tree=U.tree
    if not ui.dragPreview or ui.dragPreview.source~=source then U.tree=ui.widget.WidgetTree end
    local ok,err=pcall(paint,ui,source,n,x,y,theme)
    U.tree=tree
    if not ok then
        M.hide(ui)
        drag.previewFailed=true
        print("[SynthesisAssist] Drag preview unavailable: "..tostring(err).."\n")
    end
end
return M
