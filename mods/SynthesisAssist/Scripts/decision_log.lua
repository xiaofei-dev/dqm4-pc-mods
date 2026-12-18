-- A write-only record of decisions. No save keys, game handles or roster
-- snapshots. The frame callback drains changed events together, never polls
-- the filesystem. A broken diagnostic sink must not affect gameplay.
local M={}
local sink,flush,warn,seq
local function failure()
    local notify=warn
    sink,flush,warn,M.pending=nil,nil,nil,nil
    if notify then pcall(notify,"decision log unavailable, recording stopped") end
end
function M.enabled() return sink~=nil end
function M.bind(write)
    sink,flush,warn,seq,M.pending=write,nil,nil,0,nil
end

local function value(v)
    if v==nil then return "-" end
    local kind=type(v)
    if kind=="number" or kind=="boolean" then return tostring(v) end
    if kind~="string" then return "?" end
    if #v>384 then
        local n=384
        while n>0 and v:byte(n+1)>=128 and v:byte(n+1)<192 do n=n-1 end
        v=v:sub(1,n).."..."
    end
    if v:find("[%c]") then return (v:gsub("[%c]"," ")) end
    return v
end
local function record(event,...)
    seq=seq+1
    local cells={"seq="..seq,"event="..event}
    for i=1,select("#",...),2 do
        local k,v=select(i,...)
        cells[#cells+1]=k.."="..value(v)
    end
    sink(table.concat(cells,"\t"))
end
function M.emit(event,...)
    if sink and not pcall(record,event,...) then failure() end
end
function M.flush()
    if M.pending and flush and not pcall(flush) then failure() end
end

local LIMIT=2*1024*1024
function M.open(settingsPath,version,log)
    M.bind(nil)
    if type(settingsPath)~="string" or not settingsPath:match("SynthesisAssist%-settings$") then return end
    local base=settingsPath:sub(1,-9).."decisions"
    local path,old=base..".log",base..".previous.log"
    local queue,bytes={},0
    local function enqueue(line)
        if bytes>LIMIT/2 then
            if bytes<LIMIT then queue[#queue+1]="event=overflow";bytes=LIMIT end
            return
        end
        queue[#queue+1]=line
        bytes=bytes+#line+24
        M.pending=true
    end
    M.bind(enqueue)
    warn=log
    flush=function()
        local stamp=os.date("%Y-%m-%d %H:%M:%S").."\t"
        local data=stamp..table.concat(queue,"\n"..stamp).."\n"
        queue,bytes,M.pending={},0,nil
        local f=assert(io.open(path,"ab"))
        local n=f:seek("end")
        if not n then f:close();error("seek") end
        if n+#data>LIMIT then
            assert(f:close())
            os.remove(old)
            assert(os.rename(path,old))
            f=assert(io.open(path,"ab"))
            data=stamp.."event=continue\tversion="..version.."\n"..data
        end
        local ok=f:write(data)
        assert(f:close() and ok)
    end
    M.emit("session","version",version)
end
return M
