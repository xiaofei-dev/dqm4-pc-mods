local helpers = require("UEHelpers")
local M = {}

local bound, playerClass, playableClass, layoutOK
local session, idleFrames = nil, 0
local lastFieldGait
local keys = {}
local guard, triedGuard, gaugeTarget, receiver, gauge

local function valid(obj) return obj ~= nil and obj:IsValid() end
local function address(obj) return valid(obj) and obj:GetAddress() or nil end

local function loadGuard()
    if triedGuard then return end
    triedGuard = true
    local file = package.searchpath("scout_movement", package.path)
    local dir = file and file:match("^(.*[/\\])")
    if not dir then return end
    local dll = dir .. "scout_throw_guard_104.dll"
    local api = {}
    for _, fn in ipairs({"start", "tick", "reset", "watching", "finished", "idle"}) do
        local ok, entry = pcall(package.loadlib, dll, "scout_guard_" .. fn)
        if not ok or not entry then
            print("[GamePace] Field throw guard could not load " .. fn .. ".\n")
            return
        end
        api[fn] = entry
    end
    if api.start() then
        guard = api
        print("[GamePace] Field throw guard ready.\n")
    else
        print("[GamePace] Field throw guard unavailable for this executable.\n")
    end
end

local function clearGauge()
    if guard then
        local count = guard.finished()
        if count then print(("[GamePace] Blocked %d field throw input(s) during judgment.\n"):format(count)) end
    end
    gaugeTarget, receiver, gauge = nil, nil, nil
end

local function trackGauge(action, phase)
    if not guard then return end
    if phase and phase >= 5 then clearGauge(); return end
    if phase == 4 and not valid(gaugeTarget) then
        gaugeTarget = action._lock_on_chara
        receiver, gauge = nil, nil
    end
    if not valid(gaugeTarget) then clearGauge(); return end
    if not valid(receiver) then
        local cls = StaticFindObject("/Script/Blossom.TakeFieldScoutComponent")
        if valid(cls) then
            receiver = gaugeTarget:GetComponentByClass(cls)
            if not valid(receiver) and gaugeTarget._components then
                gaugeTarget._components:ForEach(function(_, item)
                    local component = item:get()
                    if valid(component) and component:IsA(cls) then receiver = component; return true end
                end)
            end
        end
    end
    local owner = valid(receiver) and receiver._widget or nil
    local attached = valid(owner) and owner._widget or nil
    if phase == 4 then
        gauge = attached
    elseif gauge and valid(gauge) and address(gauge) == address(attached) and gauge:IsVisible() then
        if not guard.watching(("%x"):format(address(gauge))) then clearGauge() end
    else
        clearGauge()
    end
end

-- The two action fields below have no reflected names. Check the PE header
-- once before accessing them. Other Game Pace features use reflected fields.
local function knownLayout()
    local exe = "DragonQuestMonsters4-Win64-Shipping.exe"
    local files = {exe, "../" .. exe, "DragonQuestMonsters4/Binaries/Win64/" .. exe}
    local script = package.searchpath("scout_movement", package.path)
    local folder = script and script:gsub("\\", "/"):match("^(.*/)")
    if folder then files[#files + 1] = folder .. "../../../../" .. exe end
    for _, path in ipairs(files) do
        local f = io.open(path, "rb")
        if f then
            local dos = f:read(64)
            local pos = dos and #dos == 64 and dos:sub(1, 2) == "MZ" and string.unpack("<I4", dos, 61)
            local pe = pos and pos < 1048576 and f:seek("set", pos) and f:read(84)
            f:close()
            return pe and #pe == 84 and pe:sub(1, 4) == "PE\0\0"
                and string.unpack("<I4", pe, 9) == 0x6aec8094
                and string.unpack("<I4", pe, 81) == 0x25b6b000 or false
        end
    end
    return false
end

local function bind()
    if bound then return true end
    if layoutOK == nil then
        layoutOK = knownLayout()
        if not layoutOK then print("[GamePace] Scout walking unavailable for this game build.\n") end
    end
    if not layoutOK then return false end
    local path = "/Script/Blossom.FieldScoutAction"
    playerClass = StaticFindObject("/Script/Blossom.FieldPlayer")
    playableClass = StaticFindObject("/Script/Blossom.LevelFieldState_Playable")
    if not valid(playerClass) or not valid(playableClass) or not valid(StaticFindObject(path)) then return false end
    -- The action's phase follows the reflected nickname window. Its hit flag is
    -- set only after the native meat-overlap callback accepts a field monster.
    RegisterCustomProperty({ Name="GamePaceScoutMovementState", Type=PropertyTypes.IntProperty,
        BelongsToClass=path, OffsetInternal={Property="_name_input_window", RelativeOffset=8} })
    RegisterCustomProperty({ Name="GamePaceScoutMeatHit", Type=PropertyTypes.ByteProperty,
        BelongsToClass=path, OffsetInternal={Property="_name_input_window", RelativeOffset=0x5d} })
    bound = true
    return true
end

local function key(name)
    if not keys[name] then keys[name] = {KeyName=FName(name)} end
    return keys[name]
end

local function readStick(pc)
    return pc:GetInputAnalogKeyState(key("Gamepad_LeftX")),
        pc:GetInputAnalogKeyState(key("Gamepad_LeftY"))
end

local function validAxis(v)
    -- Signed 16-bit stick travel can reach -32768 / 32767 at full tilt.
    return type(v) == "number" and v >= -1.0001 and v <= 1.0001
end

local function direction(s, pc, movement)
    local d, a = pc:IsInputKeyDown(key("D")), pc:IsInputKeyDown(key("A"))
    local w, back = pc:IsInputKeyDown(key("W")), pc:IsInputKeyDown(key("S"))
    local x, y, length
    if d or a or w or back then
        -- Opposing keys are an intentional stop, even with a drifting stick.
        x, y = (d and 1 or 0) - (a and 1 or 0), (w and 1 or 0) - (back and 1 or 0)
        length = math.sqrt(x*x + y*y)
        s.stickWalk = nil
        if length == 0 then return end
    else
        local ok
        ok, x, y = pcall(readStick, pc)
        if not ok or not validAxis(x) or not validAxis(y) then
            -- Do not disturb the current throw or its guard on a device change.
            s.centerStick = true
            return
        end
        length = math.sqrt(x*x + y*y)
        -- The output vector is normalized, so even diagonal resting noise
        -- would otherwise become full movement. Keep stricter game dead zones.
        if length <= math.max(0.24, movement._input_threshold) then
            s.centerStick = nil
            return
        end
        if s.centerStick then return end
        local threshold = movement._walk_input_threshold
        if s.stickWalk ~= nil then
            threshold = threshold + (s.stickWalk and 0.025 or -0.025)
        end
        s.stickWalk = length < threshold
    end
    -- Match the game's field movement convention: forward relative to the
    -- controller's yaw, right perpendicular, no vertical input.
    local rotation = pc:GetControlRotation()
    local degrees = rotation and rotation.Yaw
    if type(degrees) ~= "number" or not (math.abs(degrees) < math.huge) then return end
    local yaw = math.rad(degrees)
    local cos, sin = math.cos(yaw), math.sin(yaw)
    -- Stick travel selects the speed tier. The field controller sends a unit
    -- vector even for a light tilt after crossing its dead zone.
    return {X=(y*cos - x*sin)/length, Y=(y*sin + x*cos)/length, Z=0}
end

local function fieldManager(pawn)
    local function match(field)
        local data = valid(field) and field._level_field_data or nil
        if valid(data) and address(data.player) == address(pawn) then return data.level_field_state_manager end
    end
    local manager = match(FindFirstOf("LevelField"))
    if valid(manager) then return manager end
    for _, field in ipairs(FindAllOf("LevelField") or {}) do
        manager = match(field)
        if valid(manager) then return manager end
    end
end

local function location(pawn)
    local p = pawn:K2_GetActorLocation()
    return {x=p.X, y=p.Y}
end

local function measure(s, pawn)
    if not s.origin or address(pawn) ~= s.pawn then return end
    local p = location(pawn)
    s.distance = math.max(s.distance, math.sqrt((p.x-s.origin.x)^2 + (p.y-s.origin.y)^2))
end

-- During a field scout the native player tick zeros the locomotion blend
-- speed. Play the character's own in-place gait on the throw's animation slot.
local blendTime = 0.15
local montageFactory

local function scoutSlot(throw)
    local slot
    throw.SlotAnimTracks:ForEach(function(_, ref)
        local name = ref:get().SlotName
        local text = name:ToString()
        if text ~= "" and text ~= "None" then slot = FName(text); return true end
    end)
    return slot
end

local function stopExact(anim, montage)
    if valid(anim) and valid(montage) and anim:Montage_IsActive(montage) then
        anim:Montage_Stop(blendTime, montage)
    end
end

local function releaseGait(s)
    local pose = s.pose
    if pose and pose.owned then
        local owned = pose.owned
        pose.owned, pose.gait, pose.rate = nil, nil, nil
        pcall(stopExact, pose.anim, owned)
    end
end

local function releaseCap(s)
    local cap = s.cap
    s.cap = nil
    if cap and valid(cap.move) and cap.move.MaxWalkSpeed == cap.written then
        cap.move.MaxWalkSpeed = cap.previous
    end
end

-- The normal field controller selects MaxWalkSpeed before it submits input.
-- During a throw that branch is skipped, leaving the previous gait's cap.
local function setCap(s, move, speed)
    local cap = s.cap
    if cap and address(cap.move) ~= address(move) then releaseCap(s); cap = nil end
    local current = move.MaxWalkSpeed
    if current == speed then
        if cap and current ~= cap.written then s.cap = nil end
        return
    end
    if not cap or current ~= cap.written then
        cap = {move=move, previous=current}
        s.cap = cap
    end
    move.MaxWalkSpeed = speed
    cap.written = move.MaxWalkSpeed
end

local function releaseMovement(s)
    s.stickWalk = nil
    releaseCap(s)
    releaseGait(s)
end

local function selectedDash(move)
    local cap = move.MaxWalkSpeed
    if cap == move._dash_speed and cap > move._move_speed then return true end
    if cap == move._walk_speed or cap == move._move_speed then return false end
end

local function rememberFieldGait(pawn)
    local move = pawn.CharacterMovement
    if not valid(move) then lastFieldGait = nil; return end
    local dash = selectedDash(move)
    if dash == nil then lastFieldGait = nil; return end
    local id = address(move)
    if not lastFieldGait or lastFieldGait.movement ~= id or lastFieldGait.dash ~= dash then
        lastFieldGait = {pawn=address(pawn), movement=id, dash=dash}
    end
end

local function inheritedDash(pawn)
    local move = pawn.CharacterMovement
    if not valid(move) then return false end
    local setting = selectedDash(move)
    if setting ~= nil then return setting end
    -- An unrecognized aim-time cap cannot tell us what the player chose.
    -- Use only the last native field selection on this same character.
    return lastFieldGait ~= nil and lastFieldGait.pawn == address(pawn)
        and lastFieldGait.movement == address(move) and lastFieldGait.dash
end

local function updateGait(s, pawn, move, speed, multiplier)
    if speed < 8 then releaseGait(s); return end
    local controller = pawn._animation
    local anim = valid(controller) and controller._anim_instance or nil
    if s.pose and address(anim) ~= address(s.pose.anim) then
        releaseGait(s)
        s.pose = nil
    end
    if not valid(anim) then s.poseStatus = "no player animation"; return end
    if not s.pose then
        local common = anim._common
        if not valid(common) or address(common._parent_anim_instance) ~= address(anim) then
            s.poseStatus = "no linked player animation"
            return
        end
        local throw = common._anim_montage_field_scout_action
        if not valid(throw) then s.poseStatus = "no throw montage"; return end
        local slot = scoutSlot(throw)
        if not slot then s.poseStatus = "no throw slot"; return end
        s.pose = {anim=anim, common=common, throw=throw, ready=common._anim_montage_field_scout_start_loop, slot=slot}
    end
    local pose = s.pose
    if not valid(pose.common) then releaseGait(s); s.pose=nil; return end
    local cutoff = move._walk_speed + (move._move_speed - move._walk_speed) * (pose.gait == "run" and 0.35 or 0.55)
    local gait = speed > cutoff and "run" or "walk"
    local nominal = gait == "run" and move._move_speed or move._walk_speed
    if s.dash and speed > move._move_speed * (pose.gait == "dash" and 1.01 or 1.06) then
        local dashClip = pose.common._anim_sequence_dash
        if valid(dashClip) and dashClip.bEnableRootMotion == false then
            gait = "dash"
            nominal = move._dash_speed / multiplier
        end
    end
    local rate = math.max(0.55, math.min(1.35, speed / math.max(1, nominal)))
    if gait == pose.gait then
        if math.abs(rate - pose.rate) >= 0.1 and valid(pose.owned) and anim:Montage_IsActive(pose.owned) then
            anim:Montage_SetPlayRate(pose.owned, rate)
            pose.rate = rate
        end
        return
    end
    local current = address(anim:GetCurrentActiveMontage())
    if current and current ~= address(pose.throw) and current ~= address(pose.ready)
        and current ~= address(pose.owned) then s.poseStatus = "another montage"; return end
    local clip = pose.common["_anim_sequence_" .. gait]
    if not valid(clip) or clip.bEnableRootMotion ~= false then s.poseStatus = "no in-place " .. gait; return end
    if not valid(montageFactory) then montageFactory = StaticFindObject("/Script/Engine.Default__AnimMontage") end
    if not valid(montageFactory) then s.poseError = "no montage factory"; return end
    local blend = {Blend={BlendTime=blendTime}}
    local nextGait = montageFactory:CreateSlotAnimationAsDynamicMontage_WithBlendSettings(
        clip, pose.slot, blend, blend, 1, 1024, -1)
    if not valid(nextGait) then s.poseError = "could not create gait"; releaseGait(s); return end
    -- PlaySlotAnimationAsDynamicMontage would stop all montage groups. Create
    -- first and use Montage_Play with bStopAllMontages explicitly false.
    if anim:Montage_Play(nextGait, rate, 0, 0, false) <= 0 then
        s.poseError = "could not play gait"
        releaseGait(s)
        return
    end
    local previous = pose.owned
    pose.owned, pose.gait, pose.rate = nextGait, gait, rate
    s.poseStatus = gait
    s.gaitStarts = (s.gaitStarts or 0) + 1
    stopExact(anim, previous)
    stopExact(anim, pose.throw)
    stopExact(anim, pose.ready)
end

local function endAttempt()
    local s = session
    session = nil
    if not s then return end
    releaseMovement(s)
    print(("[GamePace] field scout walk: hit=%s, input frames=%d, horizontal displacement=%.0f uu, gate=%s, gait starts=%d (%s), inherited dash=%s, peak speed=%.0f, peak target=%.0f uu/s\n")
        :format(tostring(s.hit), s.inputs, s.distance, s.gate, s.gaitStarts or 0, s.poseError or s.poseStatus or "idle",
            tostring(s.dash), s.peakSpeed or 0, s.peakTarget or 0))
end

function M.reset()
    if guard then guard.reset() end
    clearGauge()
    endAttempt()
    lastFieldGait = nil
    idleFrames = 0
end

function M.tick(enabled, options)
    if not enabled then
        M.reset()
        return false
    end
    if layoutOK == false then return false end
    if not bound then
        -- The classes can arrive late during startup. Poll at a lower rate
        -- until the action layout is verified and both fields are available.
        if idleFrames > 0 then idleFrames = idleFrames - 1; return false end
        if not bind() then idleFrames = 29; return false end
        loadGuard()
    end
    if guard then guard.tick() end
    if not session and not gaugeTarget and idleFrames > 0 then idleFrames = idleFrames - 1; return false end
    if not session then idleFrames = 3 end
    local viewport, gameplay = helpers.GetGameViewportClient(), helpers.GetGameplayStatics()
    if not valid(viewport) or not valid(gameplay) then endAttempt(); return false end
    local pawn = gameplay:GetPlayerPawn(viewport, 0)
    local isPlayer = valid(pawn) and pawn:IsA(playerClass)
    local aiming = isPlayer and pawn:isScoutMode()
    local active = aiming and pawn:isScoutAction()
    local action = active and pawn._field_scout_action or nil
    if not valid(action) or address(action._owner) ~= address(pawn) then
        if gaugeTarget then
            if isPlayer then trackGauge(nil, nil) else clearGauge() end
        end
        if guard then guard.idle() end
        if session then
            if not session.ended then measure(session, pawn) end
            endAttempt()
        end
        if isPlayer and not aiming then rememberFieldGait(pawn)
        elseif not isPlayer then lastFieldGait=nil end
        return false
    end
    if session and (session.pawn ~= address(pawn) or session.action ~= address(action)) then endAttempt() end
    if not session then
        session = {pawn=address(pawn), action=address(action), target=address(action._lock_on_chara),
            manager=fieldManager(pawn), dash=inheritedDash(pawn), inputs=0, distance=0, hit=false, gate="projectile"}
    end
    local s = session
    local phase = action.GamePaceScoutMovementState
    trackGauge(action, phase)
    if phase ~= 4 or action.GamePaceScoutMeatHit ~= 1 then
        releaseMovement(s)
        if s.hit and not s.ended then measure(s, pawn); s.ended = true end
        return false
    end
    -- State 4 is the target's reaction. State 3 is the throw, 5/6 are the
    -- naming and recruitment menus, and 7 is cleanup. Never leave state 4
    -- early or rewrite the native target to allow a second throw.
    s.hit = true
    local target = address(action._lock_on_chara)
    if not target then s.gate = "waiting for target"; releaseMovement(s); return false end
    if not s.target then s.target = target end
    if target ~= s.target then s.ended, s.gate = true, "target changed" end
    if s.ended then releaseMovement(s); return false end
    local state = valid(s.manager) and s.manager._level_field_state or nil
    if not valid(state) or not state:IsA(playableClass) then
        s.gate, s.centerStick = "field state", true
        releaseMovement(s)
        return false
    end
    local pc, movement = pawn.Controller, pawn.CharacterMovement
    if not valid(pc) or not pc:IsLocalPlayerController() or gameplay:IsGamePaused(viewport) or pc:IsMoveInputIgnored() then
        -- The stick used to browse a menu must return to neutral before it
        -- can move the player again. WASD stays independent of this latch.
        s.gate, s.centerStick = "input suspended", true
        releaseMovement(s)
        return false
    end
    if not valid(movement) or not movement:IsMovingOnGround() then s.gate = "off ground"; releaseMovement(s); return false end
    measure(s, pawn)
    local vector = direction(s, pc, movement)
    if vector then
        local speed = movement._move_speed
        if s.dash then speed = movement._dash_speed
        elseif s.stickWalk then speed = movement._walk_speed end
        if speed <= 0 or movement.MaxWalkSpeed <= 0 then releaseMovement(s); return false end
        setCap(s, movement, speed)
        s.peakTarget = math.max(s.peakTarget or 0, speed)
        if not s.origin then s.origin = location(pawn) end
        movement:AddInputVector(vector, false)
        local velocity = movement.Velocity
        local actual = velocity and math.sqrt(velocity.X^2 + velocity.Y^2) or 0
        s.peakSpeed = math.max(s.peakSpeed or 0, actual)
        s.inputs = s.inputs + 1
        s.gate = "ground movement"
        if not s.poseError then
            local multiplier = options and options.runEnabled and options["movement.runSpeed"] or 1
            local ok, err = pcall(updateGait, s, pawn, movement, actual, multiplier)
            if not ok then
                releaseGait(s)
                s.poseError = tostring(err)
            end
        end
    else
        releaseMovement(s)
        if s.inputs == 0 then s.gate = "waiting for direction" end
    end
    -- The caller releases only the player's scout clock once walking starts;
    -- keep its ordinary rate through this reaction even if the stick centers.
    return s.inputs > 0
end

return M
