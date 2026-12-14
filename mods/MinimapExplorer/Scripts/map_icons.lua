-- Import each small PNG on first use, then share its texture across both maps.
local M = {}
local allowed = { chest=true, crate=true, lifebud=true, root=true, leaf=true,
    ore=true, bottle=true, bag=true, pot=true, dresser=true, barrel=true,
    book=true, ["mini-medal"]=true }
local textures, library, folder = {}, nil, nil

-- UE4SS may throw while resolving a cached wrapper after world teardown.
-- Only check these handles on marker construction, never on each pose update.
local function check(object) return object:IsValid() end
local function usable(object)
    if not object then return false end
    local ok, valid = pcall(check, object)
    return ok and valid
end

function M.name(record)
    if record.medal then return "mini-medal" end
    if record.medalEncounter then return "medal-encounter" end
    if record.pendingMedal then return "pending-medal" end
    if record.kind == "chest" then return (record.wood or record.sprite == "crate") and "crate" or "chest" end
    return allowed[record.sprite] and record.sprite or "gather"
end

-- A failed import may just mean the previous world was unloading. Keep the
-- fallback for that map, then give the next world one chance to load it.
function M.onTravel()
    for name,texture in pairs(textures) do
        if texture==false then textures[name]=nil end
    end
end

local function directory()
    local path = package.searchpath("map_icons", package.path)
    if not path then return end
    local mod = path:gsub("\\", "/"):match("^(.*)/[Ss]cripts/[^/]+$")
    if mod then return mod .. "/Icons/" end
end

function M.texture(name, world)
    if not allowed[name] or not world or not world:IsValid() then return end
    local cached = textures[name]
    if cached == false then return end
    if usable(cached) then return cached end
    textures[name] = nil
    if not folder then folder = directory() end
    if not folder then return end
    if not usable(library) then
        library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        if not usable(library) then return end
    end
    local ok, texture = pcall(function() return library:ImportFileAsTexture2D(world, folder .. name .. ".png") end)
    if ok and usable(texture) then
        textures[name] = texture
        return texture
    end
    textures[name] = false
    print("[MinimapExplorer] Could not load map icon " .. name .. "\n")
end

return M
