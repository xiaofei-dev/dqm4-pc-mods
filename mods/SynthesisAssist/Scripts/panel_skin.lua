-- Authored Slate nine-slices. Keep native colors if a texture cannot be read.
local M={}
local textures={}
local reported={}
local white={R=1,G=1,B=1,A=1}
local roles={button="chip_idle",quiet="chip_idle",step="chip_idle",coarse="chip_idle",
    primary="chip_active",selected="chip_active",tab="glass_row",even="glass_row",
    odd="glass_row",rowSelected="glass_selected",off="chip_idle"}
local states={Normal=1,Hovered=1.28,Pressed=.71,Disabled=.68}
local function report(key,message)
    if not reported[key] then
        reported[key]=true
        print("[SynthesisAssist] "..message.."\n")
    end
end

function M.reset() textures={} end
local function texture(pc,name)
    local cached=textures[name]
    if cached==false then return end
    if cached and cached:IsValid() then return cached end
    local path=package.searchpath("panel_skin",package.path)
    local dir=path and path:gsub("\\","/"):match("^(.*/)")
    if not dir then return end
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    if not lib or not lib:IsValid() then return end
    local t=lib:ImportFileAsTexture2D(pc,dir..name..".png")
    if t and t:IsValid() then textures[name]=t; return t end
    textures[name]=false
end

local function paint(brush,t,w,h,pad,brightness,alpha)
    brush.ImageSize={X=w,Y=h}
    brush.Margin={Left=pad/w,Right=pad/w,Top=pad/h,Bottom=pad/h}
    brush.ResourceObject=t
    brush.DrawAs=1
    brush.TintColor={SpecifiedColor={R=brightness,G=brightness,B=brightness,A=alpha},ColorUseRule=0}
end

function M.frame(pc,body)
    local ok=pcall(function()
        local t=assert(texture(pc,"glass_panel"))
        local brush=body.Background
        paint(brush,t,240,140,21,1,1)
        body:SetBrush(brush)
        body:SetBrushColor(white)
    end)
    if not ok then report("frame","Using native frame") end
    return ok
end

function M.button(pc,widget,role,look)
    local name=roles[role]
    if not name then return false end
    local ok=pcall(function()
        local base=assert(texture(pc,name))
        local hover=name=="glass_row" and texture(pc,"glass_selected") or base
        local style=widget.WidgetStyle
        for key,v in pairs(states) do
            local state=key=="Normal" and look=="pressed" and "Pressed"
                or key=="Normal" and look=="hovered" and "Hovered" or key
            local alpha=state=="Disabled" and .53 or (state=="Normal" and role=="tab" and .47 or 1)
            local gain=states[state]*(role=="odd" and 1.21 or 1)
            paint(style[key],state=="Hovered" and hover or base,88,32,11,gain,alpha)
        end
        widget:SetStyle(style)
        widget:SetBackgroundColor(white)
    end)
    if ok then report("ready","Glass button textures applied")
    else report("fallback","Using native button style") end
    return ok
end

return M
