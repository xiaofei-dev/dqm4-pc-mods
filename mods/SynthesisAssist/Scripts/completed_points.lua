-- Only a saved graduation target authorizes SP use. A manual archive entry
-- or a comparison preset can change the view but cannot spend points.
local roster=require("roster")
local builds=require("build_roster")
local peak=require("build_peak")
local M={}

local function spend(raw,m,build,db)
    local goals=builds.copy({build},db)
    if not (goals and build.focus and builds.match(goals,{m})[1]==m.id) then
        return nil,"completed skill target is unavailable"
    end
    local policy={builds=goals,buildMaxPlus=true}
    builds.setCaps(policy,db)
    local check=peak.check(policy,1,m)
    if not (check and check.met) then return nil,"completed lineage or enhancement changed" end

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
    for _,m in ipairs(raw.monsters) do
        local record=store.records[m.id]
        if (not id or id==m.id) and m.completed and m.favorite==true and m.pairIdentity
            and not require("build_rework").slot(builds,m)
            and record and record.build and store:verified(m) and math.type(m.unspent)=="integer" and m.unspent>0 then
            local ok,n,why=pcall(spend,raw,m,record.build,db)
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
