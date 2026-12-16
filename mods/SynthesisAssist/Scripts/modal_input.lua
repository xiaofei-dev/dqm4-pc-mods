local tr = require("synth_locale").t
-- Keep gamepad / keyboard polling in the native mating menu from handling
-- assistant input. Its level actor drives the menu from its primary Tick.
local U=require("mh.ui")
local room=require("room_view")
local M={}
local restoring

local function flush(pc)
    if U.valid(pc) then
        pcall(function() U.obj("/Script/EnhancedInput.Default__EnhancedInputLibrary"):FlushPlayerInput(pc) end)
    end
end

local function restore(lease)
    local left={}
    for _,undo in ipairs(lease.undo) do
        local ok,done=pcall(undo)
        if not ok or not done then left[#left+1]=undo end
    end
    lease.undo=left
    return #left==0
end

local function finished(lease)
    if lease.onRelease then pcall(lease.onRelease) end
    print("[SynthesisAssist] modal input released "..lease.path.."\n")
end

function M.retry(cleanupOnly)
    if not restoring then return true end
    -- While inactive, only undo the outstanding setters. Repeatedly
    -- flushing here would also consume input belonging to the Hub.
    if not cleanupOnly then flush(restoring.pc) end
    if not restore(restoring) then return false end
    finished(restoring)
    restoring=nil
    return true
end
function M.pending() return restoring~=nil end

function M.release(lease,allowHeldFrame,onRelease)
    if not lease then return end
    lease.onRelease=onRelease
    local held=allowHeldFrame and U.valid(lease.pc) and U.isTrue(function()
        for _,name in ipairs({"LeftMouseButton","Enter","SpaceBar","Gamepad_FaceButton_Bottom","Gamepad_FaceButton_Right"}) do
            if lease.pc:IsInputKeyDown({KeyName=FName(name)}) then return true end
        end
        return false
    end)
    flush(lease.pc)
    if held then
        -- Let the current native confirm/cancel event expire before waking
        -- the mating actor. Flush again on the following game-thread tick.
        restoring=lease
        return
    end
    if restore(lease) then
        finished(lease)
    else
        restoring=lease
        print("[SynthesisAssist] modal input restore pending "..lease.path.."\n")
    end
end

-- Register the inverse before calling the setter: a bridge exception can
-- arrive after the engine has already applied the change. Verify both ends.
local function hold(lease,obj,get,set,target)
    local before=get(obj)
    assert(type(before)=="boolean",tr("无法读取输入状态", "Could not read the input state."))
    if before==target then return end
    lease.undo[#lease.undo+1]=function()
        if not U.valid(obj) or get(obj)==before then return true end
        set(obj,before)
        return get(obj)==before
    end
    set(obj,target)
    assert(get(obj)==target,tr("游戏未接受输入隔离", "The game did not release input to the mod."))
end

-- A planning window owns only the UI focus. Never suspend a mating widget,
-- change the pawn, or acquire the workshop's input targets outside the room.
function M.acquirePlan(pc)
    assert(M.retry())
    flush(pc)
    return {pc=pc,undo={},path="plan"}
end

function M.acquire(pc,explicitRoot)
    assert(M.retry(),tr("上一页的输入仍在恢复", "Still restoring input from the previous screen."))
    local lease={pc=pc,undo={},path="mating-level"}
    local ok,why=pcall(function()
        local level,native,root=room.inputTargets(pc)
        local state=U.valid(native) and U.valid(root) and require("mating_controller").current(root)
        assert(state and state.ready and state.screen=="parents_and_child",
            tr("请等待普通配种的选亲页就绪。", "Wait for the parent selection screen to finish opening."))
        if U.valid(level) then
            hold(lease,level,function(o) return o:IsActorTickEnabled() end,
                function(o,v) o:SetActorTickEnabled(v) end,false)
        else
            -- Some streamed rooms expose the native page and controller without
            -- its level actor. Only the F6 session for this very root may pause.
            local world=pc:GetWorld()
            local address=root:GetAddress()
            assert(address and address~=0 and U.valid(explicitRoot) and address==explicitRoot:GetAddress() and U.valid(world)
                and U.obj("/Script/Engine.Default__KismetSystemLibrary"):IsStandalone(world),
                tr("请等待普通配种的选亲页就绪。", "Wait for the parent selection screen to finish opening."))
            lease.path="verified-parent-pause"
            local gs=U.obj("/Script/Engine.Default__GameplayStatics")
            hold(lease,world,function(o) return gs:IsGamePaused(o) end,
                function(o,v) gs:SetGamePaused(o,v) end,true)
        end
        hold(lease,native,function(o) return o:GetIsEnabled() end,
            function(o,v) o:SetIsEnabled(v) end,false)
        flush(pc)
    end)
    if not ok then
        if #lease.undo>0 then M.release(lease) end
        error(why,0)
    end
    print("[SynthesisAssist] modal input acquired "..lease.path.."\n")
    return lease
end
return M
