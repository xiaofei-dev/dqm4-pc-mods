local locale=require("synth_locale")
local tr=locale.t
local U = require("mh.ui")
local panel = require("mouse_panel")
local priorityView = require("priority_view")
local skin = require("panel_skin")
local input = require("modal_input")
local padDevice=require("pad_input")
local hints=require("hover_panel")
local pf=require("pad_focus")
local padCopy=require("pad_copy")
local padRequested=false
local paintPad
local hintsEnabled=true
local M = {}
local widget, text, pages, page
local active
local progress
local modal, textShield
local requestedParentRoot

function M.beginParentSession(root)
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
    button=srgb(47,62,80,.91), quiet=srgb(42,55,70,.86), selected=srgb(40,78,95),
    primary=srgb(45,91,110), hover=srgb(76,115,132), danger=srgb(137,62,69),
    input=srgb(14,29,40), shade=srgb(6,10,16,.25), hintCard=srgb(9,23,35,.89),
}

local function textColor(label,c)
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

local function releaseInput(immediate)
    local old=modal
    modal=nil
    if not old then return end
    input.release(old.guard,not immediate,function()
        if old.hubCovered or not U.valid(old.pc) then return end
        if old.mixed then
            if U.valid(old.priorFocus) then claimCursor(old,old.priorFocus)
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
        if ok and not inside then pcall(function() focus:SetUserFocus(pc) end) end
        return
    end
    if modal and not sameController(modal.pc,pc) then releaseInput() end
    local lib=U.obj("/Script/UMG.Default__WidgetBlueprintLibrary")
    local lease=modal
    if not lease then
        assert(input.retry(),tr("上一页的输入仍在恢复","Waiting for the previous page to release input."))
        local ok,prior=pcall(priorFocus,pc,lib)
        lease={pc=pc,cursor=pc.bShowMouseCursor,priorFocus=ok and prior or nil,guard=input.acquire(pc,explicitRoot)}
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
    if not modal and not lease.cursor then claimCursor(lease,focus) end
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
    rememberPress(old)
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
    pcall(function() label.w:SetAutoWrapText(true) end)
    return label.w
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

local function buttonFace(pc,b,role)
    b.padRole=role
    local row=role=="even" or role=="odd" or role=="rowSelected"
    local step=role=="step" or role=="coarse"
    local base=theme[({rowSelected="selected",step="primary",coarse="quiet",protectOff="off"})[role] or role]
    local edge=role=="danger" and theme.warn or (role=="green" and theme.ok or theme.accent)
    b.w:SetBackgroundColor(base)
    textColor(b.label,theme.title)
    pcall(function()
        local st=b.w.WidgetStyle
        local function paint(key,fill,outline,width)
            local brush=st[key]
            if not brush then return end
            rounded(brush,row and 3 or (step and 5 or 7))
            -- UButton multiplies the brush tint by its background colour.
            local function relative(c)
                return rgba(c.R/math.max(base.R,.001),c.G/math.max(base.G,.001),
                            c.B/math.max(base.B,.001),c.A/math.max(base.A,.001))
            end
            brush.TintColor={SpecifiedColor=relative(fill),ColorUseRule=0}
            brush.OutlineSettings.Color={SpecifiedColor=relative(outline),ColorUseRule=0}
            brush.OutlineSettings.Width=width
        end
        paint("Normal",base,blend(base,edge,step and .30 or .18),row and 0 or .85)
        paint("Hovered",blend(base,edge,.22),edge,1.35)
        paint("Pressed",blend(base,theme.header,.46),edge,1.8)
        paint("Disabled",blend(base,theme.header,.50),theme.rule,.7)
        st.NormalPadding={Left=2,Top=1,Right=2,Bottom=1}
        st.PressedPadding={Left=2,Top=3,Right=2,Bottom=0}
        b.w:SetStyle(st)
    end)
    b.mouseBase,b.mouseEdge=base,edge
    b.textured=skin.button(pc,b.w,role)
    if b.textured and (role=="primary" or role=="selected") then
        textColor(b.label,srgb(8,42,57))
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

local safeNavigation={guide=true,eligibility=true,rankFilter=true,costFilter=true,goalPool=true,poolBack=true,
    searchQuery=true,clearQuery=true,unlimited=true}
local function button(ui, name, fn, color, disabled, width, height, hint)
    local role=color or "button"
    local row=role=="even" or role=="odd" or role=="rowSelected"
    local b,box=U.button(ui.group,name,width,height or 32,fn,14)
    if ui.state then
        pf.add(ui,b,hint)
        pcall(function() b.w.IsFocusable=false end)
    end
    styleText(b.label.w,14)
    buttonFace(ui.pc,b,role)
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
    b.pointerSafe=ui.state and not ui.state.confirm and (row or role=="tab"
        or (role=="step" and not hint) or safeNavigation[hint]
        or (b.padRow and b.padRow.key=="pager"))
    local frame=clickLayer(ui,b,box)
    hints.bind(ui,b.latch or b.w,hint)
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
    fn()
    -- A callback can close the panel, present another screen, or start the batch.
    if active==ui then draw(ui) end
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
            slider:SetSliderHandleColor(theme.title)
            local style=slider.WidgetStyle
            style.BarThickness=3
            style.NormalThumbImage.ImageSize={X=12,Y=16}
            style.HoveredThumbImage.ImageSize={X=12,Y=16}
        end)
        U.vcenter(horizontal(line,U.sized(slider,108,26),10))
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
        if f.id=="copies" and ui.updateGoal then ui.updateGoal() end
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
    if f.allowUnlimited then part(any,0,anyWidth,"quiet",0)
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

local function editPriority(ui,action,id)
    change(ui,function()
        if ui.state.model.rulePages then ui.state.rulePage="priorities" end
        priorityView.adjust(ui.state,action,id)
        ruleStatus(ui,os.clock(),true)
    end)
end

local function buildPriorities(ui,parent)
    local state=ui.state
    local options=state.model.priorityOptions
    if not options then return end
    local group=roundedPanel("surface",8,5,6)
    attach(parent,group,7)
    local col=U.construct("VerticalBox")
    group:SetContent(col)
    local heading=U.construct("HorizontalBox")
    attach(col,heading,3)
    U.fill(U.vcenter(horizontal(heading,wrap(label(tr("合成优先级","Synthesis priorities"),15,"value")),5)))
    local reset=tr("恢复默认顺序","Reset order")
    pf.row(ui,"reset",ui.listScroll)
    horizontal(heading,button(ui,reset,function() editPriority(ui,"reset") end,"quiet",false,panel.buttonWidth(reset),28,"reset"))
    attach(col,wrap(label(tr("从上到下比较，上一项相同才比较下一项。","Compare from top to bottom. A tie moves to the next priority."),12,"hint")),4)
    local up,down=tr("上移","Move up"),tr("下移","Move down")
    for i,id in ipairs(state.priorityOrder) do
        pf.row(ui,"priority:"..id,ui.listScroll)
        local option=options[id]
        local row=U.construct("HorizontalBox")
        attach(col,row,2)
        local target=button(ui,i..". "..option.label,function() editPriority(ui,"select",id) end,
            i==state.priorityCursor and "selected" or "tab",false,nil,28,{action=id,text=option.help})
        U.fill(horizontal(row,target,4))
        horizontal(row,button(ui,up,function() editPriority(ui,"raise",id) end,"step",i==1,panel.buttonWidth(up),28,"raise"),3)
        horizontal(row,button(ui,down,function() editPriority(ui,"lower",id) end,"step",i==#state.priorityOrder,panel.buttonWidth(down),28,"lower"))
    end
    attach(col,wrap(label(options[state.priorityOrder[state.priorityCursor]].help,12,"value")),2)
    attach(col,wrap(label(priorityView.keys(),11,"hint")))
end

local function buildFields(ui,parent)
    if ui.state.model.rulePages then
        if ui.state.rulePage=="priorities" then return buildPriorities(ui,parent) end
    else buildPriorities(ui,parent) end
    local section,fields=nil,parent
    for i,f in ipairs(ui.state.model.fields or {}) do
        pf.row(ui,"field:"..f.id,not ui.state.model.goalSections and ui.listScroll or nil,
            f.help and {text=f.help} or (f.onToggle and f.onToggle.id) or f.id)
        if f.section and f.section~=section then
            local group=roundedPanel("surface",0,0,6)
            attach(parent,group,7)
            fields=U.construct("VerticalBox")
            group:SetContent(fields)
            local protect=f.sectionRole=="green"
            local ribbon=roundedPanel(protect and "groupSafe" or "groupTitle",8,3,4)
            attach(fields,ribbon,1)
            local heading=U.construct("HorizontalBox")
            ribbon:SetContent(heading)
            U.vcenter(horizontal(heading,U.sized(surface(protect and "ok" or "accent"),3,13),8))
            U.vcenter(horizontal(heading,label(f.section,14,protect and "ok" or "value").w))
            section=f.section
        end
        local band=surface(i%2==1 and "even" or "odd",10,3)
        attach(fields,band,1)
        hints.bind(ui,band,f.help and {text=f.help} or (f.onToggle and f.onToggle.id) or f.id)
        local line=U.construct("HorizontalBox")
        band:SetContent(line)
        local caption=f.caption
        if caption then
            local copy=U.construct("VerticalBox")
            U.fill(U.vcenter(horizontal(line,copy,8)))
            attach(copy,wrap(label(f.label,15)),2)
            attach(copy,wrap(label(caption,12,"hint")))
        else
            U.fill(U.vcenter(horizontal(line,wrap(label(f.label or f.id,15)),6)))
        end
        if f.type=="toggle" then
            local on=ui.state.draft[f.id]==true
            local onText,offText=tr("已开启","On"),tr("已关闭","Off")
            -- A Slate brush retains its texture across DrawAs changes. Keep
            -- both protection states native, including hover and pad focus.
            local protection=f.sectionRole=="green"
            local enabledRole=protection and "green" or "selected"
            local disabledRole=protection and "protectOff" or "off"
            local entry
            local toggle=button(ui,on and onText or offText,function()
                if active~=ui then return end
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
            end,on and enabledRole or disabledRole,false,math.max(panel.buttonWidth(onText,82),panel.buttonWidth(offText,82)),29)
            entry=ui.group.buttons[#ui.group.buttons]
            horizontal(line,toggle)
        elseif f.type=="number" then
            numericControl(ui,line,f)
        else
            local edit=field(ui,f)
            pf.add(ui,{w=edit,edit=true})
            horizontal(line,U.sized(edit,160,34))
        end
    end
end

local function buildSearch(ui,parent)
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
    horizontal(line,button(ui,search,function() change(ui,function()
        panel.filter(ui.state,ui.queryText)
    end) end,"primary",false,panel.buttonWidth(search,72),nil,"searchQuery"),5)
    horizontal(line,button(ui,clear,function() change(ui,function()
        ui.queryText=""
        ui.state.rank,ui.state.facet,ui.state.minSkillCost="all","all",0
        panel.filter(ui.state,"")
    end) end,nil,false,panel.buttonWidth(clear,72),nil,"clearQuery"))
    local state=ui.state
    if state.model.screen=="wanted" then
        local all=tr("全部评级","All ranks")
        local pool=state.model.pool
        local title=pool and tr("目标池 %d/8","Goal pool %d/8"):format(#pool)
        if 242+panel.buttonWidth(search,72)+panel.buttonWidth(clear,72)+panel.buttonWidth(all)+(pool and panel.buttonWidth(title,120) or 0)>ui.width-36 then
            line=U.construct("HorizontalBox"); attach(parent,line,4)
            pf.row(ui,"rank")
        end
        horizontal(line,U.sized(U.construct("Spacer"),8,1))
        for _,opt in ipairs({{"all",all},{8,"S"},{9,"X"}}) do
            horizontal(line,button(ui,opt[2],function() change(ui,function()
                state.rank,state.page,state.measuredList,state.pageTurn=opt[1],1,nil,nil
            end) end,state.rank==opt[1] and "selected" or "tab",false,panel.buttonWidth(opt[2],43),30,"rankFilter"),4)
        end
        if pool then
            horizontal(line,button(ui,title,function() change(ui,function()
                state.poolOpen=true
            end) end,"green",false,panel.buttonWidth(title,120),32,"goalPool"))
        end
    end
    if ui.state.model.skillCostFilter then
        pf.row(ui,"cost")
        local choices=panel.costFilters()
        local full=tr("满树 SP","Full SP")
        choices[1].label=tr("不限 SP","Any SP")
        local needed=215+panel.buttonWidth(search,72)+panel.buttonWidth(clear,72)+panel.buttonWidth(full,0)
        for _,choice in ipairs(choices) do needed=needed+panel.buttonWidth(choice.label,76)+2 end
        if needed>ui.width-36 then line=U.construct("HorizontalBox"); attach(parent,line,5) end
        U.vcenter(horizontal(line,label(full,13,"hint",true).w,4))
        for _,choice in ipairs(choices) do
            horizontal(line,button(ui,choice.label,function() change(ui,function()
                ui.state.minSkillCost,ui.state.page,ui.state.measuredList,ui.state.pageTurn=choice.min,1,nil,nil
            end) end,choice.min==ui.state.minSkillCost and "selected" or "tab",false,panel.buttonWidth(choice.label,76),nil,"costFilter"),2)
        end
    end
end

local function rowAction(ui,a,rowId)
    if a.focusId then
        return function() change(ui,function()
            ui.queryText=""
            ui.state.minSkillCost,ui.state.facet=0,"all"
            panel.filter(ui.state,"")
            panel.page(ui.state,a.focusId)
            for _,row in ipairs(ui.state.model.rows) do
                if row.id==a.focusId then panel.select(ui.state,row); break end
            end
        end) end
    end
    return function() change(ui,function() panel.action(ui.state,a,rowId) end) end
end

local function segments(ui,parent,choices,role)
    local group=pf.row(ui,role)
    local tabs=role=="tabs"
    local rules=role=="rules"
    local navigation=tabs or role=="subtabs" or rules
    local facets=role=="facets"
    local band=roundedPanel(tabs and "header" or "surface",4,3,13)
    attach(parent,band,tabs and 8 or 5)
    local rows=U.construct("VerticalBox")
    band:SetContent(rows)
    local perLine=#choices
    if navigation or facets or role=="filters" then
        local needed=0
        for _,choice in ipairs(choices) do needed=needed+panel.buttonWidth(choice.label)+2 end
        if needed>ui.width-44 then perLine=math.ceil(#choices/2) end
    end
    local line
    for i,a in ipairs(choices) do
        if (i-1)%perLine==0 then
            line=U.construct("HorizontalBox")
            attach(rows,line,i>1 and 2 or 0)
        end
        local stack=U.construct("VerticalBox")
        local slot=U.fill(horizontal(line,stack,i==#choices and 0 or 4))
        pcall(function() slot:SetSize({SizeRule=1,Value=panel.buttonWidth(a.label)}) end)
        local chosen=a.active or (facets and a.id==(ui.state.facet or "all"))
            or (rules and a.id==(ui.state.rulePage or "parents"))
        if chosen then group.active=i end
        attach(stack,button(ui,a.label,function()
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
        end,chosen and "selected" or "tab",a.disabled and not chosen,nil,tabs and 30 or 26,facets and ("facet_"..a.id) or a.id))
    end
end

local function buildRows(ui,parent)
    local s=ui.state
    local rows,total,count=panel.page(s)
    if s.model.facets and not s.model.skillCostFilter then segments(ui,parent,s.model.facets,"facets") end
    local showToggle=s.model.screen=="wanted" and s.model.queryable
    if showToggle then buildFields(ui,parent) end
    local columns=s.model.columns
    local actionWidth
    if columns and s.model.screen=="wanted" then
        actionWidth=0
        for _,row in ipairs(s.model.rows) do
            for _,a in ipairs(row.actions or {}) do
                actionWidth=math.max(actionWidth,panel.buttonWidth(a.label,a.width or 82))
            end
        end
    end
    if columns then
        local heading=U.construct("HorizontalBox")
        attach(parent,heading,3)
        U.pad(U.fill(heading:AddChildToHorizontalBox(label(columns[1].label,13,"hint").w)),13,0,4,0)
        for col=2,#columns do
            horizontal(heading,U.sized(label(columns[col].label,13,"hint",true).w,panel.buttonWidth(columns[col].label,columns[col].width),nil),2)
        end
        if actionWidth and actionWidth>0 then horizontal(heading,U.sized(U.construct("Spacer"),actionWidth,1),3) end
    end
    if not s.model.fitPairs and s.model.filters and #s.model.filters>0 then segments(ui,parent,s.model.filters,"filters") end
    local scroll
    ui.hasPager=total>1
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
    if not s.model.goalSections and not showToggle then buildFields(ui,list) end
    local showParents=s.model.fitPairs and #rows>0 and #rows*60<=((s.pageCapacity or 1)*40)
    local slots=s.pageCapacity or s.model.pageSize or #rows
    if showParents then slots=math.floor(slots*40/60) end
    for i,r in ipairs(rows) do
        pf.row(ui,"row:"..tostring(r.id),scroll)
        local line=U.construct("HorizontalBox")
        local lineSlot=attach(list,line,columns and 2 or 4)
        -- Fill slots share the actual allocated height, including on the
        -- first layout frame and while dragging. An auto-sized stack can
        -- paint and handle clicks *through* the page controls below it.
        if not scroll then U.fill(lineSlot) end
        local name=r.displayLabel or r.label or tostring(r.id)
        if r.selected~=nil then
            local status=roundedPanel(r.selected and "green" or "off",3,2,4)
            local yes,no=tr("已选","Selected"),tr("已排除","Excluded")
            status:SetContent(label(r.selected and yes or no,12,"title",true).w)
            U.vcenter(horizontal(line,U.sized(status,math.max(panel.buttonWidth(yes,53),panel.buttonWidth(no,53)),nil),4))
        end
        local chosen=s.selected==r.id
        local member=r.facets and r.facets.selected
        local rail=U.sized(surface(member and "ok" or (chosen and "accent" or "rail")),3,nil)
        horizontal(line,rail,2)
        local twoLines=showParents and r.parents
        local rowButton=button(ui,name,function() change(ui,function()
            panel.select(s,r)
        end) end,chosen and "rowSelected" or (i%2==1 and "even" or "odd"),r.disabled,nil,columns and 29 or (twoLines and 56 or 34))
        local rowEntry=ui.group.buttons[#ui.group.buttons]
        rowEntry.listItem=true
        if s.model.screen=="goals" or s.model.screen=="quotas" then
            rowEntry.padHint=r.id=="@cleanup" and "cleanup" or {skill=r.id,row=r}
        elseif r.parents then rowEntry.padHint={title=name,text=r.parents}
        elseif s.model.screen~="guide" then rowEntry.padHint={text=name} end
        if chosen then ui.focusRow=rowEntry.w end
        if twoLines then
            local stack=U.construct("VerticalBox")
            local slot=rowEntry.w:SetContent(stack)
            pcall(function() slot:SetHorizontalAlignment(0) end)
            U.pad(stack:AddChildToVerticalBox(rowEntry.label.w),8,0,4,1)
            local context=label(r.parents,12,"hint").w
            pcall(function() context:SetTextOverflowPolicy(1) end)
            U.pad(stack:AddChildToVerticalBox(context),8,0,4,0)
        end
        if s.model.screen=="goals" or s.model.screen=="quotas" then
            hints.bind(ui,rowEntry.latch or rowEntry.w,r.id=="@cleanup" and "cleanup" or {skill=r.id,row=r})
        elseif r.parents and not twoLines then
            hints.bind(ui,rowEntry.latch or rowEntry.w,{title=name,text=r.parents})
        elseif s.model.screen~="guide" and not twoLines and panel.buttonWidth(name)>ui.width*.46 then
            hints.bind(ui,rowEntry.latch or rowEntry.w,{text=name})
        end
        U.fill(horizontal(line,rowButton,4))
        if columns and r.cells then
            -- Put the counts inside the button so the full table row responds
            -- to one hit target and inherits the same hover and pressed states.
            local entry=ui.group.buttons[#ui.group.buttons]
            local strip=U.construct("HorizontalBox")
            local slot=entry.w:SetContent(strip)
            pcall(function() slot:SetHorizontalAlignment(0) end)
            U.pad(U.vcenter(U.fill(strip:AddChildToHorizontalBox(entry.label.w))),8,0,4,0)
            if member and r.rank then
                local marker=roundedPanel("groupSafe",6,1,9)
                marker:SetContent(label(tr("已选择","Selected"),12,"ok",true).w)
                U.vcenter(horizontal(strip,marker,6))
            end
            for j,cell in ipairs(r.cells) do
                local cellLabel=label(tostring(cell.text),14,r.rank and ("rank"..r.rank) or cell.role or "text",true)
                local w=cellLabel.w
                if r.rank=="S" or r.rank=="X" then
                    w=roundedPanel("badge"..r.rank,4,0,9)
                    w:SetContent(cellLabel.w)
                end
                U.vcenter(horizontal(strip,U.sized(w,panel.buttonWidth(columns[j+1].label,columns[j+1].width),nil),2))
            end
        end
        for _,a in ipairs(r.actions or {}) do
            local act=rowAction(ui,a,r.id)
            U.vcenter(horizontal(line,button(ui,a.label or a.id,function()
                s.selected=r.id
                act()
            end,a.id=="removeWanted" and "remove" or
                (a.id=="addWanted" and "primary" or nil),
                a.disabled or a.enabled==false,actionWidth or panel.buttonWidth(a.label or a.id,a.width or 82),columns and 29 or 36,a.id),3))
        end
    end
    if not scroll and #rows>0 and #rows<slots then
        -- Keep the short final page aligned with full pages; leave the unused
        -- part of the list empty rather than stretching one row to fill it.
        local filler=attach(list,U.construct("Spacer"))
        pcall(function() filler:SetSize({SizeRule=1,Value=slots-#rows}) end)
    end
    if #rows==0 and (s.model.rows~=nil or s.model.queryable) then
        attach(list,wrap(label(s.query~="" and tr("没有匹配项","No matches") or (s.model.emptyText or tr("当前没有可选项","No entries available")),15,"hint")))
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
        horizontal(nav,button(ui,previous,function() change(ui,function() panel.turnPage(s,-1) end) end,nil,s.page==1,panel.buttonWidth(previous,78)))
        local p=label((tr("%d / %d 页　共 %d 项","%d / %d   ·   %d results")):format(s.page,total,count),14,"hint",true)
        U.fill(U.vcenter(horizontal(nav,wrap(p))))
        horizontal(nav,button(ui,nextPage,function() change(ui,function() panel.turnPage(s,1) end) end,nil,s.page>=total,panel.buttonWidth(nextPage,78)))
    end
end

local function buildActions(ui,parent)
    pf.row(ui,"footer")
    local actions=ui.state.model.actions or {}
    if #actions==0 then return end
    divider(parent,5)
    local footer=roundedPanel("header",7,4,6)
    attach(parent,footer)
    local rows=U.construct("VerticalBox")
    footer:SetContent(rows)
    local line,occupied
    local maxWidth=ui.width-48
    local ordered={}
    local function priority(a)
        if a.id=="back" or a.discardEdits or a.id=="route" then return 1 end
        if a.id:match("^apply") or a.id=="all" or a.id=="search" or a.id=="resume" or
            a.id=="freshPreview" or a.id=="reserve" then return 3 end
        return 2
    end
    for n=1,3 do
        for _,a in ipairs(actions) do
            if priority(a)==n then ordered[#ordered+1]=a end
        end
    end
    local pushed=false
    for _,a in ipairs(ordered) do
        local title=a.label or a.id
        local width=panel.buttonWidth(title)
        if not line or occupied+width+4>maxWidth then
            line=U.construct("HorizontalBox")
            attach(rows,line,1)
            occupied,pushed=0,false
        end
        local rank=priority(a)
        if rank>1 and not pushed then
            if ui.state.model.saveRules then
                ui.ruleNotice=label("",12,"ok",true)
                U.fill(U.vcenter(horizontal(line,wrap(ui.ruleNotice),6)))
                ruleStatus(ui,os.clock(),false)
            else U.spacer(line) end
            pushed=true
        end
        local role=rank==3 and "primary" or (a.id=="discard" and "danger" or (rank==1 and "quiet" or "button"))
        horizontal(line,button(ui,title,rowAction(ui,a,ui.state.selected),role,
            a.disabled or a.enabled==false,width,30,a.id),4)
        occupied=occupied+width+4
    end
end

local function header(ui,parent,title)
    pf.row(ui,"head")
    local head=U.construct("HorizontalBox")
    attach(parent,head,3)
    local caption=U.construct("VerticalBox")
    U.fill(U.vcenter(horizontal(head,caption,8)))
    attach(caption,wrap(label(title,21,"title")),3)
    local accent=U.construct("HorizontalBox")
    attach(caption,accent)
    horizontal(accent,U.sized(surface("accent"),35,2))
    ui.padLegend=label("",12,"value")
    attach(caption,wrap(ui.padLegend))
    ui.padLegend.w:SetVisibility(U.COLLAPSED)
    local last=ui.state.model.lastBatch
    if ui.state.model.tabs and not ui.state.confirm then
        local help=require("workshop_guide").button()
        horizontal(head,button(ui,help,function() M.openGuide() end,"quiet",false,panel.buttonWidth(help),30,"guide"),7)
    end
    if last and not ui.state.confirm then
        horizontal(head,button(ui,last.label,rowAction(ui,last),last.active and "selected" or "quiet",
            false,panel.buttonWidth(last.label),30,last.id),8)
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
    horizontal(head,button(ui,close,function()
        if ui.state.confirm and ui.state.model.saveRules then return M.backFromConfirmation() end
        ui.state.dispatch(guide and "back" or "close")
    end,"quiet",false,panel.buttonWidth(close)))
end

local function metrics(ui,parent,items)
    local bar=roundedPanel("surface",8,5,5)
    attach(parent,bar,5)
    local line=U.construct("HorizontalBox")
    bar:SetContent(line)
    for i,m in ipairs(items) do
        local value=tostring(m.value)
        local wide=panel.buttonWidth(value,0)>118
        local pair=U.construct(wide and "VerticalBox" or "HorizontalBox")
        U.fill(horizontal(line,pair,i==#items and 0 or 8))
        if m.report then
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

local function details(ui,middle,selected)
    local model=ui.state.model
    if (model.screen=="wanted" or model.screen=="wantedDone") and not model.detail and
        not (selected and (selected.sections or selected.detail or selected.detailActions)) then return end
    local text=selected and (selected.detail or selected.label) or model.detail
    if not selected and not text and not model.detailTitle then return end
    local right=roundedPanel("surface",12,9,7)
    local width=model.screen=="guide" and 590 or (model.screen=="goals" and 330 or (model.queryable and 265 or (model.screen=="preview" and 398 or 334)))
    ui.detailBase=width
    ui.detailBox=U.sized(right,width,nil)
    horizontal(middle,ui.detailBox)
    local contents=U.construct("VerticalBox")
    right:SetContent(contents)
    local title=(selected and selected.heading) or model.detailTitle or (selected and selected.label) or tr("详情","Details")
    local heading=U.construct("HorizontalBox")
    attach(contents,heading,6)
    U.vcenter(horizontal(heading,U.sized(surface("accent"),3,16),7))
    U.fill(U.vcenter(horizontal(heading,wrap(label(title,17,"title")))))
    divider(contents,7)
    if selected and selected.editCopies then buildFields(ui,contents) end
    local scroll=U.construct("ScrollBox")
    ui.detailScroll=scroll
    pf.row(ui,"details")
    U.fill(attach(contents,scroll))
    for _,a in ipairs(selected and selected.detailActions or {}) do
        attach(contents,button(ui,a.label,rowAction(ui,a,selected.id),"primary",a.disabled,nil,32,a.id),2)
    end
    local sections=selected and (model.goalSections and model.goalSections(selected,ui.state.draft.copies) or selected.sections)
    if not sections or #sections==0 then
        scroll:AddChild(wrap(label(tostringDetail(text or ""),15)))
        return
    end
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    local paragraphs={}
    for i,item in ipairs(sections) do
        local role=theme[item.role] and item.role or "value"
        attach(list,wrap(label(item.label,13,role)),1)
        if item.talents and #item.talents>0 then
            for j,part in ipairs(item.talents) do
                local line=wrap(label(part.text,15))
                line:SetVisibility(U.VISIBLE)
                attach(list,line,j==#item.talents and 6 or 1)
                hints.bind(ui,line,{skill=part.skill})
            end
        else
            paragraphs[i]=label(tostringDetail(item.text),15)
            attach(list,wrap(paragraphs[i]),6)
        end
    end
    if model.goalSections and selected and selected.editCopies then
        ui.updateGoal=function()
            for i,item in ipairs(model.goalSections(selected,ui.state.draft.copies)) do
                if paragraphs[i] then U.setText(paragraphs[i],tostringDetail(item.text)) end
            end
        end
    end
end

local function skillChangeColumn(ui,columns,items,key,title,role,gap)
    if #items==0 then return end
    local s,review=ui.state,ui.state.confirm
    local shown={}
    for _,item in ipairs(items) do
        if panel.meetsSkillCost(item.cap,s.reviewMinCost) then shown[#shown+1]=item end
    end
    local card=roundedPanel("surface",10,8,6)
    U.fill(horizontal(columns,card,gap))
    local content=U.construct("VerticalBox")
    card:SetContent(content)
    local heading=U.construct("HorizontalBox")
    attach(content,heading,5)
    U.fill(U.vcenter(horizontal(heading,label(title,16,role).w,6)))
    local count=s.reviewMinCost>0 and (#shown.." / "..#items..tr(" 种"," talents")) or (#items..tr(" 种"," talents"))
    U.vcenter(horizontal(heading,label(count,13,"hint").w))
    divider(content,4)
    local scroll=U.construct("ScrollBox")
    U.fill(attach(content,scroll))
    local list=U.construct("VerticalBox")
    scroll:AddChild(list)
    ui.reviewScrolls[key]=scroll
    for i,item in ipairs(shown) do
        pf.row(ui,"net:"..i,scroll)
        local box=button(ui,item.name,function() change(ui,function()
            if review.offsets then review.offsets.detail=nil end
            review.skill,review.lastSkill=item,item
        end) end,review.lastSkill==item and "rowSelected" or (i%2==1 and "even" or "odd"),false,nil,28,{skill=item.id,row=item,action="skillDetail"})
        local entry=ui.group.buttons[#ui.group.buttons]
        local line=U.construct("HorizontalBox")
        local slot=entry.w:SetContent(line)
        pcall(function() slot:SetHorizontalAlignment(0) end)
        U.pad(U.fill(U.vcenter(line:AddChildToHorizontalBox(entry.label.w))),6,0,4,0)
        U.vcenter(horizontal(line,label(item.count..tr(" 份",""),14,role).w,6))
        attach(list,box,2)
    end
    if #shown==0 then attach(list,wrap(label(tr("此档位没有变化的技能。","No changes at this SP threshold."),14,"hint"))) end
    if review.offsets and review.offsets[key] then
        pcall(function() scroll:SetScrollOffset(review.offsets[key]) end)
    end
end

local function batchReview(ui,box,a)
    -- Leave room for the change ledger and both actions even when a
    -- translation wraps the summary onto several extra lines.
    local summary=U.construct("ScrollBox")
    ui.summaryScroll=summary
    summary:AddChild(wrap(label(a.confirmText,15)))
    local summaryBox=U.construct("SizeBox")
    summaryBox:SetMaxDesiredHeight(math.min(120,ui.height*.24))
    summaryBox:SetContent(summary)
    attach(box,summaryBox,9)
    local s=ui.state
    if a.offspring then
        local tabs=pf.row(ui,"reviewTabs")
        local nav=U.construct("HorizontalBox")
        attach(box,nav,7)
        for _,tab in ipairs({{id="talents",label=tr("技能变化","Talent changes")},{id="offspring",label=tr("子代种族明细","Offspring by species")}}) do
            local selected=(s.confirm.section or "talents")==tab.id
            if selected then tabs.active=#tabs+1 end
            horizontal(nav,button(ui,tab.label,function() change(ui,function()
                s.confirm.section=tab.id
            end) end,selected and "selected" or "tab",false,panel.buttonWidth(tab.label),28,tab.id),4)
        end
        if s.confirm.section=="offspring" then
            local card=roundedPanel("surface",10,8,6)
            U.fill(attach(box,card,10))
            local body=U.construct("VerticalBox")
            card:SetContent(body)
            local heading=U.construct("HorizontalBox")
            attach(body,heading,4)
            U.fill(horizontal(heading,label(tr("预计子代种族","Offspring species"),15,"title").w,6))
            horizontal(heading,label(tr("数量","Count"),14,"hint").w)
            divider(body,4)
            local scroll=U.construct("ScrollBox")
            U.fill(attach(body,scroll))
            ui.reviewScrolls={offspring=scroll}
            local list=U.construct("VerticalBox")
            scroll:AddChild(list)
            local function entry(name,count,new)
                local line=U.construct("HorizontalBox")
                attach(list,line,4)
                U.fill(horizontal(line,wrap(label(name,15)),6))
                if new then horizontal(line,label(tr("新图鉴","New entry"),13,"ok").w,12) end
                horizontal(line,label(tr("%d 只","%d"):format(count),15,"value").w)
            end
            for _,kind in ipairs(a.offspring.kinds) do entry(kind.name,kind.count,kind.new) end
            if a.offspring.unidentified>0 then entry(tr("种族未知","Unknown species"),a.offspring.unidentified) end
            local offsets=s.confirm.offsets
            if offsets and offsets.offspring then pcall(function() scroll:SetScrollOffset(offsets.offspring) end) end
            return
        end
    end
    local changes=a.skillChanges
    if #changes.decreases==0 and #changes.increases==0 then
        local empty=roundedPanel("surface",12,10,6)
        U.fill(attach(box,empty,10))
        empty:SetContent(wrap(label(tr("各技能树的持有份数均无变化。","The number of copies of every talent stays the same."),15,"hint",true)))
        return
    end
    local filters=U.construct("HorizontalBox")
    attach(box,filters,7)
    U.vcenter(horizontal(filters,label(tr("满树所需 SP","SP to master"),14,"hint").w,10))
    pf.row(ui,"reviewCost")
    for _,option in ipairs(panel.costFilters()) do
        horizontal(filters,button(ui,option.label,function() change(ui,function()
            s.reviewMinCost=option.min
            s.confirm.offsets=nil
        end) end,s.reviewMinCost==option.min and "selected" or "tab",false,nil,26,"costFilter"),3)
    end
    U.fill(U.vcenter(horizontal(filters,wrap(label(tr("点击技能查看配对","Select a talent to see its pairs"),13,"hint",true)),4)))
    local columns=U.construct("HorizontalBox")
    U.fill(attach(box,columns,10))
    ui.reviewScrolls={}
    skillChangeColumn(ui,columns,changes.decreases,"decreases",tr("减少","Losses"),"warn",#changes.increases>0 and 8 or 0)
    skillChangeColumn(ui,columns,changes.increases,"increases",tr("新增","Gains"),"ok",0)
end

local function reviewSkill(ui,box,item)
    header(ui,box,item.name..tr(" · 配对明细"," · Pairs"))
    local net=item.added-item.removed
    local stats,occupied
    local function stat(text,size,role)
        local width=panel.buttonWidth(text,0)
        if not stats or occupied+width>ui.width-40 then
            stats=U.construct("HorizontalBox"); attach(box,stats,4); occupied=0
        end
        horizontal(stats,label(text,size,role).w,14)
        occupied=occupied+width
    end
    stat(tr("增加 ","Gained ")..item.added..tr(" 份",""),15,"ok")
    stat(tr("减少 ","Lost ")..item.removed..tr(" 份",""),15,"warn")
    stat((net>0 and tr("净增 ","Net gain ") or tr("净减 ","Net loss "))..math.abs(net)..tr(" 份",""),15,"value")
    if item.stockBefore and item.stockAfter then
        stat((tr("持有 %d → %d 份","Owned: %d → %d")):format(item.stockBefore,item.stockAfter),14,"hint")
    end
    if item.cap then stat(tr("满树 ","Mastery: ")..item.cap.." SP",14,"hint") end
    local scroll=U.construct("ScrollBox")
    U.fill(attach(box,scroll,8))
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
                    attach(list,label(sign>0 and tr("增加的配对","Pairs adding copies") or tr("减少的配对","Pairs losing copies"),14,role).w,4)
                    hasHeading=true
                end
                local card=roundedPanel("surface",10,7,5)
                attach(list,card,5)
                local body=U.construct("VerticalBox")
                card:SetContent(body)
                local top=U.construct("HorizontalBox")
                attach(body,top,2)
                U.fill(U.vcenter(horizontal(top,wrap(label((tr("第 %d 对　%s","Pair %d   %s")):format(pair.pairIndex,pair.child),16,"title")),8)))
                U.vcenter(horizontal(top,label((tr("%+d 份","%+d")):format(pair.delta),15,role).w,12))
                local exclude=tr("排除此对","Exclude pair")
                pf.row(ui,"exclude:"..pair.pairIndex,scroll)
                horizontal(top,button(ui,exclude,function() change(ui,function()
                    panel.excludeReviewPair(ui.state,pair.pairId)
                end) end,"quiet",false,panel.buttonWidth(exclude,90),28,"excludePair"))
                attach(body,wrap(label(tr("亲本　","Parents: ")..pair.parents,14)),2)
                attach(body,wrap(label(pair.reason,14,role)),2)
                attach(body,wrap(label(tr("子代继承　","Inherited: ")..pair.inherited,14,"hint")))
            end
        end
    end
    local offsets=ui.state.confirm.offsets
    if offsets and offsets.detail then pcall(function() scroll:SetScrollOffset(offsets.detail) end) end
    local controls=U.construct("HorizontalBox")
    attach(box,controls)
    U.spacer(controls)
    local back=tr("返回变化汇总","Back to totals")
    pf.row(ui,"totals")
    horizontal(controls,button(ui,back,function() change(ui,function()
        ui.state.confirm.skill=nil
    end) end,"primary",false,panel.buttonWidth(back,128),nil,"backToTotals"))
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
            attach(stack,wrap(label(section.label,14,role)),4)
        end
        if section.text and section.text~="" then attach(stack,wrap(label(tostringDetail(section.text),15))) end
    end
end

-- One modal owner for the whole workshop. Replacing the list with a dedicated
-- pool view avoids sending clicks to an underlying Add/Remove button.
local function goalPool(ui,box)
    local s=ui.state
    local pool=s.model.pool
    local top=U.construct("HorizontalBox")
    attach(box,top,10)
    pf.row(ui,"poolBack")
    U.fill(U.vcenter(horizontal(top,label(tr("目标池 %d/8","Goal pool %d/8"):format(#pool),21,"title").w)))
    local back=tr("返回列表","Back to list")
    horizontal(top,button(ui,back,function() change(ui,function() s.poolOpen=nil end) end,"primary",false,panel.buttonWidth(back,125),32,"poolBack"))
    attach(box,wrap(label(tr("目标没有先后顺序。移除只会腾出名额，不会影响牧场里的怪物。","All goals have equal priority. Removing a goal frees a slot and leaves your monsters untouched."),14,"hint")),12)
    local remove=tr("移除目标","Remove goal")
    for i=1,8,2 do
        local line=U.construct("HorizontalBox")
        U.fill(attach(box,line,8))
        local first,second=pool[i],pool[i+1]
        pf.row(ui,"pool:"..(first and first.id or tostring(i)).."/"..(second and second.id or ""))
        for j=i,i+1 do
            local item=pool[j]
            local card=roundedPanel(item and (item.done and "groupSafe" or "groupTitle") or "surface",11,4,12)
            U.fill(horizontal(line,card,j==i and 8 or 0))
            local row=U.construct("HorizontalBox")
            card:SetContent(row)
            if item then
                if item.rank=="S" or item.rank=="X" then
                    local badge=roundedPanel("badge"..item.rank,5,3,10)
                    badge:SetContent(label(item.rank,14,"rank"..item.rank,true).w)
                    U.vcenter(horizontal(row,U.sized(badge,31,nil),8))
                end
                local group=U.construct("VerticalBox")
                U.fill(U.vcenter(horizontal(row,group,5)))
                local title=label(item.label,14,"title")
                pcall(function() title.w:SetTextOverflowPolicy(1) end)
                attach(group,title.w,3)
                local status=item.done and tr("已完成","Completed") or tr("未获得","Uncollected")
                attach(group,label(status,12,item.done and "ok" or "value").w)
                local a={id="removeWanted",label=remove}
                U.vcenter(horizontal(row,button(ui,remove,rowAction(ui,a,item.id),"remove",false,
                    panel.buttonWidth(remove,83),30,{title=item.label,text=status})))
            else
                U.fill(U.vcenter(horizontal(row,label(tr("空位","Empty slot"),14,"hint",true).w)))
            end
        end
    end
end

local function buildContents(ui,box)
    local s,model=ui.state,ui.state.model
    if s.poolOpen and model.pool then return goalPool(ui,box) end
    if s.confirm then
        local a=s.confirm.action
        if s.confirm.skill then return reviewSkill(ui,box,s.confirm.skill) end
        header(ui,box,a.confirmTitle or tr("确认消耗亲本","Confirm synthesis"))
        if a.skillChanges then batchReview(ui,box,a)
        else
            attach(box,wrap(label(a.label or "",17,"value")),8)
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
        horizontal(controls,button(ui,back,function() change(ui,function() panel.confirm(s,false) end) end,"button",false,panel.buttonWidth(back,105)),8)
        horizontal(controls,button(ui,accept,function()
            change(ui,function() panel.confirm(s,true) end)
        end,a.confirmRole or "danger",false,panel.buttonWidth(accept),nil,a.skillChanges and "confirmBatch" or a.id))
        return
    end
    local workspace=model.tabs and (model.screen=="preview" or model.screen=="settings" or model.screen=="status"
        or model.screen=="recovery" or model.screen=="goals" or model.screen=="quotas" or model.screen=="wanted")
    header(ui,box,workspace and tr("合成助手","Synthesis Assist") or (model.title or tr("合成助手","Synthesis Assist")))
    if model.tabs and #model.tabs>0 then segments(ui,box,model.tabs,"tabs") end
    if model.subtabs then segments(ui,box,model.subtabs,"subtabs") end
    if model.rulePages then segments(ui,box,model.rulePages,"rules") end
    if model.metrics and #model.metrics>0 then metrics(ui,box,model.metrics) end
    if model.sections or model.screen=="recovery" then
        local sections={}
        if model.description and model.description~="" then
            sections[1]={label=model.title,text=model.description,role="value"}
        end
        for _,item in ipairs(model.sections or {}) do sections[#sections+1]=item end
        reportBody(ui,box,sections)
        buildActions(ui,box)
        return
    end
    if model.queryable and model.description and model.description~="" then
        -- Keep a page usable at the smallest size. The spoiler warning on
        -- the disabled page and the enable confirmation are never collapsed.
        if ui.height>=510 then attach(box,wrap(label(tostringDetail(model.description),13,"hint")),5) end
    elseif model.description and model.description~="" then
        local scroll=U.construct("ScrollBox")
        scroll:AddChild(wrap(label(tostringDetail(model.description),14,"hint")))
        local limit=U.construct("SizeBox")
        limit:SetMaxDesiredHeight(96)
        limit:SetContent(scroll)
        attach(box,limit,7)
    end
    if model.queryable then buildSearch(ui,box) end
    if model.skillCostFilter and model.facets then segments(ui,box,model.facets,"facets") end
    if model.fitPairs and model.filters then segments(ui,box,model.filters,"filters") end
    local middle=U.construct("HorizontalBox")
    ui.listMiddle=middle
    U.fill(attach(box,middle,8))
    local left=U.construct("VerticalBox")
    U.fill(horizontal(middle,left,8))
    buildRows(ui,left)
    details(ui,middle,panel.selected(s))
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
    if ui.detailBox and (not ui.layout or ui.layout.width~=r.width) then
        local base=panel.size(ui.state)
        local ratio=ui.state.model.screen=="guide" and 1 or .5
        ui.detailBox:SetWidthOverride(math.floor(ui.detailBase+(r.width-base)*ratio))
    end
    ui.layout,ui.width,ui.height=r,r.width,r.height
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
    local lines=U.construct("VerticalBox")
    local title,body=label("",14,"value"),label("",13,"text")
    attach(lines,wrap(title),3)
    attach(lines,wrap(body))
    background:SetContent(lines)
    local root=U.sized(background,320,nil)
    root:SetVisibility(U.COLLAPSED)
    local slot=ui.widget.WidgetTree.RootWidget:AddChildToCanvas(root)
    slot:SetAutoSize(true)
    slot:SetAnchors({Minimum={X=0,Y=0},Maximum={X=0,Y=0}})
    slot:SetAlignment({X=0,Y=0})
    return {root=root,slot=slot,title=title,body=body}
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
    U.setText(c.title,card.title or "")
    c.title.w:SetVisibility(card.title and U.HIT_TEST_INVISIBLE or U.COLLAPSED)
    U.setText(c.body,card.text)
    for _,t in ipairs({c.title,c.body}) do pcall(function() t.w:SetWrapTextAt(width-26) end) end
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
        local body=roundedPanel("panel",16,12,19)
        ui.listOuter=body
        skin.frame(ui.pc,body)
        local box=U.construct("VerticalBox")
        body:SetContent(box)
        local rect=windowLayout(ui)
        ui.width,ui.height=rect.width,rect.height
        panel.fitRows(ui.state,ui.height,ui.width)
        buildContents(ui,box)
        pf.bind(ui,previous)
        local content
        -- Only one blur pass for the window. Engines without the rounded
        -- background blur API keep the same legible, tinted panel.
        local okBlur,blur=pcall(function()
            local b=U.construct("BackgroundBlur")
            b:SetBlurStrength(3)
            b:SetCornerRadius({X=19,Y=19,Z=19,W=19})
            b:SetContent(body)
            return b
        end)
        content=U.sized(okBlur and blur or body,ui.width,ui.height)
        ui.content=content
        if reuse then
            ui.scale,ui.slot,ui.shield=previous.scale,previous.slot,previous.shield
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
        end
        if ui.state.model.screen~="guide" then
            for _,handle in ipairs(ui.handles) do
                hints.bind(ui,handle.w,{text=tr("拖动边框调整大小","Drag a border or corner to resize")})
            end
        end
        if reuse then
            pcall(hideHint,previous)
            ui.card=previous.card
        end
        -- Keep the viewport and its input shield attached while the new page is built.
        placeWindow(ui,rect)
        ui.scale:SetContent(content)
        if not reuse then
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
        elseif not reuse then remove(w) end
        error(err)
    end
    ui.widget=w
end

local function present(pc,state,queryText)
    local previous=active
    local ui={pc=pc,state=state,queryText=queryText,group=U.newGroup(),edits={}}
    ui.keyLabels=locale.keys("F5/F6")
    if state.model.lastBatch and state.model.lastBatch.id=="recovery" then
        state.model.lastBatch.label=locale.lastBatchLabel()
    end
    local outgoing=previous or progress
    inheritPress(outgoing,ui)
    render(ui,previous)
    M.dismissProgress()
    local interactive=state.model.screen~="status"
    local ok,err=pcall(takeInput,pc,ui.widget,ui.shield,interactive and requestedParentRoot or nil)
    if not ok then
        if not previous or previous.widget~=ui.widget then remove(ui.widget) end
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
        pcall(paintPad,ui,true)
    end
    closedWhilePressed=false
    return ui
end

draw=function(ui) return present(ui.pc,ui.state,ui.queryText) end

local function reflow(ui,rect,finish)
    local capacity=ui.state.pageCapacity or ui.state.model.pageSize or 8
    placeWindow(ui,rect)
    panel.fitRows(ui.state,rect.height,rect.width)
    if finish or capacity~=(ui.state.pageCapacity or ui.state.model.pageSize or 8) then
        capture(ui)
        draw(ui)
    end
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
            reflow(ui,windowLayout(ui))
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
        present(pc,state,old and old.state.key==state.key and old.queryText or nil)
    end)
    return ok,err
end

-- Keep the original draft and selection intact without retaining a second
-- live widget tree. No command from the guide reaches the synthesis driver.
function M.openGuide(report)
    local ui=active
    if not ui or ui.state.poolOpen or ui.state.confirm or not ui.state.model.tabs then return false end
    capture(ui)
    if not ruleStatus(ui,os.clock(),true) then return false end
    local source,query=ui.state,ui.queryText
    local origin=source.rulePage=="priorities" and "settings" or source.model.screen
    local guide=report or require("workshop_guide").model(origin)
    local state
    state=panel.bind(nil,guide,function(id)
        if id=="back" and active and active.state==state then present(active.pc,source,query) end
    end)
    present(ui.pc,state)
    return true
end

function M.guideKey(key,back)
    local ui=active
    if ui and ui.state.poolOpen then
        if back then change(ui,function() ui.state.poolOpen=nil end) end
        return true
    end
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
    else editPriority(ui,action) end
    return true
end

function M.navigate(action)
    local ui=active
    if not ui or (action~="up" and action~="down" and action~="page") then return false end
    local screen=ui.state.model.screen
    if (screen=="route" or screen=="recovery" or screen=="eligibility") and ui.reportScroll then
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
    if screen~="preview" and screen~="guide" and screen~="goals" and screen~="quotas" and screen~="locks" and screen~="route" and screen~="wanted" then return false end
    if ui.state.confirm or M.typing() then return true end
    local row=panel.navigate(ui.state,action)
    if row then change(ui,function() ui.state.followSelection=true; panel.select(ui.state,row) end) end
    return true
end

function M.acceptTarget()
    local ui=active
    if not ui or ui.state.model.screen~="goals" then return false end
    if ui.state.confirm then return true end
    local row=panel.selected(ui.state)
    for _,a in ipairs(row and (row.detailActions or row.actions) or {}) do
        if a.id=="target" or a.id=="cleanup" then rowAction(ui,a,row.id)(); break end
    end
    return true
end

function M.reviewRelease()
    local ui=active
    if not ui or ui.state.confirm or M.typing() then return false end
    local s=ui.state
    local row=panel.selected(s)
    local list=s.model.screen=="locks" and row and row.detailActions or s.model.actions
    for _,a in ipairs(list or {}) do
        if a.destructive and ((s.model.screen=="locks" and a.id=="unlock") or
            (s.model.screen=="route" and a.id=="unreserve")) then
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

function M.adjustGoalCopies(delta)
    local ui=active
    if not ui or ui.state.model.screen~="goals" then return false end
    local number=ui.numbers and ui.numbers.copies
    if not ui.state.confirm and number then number.adjust(delta) end
    return true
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
    if M.hasModal() or mouseDown(pc) then return false end
    -- A left-button release on the game must not double as a preview click.
    -- The native pointer reports -1 when another window has foreground.
    local pressed=padDevice.pointer and padDevice.pointer()
    return pressed==nil or pressed==0
end
function M.inputRestored() return not modal and not input.pending() end
function M.canConfirm(pc)
    local w=active and active.widget or widget
    return modal~=nil and modal.widget==w and sameController(pc,modal.pc) and U.valid(w)
        and U.isTrue(function() return w:IsInViewport() and w:IsVisible() end)
end

-- Keep controller navigation separate from Slate focus. Only text entry
-- transfers real keyboard focus away from the full-screen input shield.
local gold=srgb(255,215,126)
local function paintItem(ui,b,on)
    if not b then return end
    if b.outline then
        b.outline:SetBrushColor(on and ((ui.padNumber or ui.padEdit) and theme.ok or gold) or theme.rule)
    elseif b.edit then
        pcall(function()
            local style=b.w.WidgetStyle
            style.BackgroundImageNormal.TintColor={SpecifiedColor=on and theme.selected or theme.input,ColorUseRule=0}
            b.w:SetStyle(style)
        end)
    elseif on then
        if b.textured then skin.button(ui.pc,b.w,"button","hovered") end
        b.w:SetBackgroundColor(b.padRole=="danger" and srgb(170,57,43) or srgb(157,152,109))
        textColor(b.label,gold)
    else buttonFace(ui.pc,b,b.padRole) end
end

paintPad=function(ui,on)
    if not ui or not ui.nav then return end
    local n=ui.nav
    local focus=on and n.focus or nil
    if ui.padPainted~=focus then paintItem(ui,ui.padPainted,false) end
    if on and not ui.padActive then ui.padX,ui.padY=pointer(ui) end
    ui.padActive,ui.padPainted=on,focus
    if focus then
        paintItem(ui,focus,true)
        if focus.padScroll then pcall(function()
            focus.padScroll:ScrollWidgetIntoView(focus.w,false,0,5)
        end) end
    end
    if ui.padLegend then
        local mode=ui.padNumber and "number" or ui.padEdit and "edit" or
            ui.state.confirm and "review" or ui.state.model.screen
        if on then U.setText(ui.padLegend,padCopy.legend(mode)) end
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
    if not ui or not ui.nav or ui.drag or ui.group.waitForRelease or not M.canConfirm(ui.pc)
        or mouseDown(ui.pc) then return end
    if U.isTrue(function() return ui.shield:HasUserFocus(ui.pc) end) or
        U.isTrue(function() return ui.widget:HasUserFocusedDescendants(ui.pc) end) or
        U.isTrue(function() return ui.widget:HasUserFocus(ui.pc) end) then return ui end
end

-- Leave the native parent screen frozen underneath both menus. The Hub
-- releases its own UI-only mode on close, so reclaim our shield only then.
function M.modalLostFocus()
    return modal and not U.isTrue(function()
        return modal.widget:HasUserFocus(modal.pc) or modal.widget:HasUserFocusedDescendants(modal.pc)
    end)
end

function M.coverForHub(covered)
    if not modal or not U.valid(modal.pc) or not U.valid(modal.widget)
        or not modal.widget:IsInViewport() then return false end
    if covered then
        modal.hubCovered=true
        M.resetPad()
        if active then
            hideHint(active)
            active.drag=nil
            panel.cancelPointer(active.group)
            active.group.waitForRelease=true
            for _,b in ipairs(active.group.buttons) do
                b.armed,b.pressed,b.repeated=false,false,false
            end
        end
        modal.widget:SetVisibility(U.COLLAPSED)
    elseif modal.hubCovered then
        modal.hubCovered=nil
        if active and active.group.waitForRelease and padDevice.pointer and padDevice.pointer()==0 then
            -- Drain Hub-era events before making the panel clickable again.
            panel.release(active.group,U.isTrue,os.clock(),nil,0)
        end
        modal.widget:SetVisibility(U.VISIBLE)
        claimCursor(modal,modal.focus)
        modal.focus:SetUserFocus(modal.pc)
        modal.pc.bShowMouseCursor=true
        if active and active.keyLabels~=locale.keys("F5/F6") then
            capture(active)
            if active.state.model.screen=="guide" then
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
    if b and b.padRow.key=="head" and ui.summaryScroll then scroll=ui.summaryScroll end
    if not scroll then return end
    local offset=math.max(0,scroll:GetScrollOffset()+delta)
    local ok,last=pcall(function() return scroll:GetScrollOffsetOfEnd() end)
    if ok and type(last)=="number" then offset=math.min(offset,last) end
    scroll:SetScrollOffset(offset)
end

function M.handlePad(event,pad)
    local ui=M.padOwner()
    if not ui then return true end
    panel.cancelPointer(ui.group)
    local n=ui.nav
    local b=n.focus
    local tip=ui.padTip
    hideHint(ui)
    ui.padTip=nil
    if not ui.padActive then
        paintPad(ui,true)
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
    if event=="back" then return M.backFromConfirmation() or M.guideKey(nil,true) end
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
            paintPad(ui,true)
            if dest.listItem then action=dest end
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
local function progressStrip(pc,title,stopFn,meter)
    requestedParentRoot=nil
    local passive=not stopFn
    if progress and progress.passive==passive and sameController(progress.pc,pc) and U.valid(progress.widget) then
        U.setText(progress.label,title)
        if passive then progress.fill:SetWidthOverride(math.max(1,math.floor(336*(meter and meter.fraction or 1)))) end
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
                strip.fill=U.sized(surface("accent"),math.max(1,math.floor(336*(meter and meter.fraction or 1))),4)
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

local function fitPairList(ui)
    local state=ui.state
    if not ui.listViewport or state.confirm or state.poolOpen or state.measuredList or
        ui.finishedMeasure or ui.group.waitForRelease or ui.drag then return end
    ui.layoutTicks=(ui.layoutTicks or 0)+1
    if ui.layoutTicks<3 then return end
    if mouseDown(ui.pc) or panel.hasPress(ui.group,U.isTrue) then return end
    local ok,cached=pcall(function()
        local slate=U.obj("/Script/UMG.Default__SlateBlueprintLibrary")
        return slate:GetLocalSize(ui.listViewport:GetCachedGeometry()).Y
    end)
    local sized,outer,middle,left,list=pcall(function()
        return ui.listOuter:GetDesiredSize().Y,ui.listMiddle:GetDesiredSize().Y,
            ui.listColumn:GetDesiredSize().Y,ui.listViewport:GetDesiredSize().Y
    end)
    local available=panel.listSpace(ui.height,ok and cached,sized and outer,middle,left,list)
    ui.finishedMeasure=ui.layoutTicks>=6
    if available and panel.measurePairs(state,ui.height,ui.width,available,ui.hasPager) then
        state.followSelection=true
        draw(ui)
    end
end

function M.tick()
    if input.pending() then input.retry() end
    if modal and (not U.valid(modal.pc) or not M.canConfirm(modal.pc)) then M.close(); return false end
    local ui=active or progress
    if not ui then return end
    if not U.valid(ui.widget) or not U.valid(ui.pc) then M.close(); return end
    if ui.passive then return end
    if ui==active then
        if ui.padActive then
            local x,y=pointer(ui)
            if mouseDown(ui.pc) or (x and y and ui.padX and ui.padY and
                (math.abs(x-ui.padX)>6 or math.abs(y-ui.padY)>6)) then M.resetPad() end
        end
        if handleDrag(ui) then panel.cancelPointer(ui.group); pcall(hideHint,ui); return end
    end
    local now=os.clock()
    if ui.numbers then for _,number in pairs(ui.numbers) do number.tick(now) end end
    if ui==active and not ui.state.confirm then ruleStatus(ui,now,false) end
    -- Consume a pending click before measurement can replace its widget.
    local held=ui.group.waitForRelease and function() return mouseDown(ui.pc) end
    local physical=ui==active and padDevice.pointer and padDevice.pointer() or nil
    local fn=panel.release(ui.group,U.isTrue,now,held,physical)
    if fn then
        if ui.padActive then M.resetPad() end
        pcall(hideHint,ui)
        fn()
        return
    end
    if ui==active then
        fitPairList(ui)
        if active~=ui then return end
        ui.resizeTicks=(ui.resizeTicks or 0)+1
        if ui.resizeTicks>=40 then
            if panel.hasPress(ui.group,U.isTrue) then return end
            ui.resizeTicks=0
            local rect=windowLayout(ui)
            reflow(ui,rect,rect.width~=ui.width)
            if active~=ui then return end
        end
    end
    if ui==active and not ui.padActive and hintsEnabled and not ui.hintFailed then
        local ok,why=pcall(tickHint,ui,now)
        if not ok then
            ui.hintFailed=true
            pcall(hideHint,ui)
            fontWarning("hint","Hover hints unavailable: "..tostring(why))
        end
    end
end
return M
