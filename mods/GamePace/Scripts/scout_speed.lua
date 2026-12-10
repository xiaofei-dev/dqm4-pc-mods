local helpers = require("UEHelpers")
local widgets = require("scout_widgets").new()
local M = {}

local classes, frame = {}, 0
local session, resultTail
local waitingPlayer, waitingAction

local function valid(obj)
    return obj ~= nil and obj:IsValid()
end

local function id(obj)
    if valid(obj) then return obj:GetAddress() end
end

local function class(name)
    if not valid(classes[name]) then
        classes[name] = StaticFindObject("/Script/Blossom." .. name)
    end
    return classes[name]
end

local function fieldPlayer()
    local viewport = helpers.GetGameViewportClient()
    local gameplay = helpers.GetGameplayStatics()
    if not valid(viewport) or not valid(gameplay) then return end
    local player = gameplay:GetPlayerPawn(viewport, 0)
    local fieldClass = class("FieldPlayer")
    if valid(player) and valid(fieldClass) and player:IsA(fieldClass) then return player end
end

local function component(actor, name)
    local cls = class(name)
    if not valid(actor) or not valid(cls) then return end
    local found = actor:GetComponentByClass(cls)
    if valid(found) then return found end
    local list = actor._components
    if list then
        list:ForEach(function(_, item)
            local c = item:get()
            if valid(c) and c:IsA(cls) then found = c end
        end)
    end
    if valid(found) then return found end
end

local function partyParticipants(player)
    local party = {}
    local field = FindFirstOf("LevelField")
    local data = valid(field) and field._level_field_data or nil
    if not valid(data) or id(data.player) ~= id(player) then return party end
    local manager = data.follower_manager
    if not valid(manager) then return party end
    manager._party_monsters:ForEach(function(_, item)
        local actor = item:get()._character
        local scout = component(actor, "FieldScoutComponent")
        if valid(scout) then party[#party + 1] = {actor = actor, scout = scout} end
    end)
    return party
end

local function resultWidget(action)
    local hud = action._hud
    if not valid(hud) then return end
    local view = hud._widget.obj
    if valid(view) then return view._field_scout_result_window end
end

-- Ownership lasts for one throw. If another mod or the game writes a new
-- value, relinquish this actor without overwriting the new setting.
local function restore(clock)
    local actor = clock.actor
    if clock.written and id(actor) == clock.address and actor.CustomTimeDilation == clock.written then
        actor.CustomTimeDilation = clock.base
    end
end

local function setRate(s, actor, rate)
    local address = id(actor)
    if not address then return end
    local clock = s.clocks[address]
    if not clock then
        local base = actor.CustomTimeDilation
        if type(base) ~= "number" or not (base > 0 and base < math.huge) then return end
        clock = {actor = actor, address = address, base = base}
        s.clocks[address] = clock
    elseif clock.abandoned then
        return
    elseif actor.CustomTimeDilation ~= clock.written then
        clock.abandoned, clock.written = true, nil
        return
    end
    if clock.rate ~= rate then
        actor.CustomTimeDilation = clock.base * rate
        clock.written, clock.rate = actor.CustomTimeDilation, rate
    end
end

local function releaseActor(s, address)
    if address and s.clocks[address] then
        pcall(restore, s.clocks[address])
        s.clocks[address] = nil
    end
end

local function finish(allowResult)
    local s = session
    session = nil
    if s then
        for _, clock in pairs(s.clocks) do pcall(restore, clock) end
        if allowResult and valid(s.result) then
            resultTail = {widget = s.result, deadline = os.clock() + 3}
        end
        print(("[GamePace] field scout ended after %d frames; target=%s, gauge=%s, judgment=%s, result=%s\n")
            :format(frame - s.first, tostring(s.hadTarget), tostring(s.gaugePlayed),
                s.judgmentRate and ("%gx"):format(s.judgmentRate) or "unobserved", tostring(s.resultPlayed)))
    end
    if resultTail then widgets:update(nil, "gauge", 1) else widgets:reset() end
end

function M.reset()
    resultTail = nil
    waitingPlayer, waitingAction = nil, nil
    classes = {}
    finish(false)
    frame = 0
end

local function begin(player, action)
    resultTail = nil
    widgets:reset()
    local s = {player = player, action = action, first = frame, deadline = os.clock() + 30, clocks = {}, party = {},
        hadTarget = false, gaugePlayed = false, resultPlayed = false}
    session = s
    -- Look up the four party slots once per throw. Scripts for title/battle
    -- menus or regular walking never query the field's character collections.
    local ok, party = pcall(partyParticipants, player)
    if ok then s.party = party end
    return s
end

local function updateTarget(s, target, rate)
    local targetId = id(target)
    if s.targetId ~= targetId then
        releaseActor(s, s.targetId)
        widgets:update(nil, "gauge", 1)
        s.targetId, s.receiver, s.nextReceiverCheck = targetId, nil, frame
    end
    if targetId then
        -- The locked monster can appear before its receiving component is
        -- attached. Retry on this same target while its scout action is live.
        if not valid(s.receiver) and frame >= s.nextReceiverCheck then
            local ok, receiver = pcall(component, target, "TakeFieldScoutComponent")
            if ok then s.receiver = receiver end
            s.nextReceiverCheck = frame + 12
        end
        s.hadTarget = true
        setRate(s, target, rate)
    end
    for _, follower in ipairs(s.party) do
        if targetId and valid(follower.scout) and id(follower.scout._target) == targetId then
            setRate(s, follower.actor, rate)
        else
            releaseActor(s, id(follower.actor))
        end
    end
end

local function update(speed, moving)
    frame = frame + 1
    if not speed or speed <= 1 or speed > 4 then
        if session or resultTail or waitingAction then M.reset() end
        return
    end
    if resultTail then
        if os.clock() < resultTail.deadline and valid(resultTail.widget) then
            widgets:update(resultTail.widget, "result", speed)
        else
            resultTail = nil
            widgets:reset()
        end
    end
    local s = session
    if not s and not waitingAction and (frame - 1) % 8 ~= 0 then return end
    -- Keep checking the actual native action while occupied. isScoutMode()
    -- would also cover aiming, when the player can still move or cancel.
    local player
    if not s or (frame - s.first) % 8 == 0 then player = fieldPlayer() else player = s.player end
    local busy = valid(player) and player:isScoutAction()
    local action = busy and player._field_scout_action or nil
    -- Nickname selection can keep the native scout action alive for as long
    -- as the player wants. Release all rates during an extended wait, then
    -- re-arm after the native action ends or a different player takes over.
    if waitingAction then
        if id(action) == waitingAction and id(player) == waitingPlayer then return end
        waitingAction, waitingPlayer = nil, nil
    end
    if s and (id(player) ~= id(s.player) or id(action) ~= id(s.action) or not valid(action)) then
        finish(valid(player) and id(player) == id(s.player) and not busy)
        s = nil
    end
    if not valid(action) then return end
    if s and os.clock() >= s.deadline then
        waitingPlayer, waitingAction = id(player), id(action)
        finish(false)
        return
    end
    if not s then
        s = begin(player, action)
        print(("[GamePace] field scout started x%g\n"):format(speed))
    end
    if moving then
        releaseActor(s, id(player))
    else
        setRate(s, player, speed)
    end
    if (frame - s.first) % 4 == 0 or s.rate ~= speed then
        updateTarget(s, action._lock_on_chara, speed)
        if not valid(s.result) then
            local ok, w = pcall(resultWidget, action)
            if ok then s.result = w end
        end
        s.rate = speed
    end
    local gaugeOwner = valid(s.receiver) and s.receiver._widget or nil
    local gauge = valid(gaugeOwner) and gaugeOwner._widget or nil
    local playing, judgmentRate = widgets:update(gauge, "gauge", speed)
    if playing > 0 then s.gaugePlayed = true end
    if judgmentRate then s.judgmentRate = judgmentRate end
    if widgets:update(s.result, "result", speed) > 0 then s.resultPlayed = true end
end

function M.tick(speed, moving)
    local ok, err = pcall(update, speed, moving)
    if not ok then
        -- The shared game loop backs off once. Reset the idle poll phase
        -- so its first retry can sample the current throw immediately.
        pcall(M.reset)
        error(err, 0)
    end
end

return M
