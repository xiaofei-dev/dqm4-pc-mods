-- The keyboard uses the Lua clock. For the controller, only the native
-- input reader can grant a physical A press and issue its one-shot event.
local M={}
local function same(a,b)
    -- The shop can be recreated using the same native addresses. Its Lua
    -- record only survives while the same visible buy list stays active.
    if a and a.mode==4 then return a==b end
    return a and b and a.mode==b.mode and a.owner==b.owner and a.data==b.data and a.state==b.state
        and a.pawn==b.pawn and a.playerWorld==b.playerWorld and a.controllerWorld==b.controllerWorld
end

function M.new(scene,action,log,delay,decide)
    local armed,hold,last=false,nil,nil
    local function stop(msg)
        hold,armed=nil,false
        if msg then log(msg) end
    end
    local function step(now,source,ticket,fire)
        local gap=last and (now-last>300 or now<last)
        last=now
        if gap or source==-1 then stop();return end
        if source==0 then hold=nil;armed=true;return end
        if source<0 or (hold and (hold.source~=source or hold.ticket~=ticket)) then stop();return end
        local controller=source>=2
        if controller and (not ticket or ticket<=0 or not decide) then stop();return end
        if not armed then
            if controller and not fire then decide(ticket,nil) end
            return
        end
        if not hold then
            if fire then stop();return end
            local current,reason=scene()
            if controller and not decide(ticket,current,reason) then stop();return end
            hold={scene=current,source=source,ticket=ticket,since=now,blocked=reason}
            return
        end
        if controller then
            if not fire then return end
        elseif now-hold.since<delay then return end
        if not hold.scene then stop("Blocked: "..(hold.blocked or "field data unavailable"));return end
        local current,reason=scene()
        if not same(hold.scene,current) then stop(reason and "Blocked: "..reason or "screen changed");return end
        -- A field exchange completes synchronously. Disarm before calling
        -- native code so even a rejection or lost focus cannot repeat it.
        stop()
        log(action(current,source))
    end
    return step,stop
end
return M
