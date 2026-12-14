-- A successful native query describes these two individuals, in this order.
-- Pack whole rows as strings; retaining a Lua table per pair would be costly
-- for 499,500 pairs. Offset zero means unqueried; an empty offer is evidence.
local tr=require("synth_locale").t
local safety=require("parent_policy")
local M={}
local packedOffset="<I4"
local memoryLimit=16*1024*1024

local function matches(old,s,room)
    if not old or old.session~=s.raw.pairSession or old.room~=room or old.save~=s.raw.saveKey
        or old.db~=s.db or old.single~=s.children or old.batch~=s.childrenBatch then return false end
    -- A rolled-back bestiary in a still-resident menu is a different state.
    for id in pairs(old.registered) do if not s.raw.registered[id] then return false end end
    return true
end

function M.begin(s,cache,room)
    if not s.raw.pairSession or not room or s.onlyPairs or s.resume then return end
    local old=cache.edges
    if not matches(old,s,room) then cache.edges=nil;old=nil end
    local bank={room=room,session=s.raw.pairSession,save=s.raw.saveKey,db=s.db,single=s.children,
        batch=s.childrenBatch,order={},parent={},rows={},registered={},size=0}
    for id in pairs(s.raw.registered) do bank.registered[id]=true end
    if old then
        bank.words,bank.codes=old.words,old.codes
    else
        bank.words,bank.codes={},{}
        for id in pairs(s.db.species) do
            local k=#bank.words+1
            if k>65535 then return end
            bank.words[k],bank.codes[id]=id,string.pack("<I2",k)
        end
    end
    local previous={}
    for i,m in ipairs(s.queryParents or s.eligible) do
        bank.order[m.id]=i
        if m.pairIdentity then
            local anc=s.raw.pedigree and s.raw.pedigree[m.id]
            local data={identity=m.pairIdentity,species=m.kind,level=m.level,plus=m.plus,
                first=anc and anc[1],second=anc and anc[2]}
            bank.parent[m.id]=data
            local p=old and old.parent[m.id]
            if p and p.identity==data.identity and p.species==data.species and p.level==data.level
                and p.plus==data.plus and p.first==data.first and p.second==data.second then
                previous[m.id]=old.order[m.id]
            end
        end
    end
    local work={bank=bank,old=old,previous=previous}
    local parents=s.queryParents or s.eligible
    if not old or #parents<=240 or not s.input.smart or s.goal then return work end
    -- Periodically rebuild packed dictionaries so edits cannot accumulate
    -- unreachable payload from older versions of a row.
    if (old.copied or 0)>=8 then return work end
    local band,through={},{}
    local filter=s.input.parentContext
    for i=#parents,1,-1 do
        local m=parents[i]
        local prior=previous[m.id]
        if prior then band[i]=safety.replayBand(filter.originalById[m.id],filter.policy,filter.quota) end
        if band[i]~=nil then
            local nextParent=parents[i+1]
            if band[i+1]==band[i] and nextParent and previous[nextParent.id]==prior+1 then
                through[i]=through[i+1]
            else through[i]=i end
        end
    end
    work.band,work.through=band,through
    return work
end

local function flush(w)
    if not w.current then return end
    local offsets,data=table.concat(w.offsets),table.concat(w.data)
    w.bank.rows[w.current]={offsets=offsets,data=data,dense=w.dense}
    w.bank.size=w.bank.size+#offsets+#data
    w.current=nil
end

local function startRow(w,i,uid)
    if w.current==i then return true end
    flush(w)
    if w.bank.size>=memoryLimit then return false end
    w.current,w.offsets,w.data,w.inRow,w.endOffset,w.last=i,{},{},{},1,i
    w.dense=true
    w.source=nil
    if w.through then
        local row=w.old.rows[w.previous[uid]]
        if row and row.dense and w.bank.size+#row.data<memoryLimit then
            w.source=row
            w.data[1],w.endOffset=row.data,#row.data+1
            w.bank.copied=(w.old.copied or 0)+1
        end
    end
    return true
end

local function fillGap(w,j)
    if j>w.last+1 then
        w.offsets[#w.offsets+1]=string.rep("\0",4*(j-w.last-1))
        w.dense=false
    end
end

local function remember(w,pair,choices)
    local bank=w.bank
    if not bank.parent[pair[1]] or not bank.parent[pair[2]] then return end
    local i,j=bank.order[pair[1]],bank.order[pair[2]]
    if not startRow(w,i,pair[1]) then return end
    if j<=w.last or bank.size+w.endOffset+4*(j-i)>=memoryLimit then return end
    local parts={string.pack("<I2",#choices)}
    for _,id in ipairs(choices) do
        local code=bank.codes[id]
        if not code then return end
        parts[#parts+1]=code
    end
    local key=table.concat(parts)
    local pos=w.inRow[key]
    if not pos then
        pos=w.endOffset
        if bank.size+pos+#key+4*(j-i)>memoryLimit then return end
        w.data[#w.data+1]=key
        w.endOffset=pos+#key
        w.inRow[key]=pos
    end
    fillGap(w,j)
    w.offsets[#w.offsets+1]=string.pack(packedOffset,pos)
    w.last=j
end

-- Skip per-pair filtering, native dispatch and repacking on contiguous
-- stretches with proven identities, ordinary eligibility and complete native
-- results. Fresh edges are still passed to the global planner in scan order.
function M.replayRun(s,limit,resolve)
    local w=s.edgeWork
    if not w or not w.through or not s.input.sparseCleanup then return 0 end
    local i,j=s.i,s.j
    if w.band[i]==nil or w.band[i]~=w.band[j] then return 0 end
    local parents=s.queryParents or s.eligible
    local a,b=parents[i].id,parents[j].id
    local oldI,oldJ=w.previous[a],w.previous[b]
    if oldJ<=oldI then return 0 end
    local row=w.old.rows[oldI]
    if not row or not row.dense then return 0 end
    local slot=(oldJ-oldI-1)*4+1
    local count=math.min(limit,w.through[j]-j+1,(#row.offsets-slot+1)//4)
    if count<=0 then return 0 end

    if w.readRow~=row then w.readRow,w.resolved=row,{} end
    local offers=s.input.pairs
    for k=j,j+count-1 do
        local pos=string.unpack(packedOffset,row.offsets,slot+4*(k-j))
        local children=w.resolved[pos]
        if not children then
            local keys={}
            local n,offset=string.unpack("<I2",row.data,pos)
            for t=1,n do
                local code
                code,offset=string.unpack("<I2",row.data,offset)
                keys[t]=w.old.words[code]
            end
            local err
            children,err=resolve(s,keys)
            if not children then return nil,err end
            w.resolved[pos]=children
        end
        if #children>0 then offers[#offers+1]={a=a,b=parents[k].id,children=children} end
    end
    if startRow(w,i,a) and w.source==row and j>w.last and
        w.bank.size+w.endOffset+4*(j+count-1-i)<=memoryLimit then
        fillGap(w,j)
        w.offsets[#w.offsets+1]=row.offsets:sub(slot,slot+4*count-1)
        w.last=j+count-1
    end
    s.j=j+count
    if s.j>#parents then s.i,s.j=i+1,i+2 end
    s.checked=s.checked+count
    s.pairCacheHits=(s.pairCacheHits or 0)+count
    s.bulkPairHits=(s.bulkPairHits or 0)+count
    return count
end

local function restore(w,pair)
    if not w.old then return end
    local i,j=w.previous[pair[1]],w.previous[pair[2]]
    if not i or not j or i>=j then return end
    local r=w.old.rows[i]
    local slot=(j-i-1)*4+1
    if not r or slot>#r.offsets then return end
    local pos=string.unpack(packedOffset,r.offsets,slot)
    if pos==0 then return end
    local n,offset=string.unpack("<I2",r.data,pos)
    local result={}
    for k=1,n do
        local id
        id,offset=string.unpack("<I2",r.data,offset)
        result[k]=w.old.words[id]
    end
    return result
end

local function native(s,pairs)
    s.queryCalls=s.queryCalls+1
    s.nativePairReads=(s.nativePairReads or 0)+#pairs
    local results,err
    if s.childrenBatch then results,err=s.childrenBatch(pairs)
    else
        local one
        one,err=s.children(pairs[1][1],pairs[1][2])
        if one then results={one} end
    end
    if not results then return nil,err end
    if #results~=#pairs then return nil,tr("配种候选的批次不完整", "Incomplete batch of possible offspring.") end
    for _,row in ipairs(results) do
        if type(row)~="table" then return nil,tr("配种候选缺失", "Missing synthesis candidates.") end
    end
    return results
end

function M.query(s,pairs)
    local w=s.edgeWork
    if not w then return native(s,pairs) end
    local results,miss,positions={},{},{}
    for i,pair in ipairs(pairs) do
        local choices=restore(w,pair)
        if choices then
            results[i]=choices
            s.pairCacheHits=(s.pairCacheHits or 0)+1
        else
            miss[#miss+1]=pair
            positions[#miss]=i
        end
    end
    if #miss>0 then
        local found,err=native(s,miss)
        if not found then return nil,err end
        for i,choices in ipairs(found) do results[positions[i]]=choices end
    end
    for i,pair in ipairs(pairs) do remember(w,pair,results[i]) end
    return results
end

function M.finish(s,cache)
    local w=s.edgeWork
    if w then
        flush(w)
        cache.edges=w.bank
        s.edgeWork=nil
    end
end
return M
