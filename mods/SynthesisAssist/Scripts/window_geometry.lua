-- Cosmetic preferences live alongside the other per-user settings. Saving a
-- window layout must never invalidate a breeding plan or its confirmation.
local M={}
local Store={}
Store.__index=Store

local function read(path)
    local file=io.open(path,"rb")
    if not file then return end
    local text=file:read(128)
    file:close()
    local gen,w,h,x,y=(text or ""):match("^(%d+) (%d+) (%d+) (%-?%d+) (%-?%d+)\n$")
    if not gen then return end
    gen,w,h,x,y=tonumber(gen),tonumber(w),tonumber(h),tonumber(x),tonumber(y)
    if gen>2147483647 or w<1 or w>10000000 or h<1 or h>10000000 or math.abs(x)>10000000 or math.abs(y)>10000000 then return end
    return gen,{width=w/100,height=h/100,x=x/100,y=y/100}
end

function M.open(path)
    if not path then
        local src=package.searchpath("window_geometry",package.path)
        local root=src and src:gsub("\\","/"):match("^(.*)Mods/SynthesisAssist/Scripts/[^/]+$")
        if root then path=root.."SynthesisAssist-window" end
    end
    local store=setmetatable({path=path,generation=0},Store)
    if path then
        for slot=0,1 do
            local gen,rect=read(path.."."..slot)
            if gen and gen>store.generation then store.generation,store.rect=gen,rect end
        end
    end
    return store
end

function Store:save(rect)
    self.rect=rect
    if not self.path then return true end
    local gen=self.generation+1
    local file,err=io.open(self.path.."."..(gen%2),"wb")
    if not file then return false,err end
    local function units(value) return math.floor(value*100+.5) end
    local wrote,why=file:write(("%d %d %d %d %d\n"):format(gen,units(rect.width),units(rect.height),units(rect.x),units(rect.y)))
    local closed,closeError=file:close()
    if not wrote or not closed then return false,why or closeError end
    self.generation=gen
    return true
end
return M
