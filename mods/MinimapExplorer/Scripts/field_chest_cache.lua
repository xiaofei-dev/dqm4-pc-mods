-- Per-build catalogue of authored world positions. A damaged or foreign row
-- is discarded independently. No reward, save slot or pickup state is stored.
local M={}
local build="6aec8094-25b6b000"
local limit=512*1024

local function validPoint(n)
    return type(n)=="number" and math.abs(n)<10000000
end

local function validKey(key)
    return type(key)=="string" and #key<=300 and not key:find("%c") and key:match("^[^!]+![^!]+$")~=nil
end
local function validPosition(sheet,key,x,y,z)
    return type(sheet)=="string" and sheet:match("^wm%d+_[%w_]+$") and validKey(key)
        and validPoint(x) and validPoint(y) and validPoint(z) and (x~=0 or y~=0 or z~=0)
end

function M.new(path)
    if not path then
        local script=package.searchpath("field_chest_cache",package.path)
        local dir=script and script:gsub("\\","/"):match("^(.*)/[Ss]cripts/[^/]+$")
        path=dir and dir.."/chest-positions-"..build..".tsv"
    end
    if not io or type(io.open)~="function" then path=nil end
    local function open(mode)
        local ok,file=pcall(io.open,path,mode)
        if ok then return file end
        path=nil
    end
    local cache={byKey={},pending={},retryAt=0}
    function cache.load(accept)
        -- Only called after the native reader has verified the executable.
        -- Validate the shipped observations and local records against the
        -- game's current placement table. New local measurements take priority.
        local function add(version,sheet,key,x,y,z)
            if version==build and validPosition(sheet,key,x,y,z) and accept(key,sheet) then
                cache.byKey[key]={x=x,y=y,z=z,cached=true}
            end
        end
        local ok,observed=pcall(require,"observed_positions")
        if ok and type(observed)=="table" and observed.build==build and type(observed.points)=="table" then
            for _,p in ipairs(observed.points) do
                if type(p)=="table" then add(observed.build,p.sheet,p.key,p.x,p.y,p.z) end
            end
        end
        if not path then return end
        local f=open("rb")
        if not f then return end
        local bytes=f:read(limit+1) or ""
        f:close()
        if #bytes>limit then path=nil; return end
        for line in bytes:gmatch("([^\r\n]+)") do
            if #line<512 then
                local version,sheet,key,x,y,z=line:match("^([^\t]+)\t([%w_]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\tOK$")
                add(version,sheet,key,tonumber(x),tonumber(y),tonumber(z))
            end
        end
    end
    function cache.observe(sheet,key,p)
        if not path or not validPosition(sheet,key,p.x,p.y,p.z) then return end
        local prior=cache.byKey[key]
        if prior and math.abs(prior.x-p.x)<1 and math.abs(prior.y-p.y)<1 and math.abs(prior.z-p.z)<1 then return end
        cache.byKey[key]={x=p.x,y=p.y,z=p.z}
        cache.pending[key]=string.format("%s\t%s\t%s\t%.4f\t%.4f\t%.4f\tOK",build,sheet,key,p.x,p.y,p.z)
    end
    function cache.flush()
        if not path or not next(cache.pending) or os.time()<cache.retryAt then return end
        local f=open("ab")
        if not f then cache.retryAt=os.time()+60; return end
        local lines={}
        for _,line in pairs(cache.pending) do lines[#lines+1]=line end
        -- The prefixed newline isolates even a partial previous final record.
        -- Cap growth before the whole batch, even if a disk error left rows.
        local data="\n"..table.concat(lines,"\n").."\n"
        if (f:seek("end") or limit)+#data>limit then f:close();path=nil;return end
        local ok=f:write(data)
        if f:close() and ok then cache.pending={} else cache.retryAt=os.time()+60 end
    end
    return cache
end
return M
