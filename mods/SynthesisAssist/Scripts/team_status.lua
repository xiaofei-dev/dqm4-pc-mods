-- Read-only recommendation badges. The planner deliberately prefers a
-- protected individual, while the browser should show the closest living
-- copy. Never feed this assignment back into locks or synthesis.
local peak=require("build_peak")
local growth=require("build_growth")
local M={}

local function missingTalents(b,m)
    local missing={}
    for i,wanted in ipairs(b.skills) do
        local found=false
        for _,s in ipairs(m.skills or {}) do
            if s==wanted or type(s)=="table" and s.id==wanted then
                found=true
                break
            end
        end
        if not found then missing[#missing+1]=i end
    end
    return missing
end

local function assess(p,i,m,accessory,cache)
    local b=p.builds[i]
    local missing=missingTalents(b,m)
    local skills=#missing==0
    local c=skills and peak.check(p,i,m)
    -- At Lv.100 the cost is measured on all six naked stats. A partial
    -- reading has nil cost. Neither a birth estimate nor a lock suffices.
    -- Every strict match for this UID has its actual size and nature, so
    -- repeated portraits can share the measurement within this pass.
    local pending=c and b.secondary and (not c.secondaryMet or m.completionUnverified) or false
    local measurable=c and c.strict and m.level==100 and not m.completionUnverified
    if measurable and cache.full==nil then cache.full=growth.trainingCost(m,p,i)==0 end
    local full=measurable and cache.full
    local equipped,gear=require("team_equipment").check(m,accessory)
    local status={kind=full and "full" or skills and "training" or "owned",
        uid=m.id,scanned=true,equipped=equipped==true,gear=gear,missingTalents=missing,secondaryPending=pending}
    -- Compare totals in priority order. On ties keep higher-grade badges
    -- towards the left of identical lineups, then prefer stable UIDs.
    local grade=full and (equipped and 6 or 5) or c and c.strict and 4
        or c and c.met and 3 or skills and 2 or 1
    return {status=status,quality={
        full and 1 or 0,skills and 1 or 0,1,full and equipped and 1 or 0,
        c and c.met and 1 or 0,c and c.strict and 1 or 0,#b.skills-#missing,
        c and c.score or 0,c and c.secondaryScore or 0,m.plus or 0,equipped and 1 or 0,
        grade << (3*(4-i)),
    }}
end

-- A completed comparison is pinned to this specific UID. Do not ask the
-- team allocator to substitute a better copy from the same roster.
function M.individual(m,b,db,accessory)
    if not (m and b and m.kind==b.species) then return end
    local policy={builds={b}}
    require("build_roster").setCaps(policy,db)
    local status=assess(policy,1,m,accessory,{}).status
    -- A pinned comparison may have missing talents as well as a missing
    -- lineage. Keep this extra check off the team assignment hot path.
    if b.secondary and status.kind=="owned" then
        local side=require("build_secondary").describe(b,policy.buildFamilies,m)
        status.secondaryPending=not (side and side.met)
    end
    return status
end

local function better(from,extra,old)
    if not old then return true end
    for i,v in ipairs(extra) do
        local n=(from[i] or 0)+v
        if n~=old[i] then return n>old[i] end
    end
    return false
end

-- Four slots, at most sixteen subsets. Process each UID once, descending
-- through the masks so that one copy can never supply two portraits. This
-- also prevents an early partial match from taking a later perfect match.
function M.match(p,byId,accessories,scanned)
    local kinds,pool={},{}
    for _,b in ipairs(p.builds) do kinds[b.species]=true end
    for _,m in pairs(byId) do
        if kinds[m.kind] then pool[#pool+1]=m end
    end
    table.sort(pool,function(a,b) return a.id<b.id end)
    local best
    local states={[0]={quality={},slots={}}}
    for _,m in ipairs(pool) do
        local options,cache={},{}
        for i,b in ipairs(p.builds) do
            if m.kind==b.species then options[i]=assess(p,i,m,accessories[i],cache) end
        end
        for mask=(1<<#p.builds)-2,0,-1 do
            local from=states[mask]
            if from then
                for i=1,#p.builds do
                    local target=mask | (1<<(i-1))
                    local option,old=options[i],states[target]
                    if option and target~=mask and better(from.quality,option.quality,old and old.quality) then
                        local slots,quality={},{}
                        for j,s in pairs(from.slots) do slots[j]=s end
                        slots[i]=option.status
                        for j,v in ipairs(option.quality) do quality[j]=(from.quality[j] or 0)+v end
                        local nextState={slots=slots,quality=quality}
                        states[target]=nextState
                        if better(from.quality,option.quality,best and best.quality) then best=nextState end
                    end
                end
            end
        end
    end
    best=best or states[0]
    for i=1,#p.builds do
        if not best.slots[i] then
            best.slots[i]={kind="missing",scanned=scanned,equipped=false,gear="unknown"}
        end
    end
    return best.slots
end
return M
