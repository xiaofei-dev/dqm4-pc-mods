-- Full-bleed glass washes. Slate draws the rim and corners in logical units.
-- A Box brush can collapse to its centre UVs on the game's reflected brushes.
local M={}
-- Some UE4SS builds expose only the reflected UTextLayoutWidget property.
-- A missing optional layout setter must never abort a detail refresh.
function M.wrap(widget)
    if not pcall(function() widget:SetAutoWrapText(true) end) then
        pcall(function() widget.AutoWrapText=true end)
    end
    -- Allow long unbroken names to wrap inside the sheet. Only paragraph
    -- text uses this path. Preserve the height of single-line controls.
    pcall(function() widget:SetWrappingPolicy(1) end)
    pcall(function()
        widget:SetApplyLineHeightToBottomLine(false)
        widget:SetLineHeightPercentage(1.08)
    end)
    return widget
end
local window
local reported={}
local white={R=1,G=1,B=1,A=1}
local ice={.65,.94,1}
local gold={1,.88,.55}
local mint={.36,1,.85}
-- Radius, rim width, opacity, colour. Never scale these by texture size.
local edges={
    glass_panel={19,1.1,.68,ice}, glass_night={12,.9,.24,ice},
    glass_cream={12,1,.86,gold}, glass_strip={9,.75,.17,ice},
    glass_metrics={9,.75,.20,ice}, glass_tab={10,.95,.48,gold},
    glass_selected={5,1,.59,mint}, glass_row={5,.65,.09,ice},
    chip_idle={8,.85,.33,ice}, chip_active={8,1,.85,mint},
    chip_gold={8,1,.97,gold}, chip_facet={7,.9,.42,mint},
    chip_danger={8,.9,.55,gold}, chip_parchment={8,.9,.75,gold}
}
local sections={
    night="glass_night", cream="glass_cream", strip="glass_strip", metrics="glass_metrics",
}
-- Protection toggles intentionally keep both states native. Slate may retain
-- a previous texture when switching DrawAs back to a rounded box.
local roles={button="chip_idle",quiet="chip_idle",step="chip_idle",coarse="chip_idle",
    primary="chip_gold",selected="chip_active",tabActive="chip_idle",
    danger="chip_danger",remove="chip_danger",tab="glass_row",even="glass_row",
    odd="glass_row",rowSelected="glass_selected",off="chip_idle"}
local chromes={navActive="glass_tab",nav="chip_idle",ghost="chip_idle",
    facetActive="chip_facet",facet="chip_idle",parchment="chip_parchment",pairRow="glass_row"}
local states={Normal=1,Hovered=1.42,Pressed=.67,Disabled=.68}
local function report(key,message)
    if not reported[key] then
        reported[key]=true
        print("[SynthesisAssist] "..message.."\n")
    end
end

-- A Lua UObject wrapper does not keep an imported texture alive. Once the
-- last visible brush goes away, IsValid() can even succeed for a different
-- texture reusing the same address. Keep one real Image brush per PNG under
-- the window's collapsed layer. No references survive closing the window.
function M.reset(layer)
    if layer==nil or (window and rawequal(window.layer,layer)) then window=nil end
end

function M.beginWindow(U,previous)
    if previous then
        if not window or not rawequal(window.layer,previous) then return end
        window.tree=U.tree
        return previous
    end
    M.reset()
    local ok,layer=pcall(function()
        local box=U.construct("VerticalBox")
        box:SetVisibility(U.COLLAPSED)
        return box
    end)
    if not ok then return end
    window={layer=layer,U=U,tree=U.tree,textures={}}
    return layer
end

local function retain(owner,t)
    local image=owner.U.construct("Image")
    image:SetBrushFromTexture(t,false)
    assert(owner.U.valid(owner.layer:AddChildToVerticalBox(image)))
end

local function texture(pc,name)
    local owner=window
    -- A progress strip can start building before the old panel is removed.
    -- Do not retain its controls or textures in the old widget tree.
    if owner and owner.U.tree and not rawequal(owner.U.tree,owner.tree) then owner=nil end
    local cached=owner and owner.textures[name]
    if cached==false then return end
    if cached and cached:IsValid() then return cached end
    local path=package.searchpath("panel_skin",package.path)
    local dir=path and path:gsub("\\","/"):match("^(.*/)")
    if not dir then return end
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    if not lib or not lib:IsValid() then return end
    local t=lib:ImportFileAsTexture2D(pc,dir..name..".png")
    if t and t:IsValid() then
        if owner and owner.U.tree and pcall(retain,owner,t) then owner.textures[name]=t end
        return t
    end
    if owner then owner.textures[name]=false end
end

local function paint(brush,t,name,brightness,alpha)
    local spec=edges[name]
    local radius,colour=spec[1],spec[4]
    local rim=assert(brush.OutlineSettings)
    rim.RoundingType=0 -- FixedRadius
    rim.CornerRadii={X=radius,Y=radius,Z=radius,W=radius}
    rim.Width=spec[2]
    rim.Color={SpecifiedColor={R=colour[1],G=colour[2],B=colour[3],A=spec[3]*alpha},ColorUseRule=0}
    brush.DrawAs=4 -- RoundedBox
    brush.Margin={Left=0,Right=0,Top=0,Bottom=0}
    brush.ResourceObject=t
    brush.TintColor={SpecifiedColor={R=brightness,G=brightness,B=brightness,A=alpha},ColorUseRule=0}
end

local function surface(pc,body,name)
    local ok=pcall(function()
        local t=assert(texture(pc,name))
        local brush=body.Background
        paint(brush,t,name,1,1)
        body:SetBrush(brush)
        body:SetBrushColor(white)
    end)
    if not ok then report(name,"Using native surface for "..name) end
    return ok
end

function M.frame(pc,body)
    return surface(pc,body,"glass_panel")
end

function M.section(pc,body,role)
    local name=sections[role]
    return name and surface(pc,body,name) or false
end

function M.crest(pc)
    local ok,t=pcall(texture,pc,"glass_crest")
    if ok and t then return t end
    report("crest","Workshop crest unavailable")
    return nil
end

function M.glyph(pc,name)
    local ok,t=pcall(texture,pc,"glyph_"..name)
    if ok then return t end
end

function M.button(pc,widget,role,look)
    local name=chromes[role] or roles[role]
    if not name then return false end
    local ok=pcall(function()
        local base=assert(texture(pc,name))
        local style=widget.WidgetStyle
        -- Validate every state before mutating a live WidgetStyle.
        for key in pairs(states) do assert(style[key].OutlineSettings) end
        for key in pairs(states) do
            local state=key=="Normal" and look=="pressed" and "Pressed"
                or key=="Normal" and look=="hovered" and "Hovered" or key
            local alpha=state=="Disabled" and .53 or (state=="Normal" and role=="tab" and .45 or 1)
            if role=="nav" or role=="ghost" or role=="facet" or role=="pairRow" then
                alpha=({Normal=0,Hovered=.72,Pressed=.95,Disabled=0})[state]
            end
            local gain=states[state]*(role=="odd" and 1.18 or 1)
            -- Reserve the mint rail for the selected row, even during hover.
            if name=="glass_row" and state=="Hovered" then gain=gain*1.75 end
            paint(style[key],base,name,gain,alpha)
        end
        widget:SetStyle(style)
        widget:SetBackgroundColor(white)
    end)
    if ok then report("ready","Glass button textures applied")
    else report("fallback","Using native button style") end
    return ok
end

return M
