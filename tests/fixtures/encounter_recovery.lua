-- A surviving battle opening must still be restored if field playback expired.
local travel, callbacks, registrations = nil, {}, 0
function RegisterLoadMapPreHook(fn)
    registrations = registrations + 1
    travel = fn
end
function NotifyOnNewObject(name, fn) callbacks[name:match("%.([^%.]+)$")] = fn end
local function obj(fields)
    function fields:IsValid() return true end
    function fields:HasAnyFlags() return false end
    return fields
end
local function sequence(id)
    return obj({
        GetAddress = function() return id end,
        GetFullName = function() return "Sequence" .. id end,
    })
end
local function announce(id, isBattle)
    local player = obj({
        rate = 1.25, playing = true, sequence = sequence(id),
        IsPlaying = function(self) return self.playing end,
        GetSequence = function(self) return self.sequence end,
        GetPlayRate = function(self) return self.rate end,
        SetPlayRate = function(self, rate) self.rate = rate end,
    })
    local owner = obj({_level_sequence_actor = obj({SequencePlayer = player})})
    if isBattle then
        callbacks.InBattlePlaySequencerComponent(obj({_all_sequencer_players = {
            Contains = function(_, index) return index == 0 end,
            Find = function() return {get = function() return owner end} end,
        }}))
    else
        callbacks.BattleOccurDirection(owner)
    end
    return player
end

local m = require("tempo.encounter")
m.tick(2)
local field, battle = announce(1), announce(2, true)
m.tick(2)
assert(field.rate == 2.5 and battle.rate == 2.5)
local expiredReads = 0
function field:IsValid()
    expiredReads = expiredReads + 1
    error("expired field player")
end
local pending = announce(3)
travel()
assert(battle.rate == 1.25, "field cleanup blocked battle restoration")
m.tick(2)
assert(pending.rate == 1.25, "outgoing constructor crossed travel")
local fresh = announce(4)
m.tick(2)
assert(fresh.rate == 2.5 and expiredReads == 1)
m.tick(1)
assert(fresh.rate == 1.25, "1x must restore the original rate")
m.tick(3)
assert(fresh.rate == 3.75)
fresh.sequence = sequence(5)
m.tick(3)
assert(fresh.rate == 3.75, "do not overwrite a new sequence on a pooled player")

local external, ending = announce(6), announce(7, true)
m.tick(2)
external.rate = 4
ending.playing = false
travel()
assert(external.rate == 4 and ending.rate == 1.25)
local failed, validBattle = announce(8), announce(9, true)
m.tick(2)
function failed:SetPlayRate() error("player expired during restoration") end
m.tick(nil)
assert(validBattle.rate == 1.25, "one native write failure blocked the other cleanup")
m.tick(2)
local final = announce(10)
m.tick(2)
assert(final.rate == 2.5 and registrations == 1 and expiredReads == 1)
m.tick(nil)
assert(final.rate == 1.25)

-- A single owner can expire without a map load. Its failed probe must not
-- prevent the other stage from processing a new encounter in the same tick.
m.tick(2)
local dropped = announce(11)
m.tick(2)
function dropped:IsValid() error("stale player in the same world") end
local independent = announce(12, true)
m.tick(2)
assert(independent.rate == 2.5)
travel()
assert(independent.rate == 1.25)
