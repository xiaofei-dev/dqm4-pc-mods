-- A reference route is advisory. Only the precise stage, species and pair
-- confirmed in the build preview can select a different training profile.
local peak=require("build_peak")
local band=require("build_seed_band")
local M={}

-- Only a verified shortcut may release provisional materials. If the
-- native trial fell through, keep the pending route out of cleanup.
function M.bindFallback(scan,builds)
    local pending=scan.buildFallback
    scan.buildFallback=nil
    if not builds then return end
    local p=scan.input.parentContext.policy
    -- A guide or pedigree branch can have trainees without a seed route.
    -- Carry those IDs through cached scans and the independent batch check.
    for slot,report in pairs(scan.buildReport or {}) do
        if report.held and next(report.held) and not report.finished then
            p.buildFallback=p.buildFallback or {}
            p.buildFallback[slot]={held=report.held}
        end
    end
    for slot,held in pairs(pending or {}) do
        local report=scan.buildReport[slot]
        local receipt=require("build_receipts").finish(p.builds[slot],report)
        local pin=receipt and receipt.finish
        if pin and require("build_rework").freshFits(p,slot,scan.byId[pin.a],scan.byId[pin.b]) then
            p.buildFallback=p.buildFallback or {}
            pin.held=held
            p.buildFallback[slot]=pin
        elseif scan.resume or not (report and (report.seedRoute or report.finished)) then
            -- A different slot can win the proposed finisher during
            -- matching. A progress pair cannot retire the training plan.
            p.buildFallback=p.buildFallback or {}
            local active=p.buildFallback[slot]
            if active then
                for uid in pairs(active.held) do held[uid]=true end
            end
            for uid in pairs(held) do builds.held[uid]=true end
            p.buildFallback[slot]={held=held}
        end
    end
    -- A trainee can leave the waiting list because it became a parent.
    -- Removing that row must not resurrect a previous ordinary offer.
    for _,row in ipairs(builds.rows or {}) do
        local slot=row.buildSlot
        if slot then
            p.buildFallback=p.buildFallback or {}
            local guard=p.buildFallback[slot] or {held={}}
            guard.parents=guard.parents or {}
            guard.parents[row.a],guard.parents[row.b]=true,true
            p.buildFallback[slot]=guard
        end
    end
end

-- A checked terminal pair can retire its provisional material route.
-- Cleanup may spend those exact individuals only *after* the pair. A
-- filter, a different parent, or a reordered review cannot retire it.
function M.fallbackConflicts(policy,rows,invalid)
    if not (policy and policy.buildFallback) then return invalid end
    for slot,route in pairs(policy.buildFallback) do
        local released=false
        for _,r in ipairs(rows) do
            if type(r)=="table" and r.a and r.b then
                if r.buildSlot==slot and r.buildFinal==true and r.a==route.a and r.b==route.b
                    and r.species==route.species then released=true end
                -- Deselecting a build does not lend its parents to another
                -- slot. An old review can name them in either parent order.
                if r.buildSlot~=slot and not r.wantedTarget and (
                    route.parents and (route.parents[r.a] or route.parents[r.b])
                    or not released and (route.held[r.a] or route.held[r.b])) then
                    invalid=invalid or {}
                    invalid[r.a]=slot
                end
            end
        end
    end
    return invalid
end

-- The native V line is optional and independent of generation and pedigree.
-- Preserve the exact ordered measurements that justified this material pair.
function M.measure(a,b)
    if not a or not b or a.level~=100 or b.level~=100 then return end
    local values={}
    for _,m in ipairs({a,b}) do
        if type(m.baseStats)~="table" then return end
        for i=1,6 do
            local v=m.baseStats[i]
            if math.type(v)~="integer" or v<1 or v>9999 then return end
            values[#values+1]=v
        end
    end
    return table.concat(values,",")
end

-- A donor-only reference step has no mandatory talents to carry. It may
-- never spend the reserve allowance granted to a build's talent carrier.
function M.optional(row)
    return row.seedStep and not next(row.buildRequired or {})
end

-- The left branch carries the exact requested talents through the final
-- recipe. The other branches must never spend its individual.
function M.branch(steps)
    local path,source={},#steps
    while type(source)=="number" and steps[source] and not path[source] do
        path[source]=true
        source=steps[source].left
    end
    return path,source
end

-- Some pedigrees require two other species. First move the talents
-- onto the retained founder of that branch, then price it as a real
-- adult. Never give a different build a claim on this individual.
function M.transfer(p,slot)
    local route=band.reference(p,slot)
    if not route then return end
    local steps=route.steps
    local path,root=M.branch(steps)
    if root~=steps[#steps].kind and path[1] and steps[1].kind==root then return root end
end

local function match(p,row,left,right)
    local i,slot=row.seedStep,row.buildSlot
    if math.type(i)~="integer" or i<1 or math.type(slot)~="integer" or row.buildFinal~=false
        or row.bridge or row.reworkParent or row.reworkToken or row.reworkFresh
        or not left or not right or not p.builds then return end
    local goal=p.builds[slot]
    if not goal or row.buildTarget~=goal.species or goal.rework or goal.bridgeKind then return end
    local route=band.reference(p,slot)
    local steps=route and route.steps
    local step=steps and i<#steps and steps[i]
    local map=p.buildFamilies
    if not step or step.kind~=peak.catalogKey(row.species,map) then return end
    local function species(source)
        if type(source)=="string" then return source end
        if math.type(source)=="integer" and source>0 and source<i and steps[source] then
            return steps[source].kind
        end
    end
    local x,y=species(step.left),species(step.right)
    local a,b=peak.catalogKey(left,map),peak.catalogKey(right,map)
    if x and y and (x==a and y==b or x==b and y==a) then return step end
    if i==1 and M.transfer(p,slot)==x then
        local target=steps[#steps].kind
        if a==x and b==target or b==x and a==target then return step end
    end
end

function M.validate(p,row,a,b)
    if not a or not b or a.id~=row.a or b.id~=row.b or a.id==b.id
        or a.completed or b.completed or a.completionUnverified or b.completionUnverified then return end
    local step=match(p,row,a.kind,b.kind)
    if step and p.seedCarriers then
        local left,right=p.seedCarriers[a.id],p.seedCarriers[b.id]
        if left or right then
            if left and right or (left or right)~=row.buildSlot then return end
            local spine=M.branch(band.reference(p,row.buildSlot).steps)
            if not spine[row.seedStep] then return end
            for _,id in ipairs(p.builds[row.buildSlot].skills) do
                if not (row.buildRequired or {})[id] then return end
            end
        end
    end
    if step and row.seedStep==1 and row.species~=row.buildTarget
        and (a.kind==row.buildTarget or b.kind==row.buildTarget) and M.transfer(p,row.buildSlot) then
        local origin=a.kind==row.buildTarget and a or b
        local held={}
        for _,s in ipairs(origin.skills or {}) do held[s.id]=true end
        for _,id in ipairs(p.builds[row.buildSlot].skills) do
            if not held[id] or not (row.buildRequired or {})[id] then return end
        end
    end
    return step
end

function M.placed(p,row,m)
    if m.kind==row.species and m.parents then return match(p,row,m.parents[1],m.parents[2]) end
end

return M
