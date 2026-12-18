-- These subscriptions outlive a map and have no per-feature unsubscribe.
-- Retry from the first unfinished registration. A nil return is normal
-- for UE4SS bindings, while an explicit false rejects the subscription.
local M = {}

function M.group(objects, beforeMap)
    local nextObject = 1
    return function()
        while nextObject <= #objects do
            local entry = objects[nextObject]
            local class = "/Script/Blossom." .. entry[1]
            if NotifyOnNewObject(class, entry[2]) == false then
                error("could not subscribe to " .. class)
            end
            nextObject = nextObject + 1
        end
        if beforeMap then
            if RegisterLoadMapPreHook(beforeMap) == false then
                error("could not subscribe to map changes")
            end
            beforeMap = nil
        end
    end
end

return M
