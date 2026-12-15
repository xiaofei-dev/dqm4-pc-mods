-- Favorites are display preferences. They never invalidate an F6 preview.
local M={}
local limit=16384

local function valid(id)
    return type(id)=="string" and id:match("^team%-[a-z]+$")
end

-- false means absent. Never treat an unreadable file as an empty collection.
local function readFile(path)
    local f,_,code=io.open(path,"rb")
    if not f then
        if code==2 then return false end
        return nil
    end
    local text=f:read(limit+1)
    if f:close() and text and #text<=limit then return text end
end

local function loadSet(base)
    if type(base)~="string" or base=="" or base:find("%z") then return nil end
    local path=base..".favorites"
    local data=readFile(path)
    local primary=data~=false
    if not primary then data=readFile(path..".bak") end
    if data==false then return {},path,false end
    local body=data and data:match("^(.*)\n%.$")
    if not body then return nil end
    local items={}
    for id in body:gmatch("[^\n]+") do
        if not valid(id) or items[id] then return nil end
        items[id]=true
    end
    return items,path,primary
end

function M.read(base)
    return loadSet(base) or {}
end

function M.toggle(base,id)
    if not valid(id) then return nil end
    local items,path,primary=loadSet(base)
    if not items then return nil end
    items[id]=not items[id] or nil
    local keys={}
    for key in pairs(items) do keys[#keys+1]=key end
    table.sort(keys)
    local data=table.concat(keys,"\n").."\n."
    if #data>limit then return nil end
    local temp,backup=path..".tmp",path..".bak"
    local f=io.open(temp,"wb")
    if not f then return nil end
    local written=f:write(data)
    if not f:close() or not written or readFile(temp)~=data then return nil end
    -- Windows rename cannot replace a file. Keep a readable copy even if
    -- the game stops between renames, and ignore uncommitted temp files.
    if primary then
        local removed,_,code=os.remove(backup)
        if not removed and code~=2 then return nil end
        if not os.rename(path,backup) then return nil end
    end
    if not os.rename(temp,path) then
        if primary then os.rename(backup,path) end
        return nil
    end
    return items
end

return M
