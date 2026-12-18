-- Keep the secondary score conditional on a maximum primary pedigree.
-- This deliberately has no visibility into archive permissions or team gear.
local peak=require("build_peak")
local limits=require("build_limits")
local M={}
function M.label(stat) return require("build_peak_text")()[1][stat] end
function M.target(b,map)
    local choice=b.secondary and limits.dual(b,map)
    return choice and choice.secondary or nil
end
function M.score(b,m,map)
    if b.secondary and m then return peak.score(b.secondary,m.parents,m.grandparents,map) end
end
function M.predict(b,a,d,map)
    if b.secondary and a and d and a.parents and d.parents then
        return peak.score(b.secondary,{a.kind,d.kind},{a.parents[1],a.parents[2],d.parents[1],d.parents[2]},map)
    end
end
function M.met(b,m,map)
    if not b.secondary then return true end
    local target=M.target(b,map)
    return target~=nil and (M.score(b,m,map) or -1)>=target
end
function M.canPair(b,a,d,map)
    if not b.secondary then return true end
    local target=M.target(b,map)
    return target~=nil and (M.predict(b,a,d,map) or -1)>=target
end
function M.branch(b,mask,map)
    if not b.secondary or not mask then return mask end
    local goal=limits.dual(b,map)
    return goal and goal.routes[mask] and mask or nil
end
function M.options(b,mask,map)
    local goal=b.secondary and limits.dual(b,map)
    return goal and goal.routes[mask] or nil
end
return M
