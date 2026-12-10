local M = {}

local stages = {
    {"parents_and_child", "_select_parent_and_child"},
    {"search_first_parent", "_search_parent_one_select"},
    {"search_conditions", "_search_condition"},
    {"search_child", "_search_select_child"},
    {"search_parents", "_search_select_parents"},
    {"search_pair_info", "_search_parents_information"},
    {"search_dialog", "_search_dialog"},
    {"skills", "_select_skill", "_select_skill_widget"},
    {"final_confirm", "_final_confirm"},
}

local userWidget, widgetTree, switcher

local function valid(obj)
    return obj ~= nil and obj:IsValid()
end

local function shown(obj)
    return valid(obj) and obj:IsVisible() and obj:GetRenderOpacity() > 0.01
end

-- A separately allocated screen can remain visible to IsVisible() after its
-- removal from the viewport. Check the parent chain, including widget trees.
local function attachment(node)
    for _ = 1, 48 do
        if not shown(node) then return "hidden" end
        if node:IsA(userWidget) and node:IsInViewport() then return "viewport" end
        local parent = node:GetParent()
        if valid(parent) then
            if parent:IsA(switcher) then
                local active = parent:GetActiveWidget()
                if not valid(active) or active:GetAddress() ~= node:GetAddress() then return "hidden" end
            end
        else
            local outer = node:GetOuter()
            if not valid(outer) or not outer:IsA(widgetTree) then return "unconfirmed" end
            parent = outer:GetOuter()
            if not valid(parent) then return "unconfirmed" end
        end
        node = parent
    end
    return "unconfirmed"
end

local function label(obj)
    if valid(obj) then return obj:GetText():ToString() end
end

local function parentInfo(panel)
    if valid(panel) then
        return {name=label(panel._name), level=label(panel._level_value), family=label(panel._lineage_name)}
    end
end

local function detail(stage, widget)
    if stage == "final_confirm" and valid(widget._parent_all) then
        return {parents={parentInfo(widget._parent_all._parent1), parentInfo(widget._parent_all._parent2)}}
    elseif stage == "skills" and valid(widget._skill_list_top) then
        local top, rows = widget._skill_list_top, {}
        local list = top._skill_list
        if valid(list) then
            list._skill_list_items:ForEach(function(index, ref)
                local row = ref:get()
                if shown(row) then
                    rows[#rows+1] = {slot=index, text=label(row._text), checkVisible=shown(row._check_icon),
                        points=valid(row._skill_point) and label(row._skill_point._point_text) or nil}
                end
            end)
        end
        local result = {rows=rows}
        local meter = top._select_skill_num
        if shown(meter) then
            local function countShown(images)
                local count=0
                images:ForEach(function(_, ref)
                    if shown(ref:get()) then count=count+1 end
                end)
                return count
            end
            result.visibleSlotBases = countShown(meter._bases)
            result.visibleSlotChecks = countShown(meter._checks)
        end
        return result
    elseif stage == "search_parents" and valid(widget._parent_select_list) then
        local pairs = {}
        widget._parent_select_list._parent_panels:ForEach(function(index, ref)
            local row = ref:get()
            if shown(row) then
                pairs[#pairs+1] = {slot=index, left=label(row._name_text_l), right=label(row._name_text_r)}
            end
        end)
        return {pairs=pairs}
    end
end

local function loadClasses()
    if not valid(userWidget) then userWidget = StaticFindObject("/Script/UMG.UserWidget") end
    if not valid(widgetTree) then widgetTree = StaticFindObject("/Script/UMG.WidgetTree") end
    if not valid(switcher) then switcher = StaticFindObject("/Script/UMG.WidgetSwitcher") end
    return valid(userWidget) and valid(widgetTree) and valid(switcher)
end

function M.observeWidget(stage, widget)
    if not valid(widget) then return "hidden" end
    if not loadClasses() then return "unconfirmed" end
    local state = attachment(widget)
    return state, state == "viewport" and detail(stage, widget) or nil
end

-- Snapshot for the current game thread. Slot numbers and labels describe
-- drawn rows only. They do not identify a monster instance or confirm a birth.
function M.observe(level)
    local result = {stage="outside", visibleStages={}, unconfirmedStages={}, details={}}
    if not valid(level) then return result end
    local root = level._monster_mating
    if not valid(root) then return result end
    if not loadClasses() then
        result.stage = "unconfirmed"
        return result
    end
    for _, entry in ipairs(stages) do
        local owner = root[entry[2]]
        if valid(owner) then
            local asset = owner[entry[3] or "_widget"]
            local widget = asset and asset.obj
            if valid(widget) then
                local status, info = M.observeWidget(entry[1], widget)
                if status == "viewport" then
                    result.visibleStages[#result.visibleStages+1] = entry[1]
                    result.details[entry[1]] = info
                elseif status == "unconfirmed" then
                    result.unconfirmedStages[#result.unconfirmedStages+1] = entry[1]
                end
            end
        end
    end
    if #result.visibleStages == 1 then result.stage = result.visibleStages[1]
    elseif #result.visibleStages > 1 then result.stage = "overlap"
    elseif #result.unconfirmedStages > 0 then result.stage = "unconfirmed"
    else result.stage = "no_screen" end
    return result
end

return M
