local M = {}
local active, registered, onStart
local field, battle = {}, {}
local newField, newBattle, lastBattle

local function check(obj) return obj:IsValid() end
local function valid(obj)
    if not obj then return false end
    local ok, live = pcall(check, obj)
    return ok and live
end

local function restoreOwned(player, sequenceId, written, base)
    if not valid(player) then return end
    local sequence = player:GetSequence()
    if valid(sequence) and sequence:GetAddress() == sequenceId and player:GetPlayRate() == written then
        player:SetPlayRate(base)
    end
end

local function restore(stage, release)
    -- A wrapper can expire even during IsValid. Forget it before attempting
    -- cleanup so the other sequence and the next encounter can still run.
    local player, sequenceId, written, base = stage.player, stage.sequence, stage.written, stage.base
    stage.base, stage.written, stage.multiplier = nil, nil, nil
    if release then
        stage.owner, stage.player, stage.sequence = nil, nil, nil
        stage.deadline, stage.nextCheck = nil, nil
    end
    if written then pcall(restoreOwned, player, sequenceId, written, base) end
end

local function clear(stage)
    restore(stage, true)
end

local function arm(stage, owner)
    clear(stage)
    if valid(owner) and not owner:HasAnyFlags(0x30) then -- ClassDefaultObject | ArchetypeObject
        stage.owner = owner
        stage.deadline = os.time() + 15
        stage.nextCheck = 0
        return true
    end
end

local function battleActor(component)
    -- The native encounter effect table maps 0 to LS_BattleStartPostProcessEffect.
    -- Slots 1 and 2 are battle-ending effects.
    local slots = component._all_sequencer_players
    if not slots or not slots:Contains(0) then return end
    local entry = slots:Find(0):get()
    if valid(entry) then return entry._level_sequence_actor end
end

local function update(stage, isField, multiplier)
    if not stage.owner then return end
    if not valid(stage.owner) then return clear(stage) end
    if not stage.player then
        if os.time() > stage.deadline then return clear(stage) end
        if stage.nextCheck > 0 then
            stage.nextCheck = stage.nextCheck - 1
            return
        end
        stage.nextCheck = 2
        local actor
        if isField then
            -- BattleOccurDirection holds its own spawned CustomLevelSequenceActor.
            actor = stage.owner._level_sequence_actor
        else
            actor = battleActor(stage.owner)
        end
        if not valid(actor) then return end
        local player = actor.SequencePlayer
        if not valid(player) or not player:IsPlaying() then return end
        local sequence = player:GetSequence()
        if not valid(sequence) then return end
        stage.player, stage.sequence = player, sequence:GetAddress()
        local label = isField and "field encounter" or "battle opening"
        print(("[GamePace] %s playback started: %s\n"):format(label, sequence:GetFullName()))
        if onStart then onStart(actor) end
    end

    local player = stage.player
    if not valid(player) or not player:IsPlaying() then return clear(stage) end
    local sequence = player:GetSequence()
    if not valid(sequence) or sequence:GetAddress() ~= stage.sequence then return clear(stage) end
    if multiplier == 1 then return restore(stage) end

    local rate = player:GetPlayRate()
    if type(rate) ~= "number" or not (rate > 0 and rate < math.huge) then return end
    if stage.multiplier == multiplier and rate == stage.written then return end
    if rate ~= stage.written then stage.base = rate end
    local changed = stage.multiplier ~= multiplier
    player:SetPlayRate(stage.base * multiplier)
    stage.written, stage.multiplier = player:GetPlayRate(), multiplier
    if changed then
        print(("[GamePace] %s playback %.2f -> %.2f\n"):format(
            isField and "field encounter" or "battle opening", stage.base, stage.written))
    end
end

local function listen()
    -- Constructors can run before gameplay fields are initialized. Save the
    -- newly created owner and inspect its reflected properties on the game tick.
    NotifyOnNewObject("/Script/Blossom.BattleOccurDirection", function(owner)
        if active then newField = owner end
    end)
    NotifyOnNewObject("/Script/Blossom.InBattlePlaySequencerComponent", function(owner)
        if active then newBattle = owner end
    end)
    RegisterLoadMapPreHook(function()
        newField, newBattle, lastBattle = nil, nil, nil
        clear(field)
        clear(battle)
    end)
    registered = true
end

function M.onStart(fn)
    onStart = fn
end

function M.tick(multiplier)
    if not multiplier then
        if active then
            active = false
            clear(field)
            clear(battle)
            newField, newBattle, lastBattle = nil, nil, nil
        end
        return
    end
    active = true
    if not registered then listen() end
    if newField then
        local owner = newField
        newField = nil
        if arm(field, owner) and lastBattle and not newBattle then
            -- Some maps retain the opening player for the next encounter.
            arm(battle, lastBattle)
        end
    end
    if newBattle then
        local owner = newBattle
        newBattle = nil
        if arm(battle, owner) then lastBattle = owner end
    end
    if field.owner then update(field, true, multiplier) end
    if battle.owner then update(battle, false, multiplier) end
end

return M
