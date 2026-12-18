local locale=require("synth_locale")
local tr=locale.t
local U = require("mh.ui")
local panel = require("mouse_panel")
local priorityView = require("priority_view")
local skin = require("panel_skin")
local glass = require("glass_workshop")
local input = require("modal_input")
local padDevice=require("pad_input")
local hints=require("hover_panel")
local pf=require("pad_focus")
local padCopy=require("pad_copy")
local members=require("team_members")
local previewDrag=require("drag_preview")
local padRequested=false
local paintPad
local hintsEnabled=true
local M = {}
local widget, text, pages, page
local active
local progress
local modal, textShield
local requestedParentRoot
local requestedPlan

function M.beginPlanSession()
    requestedParentRoot,requestedPlan=nil,true
end

function M.beginParentSession(root)
    requestedPlan=nil
    requestedParentRoot=U.valid(root) and root or nil
end
local closedWhilePressed=false
local geometry=require("window_geometry").open()
local geometryChanged=false
local viewport={width=1280,height=720,dpi=1}

local function saveWindow()
    if geometryChanged then
        geometryChanged=false
        local ok,err=geometry:save(geometry.rect)
        if not ok then print("[SynthesisAssist] Could not save window size: "..tostring(err).."\n") end
    end
end

local function rgba(r,g,b,a)
    return {R=r,G=g,B=b,A=a or 1}
end

-- Match the Radar Hub's authored sRGB swatches. Slate expects linear RGB.
local function srgb(r,g,b,a)
    local function linear(byte)
        local v=byte/255
        return v<=0.04045 and v/12.92 or ((v+0.055)/1.055)^2.4
    end
    return rgba(linear(r),linear(g),linear(b),a)
end
local theme={
    panel=srgb(17,31,49,.95), header=srgb(7,19,35,.76), surface=srgb(10,27,44,.78),
    rankX=srgb(255,219,139),rankS=srgb(214,199,255),remove=srgb(115,50,66),
    badgeX=srgb(95,66,31,.84),badgeS=srgb(67,54,105,.84),
    even=srgb(18,36,46,.50), odd=srgb(24,46,57,.58), rule=srgb(69,96,110,.62),
    frame=srgb(100,132,151,.72), tab=srgb(25,41,53,.72), rail=srgb(63,83,95,.56),
    groupTitle=srgb(30,68,82,.82), groupSafe=srgb(31,66,62,.82),
    title=srgb(249,251,252), text=srgb(230,238,242), hint=srgb(181,201,211),
    value=srgb(169,215,232), ok=srgb(159,215,187), warn=srgb(243,188,142),
    accent=srgb(112,228,225), green=srgb(26,105,91), off=srgb(49,61,74),
    training=srgb(147,74,15), owned=srgb(37,76,116), badgeInk=srgb(9,26,46),
    button=srgb(47,62,80,.91), quiet=srgb(42,55,70,.86), selected=srgb(40,78,95),
    primary=srgb(45,91,110), hover=srgb(76,115,132), danger=srgb(137,62,69),
    input=srgb(14,29,40), shade=srgb(6,10,16,.25), hintCard=srgb(9,23,35,.89),
}

glass.palette(theme,srgb)

local function textColor(label,c)
    if not label or not U.valid(label.w) then return end
    label.w:SetColorAndOpacity({SpecifiedColor=c,ColorUseRule=0})
end

-- A localized widget can have its own composite font with culture-specific
-- sub-faces. Only select Regular on the engine fallback, where it is known.
local regularFace
local fontWarnings={}
local function fontWarning(key,message)
    if fontWarnings[key] then return end
    fontWarnings[key]=true
    print("[SynthesisAssist] "..message.."\n")
end
local function regularFont(info,size)
    info.Size=size
    local current=info.FontObject
    local family=U.obj("/Engine/EngineFonts/Roboto.Roboto")
    if U.valid(current) then
        if not family or (current~=family and current:GetAddress()~=family:GetAddress()) then return info end
    elseif family then
        info.FontObject=family
    else
        fontWarning("family","Engine fallback unavailable. Retaining the widget font.")
        return info
    end
    regularFace=regularFace or FName("Regular")
    info.TypefaceFontName=regularFace
    return info
end

local function styleText(widget,size)
    local ok,why=pcall(function() widget:SetFont(regularFont(widget.Font,size)) end)
    if not ok then fontWarning("label","TextBlock regular font unavailable: "..tostring(why)) end
end

local function label(value,size,role,center)
    local t=U.text(value,size,"text",center)
    styleText(t.w,size)
    textColor(t,theme[role or "text"])
    return t
end

local function surface(color,x,y)
    local b=U.border("background",x or 0,y or x or 0)
    b:SetBrushColor(theme[color])
    return b
end

-- Native rounded brushes take their radius in design units. If an older
-- host exposes only the standard brush, keep its native shape and colours.
local function rounded(brush,radius)
    brush.DrawAs=4 -- ESlateBrushDrawType::RoundedBox
    local outline=brush.OutlineSettings
    outline.RoundingType=0 -- FixedRadius
    outline.CornerRadii={X=radius,Y=radius,Z=radius,W=radius}
    outline.Width=0
end

local function roundedPanel(color,x,y,radius)
    local b=surface(color,x,y)
    pcall(function()
        local brush=b.Background
        rounded(brush,radius)
        if color=="panel" then
            brush.OutlineSettings.Width=1
            brush.OutlineSettings.Color={SpecifiedColor=theme.frame,ColorUseRule=0}
        end
        b:SetBrush(brush)
    end)
    return b
end

local function sameController(a,b)
    if a==b then return true end
    if not U.valid(a) or not U.valid(b) then return false end
    local ok,same=pcall(function() return a:GetAddress()==b:GetAddress() end)
    return ok and same
end

local function remove(w)
    if U.valid(w) then pcall(function() w:RemoveFromParent() end) end
end

-- A native selection page can own a focused child deep inside its UMG tree.
-- Only walk focus-bearing branches, once on entry, before moving focus.
local function priorFocus(pc,lib)
    local widgets={}
    lib:GetAllWidgetsOfClass(pc,widgets,U.obj("/Script/UMG.UserWidget"),true)
    local function focused(w)
        if not U.valid(w) then return end
        if w:HasUserFocus(pc) or w:HasKeyboardFocus() then return w end
        if not w:HasUserFocusedDescendants(pc) then return end
        local treeOK,root=pcall(function() return w.WidgetTree.RootWidget end)
        if treeOK and U.valid(root) then return focused(root) end
        local panelOK,count=pcall(function() return w:GetChildrenCount() end)
        if panelOK then
            for i=0,count-1 do
                local result=focused(w:GetChildAt(i))
                if result then return result end
            end
        end
    end
    for _,ref in ipairs(widgets) do
        local wrapped,w=pcall(function() return ref:get() end)
        local result=focused(wrapped and w or ref)
        if result then return result end
    end
end

-- Showing a cursor alone leaves the viewport free to consume the next
-- mouse down for capture. The Hub also switches to GameOnly on its way out.
local function claimCursor(lease,focus)
    local ok=pcall(function()
        U.obj("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameAndUIEx(lease.pc,focus,0,false,false)
    end)
    if ok then lease.mixed=true end
end

local function claimWindow(lease,focus,recovering)
    if lease.plan and pcall(function()
        U.obj("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_UIOnlyEx(lease.pc,focus,0,not recovering)
    end) then
        lease.mixed=true
    else claimCursor(lease,focus) end
end

local function releaseInput(immediate)
    local old=modal
    modal=nil
    if not old then return end
    input.release(old.guard,not immediate,function()
        if old.hubCovered or not U.valid(old.pc) then return end
        if old.mixed then
            if U.valid(old.priorFocus) then claimCursor(old,old.priorFocus)
            elseif old.plan and old.cursor then claimCursor(old,nil)
            elseif not old.cursor then
                pcall(function() U.obj("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(old.pc,true) end)
            end
        end
        if U.valid(old.priorFocus) then old.priorFocus:SetUserFocus(old.pc)
        else U.obj("/Script/UMG.Default__WidgetBlueprintLibrary"):SetFocusToGameViewport() end
    end)
    if not old.hubCovered and U.valid(old.pc) and old.cursor~=nil then pcall(function() old.pc.bShowMouseCursor=old.cursor end) end
end

local function takeInput(pc,w,focus,explicitRoot)
    if modal and modal.guard.path=="verified-parent-pause" and not explicitRoot then releaseInput(true) end
    if modal and sameController(modal.pc,pc) and modal.widget==w then
        local ok,inside=pcall(function() return w:HasUserFocus(pc) or w:HasUserFocusedDescendants(pc) end)
        if ok and not inside then
            -- A released click can redraw the page before the deferred
            -- recovery runs. Restore the input route as well as focus.
            claimWindow(modal,focus,true)
            modal.focusDelayed=nil
            pcall(function() focus:SetUserFocus(pc) end)
        end
        return
    end
    if modal and not sameController(modal.pc,pc) then releaseInput() end
    local lib=U.obj("/Script/UMG.Default__WidgetBlueprintLibrary")
    local lease=modal
    if not lease then
        assert(input.retry(),tr("上一页的输入仍在恢复","Waiting for the previous page to release input."))
        local ok,prior=pcall(priorFocus,pc,lib)
        lease={pc=pc,cursor=pc.bShowMouseCursor,priorFocus=ok and prior or nil,plan=requestedPlan,
            guard=requestedPlan and input.acquirePlan(pc) or input.acquire(pc,explicitRoot)}
    end
    -- A focusable button also consumes Accept without dispatching any action.
    -- Keep directional / tab navigation inside the viewport overlay.
    pcall(function() w:SetAllNavigationRules(3,FName("None")) end) -- EUINavigationRule::Stop
    local ok,err=pcall(function() focus:SetUserFocus(pc) end)
    if not ok then
        if modal and U.valid(modal.focus) then pcall(function() modal.focus:SetUserFocus(pc) end)
        else modal=lease; releaseInput() end
        error(err)
    end
    -- The native menu can show the cursor while still capturing the first
    -- press for the viewport. Claim the route once on entry in either case.
    if not modal then claimWindow(lease,focus) end
    lease.widget,lease.focus=w,focus
    modal=lease
    pcall(function() pc.bShowMouseCursor=true end)
end

local function addShield(canvas,shade)
    local shield=U.construct("Button")
    shield:SetBackgroundColor(shade)
    pcall(function() shield:SetAllNavigationRules(3,FName("None")) end)
    local slot=canvas:AddChildToCanvas(shield)
    slot:SetAnchors({Minimum={X=0,Y=0},Maximum={X=1,Y=1}})
    slot:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
    return shield
end

local function mouseDown(pc)
    return U.isTrue(function() return pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")}) end)
end

local function rememberPress(ui)
    local pending={}
    panel.transferPress(ui.group,pending,U.isTrue)
    closedWhilePressed=pending.waitForRelease==true
end

local function inheritPress(outgoing,ui)
    if outgoing then panel.transferPress(outgoing.group,ui.group,U.isTrue)
    elseif closedWhilePressed and mouseDown(ui.pc) then ui.group.waitForRelease=true end
end

local function closePanel()
    if not active then return end
    local old=active
    saveWindow()
    active=nil
    previewDrag.hide(old)
    rememberPress(old)
    if old.textureLayer then skin.reset(old.textureLayer) end
    remove(old.widget)
end

function M.dismissProgress()
    local old=progress
    if not old then return end
    progress=nil
    rememberPress(old)
    remove(old.widget)
    if U.valid(old.pc) and old.cursor~=nil then
        pcall(function() old.pc.bShowMouseCursor=old.cursor end)
    end
end

function M.close(immediate)
    requestedPlan=nil
    requestedParentRoot=nil
    closePanel()
    M.dismissProgress()
    remove(widget)
    widget, text, pages, page, textShield = nil, nil, nil, nil, nil
    releaseInput(immediate)
    if immediate then input.retry() end
end

function M.show(pc, content, firstPage,passThrough)
    M.dismissProgress()
    if not U.valid(widget) then
        local wbl = U.obj("/Script/UMG.Default__WidgetBlueprintLibrary")
        local w = wbl:Create(pc, U.obj("/Script/UMG.UserWidget"), pc)
        assert(U.valid(w), tr("无法创建合成搜索面板","Could not open the synthesis search panel."))
        local tree = w.WidgetTree
        if not U.valid(tree) then
            tree = StaticConstructObject(U.obj("/Script/UMG.WidgetTree"), w)
            w.WidgetTree = tree
        end
        local previous = U.tree
        U.tree = tree
        local ok, textLabel, shield = pcall(function()
            local canvas = U.construct("CanvasPanel")
            tree.RootWidget = canvas
            local backdrop=addShield(canvas,theme.shade)
            local border = surface("panel", 14, 10)
            local slot = canvas:AddChildToCanvas(border)
            slot:SetAnchors({Minimum={X=0.5,Y=0}, Maximum={X=0.5,Y=0}})
            slot:SetAlignment({X=0.5,Y=0})
            slot:SetPosition({X=0,Y=18})
            slot:SetAutoSize(true)
            local t = label("",14,"text")
            border:SetContent(t.w)
            return t,backdrop
        end)
        U.tree = previous
        if not ok then remove(w); error(textLabel) end
        w:AddToViewport(5200)
        widget, text, textShield = w, textLabel, shield
    end
    if passThrough then
        widget:SetVisibility(U.HIT_TEST_INVISIBLE)
        textShield:SetVisibility(U.COLLAPSED)
        releaseInput()
    else
        widget:SetVisibility(U.VISIBLE)
        textShield:SetVisibility(U.VISIBLE)
        takeInput(pc,widget,textShield,requestedParentRoot)
    end
    closePanel()
    pages, page = content, math.max(1, math.min(#content,firstPage or 1))
    -- The shared label setter suppresses FText failures. A keyboard review
    -- must never accept Enter if the engine rejected its text.
    text.w:SetText(FText(pages[page]))
end

function M.next()
    if U.valid(widget) and pages and #pages > 1 then
        page = page % #pages + 1
        text.w:SetText(FText(pages[page]))
    end
end

local function wrap(label)
    return skin.wrap(label.w)
end

local function attach(parent, w, gap)
    return U.pad(parent:AddChildToVerticalBox(w),0,0,0,gap or 0)
end

local function horizontal(parent,w,pad)
    return U.pad(parent:AddChildToHorizontalBox(w),0,0,pad or 0,0)
end

local function divider(parent,gap)
    attach(parent,U.sized(surface("rule"),nil,1),gap)
end

local function blend(a,b,amount)
    local function lerp(x,y) return x+(y-x)*amount end
    return rgba(lerp(a.R,b.R),lerp(a.G,b.G),lerp(a.B,b.B),lerp(a.A,b.A))
end

local function buttonFace(pc,b,role,focused)
    b.padRole=role
    local row=role=="even" or role=="odd" or role=="rowSelected" or role=="pairRow"
    local step=role=="step" or role=="coarse"
    local base=theme[({rowSelected="selected",tabActive="selected",step="primary",coarse="quiet",protectOff="off"})[role] or role]
    local edge=role=="danger" and theme.warn or (role=="green" and theme.ok or theme.accent)
    b.w:SetBackgroundColor(base)
    textColor(b.label,role=="tabActive" and theme.gold or theme.title)
    pcall(function()
        local st=b.w.WidgetStyle
        local function paint(key,fill,outline,width)
            local brush=st[key]
            if not brush then return end
            rounded(brush,role=="ring" and 16 or (row and 3 or (step and 5 or 7)))
            -- UButton multiplies the brush tint by its background colour.
            local function relative(c)
                return rgba(c.R/math.max(base.R,.001),c.G/math.max(base.G,.001),
                            c.B/math.max(base.B,.001),c.A/math.max(base.A,.001))
            end
            brush.TintColor={SpecifiedColor=relative(fill),ColorUseRule=0}
            brush.OutlineSettings.Color={SpecifiedColor=relative(outline),ColorUseRule=0}
            brush.OutlineSettings.Width=width
        end
        paint("Normal",base,focused and theme.gold or blend(base,edge,step and .30 or .18),
            focused and 2 or (row and 0 or .85))
        paint("Hovered",blend(base,edge,.22),edge,1.35)
        paint("Pressed",blend(base,theme.header,.46),edge,1.8)
        paint("Disabled",blend(base,theme.header,.50),theme.rule,.7)
        st.NormalPadding={Left=2,Top=1,Right=2,Bottom=1}
        -- Press feedback comes from the brush, not a shift in the caption.
        st.PressedPadding={Left=2,Top=1,Right=2,Bottom=1}
        b.w:SetStyle(st)
    end)
    b.mouseBase,b.mouseEdge=base,edge
    b.textured=skin.button(pc,b.w,role)
    if b.textured and (role=="primary" or role=="selected") then
        textColor(b.label,role=="primary" and srgb(83,46,7) or srgb(8,42,57))
    end
    if b.captionTint and (b.textured or role~="primary" and role~="selected") then
        textColor(b.label,theme[b.captionTint])
    end
    b.mouseState="normal"
end

-- Slate remembers a completed DownAndUp click even when both edges fall
-- between Lua samples. Keep the visible button and its measured size.
local function clickLayer(ui,b,box)
    local ok,frame=pcall(function()
        local hit=U.construct("CheckBox")
        hit.IsFocusable=false
        hit:SetClickMethod(0) -- EButtonClickMethod::DownAndUp
        hit:SetIsChecked(false)
        hit:SetRenderOpacity(.01)
        hit:SetIsEnabled(b.enabled)
        local stack=U.construct("Overlay")
        local face=stack:AddChildToOverlay(box)
        local target=stack:AddChildToOverlay(hit)
        face:SetHorizontalAlignment(0)
        face:SetVerticalAlignment(0)
        target:SetHorizontalAlignment(0)
        target:SetVerticalAlignment(0)
        box:SetVisibility(U.HIT_TEST_INVISIBLE)
        b.latch=hit
        b.mouseLook=function(state)
            if b.paintRow then
                if not ui.padActive then b.paintRow(state) end
                return
            end
            if ui.padPainted==b or (b.textured and skin.button(ui.pc,b.w,b.padRole,state)) then return end
            local base=b.mouseBase
            b.w:SetBackgroundColor(state=="hovered" and blend(base,b.mouseEdge,.22)
                or state=="pressed" and blend(base,theme.header,.46) or base)
        end
        return stack
    end)
    if ok then return frame end
    -- Older widget libraries can still use the original button.
    fontWarning("mouseLatch","Native click latch unavailable: "..tostring(frame))
    return box
end

local safeNavigation={reserves=true,locks=true,guide=true,monsterSheet=true,eligibility=true,routeReserves=true,completed=true,builds=true,rankFilter=true,costFilter=true,
    searchQuery=true,clearQuery=true,unlimited=true,openItems=true,itemBack=true,route=true,goals=true}
local function button(ui, name, fn, color, disabled, width, height, hint, style)
    local role=color or "button"
    local row=role=="even" or role=="odd" or role=="rowSelected" or role=="pairRow"
    local b,box=U.button(ui.group,name,width,height or 32,fn,14)
    if ui.state then
        pf.add(ui,b,style and style.hint or hint)
        pcall(function() b.w.IsFocusable=false end)
    end
    styleText(b.label.w,style and style.size or 14)
    b.captionTint=style and style.tint
    buttonFace(ui.pc,b,role)
    if style then ui.art.decorate(b,style) end
    if row then
        pcall(function()
            b.label.w:SetJustification(0)
            b.label.w.Slot:SetHorizontalAlignment(0)
            U.pad(b.label.w.Slot,8,0,6,0)
        end)
        pcall(function() b.label.w:SetTextOverflowPolicy(1) end) -- Ellipsis on tight rows.
    end
    U.setEnabled(b,not disabled)
    -- Never infer a confirmation, a protection change or a batch action.
    b.pointerSafe=ui.state and not ui.state.confirm and (row or role=="tab" or role=="nav" or role=="facet"
        or (role=="step" and not hint) or safeNavigation[hint]
        or (b.padRow and b.padRow.key=="pager"))
    if hint=="itemUse" and ui.state and ui.state.model.screen=="trainingItems" and not ui.state.confirm and not disabled then
        -- Recover only the *question* when a foreground down/up pair lost
        -- its Slate activation. Never synthesize the inventory operation.
        local row=panel.selected(ui.state)
        if row then
            b.onMissedClick=function()
                if active~=ui or ui.state.confirm or panel.selected(ui.state)~=row or not b.enabled then return end
                local t=require("training_text").words()
                M.requestConfirmation({id="itemUse",label=row.heading,destructive=true,
                    confirmTitle=t.open,confirmText=name.."\n"..t.note,confirmLabel=t.use,
                    cancelLabel=tr("取消","Cancel"),confirmRole="primary"},row.id)
            end
        end
    end
    local frame=clickLayer(ui,b,box)
    hints.bind(ui,b.latch or b.w,style and style.hint or hint)
    return frame
end

local function styledField(ui,center,hint)
    local input=U.field(ui.group,14,center,hint)
    local ok,why=pcall(function()
        local style=input.w.WidgetStyle
        regularFont(style.TextStyle.Font,14)
    end)
    if not ok then fontWarning("field","EditableTextBox regular font unavailable: "..tostring(why)) end
    -- EditableTextBox copies WidgetStyle into Slate when attached. The style
    -- belongs to this one field, including background, caret and focus colours.
    pcall(function()
        local st=input.w.WidgetStyle
        local function slate(c) return {SpecifiedColor=c,ColorUseRule=0} end
        st.ForegroundColor=slate(theme.title)
        st.FocusedForegroundColor=slate(theme.title)
        st.BackgroundColor=slate(rgba(1,1,1))
        st.BackgroundImageNormal.TintColor=slate(theme.input)
        st.BackgroundImageHovered.TintColor=slate(theme.quiet)
        st.BackgroundImageFocused.TintColor=slate(theme.button)
    end)
    return input
end

local function field(ui,f)
    local input=styledField(ui,f.type=="number",f.hint)
    local v=ui.state.draft[f.id]
    if f.allowUnlimited and tostring(v)==tostring(f.unlimitedValue or -1) then v=tr("不限","Any") end
    input.w:SetText(FText(v == nil and "" or tostring(v)))
    ui.edits[f.id]=input
    return input.w
end

local function capture(ui)
    for id,edit in pairs(ui.edits) do
        local numeric=ui.numbers and ui.numbers[id]
        if numeric then numeric.read(os.clock())
        else
            local v=U.fieldText(edit)
            if v~=nil then ui.state.draft[id]=v end
        end
    end
    if ui.query then ui.queryText=U.fieldText(ui.query) or ui.queryText end
    if ui.listScroll then
        local ok,offset=pcall(function() return ui.listScroll:GetScrollOffset() end)
        if ok and type(offset)=="number" then
            ui.shownList.offset=offset
            ui.state.listPosition=ui.shownList
        end
    end
    local review=ui.state.confirm
    if not review then
        -- Reports, guide pages and details have a separate scrollbar from
        -- the left list. A different row must always start at its own top.
        local scroll=ui.reportScroll or ui.detailScroll
        if scroll then
            local ok,offset=pcall(function() return scroll:GetScrollOffset() end)
            if ok and type(offset)=="number" then
                ui.state.detailPosition={id=ui.state.selected,offset=offset}
            end
        end
    end
    if review and ui.reviewScrolls then
        review.offsets=review.offsets or {}
        for side,scroll in pairs(ui.reviewScrolls) do
            local ok,value=pcall(function() return scroll:GetScrollOffset() end)
            if ok and type(value)=="number" then review.offsets[side]=value end
        end
    end
end

local function tostringDetail(value)
    if type(value)=="table" then return table.concat(value,"\n") end
    return tostring(value or "")
end

local draw
local function ruleStatus(ui,now,flush)
    local state=ui.state
    if not state or not state.model.saveRules then return true end
    local saved,err=panel.saveRules(state,now,flush)
    local message=err or (saved and tr("已自动保存","Autosaved") or tr("正在保存","Saving…"))
    if ui.ruleNotice and ui.lastNotice~=message then
        U.setText(ui.ruleNotice,message)
        textColor(ui.ruleNotice,err and theme.warn or (saved and theme.ok or theme.hint))
        ui.lastNotice=message
    end
    return saved
end

function M.flushRules(closing)
    if not active or not active.state.model.saveRules then return true end
    local ui=active
    capture(ui)
    local saved=ruleStatus(ui,os.clock(),true)
    if not saved and closing then
        local title=tr("放弃未保存的修改？","Discard unsaved changes?")
        ui.state.confirm={action={id="discardRuleDraft",confirmTitle=title,label="",
            confirmText=ui.state.saveError,confirmLabel=tr("放弃修改","Discard changes"),cancelLabel=tr("返回","Back")}}
        draw(ui)
    end
    return saved
end

local function change(ui,fn)
    if active~=ui then return end
    capture(ui)
    local before=ui.state.confirm
    fn()
    -- A callback can close the panel, present another screen, or start the batch.
    if active~=ui then return end
    local review=ui.state.confirm
    local focus=ui.padActive and ui.nav and ui.nav.focus
    if review and not before and focus and not review.returnFocus then
        review.returnFocus={row=focus.padRow.key,col=focus.padCol,selected=ui.state.selected}
    end
    draw(ui)
end

-- Edits and their Slate capture stay alive while a button is held. Only the
-- affected value, enabled states and goal text are updated on each step.
local function numericControl(ui,line,f)
    local edit=field(ui,f)
    local lo,hi=f.min or 0,f.max or math.huge
    local step=f.step or 1
    local aligned=ui.state.model.screen=="settings"
    local controls={}
    local outline=surface("rule",1,1)
    outline:SetContent(edit)
    local previous,finite,pulseTime
    local entry=ui.edits[f.id]
    local slider,sliderValue,lastSample
    local check,option=nil,f.checkboxAtMax
    local function readSlider()
        local pos=slider:GetValue()
        if type(pos)=="number" then
            return lo+math.floor(math.max(0,math.min(1,pos))*(hi-lo)+.5)
        end
    end
    if f.slider then
        slider=U.slider(1/(hi-lo))
        pcall(function()
            slider:SetSliderBarColor(blend(theme.hint,theme.accent,.25))
            slider:SetSliderHandleColor(theme.gold)
            local style=slider.WidgetStyle
            style.BarThickness=3
            style.NormalThumbImage.ImageSize={X=12,Y=16}
            style.HoveredThumbImage.ImageSize={X=12,Y=16}
        end)
        local sliderSlot=U.vcenter(horizontal(line,U.sized(slider,108,26),10))
        if ui.splitRules then U.fill(sliderSlot) end
        sliderValue=lo
        slider:SetValue(0)
        lastSample=readSlider()
    end
    local function sync(raw,fromSlider)
        if raw==nil or raw==previous then return end
        previous=raw
        local trimmed=raw:match("^%s*(.-)%s*$")
        local number=trimmed:match("^%-?%d+$") and tonumber(trimmed)
        local unlimited=f.allowUnlimited and (trimmed:lower()==tr("不限","Any"):lower() or number==(f.unlimitedValue or -1))
        if number and not unlimited and number>=lo and number<=hi then
            finite=number
            if slider and sliderValue~=number then
                sliderValue=number
                if not fromSlider then
                    slider:SetValue((number-lo)/(hi-lo))
                    lastSample=readSlider()
                end
            end
        end
        ui.state.draft[f.id]=raw
        if check then
            local enabled=number==hi
            if check.enabled~=enabled then
                check.enabled=enabled
                check.w:SetIsEnabled(enabled)
                textColor(check.label,enabled and theme.title or theme.hint)
            end
            if not enabled then
                ui.state.draft[option.id]=false
                check.w:SetIsChecked(false)
            end
        end
        for delta,b in pairs(controls) do
            local enabled
            if delta==0 then enabled=not unlimited
            elseif unlimited or not number then enabled=true
            else enabled=delta<0 and number>lo or delta>0 and number<hi end
            if b.enabled~=enabled then
                U.setEnabled(b,enabled)
                if b.latch then b.latch:SetIsEnabled(enabled) end
                textColor(b.label,enabled and theme.title or blend(theme.button,theme.hint,.52))
            end
        end
    end
    local function setValue(raw,now,fromSlider)
        edit:SetText(FText(raw))
        sync(raw,fromSlider)
        pulseTime=now
        outline:SetBrushColor(theme.accent)
    end
    local function read(now)
        local raw=U.fieldText(entry)
        if raw~=previous then
            -- Preserve typed strings (including an unfinished edit). A fresh
            -- text edit owns this sample and synchronises the thumb when valid.
            sync(raw)
        elseif slider then
            local value=readSlider()
            if value and value~=lastSample then
                lastSample=value
                if sliderValue~=value then setValue(tostring(value),now,true) end
            end
        end
        if check and check.enabled then ui.state.draft[option.id]=check.w:IsChecked()==true end
    end
    local function adjust(delta)
        if active~=ui then return end
        read(os.clock())
        local raw=U.fieldText(entry)
        if not raw then return end
        sync(raw)
        local value
        if delta==0 then value=tr("不限","Any")
        else
            local n=tonumber(raw:match("^%s*(%-?%d+)%s*$"))
            if f.allowUnlimited and (not n or n==(f.unlimitedValue or -1)) then n=finite end
            value=tostring(math.max(lo,math.min(hi,(n or finite or lo)+delta)))
        end
        if raw~=value then setValue(value,os.clock()) end
    end
    local function part(name,delta,width,role,padding)
        local box=button(ui,name,function() adjust(delta) end,role,false,width,30,delta==0 and "unlimited" or nil)
        local b=ui.group.buttons[#ui.group.buttons]
        b.repeatable=delta~=0
        controls[delta]=b
        U.vcenter(horizontal(line,box,padding))
    end
    local function blank(width,padding)
        horizontal(line,U.sized(U.construct("Spacer"),width,1),padding)
    end
    local suffix=step==1 and "" or tostring(step)
    local width=step==1 and 31 or 48
    local any=tr("不限","Any")
    local anyWidth=panel.buttonWidth(any,52)
    part("-"..suffix,-step,width,"step",3)
    pf.add(ui,{w=edit,number=f.id,outline=outline,adjust=adjust})
    local entryWidth=(f.allowUnlimited or aligned) and math.max(66,anyWidth) or 66
    U.vcenter(horizontal(line,U.sized(outline,entryWidth,30),3))
    part("+"..suffix,step,width,"step",(aligned or f.allowUnlimited) and 3 or 0)
    if option then
        local widget=U.construct("CheckBox")
        local title=label(option.label,13)
        widget.IsFocusable=false
        title.w:SetVisibility(U.HIT_TEST_INVISIBLE)
        widget:SetContent(wrap(title))
        widget:SetIsChecked(ui.state.draft[option.id]==true)
        local frame=surface("rule",1,1)
        frame:SetContent(widget)
        U.vcenter(horizontal(line,U.sized(frame,math.min(175,panel.buttonWidth(option.label,98)))))
        local hint={action=option.id,text=option.help}
        check=pf.add(ui,{w=widget,label=title,outline=frame,onClick=function()
            read(os.clock())
            if not check.enabled then return end
            widget:SetIsChecked(not ui.state.draft[option.id])
            ui.state.draft[option.id]=widget:IsChecked()==true
            ruleStatus(ui,os.clock(),true)
        end},hint)
        hints.bind(ui,frame,hint)
    elseif f.allowUnlimited then part(any,0,anyWidth,"quiet",0)
    elseif ui.splitRules then blank(math.min(175,panel.buttonWidth(ui.state.model.fields[2].checkboxAtMax.label,98)),0)
    elseif aligned then blank(anyWidth,0) end
    sync(U.fieldText(entry))
    ui.numbers=ui.numbers or {}
    ui.numbers[f.id]={adjust=adjust,read=read,tick=function(now)
        read(now)
        if pulseTime then
            local t=math.max(0,1-(now-pulseTime)/.22)
            if not (ui.padActive and ui.nav.focus and ui.nav.focus.number==f.id) then
                outline:SetBrushColor(blend(theme.rule,theme.accent,t*t))
            end
            if t==0 then pulseTime=nil end
        end
    end}
end

-- The selected texture has a second bright rail built into it. Switching
-- texture resources on a live Slate button can leave that rail on the old
-- row. All reusable list rows tint the same neutral brush in place.
-- Only the independent rail beside the row marks the selected detail.
local rowTints={
    normal=rgba(1,1,1), hovered=rgba(1.65,1.65,1.65), pressed=rgba(.78,.78,.78),
    selected=rgba(.90,2.85,1.42), drop=rgba(3.5,2.5,1.05), pad=rgba(1.35,3.35,1.68),
}
local function bindListRow(b,chosen)
    local function paint(look)
        local selected=b.padRole=="rowSelected" and look~="idle"
        local key=(look=="drop" or look=="pad") and look or selected and "selected"
            or (look=="hovered" or look=="pressed") and look or "normal"
        if b.rowLook==key then return end
        local color
        if b.textured then color=rowTints[key]
        elseif key=="drop" then color=srgb(101,78,38)
        elseif selected then color=theme.selected
        elseif key=="hovered" then color=theme.hover
        elseif key=="pressed" then color=theme.header
        else color=theme[b.inactiveRole] end
        b.w:SetBackgroundColor(color)
        textColor(b.label,(key=="pad" or key=="drop") and theme.gold or theme.title)
        b.rowLook=key
    end
    b.paintRow=paint
    b.padRole=chosen and "rowSelected" or b.inactiveRole
    paint()
end

local function editPriority(ui,action,id)
    if active~=ui then return end
    capture(ui)
    local state=ui.state
    local previous,order=state.priorityCursor,table.concat(state.priorityOrder or {},"|")
    if state.model.rulePages then state.rulePage="priorities" end
    priorityView.adjust(state,action,id)
    ruleStatus(ui,os.clock(),true)
    if active~=ui then return end
    if ui.paintPriority and order==table.concat(state.priorityOrder or {},"|") then
        ui.paintPriority(previous,state.priorityCursor)
    else
        draw(ui)
    end
end

local function buildPriorities(ui,parent)
    local state=ui.state
    local options=state.model.priorityOptions
    if not options then return end
    -- Reserve policies are immediate switches, never sortable score keys.
    -- They get their own focus row above the ordinary pair ranking.
    local fixed=state.model.prioritySwitches
    local controls=require("reserve_controls")
    local t=controls.words()
    if fixed then
        local bar=ui.art.card("night",9,6,10)
        attach(parent,bar,6)
        local box=U.construct("VerticalBox")
        bar:SetContent(box)
        local heading=U.construct("HorizontalBox")
        attach(box,heading,5)
        local glyph=ui.art.glyph("lock",15,"gold")
        if glyph then U.vcenter(horizontal(heading,glyph,5)) end
        U.vcenter(horizontal(heading,wrap(ui.art.strong(label(t[2],13,"gold"))),12))
        U.fill(U.vcenter(horizontal(heading,wrap(label(fixed[1].disabled and controls.twoTreeCaption() or t[7],11,"hint")))))
        local row=U.construct("HorizontalBox")
        attach(box,row)
        pf.row(ui,"reserveOrder",ui.listScroll)
        for i,a in ipairs(fixed) do
            local icon=({"book","paw","shield"})[i]
            local b=button(ui,controls.caption(i,a),function()
                if active==ui and not a.disabled then
                    change(ui,function() panel.action(ui.state,a) end)
                end
            end,a.on and "green" or "protectOff",a.disabled,nil,30,a.id,
                {glyph=ui.width>=840 and icon or nil,size=13,tint="title",strong=true,
                 hint={action=a.id,title=a.name,text=a.help}})
            U.fill(U.pad(row:AddChildToHorizontalBox(b),3,0,3,0))
        end
    end
    -- Switching rule pages keeps the divider in the same place. The
    -- smaller split layout trims padding, not the explanation column.
    local split=ui.splitRules
    local spacious=split and ui.width>=980 and ui.height>=580
    local deck=U.construct("HorizontalBox")
    attach(parent,deck,6)
    local group=ui.art.card("night",spacious and 14 or 8,spacious and 15 or 5,12)
    local left=U.fill(horizontal(deck,group,split and 14 or 0))
    local col=U.construct("VerticalBox")
    group:SetContent(col)
    local heading=U.construct("HorizontalBox")
    attach(col,heading,spacious and 10 or 3)
    local icon=ui.art.glyph("rule",18,"gold")
    if icon then U.vcenter(horizontal(heading,icon,7)) end
    U.fill(U.vcenter(horizontal(heading,wrap(ui.art.strong(label(t[6],15,"gold"))),5)))
    local reset=tr("恢复默认顺序","Reset order")
    pf.row(ui,"reset",ui.listScroll)
    horizontal(heading,button(ui,reset,function() editPriority(ui,"reset") end,"quiet",false,panel.buttonWidth(reset),28,"reset"))
    attach(col,wrap(label(tr("从上到下比较，上一项相同才比较下一项。","Compare from top to bottom. A tie moves to the next priority."),12,"hint")),4)
    local up,down=tr("上移","Move up"),tr("下移","Move down")
    local marks={discovery="book",enhancement="evo",diversity="paw",talents="gem",rank="star"}
    local notes,d
    if split then
        left:SetSize({SizeRule=1,Value=ui.ruleColumnWeight})
        d=ui.art.details(not glass.dark)
        local card=ui.art.card(d.light and "cream" or "night",spacious and 14 or 8,spacious and 15 or 5,12)
        U.fill(horizontal(deck,card))
        notes=U.construct("VerticalBox")
        card:SetContent(notes)
        local explanation=U.construct("HorizontalBox")
        attach(notes,explanation,9)
        local glyph=d.glyph("book",17,"gold")
        if glyph then U.vcenter(horizontal(explanation,glyph,7)) end
        U.fill(U.vcenter(horizontal(explanation,wrap(d.strong(d.label(tr("排序规则","How priorities work"),15,"title"))))))
        attach(col,U.sized(surface("rule"),nil,1),11)
    end
    local items,help={}
    for i,id in ipairs(state.priorityOrder) do
        pf.row(ui,"priority:"..id,ui.listScroll)
        local option=options[id]
        local row=U.construct("HorizontalBox")
        attach(col,row,spacious and 6 or 2)
        local current=i==state.priorityCursor
        local height=spacious and 34 or 28
        local role=i%2==1 and "even" or "odd"
        local target=button(ui,i..". "..option.label,function() editPriority(ui,"select",id) end,
            role,false,nil,height,{action=id,text=option.help},
            split and {glyph=spacious and marks[id] or nil,strong=true,size=13,tint="sky"})
        local item={entry=ui.group.buttons[#ui.group.buttons]}
        local entry=item.entry
        entry.inactiveRole,entry.priorityId=role,id
        ui.visibleRows[entry.padRow.key]=entry
        bindListRow(entry,current)
        if current then ui.focusRow=entry.w end
        items[i]=item
        U.fill(horizontal(row,target,spacious and 9 or 4))
        U.vcenter(horizontal(row,button(ui,up,function() editPriority(ui,"raise",id) end,"step",i==1,panel.buttonWidth(up),28,"raise"),4))
        U.vcenter(horizontal(row,button(ui,down,function() editPriority(ui,"lower",id) end,"step",i==#state.priorityOrder,panel.buttonWidth(down),28,"lower")))
        if notes then
            local group=d.surface(current and "groupSafe" or (i%2==1 and "even" or "odd"),9,6,7)
            attach(notes,group,5)
            local body=U.construct("VerticalBox")
            group:SetContent(body)
            local title=U.construct("HorizontalBox")
            attach(body,title,2)
            local ink=current and "ok" or "gold"
            local mark=d.glyph(marks[id],14,ink,item)
            if mark then U.vcenter(horizontal(title,mark,6)) end
            item.group,item.title=group,d.strong(d.label(option.label,12,ink))
            U.fill(U.vcenter(horizontal(title,wrap(item.title))))
            attach(body,wrap(d.label(option.help,12,"text")))
        end
    end
    if not notes then
        help=label(options[state.priorityOrder[state.priorityCursor]].help,12,"value")
        attach(col,wrap(help),2)
    end
    local function paint(i,on)
        local item=items[i]
        local b=item.entry
        b.padRole=on and "rowSelected" or b.inactiveRole
        b.paintRow(ui.padActive and "normal" or b.mouseState)
        if item.group then
            local ink=d.color(on and "ok" or "gold")
            item.group:SetBrushColor(d.color(on and "groupSafe" or (i%2==1 and "even" or "odd")))
            textColor(item.title,ink)
            if item.glyphImage then item.glyphImage:SetColorAndOpacity(ink) end
        end
    end
    ui.paintPriority=function(previous,current)
        local entry=items[current].entry
        ui.focusRow=entry.w
        -- Keep the move buttons reachable when the D-pad changes rows.
        if not ui.padActive or not ui.nav.focus or ui.nav.focus.padRow~=entry.padRow then
            ui.nav.focus=entry
        end
        if previous==current then return end
        paint(previous,false)
        paint(current,true)
        if help then U.setText(help,options[state.priorityOrder[current]].help) end
    end
    attach(col,wrap(label(priorityView.keys(),11,"hint")))
end

-- Let the allocated slot determine the hit area. Only the caption may
-- shrink for a long translation or while the window is being dragged.
-- ScaleBox centers even a left-justified TextBlock when the text is short.
-- Align the slot containing the fitted run, not the outer hit target.
-- EHorizontalAlignment: 1 left, 2 center, 3 right.
local function fitText(w,align)
    local fit=U.construct("ScaleBox")
    fit:SetStretch(2)
    pcall(function() fit:SetStretchDirection(1) end)
    local slot=fit:SetContent(w)
    if align then pcall(function() slot:SetHorizontalAlignment(align) end) end
    return fit
end

-- Skill costs and unlock levels are columns, not spaces in a proportional font.
local function detailMetric(row,cell,width)
    U.vcenter(horizontal(row,U.sized(fitText(cell.w,3),width,19),8))
end

local function buildFields(ui,parent)
    if ui.state.model.rulePages then
        if ui.state.rulePage=="priorities" then return buildPriorities(ui,parent) end
    else buildPriorities(ui,parent) end
    local section,fields=nil,parent
    local deck,protected
    local compactRules=ui.splitRules and (ui.width<980 or ui.height<610)
    -- Keep the filters and their safeguards in the same scroll surface. Only
    -- the presentation changes; focus order and edit widgets stay intact.
    if ui.splitRules then
        deck=U.construct("HorizontalBox")
        attach(parent,deck,6)
    end
    for i,f in ipairs(ui.state.model.fields or {}) do
        pf.row(ui,"field:"..f.id,ui.listScroll,
            f.help and {text=f.help} or (f.onToggle and f.onToggle.id) or f.id)
        if f.section and f.section~=section then
            local protect=f.sectionRole=="green"
            local light=deck and protect and not glass.dark
            protected=ui.art.details(light)
            local group=deck and ui.art.card(light and "cream" or "night",compactRules and 8 or 14,compactRules and 7 or 15,12) or roundedPanel("surface",0,0,6)
            if deck then
                local slot=U.fill(horizontal(deck,group,protect and 0 or 14))
                if not protect then slot:SetSize({SizeRule=1,Value=ui.ruleColumnWeight}) end
            else attach(parent,group,7) end
            fields=U.construct("VerticalBox")
            group:SetContent(fields)
            local heading=U.construct("HorizontalBox")
            if deck then
                attach(fields,heading,compactRules and 5 or 11)
                local icon=protected.glyph(protect and "shield" or "pair",20,"gold")
                if icon then U.vcenter(horizontal(heading,icon,8)) end
                local text=protected.strong(protected.label(f.section,16,light and "title" or "gold"))
                U.fill(U.vcenter(horizontal(heading,wrap(text))))
                attach(fields,U.sized(protected.surface("rule"),nil,1),8)
            else
                local ribbon=roundedPanel(protect and "groupSafe" or "groupTitle",8,3,4)
                attach(fields,ribbon,1)
                ribbon:SetContent(heading)
                U.vcenter(horizontal(heading,U.sized(surface(protect and "ok" or "accent"),3,13),8))
                U.fill(U.vcenter(horizontal(heading,U.sized(fitText(label(f.section,14,protect and "ok" or "value").w,1),nil,20))))
            end
            section=f.section
        end
        local d=protected or ui.art.details(false)
        local band=d.surface(i%2==1 and "even" or "odd",10,compactRules and 5 or deck and 10 or 3,deck and 8 or 0)
        attach(fields,band,compactRules and 4 or deck and 7 or 1)
        if f.disabled then pcall(function() band:SetRenderOpacity(.66) end) end
        hints.bind(ui,band,f.help and {text=f.help} or (f.onToggle and f.onToggle.id) or f.id)
        local line=U.construct("HorizontalBox")
        local caption=f.caption or (ui.state.model.lockedParents and f.sectionRole=="green" and f.help)
        local text=d.label(f.label or f.id,deck and 14 or 15,deck and "title" or "text")
        if deck then
            d.strong(text)
            local block=U.construct("VerticalBox")
            band:SetContent(block)
            if f.type=="number" then
                local top=U.construct("HorizontalBox")
                attach(block,top,compactRules and 4 or 8)
                U.fill(U.vcenter(horizontal(top,wrap(text),12)))
                if caption then U.fill(U.vcenter(horizontal(top,wrap(d.label(caption,12,"hint"))))) end
                attach(block,line,f.checkboxAtMax and 4 or 0)
                if f.checkboxAtMax then attach(block,wrap(d.label(f.checkboxAtMax.help,12,"hint"))) end
            else
                attach(block,line,6)
                local glyph=({protectFavorite="heart",protectTeam="paw",onlyTwoSkills="book"})[f.id]
                local icon=glyph and d.glyph(glyph,16,"accent")
                if icon then U.vcenter(horizontal(line,icon,7)) end
                U.fill(U.vcenter(horizontal(line,wrap(text),8)))
                attach(block,wrap(d.label(caption or f.help,12,"hint")))
            end
        else
            band:SetContent(line)
            if f.disabled and ui.state.model.screen=="monsterSettings" then
                local icon=d.glyph("lock",15,"hint")
                if icon then U.vcenter(horizontal(line,icon,7)) end
            end
            if caption then
                local copy=U.construct("VerticalBox")
                U.fill(U.vcenter(horizontal(line,copy,8)))
                attach(copy,wrap(text),2)
                attach(copy,wrap(d.label(caption,12,"hint")))
            else U.fill(U.vcenter(horizontal(line,wrap(text),6))) end
        end
        if f.type=="toggle" then
            local on=ui.state.draft[f.id]==true
            local onText,offText=tr("已开启","On"),tr("已关闭","Off")
            -- Section colors identify groups. All switches use the same two
            -- untextured brushes so Slate cannot retain a selection texture.
            local enabledRole,disabledRole=f.disabled and "protectOff" or "green","protectOff"
            local entry
            local toggle=button(ui,on and onText or offText,function()
                if active~=ui or f.disabled then return end
                if f.onToggle then
                    change(ui,function() panel.action(ui.state,f.onToggle) end)
                    return
                end
                on=not on
                ui.state.draft[f.id]=on
                capture(ui)
                ruleStatus(ui,os.clock(),true)
                U.setText(entry.label,on and onText or offText)
                buttonFace(ui.pc,entry,on and enabledRole or disabledRole)
            end,on and enabledRole or disabledRole,f.disabled==true,math.max(panel.buttonWidth(onText,82),panel.buttonWidth(offText,82)),29)
            entry=ui.group.buttons[#ui.group.buttons]
            entry.settingToggle=true
            local slot=entry.w:SetContent(fitText(entry.label.w))
            pcall(function() slot:SetHorizontalAlignment(0) end)
            U.vcenter(horizontal(line,toggle))
            local locks=ui.state.model.lockedParents
            if f.id=="protectTeam" and locks then
                pf.row(ui,"locks",ui.listScroll,locks.id)
                attach(fields,button(ui,locks.label,function()
                    change(ui,function() panel.action(ui.state,locks) end)
                end,"quiet",false,nil,32,locks.id,{glyph="lock",after="right",size=13,strong=true,tint="title"}),4)
            end
        elseif f.type=="choice" then
            for j,key in ipairs(f.options) do
                local label=f.names[j]
                local control=button(ui,label,function()
                    if active~=ui or f.disabled or key==f.value then return end
                    change(ui,function() panel.action(ui.state,f.onChoose,key) end)
                end,key==f.value and not f.disabled and "green" or "protectOff",f.disabled==true,
                    math.min(148,panel.buttonWidth(label,74)),29)
                local entry=ui.group.buttons[#ui.group.buttons]
                entry.settingToggle=true
                entry.w:SetContent(fitText(entry.label.w))
                U.vcenter(horizontal(line,control,j<#f.options and 4 or 0))
            end
        elseif f.type=="number" then
            numericControl(ui,line,f)
        else
            local edit=field(ui,f)
            pf.add(ui,{w=edit,edit=true})
            horizontal(line,U.sized(edit,160,34))
        end
    end
end

local function rankStrip(ui,parent,counts)
    local state=ui.state
    local line=U.construct("HorizontalBox")
    attach(parent,line,6)
    local group=pf.row(ui,"rank")
    local function choice(id,caption,last)
        local on=panel.rankSelected(state.rank,id)
        local hit=button(ui,caption,function()
            if id=="all" and state.rank=="all" then return end
            change(ui,function() panel.toggleRank(state,id) end)
        end,on and "facetActive" or "tab",false,nil,26,"rankFilter")
        local b=group[#group]
        b.captionTint=on and "accent" or "sky"
        textColor(b.label,theme[b.captionTint])
        styleText(b.label.w,12)
        ui.art.strong(b.label)
        local content=U.construct("HorizontalBox")
        U.vcenter(horizontal(content,b.label.w,6))
        U.vcenter(horizontal(content,label(tostring(counts[id] or 0),11,on and "accent" or "hint").w))
        local inner=b.w:SetContent(fitText(content))
        pcall(function() inner:SetHorizontalAlignment(0) end)
        local width=id=="all" and panel.buttonWidth(caption,74)+24 or 57
        horizontal(line,hit,last and 0 or 3):SetSize({SizeRule=1,Value=width})
    end
    choice("all",tr("全部评级","All ranks"))
    for i,grade in ipairs({"X","S","A","B","C","D","E","F","G"}) do
        choice(10-i,grade,i==9)
    end
end

local function buildSearch(ui,parent,counts)
    pf.row(ui,"query")
    local line=U.construct("HorizontalBox")
    attach(parent,line,8)
    ui.query=styledField(ui,false,ui.state.model.searchHint or tr("输入名称或编号","Enter a name or ID"))
    ui.query.w:SetText(FText(ui.queryText or ui.state.query))
    hints.bind(ui,ui.query.w,"searchQuery")
    local outline=surface("rule",2,2)
    outline:SetContent(ui.query.w)
    pf.add(ui,{w=ui.query.w,edit=true,query=true,outline=outline},"searchQuery")
    U.fill(horizontal(line,U.sized(outline,nil,34),6))
    local search,clear=tr("搜索","Search"),tr("清空","Clear")
    if ui.goalDeck then search,clear=tr("筛选名称","Filter names"),tr("重置筛选","Reset filters") end
    local monsters=ui.goalDeck or ui.state.model.teamBrowser or ui.state.model.key=="buildSpecies"
    local searchWidth=monsters and panel.buttonWidth(tr("筛选名称","Filter names"),72)+14 or panel.buttonWidth(search,72)
    local clearWidth=monsters and panel.buttonWidth(tr("重置筛选","Reset filters"),72) or panel.buttonWidth(clear,72)
    horizontal(line,button(ui,search,function() change(ui,function()
        panel.filter(ui.state,ui.queryText)
    end) end,monsters and "quiet" or "primary",false,searchWidth,nil,"searchQuery",
        monsters and {glyph="search",size=12,tint="title",strong=true}),5)
    horizontal(line,button(ui,clear,function() change(ui,function()
        ui.queryText=""
        ui.state.rank,ui.state.minSkillCost="all",0
        if not ui.state.model.defaultFacet then ui.state.facet="all" end
        panel.filter(ui.state,"")
    end) end,nil,false,clearWidth,nil,"clearQuery",monsters and {size=12,tint="sky"}))
    local state=ui.state
    if state.model.screen=="wanted" then
        rankStrip(ui,parent,counts or select(4,panel.page(state,nil,true)))
        return
    end
    if ui.state.model.skillCostFilter then
        pf.row(ui,"cost")
        local choices=panel.costFilters()
        local full=tr("满树 SP","Full SP")
        choices[1].label=tr("不限 SP","Any SP")
        local caption=panel.buttonWidth(full,0)
        local buttons=0
        for _,choice in ipairs(choices) do buttons=buttons+panel.buttonWidth(choice.label,76) end
        local available=ui.width-36-16-caption-2*#choices
        if buttons+211+searchWidth+clearWidth>available then
            line=U.construct("HorizontalBox")
            attach(parent,line,5)
        end
        local scale=math.min(1,available/buttons)
        horizontal(line,U.sized(U.construct("Spacer"),9,1))
        U.vcenter(horizontal(line,U.sized(fitText(label(full,12,"hint").w,1),caption,26),7))
        for _,choice in ipairs(choices) do
            local selected=choice.min==ui.state.minSkillCost
            horizontal(line,button(ui,choice.label,function()
                if selected then return end
                change(ui,function() ui.state.minSkillCost,ui.state.page,ui.state.pageTurn=choice.min,1,nil end)
            end,selected and "selected" or "tab",false,math.floor(panel.buttonWidth(choice.label,76)*scale),nil,"costFilter",{size=13}),2)
        end
    end
end

local function rowAction(ui,a,rowId)
    if a.id=="buildTeamGuide" then
        return function()
            if active~=ui then return end
            capture(ui)
            panel.action(ui.state,a,rowId)
        end
    end
    if a.focusId then
        return function() change(ui,function()
            ui.queryText=""
            ui.state.minSkillCost,ui.state.facet=0,ui.state.model.defaultFacet or "all"
            panel.filter(ui.state,"")
            panel.page(ui.state,a.focusId)
            for _,row in ipairs(ui.state.model.rows) do
                if row.id==a.focusId then panel.select(ui.state,row); break end
            end
        end) end
    end
    return function() change(ui,function() panel.action(ui.state,a,rowId) end) end
end

local function filterButton(ui,name,fn,role,disabled,height,hint,size,tint,portrait)
    local frame=button(ui,name,fn,role,disabled,nil,height,hint)
    local entry=ui.group.buttons[#ui.group.buttons]
    styleText(entry.label.w,size)
    if tint then
        entry.captionTint=tint
        textColor(entry.label,theme[tint])
        ui.art.strong(entry.label)
    end
    local content=fitText(entry.label.w,portrait and 1 or 2)
    if portrait then
        pcall(function() entry.label.w:SetJustification(0) end)
        local line=U.construct("HorizontalBox")
        if not ui.art.icon(line,portrait,23,6) then horizontal(line,U.sized(U.construct("Spacer"),23,23),6) end
        U.fill(U.vcenter(horizontal(line,content)))
        content=line
    end
    local slot=entry.w:SetContent(content)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    return frame
end

local function segments(ui,parent,choices,role)
    local group=pf.row(ui,role)
    local tabs=role=="tabs"
    local navArt=tabs and ui.width>=840
    local symbols={reserves="shield",tabPreview="pair",settings="rule",skills="book",monsters="paw",
        parents="pair",priorities="rule",goals="book",quotas="shield",locks="lock",
        wanted="book",routeReserves="lock",completed="shield",builds="target",monsterSettings="rule"}
    local rules=role=="rules"
    local subArt=(role=="subtabs" or rules) and ui.width>=920
    local navigation=tabs or role=="subtabs" or rules
    local facets=role=="facets"
    local monsterStrip=role=="subtabs" and choices[1].id=="wanted"
    local even=navigation or (facets and (ui.state.model.screen=="completed" or ui.state.model.screen=="quotas" or ui.state.model.inlineQuotas))
    local band=ui.art.card("strip",4,3,9)
    attach(parent,band,tabs and (ui.height>=600 and 10 or 7) or 5)
    local rows=U.construct("VerticalBox")
    band:SetContent(rows)
    local perLine=#choices
    local function weight(a)
        local width=panel.buttonWidth(a.label)
        if a.id=="filter_all" then width=math.max(width,panel.buttonWidth(tr("重新全选","Select all"))) end
        return width
    end
    local neededWidth=false
    if tabs or (not even and (navigation or facets or role=="filters")) then
        local needed=0
        for _,choice in ipairs(choices) do
            local width=weight(choice)+4+((navArt or subArt) and 24 or 0)
            if width*#choices>ui.width-44 then neededWidth=true end
            needed=needed+width
        end
        local limit=ui.width-44
        if facets and ui.state.model.roomyPairs then
            limit=ui.width-32-14-12-math.floor(383+(ui.width-panel.size())*.5)
        end
        -- Built-in navigation labels fit one row in all nine locales.
        -- Keep two rows for exceptional strings instead of shrinking to
        -- unreadable text. The choice is independent of the selected tab.
        if needed>limit*(navigation and 1.35 or 1) then perLine=math.ceil(#choices/2) end
    end
    local line
    for i,a in ipairs(choices) do
        if (i-1)%perLine==0 then
            line=U.construct("HorizontalBox")
            attach(rows,line,i>1 and 2 or 0)
        end
        local stack=U.construct("VerticalBox")
        if even then
            -- Identical fill and both insets keep the end controls the same
            -- width as the middle ones, even after a count or locale changes.
            U.fill(U.pad(line:AddChildToHorizontalBox(stack),2,0,2,0))
        else
            local slot=U.fill(horizontal(line,stack,(i==#choices or i%perLine==0) and 0 or 4))
            if not tabs or neededWidth then pcall(function() slot:SetSize({SizeRule=1,Value=weight(a)}) end) end
        end
        local chosen=a.active or (facets and a.id==(ui.state.facet or "all"))
            or (rules and a.id==(ui.state.rulePage or "parents"))
        if chosen then group.active=i end
        local face=chosen and (tabs and "tabActive" or "selected") or "tab"
        local decor
        if navArt then
            face=chosen and "navActive" or "nav"
            decor={glyph=symbols[a.id],tint=chosen and "gold" or "sky",strong=true,iconSize=17,size=14}
        elseif navigation then
            face=chosen and "facetActive" or "nav"
            decor={glyph=subArt and symbols[a.id] or nil,tint=chosen and "accent" or "sky",strong=true,size=13}
        end
        local function activate()
            if a.disabled or (chosen and not navigation) then return end
            if rules then
                if not chosen then
                    change(ui,function()
                        ui.state.rulePage=a.id
                        ui.state.error,ui.state.listPosition=nil,nil
                    end)
                end
                return
            end
            if facets then
                change(ui,function() panel.facet(ui.state,a.id) end)
                return
            end
            rowAction(ui,a,ui.state.selected)()
        end
        if facets or role=="filters" then
            attach(stack,filterButton(ui,a.label,activate,face,a.disabled and not chosen,26,
                facets and ("facet_"..a.id) or a.id,13))
        else
            local caption=a.label
            if a.shortLabel and ((monsterStrip and (weight(a)-20)*13/14+12+(subArt and 21 or 0)>(ui.width-44)/#choices-4)
                or (tabs and weight(a)+(navArt and 24 or 0)>(ui.width-44)/#choices-4)) then
                caption=a.shortLabel
                decor.hint={title=a.label,action=a.id,text=a.label}
            end
            attach(stack,button(ui,caption,activate,face,a.disabled and not chosen,nil,
                tabs and (ui.height>=600 and 36 or 30) or 26,a.id,decor))
        end
    end
end

-- Selection actions and display facets have independent state. Only an
-- explicit click on a selection action changes the batch.
local function pairToolbar(ui,parent)
    local s=ui.state
    local m=s.model
    local all=m.filters[1]
    local reset=tr("重新全选","Select all")
    local longest=panel.buttonWidth(reset)>panel.buttonWidth(all.label) and reset or all.label
    local layout=panel.pairFilterLayout(ui.width,longest,m.facets)
    local row=U.construct("HorizontalBox")
    attach(parent,row,5)
    pf.row(ui,"bulk")
    horizontal(row,button(ui,all.label,rowAction(ui,all,s.selected),"ghost",false,
        layout.selectWidth,29,all.id,
        {glyph=all.active and "box" or "pair",iconSize=18,iconTint="accent",tint="title",size=13,strong=true}),1)
    local caption=s.pairOptions and "−" or "⋯"
    horizontal(row,button(ui,caption,function() change(ui,function()
        s.pairOptions=not s.pairOptions
        s.measuredList=nil
    end) end,s.pairOptions and "facetActive" or "ghost",false,layout.menuWidth,27,{text=m.description or all.label},
        {glyph=s.pairOptions and "up" or "down",iconOnly=true,tint="accent"}),1)
    -- One logical group keeps left/right and shoulder navigation in order.
    local group=pf.row(ui,"facets")
    for i,a in ipairs(m.facets) do
        if i==layout.wrapBefore then
            row=U.construct("HorizontalBox")
            attach(parent,row,4)
        end
        local on=a.id==(s.facet or "all")
        if on then group.active=i end
        local gap=(i==#m.facets or i+1==layout.wrapBefore) and 0 or layout.gap
        local slot=U.fill(horizontal(row,filterButton(ui,a.label,function()
            if not on then change(ui,function() panel.facet(s,a.id) end) end
        end,on and "facetActive" or "facet",false,27,"facet_"..a.id,12,on and "accent" or "sky"),gap))
        slot:SetSize({SizeRule=1,Value=layout.weights[i]})
    end
    if s.pairOptions then
        local line=U.construct("HorizontalBox")
        attach(parent,line,5)
        pf.row(ui,"filters")
        for i=2,#m.filters do
            local a=m.filters[i]
            local slot=U.fill(horizontal(line,filterButton(ui,a.label,rowAction(ui,a,s.selected),
                a.active and "facetActive" or "quiet",a.disabled,28,a.id,11,
                a.active and "accent" or "sky"),i==#m.filters and 0 or 3))
            slot:SetSize({SizeRule=1,Value=panel.buttonWidth(a.label,0)})
        end
    end
    -- The open and close controls share one anchor. Put the expanded
    -- paragraph after both button rows so its length cannot shift either.
    local height=panel.pairSummaryHeight(m,s.pairOptions,ui.height)
    if height then
        local summary=U.construct("ScrollBox")
        ui.summaryScroll=summary
        summary:AddChild(wrap(label(tostringDetail(m.description),12,"sky")))
        attach(parent,U.sized(summary,nil,height),5)
    end
    divider(parent,1)
end

local function selectRow(ui,r,follow,member,section)
    if active~=ui or r.disabled then return end
    local s=ui.state
    local previous=s.selected
    local fromMember=s.inspectMember
    if member and not section then
        local focus=ui.padActive and ui.nav.focus
        s.fromTeamDetail=focus and focus.padRow.key=="inspect"..member
    end
    local changed=s.inspectMember~=member or s.buildSection~=section
    s.inspectMember,s.buildSection=member,section
    if follow and ui.padActive then M.resetPad() end
    capture(ui)
    if previous~=r.id or not changed then panel.select(s,r) end
    if active~=ui then return end
    if previous==r.id and not changed and ui.visibleRows[previous] and not s.error then
        ui.nav.focus=ui.visibleRows[previous]
        return
    end
    local old,new=ui.visibleRows[previous],ui.visibleRows[r.id]
    if ui.replaceCard and old and new and not s.error and not s.confirm then
        local ok,err=pcall(ui.replaceCard,r)
        if ok then
            old.padRole=old.inactiveRole
            new.padRole="rowSelected"
            if old~=new then old.paintRow(ui.padActive and "normal" or old.mouseState) end
            new.paintRow()
            if old.rail then old.rail:SetBrushColor(theme.rail) end
            if new.rail then new.rail:SetBrushColor(theme.accent) end
            ui.focusRow,ui.nav.focus=new.w,new
            if ui.padActive and section and ui.nav.keys.buildSections then
                ui.nav.focus=ui.nav.keys.buildSections[section]
            elseif ui.padActive and member and ui.nav.keys.details then
                ui.nav.focus=ui.nav.keys.details[1]
            elseif ui.padActive and fromMember and previous==r.id and r.team then
                local origin=s.fromTeamDetail and ui.nav.keys["inspect"..fromMember]
                ui.nav.focus=origin and origin[1] or new.padRow[fromMember+1] or new
            end
            if follow and ui.listScroll then
                pcall(function() ui.listScroll:ScrollWidgetIntoView(new.w,false,0,0) end)
            end
            return
        end
        fontWarning("replaceCard","Detail refresh unavailable: "..tostring(err))
    end
    s.followSelection=follow
    draw(ui)
end

local function placeMember(ui,source,n)
    if active~=ui or ui.state.confirm then return end
    local action,id=members.drop(source,n)
    if not action then return end
    if source.whole then
        -- Dragging the team name follows the same overwrite review as Apply.
        return rowAction(ui,source.whole,id)()
    end
    ui.state.dropping=n
    panel.action(ui.state,{id=action},id)
    ui.state.dropping=nil
end

-- Compact, fixed targets remain visible even when search or a category
-- hides the four editable rows, or the list is scrolled to the last team.
local function memberTargets(ui,parent)
    local heading=U.construct("HorizontalBox")
    ui.memberHeading=heading
    attach(parent,heading,4)
    ui.memberButtons,ui.memberTargets,ui.memberRows,ui.dragSources={},{},{},{}
    ui.memberHits={}
    ui.nativeDrag=padDevice.pointer and padDevice.pointer()~=nil
    for n=1,4 do
        local r=ui.state.model.rows[n]
        local plate=roundedPanel("groupTitle",3,1,4)
        ui.memberTargets[n]=plate
        local line=U.construct("HorizontalBox")
        plate:SetContent(line)
        -- The four shortcuts mirror the editable rows. Keep them out of the
        -- controller focus order so the pad has one stop per build.
        local b,box=U.button(ui.group,"",nil,26,function()
            if ui.visibleRows[n] then return selectRow(ui,r,true) end
            change(ui,function()
                local state=ui.state
                state.query,state.facet,state.listPosition,ui.queryText="","all",nil,""
                state.followSelection=true
                panel.select(state,r)
            end)
        end,11)
        buttonFace(ui.pc,b,"quiet")
        b.label=nil
        U.pad(b.w:SetContent(plate),0,0,0,0)
        pcall(function() plate.Slot:SetHorizontalAlignment(0) end)
        local frame=clickLayer(ui,b,box)
        U.fill(horizontal(heading,frame,n<4 and 3 or 0))
        ui.memberHits[n]=b.latch or b.w
        members.bind(ui,b,members.slot(r),true)
        U.vcenter(horizontal(line,U.sized(fitText(label("#"..n,12,"accent").w,1),16,19),3))
        if ui.width>=920 and not ui.art.icon(line,r.portraitKind,19,3) then
            horizontal(line,U.sized(U.construct("Spacer"),19,19),3)
        end
        local name=label(r.label:gsub("^#%d%s+",""),11,"sky")
        pcall(function() name.w:SetTextOverflowPolicy(1) end)
        U.fill(U.vcenter(horizontal(line,U.sized(fitText(name.w,1),nil,19),2)))
        local counter
        if r.remaining~=nil then
            local value=(r.remaining==0 and "" or r.lowerBound and "≥" or "≈")..r.remaining
            local badge=label(value,12,r.remaining==0 and "ok" or "gold",true)
            ui.art.strong(badge)
            counter=fitText(badge.w,3)
        end
        U.vcenter(horizontal(line,U.sized(counter or U.construct("Spacer"),ui.width>=1100 and 26 or 22,20)))
        hints.bind(ui,b.latch or b.w,{title=r.label,text=(r.estimate and r.estimate.."\n" or "")..ui.state.model.memberHint})
    end
end

local function memberButton(ui,line,r,i)
    -- Every lineup uses four portrait columns. Empty ones must never
    -- register an action, controller stop, tooltip or drag source.
    local size=ui.width>=920 and 24 or 20
    local gap=i<4 and 2 or 0
    if not r.team[i] then
        horizontal(line,U.sized(U.construct("Spacer"),size+8,1),gap)
        return
    end
    local source=members.request(r,i)
    local part=r.sections[i+1]
    local badge=part.teamStatus
    local kind=badge and badge.kind or "missing"
    local gear=part.accessory
    local detail=gear and ("\n"..gear.title.."\n"..gear.traits) or ""
    if gear and gear.note then detail=detail.."\n"..gear.note end
    local hint={title=source.title,text=source.text..detail.."\n"..ui.state.model.memberHint}
    local frame=button(ui,tostring(i),function() selectRow(ui,r,false,i) end,
        glass.statusRole(badge),false,size+8,29,hint)
    local entry=ui.group.buttons[#ui.group.buttons]
    entry.teamMember=source
    members.bind(ui,entry,source)
    ui.memberButtons[#ui.memberButtons+1]=entry
    local portrait=ui.art.portrait(r.team[i],size)
    if kind~="missing" then
        portrait=ui.art.badged(portrait or U.sized(label(tostring(i),10,"title",true).w,size,size),badge,size)
    end
    if portrait then
        -- UButton owns one child. The original number leaves the widget
        -- tree and can be collected while the portrait still has focus.
        entry.label=nil
        entry.w:SetContent(portrait)
    end
    U.vcenter(horizontal(line,frame,gap))
end

local function buildRows(ui,parent)
    ui.visibleRows={}
    local s=ui.state
    local rows,total,count=panel.page(s)
    if ui.pairToolbar then pairToolbar(ui,parent)
    elseif s.model.facets and not s.model.skillCostFilter and not s.model.teamBrowser then segments(ui,parent,s.model.facets,"facets") end
    local reserveDeck=panel.largeReserves(s.model,ui.height,ui.width)
    local columns=s.model.columns
    if reserveDeck then columns=nil end
    local skillColumn=s.model.screen=="quotas" or s.model.buildSkills
    local portraitColumn=s.model.key=="buildSpecies" or s.model.key=="buildPeak" or s.model.teamBrowser
    if columns and not (portraitColumn or skillColumn) then
        for _,r in ipairs(rows) do if r.portraitKind then portraitColumn=true;break end end
    end
    local function numericColumn(index)
        return skillColumn or (s.model.key=="buildSpecies" and index==3)
    end
    local function columnWidth(col)
        if not col then return 84 end
        if s.model.screen=="locks" then return col.width end
        local width=panel.buttonWidth(col.label,col.width)
        if s.model.key=="builds" then return math.min(width,math.max(94,math.floor(ui.width*.135))) end
        if s.model.screen=="quotas" then return math.min(width,math.floor(ui.width*.12)) end
        if s.model.screen=="builds" then
            return math.min(width,math.floor(ui.width*.09))
        end
        return width
    end
    local actionWidth
    if columns and (s.model.screen=="wanted" or s.model.screen=="builds") then
        actionWidth=0
        for _,row in ipairs(s.model.rows) do
            for _,a in ipairs(row.actions or {}) do
                actionWidth=math.max(actionWidth,panel.buttonWidth(a.label,a.width or 82))
            end
        end
    end
    if s.model.screen=="builds" and actionWidth then
        if s.model.buildSkills then
            actionWidth=math.max(actionWidth,panel.buttonWidth(tr("添加技能","Add talent")),
                panel.buttonWidth(tr("移除技能","Remove talent")))
        end
        actionWidth=math.min(actionWidth,math.floor(ui.width*.135))
        if s.model.key=="builds" then actionWidth=math.min(156,math.floor(ui.width*.14)) end
    end
    if s.model.teamBrowser then memberTargets(ui,parent)
    elseif s.model.inlineQuotas then
        local grid=glass.talentGrid(ui.width)
        ui.talentGrid=grid
        local heading=U.construct("HorizontalBox")
        attach(parent,heading,3)
        local function caption(text,width,gap)
            local cell=fitText(label(text,12,"hint",width~=nil).w,width and 2 or 1)
            return horizontal(heading,U.sized(cell,width,19),gap)
        end
        U.pad(U.fill(caption(tr("技能树","Talent"))),43,0,4,0)
        if grid.sp>0 then caption("SP",grid.sp) end
        caption(tr("持有","Owned"),grid.owned,8)
        caption(tr("预留","Minimum"),grid.group,3)
    elseif columns then
        local heading=U.construct("HorizontalBox")
        attach(parent,heading,3)
        -- Mirror the rail, button padding, icon and caption inset of each row.
        local start=5+4+(skillColumn and 21 or portraitColumn and 25 or 0)+8
        U.pad(U.fill(heading:AddChildToHorizontalBox(U.sized(fitText(label(columns[1].label,13,"hint").w,1),nil,19))),start,0,4,0)
        for col=2,#columns do
            local numeric=numericColumn(col)
            local w=label(columns[col].label,13,"hint",not numeric).w
            horizontal(heading,U.sized(fitText(w,numeric and 3 or 2),columnWidth(columns[col]),19),2)
        end
        horizontal(heading,U.sized(U.construct("Spacer"),8,1))
        if actionWidth and actionWidth>0 then horizontal(heading,U.sized(U.construct("Spacer"),actionWidth,1),3) end
    end
    if not s.model.fitPairs and s.model.filters and #s.model.filters>0 then segments(ui,parent,s.model.filters,"filters") end
    local scroll
    ui.hasPager=total>1 or panel.fixedPager(s.model)
    ui.shownList={page=s.page,query=s.query,facet=s.facet,cost=s.minSkillCost}
    local list=U.construct("VerticalBox")
    if s.model.queryable or s.model.fitPairs or (total>1 and not s.model.fields) then
        ui.listColumn=parent
        -- The list takes the remaining space. Its desired height must not
        -- depend on how many rows happened to be on the previous page.
        ui.listViewport=U.sized(list,nil,1)
        pcall(function() ui.listViewport:SetClipping(1) end) -- ClipToBounds
        U.fill(attach(parent,ui.listViewport,4))
    else
        scroll=U.construct("ScrollBox")
        ui.listScroll=scroll
        U.fill(attach(parent,scroll,4))
        scroll:AddChild(list)
    end
    buildFields(ui,list)
    local showParents=s.model.fitPairs and #rows>0 and (s.model.roomyPairs or #rows*60<=((s.pageCapacity or 1)*40))
    local slots=s.pageCapacity or s.model.pageSize or #rows
    if showParents and not s.model.roomyPairs then slots=math.floor(slots*40/60) end
    for i,r in ipairs(rows) do
        local groupTitle=r.groupTitle
        if r.teamGroup and (i==1 or rows[i-1].teamGroup~=r.teamGroup) then groupTitle=r.teamGroup end
        if groupTitle then
            local group=U.construct("HorizontalBox")
            attach(list,group,5)
            local book=ui.art.glyph("book",15,"gold")
            if book then U.vcenter(horizontal(group,book,6)) end
            U.vcenter(horizontal(group,label(groupTitle,13,"gold").w,8))
            U.fill(U.vcenter(horizontal(group,U.sized(surface("rail"),nil,1))))
        end
        pf.row(ui,"row:"..tostring(r.id),scroll)
        local line=U.construct("HorizontalBox")
        local host=line
        if ui.pairToolbar or reserveDeck then
            host=U.construct("VerticalBox")
            U.fill(attach(host,line))
            attach(host,U.sized(surface("rail"),nil,1))
        end
        local lineSlot=attach(list,host,(ui.pairToolbar or reserveDeck) and 0 or (columns and 2 or 4))
        if s.model.teamBrowser and not r.team then ui.memberRows[r.id]=line end
        -- Fill slots share the actual allocated height, including on the
        -- first layout frame and while dragging. An auto-sized stack can
        -- paint and handle clicks *through* the page controls below it.
        if not scroll then U.fill(lineSlot) end
        local name=r.displayLabel or r.label or tostring(r.id)
        local toggle=s.model.roomyPairs and r.actions and r.actions[1] and r.actions[1].id=="toggle" and r.actions[1]
        if r.selected~=nil and not toggle then
            local status=roundedPanel(r.selected and "green" or "off",3,2,4)
            local yes,no=tr("已选","Selected"),tr("已排除","Excluded")
            status:SetContent(label(r.selected and yes or no,12,"title",true).w)
            U.vcenter(horizontal(line,U.sized(status,math.max(panel.buttonWidth(yes,53),panel.buttonWidth(no,53)),nil),4))
        end
        local chosen=s.selected==r.id
        local member=r.facets and r.facets.selected
        local rail
        if ui.pairToolbar or reserveDeck then
            horizontal(line,U.sized(U.construct("Spacer"),6,nil),1)
        else
            rail=surface(chosen and "accent" or "rail")
            horizontal(line,U.sized(rail,3,nil),2)
        end
        if toggle then
            local check=U.construct("HorizontalBox")
            U.vcenter(horizontal(line,check,4))
            toggle={action=toggle,host=check}
        end
        local reserveCard=reserveDeck and r.reserveTarget and r.level
        local twoLines=showParents and r.parents
        local role=(ui.pairToolbar or reserveCard) and "pairRow" or (i%2==1 and "even" or "odd")
        -- pairRow is transparent at rest, so a tint alone would be invisible.
        local rowButton=button(ui,name,function() selectRow(ui,r) end,role=="pairRow" and "even" or role,r.disabled,nil,reserveCard and 51 or (columns and 29 or (twoLines and (s.model.roomyPairs and 48 or 56) or 34)))
        local rowEntry=ui.group.buttons[#ui.group.buttons]
        ui.visibleRows[r.id]=rowEntry
        if s.model.teamBrowser and not r.team and r.portraitKind then
            members.bind(ui,rowEntry,members.slot(r))
        elseif s.model.teamBrowser and r.team then
            members.bind(ui,rowEntry,{team=r.id,whole=r.detailActions[1],portraits=r.team,title=r.heading,text=r.detailActions[1].label})
        end
        rowEntry.inactiveRole,rowEntry.rail=role,rail
        rowEntry.listItem=true
        bindListRow(rowEntry,chosen)
        if s.model.screen=="goals" or s.model.screen=="quotas" or s.model.buildSkills then
            rowEntry.padHint={skill=r.id,row=r}
        elseif r.lockIdentity then rowEntry.padHint={title=r.heading,text=r.sections[1].text}
        elseif r.parents then rowEntry.padHint={title=name,text=r.parents}
        elseif s.model.screen=="completed" then
            if r.member and r.member.completed and s.model.ensureComparison then s.model.ensureComparison(r) end
            local text=r.heading or name
            if r.reworkLabel then text=text.."\n"..r.reworkLabel end
            if r.teamStatus then text=text.."\n"..r.comparison.."\n"..require("team_equipment").describe(r.teamStatus) end
            rowEntry.padHint={text=text}
        elseif s.model.screen~="guide" then rowEntry.padHint={text=name} end
        if chosen then ui.focusRow=rowEntry.w end
        if reserveCard then
            glass.reserveRow(ui,rowEntry,r,label)
            rowEntry.padHint={title=r.label,text=r.reserveTarget}
        elseif not (columns and r.cells) then glass.row(ui,rowEntry,r,twoLines,label) end
        if s.model.screen=="goals" or s.model.screen=="quotas" or s.model.buildSkills then
            hints.bind(ui,rowEntry.latch or rowEntry.w,{skill=r.id,row=r})
        elseif reserveCard or r.lockIdentity then
            hints.bind(ui,rowEntry.latch or rowEntry.w,rowEntry.padHint)
        elseif r.parents and (not twoLines or s.model.roomyPairs) then
            hints.bind(ui,rowEntry.latch or rowEntry.w,{title=name,text=r.parents})
        elseif s.model.screen=="completed" then
            hints.bind(ui,rowEntry.latch or rowEntry.w,rowEntry.padHint)
        elseif s.model.screen~="guide" and not twoLines and panel.buttonWidth(name)>ui.width*.46 then
            hints.bind(ui,rowEntry.latch or rowEntry.w,{text=name})
        end
        local rowSlot=U.fill(horizontal(line,rowButton,4))
        if ui.pairToolbar or reserveCard then U.vcenter(rowSlot) end
        if columns and r.cells then
            -- Put the counts inside the button so the full table row responds
            -- to one hit target and inherits the same hover and pressed states.
            local entry=ui.group.buttons[#ui.group.buttons]
            local strip=U.construct("HorizontalBox")
            local slot=entry.w:SetContent(strip)
            U.pad(slot,4,0,4,0)
            pcall(function() slot:SetHorizontalAlignment(0) end)
            if skillColumn and not r.portraitKind then
                local icon=ui.art.glyph(require("offspring_card").iconName(r.id),21)
                U.vcenter(horizontal(strip,icon or U.sized(U.construct("Spacer"),21,21)))
            elseif r.team then
                local star=r.facets.stars and ui.art.glyph("star",14,"gold")
                U.vcenter(horizontal(strip,star or U.sized(U.construct("Spacer"),14,14),1))
            elseif not ui.art.icon(strip,r.portraitKind,24,1) and portraitColumn then
                U.vcenter(horizontal(strip,U.sized(U.construct("Spacer"),24,24),1))
            end
            pcall(function() entry.label.w:SetTextOverflowPolicy(1) end)
            local title=(s.model.screen=="builds" or r.lockIdentity) and fitText(entry.label.w,1) or entry.label.w
            U.pad(U.vcenter(U.fill(strip:AddChildToHorizontalBox(title))),s.model.key=="builds" and 3 or 8,0,4,0)
            -- The draft can contain several talents. Keep its checks separate
            -- from the single rail that follows the detail being inspected.
            if s.model.buildSkills or s.model.key=="buildPeak" then
                local mark=member and (ui.art.glyph("tick",15,"ok") or label("✓",12,"ok",true).w)
                U.vcenter(horizontal(strip,U.sized(mark or U.construct("Spacer"),16,17),4))
            elseif member and r.rank and ui.width>=1050 then
                local marker=roundedPanel("groupSafe",6,1,9)
                marker:SetContent(label(tr("已选取","Selected"),12,"ok",true).w)
                U.vcenter(horizontal(strip,marker,6))
            end
            for j,cell in ipairs(r.cells) do
                local text=tostring(cell.text)
                local width=r.team and (ui.width>=920 and 72 or 50) or columnWidth(columns[j+1])
                local estimate=s.model.key=="builds" and r.estimate and j==1 and require("synthesis_count").short(r)
                if s.model.key=="builds" and not r.team and j==1 then
                    -- Keep the number in its own bounded cell even if the
                    -- translated progress label or the species name is long.
                    width=math.max(width,math.min(180,math.floor(ui.width*.15)))
                    local share=math.floor(width*.4)
                    local count
                    if estimate and estimate~=text then
                        local counter=label(estimate,12,r.remaining==nil and "hint" or r.remaining==0 and "ok" or "gold",true)
                        ui.art.strong(counter)
                        count=fitText(counter.w,3)
                    end
                    U.vcenter(horizontal(strip,U.sized(count or U.construct("Spacer"),share,21),4))
                    width=width-share-4
                end
                local w
                if r.team and cell.sizes then
                    w=U.construct("HorizontalBox")
                    for n=1,4 do
                        local size=cell.sizes[n]
                        local letter=size and fitText(label(size,12,cell.role or "text",true).w,2)
                        U.fill(horizontal(w,letter or U.construct("Spacer")))
                    end
                else
                    if cell.short and panel.buttonWidth(text,0)>width then text=cell.short end
                    local numeric=numericColumn(j+1)
                    local cellLabel=label(text,s.model.screen=="builds" and 12 or 14,r.rank and ("rank"..r.rank) or cell.role or "text",not numeric)
                    w=cellLabel.w
                    if r.rank and theme["badge"..r.rank] then
                        w=roundedPanel("badge"..r.rank,4,0,9)
                        w:SetContent(cellLabel.w)
                    elseif numeric then w=fitText(w,3)
                    elseif s.model.screen=="builds" or r.lockIdentity then w=fitText(w) end
                end
                U.vcenter(horizontal(strip,U.sized(w,width,nil),2))
            end
        end
        if r.team and r.teamReady then
            for j=1,4 do memberButton(ui,line,r,j) end
        end
        for _,a in ipairs(r.actions or {}) do
            local act=rowAction(ui,a,r.id)
            local check=toggle and a==toggle.action
            local caption=check and (r.selected and "✓" or "–") or a.shortLabel or a.label or a.id
            local role=check and (r.selected and "selected" or "quiet") or
                ((a.id=="removeWanted" or a.id=="buildRemove" or a.id=="buildDelete") and "remove" or (a.id=="addWanted" and "primary" or nil))
            local function onAction()
                s.selected=r.id
                act()
            end
            local ctl
            if s.model.inlineQuotas then
                local middle=a.id=="editQuota"
                local width=middle and ui.talentGrid.count or ui.talentGrid.step
                local tint=middle and (s.model.reservesPaused and "hint" or r.quota>0 and "accent" or "sky") or "title"
                local note={text=r.heading.." · "..r.actions[2].label.."  "..(middle and tr("调整预留份数","Edit minimum") or caption.."1")}
                ctl=U.sized(filterButton(ui,caption,onAction,"quiet",a.disabled,30,note,middle and 13 or 15,tint),width,nil)
                if middle then
                    local entry=ui.group.buttons[#ui.group.buttons]
                    entry.pointerSafe=not s.confirm
                    if r.shared then
                        local line=U.construct("HorizontalBox")
                        local icon=ui.art.glyph("path",13,tint) or label("Σ",12,tint).w
                        U.vcenter(horizontal(line,icon,3))
                        U.vcenter(horizontal(line,entry.label.w))
                        entry.w:SetContent(fitText(line,2))
                    end
                end
            elseif s.model.screen=="builds" and actionWidth then
                local width=actionWidth
                if s.model.key=="builds" and #r.actions==2 then
                    local remove=math.floor(actionWidth*.4)
                    width=a.id=="buildDelete" and remove or actionWidth-remove-3
                end
                ctl=U.sized(filterButton(ui,caption,onAction,role,a.disabled or a.enabled==false,29,a.id,12),width,nil)
            else
                ctl=button(ui,caption,onAction,role,a.disabled or a.enabled==false,
                    check and (ui.pairToolbar and 22 or 28) or actionWidth or panel.buttonWidth(a.label or a.id,a.width or 82),
                    check and (ui.pairToolbar and 22 or 28) or (columns and 29 or 36),check and {text=a.label} or a.id,
                    check and ui.pairToolbar and {glyph=r.selected and "tick" or "minus",iconSize=17,iconOnly=true,
                        tint=r.selected and "mintInk" or "hint",size=12} or nil)
            end
            U.vcenter(horizontal(check and toggle.host or line,ctl,check and 0 or 3))
        end
        if actionWidth and actionWidth>0 and #(r.actions or {})==0 and not r.team then
            horizontal(line,U.sized(U.construct("Spacer"),actionWidth,1),3)
        end
    end
    if s.model.teamWarning then attach(list,wrap(label(s.model.teamWarning,12,"warn")),5) end
    if not scroll and #rows>0 and #rows<slots then
        -- Keep the short final page aligned with full pages; leave the unused
        -- part of the list empty rather than stretching one row to fill it.
        local filler=attach(list,U.construct("Spacer"))
        pcall(function() filler:SetSize({SizeRule=1,Value=slots-#rows}) end)
    end
    if #rows==0 and (s.model.rows~=nil or s.model.queryable) then
        local empty=s.facet=="stars" and s.model.emptyFavorites or s.model.emptyText
        if s.model.roomyPairs and s.model.facets then empty=tr("此分类暂无配对","No pairs in this category") end
        attach(list,wrap(label(s.query~="" and tr("没有匹配项","No matches") or (empty or tr("当前没有可选项","No entries available")),15,"hint")))
    end
    local pos=s.listPosition
    if scroll and pos and pos.page==s.page and pos.query==s.query and pos.facet==s.facet and pos.cost==s.minSkillCost then
        pcall(function() scroll:SetScrollOffset(pos.offset) end)
    end
    if s.followSelection and ui.focusRow then
        if scroll then pcall(function() scroll:ScrollWidgetIntoView(ui.focusRow,false,0,0) end) end
        s.followSelection=nil
    end
    if ui.hasPager then
        pf.row(ui,"pager")
        local nav=U.construct("HorizontalBox")
        attach(parent,nav)
        local previous,nextPage=tr("上一页","Previous"),tr("下一页","Next")
        horizontal(nav,button(ui,previous,function() change(ui,function() panel.turnPage(s,-1) end) end,nil,s.page==1,
            panel.buttonWidth(previous,78)+14,28,nil,{glyph="left",size=12,strong=true}),0)
        local p=label(ui.pairToolbar and (s.page.."    /    "..total) or
            (tr("%d / %d 页　共 %d 项","%d / %d   ·   %d results")):format(s.page,total,count),14,"hint",true)
        if ui.pairToolbar then ui.art.strong(p) end
        U.fill(U.vcenter(horizontal(nav,U.sized(fitText(p.w),nil,26))))
        horizontal(nav,button(ui,nextPage,function() change(ui,function() panel.turnPage(s,1) end) end,nil,s.page>=total,
            panel.buttonWidth(nextPage,78)+14,28,nil,{after="right",size=12,strong=true}),0)
    end
end

local function pairFooter(ui,parent,actions)
    local left,right={},{}
    local total=0
    for _,a in ipairs(actions) do
        if a.id=="all" then right[#right+1]=a
        else left[#left+1]=a end
    end
    -- An empty selection has no executable action. Keep a visual placeholder
    -- in the view only so F6 does not move into the review hit target.
    if #right==0 then right[1]={id="all",label=tr("核对所选配对","Review selected pairs"),disabled=true} end
    table.insert(right,1,{id="search",label=tr("重新搜索","Search again")})
    local cells={}
    local function add(a,push)
        local label=a.label
        local role,opt="ghost",{size=12,tint="sky",strong=true}
        if a.id=="routeReserves" then
            local k,body=label:match("^([^ ]+)  (.+)$")
            if k and #k<=6 then opt.key=k; label=body end
        elseif a.id=="search" then
            role="quiet"; opt.key=locale.keys("F6")
        elseif a.id=="all" then
            role="primary";opt.key="F9";opt.after="right";opt.tint="ink";opt.size=13
        else opt.glyph=a.id=="goals" and "book" or "path" end
        local width=panel.buttonWidth(label)+(opt.key and panel.buttonWidth(opt.key,0) or 22)+(opt.after and 15 or 0)
        cells[#cells+1]={a=a,role=role,opt=opt,label=label,width=width,push=push}
        total=total+width+6
    end
    for _,a in ipairs(left) do add(a) end
    for i,a in ipairs(right) do add(a,i==1) end
    local tight=total>ui.width-40
    if tight then
        -- Keep the footer on one line even when longer translations and a
        -- route notice would leave less than one selectable row.
        for _,cell in ipairs(cells) do
            local id=cell.a.id
            local short=id=="search" and tr("搜索","Search")
                or id=="all" and tr("核对批量合成","Review batch")
            if short and panel.buttonWidth(short)<panel.buttonWidth(cell.label) then
                local saved=panel.buttonWidth(cell.label)-panel.buttonWidth(short)
                cell.label,cell.width,total=short,cell.width-saved,total-saved
            end
        end
    end
    divider(parent,ui.height>=600 and 10 or 6)
    local line=U.construct("HorizontalBox")
    if total>ui.width-40 then
        local fit=U.construct("ScaleBox")
        fit:SetStretch(2)
        fit:SetContent(U.sized(line,total,36))
        attach(parent,U.sized(fit,nil,34),2)
    else attach(parent,line,2) end
    local toggle=tr("勾选","Toggle")
    if total+62+panel.buttonWidth(toggle,0)<=ui.width-40 then
        U.vcenter(horizontal(line,ui.art.key("Ins"),6))
        U.vcenter(horizontal(line,label(toggle,12,"hint").w,11))
        U.vcenter(horizontal(line,U.sized(surface("frame"),1,16),8))
    end
    for _,cell in ipairs(cells) do
        local a=cell.a
        if cell.push then U.spacer(line) end
        horizontal(line,button(ui,cell.label,function()
            if not a.disabled and a.enabled~=false then rowAction(ui,a,ui.state.selected)() end
        end,cell.role,
            a.disabled or a.enabled==false,cell.width,ui.height>=600 and 36 or 31,a.id,cell.opt),6)
    end
    return true
end

local function buildActions(ui,parent)
    pf.row(ui,"footer")
    local actions=ui.state.model.actions or {}
    if #actions==0 then return end
    if ui.state.model.roomyPairs and ui.state.model.facets and ui.state.model.filters then
        return pairFooter(ui,parent,actions)
    end
    divider(parent,5)
    local footer=ui.art.card("strip",7,4,9)
    attach(parent,footer)
    local rows=U.construct("VerticalBox")
    footer:SetContent(rows)
    local line,occupied
    local maxWidth=ui.width-48
    local ordered={}
    local function priority(a)
        if a.id=="back" or a.id=="buildBack" or a.discardEdits then return 1 end
        if a.id=="buildSearch" or a.id=="reserveBuild" or a.id=="buildSave" then return 3 end
        if a.id:match("^apply") or a.id=="all" or a.id=="search" or a.id=="resume" or
            a.id=="freshPreview" or a.id=="reserve" then return 3 end
        return 2
    end
    for n=1,3 do
        for _,a in ipairs(actions) do
            if priority(a)==n then ordered[#ordered+1]=a end
        end
    end
    -- Allocate the whole footer before placing any button. In particular
    -- switching active/paused must not move the controls or add another row.
    local model=ui.state.model
    local function measure(a)
        local decor=ui.state.model.tabs and ui.width>=920 and ui.height>=535 and
            (((a.id=="back" or a.id=="buildBack") and {glyph="back",strong=true,size=13,tint="sky"}) or
             ((a.id=="buildSave" or a.id=="buildSearch" or a.id=="reserveBuild") and {glyph=a.id=="buildSave" and "save" or "target",strong=true,size=13,tint="ink"}) or
             ((a.id=="applySettings" or a.id=="search") and {after="refresh",strong=true,size=13,tint="ink"}))
        local width=panel.buttonWidth(a.label or a.id)+(decor and 24 or 0)
        if a.id=="toggleQuotas" then
            width=math.max(panel.buttonWidth(tr("启用技能预留","Enable reserves")),
                panel.buttonWidth(tr("暂停技能预留","Pause talent reserves")))
        end
        return width,decor
    end
    local sum=0
    for _,a in ipairs(ordered) do sum=sum+measure(a) end
    local notice=(model.saveRules or model.teamBrowser or model.screen=="quotas" or model.inlineQuotas) and 180 or 0
    local scale=math.min(1,(maxWidth-4*#ordered-notice)/sum)
    if scale<.72 then scale=1 end
    local pushed=false
    for _,a in ipairs(ordered) do
        local title=a.label or a.id
        local width,decor=measure(a)
        width=math.floor(width*scale)
        if not line or occupied+width+4>maxWidth then
            line=U.construct("HorizontalBox")
            attach(rows,line,1)
            occupied,pushed=0,false
        end
        local rank=priority(a)
        if rank>1 and not pushed then
            if ui.state.model.saveRules then
                ui.ruleNotice=label("",12,"ok")
                U.fill(U.vcenter(horizontal(line,U.sized(fitText(ui.ruleNotice.w,1),nil,28),6)))
                ruleStatus(ui,os.clock(),false)
            elseif model.reserveNotice or model.screen=="quotas" and model.description then
                local note=model.reserveNotice or model.description
                local summary=U.sized(fitText(label(note,12,model.reservesPaused and "warn" or "sky").w,1),nil,28)
                hints.bind(ui,summary,{text=note})
                U.fill(U.vcenter(horizontal(line,summary,8)))
            elseif ui.state.model.teamBrowser and ui.state.model.memberHint then
                local hint=ui.state.model.memberHint
                local tip=U.sized(wrap(label(hint,11,"sky")),nil,30)
                pcall(function() tip:SetClipping(1) end)
                hints.bind(ui,tip,{text=hint})
                U.fill(U.vcenter(horizontal(line,tip,6)))
            else U.spacer(line) end
            pushed=true
        end
        local role=rank==3 and "primary" or (a.id=="discard" and "danger" or (rank==1 and "quiet" or "button"))
        horizontal(line,button(ui,title,function() rowAction(ui,a,ui.state.selected)() end,role,
            a.disabled or a.enabled==false,width,decor and 33 or 30,a.id,decor or {size=13}),4)
        occupied=occupied+width+4
    end
end

local function header(ui,parent,title)
    pf.row(ui,"head")
    local head=U.construct("HorizontalBox")
    local review=ui.state.confirm and ui.state.confirm.action.skillChanges and not ui.state.confirm.skill
    local ornate=ui.state.model.tabs and (not ui.state.confirm or review) and ui.width>=840
    attach(parent,head,ornate and (ui.height>=600 and 10 or 6) or 3)
    local crest=ui.art.crest()
    U.vcenter(horizontal(head,crest or U.sized(U.construct("Spacer"),43,34),8))
    local workspace=ui.state.model.tabs and not ui.state.confirm
    local stacked=workspace and ui.width<1000
    local caption=U.construct((workspace and not stacked) and "HorizontalBox" or "VerticalBox")
    U.fill(U.vcenter(horizontal(head,caption,8)))
    local heading=label(title,stacked and 16 or ornate and 20 or 21,ui.state.model.tabs and "gold" or "title")
    if ornate then ui.art.strong(heading) end
    ui.padLegend=label("",stacked and 10 or 12,"value")
    ui.shortLegend=workspace
    -- Reserve the legend's height even while the mouse is active.
    local fit=fitText(ui.padLegend.w,1)
    if workspace then
        local brand=U.construct("HorizontalBox")
        U.vcenter(horizontal(brand,heading.w,7))
        if M.version then U.vcenter(horizontal(brand,label(M.version,11,"sky",true).w)) end
        if stacked then
            -- The allocated height stays the same when the input device
            -- changes. Long translations get the full width of this column.
            local name=fitText(brand,1)
            attach(caption,U.sized(name,nil,21))
            attach(caption,U.sized(fit,nil,13))
        else
            U.vcenter(horizontal(caption,brand,9))
            U.fill(U.vcenter(horizontal(caption,U.sized(fit,nil,30))))
        end
    else
        attach(caption,ui.state.confirm and U.sized(fitText(heading.w,1),nil,30) or wrap(heading),ornate and 0 or 3)
        attach(caption,U.sized(fit,nil,15))
    end
    ui.padLegend.w:SetVisibility(U.COLLAPSED)
    if review or workspace then
        local switch=glass.dark and tr("浅色","Light") or tr("深色","Dark")
        local switchWidth=math.max(panel.buttonWidth(tr("浅色","Light")),panel.buttonWidth(tr("深色","Dark")))
        horizontal(head,button(ui,switch,function()
            change(ui,function() glass.dark=not glass.dark end)
        end,ornate and "ghost" or "quiet",false,switchWidth+(ornate and 20 or 0),30,"detailTheme",
            ornate and {glyph=glass.dark and "day" or "moon",iconTint="gold",tint="title",size=13,strong=true}),7)
    end
    local last=ui.state.model.lastBatch
    if last and not ui.state.confirm then
        local title=last.label
        local key
        if ornate and last.id=="recovery" then
            key=locale.keys("F5")
            title=tr("上次批次","Last batch")
        end
        horizontal(head,button(ui,title,rowAction(ui,last),last.active and "facetActive" or (ornate and "ghost" or "quiet"),
            last.disabled,panel.buttonWidth(last.label)+(key and 12 or 0),30,last.id,
            ornate and {key=key,tint=last.active and "accent" or "title",size=13,strong=true}),8)
    end
    if ui.state.model.tabs and not ui.state.confirm then
        local help=require("workshop_guide").button()
        horizontal(head,button(ui,help,function() M.openGuide() end,ornate and "ghost" or "quiet",false,
            panel.buttonWidth(help)+(ornate and 20 or 0),30,"guide",
            ornate and {glyph="book",iconTint="gold",tint="title",size=13,strong=true}),7)
    end
    local guide=ui.state.model.screen=="guide" or ui.state.model.screen=="eligibility"
    local back=not guide and ui.state.model.back~=false and not ui.state.model.tabs
    for _,a in ipairs(ui.state.model.actions or {}) do
        if a.id=="back" or a.back then back=false end
    end
    if back and not ui.state.confirm then
        local text=tr("返回","Back")
        horizontal(head,button(ui,text,function() ui.state.dispatch("back",ui.state.selected) end,"quiet",false,panel.buttonWidth(text)),6)
    end
    local close=guide and ("F8  "..tr("返回","Back")) or tr("关闭","Close")
    local closeArt=ornate and skin.glyph(ui.pc,"x")
    horizontal(head,button(ui,close,function()
        if ui.state.confirm and ui.state.model.saveRules then return M.backFromConfirmation() end
        ui.state.dispatch(guide and "back" or "close")
    end,closeArt and "ring" or "quiet",false,closeArt and 32 or panel.buttonWidth(close),32,
        closeArt and {text=close} or nil,closeArt and {glyph="x",iconOnly=true,iconSize=16,tint="title",size=11}))
end

local function metrics(ui,parent,items)
    local wideBar=ui.state.model.roomyPairs and ui.width>=920
    local bar=ui.art.card("metrics",8,wideBar and ui.height>=600 and 8 or 5,9)
    attach(parent,bar,wideBar and 9 or 5)
    local line=U.construct("HorizontalBox")
    bar:SetContent(line)
    for i,m in ipairs(items) do
        local value=tostring(m.value)
        -- Real previews use a fixed band. Digits, counts and translations
        -- must not change the height or move the checkboxes below it.
        local preview=ui.state.model.roomyPairs
        local wide=not m.report and (preview and not wideBar or not preview and panel.buttonWidth(value,0)>118)
        local pair=U.construct(wide and "VerticalBox" or "HorizontalBox")
        local slot=U.fill(horizontal(line,pair,i==#items and 0 or 8))
        if m.report then pcall(function() slot:SetSize({SizeRule=1,Value=1.38}) end) end
        if preview and m.report then
            pf.row(ui,"eligibility")
            U.fill(U.vcenter(horizontal(pair,button(ui,m.label.."  "..value,function() M.openGuide(m.report) end,
                "ghost",false,nil,wideBar and 27 or 34,"eligibility",
                {glyph=wideBar and "paw" or nil,after="right",tint="gold",size=13,strong=true}))))
        elseif wideBar then
            local content=U.construct("HorizontalBox")
            U.vcenter(horizontal(content,ui.art.strong(label(m.label,13,"sky")).w,8))
            U.vcenter(horizontal(content,ui.art.strong(label(value,15,"title")).w))
            U.fill(horizontal(pair,U.sized(fitText(content),nil,27)))
        elseif preview then
            attach(pair,U.sized(fitText(label(m.label,12,"sky",true).w),nil,16))
            attach(pair,U.sized(fitText(ui.art.strong(label(value,14,"title",true)).w),nil,18))
        elseif m.report then
            pf.row(ui,"eligibility")
            local text=value.."  "..tr("详情","Details")
            U.fill(U.vcenter(horizontal(pair,wrap(label(m.label,13,"hint")),6)))
            U.vcenter(horizontal(pair,button(ui,text,function() M.openGuide(m.report) end,
                "selected",false,panel.buttonWidth(text),27,"eligibility")))
        elseif wide then
            attach(pair,wrap(label(m.label,13,"hint")),2)
            attach(pair,wrap(label(value,14,"value")))
        else
            U.fill(U.vcenter(horizontal(pair,wrap(label(m.label,13,"hint")),6)))
            U.vcenter(horizontal(pair,label(value,16,"value").w))
        end
        if i<#items then
            U.vcenter(horizontal(line,U.sized(surface("rule"),1,15),8))
        end
    end
end

-- A line key is only useful for edges actually in the displayed tree.
local function routeKey(d,line,node)
    local batch,later=false,false
    local function visit(n,depth)
        if not n or not n.first or depth>=3 then return end
        if n.state=="batch" then batch=true else later=true end
        visit(n.first,depth+1)
        visit(n.second,depth+1)
    end
    visit(node,0)
    local function sample(dashed,title)
        local role=dashed and "routePath" or "accent"
        horizontal(line,U.sized(U.construct("Spacer"),12,1))
        for i=1,dashed and 3 or 1 do
            U.vcenter(horizontal(line,U.sized(d.surface(role,0,0,0),dashed and 5 or 19,2),i==3 and 5 or 3))
        end
        U.vcenter(horizontal(line,d.label(title,11,"hint").w))
    end
    if batch then sample(false,tr("本批产出","This batch")) end
    if later then sample(true,tr("后续合成计划","Planned later steps")) end
end

-- A native button wraps the existing measured skill row. Its transparent
-- face leaves the scroll layout, level, badges, SP and tooltips intact.
local function skillHit(ui,widget,part,group)
    if not (part.skill and ui.state.model.tabs) then return widget end
    ui.skillIndex=(ui.skillIndex or 0)+1
    pf.row(ui,group or "skill"..ui.skillIndex,ui.detailScroll)
    local hint={skill=part.skill,text=part.text}
    local b,box=U.button(ui.group,part.name or part.text or "",nil,30,function()
        local data=ui.state.model.hintData
        M.openGuide(require("talent_report").get(data and data.db,part.skill,part.name))
    end,12)
    pf.add(ui,b,hint)
    buttonFace(ui.pc,b,"ghost")
    b.label=nil
    local slot=b.w:SetContent(widget)
    b.mouseBase=rgba(0,0,0,0)
    b.w:SetBackgroundColor(b.mouseBase)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    pcall(function() box:ClearHeightOverride() end)
    b.pointerSafe=true
    local frame=clickLayer(ui,b,box)
    hints.bind(ui,b.latch or b.w,hint)
    return frame
end

local function details(ui,middle,selected)
    local model=ui.state.model
    if model.teamForecast and selected and selected.team then model.teamForecast(selected) end
    if not ui.goalDeck and model.screen=="wanted" and not model.detail and
        not (selected and (selected.sections or selected.detail or selected.detailActions)) then return end
    local emptyPreview=model.roomyPairs and model.facets and not selected
    local text=selected and (selected.detail or selected.label) or ui.goalEmpty or model.detail
    if emptyPreview then
        text=tr("本分类没有配对。切回「全部」可查看本批配对，已勾选的项目保持不变。",
            "No pairs in this category. Select All to see the batch. Your selections are unchanged.")
    end
    local skillList=model.screen=="goals" or model.screen=="quotas" or model.buildSkills
    local archive=model.screen=="completed" or model.screen=="trainingItems"
    if (archive or skillList or model.screen=="builds" or model.screen=="locks") and not selected then
        text=model.emptyText or tr("没有匹配项","No matches")
        if model.screen=="locks" and ui.state.query~="" then text=tr("没有匹配项","No matches") end
    end
    if not selected and not text and not model.detailTitle then return end
    local light=not glass.dark and (model.treeGoal or model.monsterSheet or skillList or model.screen=="preview" or model.screen=="wanted" or model.screen=="routeReserves" or model.screen=="completed" or model.screen=="trainingItems" or model.screen=="builds" or model.screen=="locks")
    local d=ui.art.details(light)
    local child=model.screen=="preview" and selected and selected.name and selected.grade and selected.parents
        and selected.parentNames and selected.sections and not selected.detailActions
    local reserve=selected and selected.reserveTarget
    local route=selected and selected.routePicture
    local spacious=(child or emptyPreview or (reserve and not ui.goalDeck)) and ui.width>=980 and ui.height>=600
    local compactSkill=skillList and ui.height<510
    local right=ui.art.card(light and "cream" or "night",spacious and 20 or compactSkill and 8 or 12,spacious and 16 or compactSkill and 6 or 9,12)
    local width=model.screen=="guide" and 590 or (model.queryable and 265 or (model.screen=="preview" and 398 or 334))
    if model.treeGoal then width=578
    elseif ui.goalDeck or model.screen=="wanted" then width=ui.goalDeck and 578 or 484
    elseif model.roomyPairs or child or (reserve and ui.width>=920) then width=383
    elseif archive or model.key=="builds" then width=math.floor((panel.size(ui.state)-42)/2)
    elseif skillList or model.screen=="builds" or model.screen=="locks" then width=353 end
    ui.detailBase=width
    if middle then
        ui.detailBox=U.sized(right,width,nil)
        horizontal(middle,ui.detailBox)
    else ui.pendingDetail=right end
    if model.key=="builds" and (not selected or selected.overview or selected.team or
        (selected.actions and selected.actions[1] and selected.actions[1].id=="buildEdit" and not selected.portraitKind)) then
        local browser=require("build_browser")
        local member=selected and selected.team and ui.state.inspectMember
        local row=member and browser.member(selected,member,model.monsterCatalog) or selected
        local kit={attach=attach,horizontal=horizontal,fit=fitText,wrap=wrap,skill=skillHit,
            nav=filterButton,action=rowAction,openGuide=M.openGuide,
            inspect=function(i) selectRow(ui,selected,false,i) end,
            section=function(i) selectRow(ui,selected,false,member,i) end,
            place=function(n) placeMember(ui,members.request(selected,member),n) end,
            sheet=function()
                local report=require("monster_profile").report(model,row,not member and ui.visibleRows or nil)
                if report then M.openGuide(report) end
            end}
        if row and row.team then return browser.team(ui,right,row,d,kit) end
        if not row or not row.overview then return browser.empty(ui,right,row,d,kit) end
        return require("build_overview").mount(ui,right,row,d,kit)
    end
    local contents=U.construct("VerticalBox")
    -- A wrapped title and the copy controls can together exceed the entire
    -- card on short windows. Keep all talent controls in one scroll surface.
    local talentScroll,sheetFooter
    local profile=selected and model.monsterCatalog and (selected.portraitKind or selected.team or selected.routePicture
        or (model.buildHeader and model.buildHeader.portraitKind))
    local catalog=ui.goalDeck
    local fixedPortrait=archive or catalog or model.key=="buildSpecies" or model.key=="buildPeak" or model.screen=="locks"
    local showSheet=profile or model.monsterCatalog and (catalog or model.key=="buildSpecies" or model.buildSkills)
    if skillList or model.screen=="builds" or model.screen=="locks" or model.monsterSheet then
        talentScroll=U.construct("ScrollBox")
        ui.detailScroll=talentScroll
        if showSheet then
            -- The handbook stays in reach even on short screens or when
            -- a translated build name / recipe spans several lines.
            sheetFooter=U.construct("VerticalBox")
            right:SetContent(sheetFooter)
            U.fill(attach(sheetFooter,talentScroll,4))
        else right:SetContent(talentScroll) end
        talentScroll:AddChild(contents)
    else right:SetContent(contents) end
    if child then
        ui.skillHit=skillHit
        return require("offspring_card").mount(ui,contents,selected,d,button,change)
    end
    local title=(selected and selected.lockIdentity and selected.displayLabel) or (selected and selected.heading) or model.detailTitle or (selected and selected.label) or tr("详情","Details")
    if emptyPreview then
        for _,a in ipairs(model.facets) do if a.id==ui.state.facet then title=a.label end end
    elseif ui.goalEmpty or ((skillList or fixedPortrait) and not selected) then title=model.title or title end
    local heading=U.construct("HorizontalBox")
    -- The header owns one large portrait slot even for routes which also
    -- include a diagram. A long name must not push down the first task.
    local anchoredTalent=skillList and not model.buildSkills
    local headerHeight=fixedPortrait and 46 or skillList and (compactSkill and 23 or 28)
    attach(contents,headerHeight and U.sized(heading,nil,headerHeight) or heading,compactSkill and 3 or 6)
    local symbol=route and d.glyph("path",18,"gold") or (reserve and d.glyph("lock",17,"gold"))
    if skillList and selected then
        local side=compactSkill and 20 or 26
        symbol=ui.art.glyph(require("offspring_card").iconName(selected.id),side)
            or U.sized(U.construct("Spacer"),side,side)
    end
    if fixedPortrait then
        local badge=model.screen=="completed" and selected and selected.teamStatus or nil
        if not ui.art.icon(heading,selected and selected.portraitKind,42,8,badge) then
            U.vcenter(horizontal(heading,U.sized(d.glyph(model.screen=="locks" and "lock" or "book",21,"hint") or U.construct("Spacer"),42,42),8))
        end
    else
        U.vcenter(horizontal(heading,symbol or U.sized(d.surface("accent",0,0,1),3,16),7))
    end
    local words=U.construct("VerticalBox")
    U.fill(U.vcenter(horizontal(heading,words,3)))
    local name=d.label(title,spacious and 19 or compactSkill and 14 or 17,"title")
    if route or skillList or reserve or catalog then ui.art.strong(name) end
    if reserve and not catalog then attach(words,d.label(model.title,11,"gold").w,3) end
    if (route or model.screen=="wanted") and selected and selected.rank and theme["badge"..selected.rank] then
        local titleLine=U.construct("HorizontalBox")
        attach(words,titleLine)
        local rank=d.surface("badge"..selected.rank,5,1,5)
        rank:SetContent(d.strong(d.label(selected.rank,12,"rank"..selected.rank,true)).w)
        local textSlot=U.vcenter(horizontal(titleLine,catalog and U.sized(fitText(name.w,1),nil,24) or wrap(name),8))
        U.fill(textSlot)
        U.vcenter(horizontal(titleLine,rank,4))
    elseif fixedPortrait or skillList then attach(words,U.sized(fitText(name.w,1),nil,compactSkill and 22 or 24))
    else attach(words,wrap(name)) end
    if selected and selected.lockIdentity then
        attach(words,U.sized(fitText(d.label(selected.lockIdentity,12,"hint").w,1),nil,19))
    elseif selected and selected.estimate and not model.routeEstimate then
        local role=selected.secondaryPending and "warn" or selected.remaining==nil and "hint" or selected.remaining==0 and "ok" or "value"
        local estimate=d.strong(d.label(selected.estimate,model.key=="builds" and 16 or 13,role))
        attach(words,(catalog or archive) and U.sized(fitText(estimate.w,1),nil,19) or wrap(estimate),2)
    elseif catalog then
        local sub=reserve and ("#"..selected.id.."  ·  "..model.title)
            or selected and (selected.brief or selected.familyLabel) or ""
        attach(words,U.sized(fitText(d.label(sub or "",12,"hint").w,1),nil,19),2)
    elseif selected and selected.forecast then
        local numbers=U.construct("HorizontalBox")
        attach(words,numbers,2)
        U.vcenter(horizontal(numbers,d.label(require("build_progress").copy()[3],12,"hint").w,5))
        for _,v in ipairs(selected.forecast) do
            U.fill(horizontal(numbers,U.sized(fitText(d.strong(d.label(v,13,"value",true)).w),nil,21),3))
        end
    end
    if route and ui.goalDeck and ui.width>=980 then
        local legend=U.construct("HorizontalBox")
        routeKey(d,legend,route)
        U.vcenter(horizontal(heading,U.sized(fitText(legend,3),math.floor(ui.detailBase*.36),24)))
    end
    if reserve and not catalog then attach(words,d.label("#"..selected.id,12,"hint").w,3) end
    if skillList and selected and selected.cap then
        local cost=d.surface("badgeX",6,3,5)
        cost:SetContent(d.strong(d.label(selected.cap.." SP",12,"rankX")).w)
        U.vcenter(horizontal(heading,cost))
    end
    if selected and selected.parents and selected.grade then
        if selected.targetName then
            attach(words,wrap(d.label((selected.finalGoal and tr("目标","Goal") or tr("路线材料","Ingredient"))..
                "  ·  "..selected.targetName,12,"ok")))
        elseif selected.newEntry then attach(words,d.label(tr("新图鉴","New entry"),12,"ok").w) end
    end
    if selected and not fixedPortrait and not selected.routePicture then
        ui.art.icon(heading,selected.portraitKind,spacious and 78 or (ui.height<510 and 38 or 56),1)
    end
    attach(contents,U.sized(d.surface("rule",0,0,0),nil,1),compactSkill and 4 or 7)
    if selected and selected.card and model.key~="buildPeak" then
        require("build_card").draw(d,contents,selected.card,true,attach,horizontal,fitText,wrap)
    elseif selected and selected.card and selected.card.warning then
        attach(contents,wrap(d.label(selected.card.warning,12,"warn")),4)
    end
    local scroll=talentScroll or U.construct("ScrollBox")
    ui.detailScroll=scroll
    pf.row(ui,"details",talentScroll)
    if not talentScroll and not archive then U.fill(attach(contents,scroll)) end
    if anchoredTalent and not selected then
        -- Never reuse the previously selected talent when no rows match.
        if model.screen=="quotas" then
            attach(contents,button(ui,tr("调整预留份数","Edit minimum"),function() end,"primary",true,nil,32,"editQuota",
                {after="right",tint="ink",strong=true,size=13}),2)
        end
        attach(contents,button(ui,tr("查看完整技能","View talent details"),function() end,"quiet",true,nil,30,nil,
            {glyph="book",tint="title",size=12,strong=true}),4)
    end
    -- Keep the individual, comparison switcher and lock action anchored.
    -- Only the report scrolls, even when a different team has a longer guide.
    local archiveFooter
    if archive and selected then
        local kind=selected.teamStatus and selected.teamStatus.kind
        local tint=kind=="full" and "ok" or kind=="training" and "warn" or
            (kind=="owned" or model.screen~="completed") and "value" or "text"
        attach(contents,U.sized(fitText(d.strong(d.label(selected.comparison,14,tint)).w,1),nil,23),4)
        if selected.compareChoices then
            local choices=U.construct("HorizontalBox")
            attach(contents,choices,6)
            for i,a in ipairs(selected.compareChoices) do
                U.fill(horizontal(choices,filterButton(ui,a.label,rowAction(ui,a,selected.id),
                    a.active and "selected" or "quiet",a.disabled,28,a.id,12,a.active and "ink" or "title"),
                    i==#selected.compareChoices and 0 or 4))
            end
        end
        archiveFooter=selected.detailActions[1]
    end
    local tools,editTools
    for _,a in ipairs(not archive and selected and selected.detailActions or {}) do
        if model.screen=="locks" and a.id=="unlock" then
            -- Each release affects a whole talent goal. Give vertically
            -- stacked buttons independent D-pad rows, even on a shared parent.
            pf.row(ui,"unlock:"..a.targetId,scroll).owner=selected.id
            attach(contents,button(ui,a.label,rowAction(ui,a,selected.id),"quiet",a.disabled,nil,30,a.id,
                {size=12,strong=true,tint="title"}),5)
            ui.group.buttons[#ui.group.buttons].lockRelease=a
        elseif (a.id=="buildCopy" or a.id=="buildDelete") and ui.width>=920 then
            if not editTools then editTools=U.construct("HorizontalBox"); attach(contents,editTools,4) end
            local remove=a.id=="buildDelete"
            local control=button(ui,a.label,rowAction(ui,a,selected.id),remove and "remove" or "quiet",
                a.disabled,nil,28,a.id,{size=12,strong=true})
            U.fill(horizontal(editTools,control,remove and 0 or 5))
        elseif a.id=="buildTeamFavorite" or a.id=="buildTeamGuide" then
            local star=a.id=="buildTeamFavorite"
            if not tools then tools=U.construct("HorizontalBox"); attach(contents,tools,4) end
            local tone=star and selected.facets.stars and "gold" or "title"
            local control=button(ui,a.label,rowAction(ui,a,selected.id),"quiet",false,nil,28,a.id,
                {glyph=star and "star" or "book",size=11,tint=tone,strong=true})
            local slot=U.fill(horizontal(tools,control,star and 5 or 0))
            pcall(function() slot:SetSize({SizeRule=1,Value=panel.buttonWidth(a.label,68)+20}) end)
        else
            local role=a.id=="buildDelete" and "remove" or a.id=="buildLineage" and "quiet" or "primary"
            attach(contents,button(ui,a.label,rowAction(ui,a,selected.id),role,a.disabled,nil,32,a.id,
                anchoredTalent and {after="right",tint="ink",strong=true,size=13}),2)
        end
    end
    local unlocks
    if skillList and selected then
        local data=model.hintData
        local report=require("talent_report").get(data and data.db,selected.id,selected.label)
        unlocks=report.sections
        local inspect=button(ui,tr("查看完整技能","View talent details"),function() M.openGuide(report) end,
            "quiet",false,nil,30,{skill=selected.id},{glyph="book",tint="title",size=12,strong=true})
        attach(contents,inspect,4)
    end
    if showSheet then
        local copy=require("monster_effects").copy(locale.current())
        pf.row(ui,"details")
        attach(sheetFooter or contents,button(ui,copy.title,function()
            local report=require("monster_profile").report(model,selected,ui.visibleRows)
            if report then M.openGuide(report) end
        end,"primary",not profile,nil,30,"monsterSheet",{glyph="book",tint="ink",size=12,strong=true}))
    end
    local sections=selected and (model.goalSections and model.goalSections(selected) or selected.sections)
    if model.screen=="locks" and not selected then sections=model.sections end
    if selected and model.speciesSections then sections=model.speciesSections(selected) end
    if sections and (model.routeEstimate or (selected and selected.estimate)) then
        -- Retain count-only paragraphs for text reports. The full panel
        -- already displays the same number at the top, before the diagram.
        local visible={}
        for _,section in ipairs(sections) do
            if not section.countSummary then visible[#visible+1]=section end
        end
        sections=visible
    end
    if unlocks and #unlocks>1 then
        local combined={}
        for _,item in ipairs(sections or {}) do combined[#combined+1]=item end
        for _,item in ipairs(unlocks) do combined[#combined+1]=item end
        sections=combined
    end
    -- Before a scan the diagram already shows the direct parents and
    -- inventory counts. Keep the text as a fallback for text-only views.
    if route and ui.goalDeck and sections and #sections==2 and sections[2].previewOnly then
        sections={sections[1]}
    end
    local list=U.construct("VerticalBox")
    if archive then
        U.fill(attach(contents,scroll,5))
        scroll:AddChild(list)
        if archiveFooter then
            local a=archiveFooter
            pf.row(ui,"completionLock")
            local footer=U.construct("HorizontalBox")
            attach(contents,footer,2)
            if selected.member then
                local use={id="openItems",label=require("training_text").words().open}
                U.fill(horizontal(footer,button(ui,use.label,rowAction(ui,use,{uid=selected.id}),
                    "quiet",false,nil,30,use.id,{size=12,strong=true}),5))
            end
            local another=selected.anotherLink
            if another then
                U.fill(horizontal(footer,button(ui,another.label,rowAction(ui,another,selected.id),
                    "quiet",another.disabled,nil,30,another.id,{size=12,strong=true}),5))
            end
            local link=selected.rebuildLink
            if link then
                U.fill(horizontal(footer,button(ui,link.label,rowAction(ui,link,link.slot),
                    "quiet",false,nil,30,link.id,{size=12,strong=true}),5))
            end
            U.fill(horizontal(footer,button(ui,a.label,rowAction(ui,a,selected.id),a.destructive and "remove" or "primary",
                a.disabled,nil,30,a.id,{size=12,strong=true})))
        end
    elseif talentScroll then
        attach(contents,list)
        if skillList and model.description and model.description~="" then
            attach(contents,wrap(d.label(tostringDetail(model.description),12,"hint")),4)
        end
    else scroll:AddChild(list) end
    local firstStep=ui.goalDeck and sections and sections[1] and sections[1].nextStep
    local function routeRules()
        if catalog and model.routeLabel and model.routeCaption then
            attach(list,U.sized(d.surface("rule",0,0,0),nil,1),5)
            attach(list,wrap(d.label(model.routeCaption,12,"hint")),4)
        end
    end
    if selected and selected.routePicture and not firstStep then require("route_picture").mount(ui,list,selected,d) end
    if not sections or #sections==0 then
        if selected and selected.members and #selected.members>0 then
            for _,m in ipairs(selected.members) do
                local line=U.construct("HorizontalBox")
                attach(list,line,7)
                if not ui.art.icon(line,m.portraitKind,32) then horizontal(line,U.sized(U.construct("Spacer"),32,32),7) end
                U.fill(U.vcenter(horizontal(line,wrap(d.label(m.text,14)))))
            end
        else attach(list,wrap(d.label(tostringDetail(text or ""),15))) end
        routeRules()
        return
    end
    for i,item in ipairs(sections) do
        local role=theme[item.role] and item.role or "value"
        local heading=U.construct("HorizontalBox")
        local polished=archive or skillList or reserve or route or ui.goalDeck or model.screen=="builds" or model.screen=="locks" or model.monsterSheet
        local inline=false
        if route and ui.goalDeck and not item.nextStep and not item.talents and not item.portraitKind and ui.width>=980 then
            local body=tostringDetail(item.text)
            local titleWidth=panel.buttonWidth(item.label,0)
            local bodyWidth=panel.buttonWidth(body,0)
            local available=ui.detailBase+math.floor((ui.width-panel.size(ui.state))*.5)-42
            inline=titleWidth<=188 and bodyWidth<=328 and not body:find("\n",1,true)
                and titleWidth+bodyWidth+36<=available
        end
        if polished and (i>1 or (route and not firstStep)) then attach(list,U.sized(d.surface("rule",0,0,0),nil,1),6) end
        attach(list,heading,inline and 6 or 3)
        if item.portraitKind and not ui.art.icon(heading,item.portraitKind,24) then
            U.vcenter(horizontal(heading,U.sized(U.construct("Spacer"),24,24),7))
        end
        if item.unlockSP then detailMetric(heading,d.label(item.unlockSP.." SP",12,"hint"),55) end
        local title=d.label(item.label,polished and 12 or 13,polished and (theme[item.role] and item.role or "gold") or role)
        if polished then
            d.strong(title)
            local mark=item.mark
            if item.nextStep then mark="target"
            elseif item.role=="warn" then mark="warning" end
            local symbol=mark and d.glyph(mark,14,item.role or "gold")
            if symbol then U.vcenter(horizontal(heading,symbol,6)) end
        end
        if inline then
            U.vcenter(horizontal(heading,title.w,14))
            U.fill(U.vcenter(horizontal(heading,wrap(d.label(tostringDetail(item.text),13,"text")))))
        else U.fill(U.vcenter(horizontal(heading,wrap(title),5))) end
        if item.card then
            if item.estimate then attach(list,wrap(d.strong(d.label(item.estimate,13,"value"))),2) end
            attach(list,wrap(d.strong(d.label(item.card.goal,12,"ok"))),4)
            require("build_card").draw(d,list,item.card,false,attach,horizontal,fitText,wrap)
            if item.matchText then attach(list,wrap(d.strong(d.label(item.matchText,12,"value"))),4) end
        end
        if item.growth and item.headers then
            require("build_card").table(d,list,item,attach,horizontal,fitText,wrap,
                math.floor(ui.detailBase+(ui.width-panel.size())*.5)-40)
        elseif item.teamTalents and model.tabs then
            -- One controller row per member when the three names fit.
            -- On narrow cards stack the links in the same order as the text.
            local width=ui.detailBase+math.floor((ui.width-panel.size(ui.state))*.5)-42
            local weights,total={},0
            for j,part in ipairs(item.teamTalents) do
                weights[j]=panel.buttonWidth(part.text,42)
                total=total+weights[j]
            end
            local row,group
            if total<=width*1.3 then
                row=U.construct("HorizontalBox")
                group="teamSkills"..i
                attach(list,row,4)
            end
            for j,part in ipairs(item.teamTalents) do
                local name=d.label(part.text,12,"value",row~=nil)
                local link=skillHit(ui,U.sized(fitText(name.w,row and 2 or 1),nil,24),part,group)
                if row then
                    if j>1 then U.vcenter(horizontal(row,U.sized(d.surface("rule"),1,13),2)) end
                    U.fill(horizontal(row,link,2)):SetSize({SizeRule=1,Value=weights[j]})
                else attach(list,link,2) end
            end
            if item.reason then attach(list,wrap(d.label(item.reason,12,"ok")),8) end
        elseif item.stats then
            -- The length compares this stat with its own species-wide
            -- maximum. Tied species share a rank.
            for j=1,7 do
                local value=item.stats[j] or item.sum
                local role=j==7 and "gold" or "value"
                if j==7 then attach(list,U.sized(d.surface("rule",0,0,0),nil,1),4) end
                local line=U.construct("HorizontalBox")
                attach(list,line,5)
                local statName=fitText(d.label(value.label,12,"text").w,1)
                local labelSlot=U.vcenter(horizontal(line,U.sized(statName,model.monsterSheet and 90 or nil,19),4))
                if not model.monsterSheet then U.fill(labelSlot) end
                local number=d.strong(d.label(tostring(value.value),14,role))
                U.vcenter(horizontal(line,U.sized(fitText(number.w,3),40,20),5))
                local bar=U.construct("HorizontalBox")
                if model.monsterSheet then U.fill(U.vcenter(horizontal(line,bar,6)))
                else attach(list,bar,5) end
                local function segment(length,tint)
                    if length<=0 then return end
                    local slot=U.fill(horizontal(bar,U.sized(d.surface(tint,0,0,2),nil,7)))
                    slot:SetSize({SizeRule=1,Value=length/value.peak})
                end
                segment(value.value,j==7 and "gold" or "accent")
                segment(value.peak-value.value,"rule")
                local rank=d.label(("#%d / %d"):format(value.rank,value.total),11,value.rank<=10 and "ok" or "hint")
                U.vcenter(horizontal(line,U.sized(fitText(rank.w,3),74,18)))
            end
            attach(list,wrap(d.label(item.caption,11,"hint")),7)
        elseif item.traits then
            for _,trait in ipairs(item.traits) do
                local line=U.construct("HorizontalBox")
                attach(list,line,1)
                detailMetric(line,d.label("Lv."..trait.level,12,"hint"),41)
                U.fill(U.vcenter(horizontal(line,wrap(d.strong(d.label(trait.name,13,"value"))))))
                attach(list,wrap(d.label(trait.effect,12,"text")),7)
            end
        elseif item.talents and #item.talents>0 then
            for j,part in ipairs(item.talents) do
                local line
                if part.name and part.points~=nil and not part.evolved then
                    line=U.construct("HorizontalBox")
                    U.fill(U.vcenter(horizontal(line,wrap(d.label(part.name,14)),4)))
                    if part.graduate then horizontal(line,d.label(tr("毕业","Endgame"),12,"ok").w,6) end
                    U.vcenter(horizontal(line,d.label(tostring(part.points).." SP",14,"value").w))
                else line=wrap(d.label(part.text,14)) end
                line:SetVisibility(U.VISIBLE)
                attach(list,skillHit(ui,line,part),j==#item.talents and 6 or 1)
                hints.bind(ui,line,{skill=part.skill})
            end
        else
            if not inline then
                local paragraph=d.label(tostringDetail(item.text),item.nextStep and 14 or (polished and 13 or 14))
                attach(list,wrap(paragraph),(item.reason or item.guideUrl) and 3 or (polished and 9 or 6))
                if item.reason then attach(list,wrap(d.label(item.reason,12,"ok")),8) end
            end
        end
        local gear=item.accessory
        if gear then
            attach(list,wrap(d.label(gear.title.."  ·  "..gear.bonus,12,"value")),2)
            attach(list,wrap(d.label(gear.traits,12,"text")),gear.note and 2 or 7)
            if gear.note then attach(list,wrap(d.label(gear.note,11,"hint")),7) end
        end
        if item.guideUrl and selected and selected.team and require("team_guide").valid(item.guideUrl) then
            -- The caption can shrink. The full row remains a single click target.
            -- Dispatch the team ID so the handler looks up its own trusted URL.
            pf.row(ui,"teamGuideUrl",scroll)
            local action={id="buildTeamGuide"}
            local link=button(ui,item.guideUrl,rowAction(ui,action,selected.id),"quiet",false,nil,28,action.id)
            local entry=ui.group.buttons[#ui.group.buttons]
            local line=U.construct("HorizontalBox")
            local slot=entry.w:SetContent(line)
            pcall(function() slot:SetHorizontalAlignment(0) end)
            styleText(entry.label.w,11)
            entry.captionTint="sky"
            textColor(entry.label,theme.sky)
            pcall(function() entry.label.w:SetJustification(0) end)
            U.fill(U.vcenter(horizontal(line,fitText(entry.label.w,1))))
            local arrow=ui.art.glyph("right",13,"sky")
            if arrow then U.vcenter(horizontal(line,arrow,3)) end
            attach(list,link,6)
        end
        if item.estimate and not item.card and item.estimate~=selected.estimate then
            local estimate=d.label(item.estimate,13,"value")
            d.strong(estimate)
            attach(list,wrap(estimate),4)
        end
        if item.estimateNote then attach(list,wrap(d.label(item.estimateNote,11,"hint")),2) end
        for _,source in ipairs(not item.card and item.buildSources or {}) do
            local title=d.label(source.label,12,"gold")
            d.strong(title)
            attach(list,wrap(title),5)
            attach(list,wrap(d.label(source.text,13,"text")),2)
        end
        if firstStep and i==1 and route then require("route_picture").mount(ui,list,selected,d) end
    end
    routeRules()
end

-- Reserve each icon's footprint before native textures become available.
local function reviewPortrait(ui,line,kind,size,gap)
    if not ui.art.icon(line,kind,size,gap) then
        local icon=ui.art.glyph("paw",size,"hint") or U.construct("Spacer")
        U.vcenter(horizontal(line,U.sized(icon,size,size),gap or 7))
    end
end

local function reviewWidths(room,left,right)
    local scale=math.min(1,math.max(1,room)/(left+right))
    return math.floor(left*scale),math.floor(right*scale)
end

local function skillChangeColumn(ui,columns,items,key,title,role,changes)
    local s,review=ui.state,ui.state.confirm
    local d=ui.art.details(not glass.dark)
    local compact=ui.height<530
    local shown={}
    for _,item in ipairs(items) do
        if panel.meetsSkillCost(item.cap,s.reviewMinCost) then shown[#shown+1]=item end
    end
    local content=U.construct("VerticalBox")
    U.fill(horizontal(columns,content))
    local heading=U.construct("HorizontalBox")
    attach(content,heading,compact and 2 or 5)
    local sign=key=="decreases" and "−" or "+"
    U.vcenter(horizontal(heading,d.strong(d.label(sign,15,role)).w,6))
    U.vcenter(horizontal(heading,d.strong(d.label(title,15,role)).w,8))
    U.fill(U.vcenter(horizontal(heading,U.sized(d.surface("rule",0,0),nil,1),8)))
    local count=s.reviewMinCost>0 and (#shown.." / "..#items..tr(" 种"," talents")) or (#items..tr(" 种"," talents"))
    U.vcenter(horizontal(heading,d.label(count,12,"hint").w))
    local scroll=U.construct("ScrollBox")
    U.fill(attach(content,scroll))
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    ui.reviewScrolls[key]=scroll
    local icons=require("offspring_card")
    local columnWidth=(ui.width-90)*.5
    for i,item in ipairs(shown) do
        if i>1 then attach(list,U.sized(d.surface("rule",0,0),nil,1)) end
        pf.row(ui,"net:"..i,scroll)
        local active=review.lastSkill==item
        local paint=d.light and (active and "dayselected" or "ledger")
            or (active and "rowSelected" or "pairRow")
        local box=button(ui,item.name,function() change(ui,function()
            if review.offsets then review.offsets.detail=nil end
            review.skill,review.lastSkill=item,item
        end) end,paint,false,nil,compact and 27 or 32,{skill=item.id,row=item,action="skillDetail"})
        local entry=ui.group.buttons[#ui.group.buttons]
        local line=U.construct("HorizontalBox")
        local slot=entry.w:SetContent(line)
        pcall(function() slot:SetHorizontalAlignment(0) end)
        local size=compact and 18 or 21
        local glyph=ui.art.glyph(icons.iconName(item.id),size)
        U.vcenter(horizontal(line,glyph or U.sized(U.construct("Spacer"),size,size),7))
        if item.xReserveLoss or item.buildReserveLoss then
            local lock=d.glyph("lock",13,"warn")
            if lock then U.vcenter(horizontal(line,lock,5)) end
        end
        -- Keep a single native click target. Only its label can shrink.
        entry.captionTint=d.light and "daytitle" or "title"
        textColor(entry.label,theme[entry.captionTint])
        styleText(entry.label.w,13)
        pcall(function() entry.label.w:SetJustification(0); entry.label.w:SetTextOverflowPolicy(1) end)
        U.fill(U.vcenter(horizontal(line,entry.label.w,5)))
        local upgrade=changes and changes[item.id]
        local stock=locale.reviewStock(item.stockAfter,key=="decreases")
        local stockWidth=stock and panel.buttonWidth(stock,0) or 0
        if upgrade and panel.buttonWidth(item.name,0)+panel.buttonWidth(upgrade,0)+154+stockWidth<columnWidth then
            local badge=d.surface("groupSafe",6,1,4)
            badge:SetContent(d.label(upgrade,11,"ok").w)
            U.vcenter(horizontal(line,badge,8))
        end
        U.vcenter(horizontal(line,d.strong(d.label(sign,14,role)).w,1))
        U.vcenter(horizontal(line,d.strong(d.label(item.count..tr(" 份",""),14,role)).w,7))
        if stock then
            U.vcenter(horizontal(line,U.sized(d.surface("rule",0,0),1,13),7))
            local total=d.label(stock,12,item.stockAfter==0 and "warn" or "hint")
            if item.stockAfter==0 then d.strong(total) end
            U.vcenter(horizontal(line,total.w,7))
        end
        local arrow=d.glyph("right",12,"hint")
        if arrow then U.vcenter(horizontal(line,arrow,3)) end
        attach(list,box)
    end
    if #shown==0 then
        local empty=#items>0 and tr("此档位没有变化的技能。","No changes at this SP threshold.")
            or key=="decreases" and tr("本批没有净减少的技能。","No net talent losses in this batch.")
            or tr("本批没有净新增的技能。","No net talent gains in this batch.")
        U.pad(attach(list,wrap(d.label(empty,13,"hint"))),4,5,4,0)
    end
    if review.offsets and review.offsets[key] then
        pcall(function() scroll:SetScrollOffset(review.offsets[key]) end)
    end
end

-- Light rows use Slate's native brushes, keeping a light background and
-- readable text on hover even when the optional artwork is unavailable.
theme.ledger=srgb(245,226,186,.025)
local function reviewTab(ui,d,row,title,current,fn,hint,width)
    if current then fn=function() end end
    local role=current and "green" or (d.light and "ledger" or "ghost")
    local tint=current and "title" or (d.light and "dayhint" or "sky")
    U.vcenter(horizontal(row,button(ui,title,fn,role,false,width or panel.buttonWidth(title,48),27,hint,
        {size=12,strong=true,tint=tint}),3))
end

local function reviewSpecies(ui,body,d,offspring)
    local heading=U.construct("HorizontalBox")
    attach(body,heading,5)
    U.fill(horizontal(heading,d.strong(d.label(tr("预计子代种族","Offspring species"),15,"title")).w,6))
    horizontal(heading,d.label(tr("数量","Count"),13,"hint").w,8)
    attach(body,U.sized(d.surface("rule",0,0),nil,1),2)
    local scroll=U.construct("ScrollBox")
    U.fill(attach(body,scroll))
    ui.reviewScrolls={offspring=scroll}
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    local function entry(name,count,new,kind)
        local line=U.construct("HorizontalBox")
        U.pad(attach(list,line),0,3,6,3)
        reviewPortrait(ui,line,kind,ui.height<530 and 24 or 30,9)
        U.fill(U.vcenter(horizontal(line,wrap(d.label(name,14,"title")),7)))
        if new then
            local badge=d.surface("groupSafe",7,2,5)
            badge:SetContent(d.strong(d.label(tr("新图鉴","New entry"),12,"ok")).w)
            U.vcenter(horizontal(line,badge,12))
        end
        U.vcenter(horizontal(line,d.strong(d.label(tr("%d 只","%d"):format(count),15,"value")).w))
        attach(list,U.sized(d.surface("rule",0,0),nil,1))
    end
    for _,kind in ipairs(offspring.kinds) do
        local title=kind.name
        if kind.builds then title=title.."\n"..table.concat(kind.builds,"\n") end
        entry(title,kind.count,kind.new,kind.portraitKind)
    end
    if offspring.unidentified>0 then entry(tr("种族未知","Unknown species"),offspring.unidentified) end
    local offsets=ui.state.confirm.offsets
    if offsets and offsets.offspring then pcall(function() scroll:SetScrollOffset(offsets.offspring) end) end
end

local function batchReview(ui,box,a)
    local s,d=ui.state,ui.art.details(not glass.dark)
    local compact=ui.height<530
    local summary=U.construct("ScrollBox")
    ui.summaryScroll=summary
    local summaryBox=U.construct("SizeBox")
    local info=a.reviewSummary
    local offspring=a.offspring
    local pinned=info and info.reserveTitle
    summaryBox:SetHeightOverride(math.min(78,ui.height*(compact and .12 or .14))-(pinned and 21 or 0))
    summaryBox:SetContent(summary)
    if info then
        local counts={
            {label=tr("已选配对","Selected pairs"),value=#a.reviewRows},
            {label=tr("消耗亲本","Parents consumed"),value=2*#a.reviewRows},
            {label=tr("新图鉴","New entry"),value=offspring.newKinds},
            {label=tr("计划投入","Planned SP"),value=info.points..tr(" 点","")}}
        -- The forecast below also carries the complete offspring count.
        if ui.width>=900 then table.insert(counts,3,{label=tr("子代","Offspring"),value=offspring.total}) end
        metrics(ui,box,counts)
        local forecast=tr("预计子代 %d 只，共 %d 种","Expected offspring: %d across %d species"):format(offspring.total,#offspring.kinds)
        if offspring.unidentified>0 then
            forecast=forecast..tr("，另有 %d 只种族未知"," (%d with unknown species)"):format(offspring.unidentified)
        end
        local highlights=info.highlights~="" and "   ·   "..info.highlights or ""
        -- Both tabs share this capped, scrollable summary. Put online
        -- losses first, even when long build names push the forecast down.
        if info.onlineWarning then summary:AddChild(wrap(d.strong(d.label(info.onlineWarning,13,"warn")))) end
        if info.bridgeWarning then summary:AddChild(wrap(d.label(info.bridgeWarning,13,"text"))) end
        if info.favoriteWarning then summary:AddChild(wrap(d.strong(d.label(info.favoriteWarning,13,"warn")))) end
        for _,line in ipairs(info.reserveDetails or {}) do summary:AddChild(wrap(d.label(line,12,"warn"))) end
        summary:AddChild(wrap(d.strong(d.label(forecast..highlights,13,"title"))))
        if info.training~="" then summary:AddChild(wrap(d.label(info.training,12,"warn"))) end
    else
        -- Older confirmations may contain only a localized prose summary.
        summary:AddChild(wrap(label(a.confirmText,15)))
        attach(box,summaryBox,8)
    end
    local gap=compact and 4 or 8
    local card=ui.art.card(d.light and "cream" or "night",ui.width<880 and 12 or 18,compact and 7 or 12,12)
    U.fill(attach(box,card,gap))
    local body=U.construct("VerticalBox")
    card:SetContent(body)
    if offspring then
        local tabs=pf.row(ui,"reviewTabs")
        local nav=U.construct("HorizontalBox")
        attach(body,nav,gap)
        if info then
            local overview=U.construct("VerticalBox")
            U.fill(U.vcenter(horizontal(nav,overview,10)))
            if pinned then attach(overview,U.sized(fitText(d.strong(d.label(pinned,13,"warn")).w,1),nil,21)) end
            attach(overview,summaryBox)
        end
        -- Keep at least half of the row for the shared scrollable warnings.
        local labels={{id="talents",label=tr("技能变化","Talent changes")},{id="offspring",label=tr("子代种族明细","Offspring by species")}}
        labels[1].width,labels[2].width=reviewWidths((ui.width-90)*(info and .5 or 1),
            panel.buttonWidth(labels[1].label,48),panel.buttonWidth(labels[2].label,48))
        for _,tab in ipairs(labels) do
            local selected=(s.confirm.section or "talents")==tab.id
            if selected then tabs.active=#tabs+1 end
            reviewTab(ui,d,nav,tab.label,selected,function() change(ui,function()
                s.confirm.section=tab.id
            end) end,tab.id,tab.width)
        end
        attach(body,U.sized(d.surface("rule",0,0),nil,1),gap)
    end
    local ledger=U.construct("VerticalBox")
    U.fill(attach(body,ledger))
    if info then
        -- The warning must stay visible on both tabs, outside every scroll region.
        U.pad(attach(body,U.sized(d.surface("rule",0,0),nil,1)),0,gap,0,gap)
        local footer=U.construct("HorizontalBox")
        attach(body,footer)
        local mark=d.glyph(info.autoBackup and "save" or "warning",15,info.autoBackup and "ok" or "warn")
        if mark then U.vcenter(horizontal(footer,mark,7)) end
        U.fill(U.vcenter(horizontal(footer,wrap(d.label(info.warning,12,info.autoBackup and "hint" or "warn")))))
    end
    if offspring and s.confirm.section=="offspring" then return reviewSpecies(ui,ledger,d,offspring) end
    local changes=a.skillChanges
    local filters=U.construct("HorizontalBox")
    local cost=tr("满树所需 SP","SP to master")
    local help=tr("点击技能查看配对","Select a talent to see its pairs")
    local options=panel.costFilters()
    local reserved=panel.buttonWidth(cost,0)
    local buttons=0
    for _,option in ipairs(options) do buttons=buttons+panel.buttonWidth(option.label,48) end
    local gaps=3*#options
    local scale=math.min(1,(ui.width-84-gaps)/buttons)
    -- French, Italian and Spanish filters can consume a whole narrow row.
    -- Never leave the help line a single character wide above the ledger.
    local captions=filters
    if reserved+buttons+gaps+math.min(panel.buttonWidth(help,0),240)>ui.width-84 then
        captions=U.construct("HorizontalBox")
        attach(ledger,captions,3)
    end
    attach(ledger,filters,gap)
    U.vcenter(horizontal(captions,d.label(cost,12,"hint").w,9))
    local group=pf.row(ui,"reviewCost")
    for i,option in ipairs(options) do
        local selected=s.reviewMinCost==option.min
        if selected then group.active=i end
        reviewTab(ui,d,filters,option.label,selected,function() change(ui,function()
            s.reviewMinCost=option.min
            local offsets=s.confirm.offsets
            if offsets then offsets.decreases,offsets.increases,offsets.detail=nil,nil,nil end
        end) end,"costFilter",math.floor(panel.buttonWidth(option.label,48)*scale))
    end
    U.fill(U.vcenter(horizontal(captions,wrap(d.label(help,12,"hint",true)),4)))
    local columns=U.construct("HorizontalBox")
    U.fill(attach(ledger,columns))
    ui.reviewScrolls={}
    local upgraded={}
    for _,pair in ipairs(a.reviewRows or {}) do
        for _,id in ipairs(pair.upgrades or {}) do upgraded[id]=tr("进化","Evolution") end
        for _,id in ipairs(pair.combinations or {}) do upgraded[id]=tr("双材料","Fusion") end
    end
    skillChangeColumn(ui,columns,changes.decreases,"decreases",tr("减少","Losses"),"warn")
    U.pad(horizontal(columns,U.sized(d.surface("rule",0,0),1,nil)),14,0,14,0)
    skillChangeColumn(ui,columns,changes.increases,"increases",tr("新增","Gains"),"ok",upgraded)
end

local function reviewSkill(ui,box,item)
    header(ui,box,item.name..tr(" · 配对明细"," · Pairs"))
    local net=item.added-item.removed
    local d=ui.art.details(not glass.dark)
    local compact=ui.height<530
    local bar=ui.art.card("metrics",12,compact and 4 or 7,9)
    attach(box,bar,compact and 5 or 9)
    local totals=U.construct("VerticalBox")
    bar:SetContent(totals)
    -- Keep quantities from changing the row breaks or pushing the first
    -- Exclude action under a stationary pointer when switching talents.
    local stats,index=nil,0
    local function stat(text,size,role)
        index=index+1
        if index==1 or (index==4 and ui.width<960) then
            stats=U.construct("HorizontalBox")
            attach(totals,stats)
        else
            U.vcenter(horizontal(stats,U.sized(surface("rule"),1,14),5))
        end
        U.fill(U.vcenter(horizontal(stats,U.sized(fitText(d.strong(label(text,size-1,role,true)).w),nil,20),5)))
    end
    stat(tr("增加 ","Gained ")..item.added..tr(" 份",""),15,"ok")
    stat(tr("减少 ","Lost ")..item.removed..tr(" 份",""),15,"warn")
    stat((net>0 and tr("净增 ","Net gain ") or tr("净减 ","Net loss "))..math.abs(net)..tr(" 份",""),15,"value")
    if item.stockBefore and item.stockAfter then
        stat((tr("持有 %d → %d 份","Owned: %d → %d")):format(item.stockBefore,item.stockAfter),14,"hint")
    end
    if item.cap then stat(tr("满树 ","Mastery: ")..item.cap.." SP",14,"hint") end
    local sheet=ui.art.card(d.light and "cream" or "night",compact and 10 or 16,compact and 6 or 12,12)
    U.fill(attach(box,sheet,compact and 5 or 9))
    local scroll=U.construct("ScrollBox")
    sheet:SetContent(scroll)
    ui.reviewScrolls={detail=scroll}
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    -- Surface the direction which was clicked first, but keep both signs in the ledger.
    local first=net<0 and -1 or 1
    for _,sign in ipairs({first,-first}) do
        local hasHeading=false
        for _,pair in ipairs(item.contributions) do
            if pair.delta*sign>0 then
                local role=sign>0 and "ok" or "warn"
                if not hasHeading then
                    local section=U.construct("HorizontalBox")
                    attach(list,section,compact and 3 or 7)
                    local icon=ui.art.glyph(require("offspring_card").iconName(item.id),20)
                    if icon then U.vcenter(horizontal(section,icon,7)) end
                    local title=sign>0 and tr("增加的配对","Pairs adding copies") or tr("减少的配对","Pairs losing copies")
                    U.vcenter(horizontal(section,d.strong(d.label(title,14,role)).w,9))
                    U.fill(U.vcenter(horizontal(section,U.sized(d.surface("rule",0,0),nil,1))))
                    hasHeading=true
                end
                local card=d.surface("even",12,compact and 6 or 10,8)
                attach(list,card,compact and 4 or 8)
                local body=U.construct("VerticalBox")
                card:SetContent(body)
                local top=U.construct("HorizontalBox")
                attach(body,top,compact and 3 or 6)
                reviewPortrait(ui,top,pair.portraitKind,compact and 29 or 34,9)
                local title=(tr("第 %d 对　%s","Pair %d   %s")):format(pair.pairIndex,pair.child)
                U.fill(U.vcenter(horizontal(top,wrap(d.strong(d.label(title,15,"title"))),8)))
                U.vcenter(horizontal(top,d.strong(d.label((tr("%+d 份","%+d")):format(pair.delta),14,role)).w,14))
                local exclude=tr("排除此对","Exclude pair")
                pf.row(ui,"exclude:"..pair.pairIndex,scroll)
                U.vcenter(horizontal(top,button(ui,exclude,function() change(ui,function()
                    panel.excludeReviewPair(ui.state,pair.pairId)
                end) end,d.light and "parchment" or "quiet",false,panel.buttonWidth(exclude,90)+15,28,"excludePair",
                    {glyph="minus",tint=d.light and "ink" or "title",size=12,strong=true})))
                attach(body,wrap(d.label(tr("亲本　","Parents: ")..pair.parents,13)),3)
                if pair.reserveUse then attach(body,wrap(d.strong(d.label(pair.reserveUse,13,"warn"))),3) end
                attach(body,wrap(d.label(pair.reason,13,role)),3)
                attach(body,wrap(d.label(tr("子代继承　","Inherited: ")..pair.inherited,13,"hint")))
            end
        end
    end
    -- Keep the reference in this ledger. Opening a separate guide would
    -- replace the batch review and its pending selection.
    local preview=tr("技能预览","Talent preview")
    local data=ui.state.model.hintData
    local report=require("talent_report").get(data and data.db,item.id,item.name)
    local heading=U.construct("HorizontalBox")
    attach(list,heading,compact and 3 or 6)
    local book=d.glyph("book",18,"gold")
    if book then U.vcenter(horizontal(heading,book,7)) end
    U.vcenter(horizontal(heading,d.strong(d.label(preview,14,"gold")).w,9))
    U.fill(U.vcenter(horizontal(heading,U.sized(d.surface("rule",0,0),nil,1))))
    local width=math.min(330,math.floor((ui.width-90)*.36))
    for i,node in ipairs(report.sections) do
        local row=d.surface(i%2==1 and "even" or "odd",12,compact and 4 or 6,5)
        attach(list,row,2)
        local line=U.construct("HorizontalBox")
        row:SetContent(line)
        local title=d.strong(d.label(node.label,13,"title"))
        if node.unlockSP then detailMetric(line,d.label(node.unlockSP.." SP",12,"hint"),55) end
        U.vcenter(horizontal(line,U.sized(wrap(title),width-(node.unlockSP and 63 or 0),nil),12))
        U.fill(U.vcenter(horizontal(line,wrap(d.label(node.text,13,node.role or "hint")))))
    end
    local offsets=ui.state.confirm.offsets
    if offsets and offsets.detail then pcall(function() scroll:SetScrollOffset(offsets.detail) end) end
    local controls=U.construct("HorizontalBox")
    attach(box,controls)
    U.spacer(controls)
    local back=tr("返回变化汇总","Back to totals")
    local previewW,backW=reviewWidths(ui.width-40,panel.buttonWidth(preview,96)+24,panel.buttonWidth(back,128)+24)
    pf.row(ui,"totals")
    horizontal(controls,button(ui,preview,function()
        scroll:ScrollWidgetIntoView(heading,false,1,0)
    end,"quiet",false,previewW,nil,{skill=item.id},
        {glyph="book",iconTint="gold",tint="title",size=13,strong=true}),8)
    horizontal(controls,button(ui,back,function() change(ui,function()
        ui.state.confirm.skill=nil
    end) end,"primary",false,backW,nil,"backToTotals",
        {glyph="back",tint="ink",size=13,strong=true}))
end

-- Long reports are readable at full width. A report line is never a selectable
-- monster or a command, and does not need a second, duplicate details pane.
local function reportBody(ui,box,sections)
    local scroll=U.construct("ScrollBox")
    ui.reportScroll=scroll
    U.fill(attach(box,scroll,8))
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    for _,section in ipairs(sections) do
        local card=roundedPanel("surface",13,9,6)
        attach(list,card,6)
        local stack=U.construct("VerticalBox")
        card:SetContent(stack)
        if section.label and section.label~="" then
            local role=theme[section.role] and section.role or "value"
            if section.portraitKind or section.unlockSP then
                local heading=U.construct("HorizontalBox")
                attach(stack,heading,4)
                if section.portraitKind then reviewPortrait(ui,heading,section.portraitKind,26,8) end
                if section.unlockSP then detailMetric(heading,label(section.unlockSP.." SP",12,"hint"),55) end
                U.fill(U.vcenter(horizontal(heading,wrap(label(section.label,14,role)))))
            else attach(stack,wrap(label(section.label,14,role)),4) end
        end
        if section.members and #section.members>0 and (section.scouting or #section.members<=24) then
            if section.reason then attach(stack,wrap(label(tostringDetail(section.reason),14,"warn")),6) end
            for _,member in ipairs(section.members) do
                local line=U.construct("HorizontalBox")
                attach(stack,line,5)
                reviewPortrait(ui,line,member.portraitKind,28)
                U.fill(U.vcenter(horizontal(line,wrap(label(tostringDetail(member.text),14)))))
            end
        elseif section.text and section.text~="" then
            attach(stack,wrap(label(tostringDetail(section.text),ui.state.model.emptyReport and 13 or 15)))
        end
    end
end

-- UE can report unconstrained desired widths before the first layout pass.
-- Bound the actual string as well as clipping, even for old cached models.
local function goalNote(row,width)
    local summary=row.sections and row.sections[1]
    if not summary then return end
    local full=tostringDetail(summary.text)
    local note=row.brief or full:match("^[^\n]+")
    if not note or note=="" then return end
    local sep=note:find(" · ",1,true)
    if sep then note=note:sub(1,sep-1) end
    local budget=math.max(174,math.min(350,180+(width-975)*.5))
    if panel.buttonWidth(note,0)>budget then
        local endAt=1
        for i in utf8.codes(note) do
            if panel.buttonWidth(note:sub(1,i-1),0)+15>budget then break end
            endAt=i
        end
        note=note:sub(1,endAt-1).."…"
    end
    return note,full
end

-- One layout for every facet, including an empty list and a filtered list.
-- Switching tabs changes only the cards, the current action and its details.
local function goalDeck(ui,box)
    local s=ui.state
    local m=s.model
    local pitch=panel.goalPitch(m,ui.height)
    if not pitch then return false end
    local rows,total,count,counts=panel.page(s,s.selected,m.screen=="wanted")
    ui.goalDeck=true
    ui.visibleRows={}
    buildSearch(ui,box,counts)
    local middle=U.construct("HorizontalBox")
    U.fill(attach(box,middle,7))
    local card=ui.art.card("night",7,8,12)
    pcall(function() card:SetClipping(1) end)
    U.fill(horizontal(middle,card,14))
    local left=U.construct("VerticalBox")
    card:SetContent(left)
    local bar=U.construct("HorizontalBox")
    attach(left,bar,6)
    local group
    if m.reserveCards and not m.facets then
        local title=tr("怪物","Monster").."  ·  "..tr("目标","Target")
        local count=m.title.."  "..#(m.rows or {})
        U.fill(U.vcenter(horizontal(bar,U.sized(fitText(label(title,12,"sky").w,1),nil,26),4)))
        U.fill(U.vcenter(horizontal(bar,U.sized(fitText(label(count,12,"accent").w,3),nil,26))))
    else group=pf.row(ui,"facets") end
    for i,a in ipairs(m.facets or {}) do
        local on=a.id==s.facet
        if on then group.active=i end
        local slot=horizontal(bar,filterButton(ui,a.label,function()
            if not on then change(ui,function()
                panel.facet(s,a.id)
                ui.queryText=s.query
            end) end
        end,on and "facetActive" or "facet",false,26,"facet_"..a.id,11,on and "accent" or "sky"),
            i==#m.facets and 0 or 2)
        slot:SetSize({SizeRule=1,Value=panel.buttonWidth(a.label,0)})
    end
    divider(left,2)
    if count==0 then
        ui.goalEmpty=not m.reserveCards and s.facet=="selected" and s.query=="" and s.rank=="all" and
            tr("还没有目标，去「未选取」中添加。","No goals yet. Add one from Unselected.")
            or (not m.rows and m.description) or (s.query~="" and tr("没有匹配项","No matches")) or m.emptyText or m.reserveHint
        attach(left,wrap(label(ui.goalEmpty or "",12,"hint")),4)
    end
    -- A 34-unit pitch leaves just 30 units inside the row. UTextBlock's
    -- actual font line (including CJK fallback) can exceed its point size.
    -- Fit the entire glyph run before the row clip, including descenders.
    local function compactText(text) return fitText(text,1) end
    local countWidth
    if s.facet=="selected" then
        local sample=require("synthesis_count").short({remaining=99})
        countWidth=math.min(84,math.ceil(panel.buttonWidth(sample,0)*.74))
    end
    for _,r in ipairs(rows) do
        local chosen=s.selected==r.id
        pf.row(ui,"row:"..tostring(r.id))
        local summary=r.sections and r.sections[1]
        local note,full
        if s.facet=="selected" then note,full=goalNote(r,ui.width)
        elseif not r.reserveTarget then note=r.familyLabel end
        local count=s.facet=="selected" and r.estimate and require("synthesis_count").short(r)
        if count then full=r.estimate..(full and ("\n"..full) or "") end
        local badge=(r.advisory or s.facet=="collected") and r.brief
        if badge then full=note and (note.." · "..badge) or badge end
        if r.reserveTarget then
            note=(r.reserveOrigin and r.reserveOrigin.."  ·  " or "")..r.reserveTarget.."  ·  Lv. "..r.level.."  ·  #"..r.id
            full=note
        end
        local ctl=button(ui,r.label,function() selectRow(ui,r) end,
            "even",r.disabled,nil,pitch-2,full and {title=r.label,text=full} or nil)
        local b=ui.group.buttons[#ui.group.buttons]
        ui.visibleRows[r.id]=b
        b.listItem,b.inactiveRole=true,"pairRow"
        bindListRow(b,chosen)
        if chosen then ui.focusRow=b.w end
        local line=U.construct("HorizontalBox")
        local slot=b.w:SetContent(line)
        -- SetContent creates a fresh ButtonSlot with default padding.
        U.pad(slot,0,0,0,0)
        pcall(function() slot:SetHorizontalAlignment(0) end)
        horizontal(line,U.sized(U.construct("Spacer"),9,nil))
        -- Keep the text column aligned even while a portrait is unavailable.
        if not ui.art.icon(line,r.portraitKind,26,8) then
            local icon=ui.art.glyph("paw",16,"hint") or U.construct("Spacer")
            U.vcenter(horizontal(line,U.sized(icon,26,26),8))
        end
        local words=U.construct("VerticalBox")
        pcall(function() line:SetClipping(1) end)
        pcall(function() words:SetClipping(1) end)
        U.fill(U.vcenter(horizontal(line,words,5)))
        local head=U.construct("HorizontalBox")
        attach(words,U.sized(head,nil,16),pitch>=38 and 2 or 0)
        styleText(b.label.w,12)
        ui.art.strong(b.label)
        pcall(function() b.label.w:SetClipping(1) end)
        pcall(function() b.label.w:SetTextOverflowPolicy(1) end)
        pcall(function() b.label.w:SetJustification(0) end)
        U.fill(horizontal(head,compactText(b.label.w),4))
        if r.treeLocked then
            local lock=ui.art.glyph("lock",13,"gold")
            if lock then U.vcenter(horizontal(head,lock,4)) end
        end
        if count or note or badge then
            local subline=U.construct("HorizontalBox")
            attach(words,U.sized(subline,nil,14))
            if count and count~=note then
                local counter=label(count,10,r.remaining==nil and "hint" or "gold")
                ui.art.strong(counter)
                U.vcenter(horizontal(subline,U.sized(fitText(counter.w,1),countWidth,14),4))
            end
            if note then
                local text=label(note,10,summary and summary.role=="warn" and "rankX" or "hint")
                pcall(function() text.w:SetClipping(1) end)
                pcall(function() text.w:SetTextOverflowPolicy(1) end)
                U.fill(horizontal(subline,compactText(text.w),4))
            end
            if badge then
                local width=math.min(ui.width>=920 and 100 or 78,panel.buttonWidth(badge,0))
                local text=label(badge,10,r.advisory and "rankX" or "accent",true)
                U.vcenter(horizontal(subline,U.sized(fitText(text.w),width,14)))
            end
        end
        if r.rank and theme["badge"..r.rank] then ui.art.tag(line,r.rank,"rank"..r.rank,"badge"..r.rank) end
        if r.reserveGrade then ui.art.tag(line,r.reserveGrade,"title","badge"..r.reserveGrade) end
        if r.plus then U.vcenter(horizontal(line,label("+"..r.plus,11,"hint").w)) end
        local arrow=ui.art.glyph("right",14,"hint")
        if arrow then U.vcenter(horizontal(line,arrow,5)) end
        attach(left,ctl)
        divider(left,1)
    end
    U.fill(attach(left,U.construct("Spacer")))
    -- Keep the pager in place on one-page lists too. A removal can shrink
    -- the page count without moving the filters or the add/remove button.
    pf.row(ui,"pager")
    local pager=U.construct("HorizontalBox")
    attach(left,pager,4)
    local previous,nextPage=tr("上一页","Previous"),tr("下一页","Next")
    local pageWidth=math.min(98,math.floor(math.max(panel.buttonWidth(previous),panel.buttonWidth(nextPage))*.75)+14)
    horizontal(pager,button(ui,previous,function() change(ui,function() panel.turnPage(s,-1) end) end,"quiet",
        s.page<=1,pageWidth,25,nil,{glyph="left",size=11,tint="sky"}))
    U.fill(U.vcenter(horizontal(pager,label(s.page.." / "..total,12,"hint",true).w)))
    horizontal(pager,button(ui,nextPage,function() change(ui,function() panel.turnPage(s,1) end) end,"quiet",
        s.page>=total,pageWidth,25,nil,{after="right",size=11,tint="sky"}))
    if panel.goalHint(m,ui.height) then
        local hint=U.construct("HorizontalBox")
        attach(left,hint,1)
        local flag=ui.art.glyph("flag",15,"gold")
        if flag then U.vcenter(horizontal(hint,flag,7)) end
        local hintText=m.reserveCards and tr("图鉴或毕业制作预留的个体不参加普通配对。","Monsters reserved for entries or builds skip ordinary pairs.") or m.description
        U.fill(U.vcenter(horizontal(hint,U.sized(wrap(label(hintText,11,"sky")),nil,ui.height<510 and 30 or 34))))
    end
    -- Selection changes the route and its commands together. Reuse the left
    -- list, search edit, controller focus rows and fixed caption while swapping.
    if s.error then attach(box,wrap(label(s.error,15,"warn")),4) end
    divider(box,6)
    local foot=U.construct("HorizontalBox")
    attach(box,foot)
    local caption=m.routeCaption
    if caption then
        -- Keep controller prompts in the title bar like every other page.
        -- The footer always describes the route rules, even on a pad.
        local status=label(m.routeLabel or caption,11,"hint")
        local field=U.sized(wrap(status),nil,34)
        pcall(function() field:SetClipping(1) end)
        hints.bind(ui,field,{text=caption})
        U.fill(U.vcenter(horizontal(foot,field,12)))
    else U.spacer(foot) end
    local actions=U.construct("SizeBox")
    horizontal(foot,actions)
    -- Geometry belongs to the screen, not the current row. Leave room for
    -- the keyboard/controller hint even at minimum width in long locales.
    local add,remove,full=tr("加入目标","Add goal"),tr("移除目标","Remove goal"),tr("目标已满","Goal limit reached")
    local collected,inspect=tr("已获得","Collected"),tr("查看目标","View goal")
    local pairTitle,treeTitle=tr("单对预览","Preview pair"),tr("方案树","Plan tree")
    local commands=m.actions or {}
    if (m.key=="wanted-complete" or m.reserveCards) and #commands==0 then
        commands={{id="search",label=tr("扫描牧场","Scan paddock"),disabled=true}}
    end
    local pairWidth=m.planTree and panel.buttonWidth(pairTitle)+12 or 0
    local treeWidth=m.planTree and panel.buttonWidth(treeTitle)+24 or 0
    local actionWidth=math.max(panel.buttonWidth(add),panel.buttonWidth(remove),panel.buttonWidth(full),panel.buttonWidth(collected),panel.buttonWidth(inspect))+14
    local total=pairWidth+treeWidth+actionWidth
    for _,a in ipairs(commands) do total=total+panel.buttonWidth(a.label)+60 end
    local scale=math.min(1,(ui.width-246)/total)
    local function renderGoal(ui,middle,goal)
        details(ui,middle,goal)
        pf.row(ui,"footer")
        ui.goalAction,ui.goalActionLabel=nil,nil
        local foot=U.construct("HorizontalBox")
        local a=goal and not goal.advisory and goal.actions and goal.actions[1]
        local adding=s.facet=="unselected"
        local actionLabel=adding and (a and a.disabled and full or add) or (s.facet=="collected" and collected or remove)
        if m.reserveCards then
            local build=s.facet=="builds" and goal and goal.reserveBuildSlot
            a={id=build and "viewReserveBuild" or goal and goal.reserveAction or "viewReserveGoal",discardEdits=true,
                disabled=not (goal and (goal.reserveGoalId or goal.reserveBuildSlot))}
            actionLabel=inspect
        end
        if m.planTree then
            local pair=s.facet=="selected" and goal and goal.lineagePreview
            horizontal(foot,button(ui,pairTitle,pair and rowAction(ui,pair,goal.id) or function() end,
                "quiet",not pair,math.floor(pairWidth*scale),34,"lineagePreview",{tint="title",size=12,strong=true}),8)
            horizontal(foot,button(ui,treeTitle,function()
                local report=m.planTree(goal)
                if report then M.openGuide(report) end
            end,"quiet",not goal or goal.advisory or s.facet=="collected",math.floor(treeWidth*scale),34,"planTree",
                {glyph="book",tint="title",size=12,strong=true}),8)
        end
        local build=a and a.id=="viewReserveBuild"
        local focus=goal and (build and goal.reserveBuildSlot or goal.reserveGoalId or goal.id)
        horizontal(foot,button(ui,actionLabel,a and rowAction(ui,a,focus) or function() end,"quiet",not a or a.disabled,math.floor(actionWidth*scale),
            34,build and "builds" or (m.reserveCards and "wanted" or (a and a.id)),{glyph=build and "target" or m.reserveCards and "book" or (adding and "plus" or (s.facet=="collected" and "tick" or "minus")),tint="title",size=12,strong=true}),8)
        if a and not a.disabled then
            ui.goalAction,ui.goalActionLabel=ui.group.buttons[#ui.group.buttons],actionLabel
        end
        for _,a in ipairs(commands) do
            horizontal(foot,button(ui,a.label,rowAction(ui,a,s.selected),"primary",a.disabled,math.floor((panel.buttonWidth(a.label)+60)*scale),
                34,a.id,{key=locale.keys("F6"),after="refresh",tint="ink",size=13,strong=true}),0)
        end
        actions:SetContent(foot)
    end
    local region=require("detail_region")
    ui.cardStart=region.mark(ui)
    renderGoal(ui,middle,panel.selected(s))
    if ui.detailBox and not s.error then
        ui.cardStop=region.mark(ui)
        ui.replaceCard=function(row) region.swap(U,ui,row,renderGoal) end
    end
    return true
end

-- Keep all three selections reachable even while a filter hides their rows.
local function buildChoices(ui,parent,header)
    local line=U.construct("HorizontalBox")
    attach(parent,line,6)
    pf.row(ui,"buildChoices")
    if not ui.art.icon(line,header.portraitKind,30) then horizontal(line,U.sized(U.construct("Spacer"),30,30),7) end
    local title=label(header.slot.."  ·  "..header.name,13,"gold")
    pcall(function() title.w:SetTextOverflowPolicy(1) end)
    U.fill(U.vcenter(horizontal(line,U.sized(fitText(title.w,1),nil,26),5)))
    if header.lineage then
        local open=filterButton(ui,header.lineage,rowAction(ui,{id="buildPeak"}),"facetActive",false,30,"buildPeak",12)
        local slot=U.fill(horizontal(line,open,6))
        slot:SetSize({SizeRule=1,Value=1.3})
    end
    if header.secondary then
        local open=filterButton(ui,header.secondary,rowAction(ui,{id="buildSecondary"}),"facetActive",false,30,
            {title=header.secondary,text=require("build_secondary").words()[3]},12)
        U.fill(horizontal(line,open,6)):SetSize({SizeRule=1,Value=1.15})
    end
    U.vcenter(horizontal(line,label(#header.choices.." / 3",12,"sky").w,8))
    for i=1,3 do
        local choice=header.choices[i]
        local hit=choice and rowAction(ui,{id="buildRemove"},choice.id) or function() end
        local hint=choice and {skill=choice.id,action="buildRemove"} or nil
        local text=choice and ("−  "..choice.label) or "—"
        U.fill(horizontal(line,button(ui,text,hit,choice and "facetActive" or "tab",not choice,nil,30,hint,{size=13}),4))
        local entry=ui.group.buttons[#ui.group.buttons]
        pcall(function() entry.label.w:SetTextOverflowPolicy(1) end)
    end
end

local function buildContents(ui,box)
    local s,model=ui.state,ui.state.model
    ui.splitRules=model.screen=="settings" and model.rulePages
        and ui.width>=920 and ui.height>=535 and model.fields and #model.fields==6
        and model.fields[6].sectionRole=="green" and model.fields[2].checkboxAtMax~=nil
    ui.ruleColumnWeight=1.51
    if s.confirm then
        local a=s.confirm.action
        if s.confirm.skill then return reviewSkill(ui,box,s.confirm.skill) end
        header(ui,box,a.confirmTitle or tr("确认消耗亲本","Confirm synthesis"))
        if a.skillChanges then
            batchReview(ui,box,a)
            ui.reviewScrolls=ui.reviewScrolls or {}
            ui.reviewScrolls.summary=ui.summaryScroll
            local offsets=s.confirm.offsets
            if offsets and offsets.summary then pcall(function() ui.summaryScroll:SetScrollOffset(offsets.summary) end) end
        else
            if a.label and a.label~="" then attach(box,wrap(label(a.label,17,"value")),8) end
            local scroll=U.construct("ScrollBox")
            ui.detailScroll=scroll
            U.fill(attach(box,scroll,12))
            scroll:AddChild(wrap(label(tostringDetail(a.confirmText or tr("确认后将实际消耗所选亲本。","Starting synthesis will consume the selected parents.")),16)))
        end
        local controls=U.construct("HorizontalBox")
        attach(box,controls)
        local accept=a.confirmLabel or tr("确认并开始合成","Start synthesis")
        U.spacer(controls)
        local back=a.cancelLabel or tr("返回检查","Back to preview")
        pf.row(ui,"confirm")
        local review=a.reviewSummary and ui.width>=920 and ui.height>=550
        local extra=review and 30 or 0
        local acceptWidth=panel.buttonWidth(accept)
        if a.reviewSummary then
            acceptWidth=math.max(acceptWidth,panel.buttonWidth(tr("动用预留并合成","Use reserves and start synthesis")),
                panel.buttonWidth(tr("确认并开始合成","Confirm and start synthesis")))
        end
        local backW,acceptW=reviewWidths(ui.width-42,panel.buttonWidth(back,105)+extra,acceptWidth+extra)
        horizontal(controls,button(ui,back,function() change(ui,function() panel.confirm(s,false) end) end,
            "button",false,backW,review and 36 or 32,nil,
            {glyph=review and "back" or nil,strong=true,size=13,tint="sky"}),10)
        horizontal(controls,button(ui,accept,function()
            change(ui,function() panel.confirm(s,true) end)
        end,a.confirmRole or "danger",false,acceptW,review and 36 or 32,a.skillChanges and "confirmBatch" or a.id,
            {glyph=review and "pair" or nil,strong=true,size=13,tint=a.confirmRole=="primary" and "ink" or "title"}))
        return
    end
    -- Measure the actual translated control stack above and below the
    -- drop area. A captured Slate checkbox can hide hover from every slot.
    local teamFrame
    if model.teamBrowser then
        teamFrame=box
        box=U.construct("VerticalBox")
        ui.memberTop=box
        attach(teamFrame,box)
    end
    header(ui,box,model.tabs and tr("合成助手","Synthesis Assist") or (model.title or tr("合成助手","Synthesis Assist")))
    if model.tabs and #model.tabs>0 then segments(ui,box,model.tabs,"tabs") end
    if model.subtabs then segments(ui,box,model.subtabs,"subtabs") end
    if model.tabs and model.screen and model.screen:match("^quota%-") then
        attach(box,U.sized(fitText(label(model.title,15,"gold").w,1),nil,24),4)
    end
    if goalDeck(ui,box) then return end
    if model.buildHeader then buildChoices(ui,box,model.buildHeader) end
    if model.rulePages then segments(ui,box,model.rulePages,"rules") end
    local talentPage=model.screen=="goals" or model.screen=="quotas"
    if not talentPage and model.metrics and #model.metrics>0 then
        local items=model.metrics
        if model.roomyPairs and model.newCount and ui.width>=970 and #items==4 then
            items={items[1],items[2],{label=tr("新图鉴","New entry"),value=model.newCount},items[4],items[3]}
        end
        metrics(ui,box,items)
    end
    if model.routeNotice then
        -- Keep acquisition and rule warnings separate. Both reports return
        -- to the same selection, including an empty display filter.
        local notice=model.routeNotice
        local line=U.construct("HorizontalBox")
        attach(box,line,7)
        pf.row(ui,"routeNotice")
        horizontal(line,button(ui,notice.title,function() M.openGuide(notice) end,"facetActive",
            false,panel.buttonWidth(notice.title)+35,28,{title=notice.title,text=notice.brief},
            {glyph=notice.scouting and "paw" or "path",after="right",size=12,strong=true,tint="accent"}),9)
        local details=notice.details
        if details then
            horizontal(line,button(ui,details.title,function() M.openGuide(details) end,"quiet",
                false,panel.buttonWidth(details.title)+23,28,{title=details.title,text=details.brief},
                {glyph="path",size=12,strong=true,tint="sky"}),9)
        end
        local summary=label(notice.brief:gsub("[\r\n]+"," "),12,"sky")
        pcall(function() summary.w:SetClipping(1) end)
        pcall(function() summary.w:SetTextOverflowPolicy(1) end)
        U.fill(U.vcenter(horizontal(line,summary.w)))
        hints.bind(ui,summary.w,{title=notice.title,text=notice.brief})
    end
    if model.emptyReport and #model.rows==0 then
        reportBody(ui,box,model.emptyReport)
        if s.error then attach(box,wrap(label(s.error,15,"warn")),4) end
        buildActions(ui,box)
        return
    end
    if (model.sections and model.screen~="locks") or model.screen=="recovery" then
        local sections={}
        if model.description and model.description~="" then
            sections[1]={label=model.title,text=model.description,role="value"}
        end
        for _,item in ipairs(model.sections or {}) do sections[#sections+1]=item end
        reportBody(ui,box,sections)
        buildActions(ui,box)
        return
    end
    ui.pairToolbar=panel.pairToolbar(model,ui.width,ui.height)
    -- The compact toolbar owns its summary and any targeted search notices.
    local compactSummary=talentPage or model.routeNotice or ui.pairToolbar
    if not talentPage and (model.queryable or model.teamBrowser) and model.description and model.description~="" then
        -- Keep a page usable at the smallest size. The spoiler warning on
        -- the disabled page and the enable confirmation are never collapsed.
        if model.buildSkills and ui.height>=510 then
            -- Keep search and paging still as the lineage or language changes.
            -- The full paragraph is also in the scrollable talent details.
            local hint=U.sized(fitText(label(tostringDetail(model.description):match("[^\r\n]+"),13,"hint").w,1),nil,22)
            attach(box,hint,5)
            hints.bind(ui,hint,{text=model.description})
        elseif ui.height>=510 and not model.teamBrowser then attach(box,wrap(label(tostringDetail(model.description),13,"hint")),5) end
    elseif model.routeEstimate then
        local strip=U.construct("HorizontalBox")
        attach(box,strip,5)
        local estimate=label(model.routeEstimate,13,"gold")
        ui.art.strong(estimate)
        U.vcenter(horizontal(strip,estimate.w,12))
        if model.description and model.description~=model.routeEstimate then
            U.fill(U.vcenter(horizontal(strip,wrap(label(tostringDetail(model.description),12,"hint")))))
        end
    elseif not compactSummary and model.description and model.description~="" then
        local scroll=U.construct("ScrollBox")
        scroll:AddChild(wrap(label(tostringDetail(model.description),14,"hint")))
        local limit=U.sized(scroll,nil,model.roomyPairs and (ui.height>=600 and 58 or 42) or nil)
        if model.roomyPairs then ui.summaryScroll=scroll
        else limit:SetMaxDesiredHeight(96) end
        attach(box,limit,7)
    end
    if model.queryable or model.teamBrowser then buildSearch(ui,box) end
    if (model.skillCostFilter or model.teamBrowser) and model.facets then segments(ui,box,model.facets,"facets") end
    if model.fitPairs and model.filters and not ui.pairToolbar then segments(ui,box,model.filters,"filters") end
    if teamFrame then box=teamFrame end
    local middle=U.construct("HorizontalBox")
    ui.listMiddle=middle
    U.fill(attach(box,middle,8))
    local left=U.construct("VerticalBox")
    if model.treeGoal or model.monsterSheet or model.fitPairs or model.screen=="routeReserves" or model.screen=="completed" or model.screen=="goals" or model.screen=="quotas" or model.screen=="locks" or model.screen=="builds" then
        local card=ui.art.card("night",6,6,12)
        card:SetContent(left)
        ui.listPadding=12
        U.fill(horizontal(middle,card,ui.pairToolbar and 14 or 10))
    else U.fill(horizontal(middle,left,8)) end
    buildRows(ui,left)
    -- Lists share one frame. Switching rows only replaces the right pane,
    -- including its buttons, edit fields and controller focus targets.
    local region=model.rows and ui.nav and not s.error and require("detail_region")
    if region then ui.cardStart=region.mark(ui) end
    details(ui,middle,panel.selected(s))
    if region and ui.detailBox then
        ui.cardStop=region.mark(ui)
        ui.replaceCard=function(row) region.swap(U,ui,row,details) end
    end
    if teamFrame then
        box=U.construct("VerticalBox")
        ui.memberBottom=box
        attach(teamFrame,box)
    end
    if s.error then attach(box,wrap(label(s.error,15,"warn")),4) end
    buildActions(ui,box)
end

local function windowLayout(ui)
    local lib=U.obj("/Script/UMG.Default__WidgetLayoutLibrary")
    local gotSize,size=pcall(function() return lib:GetViewportSize(ui.pc) end)
    if gotSize and size and tonumber(size.X) and tonumber(size.Y) and size.X>100 and size.Y>100 then
        viewport.width,viewport.height=size.X,size.Y
        local gotDpi,value=pcall(function() return lib:GetViewportScale(ui.pc) end)
        if gotDpi and type(value)=="number" and value>0.1 and value<10 then viewport.dpi=value end
    end
    return panel.window(ui.state,geometry.rect,viewport.width,viewport.height,viewport.dpi)
end

local function placeWindow(ui,r)
    local width,height=r.width*r.unit,r.height*r.unit
    local x,y=r.x*r.unit,r.y*r.unit
    if ui.slotWidth~=width or ui.slotHeight~=height then
        local size={X=width,Y=height}
        ui.slot:SetSize(size)
        ui.handleSlot:SetSize(size)
        ui.slotWidth,ui.slotHeight=width,height
    end
    if ui.slotX~=x or ui.slotY~=y then
        local position={X=x,Y=y}
        ui.slot:SetPosition(position)
        ui.handleSlot:SetPosition(position)
        ui.slotX,ui.slotY=x,y
    end
    if not ui.layout or ui.layout.width~=r.width then ui.content:SetWidthOverride(r.width) end
    if not ui.layout or ui.layout.height~=r.height then ui.content:SetHeightOverride(r.height) end
    if ui.detailBox and (not ui.layout or ui.layout.width~=r.width or ui.sizedDetail~=ui.detailBox) then
        local base=panel.size(ui.state)
        local screen=ui.state.model.screen
        local ratio=screen=="guide" and 1 or .5
        local width=math.floor(ui.detailBase+(r.width-base)*ratio)
        if ui.state.model.treeGoal then width=math.min(r.width-288,math.floor(578+(r.width-base)*.65))
        elseif ui.goalDeck or screen=="wanted" then width=math.min(width,r.width-(ui.goalDeck and 368 or 426)) end
        ui.detailBox:SetWidthOverride(width)
        ui.sizedDetail=ui.detailBox
    end
    ui.layout,ui.width,ui.height=r,r.width,r.height
    if ui.memberHeading then
        ui.memberViewport={width=viewport.width,height=viewport.height,dpi=viewport.dpi}
    end
end

local function addHandles(canvas,ui)
    local frame=U.construct("CanvasPanel")
    frame:SetVisibility(4) -- the empty frame passes hits to the window beneath it
    ui.handleSlot=canvas:AddChildToCanvas(frame)
    ui.handleSlot:SetAnchors({Minimum={X=.5,Y=.5},Maximum={X=.5,Y=.5}})
    ui.handleSlot:SetAlignment({X=.5,Y=.5})
    ui.handleSlot:SetAutoSize(false)
    ui.handles={}
    local function edge(x,y)
        local corner=x~=0 and y~=0
        local thickness=corner and 16 or 7
        local function axis(side)
            if side==0 then return 0,1,thickness,thickness end
            local anchor=side>0 and 1 or 0
            return anchor,anchor,side>0 and -thickness or 0,thickness
        end
        local l,r,offsetX,sizeX=axis(x)
        local t,b,offsetY,sizeY=axis(y)
        local w=U.construct("Button")
        U.noFocus(w)
        pcall(function() w.IsFocusable=false end)
        w:SetBackgroundColor(rgba(0,0,0,0))
        local cursor=x==0 and 4 or y==0 and 3 or (x==y and 5 or 6)
        pcall(function() w:SetCursor(cursor) end)
        local slot=frame:AddChildToCanvas(w)
        slot:SetAnchors({Minimum={X=l,Y=t},Maximum={X=r,Y=b}})
        slot:SetOffsets({Left=offsetX,Top=offsetY,Right=sizeX,Bottom=sizeY})
        ui.handles[#ui.handles+1]={w=w,x=x,y=y}
    end
    edge(-1,0);edge(1,0);edge(0,-1);edge(0,1)
    edge(-1,-1);edge(1,-1);edge(-1,1);edge(1,1)
    local corner={Minimum={X=1,Y=1},Maximum={X=1,Y=1}}
    for row=0,2 do for col=0,2-row do
        local mark=roundedPanel("accent",0,0,1)
        mark:SetVisibility(U.HIT_TEST_INVISIBLE)
        local slot=frame:AddChildToCanvas(mark)
        slot:SetAnchors(corner)
        slot:SetOffsets({Left=-6-col*4,Top=-6-row*4,Right=2,Bottom=2})
    end end
end

local function pointer(ui)
    local ok,p=pcall(function()
        return U.obj("/Script/UMG.Default__WidgetLayoutLibrary"):GetMousePositionOnViewport(ui.pc)
    end)
    if ok and p then return p.X,p.Y end
end

-- The card is a sibling of the scaled window, never a child of a scroll
-- list. Its background alone is translucent, and no descendant takes input.
local function hideHint(ui)
    if not ui then return end
    ui.hintState=nil
    if ui.card and ui.card.visible then
        ui.card.root:SetVisibility(U.COLLAPSED)
        ui.card.visible=false
    end
end

function M.setHints(enabled)
    hintsEnabled=enabled~=false
    if not hintsEnabled then pcall(hideHint,active) end
end

local function newCard(ui)
    local background=roundedPanel("hintCard",13,10,8)
    local line=U.construct("HorizontalBox")
    local portrait=U.construct("SizeBox")
    portrait:SetVisibility(U.COLLAPSED)
    U.vcenter(horizontal(line,portrait))
    local lines=U.construct("VerticalBox")
    local title,body=label("",14,"value"),label("",13,"text")
    U.fill(U.vcenter(horizontal(line,wrap(title))))
    attach(lines,line,3)
    attach(lines,wrap(body))
    background:SetContent(lines)
    local root=U.sized(background,320,nil)
    root:SetVisibility(U.COLLAPSED)
    local slot=ui.widget.WidgetTree.RootWidget:AddChildToCanvas(root)
    slot:SetAutoSize(true)
    slot:SetAnchors({Minimum={X=0,Y=0},Maximum={X=0,Y=0}})
    slot:SetAlignment({X=0,Y=0})
    return {root=root,slot=slot,title=title,body=body,portrait=portrait}
end

local function showHint(ui,card,x,y)
    if not ui.card then
        local tree=U.tree
        U.tree=ui.widget.WidgetTree
        local ok,built=pcall(newCard,ui)
        U.tree=tree
        if not ok then error(built) end
        ui.card=built
    end
    local c=ui.card
    local vw,vh=viewport.width/viewport.dpi,viewport.height/viewport.dpi
    local unit=ui.layout.unit
    if not pcall(function()
        c.root:SetRenderTransformPivot({X=0,Y=0})
        c.root:SetRenderScale({X=unit,Y=unit})
    end) then unit=1 end
    local width=math.min(332,math.floor(vw/unit*.43))
    c.root:SetWidthOverride(width)
    local icon
    if card.portrait and (card.member or card.from) then
        local tree=U.tree
        U.tree=ui.widget.WidgetTree
        local ok,image=pcall(ui.art.medallion,card.portrait,36)
        U.tree=tree
        if ok and image then c.portrait:SetContent(image); icon=true end
    end
    c.portrait:SetVisibility(icon and U.HIT_TEST_INVISIBLE or U.COLLAPSED)
    U.setText(c.title,card.title or "")
    c.title.w:SetVisibility(card.title and U.HIT_TEST_INVISIBLE or U.COLLAPSED)
    U.setText(c.body,card.text)
    pcall(function() c.title.w:SetWrapTextAt(width-(icon and 62 or 26)) end)
    pcall(function() c.body.w:SetWrapTextAt(width-26) end)
    c.visible=true
    c.root:SetVisibility(U.HIT_TEST_INVISIBLE)
    local height=185
    pcall(function()
        c.root:ForceLayoutPrepass()
        local size=c.root:GetDesiredSize()
        if size.Y>20 then height=size.Y end
    end)
    local px,py=hints.place(x,y,vw,vh,width*unit,height*unit,unit)
    c.slot:SetPosition({X=px,Y=py})
end

local function isHovered(w) return w:IsHovered() end
local function tickHint(ui,now)
    if not hintsEnabled or ui.hintFailed or not ui.hintTargets then return end
    local x,y=pointer(ui)
    if not x or not y or x<0 or y<0 or x>viewport.width/viewport.dpi or y>viewport.height/viewport.dpi or
        ui.group.waitForRelease or ui.drag or mouseDown(ui.pc) or M.typing() then
        hideHint(ui)
        return
    end
    local action,card=hints.tick(ui,now,x,y,false,isHovered)
    if action=="show" then showHint(ui,card,x,y)
    elseif action=="hide" and ui.card then
        ui.card.root:SetVisibility(U.COLLAPSED)
        ui.card.visible=false
    end
end

local function render(ui,previous)
    local reuse=previous and sameController(previous.pc,ui.pc) and U.valid(previous.widget)
        and U.valid(previous.scale) and U.valid(previous.slot)
        and U.valid(previous.listOuter) and U.valid(previous.content)
    local w
    if reuse then w=previous.widget
    else
        local wbl=U.obj("/Script/UMG.Default__WidgetBlueprintLibrary")
        w=wbl:Create(ui.pc,U.obj("/Script/UMG.UserWidget"),ui.pc)
        assert(U.valid(w),tr("无法创建合成助手窗口","Could not open Synthesis Assist."))
    end
    local tree=w.WidgetTree
    if not U.valid(tree) then
        tree=StaticConstructObject(U.obj("/Script/UMG.WidgetTree"),w)
        w.WidgetTree=tree
    end
    local oldTree=U.tree
    U.tree=tree
    local ok,err=pcall(function()
        if not reuse or previous.textureLayer then
            ui.textureLayer=skin.beginWindow(U,reuse and previous.textureLayer)
        end
        local body=reuse and previous.listOuter or roundedPanel("panel",16,12,19)
        ui.listOuter=body
        ui.art=glass.new(ui,label,roundedPanel,theme)
        if not reuse then skin.frame(ui.pc,body) end
        local box=U.construct("VerticalBox")
        local rect=windowLayout(ui)
        ui.width,ui.height=rect.width,rect.height
        panel.fitRows(ui.state,ui.height,ui.width)
        buildContents(ui,box)
        pf.bind(ui,previous)
        local content=reuse and previous.content or U.sized(glass.glass(body),ui.width,ui.height)
        ui.content=content
        if reuse then
            ui.scale,ui.slot,ui.shield=previous.scale,previous.slot,previous.shield
            ui.layout=previous.layout
            ui.slotWidth,ui.slotHeight=previous.slotWidth,previous.slotHeight
            ui.slotX,ui.slotY=previous.slotX,previous.slotY
            ui.handleSlot,ui.handles=previous.handleSlot,previous.handles
            if ui.state==previous.state then ui.drag=previous.drag end
        else
            local canvas=U.construct("CanvasPanel")
            tree.RootWidget=canvas
            ui.shield=addShield(canvas,theme.shade)
            ui.scale=U.construct("ScaleBox")
            ui.scale:SetStretch(2)
            ui.slot=canvas:AddChildToCanvas(ui.scale)
            ui.slot:SetAnchors({Minimum={X=.5,Y=.5},Maximum={X=.5,Y=.5}})
            ui.slot:SetAlignment({X=.5,Y=.5})
            ui.slot:SetAutoSize(false)
            addHandles(canvas,ui)
            if ui.textureLayer and not pcall(function() assert(U.valid(canvas:AddChildToCanvas(ui.textureLayer))) end) then
                skin.reset(ui.textureLayer)
                ui.textureLayer=nil
            end
        end
        if ui.state.model.screen~="guide" then
            for _,handle in ipairs(ui.handles) do
                hints.bind(ui,handle.w,{text=tr("拖动边框调整大小","Drag a border or corner to resize")})
            end
        end
        if reuse then
            pcall(hideHint,previous)
            previewDrag.hide(previous)
            ui.dragPreview=previous.dragPreview
            ui.card=previous.card
        end
        -- Commit only after the replacement page is complete. Keep ScaleBox,
        -- blur, frame and shield attached with stable dimensions between inputs.
        placeWindow(ui,rect)
        body:SetContent(box)
        pcall(function() content:ForceLayoutPrepass() end)
        if not reuse then
            ui.scale:SetContent(content)
            w:AddToViewport(5200)
            w:SetVisibility(U.VISIBLE)
        end
    end)
    U.tree=oldTree
    if not ok then
        if reuse and previous.slotWidth and previous.slotHeight then
            pcall(function()
                for _,slot in ipairs({previous.slot,previous.handleSlot}) do
                    slot:SetSize({X=previous.slotWidth,Y=previous.slotHeight})
                    slot:SetPosition({X=previous.slotX,Y=previous.slotY})
                end
            end)
        elseif not reuse then
            if ui.textureLayer then skin.reset(ui.textureLayer) end
            remove(w)
        end
        error(err)
    end
    ui.widget=w
end

local function measureList(ui)
    local ok,cached=pcall(function()
        local slate=U.obj("/Script/UMG.Default__SlateBlueprintLibrary")
        return slate:GetLocalSize(ui.listViewport:GetCachedGeometry()).Y
    end)
    local sized,outer,middle,left,list=pcall(function()
        return ui.listOuter:GetDesiredSize().Y,ui.listMiddle:GetDesiredSize().Y,
            ui.listColumn:GetDesiredSize().Y,ui.listViewport:GetDesiredSize().Y
    end)
    if type(outer)=="number" then outer=outer+(ui.listPadding or 0) end
    local available=panel.listSpace(ui.height,ok and cached,sized and outer,middle,left,list)
    return available and panel.measurePairs(ui.state,ui.height,ui.width,available,ui.hasPager)
end

local function present(pc,state,queryText)
    local previous=active
    local restoring=state.returnFocus~=nil
    local ui={pc=pc,state=state,queryText=queryText,group=U.newGroup(),edits={}}
    ui.keyLabels=locale.keys("F5/F6")
    -- Hub remaps can also happen while this page is behind the guide.
    -- Rebind from the original instruction, never from task or roster text.
    if state.model.descriptionForKeys then
        state.model.description=state.model.descriptionForKeys()
    end
    if state.model.lastBatch and state.model.lastBatch.id=="recovery" then
        state.model.lastBatch.label=locale.lastBatchLabel()
    end
    local outgoing=previous or progress
    inheritPress(outgoing,ui)
    render(ui,previous)
    -- Finish pagination before exposing any page to input. ForceLayoutPrepass
    -- supplies desired sizes on the first paint. If a widget has no usable
    -- geometry keep the conservative fit until its next explicit layout.
    if ui.listViewport and panel.adaptive(state.model) and not state.confirm
        and not state.measuredList and measureList(ui) then
        local sized={pc=pc,state=state,queryText=queryText,group=U.newGroup(),edits={},keyLabels=ui.keyLabels}
        sized.group.waitForRelease=ui.group.waitForRelease
        ui.padActive=previous and previous.padActive
        render(sized,ui)
        ui=sized
    end
    local pos=state.detailPosition
    local scroll=ui.reportScroll or ui.detailScroll
    if not state.confirm and scroll and pos and pos.id==state.selected then
        pcall(function() scroll:SetScrollOffset(pos.offset) end)
    end
    M.dismissProgress()
    local interactive=state.model.screen~="status"
    local ok,err=pcall(takeInput,pc,ui.widget,ui.shield,interactive and requestedParentRoot or nil)
    if not ok then
        if not previous or previous.widget~=ui.widget then
            if ui.textureLayer then skin.reset(ui.textureLayer) end
            remove(ui.widget)
        end
        error(err)
    end
    if previous and not sameController(previous.pc,pc) then closePanel()
    elseif previous and previous.widget~=ui.widget then remove(previous.widget) end
    remove(widget)
    widget,text,pages,page,textShield=nil,nil,nil,nil,nil
    active=ui
    if not ui.group.waitForRelease and padDevice.pointer and padDevice.pointer()==0 then
        ui.group.pointerLast=0
    end
    if padRequested or (previous and previous.padActive) then
        padRequested=false
        pcall(paintPad,ui,true,restoring)
    end
    closedWhilePressed=false
    return ui
end

draw=function(ui) return present(ui.pc,ui.state,ui.queryText) end

local function reflow(ui,rect,dragging)
    local resized=rect.width~=ui.width or rect.height~=ui.height
    placeWindow(ui,rect)
    -- A DPI/position change only moves the existing slots. Re-fitting a
    -- goal deck as a plain list used to replace the whole
    -- widget tree at every idle viewport poll, even at a constant size.
    if not resized then return end
    if dragging then
        -- The drop redraws once. Only paged lists need live row changes.
        if ui.goalDeck then return end
        local state=ui.state
        local capacity=state.pageCapacity or state.model.pageSize or 8
        panel.fitRows(state,rect.height,rect.width)
        if capacity==(state.pageCapacity or state.model.pageSize or 8) then return end
    end
    capture(ui)
    draw(ui)
end

local function handleDrag(ui)
    local drag=ui.drag
    if not drag then
        for _,handle in ipairs(ui.handles) do
            if handle.w:IsPressed() then
                local x,y=pointer(ui)
                if x and y then ui.drag={handle=handle,start=ui.layout,x=x,y=y} end
                return true
            end
        end
        return false
    end
    local held=drag.handle.w:IsPressed()
    if not held then ui.drag=nil end
    local x,y=pointer(ui)
    if x and y and (drag.lastX~=x or drag.lastY~=y) then
        drag.lastX,drag.lastY=x,y
        if x~=drag.x or y~=drag.y or drag.moved then
            drag.moved=true
            local start=drag.start
            geometry.rect=panel.dragWindow(start,(x-drag.x)/start.unit,(y-drag.y)/start.unit,
                drag.handle.x,drag.handle.y)
            geometryChanged=true
            reflow(ui,windowLayout(ui),true)
        end
    end
    -- Re-wrap width-dependent action rows once after the user drops the edge.
    if not held and drag.moved then
        saveWindow()
        if active==ui then
            capture(ui)
            draw(ui)
        end
    end
    return true
end

function M.panel(pc,model,dispatch)
    local ok,err=pcall(function()
        if active then capture(active) end
        local old=active and sameController(active.pc,pc) and active or nil
        local state=panel.bind(old and old.state,model,dispatch)
        -- Replacing a comparison refreshes both portraits. Stay on the
        -- same arrow for repeated pad presses, including later list pages.
        if model.screen=="completed" and old and old.state.model.screen=="completed"
            and old.padActive and model.selectedId and model.selectedId==old.state.selected then
            local focus=old.nav and old.nav.focus
            if focus and focus.padRow.key=="details" then
                state.returnFocus={row="details",col=focus.padCol,selected=model.selectedId}
            end
        end
        -- A fresh copy stays on the selected goal. Return pad focus
        -- to the section tabs so a repeated Accept cannot start it twice.
        local slot=state.selected
        if old and model.key=="builds" and old.state.model.key=="builds"
            and type(slot)=="number" and old.state.selected==slot and old.state.freshSlot==slot then
            local before,after=old.state.model.rows[slot],model.rows[slot]
            if before and after and before.portraitKind==after.portraitKind and
                before.canStartFresh and after.canStartFresh then
                state.buildSection=old.state.buildSection
                state.listPosition=old.state.listPosition
                if old.padActive then
                    state.returnFocus={row="buildSections",col=state.buildSection or 1,selected=slot}
                end
            end
        end
        local keepQuery=old and old.state.key==state.key and
            (old.state.dropping or not (model.teamBrowser and type(model.selectedId)=="number"))
        present(pc,state,keepQuery and old.queryText or nil)
    end)
    return ok,err
end

-- A completed field scan may arrive during a click, editor or guide. Defer
-- until the original browser is idle. Do not bind a new page: that resets
-- filters, the selected portrait, the detail tab and both scroll offsets.
do
local function idlePage(pc)
    local ui=active
    if not ui or not modal or not modal.plan or modal.hubCovered or not M.canConfirm(pc)
        or ui.state.confirm or ui.padEdit or ui.padKeyboard
        or ui.drag or ui.memberDrag or ui.memberDown==1 or ui.memberDrop or M.modalLostFocus()
        or M.typing() then return false end
    local physical=padDevice.pointer and padDevice.pointer()
    if (physical~=nil and physical~=0 and not (physical==-1 and ui.padActive))
        or (physical==nil and mouseDown(pc)) or panel.hasPress(ui.group,U.isTrue) then return false end
    return ui
end

function M.refreshPlanTasks(pc,task)
    local ui=idlePage(pc)
    if not ui or ui.state.model~=task.model or task.model.screen~="status" then return false end
    capture(ui)
    local previous=task.model.sections
    task.model.sections=task.sections
    local ok,err=pcall(draw,ui)
    if not ok then task.model.sections=previous; error(err) end
    return true
end

function M.refreshPlanSlots(pc,project)
    local ui=idlePage(pc)
    if not ui or ui.state.model.key~="builds" then return false end
    local model=ui.state.model
    local previous=model.rows
    local rows=project(previous)
    for i=5,#previous do rows[i]=previous[i] end
    capture(ui)
    model.rows=rows
    local ok,err=pcall(draw,ui)
    if not ok then model.rows=previous; error(err) end
    return true
end
end

-- Keep the original draft and selection intact without retaining a second
-- live widget tree. A tree toggle edits preferences only, never a batch.
function M.openGuide(report)
    local ui=active
    if not ui or ui.state.confirm then return false end
    local model=ui.state.model
    if not model.tabs and not (model.monsterCatalog and report and report.monsterSheet) then return false end
    capture(ui)
    if not ruleStatus(ui,os.clock(),true) then return false end
    local source,query=ui.state,ui.queryText
    local focus=ui.padActive and ui.nav and ui.nav.focus
    local rowKey,col=focus and focus.padRow.key,focus and focus.padCol
    local origin=source.rulePage=="priorities" and "settings" or source.model.screen
    local guide=report or require("workshop_guide").model(origin)
    local state
    state=panel.bind(nil,guide,function(id)
        if not active or active.state~=state then return end
        if id=="back" then
            if rowKey then source.returnFocus={row=rowKey,col=col,selected=source.selected} end
            present(active.pc,source,query)
        elseif id=="treeLock" and guide.treeGoal and source.model.screen=="wanted" then
            source.dispatch("treeLock",guide.treeGoal)
        end
    end)
    state.followSelection=true
    present(ui.pc,state)
    return true
end

function M.guideKey(key,back)
    local ui=active
    if not ui or (ui.state.model.screen~="guide" and ui.state.model.screen~="eligibility") then return false end
    if back then ui.state.dispatch("back")
    elseif key==(Key.PAGE_UP or Key.PRIOR) then M.navigate("up")
    elseif key==(Key.PAGE_DOWN or Key.NEXT) or key==Key.F7 then M.navigate("down") end
    return true
end

function M.editPriorities(action)
    local ui=active
    if not ui or ui.state.model.screen~="settings" then return false end
    if ui.state.confirm or M.typing() then return true end
    if action=="save" then
        for _,a in ipairs(ui.state.model.actions or {}) do
            if a.id=="applySettings" then change(ui,function() panel.action(ui.state,a) end); break end
        end
    else
        if ui.padActive then M.resetPad() end
        editPriority(ui,action)
    end
    return true
end

function M.navigate(action)
    local ui=active
    if not ui or (action~="up" and action~="down" and action~="page") then return false end
    local screen=ui.state.model.screen
    if ui.reportScroll then
        if ui.state.confirm or M.typing() then return true end
        local scroll=ui.reportScroll
        pcall(function()
            local position=scroll:GetScrollOffset()
            local step=math.max(58,ui.height-270)
            local to=position+(action=="up" and -step or step)
            local ok,last=pcall(function() return scroll:GetScrollOffsetOfEnd() end)
            if ok and type(last)=="number" then
                if action=="page" and position>=last-1 then to=0 end
                to=math.min(to,last)
            end
            scroll:SetScrollOffset(math.max(0,to))
        end)
        return true
    end
    if screen~="preview" and screen~="guide" and screen~="goals" and screen~="quotas" and screen~="locks" and screen~="wanted" and screen~="routeReserves" and screen~="completed" and screen~="trainingItems" and screen~="builds" then return false end
    if ui.state.confirm or M.typing() then return true end
    local row=panel.navigate(ui.state,action)
    if row and ui.visibleRows then selectRow(ui,row,true)
    elseif row then change(ui,function() ui.state.followSelection=true; panel.select(ui.state,row) end) end
    return true
end

function M.reviewRelease()
    local ui=active
    if not ui or ui.state.model.screen~="locks" or ui.state.confirm or M.typing() then return false end
    local s=ui.state
    local row=panel.selected(s)
    local focused=ui.padActive and ui.nav.focus and ui.nav.focus.lockRelease
    for _,a in ipairs(row and row.detailActions or {}) do
        if a.destructive and not a.disabled and a.id=="unlock" and (not focused or a==focused) then
            rowAction(ui,a,s.selected)()
            return true
        end
    end
    return false
end

function M.reviewBatch()
    local ui=active
    if not ui or ui.state.model.screen~="preview" or M.typing() then return false end
    local pending=ui.state.confirm
    if pending then return pending.action.id=="all" and pending.action.skillChanges~=nil end
    for _,a in ipairs(ui.state.model.actions or {}) do
        if a.id=="all" and a.skillChanges and a.destructive and not a.disabled and a.enabled~=false then
            rowAction(ui,a,ui.state.selected)()
            return ui.state.confirm and ui.state.confirm.action==a or false
        end
    end
    return false
end

function M.selectedId()
    if active and not active.state.confirm then return active.state.selected end
end

function M.typing()
    if not active then return false end
    for _,f in ipairs(active.group.fields) do
        if U.focused(f) or U.isTrue(function() return f.w:HasUserFocusedDescendants(active.pc) end) then return true end
    end
    return false
end

function M.confirming() return active~=nil and active.state.confirm~=nil end
function M.requestConfirmation(action,id)
    local ui=active
    if not ui or ui.state.confirm or not (action and action.destructive) then return false end
    -- change records the originating row, column and selected object together.
    change(ui,function() panel.action(ui.state,action,id) end)
    return ui.state.confirm~=nil
end

function M.backFromConfirmation()
    local ui=active
    if not ui or not ui.state.confirm then return false end
    change(ui,function()
        if ui.state.confirm.skill then ui.state.confirm.skill=nil
        else panel.confirm(ui.state,false) end
    end)
    return true
end
function M.isPanelOpen() return active~=nil end
function M.hasModal() return modal~=nil or input.pending() end
function M.canAutoOpen(pc)
    if M.hasModal() then return false end
    -- UE can retain the press that closed a native dialog. Use the same
    -- foreground release as panel input. A -1 sample still blocks opening.
    local pressed=padDevice.pointer and padDevice.pointer()
    if pressed==nil then return not mouseDown(pc) end
    return pressed==0
end
function M.inputRestored() return not modal and not input.pending() end
function M.retryRelease() return input.retry(true) end
function M.canConfirm(pc)
    local w=active and active.widget or widget
    return modal~=nil and modal.widget==w and sameController(pc,modal.pc) and U.valid(w)
        and U.isTrue(function() return w:IsInViewport() and w:IsVisible() end)
end

-- Keep controller navigation separate from Slate focus. Only text entry
-- transfers real keyboard focus away from the full-screen input shield.
local gold=srgb(255,215,126)
local function paintItem(ui,b,on)
    if not b or not U.valid(b.w) then return end
    if b.paintRow then b.paintRow(on and "pad" or "normal")
    elseif b.outline then
        if not U.valid(b.outline) then return end
        b.outline:SetBrushColor(on and ((ui.padNumber or ui.padEdit) and theme.ok or gold) or theme.rule)
    elseif b.edit then
        pcall(function()
            local style=b.w.WidgetStyle
            style.BackgroundImageNormal.TintColor={SpecifiedColor=on and theme.selected or theme.input,ColorUseRule=0}
            b.w:SetStyle(style)
        end)
    elseif on and b.settingToggle then
        -- Keep the state color readable while the pad focus ring moves.
        buttonFace(ui.pc,b,b.padRole,true)
    elseif on then
        -- Preserve this control's own brush even while the controller
        -- highlights it. Some Slate views cache the initial resource.
        if b.textured then skin.button(ui.pc,b.w,b.padRole,"hovered") end
        b.w:SetBackgroundColor(b.padRole=="danger" and srgb(170,57,43) or srgb(157,152,109))
        textColor(b.label,gold)
    else buttonFace(ui.pc,b,b.padRole) end
end

paintPad=function(ui,on,skipScroll)
    if not ui or not ui.nav then return end
    local n=ui.nav
    local focus=on and n.focus or nil
    local moved=ui.padPainted~=focus
    if moved then paintItem(ui,ui.padPainted,false) end
    if (not not ui.padActive)~=on and ui.visibleRows then
        -- A parked cursor must not compete with controller selection.
        for _,row in pairs(ui.visibleRows) do
            if row.paintRow and row.mouseState~="normal" then
                row.paintRow(on and "normal" or row.mouseState)
            end
        end
    end
    if on and not ui.padActive then ui.padX,ui.padY=pointer(ui) end
    ui.padActive,ui.padPainted=on,focus
    if focus and U.valid(focus.w) then
        paintItem(ui,focus,true)
        if moved and not skipScroll and U.valid(focus.padScroll) then pcall(function()
            focus.padScroll:ScrollWidgetIntoView(focus.w,false,0,5)
        end) end
    end
    if ui.padLegend then
        local mode=ui.padNumber and "number" or ui.padEdit and "edit" or
            ui.state.confirm and "review" or ui.state.model.screen
        if on then
            local message=padCopy.legend(mode,ui.shortLegend)
            if mode=="builds" and focus and n.keys.details and n.keys.details[1]
                and n.keys.details[1].padHint=="buildApplyTeam" then
                if focus.listItem then
                    message="←  "..tr("怪物","Monsters").."    X / → A  "..tr("套用队伍","Apply team")
                elseif focus.teamMember or focus.padRow.key:match("^inspect%d+$") then
                    message="A  "..tr("详情","Details")
                elseif focus==n.keys.details[1] then
                    message="←  "..tr("返回","Back").."    A  "..tr("套用队伍","Apply team")
                end
            end
            if ui.goalDeck and focus and focus.listItem and ui.goalAction then
                message="X  "..ui.goalActionLabel.."   "..padCopy.legend("review")
            end
            U.setText(ui.padLegend,message)
        end
        ui.padLegend.w:SetVisibility(on and U.HIT_TEST_INVISIBLE or U.COLLAPSED)
    end
end

function M.startPad() padRequested=true end
local function endPadEdit(ui)
    local edit=ui.padEdit
    ui.padEdit,ui.padKeyboard=nil,nil
    if edit then pcall(function() edit.w.ClearKeyboardFocusOnCommit=true end) end
    return edit
end
function M.resetPad()
    padRequested=false
    local ui=active
    if not ui or not ui.nav then return end
    if ui.padActive then
        hideHint(ui)
        endPadEdit(ui)
        ui.padNumber,ui.padTip=nil,nil
        paintPad(ui,false)
    end
    if ui.nav.keys.confirm then ui.nav.focus=ui.nav.keys.confirm[1] end
end

function M.padOwner()
    local ui=active
    -- UI-only routing can leave a pre-F6 mouse down in PlayerInput.
    if not ui or not ui.nav or ui.drag or ui.group.waitForRelease or not M.canConfirm(ui.pc)
        or (mouseDown(ui.pc) and not (padDevice.pointer and padDevice.pointer()==0)) then return end
    if U.isTrue(function() return ui.shield:HasUserFocus(ui.pc) end) or
        U.isTrue(function() return ui.widget:HasUserFocusedDescendants(ui.pc) end) or
        U.isTrue(function() return ui.widget:HasUserFocus(ui.pc) end) then return ui end
end

-- Leave the native parent screen frozen underneath both menus. The Hub
-- releases its own UI-only mode on close, so reclaim our shield only then.
function M.modalLostFocus()
    return modal and not U.isTrue(function()
        return modal.widget:HasUserFocus(modal.pc) or modal.widget:HasUserFocusedDescendants(modal.pc)
            or (U.valid(modal.focus) and modal.focus:HasUserFocus(modal.pc))
    end)
end

local function cancelModalGesture()
    M.resetPad()
    if not active then return end
    hideHint(active)
    active.drag=nil
    previewDrag.hide(active)
    active.memberDrag,active.memberDown,active.memberDrop=nil,nil,nil
    members.highlight(active,nil,theme)
    panel.cancelPointer(active.group)
    active.group.waitForRelease=true
    for _,b in ipairs(active.group.buttons) do
        b.armed,b.pressed,b.repeated=false,false,false
    end
end

local function gesturePending()
    return active and (active.drag or active.memberDrag or active.memberDrop
        or active.group.pointerTarget or active.group.pendingClick)
end

-- A held click is a short deferral, not a loss of application focus.
-- Recheck the Hub on the first idle frame instead of polling it every tick.
function M.focusRetryReady()
    if not modal or not modal.focusDelayed or modal.hubCovered or gesturePending() then return false end
    local physical=padDevice.pointer and padDevice.pointer()
    return physical==0 or (physical==nil and not mouseDown(modal.pc))
end

-- The game can reclaim input immediately after F6, even without an F4
-- handoff. Keep the original lease so closing still restores the game.
-- Called only after revalidating the page and probing for the Hub.
function M.recoverFocus(pad)
    if not modal or modal.hubCovered or not M.canConfirm(modal.pc) or not U.valid(modal.focus)
        or not M.modalLostFocus() or M.typing() then return end
    local physical=padDevice.pointer and padDevice.pointer()
    modal.focusDelayed=nil
    -- Using an item spends it immediately. Cancel that press if the game
    -- takes back both the cursor and focus, without dropping list navigation.
    local interruptedItem=false
    if modal.pc.bShowMouseCursor==false and active and active.state.model.screen=="trainingItems" then
        local buttons=active.nav and active.nav.keys.completionLock
        local use=buttons and buttons[1]
        interruptedItem=use and use.padHint=="itemUse" and (use.pressed or U.isTrue(function()
            return (use.latch or use.w):IsPressed() or (use.latch and use.latch:IsChecked())
        end))
    end
    if physical==-1 then
        cancelModalGesture()
        -- A parked cursor outside the viewport and another app in front
        -- share this value. Only a foreground pad may disambiguate them.
        local state=pad and pad:poll()
        if not (state and state.foreground and state.connected) then
            modal.focusDelayed=true
            return false
        end
    elseif interruptedItem or (modal.pc.bShowMouseCursor==false and active and active.state.confirm) then
        -- Losing the cursor as well as keyboard focus invalidates a
        -- confirmation even if Slate delivers its click on the next frame.
        cancelModalGesture()
        if physical==1 or (physical==nil and mouseDown(modal.pc)) then
            modal.focusDelayed=true
            return false
        end
    elseif physical==1 or (physical==nil and mouseDown(modal.pc)) then
        -- A hidden cursor with an active drag can mean that the game has
        -- taken capture back. Never carry that item into a new press.
        if modal.pc.bShowMouseCursor==false and active and
            (active.drag or active.memberDrag or active.memberDrop) then
            cancelModalGesture()
        end
        modal.focusDelayed=true
        return false
    elseif gesturePending() then
        -- SetUserFocus can end Slate capture. Let the normal tick consume
        -- this release (including a delayed click) before restoring focus.
        modal.focusDelayed=true
        return false
    end
    -- Non-focusable checkboxes may clear keyboard focus on a perfectly
    -- valid DownAndUp. Its checked bit may be our only record of a fast
    -- click. Do not drain it, reset pad focus, or flush game input here.
    -- F4 handoffs and actual pointer loss still discard stale gestures.
    claimWindow(modal,modal.focus,true)
    modal.focus:SetUserFocus(modal.pc)
    modal.pc.bShowMouseCursor=true
    return not M.modalLostFocus()
end

function M.coverForHub(covered)
    if not modal or not U.valid(modal.pc) or not U.valid(modal.widget)
        or not modal.widget:IsInViewport() then return false end
    if covered then
        modal.focusDelayed=nil
        modal.hubCovered=true
        cancelModalGesture()
        modal.widget:SetVisibility(U.COLLAPSED)
    elseif modal.hubCovered then
        modal.hubCovered=nil
        if active and active.group.waitForRelease and padDevice.pointer and padDevice.pointer()==0 then
            -- Drain Hub-era events before making the panel clickable again.
            panel.release(active.group,U.isTrue,os.clock(),nil,0)
        end
        modal.widget:SetVisibility(U.VISIBLE)
        claimWindow(modal,modal.focus)
        modal.focus:SetUserFocus(modal.pc)
        modal.pc.bShowMouseCursor=true
        if active and active.keyLabels~=locale.keys("F5/F6") then
            capture(active)
            if active.state.model.screen=="guide" and not active.state.model.treeGoal and not active.state.model.monsterSheet then
                active.state.model.rows=require("workshop_guide").model("preview").rows
            end
            draw(active)
        end
    end
    return true
end

local function padScroll(ui,delta)
    local review=ui.reviewScrolls or {}
    local b=ui.nav.focus
    local scroll=ui.detailScroll or ui.reportScroll or review.detail or review.offspring
        or (b and b.padScroll) or ui.summaryScroll or ui.listScroll
    if b and ui.summaryScroll then
        local key=b.padRow.key
        if key=="head" or (ui.state.model.roomyPairs and not ui.state.confirm and
            (key=="bulk" or key=="filters" or key=="facets")) then
            scroll=ui.summaryScroll
        end
    end
    if not scroll then return end
    local offset=math.max(0,scroll:GetScrollOffset()+delta)
    local ok,last=pcall(function() return scroll:GetScrollOffsetOfEnd() end)
    if ok and type(last)=="number" then offset=math.min(offset,last) end
    scroll:SetScrollOffset(offset)
end

function M.handlePad(event,pad)
    local ui=M.padOwner()
    if not ui or ui.memberDrag then return true end
    panel.cancelPointer(ui.group)
    local n=ui.nav
    local b=n.focus
    local tip=ui.padTip
    hideHint(ui)
    ui.padTip=nil
    if not ui.padActive then
        paintPad(ui,true,event=="up" or event=="down" or event=="left" or event=="right")
        -- After using the mouse or reconnecting, reveal the focus before
        -- acting on a button that was not visibly highlighted.
        if (event=="accept" or event=="toggle") and not M.typing() then return true end
    end
    if tip and (event=="hint" or event=="back" or event=="accept" or event=="toggle") then return true end
    if ui.padNumber then
        if event=="left" or event=="right" then b.adjust(event=="left" and -1 or 1)
        elseif event=="accept" or event=="back" then ui.padNumber=nil; paintPad(ui,true) end
        return true
    end
    if ui.padEdit or M.typing() then
        if event=="back" or (event=="accept" and not ui.padKeyboard) then
            local edit=endPadEdit(ui)
            ui.shield:SetUserFocus(ui.pc)
            if edit and edit.query and event=="accept" then
                change(ui,function() panel.filter(ui.state,ui.queryText) end)
            else paintPad(ui,true) end
        end
        return true
    end
    if event=="back" then
        if M.backFromConfirmation() then return true end
        if ui.state.inspectMember then
            selectRow(ui,panel.selected(ui.state))
            paintPad(ui,true)
            return true
        end
        return M.guideKey(nil,true)
    end
    if event=="guide" then M.openGuide(); return true end
    if event=="review" then
        if not ui.state.confirm then M.reviewBatch() end
        return true
    end
    if event=="scrollUp" or event=="scrollDown" then
        padScroll(ui,event=="scrollUp" and -72 or 72)
        return true
    end
    if not b then return true end
    -- Team cards put Apply in the detail pane, outside the list. Walking
    -- through later list rows would replace the selected team's action.
    local teamAction,teamRow,slotRow,slotPlan
    if ui.state.model.screen=="builds" and not ui.state.confirm and n.keys.details then
        local primary=n.keys.details[1]
        if primary and primary.enabled~=false and (primary.padHint=="buildApplyTeam" or ui.state.inspectMember) then
            teamAction=primary
            teamRow=n.keys["row:"..tostring(ui.state.selected)]
        elseif ui.state.model.key=="builds" and type(ui.state.selected)=="number" then
            for _,control in ipairs(n.keys.details) do
                if control.padHint=="buildPlan" and control.enabled~=false then
                    slotRow=n.keys["row:"..ui.state.selected]
                    slotPlan=control
                    break
                end
            end
        end
    end
    local action
    if event=="hint" then
        local ok,why=pcall(function()
            local card=b.padHint and hints.resolve(ui.state.model,b.padHint)
            if card then
                showHint(ui,card,viewport.width/viewport.dpi*.5,viewport.height/viewport.dpi*.32)
                ui.padTip=true
            end
        end)
        if not ok then fontWarning("padTip","Gamepad tip unavailable: "..tostring(why)) end
    elseif event=="prevTab" or event=="nextTab" or event=="prevSub" or event=="nextSub" then
        action=pf.tab(n,event)
    elseif event=="toggle" and ui.goalDeck and b.listItem and not ui.state.confirm then
        action=ui.goalAction
    elseif event=="toggle" and ui.state.model.screen=="builds" and b.listItem and not ui.state.confirm then
        action=(teamRow==b.padRow and teamAction) or b.padRow[2]
    elseif event=="left" and teamRow and b==teamRow[1] and teamRow[2] then
        n.focus=teamRow[#teamRow]
        paintPad(ui,true)
    elseif event=="right" and teamRow and b.padRow==teamRow and (b.listItem or b==teamRow[#teamRow]) then
        n.focus=teamAction
        paintPad(ui,true)
    elseif event=="left" and teamRow and b==teamAction then
        n.focus=teamRow[1]
        paintPad(ui,true)
    elseif event=="right" and b.listItem and not ui.state.confirm and ui.state.model.screen=="locks"
        and b.padRow==n.keys["row:"..tostring(ui.state.selected)] then
        -- Traversing the list to reach a release would change its owner.
        for _,a in ipairs(panel.selected(ui.state).detailActions or {}) do
            local target=n.keys["unlock:"..a.targetId]
            if target and target[1].enabled~=false then n.focus=target[1]; paintPad(ui,true); break end
        end
    elseif event=="left" and b.lockRelease and not ui.state.confirm and n.keys["row:"..tostring(ui.state.selected)] then
        n.focus=n.keys["row:"..tostring(ui.state.selected)][1]
        paintPad(ui,true)
    elseif event=="right" and b.listItem and not ui.state.confirm and n.keys.completionLock
        and b.padRow==n.keys["row:"..tostring(ui.state.selected)] then
        -- Down changes the selected item. Cross directly to its use button.
        local target=n.keys.completionLock[1]
        if target and target.enabled~=false then n.focus=target; paintPad(ui,true) end
    elseif event=="left" and n.keys.completionLock and b.padRow==n.keys.completionLock
        and not ui.state.confirm and n.keys["row:"..tostring(ui.state.selected)] then
        n.focus=pf.move(n,event) or n.keys["row:"..tostring(ui.state.selected)][1]
        paintPad(ui,true)
    elseif event=="right" and slotRow and b.padRow==slotRow then
        -- Visit the inline Edit and Remove controls, then enter the plan
        -- tree without stopping on the duplicate management shortcuts.
        n.focus=pf.move(n,event) or slotPlan
        paintPad(ui,true)
    elseif event=="left" and slotRow and b.padRow==n.keys.details then
        n.focus=pf.move(n,event) or slotRow[1]
        paintPad(ui,true)
    elseif event=="right" and ui.state.model.monsterCatalog and b.padRow==n.keys["row:"..tostring(ui.state.selected)]
        and n.keys.details and n.keys.details[#n.keys.details]
        and n.keys.details[#n.keys.details].padHint=="monsterSheet"
        and n.keys.details[#n.keys.details].enabled~=false then
        -- A disabled Select button must not trap focus on a full list.
        n.focus=pf.move(n,event) or n.keys.details[#n.keys.details]
        paintPad(ui,true)
    elseif event=="left" and b.padHint=="monsterSheet" and n.keys["row:"..tostring(ui.state.selected)] then
        local origin=n.keys["row:"..tostring(ui.state.selected)][1]
        n.focus=pf.move(n,event) or (origin and origin.enabled~=false and origin) or b
        paintPad(ui,true)
    elseif event=="toggle" and ui.state.model.screen=="preview" and not ui.state.confirm then
        local row=b.padRow[1].listItem and b.padRow or n.keys["row:"..tostring(ui.state.selected)]
        for _,item in ipairs(row or {}) do if item.padHint=="toggle" then action=item end end
    elseif event=="accept" then
        if b.number then ui.padNumber=true; paintPad(ui,true)
        elseif b.edit then
            ui.padEdit=b
            pcall(function() b.w.ClearKeyboardFocusOnCommit=false end)
            b.w:SetUserFocus(ui.pc)
            pcall(function() b.w:SetKeyboardFocus() end)
            paintPad(ui,true)
            if b.query and pad then ui.padKeyboard=pad:showKeyboard() end
        else action=b end
    else
        local dest=pf.move(n,event)
        if dest then
            if dest.padRow[1].priorityId then
                local id=dest.padRow[1].priorityId
                if ui.state.priorityOrder[ui.state.priorityCursor]~=id then editPriority(ui,"select",id) end
                if active==ui then paintPad(ui,true) end
            elseif dest.listItem then action=dest
            elseif dest.padRow[1].listItem and dest.padRow[1].enabled~=false
                and dest.padRow~=n.keys["row:"..tostring(ui.state.selected)] then
                -- Crossing rows from an inline control selects the new item.
                -- Never leave Edit, Remove or a checkbox beside another
                -- monster's details, even when the columns line up.
                action=dest.padRow[1]
            else paintPad(ui,true) end
        end
    end
    if action and action.enabled~=false and action.onClick and active==ui then
        action.onClick()
        if active==ui then paintPad(ui,true) end
    end
    return true
end

-- Native game input remains live under both strips. Only a running batch
-- has a Stop button. A search has neither a hit target nor a cursor lease.
local function updateMeter(strip,meter)
    -- A route can branch or be retried, so there is no meaningful percentage.
    local hide=meter and meter.indeterminate or false
    if strip.barHidden~=hide then
        strip.bar:SetVisibility(hide and U.COLLAPSED or U.HIT_TEST_INVISIBLE)
        strip.barHidden=hide
    end
    if not hide then
        strip.fill:SetWidthOverride(math.max(1,math.floor(336*(meter and meter.fraction or 1))))
    end
end

local function progressStrip(pc,title,stopFn,meter)
    requestedParentRoot=nil
    local passive=not stopFn
    if progress and progress.passive==passive and sameController(progress.pc,pc) and U.valid(progress.widget) then
        U.setText(progress.label,title)
        if passive then updateMeter(progress,meter) end
        progress.stopFn=stopFn
        return true
    end
    local strip={pc=pc,group=U.newGroup(),stopFn=stopFn,passive=passive}
    local outgoing=active or progress
    inheritPress(outgoing,strip)
    local ok,err=pcall(function()
        local lib=U.obj("/Script/UMG.Default__WidgetBlueprintLibrary")
        local w=lib:Create(pc,U.obj("/Script/UMG.UserWidget"),pc)
        assert(U.valid(w),tr("无法创建合成进度条","Could not create the synthesis progress bar."))
        strip.widget=w
        local tree=w.WidgetTree
        if not U.valid(tree) then
            tree=StaticConstructObject(U.obj("/Script/UMG.WidgetTree"),w)
            w.WidgetTree=tree
        end
        local old=U.tree
        U.tree=tree
        local built,why=pcall(function()
            local pass=passive and U.HIT_TEST_INVISIBLE or 4 -- SelfHitTestInvisible for batch
            local canvas=U.construct("CanvasPanel")
            tree.RootWidget=canvas
            canvas:SetVisibility(pass)
            local border=roundedPanel("panel",10,6,7)
            border:SetVisibility(pass)
            local line=U.construct("HorizontalBox")
            line:SetVisibility(pass)
            border:SetContent(line)
            strip.label=label(title,14,"text")
            strip.label.w:SetVisibility(U.HIT_TEST_INVISIBLE)
            local titleBox=U.construct("SizeBox")
            titleBox:SetMaxDesiredWidth(420)
            titleBox:SetContent(wrap(strip.label))
            titleBox:SetVisibility(U.HIT_TEST_INVISIBLE)
            if passive then
                local rows=U.construct("VerticalBox")
                local bar=U.construct("HorizontalBox")
                horizontal(line,U.sized(rows,336,nil))
                attach(rows,titleBox,5)
                attach(rows,bar)
                strip.bar=bar
                strip.fill=U.sized(surface("accent"),1,4)
                updateMeter(strip,meter)
                horizontal(bar,strip.fill)
                U.fill(horizontal(bar,U.sized(surface("rail"),nil,4)))
            else
                U.vcenter(horizontal(line,titleBox,8))
                local box=button(strip,tr("停止合成","Stop"),function()
                    if progress~=strip or strip.requested then return end
                    strip.requested=true
                    U.setEnabled(strip.stop,false)
                    if strip.stop.latch then strip.stop.latch:SetIsEnabled(false) end
                    U.setText(strip.stop.label,tr("正在停止","Stopping"))
                    if strip.stopFn then strip.stopFn() end
                end,"danger",false,88,32)
                strip.stop=strip.group.buttons[#strip.group.buttons]
                pcall(function() strip.stop.w.IsFocusable=false end)
                box:SetVisibility(pass)
                horizontal(line,box)
            end
            local slot=canvas:AddChildToCanvas(border)
            local x=passive and .5 or 1
            slot:SetAnchors({Minimum={X=x,Y=0},Maximum={X=x,Y=0}})
            slot:SetAlignment({X=x,Y=0})
            slot:SetPosition({X=passive and 0 or -14,Y=12})
            slot:SetAutoSize(true)
            w:AddToViewport(5200)
            w:SetVisibility(pass)
        end)
        U.tree=old
        if not built then error(why) end
    end)
    if not ok then remove(strip.widget); return false,err end
    M.close()
    if not passive then pcall(function() strip.cursor=pc.bShowMouseCursor; pc.bShowMouseCursor=true end) end
    progress=strip
    closedWhilePressed=false
    return true
end

function M.progress(pc,title,stopFn)
    return progressStrip(pc,title,stopFn)
end

function M.background(pc,title,meter)
    if meter then
        title=table.concat({meter.heading.."    "..meter.clock,meter.count,meter.cancel},"\n")
    end
    return progressStrip(pc,title,nil,meter)
end

local function dragLibraries()
    return U.obj("/Script/UMG.Default__SlateBlueprintLibrary"),
        U.obj("/Script/UMG.Default__WidgetLayoutLibrary")
end

-- End a gesture on the FIRST up sample, whichever clock sees it. The
-- regular input loop alone may write, using that sample's frozen target.
local function sampleMember(ui,physical,previous)
    local drag=ui.memberDrag
    local moving=drag and drag.moved
    local now=os.clock()
    -- A suspended window can miss an entire up/down cycle. A press after
    -- such a gap must not carry the old monster into another slot.
    if drag and drag.sampleAt and now-drag.sampleAt>.42 then physical=-1 end
    local moved,n,source,x,y=members.tick(ui,physical,pointer,dragLibraries,previous)
    if ui.memberDrag then ui.memberDrag.sampleAt=now end
    if not moved then return false end
    panel.cancelPointer(ui.group)
    if physical==1 and ui.memberDrag and source and x and y then
        members.highlight(ui,n,theme)
        previewDrag.show(ui,source,n,x,y,theme)
        if not ui.memberDrag.previewFailed then return true end
    end
    -- No pointer mapping or no visible preview means no valid drag.
    ui.memberDrag=nil
    previewDrag.hide(ui)
    -- Swallow the source's delayed Slate click after a drop or cancel.
    ui.group.waitForRelease=true
    if ui.nativeDrag and moving and physical==0 and source and not n then
        -- A cancelled drop already supplied an up edge. The next input
        -- tick may be a new press on a different member, with no idle tick.
        ui.group.memberRelease={control=drag.control,at=now}
    end
    if physical==-1 then ui.group.pointerOutside=true end
    members.highlight(ui,nil,theme)
    -- A mouse-up position alone cannot turn a click into a swap.
    if moving and physical==0 and n and source then return true,n,source end
    return true
end

local function trackMember(ui,physical,previous)
    if physical==nil then physical,previous=members.slateButton(ui) end
    local before=ui.memberDrag
    local consumed,n,source=sampleMember(ui,physical,previous)
    if n then placeMember(ui,source,n); return true end
    local drag=ui.memberDrag
    if drag and not before then
        pcall(hideHint,ui)
        if ui.nativeDrag and EngineTickAvailable and LoopInGameThreadAfterFrames then
            pcall(LoopInGameThreadAfterFrames,1,function()
                if active~=ui or ui.memberDrag~=drag then return true end
                local down=padDevice.pointer()
                local ok,_,slot,member=pcall(sampleMember,ui,down or -1,1)
                if not ok then
                    ui.memberDrag=nil
                    panel.cancelPointer(ui.group)
                    ui.group.waitForRelease=true
                    previewDrag.hide(ui)
                    pcall(members.highlight,ui,nil,theme)
                    return true
                end
                if slot then ui.memberDrop={source=member,slot=slot,released=os.clock()} end
                if ui.memberDrag~=drag then return true end
                drag.lastFrame=os.clock()
                return false
            end)
        end
    end
    return consumed
end

function M.tick()
    if input.pending() then input.retry() end
    if modal and (not U.valid(modal.pc) or not M.canConfirm(modal.pc)) then M.close(); return false end
    local ui=active or progress
    if not ui then return end
    if not U.valid(ui.widget) or not U.valid(ui.pc) then M.close(); return end
    if ui.passive then return end
    local physical=ui==active and padDevice.pointer and padDevice.pointer() or nil
    if modal and not modal.hubCovered and physical~=-1 and ui.pc.bShowMouseCursor==false
        and not M.modalLostFocus() then ui.pc.bShowMouseCursor=true end
    if ui.memberDrop then
        local drop=ui.memberDrop
        ui.memberDrop=nil
        -- Another press or loss of focus supersedes a deferred drop.
        if physical==0 and os.clock()-drop.released<=.42 then placeMember(ui,drop.source,drop.slot) end
        return
    end
    local drag=ui.memberDrag
    if drag and (physical==1 or drag.moved) then
        -- Do not poll the entire team catalogue, resize handles or tooltips
        -- during capture. Keep the ordinary click path for a stationary press.
        if physical==1 and drag.lastFrame and os.clock()-drag.lastFrame<0.035 then return end
        trackMember(ui,physical,1)
        return
    end
    if ui==active then
        if ui.padActive then
            local x,y=pointer(ui)
            -- A viewport may not have a pointer sample yet when the pad
            -- takes over. The first valid sample anchors subsequent motion.
            if x and y and not (ui.padX and ui.padY) then ui.padX,ui.padY=x,y end
            if (physical~=0 and mouseDown(ui.pc)) or (x and y and ui.padX and ui.padY and
                (math.abs(x-ui.padX)>6 or math.abs(y-ui.padY)>6)) then M.resetPad() end
        end
        if handleDrag(ui) then panel.cancelPointer(ui.group); pcall(hideHint,ui); return end
    end
    local now=os.clock()
    if ui.numbers then for _,number in pairs(ui.numbers) do number.tick(now) end end
    if ui==active and not ui.state.confirm then ruleStatus(ui,now,false) end
    -- Consume a pending click before measurement can replace its widget.
    local held=ui.group.waitForRelease and function() return mouseDown(ui.pc) end
    local previous=ui.group.pointerLast
    local fn=panel.release(ui.group,U.isTrue,now,held,physical)
    if ui.memberButtons and trackMember(ui,physical,previous) then return end
    if fn then
        if ui.padActive then M.resetPad() end
        pcall(hideHint,ui)
        fn()
        return
    end
    if ui==active then
        ui.resizeTicks=(ui.resizeTicks or 0)+1
        if ui.resizeTicks>=40 then
            if M.typing() or panel.hasPress(ui.group,U.isTrue) then return end
            ui.resizeTicks=0
            reflow(ui,windowLayout(ui))
            if active~=ui then return end
        end
    end
    if ui==active and not ui.padActive and hintsEnabled and not ui.hintFailed then
        if physical==-1 then pcall(hideHint,ui); return end
        local ok,why=pcall(tickHint,ui,now)
        if not ok then
            ui.hintFailed=true
            pcall(hideHint,ui)
            fontWarning("hint","Hover hints unavailable: "..tostring(why))
        end
    end
end
return M
