-- The planner, HUD and historical receipts use fresh as a request key.
-- A representative of an unordered set is never a selected individual.
local M={}

function M.preserved(goal)
    if goal and not goal.exclusionsOnly then return goal.fresh end
end

local function representative(excluded)
    local first
    for token in pairs(excluded) do
        if not first or token<first then first=token end
    end
    return first
end

-- An empty restart has exactly the ordinary goal's options. The settings
-- generation changes on save, even when no prior individual was available.
function M.assign(goal,excluded,selected)
    if selected then excluded[selected]=true end
    goal.fresh=selected or representative(excluded)
    goal.redo=goal.fresh and excluded or nil
    goal.exclusionsOnly=goal.fresh and not selected or nil
end

function M.valid(goal,excluded)
    if goal.fresh and (goal.rework or not excluded or not excluded[goal.fresh]) then return false end
    return goal.exclusionsOnly==nil or goal.exclusionsOnly==true and goal.fresh
        and goal.fresh==representative(excluded)
end

function M.clearBridge(goal)
    goal.bridgeKind,goal.bridgeReturn,goal.bridgeKey,goal.bridgeTried=nil,nil,nil,nil
    goal.bridgeVia,goal.bridgeViaKind=nil,nil
end

-- A saved graduation target is just a recipe. Never carry an old material
-- claim, progress estimate or request identity into a new slot or archive.
function M.clear(goal)
    M.clearBridge(goal)
    goal.rework,goal.reworkChild,goal.reworkBest,goal.reworkMiss=nil,nil,nil,nil
    goal.redo,goal.fresh,goal.exclusionsOnly=nil,nil,nil
    goal.copySource,goal.copyCost=nil,nil
end

return M
