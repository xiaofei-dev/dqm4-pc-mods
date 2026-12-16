-- One passive card per window. No hover action dispatches a command.
local M={}
local actions=require("hover_actions")
local copy=require("hover_copy")
local delay=.52

function M.bind(ui,widget,source)
    if not widget or not source then return end
    local spots=ui.hintTargets or {}
    ui.hintTargets=spots
    spots[#spots+1]={w=widget,source=source}
end

function M.resolve(model,source)
    if type(source)=="string" then
        local body=actions.action(source,model.screen)
        if body and body~="" then return {text=body} end
        return
    end
    if source.skill and model.hintData then
        local d=model.hintData
        if not d.context then d.context=copy.prepare(d.db,d.index,d.stock,d.policy) end
        local card=copy.skill(d.db,source.skill,d.context,source.row)
        if card then return card end
    end
    if source.action then
        local body=actions.action(source.action,model.screen)
        if body and body~="" then return {text=body,title=source.title} end
    end
    if source.text and source.text~="" then return source end
end

-- Resting over empty space must not disable hints indefinitely. Check only
-- scroll offsets while idle, never the complete widget list on every tick.
local function offset(scroll) return scroll:GetScrollOffset() end
local function changed(h,scroll)
    if not scroll then return false end
    local ok,value=pcall(offset,scroll)
    if not ok or type(value)~="number" then return false end
    local prior=h[scroll]
    h[scroll]=value
    return prior~=nil and math.abs(prior-value)>.01
end
local function trackScroll(ui,h,now)
    h.sample=now
    local moved=changed(h,ui.listScroll)
    moved=changed(h,ui.reportScroll or ui.detailScroll) or moved
    moved=changed(h,ui.summaryScroll) or moved
    if ui.reviewScrolls then
        for _,scroll in pairs(ui.reviewScrolls) do
            if scroll~=ui.summaryScroll then moved=changed(h,scroll) or moved end
        end
    end
    if moved then h.start,h.idle=now,nil end
end

-- Hover tests are done once after the pointer rests, then only for the
-- current target. A scroll under a stationary pointer restarts the delay.
function M.tick(ui,now,x,y,blocked,hovered)
    local h=ui.hintState
    if blocked or not x or not y or x~=x or y~=y or not ui.hintTargets then
        ui.hintState=nil
        if h and h.target then return "hide" end
        return
    end
    if not h or math.abs(h.x-x)>4 or math.abs(h.y-y)>4 or now<h.start then
        ui.hintState={start=now,x=x,y=y}
        if h and h.target then return "hide" end
        return
    end
    if h.target then
        if not hovered(h.target.w) then
            ui.hintState={start=now,x=x,y=y}
            return "hide"
        end
        return
    end
    if h.idle and now-h.sample>=.1 then trackScroll(ui,h,now) end
    if now-h.start<delay or h.idle then return end
    for i=#ui.hintTargets,1,-1 do
        local t=ui.hintTargets[i]
        if hovered(t.w) then
            local hint=M.resolve(ui.state.model,t.source)
            if hint then
                h.target=t
                return "show",hint
            end
        end
    end
    trackScroll(ui,h,now)
    h.idle=now-h.start>=delay
end

-- The pointer and viewport use UMG units. Keep a horizontal gap to protect
-- the hovered label and place the card on the roomier side near an edge.
function M.place(x,y,vw,vh,width,height,unit)
    local gap,pad=18*unit,8*unit
    local right=x+gap+width<=vw-pad
    local px=right and x+gap or x-width-gap
    local py=y+gap
    if py+height>vh-pad then py=y-height-gap end
    return math.max(pad,math.min(px,vw-pad-width)),math.max(pad,math.min(py,vh-pad-height))
end
return M
