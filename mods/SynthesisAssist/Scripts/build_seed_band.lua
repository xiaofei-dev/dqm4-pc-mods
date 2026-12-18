-- Target evidence is separate from the price of a particular pair.
-- A replayed fallback may give a working ceiling without proving a
-- positive minimum. Never infer a budget from a failed pair or scan.
local budget=require("build_seed_mode")
local peak=require("build_peak")
local limits=require("build_limits")
local M={}

-- A stock comparison is conditional evidence for this training model.
-- Retain only the two endpoints, never UIDs or permission to spend an
-- individual. Completing a batch can remove both parents from the ranch.
-- Do not let that event move the target upward on the following scan.
local known={}
local custom={}
local function signature(p,slot)
    if not (p and p.buildMaxPlus and slot) then return end
    local b=p.builds and p.builds[slot]
    local cap=p.buildCaps and p.buildCaps[slot]
    if not (b and b.focus and b.size and b.species and cap and cap.rank and cap.cap)
        or b.rework or b.bridgeKind then return end
    local kind=peak.catalogKey(b.species,p.buildFamilies)
    if type(kind)~="string" or cap.key and peak.catalogKey(cap.key,p.buildFamilies)~=kind then return end
    return table.concat({kind,b.size,b.focus,b.secondary or 0},"/"),b,cap
end

local function profile(p,slot)
    if not p or p.buildSeedMode~="best" then return end
    local id,_,cap=signature(p,slot)
    if id then return table.concat({id,cap.rank,cap.cap},"/") end
end

function M.reference(p,slot)
    if not p or p.buildSeedMode~="best" and p.buildSeedMode~="strict" then return end
    local id,b,cap=signature(p,slot)
    if not id then return end
    local band=require("seed_route_data")[id]
    if not band and p.buildSeedMode=="best" and budget.evidence(p,slot) then
        band=require("seed_band_data")[id]
    end
    if not band then
        band=custom[id]
        local prior=band and known[profile(p,slot)]
        if prior and prior.high<band.high then return end
    end
    if not band or band.rank~=cap.rank or band.cap~=cap.cap
        or band.primary~=limits.score(b,p.buildFamilies)
        or band.secondary~=require("build_dual").target(b,p.buildFamilies)
        or math.type(band.low)~="integer" or math.type(band.high)~="integer"
        or band.low<0 or band.high<band.low then return end
    -- A strictly positive minimum requires an independent zero exclusion.
    -- A replayed range starting at zero is different. Its lower endpoint
    -- remains zero and only Best can accept its nonzero birth rolls.
    if band.high==0 then return band,id end
    if p.buildSeedMode~="best" then return end
    if band==custom[id] and band.conditional and band.low==0 and band.steps then return band,id end
    -- Only a solver result for this profile can carry a provisional
    -- ceiling. A lookup table or an expensive ranch pair cannot opt in.
    if band==custom[id] and band.provisional and band.low>0 and not band.conditional then
        return band,id
    end
    local floor=require("build_seed_floor").minimum(p,slot)
    if floor>0 and floor<=band.low then return band,id end
end

-- Only a deliberate search constructs missing stat templates. UI reads,
-- field warmups, individual pair checks and batch validation are lookups.
-- A cancelled scan may cache a complete profile but never a partial route.
function M.prepare(scan,deadline)
    local p=scan.input.parentContext and scan.input.parentContext.policy
    if not (p and p.buildMaxPlus and p.builds and scan.raw and scan.raw.nativeRoster
        and scan.raw.pairSession and not scan.idleIndex and not p.onlyTwoSkills
        and (p.buildSeedMode=="best" or p.buildSeedMode=="strict")) then return true end
    if not scan.seedWorker then
        local pending,done={},{}
        for _,slot in pairs(p.buildLocks or {}) do done[slot]=true end
        for slot=1,4 do
            local id,b,cap=signature(p,slot)
            if id and not done[slot] and custom[id]==nil and not require("seed_route_data")[id]
                and not require("seed_band_data")[id] and cap.rank==limits.rank(b.species,p.buildFamilies)
                and cap.cap==require("synthesis_priorities").cap(cap.rank) then
                pending[#pending+1]={id=id,kind=peak.catalogKey(b.species,p.buildFamilies),
                    size=b.size,focus=b.focus,secondary=b.secondary}
            end
        end
        if #pending==0 then return true end
        scan.seedWorker=coroutine.create(function()
            local function pulse() if os.clock()>=scan.seedDeadline then coroutine.yield() end end
            for _,v in ipairs(pending) do
                if custom[v.id]==nil then
                    local row=require("build_seed_custom").solve(v.kind,v.size,v.focus,v.secondary,pulse)
                    if row and not require("build_seed_replay").verify(v.id,row,pulse) then row=nil end
                    custom[v.id]=row or false
                end
                if custom[v.id] then scan.seedRebind=true end
            end
        end)
    end
    scan.seedDeadline=deadline
    local ok,why=coroutine.resume(scan.seedWorker)
    if ok and coroutine.status(scan.seedWorker)=="suspended" then return false end
    scan.seedWorker,scan.seedDeadline=nil,nil
    if not ok then return nil,tostring(why) end
    return true
end

function M.refresh(p,monsters,pulse)
    if p.buildSeedMode~="best" or not p.buildMaxPlus or not monsters or #monsters<2 then return end
    for slot in pairs(p.builds or {}) do
        local key=profile(p,slot)
        if key and not M.reference(p,slot) then
            local frontier=require("build_seed_frontier")
            local r=frontier.select(p,slot,monsters,pulse)
            if r and frontier.better(r,known[key]) and (not known[key] or r.high<=known[key].high) then
                known[key]={low=r.low,high=r.high,floor=r.floor}
            end
        end
    end
end

function M.target(p,slot)
    local r=M.reference(p,slot)
    if r then return r end
    return known[profile(p,slot)]
end

function M.ceiling(p,slot)
    local band=M.target(p,slot)
    return band and band.high or nil
end

function M.accepts(p,slot,total,count,largest)
    return budget.accepts(budget.mode(p),count,largest,total,M.ceiling(p,slot))
end

function M.rows(p,slot,rows)
    local count,largest,total=budget.count(rows)
    return M.accepts(p,slot,total,count,largest)
end

-- All nonzero outcomes inside the goal range have the same rank. A
-- natural six-stat result keeps priority even with a positive reference.
function M.rank(p,slot,cost)
    if p.buildSeedMode=="best" and cost and cost>0 and cost<=(M.ceiling(p,slot) or 0) then return 1 end
    return cost
end

return M
