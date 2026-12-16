-- Only local presentation widgets can extend a fast battle. A result object
-- can be created at map load, reused, or nested under a UI switcher.
local M = {}
local animations = require("scout_widgets")
local paths = {
    results = "Battle/Result/W_BattleResult",
    finish = "NetworkContent/ResultDirection/FinalRound/W_ResultDirection_Finish",
    verdict = "NetworkContent/ResultDirection/Result/W_ResultDirection_Result",
    draw = "NetworkContent/ResultDirection/Draw/W_ResultDirection_Draw",
    rank = "NetworkContent/ResultDirection/RankFluctuation/W_ResultDirection_RankFluctuation",
    roulette = "NetworkContent/OnlineForeignMaster/Roulette/W_ForeignMasterRoulette",
    prize = "NetworkContent/OnlineForeignMaster/Roulette/W_Roulette_ItemPopup",
}
local clips = {
    finish = {"_final_round_anim", "_finish_anim", "_wipe_wait", "_wipe_out", "_hide_anim"},
    verdict = {"_win_in_anim", "_win_wait_anim", "_win_out_anim",
               "_lose_in_anim", "_lose_wait_anim", "_lose_out_anim"},
    roulette = {"_in", "_out"},
    draw = {"_init_anim", "_in_anim", "_wait_anim", "_out_anim"},
    rank = {"_in_anim", "_rank_up_anim", "_rank_down_anim", "_out_anim"},
    prize = {"_in", "_wait", "_off"},
    member = {"_exp_info_in_anim", "_exp_info_out_anim", "_status_info_in_anim",
              "_status_info_out_anim", "_skill_point_info_in_anim", "_skill_point_info_out_anim",
              "_level_text_bound_anim", "_skill_point_text_color_positive_anim"},
    reserve = {"_text_color_change_anim"},
    emphasis = {"_vertical_in_anim", "_vertical_out_anim", "_horizontal_in_anim",
                "_horizontal_out_anim", "_flash_on_anim"},
}
local widgets, tracks, classes, pending = {}, {}, {}, {}
local manager, nextRefresh
local function valid(o) return o and o:IsValid() end

local function remember(kind, widget)
    if not valid(widget) or widget:HasAnyFlags(0x30) then return end
    local list = widgets[kind] or {}
    widgets[kind] = list
    local address = widget:GetAddress()
    for _, candidate in ipairs(list) do
        if candidate.address == address and valid(candidate.widget) then return end
    end
    if #list == 4 then table.remove(list, 1) end
    list[#list+1] = {widget=widget, address=address}
end

function M.listen()
    pcall(NotifyOnNewObject, "/Script/Blossom.BattleUIManager", function(obj)
        manager, nextRefresh = obj, nil
    end)
    for kind, path in pairs(paths) do
        local class = "/Game/2D/UI/" .. path .. "." .. path:match("[^/]+$") .. "_C"
        local ok, err = pcall(NotifyOnNewObject, class, function(widget)
            -- Inspect wrappers only on the game thread, after construction.
            if #pending >= 24 then table.remove(pending, 1) end
            pending[#pending+1] = {kind, widget}
        end)
        if not ok then print("[GamePace] " .. kind .. " listener unavailable: " .. tostring(err) .. "\n") end
    end
end

-- Enabling Tempo during a rematch can miss creation notifications for
-- pooled screens. The controller holds widget asset references, not widgets.
function M.arm()
    nextRefresh = nil
    local ok, live = pcall(function() return valid(manager) and not manager:HasAnyFlags(0x30) end)
    if not ok or not live then
        local ok, current = pcall(FindFirstOf, "BattleUIManager")
        manager = ok and current or nil
    end
end

local function bind(kind, controller)
    if not valid(controller) then return end
    local asset = controller._widget
    local instance = asset and asset.obj
    remember(kind, instance)
    if kind == "roulette" and valid(instance) then remember("prize", instance.W_Roulette_ItemPopup) end
end

local function refresh(now)
    if not manager or (nextRefresh and now < nextRefresh) then return end
    nextRefresh = now + 0.25
    if not valid(manager) or manager:HasAnyFlags(0x30) then manager = nil; return end
    pcall(function() bind("results", manager._result_ui) end)
    pcall(function() bind("finish", manager._network_battle_result_finish) end)
    pcall(function() bind("draw", manager._network_battle_result_draw) end)
    pcall(function() bind("rank", manager._network_battle_result_rank_fluctuation) end)
    pcall(function()
        local result = manager._network_battle_result
        bind("verdict", result)
        if valid(result) then bind("roulette", result._ui_roulette) end
    end)
end

local function isA(node, name)
    if not valid(classes[name]) then classes[name] = StaticFindObject("/Script/UMG." .. name) end
    return valid(classes[name]) and node:IsA(classes[name])
end

local function attached(widget, world)
    if not valid(widget) then return nil end
    if not widget:IsVisible() then return false end
    local owner = widget:GetWorld()
    if not valid(owner) or owner:GetAddress() ~= world:GetAddress() then return false end
    if widget:IsInViewport() then return true end
    -- GetParent stops at each WidgetTree root. Cross only a real tree and
    -- reject detached widgets and locally visible but inactive pages.
    local node = widget
    for _ = 1, 32 do
        local parent = node:GetParent()
        if not valid(parent) then
            local tree = node:GetOuter()
            if not valid(tree) or not isA(tree, "WidgetTree") then return false end
            local root = tree.RootWidget
            if not valid(root) or root:GetAddress() ~= node:GetAddress() then return false end
            parent = tree:GetOuter()
        elseif isA(parent, "WidgetSwitcher") then
            local active = parent:GetActiveWidget()
            if not valid(active) or active:GetAddress() ~= node:GetAddress() then return false end
        end
        if not valid(parent) or not parent:IsVisible() then return false end
        if isA(parent, "UserWidget") and parent:IsInViewport() then return true end
        node = parent
    end
    return false
end

local priority = {"roulette", "prize", "rank", "verdict", "draw", "finish", "results"}
local wheelOnly = {"roulette", "prize"}
function M.current(world, now, reachedWheel)
    if #pending > 0 then
        local queue = pending
        pending = {}
        for _, item in ipairs(queue) do pcall(remember, item[1], item[2]) end
    end
    if not pcall(refresh, now) then manager = nil end
    for _, kind in ipairs(reachedWheel and wheelOnly or priority) do
        local list = widgets[kind]
        for i = list and #list or 0, 1, -1 do
            local widget = list[i].widget
            local ok, shown = pcall(attached, widget, world)
            if ok and shown then return kind, widget end
            if not ok or shown == nil then table.remove(list, i) end
        end
    end
end

local function stopUnused()
    for key, tracker in pairs(tracks) do
        if not tracker.used then
            tracker:reset()
            tracks[key] = nil
        else
            tracker.used = nil
        end
    end
end

function M.stop()
    for _, tracker in pairs(tracks) do tracker:reset() end
    tracks = {}
end

function M.reset()
    M.stop()
    widgets, classes, pending = {}, {}, {}
    manager, nextRefresh = nil, nil
end

-- UMG can use a real-time clock. Measure each cursor before applying a rate
-- so widgets already following the accelerated world do not speed up twice.
local function play(widget, kind, multiplier)
    if not valid(widget) or not widget:IsVisible() then return end
    local key = widget:GetAddress()
    local tracker = tracks[key]
    if not tracker then
        tracker = animations.new(nil, clips)
        tracks[key] = tracker
    end
    tracker.used = true
    tracker:update(widget, kind, multiplier)
end

local function members(list, kind, multiplier)
    if not list then return end
    list:ForEach(function(_, ref)
        play(ref:get(), kind, multiplier)
    end)
end

function M.animate(kind, widget, multiplier)
    if kind == "results" then
        pcall(function() members(widget._party_monster_panels, "member", multiplier) end)
        pcall(function() members(widget._standby_monster_level_fluctuations, "reserve", multiplier) end)
        pcall(function() play(widget._standby_monster_levelup_widget, "emphasis", multiplier) end)
    else
        pcall(play, widget, kind, multiplier)
        if kind == "roulette" then
            pcall(function() play(widget.W_Roulette_ItemPopup, "prize", multiplier) end)
        end
    end
    stopUnused()
end

return M
