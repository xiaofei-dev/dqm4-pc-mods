-- Only a saved graduation target authorizes SP use. A manual archive entry
-- or a comparison preset can change the view but cannot spend points.
local roster=require("roster")
local authority=require("training_authority")
local M={keptOriginal=authority.keptOriginal,matchesArchive=authority.matchesArchive}

local function spend(raw,m,store,db,builds,log)
    local build,err,skip=authority.target(raw,store,m,db,builds)
    if not build then
        if err then return nil,err end
        if log and skip then log("completed SP skipped: "..skip) end
        return 0
    end

    local byKey,ordered={},{}
    for _,s in ipairs(m.skills) do
        local cap=db.maxPoints and db.maxPoints[s.id]
        if byKey[s.id] or math.type(cap)~="integer" or math.type(s.points)~="integer"
            or s.points<0 or s.points>cap then return nil,"invalid completed talent or cap" end
        byKey[s.id]={id=s.id,points=s.points,add=0}
    end
    -- Birth slot order may differ from the user's top-to-bottom priorities.
    local left=m.unspent
    for _,id in ipairs(build.skills) do
        local t=byKey[id]
        t.requested=true
        t.add=math.min(left,db.maxPoints[id]-t.points)
        left=left-t.add
        ordered[#ordered+1]=t
    end
    local spent=m.unspent-left
    if spent==0 then return 0 end
    -- The native proof includes every slot, even unrequested talents.
    for _,s in ipairs(m.skills) do
        local t=byKey[s.id]
        if not t.requested then ordered[#ordered+1]=t end
    end
    local row,why=roster.allocationRow(m.id,{unspent=m.unspent,skills=ordered})
    if not row then return nil,why end
    local proof=roster.completedPointProof(raw,m)
    if not proof then return nil,"missing completed skill proof" end
    -- True means the bridge verified the entire 40-byte live bank against
    -- the native projection, including the exact reduction in available SP.
    local confirmed,err=roster.invoke("roster_completed_points",proof..row)
    if confirmed~=true then return nil,err or "completed skill allocation was not verified" end
    for _,s in ipairs(m.skills) do s.points=s.points+byKey[s.id].add end
    m.unspent=left
    return spent
end

function M.apply(raw,store,db,log,id,builds)
    if not (raw and (raw.nativeRoster==true or raw.itemRoster==true)
        and raw.pairSession and store and store.records) then return true,0 end
    local total=0
    for _,m in ipairs(authority.candidates(raw,id)) do
        if math.type(m.unspent)=="integer" and m.unspent>0 then
            local ok,n,why=pcall(spend,raw,m,store,db,builds,log)
            if not ok or not n then
                local err=tostring(ok and why or n)
                if log then log("completed SP stopped: "..err) end
                return nil,err
            end
            total=total+n
        end
    end
    if total>0 and log then log("completed SP verified: "..total) end
    return true,total
end

return M
