-- Read-only detail view. Load the larger offline table only on first use.
local catalog = require("catalog")
local locale = require("synth_locale")
local M = {}

function M.get(db, id)
    local key, name = catalog.skillKey(db, id)
    if not name then return nil end
    local data = require("talent_unlocks")
    local unlocks = data.trees[key]
    local labels = data.labels[locale.current()]
    if not unlocks or not labels then return nil end
    -- A changed in-game mastery threshold invalidates this offline record.
    -- Never alter the cap, the talent or any of the spending rules here.
    local cap = db and db.maxPoints and db.maxPoints[id]
    if cap and cap > 0 and cap ~= unlocks[#unlocks][1] then return nil end
    local rows, totals = {}, {}
    for _, item in ipairs(unlocks) do
        local sp, code, value = item[1], item[2], item[3]
        local label = labels[code]
        if value then
            totals[code] = (totals[code] or 0) + value
            rows[#rows+1] = {sp=sp, kind="stat", stat=code, name=label.." +"..value,
                description=labels.sum.." "..label.." +"..totals[code]}
        else
            local kind = code:sub(1, 1) == "a" and "ability" or "trait"
            rows[#rows+1] = {sp=sp, kind=kind, name=label[1], description=label[2]}
        end
    end
    return {name=name, rows=rows}
end

return M
