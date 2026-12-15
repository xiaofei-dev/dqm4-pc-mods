-- A click opens the picker. A deliberate drop supplies its own destination.
-- Both go through the build editor, which validates the IDs before saving.
local tr=require("synth_locale").t
local M={}

function M.request(row,i)
    local info=row.sections[i+1]
    return {team=row.id,member=i,portrait=row.team[i],title=row.label.." · "..info.label,text=info.text}
end

function M.slot(row)
    if not row.portraitKind then return end
    local talents={}
    for i,item in ipairs(row.sections[1].talents) do talents[i]=item.text end
    return {from=row.id,portrait=row.portraitKind,title=row.label,text=table.concat(talents," / ")}
end

function M.drop(source,n)
    if source.from then
        if n~=source.from then return "buildSwap",{from=source.from,slot=n} end
    else
        return "buildApplyMember",{team=source.team,member=source.member,slot=n}
    end
end

function M.choose(model,source,destination)
    local id={team=source.team,member=source.member,slot=destination}
    local slot=model.rows[destination]
    local action={id="buildApplyMember",label=source.title,destructive=true,
        confirmTitle=tr("制作 #%d","Build #%d"):format(destination),
        confirmText=slot.label.."\n↓\n"..source.title.."\n"..source.text.."\n\n"..
            tr("仅替换此槽位，不会立即合成。","Only this slot will change. Synthesis will not start."),
        confirmLabel=tr("保存方案","Save build"),cancelLabel=tr("取消","Cancel"),confirmRole="primary"}
    return action,id
end

-- UMG captures the pointer on press. IsHovered may still point to the
-- source on release, so compare painted coordinates, including viewport
-- DPI, the window ScaleBox and scroll clipping, before accepting a drop.
local function destination(ui,library,x,y)
    local slate=library()
    local root=ui.widget.WidgetTree.RootWidget:GetCachedGeometry()
    local point=slate:LocalToAbsolute(root,{X=x,Y=y})
    local function inside(w)
        if not w then return false end
        local geom=w:GetCachedGeometry()
        local size=slate:GetLocalSize(geom)
        local p=slate:AbsoluteToLocal(geom,point)
        return p.X>=0 and p.Y>=0 and p.X<size.X and p.Y<size.Y
    end
    for n,w in ipairs(ui.memberTargets) do if inside(w) then return n end end
    if inside(ui.listScroll) then
        for n=1,4 do if inside(ui.memberRows[n]) then return n end end
    end
end

-- Sample after panel.release, which drains the native latches and certifies
-- the original press. A click (without movement) keeps the slot picker.
function M.tick(ui,physical,pointer,slate,previous)
    local drag=ui.memberDrag
    if not drag then
        if physical~=1 or ui.group.waitForRelease then return end
        for _,b in ipairs(ui.dragSources) do
            -- Some Slate checkboxes report only hover and completed clicks.
            -- Accept hover only on the physical down edge, never mid-drag.
            if b.enabled and ((b.pressed and b.armed) or
                (previous==0 and b.latch and b.mouseState=="hovered")) then
                local x,y=pointer(ui)
                if x and y then ui.memberDrag={x=x,y=y,source=b.dragSource} end
                return
            end
        end
        return
    end
    if physical~=1 then ui.memberDrag=nil end
    if physical~=1 and physical~=0 then return true end
    local x,y=pointer(ui)
    if not x or not y then
        ui.memberDrag=nil
        return true
    end
    if not drag.moved and (x-drag.x)^2+(y-drag.y)^2<36 then return end
    drag.moved=true
    local ok,n=pcall(destination,ui,slate,x,y)
    if not ok or n==drag.source.from then n=nil end
    return true,n,drag.source,x,y
end
return M
