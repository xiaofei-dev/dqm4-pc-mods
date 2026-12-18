-- Exact recipe equality for receipts, forecasts and training. Slot ownership,
-- request identity and permissions must still be checked by the caller.
-- Display-only set matching intentionally ignores skill order.
local M={}

function M.same(a,b)
    if type(a)~="table" or type(b)~="table" or a.species~=b.species
        or a.focus~=b.focus or a.secondary~=b.secondary or a.size~=b.size
        or type(a.skills)~="table" or type(b.skills)~="table" or #a.skills~=#b.skills then
        return false
    end
    for i,id in ipairs(a.skills) do if b.skills[i]~=id then return false end end
    return true
end

return M
