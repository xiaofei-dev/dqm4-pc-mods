-- A passive child of the area map. Never opens a viewport window or captures input.
local locale=require("ui_locale")
local t=locale.t
local M={}
local state, bound, lastError
local PASSIVE, COLLAPSED=3,1

local function valid(w) return w and w:IsValid() end
local function caption(mode,counts)
    local name
    if mode=="medals" or mode=="highlight" then
        name=mode=="highlight" and t("徽章特殊显示","Medal highlights") or t("小徽章", "Mini medals")
        if counts then
            local line=t("确定 %d   ? 待确认 %d   本轮未出 %d   已搜 %d",
                "Confirmed %d   ? Pending %d   Other rolls %d   Searched %d")
            name=name.."  ·  "..line:format(counts.confirmed,counts.pending,counts.other,counts.taken)
            if (counts.encounters or 0)>0 then
                name=name.."  ·  ! "..t("拟态箱 %d","Mimic chests %d"):format(counts.encounters)
            end
            if counts.missing>0 then
                name=name.."  ·  "..t("未定位 %d","Unplaced %d"):format(counts.missing)
            end
        end
    elseif mode=="chests" then name=t("宝箱和木箱", "All chests")
    elseif mode=="gather" then name=t("采集点", "Gathering spots")
    elseif mode=="containers" then name=t("可搜查物品", "Searchable objects")
    else name=t("当前设置", "My settings") end
    return t("筛选", "Filter").."  ·  "..name
end

-- Counts may be updated in place. Cache only the values that affect this
-- session's text. Never skip the host check, even with a matching caption.
local summaryFields={"confirmed","pending","other","taken","encounters","missing"}
local function sameSummary(snapshot,counts)
    if not snapshot or not counts then return snapshot==counts end
    for i=1,#summaryFields do
        local key=summaryFields[i]
        if snapshot[key]~=counts[key] then return false end
    end
    return true
end

local function sessionCaption(s,mode,counts)
    if mode~="medals" and mode~="highlight" then counts=nil end
    local language=locale.current()
    local last=s.caption
    if last and last.mode==mode and last.language==language and sameSummary(last.summary,counts) then
        return last.text
    end
    last={mode=mode,language=language,text=caption(mode,counts)}
    if counts then
        last.summary={}
        for i=1,#summaryFields do
            local key=summaryFields[i]
            last.summary[key]=counts[key]
        end
    end
    s.caption=last
    return last.text
end

local function report(err)
    local msg=tostring(err)
    if lastError~=msg then
        print("[MinimapExplorer] Area filter: "..msg.."\n")
        lastError=msg
    end
end

local function detach(s)
    local chip=s.chip
    s.chip,s.label,s.text,s.host=nil,nil,nil,nil
    if chip then
        pcall(function() if valid(chip) then chip:SetVisibility(COLLAPSED) end end)
        pcall(function() if valid(chip) then chip:RemoveFromParent() end end)
    end
end

function M.reset()
    local old=state
    state=nil
    if old then detach(old) end
end

function M.bind(callback)
    if bound or type(callback)~="function" or not Key or not Key.F7
        or not RegisterKeyBind or not ExecuteInGameThread then return false end
    local ok,result=pcall(RegisterKeyBind,Key.F7,function()
        -- No UObject access on the input thread. Ignore a queued key if the
        -- map closed or a different menu took its place before dispatch.
        local session=state
        if not session then return end
        ExecuteInGameThread(function()
            if session~=state then return end
            local accepted,err=pcall(function()
                if valid(session.widget) and session.widget:IsVisible() then callback() end
            end)
            if not accepted then report(err) end
        end)
    end)
    bound=ok and result~=false
    if not ok then report(result) end
    return bound
end

-- The marker canvas can pan and zoom. Stay on the stationary viewport of
-- the map, inside its own widget tree, even when the selected floor changes.
local function host(menu)
    local node=menu._map_range
    if not valid(node) and valid(menu._map_image_canvas) then
        node=menu._map_image_canvas:GetParent()
    end
    local canvas=StaticFindObject("/Script/UMG.CanvasPanel")
    if not valid(canvas) then return end
    for _=1,12 do
        if not valid(node) or not node:IsVisible() then return end
        if node:IsA(canvas) then return node end
        node=node:GetParent()
    end
end

local function create(tree,name)
    local class=StaticFindObject("/Script/UMG."..name)
    assert(valid(class),"missing UMG "..name)
    local w=StaticConstructObject(class,tree)
    assert(valid(w),"could not create "..name)
    w:SetVisibility(PASSIVE)
    return w
end

local function label(tree,text,color)
    local w=create(tree,"TextBlock")
    w:SetText(FText(text))
    w:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0})
    -- Preserve the composite font and fallback faces chosen by the game.
    local font=w.Font
    font.Size=14
    w:SetFont(font)
    return w
end

local function attach(s,text)
    local panel=host(s.widget)
    if not panel then return end
    local tree=panel:GetOuter()
    if not valid(tree) then return end
    local chip=create(tree,"Border")
    s.chip=chip
    chip:SetBrushColor({R=.018,G=.029,B=.042,A=.86})
    chip:SetPadding({Left=4,Top=4,Right=12,Bottom=4})
    local row=create(tree,"HorizontalBox")
    chip:SetContent(row)
    local key=create(tree,"Border")
    key:SetBrushColor({R=.98,G=.74,B=.27,A=1})
    key:SetPadding({Left=8,Top=2,Right=8,Bottom=2})
    key:SetContent(label(tree,"F7",{R=.04,G=.025,B=.01,A=1}))
    row:AddChildToHorizontalBox(key)
    s.label=label(tree,text,{R=1,G=.98,B=.91,A=1})
    local cell=row:AddChildToHorizontalBox(s.label)
    cell:SetVerticalAlignment(2)
    cell:SetPadding({Left=10,Top=0,Right=0,Bottom=0})
    local slot=panel:AddChildToCanvas(chip)
    assert(valid(slot),"could not attach area filter")
    slot:SetAutoSize(true)
    slot:SetPosition({X=22,Y=20})
    slot:SetZOrder(12000)
    s.host,s.text=panel:GetAddress(),text
end

local function draw(context,mode,counts)
    local widget=context and context.widget
    if not valid(widget) or not widget:IsVisible() then M.reset(); return end
    local id=widget:GetAddress()
    local range=widget._map_range
    local source=valid(range) and range:GetAddress() or nil
    if not state or state.id~=id or state.source~=source then
        M.reset()
        state={widget=widget,id=id,source=source,retry=0}
    end
    local s=state
    if s.retry>0 then s.retry=s.retry-1; return end
    local text=sessionCaption(s,mode,counts)
    if valid(s.chip) and valid(s.label) then
        local parent=s.chip:GetParent()
        if valid(parent) and parent:GetAddress()==s.host then
            if text~=s.text then s.label:SetText(FText(text)); s.text=text end
            return
        end
    end
    detach(s)
    attach(s,text)
    if not s.chip then s.retry=10 end
end

function M.draw(context,mode,counts)
    if not bound then return end
    local ok,err=pcall(draw,context,mode,counts)
    if not ok then
        if state then detach(state); state.retry=20 end
        report(err)
    end
end

return M
