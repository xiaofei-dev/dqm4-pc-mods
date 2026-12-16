local M = {}
local fieldJudgement = "_irritate_field_anim"

local fields = {
    gauge = {
        "_in_anim", "_count_up_anim", fieldJudgement,
        "_finish_field_failed_anim", "_finish_field_success_anim", "_out_anim",
    },
    result = { "_in_anim", "_out_anim" },
}

local function valid(object)
    return object ~= nil and object:IsValid()
end

local gameplayStatics
local function realTimeSeconds(widget)
    if not valid(gameplayStatics) then
        gameplayStatics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    end
    if valid(gameplayStatics) then return gameplayStatics:GetRealTimeSeconds(widget) end
end

local function release(slot)
    if not slot or not valid(slot.widget) then return end
    for _, clip in pairs(slot.clips) do
        if clip.rate and valid(clip.asset) and slot.widget:IsAnimationPlaying(clip.asset) then
            slot.widget:SetPlaybackSpeed(clip.asset, clip.base)
        end
    end
end

local function setRate(widget, clip, speed, now, cursor)
    widget:SetPlaybackSpeed(clip.asset, speed)
    clip.rate, clip.start, clip.origin = speed, now, cursor
end

local function stockRate(clip, observed)
    local absolute = math.abs(observed)
    -- Field scout state 6 requests this one-shot animation at native 1.10x.
    if clip.judgement and math.abs(absolute - 1.1) <= 0.045 then return 1.1 end
    if math.abs(absolute - 1) <= 0.045 then return 1 end
end

local function capture(widget, names)
    local clips = {}
    for _, name in ipairs(names) do
        local asset = widget[name]
        if valid(asset) then
            clips[#clips + 1] = { asset = asset, judgement = name == fieldJudgement }
        end
    end
    return { widget = widget, address = widget:GetAddress(), clips = clips }
end

function M.new(clock, animationFields)
    local tracker = { slots = {} }
    clock = clock or realTimeSeconds
    local clipsByKind = animationFields or fields

    function tracker:reset()
        -- Travel can invalidate one widget before the other. Always forget
        -- both wrappers so the next throw can attach to fresh widgets.
        for _, slot in pairs(self.slots) do pcall(release, slot) end
        self.slots = {}
        gameplayStatics = nil
    end

    function tracker:update(widget, kind, multiplier)
        if not clipsByKind[kind] then return 0 end
        local slot = self.slots[kind]
        if not valid(widget) or not multiplier or multiplier <= 1 then
            release(slot)
            self.slots[kind] = nil
            return 0
        end
        if not slot or not valid(slot.widget) or slot.address ~= widget:GetAddress() then
            release(slot)
            slot = capture(widget, clipsByKind[kind])
            self.slots[kind] = slot
        end

        local adjusted, now, judgementRate = 0, nil, nil
        for _, clip in ipairs(slot.clips) do
            local asset = clip.asset
            if not valid(asset) or not widget:IsAnimationPlaying(asset) then
                clip.start, clip.base, clip.rate, clip.last, clip.blocked = nil, nil, nil, nil, nil
            else
                local t = widget:GetAnimationCurrentTime(asset)
                local wrapped = clip.direction and clip.last and (t - clip.last) * clip.direction < -0.001
                if wrapped and clip.judgement then
                    -- The game plays this once, so a backwards jump starts another
                    -- judgement. Measure its own base rather than reusing the last one.
                    clip.base, clip.rate, clip.blocked = nil, nil, nil
                end
                clip.last = t
                -- UMG exposes the cursor, but not the speed of the active player.
                -- Observe the run before changing it, and respect a later rate change.
                if not clip.blocked then now = now or clock(widget) end
                if now and not clip.blocked then
                    local dt = clip.start and now - clip.start
                    if not dt or dt < 0 or dt > 0.4 or wrapped then
                        clip.start, clip.origin, clip.wrapped = now, t, wrapped
                    elseif dt >= (clip.rate and 0.20 or 0.075) then
                        local rate = (t - clip.origin) / dt
                        local base = stockRate(clip, rate)
                        if base and (not clip.rate or clip.wrapped) then
                            clip.base = base
                            clip.direction = rate >= 0 and 1 or -1
                            setRate(widget, clip, base * multiplier, now, t)
                        elseif clip.rate then
                            if math.abs(math.abs(rate) - clip.rate) > 0.12 * clip.rate then
                                clip.rate, clip.blocked = nil, true
                            end
                            clip.start, clip.origin = now, t
                        end
                        clip.wrapped = nil
                    end
                    if clip.rate and clip.rate ~= clip.base * multiplier then
                        setRate(widget, clip, clip.base * multiplier, now, t)
                    end
                end
                if clip.rate then
                    adjusted = adjusted + 1
                    if clip.judgement then judgementRate = clip.rate end
                end
            end
        end
        return adjusted, judgementRate
    end

    return tracker
end

return M
