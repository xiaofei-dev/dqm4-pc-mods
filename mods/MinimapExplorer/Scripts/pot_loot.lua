-- No reward is persisted. A location can be reused by a different roll.
local M={}
local symbols={["ツボ"]=true,["つぼ"]=true,["壺"]=true,["壷"]=true,pot=true}
function M.symbol(value)
    return symbols[(value or ""):lower()]==true
end

function M.hasItem(kind,item,quantity)
    if type(quantity)=="number" and quantity<=0 then return false end
    if kind=="擬態" or kind=="ヒントオブジェクト" or kind=="なし" or kind=="無し" then return false end
    if kind=="ゴールド" or kind=="Gold" or kind=="G" then return true end
    return item~=nil and item~="" and item~="なし" and item~="無し" and item:lower()~="none"
end

-- The native reader only returns reward for a present roll with a positive
-- amount. Its raw slot alone is not proof (a mimic or an uninitialized roll).
function M.confirmed(info,reward,raw)
    if not info.dynamic then return info.medal or info.hasItem==true end
    if info.mimicIndices and info.mimicIndices[raw] then return false end
    return reward~=nil and (not info.itemIndices or info.itemIndices[reward]==true)
end

local function potCheck(check)
    local info=check and check.info
    return info and (M.symbol(info.symbol) or
        (info.potIndices and info.potIndices[check.reward or check.raw]))
end

-- Run after live/design deduplication and before medal accounting. Cached
-- locations need the same rule even when no live actor supplies a sprite.
function M.filter(ctx,rows)
    local checks=ctx.medalChecks or {}
    local hidden,kept={},{}
    local count=0
    for i=#rows,1,-1 do
        local row=rows[i]
        local key=row.placementId or row.medalCheckKey or row.id
        local check=checks[key]
        local info=check and check.info
        local pot=row.sprite=="pot" or (not row.sprite and potCheck(check))
        if pot then
            local loot=row.medal or row.potLoot or (row.potLoot==nil and row.potGlow)
            if check then
                loot=check.state=="fixed" or check.state=="rolled" or
                    M.confirmed(info,check.reward,check.raw)
            end
            if loot then
                if key then kept[key]=true end
            else
                table.remove(rows,i)
                count=count+1
                if key then hidden[key]=true end
            end
        end
    end
    -- A potential medal in an unknown pot is intentionally hidden, not
    -- a missed position. Do not count it in the area map's pending total.
    for key,check in pairs(checks) do
        if check.state=="pending" and not kept[key] and
                (hidden[key] or potCheck(check)) then checks[key]=nil end
    end
    return count
end
return M
