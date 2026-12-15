-- Only the innate talent on a recruit is certain. Random sub-talents and
-- co-op egg rewards must never turn into a request to catch another copy.
local paths=require("scout_path")
local roster=require("build_roster")
local graph=require("species_route_graph")
local M={}
local catalogs=setmetatable({},{__mode="k"})
local function index(db)
    if catalogs[db] then return catalogs[db] end
    local trees={}
    for kind,row in pairs(db.species) do
        local id=row.innate
        if id and id~="" and id~="None" and roster.playable(db,kind) then
            trees[id]=trees[id] or {}
            table.insert(trees[id],kind)
        end
    end
    catalogs[db]=trees
    return trees
end

function M.sources(db,treeId,raw,moleDlc,context)
    local candidates=index(db)[treeId]
    if not candidates then return {} end
    local c=context or require("wanted_view").guidanceContext(raw,db,nil,nil,nil,moleDlc)
    local result,cost={},{}
    for _,kind in ipairs(candidates) do
        local source=paths.source(c,kind)
        if source then
            cost[kind]=(source.mole and 0 or 10)+graph.grade(db.species[kind].rank)
            result[#result+1]=kind
        end
    end
    table.sort(result,function(a,b)
        if cost[a]~=cost[b] then return cost[a]<cost[b] end
        return a<b
    end)
    return result
end
return M
