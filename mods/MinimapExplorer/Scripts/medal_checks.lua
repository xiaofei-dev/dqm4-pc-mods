-- Only the current scan owns reward information. Never persist it with positions.
local M={}
local previous={}

-- The third native result can identify a mimic but cannot confirm an item.
-- In particular raw index zero is valid even on a partially initialized roll.
local function classify(info,opened,reward,raw,reason)
    if not info.medalIndices and not info.medal then return end
    local status
    if reason or opened==true then status=reason or "save"
    elseif not info.dynamic then status="fixed"
    elseif raw~=nil and info.mimicIndices and info.mimicIndices[raw] then status="mimic"
    elseif reward==nil then status="pending"
    elseif info.medalIndices and info.medalIndices[reward] then status="rolled"
    else status="other" end
    return status
end

function M.confirmed(info,opened,reward,raw)
    local status=classify(info,opened,reward,raw)
    return status=="fixed" or status=="rolled"
end

function M.record(ctx,key,info,opened,reward,raw,reason,disguised)
    local status=classify(info,opened,reward,raw,reason)
    -- Battle drops are separate from container rewards. Require the live
    -- actor's disguise, not just a possible monster slot in a loot table.
    if ctx.medalFilter and not reason and opened==false and disguised==true
            and info.mimicChests and info.mimicChests[raw] then
        status="encounter"
    end
    if not status then return end
    ctx.medalChecks=ctx.medalChecks or {}
    ctx.medalChecks[key]={state=status,opened=opened,reward=reward,raw=raw,info=info}
    return status=="fixed" or status=="rolled",status=="pending"
end

-- Never let a missing position silently turn a confirmed item into a negative.
-- Report only changes, including the first scan after travel, without recording
-- player details or storing the result of a roll in the position cache.
function M.finish(ctx,rows,offFloor)
    local checks=ctx.medalChecks
    if not checks then return end
    local summary={confirmed=0,pending=0,other=0,taken=0,missing=0,encounters=0}
    for _,row in ipairs(rows) do
        local key=row.placementId or row.medalCheckKey or row.id
        local check=checks[key]
        if check then
            check.located=true
            row.pendingMedal=ctx.medalFilter and check.state=="pending" or nil
            row.medalEncounter=ctx.medalFilter and check.state=="encounter" or nil
        end
    end
    for key,v in pairs(checks) do
        local state=v.state
        local excluded=offFloor and offFloor[key] and not v.located
        if not excluded then
            if state=="save" then summary.taken=summary.taken+1
            elseif state=="other" or state=="mimic" then summary.other=summary.other+1
            elseif state~="actor" then
                if state=="encounter" then summary.encounters=summary.encounters+1
                elseif state=="pending" then summary.pending=summary.pending+1
                elseif state=="rolled" or state=="fixed" then
                    if v.opened~=nil or v.located then summary.confirmed=summary.confirmed+1
                    else summary.pending=summary.pending+1 end
                end
                if not v.located and (state~="pending" or ctx.medalFilter) then summary.missing=summary.missing+1 end
            end
        end
        local location=excluded and "off-floor" or v.located and "known" or "none"
        local tag=(ctx.isFullMap and "area/" or "hud/")..key
        local message=string.format("state=%s opened=%s reward=%s raw=%s position=%s",
            state,tostring(v.opened),tostring(v.reward),tostring(v.raw),location)
        if previous[tag]~=message then
            local slots={}
            for i=0,9 do
                if v.info.medalIndices and v.info.medalIndices[i] then slots[#slots+1]=i end
            end
            previous[tag]=message
            print("[MinimapExplorer] medal/"..tag.." "..message.." slots="..table.concat(slots,",").."\n")
        end
    end
    return summary
end

function M.reset() previous={} end
return M
