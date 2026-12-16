-- Checking a preset while drawing its details must never open the browser.
local M={}

function M.valid(url)
    return type(url)=="string" and
        (url=="https://ggene.site/dqm4/dqm4-online-renshou/" or
         url=="https://ggene.site/dqm4/dqm4-rankma-bannou/" or
         url:match("^https://gamewith%.jp/monsters4/[0-9]+$")~=nil or
         url:match("^https://game8%.jp/dqm4/[0-9]+$")~=nil)
end

local function launch(url)
    local system=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not system or not system:IsValid() or system:CanLaunchURL(url)~=true then return false end
    -- LaunchURL is void. A completed call only confirms dispatch to Unreal.
    return system:LaunchURL(url)~=false
end

-- Call on the game thread only in response to the player's guide action.
function M.open(url)
    if not M.valid(url) then return false end
    local ok,sent=pcall(launch,url)
    return ok and sent==true
end

return M
