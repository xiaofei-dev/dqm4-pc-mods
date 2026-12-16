-- One wording for a slot, its details and every page of the same tree.
-- An unavailable estimate is different from a completed route (zero).
local tr=require("synth_locale").t
local M={}

function M.label(n,lowerBound,scanned)
    if n==nil then
        local state=scanned and tr("待核对","To verify") or tr("待扫描","Scan needed")
        return tr("剩余合成","Syntheses left").." · "..state
    end
    if lowerBound and n>0 then
        return tr("至少还需合成 %d 次","Minimum syntheses left: %d"):format(n)
    end
    return tr("预计还需合成 %d 次","Estimated syntheses left: %d"):format(n)
end

function M.short(row)
    local n=row.remaining
    if n==nil then return row.scanned and tr("待核对","To verify") or tr("待扫描","Scan needed") end
    local marker=n==0 and "" or row.lowerBound and "≥ " or "≈ "
    return marker..tr("%d 次","%d synth."):format(n)
end

return M
