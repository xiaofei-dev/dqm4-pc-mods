local M = {}
local receiverClass, tracked

local function valid(obj)
    return obj ~= nil and obj:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function receiverFor(actor)
    if not valid(receiverClass) then
        receiverClass = StaticFindObject("/Script/Blossom.TakeFieldScoutComponent")
    end
    if not valid(receiverClass) then return end
    local component = actor:GetComponentByClass(receiverClass)
    if valid(component) then return component end
    -- Some game-character components are held in the game's own component map.
    if actor._components then
        actor._components:ForEach(function(_, ref)
            local c = ref:get()
            if valid(c) and c:IsA(receiverClass) then component = c end
        end)
    end
    return component
end

local function successful(s, locked)
    if not valid(s.receiver) then s.receiver = receiverFor(s.actor) end
    if not valid(s.receiver) then return false end
    local owner = s.receiver._widget
    if not valid(owner) then return false end
    local uiTarget = owner._target_actor
    if valid(uiTarget) then
        if not same(uiTarget, s.actor) then return false end
    elseif not same(locked, s.actor) then
        -- The lock and gauge can both be released before the HUD is rebuilt.
        return false
    end
    local gauge = owner._widget
    if not valid(gauge) then return false end
    local success, failure = gauge._finish_field_success_anim, gauge._finish_field_failed_anim
    return valid(success) and gauge:IsAnimationPlaying(success)
        and not (valid(failure) and gauge:IsAnimationPlaying(failure))
end

function M.reset()
    tracked = nil
end

function M.poll(player, lookup)
    if not valid(player) then M.reset(); return end
    local active = player:isScoutAction()
    local action = player._field_scout_action
    if tracked and (not same(player, tracked.player) or not same(action, tracked.action)) then M.reset() end
    if not valid(action) or (not active and not tracked) then return end
    local locked = action._lock_on_chara
    if valid(locked) and tracked and not same(locked, tracked.actor) then M.reset() end
    if active and valid(locked) and not tracked then
        local key = lookup(locked)
        if key then tracked = {player=player, action=action, actor=locked, key=key} end
    end
    local s = tracked
    -- Allow one last sample on leaving the native action, provided the gauge
    -- still belongs to this actor. A failure, a different target, or a regular
    -- battle cannot turn an observed throw into a completed capture.
    if not active then M.reset() end
    if s and not s.emitted and valid(s.actor) and successful(s, locked) then
        s.emitted = true
        return s.key, s.actor
    end
end

return M
