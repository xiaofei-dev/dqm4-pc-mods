-- Completed individuals outlive the active slots. Never persist pointers,
-- session proofs, skill points, personality, size, level or other training data.
local builds=require("build_roster")
local Store={}
Store.__index=Store
local limit=4*1024*1024

local function identity(raw,m)
    if type(m.kind)~="string" or m.kind=="" or math.type(m.plus)~="integer"
        or type(m.skills)~="table" or #m.skills>3 then return end
    local ids={}
    for i,s in ipairs(m.skills) do
        local id=type(s)=="table" and s.id or s
        if type(id)~="string" or id=="" then return end
        ids[i]=id
    end
    table.sort(ids)
    local key=string.pack("<s2i4s2s2s2",tostring(raw.saveKey or ""),m.plus,
        ids[1] or "",ids[2] or "",ids[3] or "")
    -- No ancestry read is different from a confirmed founder (six empty slots).
    local blood=""
    if m.parents and m.grandparents then
        local p,g=m.parents,m.grandparents
        blood=string.pack("<s2s2s2s2s2s2",p[1] or "",p[2] or "",g[1] or "",g[2] or "",g[3] or "",g[4] or "")
    end
    return key,blood
end

local function find(rows,raw,m)
    if not rows then return end
    local key,blood=identity(raw,m)
    for _,r in ipairs(rows) do
        if r.kind==m.kind and r.key==key then
            if r.blood==blood or r.blood=="" then return r,true end
            -- A failed ancestry read must not release an existing lock, or
            -- authorize a favorite write when the proof cannot be compared.
            if blood=="" and not r.removed then return r,false end
        end
    end
end

local function checksum(s)
    local n=2166136261
    for i=1,#s do n=((n~s:byte(i))*16777619)&0xffffffff end
    return string.pack("<I4",n)
end

-- A saved retry can exclude an archived individual without persisting a
-- raw UID in shared settings. Training, a book and the comparison choice
-- leave this token unchanged. A reused UID in another save cannot match it.
local function token(r)
    if not r or r.removed then return end
    local function hex(v) return ("%08x"):format((string.unpack("<I4",checksum(v)))) end
    return hex(r.key)..hex(string.pack("<s2s2s2",r.id,r.kind,r.blood))
end

-- Use the same save-scoped identity for a partial build as for a finished
-- one. This token only suppresses a match. It never authorizes consumption.
function Store.identityToken(raw,m)
    if not (raw and m and type(m.id)=="string" and m.id~="") then return end
    local key,blood=identity(raw,m)
    if key then return token({key=key,blood=blood,id=m.id,kind=m.kind}) end
end

-- Length-prefixed native IDs never rely on translated names or separators.
-- Three low bits store the primary exactly as before. The rest are zero
-- for a legacy entry and hold the optional secondary in a new entry.
-- Archive identity is independent of the choice of stat.
local format="<s2s2s2s2s2BBs2s2s2s2"
-- A carrier is an archive lock with no graduation target. A typed receipt
-- in the existing comparison field preserves the original choice for the
-- return birth. The temporary species gets no authority to train or spend.
local bridgePrefix="\0SA-BRIDGE1\0"
local function encode(rows,generation)
    local data={"DQMCPL1",string.pack("<I8",generation)}
    for id,group in pairs(rows) do
        for _,r in ipairs(group) do
            local b=r.build or {}
            local sk=b.skills or {}
            local choice=r.choice or ""
            if r.bridgeParent then
                choice=bridgePrefix..r.bridgeParent..string.pack("<s2",r.returnChoice or "")..choice
            end
            data[#data+1]=string.pack(format,id,r.kind,r.key,r.blood,choice,
                r.removed and 1 or 0,(b.focus or 0)+8*(b.secondary or 0),b.size or "",sk[1] or "",sk[2] or "",sk[3] or "")
        end
    end
    local body=table.concat(data)
    return body..checksum(body)
end

local function decode(data)
    assert(data:sub(1,7)=="DQMCPL1" and checksum(data:sub(1,-5))==data:sub(-4))
    local generation,pos=string.unpack("<I8",data,8)
    assert(generation>0)
    local rows={}
    while pos<=#data-4 do
        local id,kind,key,blood,choice,removed,focus,size,a,b,c,nextPos=string.unpack(format,data,pos)
        assert(id~="" and kind~="" and key~="" and removed<=1)
        local r={id=id,kind=kind,key=key,blood=blood,removed=removed==1}
        if choice:sub(1,#bridgePrefix)==bridgePrefix then
            local parent=choice:sub(#bridgePrefix+1,#bridgePrefix+16)
            local saved,pos=string.unpack("<s2",choice,#bridgePrefix+17)
            assert(a=="" and removed==0 and parent:match("^[0-9a-f]+$") and #saved<=1024)
            r.bridgeParent,r.returnChoice=parent,saved~="" and saved or nil
            choice=choice:sub(pos)
        end
        assert(#choice<=1024)
        r.choice=choice~="" and choice or nil
        if a~="" then
            local copy=assert(builds.copy({{species=kind,focus=focus~=0 and focus%8 or nil,
                secondary=focus>=8 and focus//8 or nil,size=size~="" and size or nil,
                skills={a,b~="" and b or nil,c~="" and c or nil}}}))
            r.build=copy[1]
        else
            assert(b=="" and c=="" and focus==0 and size=="")
        end
        assert(not r.removed or not (r.choice or r.build))
        rows[id]=rows[id] or {}
        rows[id][#rows[id]+1]=r
        pos=nextPos
    end
    assert(pos==#data-3)
    return rows,generation
end

local function load(path)
    local rows,generation={},0
    for slot=0,1 do
        local f,err,code=io.open(path.."."..slot,"rb")
        if f then
            local data=f:read(limit+1)
            f:close()
            -- Publication uses a verified staging file. A broken published
            -- slot may contain newer locks, so don't silently discard it.
            if not data or #data>limit then return nil,"invalid completion archive" end
            local ok,list,gen=pcall(decode,data)
            if not ok or gen%2~=slot then return nil,"damaged completion archive" end
            if gen>generation then rows,generation=list,gen end
        elseif code~=2 then return nil,err end
    end
    return rows,generation
end

function Store.open(path)
    if type(path)~="string" or path=="" then return nil,"completion archive path unavailable" end
    path=path..".completed"
    local rows,generation=load(path)
    if not rows then return nil,generation end
    return setmetatable({path=path,rows=rows,generation=generation},Store)
end

local function publish(self,rows)
    local current,gen=load(self.path)
    if not current then return nil,gen end
    if gen~=self.generation then return nil,"completion archive changed, reload before editing" end
    gen=gen+1
    local data=encode(rows,gen)
    if #data>limit then return nil,"completion archive full" end
    local path=self.path.."."..(gen%2)
    local staging=path..".tmp"
    local file,err=io.open(staging,"wb")
    if not file then return nil,err end
    local written=file:write(data)
    local closed=file:close()
    if not written or not closed then return nil,"could not write completion archive" end
    local probe=io.open(staging,"rb")
    local checked=probe and probe:read(limit+1)
    if probe then probe:close() end
    if checked~=data then return nil,"could not verify completion archive" end
    -- On Windows rename won't replace the inactive generation. Keep the
    -- current slot intact even if deleting the inactive slot or rename fails.
    local removed,why,code=os.remove(path)
    if not removed and code~=2 then return nil,why end
    local ok,reason=os.rename(staging,path)
    if not ok then return nil,reason end
    self.rows,self.generation=rows,gen
    return true
end

-- Called on every full roster snapshot. Only changes ever go back to disk.
function Store:bind(raw,previewOnly)
    if not previewOnly then self.raw,self.live,self.records=nil,nil,nil end
    if not raw or type(raw.monsters)~="table" then return nil,"missing completion roster" end
    local live,records={},{}
    for _,m in ipairs(raw.monsters) do
        if type(m.id)~="string" or m.id=="" or live[m.id] then return nil,"ambiguous completion ID" end
        live[m.id]=m
        local r,known=find(self.rows[m.id],raw,m)
        m.completionUnverified=r and not known or nil
        if r and not r.removed then records[m.id]=r end
        m.buildSaveKey=raw.saveKey
        m.completionRemoved=r and r.removed or nil
        m.completed=records[m.id] and true or nil
        m.completionToken=token(records[m.id])
        m.archivedBuild=records[m.id] and records[m.id].build
    end
    if not previewOnly then self.raw,self.live,self.records=raw,live,records end
    return records
end

function Store:verified(m)
    if not self.live or self.live[m.id]~=m then return false end
    local r,known=find(self.rows[m.id],self.raw,m)
    return known and r==self.records[m.id]
end

-- A read-only F6 snapshot can be a different table from the last bound
-- roster. Verify its archive proof without changing the write context.
function Store:receiptMatches(raw,m)
    local r,known=find(self.rows[m.id],raw,m)
    return known and r and not r.removed and m.completionToken==token(r) and m.archivedBuild==r.build
end

local function change(self,m,action,value,choice,bridgeParent)
    if not self.live or self.live[m.id]~=m then return nil,"individual not in the current roster" end
    local id=m.id
    local old,known=find(self.rows[id],self.raw,m)
    if old and not known then return nil,"could not verify the individual's pedigree" end
    local key,blood=identity(self.raw,m)
    if not key then return nil,"individual identity unavailable" end
    local row={id=id,kind=m.kind,key=key,blood=blood}
    if action=="add" then
        if old and not old.removed then return true end
        if bridgeParent then
            if old or blood=="" then return nil,"unverified bridge birth" end
            row.bridgeParent,row.returnChoice=bridgeParent,choice
        elseif value then
            -- A manual removal survives rescans and even an active build.
            -- Only an explicit manual add (no build) clears this exclusion.
            if old and old.removed then return true end
            local copy=builds.copy({value})
            if not copy or copy[1].species~=m.kind then return nil,"invalid completed build" end
            row.build,row.choice=copy[1],choice
            require("build_intent").clear(row.build)
        end
    else
        if not old or old~=self.records[id] then return nil,"completion record unavailable" end
        if action=="remove" then row.removed=true
        else
            if value~=nil and (type(value)~="string" or #value<1 or #value>1024
                or value:sub(1,#bridgePrefix)==bridgePrefix) then return nil,"invalid comparison option" end
            if value==old.choice then return true end
            row.build,row.choice=old.build,value
            row.bridgeParent,row.returnChoice=old.bridgeParent,old.returnChoice
        end
    end
    local rows={}
    for k,v in pairs(self.rows) do rows[k]=v end
    rows[id]={row}
    for _,other in ipairs(self.rows[id] or {}) do
        if other~=old then table.insert(rows[id],other) end
    end
    local ok,err=publish(self,rows)
    if not ok then return nil,err end
    self.records[id]=not row.removed and row or nil
    m.completionRemoved=row.removed or nil
    m.completed=self.records[id] and true or nil
    m.completionToken=token(self.records[id])
    m.archivedBuild=self.records[id] and self.records[id].build
    return true
end

-- A legacy birth receipt has no saved rebuild token. Reconstruct it only
-- from a unique, non-revoked archive entry and the full parent evidence.
function Store:archivedToken(uid,raw,probe)
    local rows=self.rows[uid]
    if not (rows and #rows==1 and raw and probe and probe.id==uid
        and probe.parents and probe.grandparents and rows[1].blood~="") then return end
    local key,blood=identity(raw,probe)
    local r=rows[1]
    if key and blood and r.kind==probe.kind and r.key==key and r.blood==blood then return token(r) end
end

-- Preserve the comparison preference only for the exact parent approved
-- in this batch. Keep its historical row for restores of the previous save.
function Store:inherit(m,build,id,expected,bridge)
    if self.records[m.id] then return nil,"newborn already archived" end
    for _,record in ipairs(self.rows[id] or {}) do
        if expected and token(record)==expected then
            local choice=record.choice
            if record.bridgeParent then choice=record.returnChoice end
            local ok,why=change(self,m,"add",build,choice,bridge and expected)
            if not ok then return nil,why end
            if not m.completed or not self:verified(m) then return nil,"could not verify rebuilt individual" end
            return true
        end
    end
    return nil,"rebuild parent not in archive"
end

function Store:bridgeReceipt(raw,m,parent)
    if not (parent and self:receiptMatches(raw,m)) then return false end
    local r=find(self.rows[m.id],raw,m)
    return r and r.bridgeParent==parent and r.build==nil
end
function Store:add(m,build) return change(self,m,"add",build) end
function Store:remove(m) return change(self,m,"remove") end
function Store:choose(m,choice) return change(self,m,"choose",choice) end

return Store
