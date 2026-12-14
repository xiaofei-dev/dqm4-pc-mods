local M={}
local maxEntries=4096

-- The game's answer contains mutable Lua tables. Store just the native slots and
-- points, before the planner adds priorities, and give each caller its own copy.
local function copySkillPreview(raw)
    local copy={slots=raw.slots,skills={}}
    for i,skill in ipairs(raw.skills) do copy.skills[i]={id=skill.id,points=skill.points} end
    return copy
end

function M.read(s,a,b,child,allocation)
    local parents=s.input.parentContext.originalById
    local first,second=parents[a],parents[b]
    local session=s.raw.pairSession
    if s.resume or s.onlyPairs or not session then
        s.skillPreviewBank=nil
        return s.readSkills(a,b,child,allocation)
    end
    if not first or not second or not first.pairIdentity or not second.pairIdentity then
        return s.readSkills(a,b,child,allocation)
    end
    local wire=""
    if allocation then
        wire=require("roster").allocationWire(a,b,allocation)
        if not wire then return s.readSkills(a,b,child,allocation) end
    end
    local bank=s.skillPreviewBank
    if not bank or bank.session~=session or bank.save~=s.raw.saveKey then
        bank={session=session,save=s.raw.saveKey,values={},size=0}
        s.skillPreviewBank=bank
    end
    local key=string.pack("s4s4s4s4s4",a,first.pairIdentity,b,second.pairIdentity,child)..wire
    local hit=bank.values[key]
    if hit then return copySkillPreview(hit) end
    local result,err=s.readSkills(a,b,child,allocation)
    if not result then s.skillPreviewBank=nil;return nil,err end
    if bank.size<maxEntries then
        bank.values[key]=copySkillPreview(result)
        bank.size=bank.size+1
    end
    return result
end

return M
