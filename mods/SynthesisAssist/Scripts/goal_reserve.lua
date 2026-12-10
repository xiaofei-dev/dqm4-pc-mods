local tr = require("synth_locale").t
-- Only the user's explicit reserve/clear controls write this sidecar. Protect
-- a roster member by its ID and stable traits. When the game supplies no save
-- key, use the surviving roster as evidence of continuity.
local Store={}
Store.__index=Store

local function hex(s)
    return (tostring(s):gsub(".",function(c) return ("%02x"):format(c:byte()) end))
end
local function unhex(s)
    if type(s)~="string" or #s%2~=0 or s:find("[^a-f0-9]") then return nil end
    return (s:gsub("..",function(c) return string.char(tonumber(c,16)) end))
end
local function sum(s)
    local n=2166136261
    for i=1,#s do n=((n~s:byte(i))*16777619)&0xffffffff end
    return ("%08x"):format(n)
end
local function mark(m)
    local ids={}
    for _,sk in ipairs(m.skills) do ids[#ids+1]=hex(sk.id) end
    table.sort(ids)
    return hex(m.kind)..":"..tostring(m.plus)..":"..table.concat(ids,",")
end
local function snapshot(raw)
    local by={}
    for _,m in ipairs(raw.monsters) do by[tostring(m.id)]={m=m,mark=mark(m)} end
    return by
end
local function valid(w,entry)
    return entry and w.mark==entry.mark and (entry.m.experience or 0)>=w.xp
end
local function sameSave(r,raw,by)
    local key=tostring(raw.saveKey or "")
    if r.key~="" or key~="" then return key==r.key end
    local matches,total,conflict,holder=0,0,false,false
    for id,w in pairs(r.anchors) do
        total=total+1
        local live=by[id]
        if valid(w,live) then
            matches=matches+1
            if r.locks[id] and valid(r.locks[id],live) then holder=true end
        elseif live then
            conflict=true
        end
    end
    if matches>=math.min(3,total) and matches>0 then return true end
    -- Repeated cleanup can consume every witness except the locked parent.
    -- A missing witness alone must never unlock that parent. With so few
    -- witnesses require an exact surviving lock and no contradictory IDs.
    return holder and not conflict
end

local function encode(state)
    local lines={"DQMRES1\t"..state.gen}
    for _,r in ipairs(state.list) do
        lines[#lines+1]="R\t"..hex(r.target).."\t"..hex(r.key)
        for _,set in ipairs({{"A",r.anchors},{"P",r.locks}}) do
            local keys={}
            for id in pairs(set[2]) do keys[#keys+1]=id end
            table.sort(keys)
            for _,id in ipairs(keys) do
                local w=set[2][id]
                lines[#lines+1]=table.concat({set[1],hex(id),hex(w.mark),tostring(w.xp)},"\t")
            end
        end
        lines[#lines+1]="E"
    end
    local data=table.concat(lines,"\n").."\n"
    return data.."END\t"..sum(data).."\n"
end
local function decode(data)
    local body,checksum=data:match("^(.-\n)END\t(%x%x%x%x%x%x%x%x)\n$")
    if not body or sum(body)~=checksum then return end
    local gen,tail=body:match("^DQMRES1\t(%d+)\n(.*)$")
    gen=tonumber(gen)
    if math.type(gen)~="integer" or gen<1 then return end
    local state,r={gen=gen,list={}}
    for line in tail:gmatch("([^\n]+)\n") do
        if line=="E" then
            if not r or not next(r.anchors) or not next(r.locks) then return end
            state.list[#state.list+1]=r
            r=nil
        elseif not r then
            local t,k=line:match("^R\t(%x+)\t(%x*)$")
            t,k=unhex(t),unhex(k)
            if not t or not k then return end
            r={target=t,key=k,anchors={},locks={}}
        else
            local tag,id,m,xp=line:match("^([AP])\t(%x+)\t(%x+)\t(%d+)$")
            id,m,xp=unhex(id),unhex(m),tonumber(xp)
            local set=tag=="A" and r.anchors or r.locks
            if not tag or not id or not m or not xp or set[id] then return end
            set[id]={mark=m,xp=xp}
        end
    end
    if not r then return state end
end

function Store.open(path)
    if not path then
        local source=package.searchpath("goal_reserve",package.path)
        local parent=source and source:gsub("\\","/"):match("^(.*)Mods/SynthesisAssist/Scripts/[^/]+$")
        path=parent and parent.."SynthesisAssist-reservations"
    end
    return setmetatable({path=path},Store)
end
local limit=4*1024*1024
function Store:load()
    if not self.path then return nil,tr("无法定位材料预留文件", "Could not locate the material reserve file.") end
    local best,damaged
    for slot=0,1 do
        local f,err,code=io.open(self.path.."."..slot,"rb")
        if not f then
            if code~=2 then return nil,tr("无法读取材料预留文件 ", "Could not read the material reserve file: ")..tostring(err) end
        else
            local data=f:read(limit+1)
            f:close()
            local s=data and #data<=limit and decode(data)
            if s then
                if not best or s.gen>best.gen then best=s end
            else damaged=true end
        end
    end
    if best then return best end
    if damaged then return nil,tr("材料预留文件不完整", "The material reserve file is incomplete.") end
    return {gen=0,list={}}
end
function Store:write(state)
    state.gen=state.gen+1
    local data=encode(state)
    if #data>limit then return nil,tr("材料预留文件已满", "The material reserve file is full.") end
    local path=self.path.."."..(state.gen%2)
    local f,err=io.open(path,"wb")
    if not f then return nil,tr("无法保存材料预留 ", "Could not save material reserves: ")..tostring(err) end
    local ok,why=f:write(data)
    if ok then ok,why=f:flush() end
    local closed,detail=f:close()
    if not ok or not closed then return nil,tr("写入材料预留失败 ", "Could not write material reserves: ")..tostring(why or detail) end
    local saved,issue=self:load()
    if not saved or saved.gen~=state.gen then return nil,issue or tr("材料预留写入后校验失败", "Could not verify the saved material reserves.") end
    return true
end

function Store:inspect(raw,target)
    local state,err=self:load()
    if not state then return nil,err end
    local by=snapshot(raw)
    local out={held={},current={},all={},count=0,currentCount=0,heldCount=0,saved=false,targets={},byTarget={}}
    for _,r in ipairs(state.list) do
        if sameSave(r,raw,by) then
            if not out.byTarget[r.target] then
                out.targets[#out.targets+1]=r.target
                out.byTarget[r.target]={}
            end
            local selected=r.target==target
            if selected then out.saved=true end
            for id,w in pairs(r.locks) do
                local entry=by[id]
                if valid(w,entry) then
                    local actual=entry.m.id
                    out.byTarget[r.target][actual]=true
                    if selected then
                        if not out.current[actual] then out.currentCount=out.currentCount+1; out.current[actual]=true end
                    elseif not out.held[actual] then out.heldCount=out.heldCount+1; out.held[actual]=true end
                    if not out.all[actual] then out.count=out.count+1; out.all[actual]=true end
                end
            end
        end
    end
    table.sort(out.targets)
    return out
end

local function reservedMessage(n)
    return (tr("已为此目标预留 %d 只。清牧场和其他目标会跳过它们。", "Reserved %d monsters for this target. Paddock cleanup and other targets will skip them.")):format(n)
end

local function update(self,raw,target,ids,saveOnly)
    if type(target)~="string" or target=="" then return nil,tr("请先选择预留目标", "Select a reserve target first.") end
    local state,why=self:load()
    if not state then return nil,why end
    local by=snapshot(raw)
    local record={target=target,key=tostring(raw.saveKey or ""),anchors={},locks={}}
    local n,matched=0,false
    if ids then
        for _,m in ipairs(raw.monsters) do
            local chosen=ids[m.id]
            if chosen then matched=true end
            for _,sk in ipairs(m.skills) do if sk.id==target then chosen=true end end
            if chosen then
                record.locks[tostring(m.id)]={mark=by[tostring(m.id)].mark,xp=m.experience or 0}
                n=n+1
            end
        end
    end
    -- An empty route or one containing only stale IDs cannot replace valid
    -- locks, even if the paddock still has a holder of the goal itself.
    if saveOnly and not matched then return tr("当前没有可预留的实际亲本", "No current parents can be reserved.") end
    local existing,identical=false,true
    local retained={}
    for _,old in ipairs(state.list) do
        if old.target==target and sameSave(old,raw,by) then
            existing=true
            for id,w in pairs(old.locks) do
                if valid(w,by[id]) and not record.locks[id] then identical=false end
            end
            for id in pairs(record.locks) do
                if not old.locks[id] or not valid(old.locks[id],by[id]) then identical=false end
            end
        else
            retained[#retained+1]=old
        end
    end
    if saveOnly and existing and identical then return reservedMessage(n) end
    local replacing=ids and n>0 and (not existing or not identical)
    if replacing then
        -- Prefer witnesses unlikely to disappear together in a single batch.
        -- Include all persistent IDs so normal changes to some of them are fine.
        for id,e in pairs(by) do record.anchors[id]={mark=e.mark,xp=e.m.experience or 0} end
        retained[#retained+1]=record
    elseif not existing then return ids and tr("当前没有可预留的实际亲本", "No current parents can be reserved.") or tr("当前目标没有已保存的预留", "No materials are reserved for this target.") end
    state.list=retained
    local saved,err=self:write(state)
    if not saved then return nil,err end
    if replacing then return reservedMessage(n) end
    return tr("已取消当前目标的材料预留", "Material reservations for this target have been cleared.")
end
function Store:saveMaterials(raw,target,ids) return update(self,raw,target,ids or {},true) end
function Store:toggle(raw,target,ids) return update(self,raw,target,ids or {}) end
function Store:clear(raw,target) return update(self,raw,target,nil) end

return Store
