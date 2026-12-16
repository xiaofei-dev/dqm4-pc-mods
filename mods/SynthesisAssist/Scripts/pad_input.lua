-- XInput sampling is optional. Only a complete gesture on one focused
-- controller and in one UI mode can issue an action. No input is injected.
local M,Pad={},{}
Pad.__index=Pad

local directions={[0x1]="up",[0x2]="down",[0x4]="left",[0x8]="right"}
local buttons={
    [0x1000]="accept",[0x2000]="back",[0x4000]="toggle",[0x8000]="hint",
    [0x10]="review",[0x20]="guide",[0x100]="prevTab",[0x200]="nextTab",
}
local L3=0x40
local stickPress,stickRelease=16000,9500
local triggerPress,triggerRelease=110,45
local firstRepeat,repeatDelay=340,95
local maxGap,bounce=420,70
local openHold,maxCancelHold=1000,1200

local function loadAdapter()
    local file=package.searchpath("pad_input",package.path)
    if not file then return end
    local path=file:gsub("[^/\\]+$","synthesis_pad.dll")
    local open=package.loadlib(path,"luaopen_synthesis_pad")
    if type(open)~="function" then return end
    local api=open()
    if type(api)=="table" and type(api.poll)=="function" then return api end
end

-- Independent of controller presence and the controller preference. Never
-- treat loss of foreground or an unavailable provider as a button release.
local pointerReader
function M.pointer()
    if pointerReader==nil then
        local ok,api=pcall(loadAdapter)
        pointerReader=ok and api and type(api.pointer)=="function" and api.pointer or false
    end
    if not pointerReader then return nil end
    local ok,value=pcall(pointerReader)
    if ok and (value==0 or value==1) then return value end
    return -1
end

function M.new()
    return setmetatable({},Pad)
end

function Pad:reset()
    self.mode,self.slot,self.last=nil,nil,nil
    self.armed,self.pending,self.repeatAt=nil,nil,nil
    self.thumbStart,self.fieldStart,self.origin=nil,nil,nil
    self.previous,self.releasedAt=nil,nil
    self.keyboardReady=nil
end

local function valid(n,lo,hi)
    return type(n)=="number" and n>=lo and n<=hi and n%1==0
end

local function active(s)
    return type(s)=="table" and s.foreground==true and s.connected==true
        and valid(s.slot,0,3) and valid(s.ms,0,math.maxinteger)
        and valid(s.mask,0,65535) and valid(s.lt,0,255) and valid(s.rt,0,255)
        and valid(s.lx,-32768,32767) and valid(s.ly,-32768,32767)
        and valid(s.rx,-32768,32767) and valid(s.ry,-32768,32767)
end

function Pad:poll()
    self.keyboardReady=nil
    if self.adapter==nil then
        local ok,api=pcall(loadAdapter)
        self.adapter=ok and api or false
    end
    if not self.adapter then return nil end
    local ok,s=pcall(self.adapter.poll)
    if ok and active(s) then return s end
    -- Invalidate pending buttons even if the caller skips step on nil.
    self:reset()
    if ok and type(s)=="table" and (s.foreground==false or s.connected==false) then return s end
    return nil
end

-- Only the search field's explicit A handler requests the Deck keyboard.
-- Focusing a widget or keeping the button down cannot reopen it.
function Pad:showKeyboard()
    if not self.keyboardReady then return false end
    self.keyboardReady=nil
    local show=self.adapter and self.adapter.showKeyboard
    if type(show)~="function" then return false end
    local ok,shown=pcall(show)
    return ok and shown==true
end

local function stickDirection(s,held)
    local threshold=held and stickRelease or stickPress
    if math.abs(s.ry)>=threshold then return s.ry>0 and "scrollUp" or "scrollDown" end
    local x,y=math.abs(s.lx),math.abs(s.ly)
    if x>y and x>=threshold then return s.lx>0 and "right" or "left" end
    if y>x and y>=threshold then return s.ly>0 and "up" or "down" end
end

function Pad:step(s,mode)
    self.keyboardReady=nil
    if (mode~="closed" and mode~="cancel" and mode~="panel" and mode~="run") or not active(s) then
        return self:reset()
    end
    local ms,mask=s.ms,s.mask
    if self.mode~=mode or self.slot~=s.slot or ms<self.last or ms-self.last>maxGap then
        self:reset()
    end
    self.mode,self.slot,self.last=mode,s.slot,ms
    local left=math.abs(s.lx)>=stickRelease or math.abs(s.ly)>=stickRelease
    local right=math.abs(s.rx)>=stickRelease or math.abs(s.ry)>=stickRelease
    local lt,rt=s.lt>triggerRelease,s.rt>triggerRelease
    local neutral=mask==0 and not left and not right and not lt and not rt
    if not self.armed then
        self.armed=neutral
        return
    end
    -- A running search still accepts a separate L3 tap. Entering cancel
    -- mode disarms the hold that started the search until a neutral sample.
    if mode=="cancel" and self.thumbStart and ms-self.thumbStart>maxCancelHold then
        return self:reset()
    end
    if neutral then
        local event=mode=="cancel" and self.thumbStart and "cancel" or (not self.repeatAt and self.pending)
        local origin=self.origin
        self.origin,self.thumbStart,self.fieldStart=nil,nil,nil
        self.pending,self.repeatAt=nil,nil
        if event then
            self.previous,self.releasedAt=event,ms
            self.keyboardReady=event=="accept" and mode=="panel"
            return event,origin
        end
        return
    end

    -- A second input must not turn the release of a combo into a fresh
    -- press of the remaining button. Require a full return to neutral.
    if (mask~=0 and (left or right or lt or rt)) or (left and right) or
        ((left or right) and (lt or rt)) or (lt and rt) then return self:reset() end
    if mode=="closed" or mode=="cancel" then
        -- Require a positive, solo L3 sample at the threshold. A delayed
        -- release cannot prove that the stick was held for the full second.
        if mask~=L3 then return self:reset() end
        self.thumbStart=self.thumbStart or ms
        if mode=="closed" and ms-self.thumbStart>=openHold then
            local origin=self.origin
            self.armed,self.thumbStart,self.origin=false,nil,nil
            return "open",origin
        end
        return
    end

    local action,repeatable
    if mask~=0 then
        action=buttons[mask] or directions[mask]
        repeatable=directions[mask]~=nil
        if not action then return self:reset() end
    elseif lt or rt then
        if lt and (s.lt>=triggerPress or self.pending=="prevSub") then action="prevSub" end
        if rt and (s.rt>=triggerPress or self.pending=="nextSub") then action="nextSub" end
    else
        action=stickDirection(s,self.repeatAt)
        repeatable=true
    end
    if mode=="run" and action~="back" then return self:reset() end
    if self.pending and self.pending~=action then return self:reset() end
    if not action then return end
    if not self.pending then
        if self.previous==action and ms-self.releasedAt<bounce then
            self.armed=false
            return
        end
        self.pending=action
        if repeatable then
            self.repeatAt=ms+firstRepeat
            return action
        end
    elseif self.repeatAt and ms>=self.repeatAt then
        -- At most one event per sample, even after a slow frame.
        self.repeatAt=ms+repeatDelay
        return action
    end
end

-- Release actions need ownership checks throughout the press. Leave idle
-- samples and held direction repeats out of viewport discovery.
function Pad:trackingRelease()
    return self.thumbStart~=nil or (self.pending~=nil and not self.repeatAt)
end

-- Call after step on each held sample in a verified field. Require the
-- same owner/world from the first L3 sample through the threshold.
function Pad:field(s,identity,event,origin)
    local start=origin or self.origin
    if self.mode~="closed" or type(identity)~="string" or identity==""
        or self.slot~=s.slot or self.last~=s.ms or (start and start~=identity) then
        return self:reset()
    end
    if event then
        local down=self.fieldStart
        self:reset()
        if event=="open" and origin==identity and down and s.ms-down>=openHold then
            return "toggle"
        end
        return
    end
    if not self.thumbStart or (not self.fieldStart and self.thumbStart~=s.ms) then return self:reset() end
    self.origin=identity
    self.fieldStart=self.thumbStart
end

return M
