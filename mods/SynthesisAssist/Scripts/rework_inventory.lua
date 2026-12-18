-- A scan can count a training item only when consent, settings and a live
-- inventory agree. Batch holds are advisory and never change native inventory.
local M={}
local function inventory(raw)
    if not (raw and (raw.nativeRoster or raw.itemRoster) and raw.pairSession and raw.monsters) then return end
    for _,m in ipairs(raw.monsters) do
        if m.pairIdentity then
            local ok,bag=pcall(require("roster").items,raw,m)
            if ok and type(bag)=="table" then return bag end
            return
        end
    end
end
local function available(bag,key,n)
    return bag and math.type(bag[key])=="integer" and bag[key]>=n or false
end

-- A material carries the goal's nature. Only enlarge it when the same
-- individual gains potential without sacrificing any of the six stats.
function M.material(b,m,map)
    local target={size=b.size,focus=b.focus}
    local peak=require("build_peak")
    local nature=peak.targetNature(b.focus)
    if not (nature and m and m.kind and m.parents and m.grandparents
        and math.type(m.plus)=="integer" and m.plus>=0 and m.plus<=100) then return target end
    local key=peak.catalogKey(m.kind,map)
    local better,worse=false,false
    for i=1,6 do
        local score=peak.score(i,m.parents,m.grandparents,map)
        local s=peak.limit(key,i,"S",m.plus,score,nature)
        local l=peak.limit(key,i,"L",m.plus,score,nature)
        if not s or not l or s<=0 or l<=0 then return target end
        better,worse=better or l>s,worse or l<s
    end
    if better and not worse then target.size="L"
    elseif m.size=="S" or m.size=="L" then target.size=m.size end
    return target
end

-- Forecast only. A live birth still requires a new inventory read and
-- the selected batch's remaining final claims before each item is used.
function M.canMaterial(p,b,profile,finalSlot)
    local stock=p and p.materialItems
    if not (stock and b and profile) then return end
    local peak=require("build_peak")
    local target=finalSlot and b or M.material(b,profile,p.buildFamilies)
    local nature=peak.targetNature(target.focus)
    local size=target.size
    local needSize,needBook=1,1
    for slot=1,4 do
        local other=p.builds and p.builds[slot]
        if other and other~=b and slot~=finalSlot and other.focus then
            if other.size==size then needSize=needSize+1 end
            if peak.targetNature(other.focus)==nature then needBook=needBook+1 end
        end
    end
    if size==profile.size or profile.party or profile.reserve or not available(stock,size,needSize) then size=nil end
    if nature==profile.personality or not available(stock,nature,needBook) then nature=nil end
    return size,nature
end

function M.scan(p,settings,raw)
    p.materialItems=nil
    if not p.reworkItems then return end
    local proof,requested={},{}
    local ordinary=true
    local bag=settings.monsterConsent and (settings.buildAutoNature~=false or settings.buildAutoSize~=false)
        and inventory(raw)
    -- Store a new, filtered count snapshot. The field cache compares
    -- reworkItems, including changes above the binary final thresholds.
    if bag then
        local counts={}
        local function remember(key)
            if available(bag,key,1) then counts[key]=bag[key] end
        end
        if settings.buildAutoSize~=false then remember("S"); remember("L") end
        if settings.buildAutoNature~=false then
            for i=1,6 do remember(require("build_peak").targetNature(i)) end
            if p.buildSeedMode=="best" then
                for _,key in ipairs(require("build_birth").natures) do remember(key) end
            end
        end
        p.materialItems,proof.materialItems=counts,counts
    end
    -- Do not promise the same last book to two concurrent rebuilds.
    local function check(key,enabled)
        if not key or enabled==false then return false end
        requested[key]=(requested[key] or 0)+1
        return available(bag,key,requested[key])
    end
    for slot=1,4 do
        local b=p.builds[slot]
        if b and (b.rework or b.fresh) then ordinary=false end
        if b and b.focus and (b.rework or b.fresh) then
            local nature=require("build_peak").targetNature(b.focus)
            proof[slot]={observed=true,nature=check(nature,settings.buildAutoNature),size=check(b.size,settings.buildAutoSize)}
        elseif b and b.focus then
            -- The ordinary slot can use surplus, not require it at F9.
            proof[slot]={observed=true,nature=false,size=false}
        end
    end
    -- Field-only training reports without an inventory snapshot can still
    -- refer to ordinary builds when no item is available for any of them.
    if ordinary and not (p.materialItems and next(p.materialItems)) then proof.unfundedOrdinary=true end
    p.reworkItems=proof
end

-- A previous pair may have spent the last item. Recheck only assumptions
-- that were included in this specific review before submitting a birth.
function M.atBirth(p,slot,m)
    local forecast=p.reworkItems and p.reworkItems[slot]
    if forecast then
        return {[slot]={nature=forecast.nature,size=forecast.size and not (m.party or m.reserve)}}
    end
    return p.reworkItems
end

-- The index points to the next pair. A selected final that required an
-- item at review has priority. Spare stock can also cover other selected
-- finals, but losing optional stock must not cancel their submission.
function M.pending(job,requiredOnly)
    local p=job and job.policy
    if not (p and p.reworkItems and job.rows and job.index and job.index<=#job.rows) then return end
    local held,claimed,optional={},{},{}
    local function add(t,key)
        if key then t[key]=(t[key] or 0)+1 end
    end
    local function count(key,required,i)
        if required then
            add(claimed,key)
            if i>=job.index then add(held,key) end
        elseif not requiredOnly and i>=job.index and available(p.materialItems,key,1) then
            add(optional,key)
        end
    end
    -- The immediately preceding row is being adjusted now and may
    -- still need its own reviewed item. Older rows no longer own stock.
    for i=math.max(1,job.index-1),#job.rows do
        local row=job.rows[i]
        local slot=row.buildFinal and not row.intermediate and row.buildSlot
        local proof=slot and p.reworkItems[slot]
        local b=slot and p.builds[slot]
        if b and b.focus then
            count(require("build_peak").targetNature(b.focus),proof and proof.nature,i)
            count(b.size,proof and proof.size,i)
        end
    end
    for key,n in pairs(optional) do
        local free=p.materialItems[key]-(claimed[key] or 0)
        if free>0 then held[key]=(held[key] or 0)+math.min(free,n) end
    end
    return held
end

function M.valid(p,raw,slot,job)
    local flags=p.reworkItems and p.reworkItems[slot]
    if not flags or not (flags.nature or flags.size) then return true end
    local b=p.builds[slot]
    if not b then return false end
    local bag=inventory(raw)
    local held=M.pending(job,true) or {}
    local function enough(key) return available(bag,key,held[key] or 1) end
    return (not flags.nature or enough(require("build_peak").targetNature(b.focus)))
        and (not flags.size or enough(b.size))
end
function M.same(a,b)
    if a==b then return true end
    if not a or not b then return (a or b).unfundedOrdinary==true end
    local first,second=a.materialItems,b.materialItems
    if first~=second then
        if not first or not second then return false end
        for k,v in pairs(first) do if second[k]~=v then return false end end
        for k,v in pairs(second) do if first[k]~=v then return false end end
    end
    for slot=1,4 do
        local x,y=a[slot],b[slot]
        if (x and x.nature)~=(y and y.nature) or (x and x.size)~=(y and y.size) then return false end
    end
    return true
end
return M
