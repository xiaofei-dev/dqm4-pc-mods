-- Observe only published searches, explicit selections and actual batch
-- transitions. A planned child never counts as an executed cross.
local trace=require("decision_log")
local M={}
local session,save,previous,serial=nil,nil,{},0
local planIds=setmetatable({},{__mode="k"})
local selections=setmetatable({},{__mode="k"})

-- The solver has already evaluated both choices. Never re-run its scoring
-- or retain the edge graph. A later override can discard this comparison.
local comparisons=setmetatable({},{__mode="k"})
function M.compared(s,slot,first,last)
    if not trace.enabled() then return end
    local bySlot=comparisons[s] or {}
    comparisons[s]=bySlot
    bySlot[slot]={a=last.edge.a,b=last.edge.b,x=first.edge.a,y=first.edge.b,
        from=first.remaining,to=last.remaining,
        why=last.quality>-10000 and "within_band"
            or last.stage~=first.stage and "better_stage"
            or first.preparing and not last.preparing and "less_preparation"
            or "lower_projected_gap"}
end

local function name(db,kind)
    local entry=db and db.species and db.species[kind]
    return entry and entry.name or kind
end
local function snapshot(s)
    local raw=s.raw or {}
    if raw.pairSession~=session or raw.saveKey~=save then
        session,save,previous=raw.pairSession,raw.saveKey,{}
        trace.emit("roster","reason","session_changed")
    end
    if not planIds[s] then
        serial=serial+1
        planIds[s]=serial
    end
    return planIds[s]
end
local function pair(s,phase,id,index,row)
    local by=s.byId or {}
    local a,b=by[row.a] or {},by[row.b] or {}
    trace.emit("pair","plan",id,"phase",phase,"index",index,"slot",row.buildSlot,
        "a",row.a,"a_name",name(s.db,a.kind),"a_lv",a.level,
        "b",row.b,"b_name",name(s.db,b.kind),"b_lv",b.level,
        "child",name(s.db,row.species),"target",name(s.db,row.buildTarget or row.wantedTarget),
        "step",row.seedStep,"intermediate",row.intermediate,"cost",row.cost)
end
local function reason(r,t,row,owner,protected)
    if owner then return "checked_finish_replaces_materials" end
    if protected then return "finish_not_selected" end
    if r.finished then return "completed" end
    if r.pendingDex then return "pending_registration" end
    if r.missingSkills then return "missing_skills" end
    if row and row.seedStep then return "seed_route_step" end
    if r.progress then return "improving_cost" end
    if r.cross then return "cross_species" end
    if row and row.buildFinal and r.pair and r.pair.final then return "target_pair" end
    if t and t.seedLoss then return "reserve_conflict" end
    if t then return "material_"..(t.mode or "pending") end
    if r.condition and r.condition.blocked then return "seed_condition_blocked" end
    if r.training then return "parent_training" end
    if r.replacement then return "replacement" end
    if row then return "build_pair" end
    if r.pair then return "not_selected" end
    return "no_verified_pair"
end
local function priority(s,id,slot,uid,role)
    local claim=s.claims and s.claims[uid]
    local item=claim and claim.items and claim.items[1]
    if not item then return end
    local target=item.path and item.path[1]
    local skill=s.db.skills and s.db.skills[target]
    trace.emit("priority","plan",id,"slot",slot,"uid",uid,"role",role,
        "reason","build_before_talent_reserve","tree",item.id,"reserve",skill and skill.name or target)
end

local function route(s,id,source,slot,goal,row,pin)
    local r=s.buildReport and s.buildReport[slot] or {}
    local owner=pin and row and row.buildFinal and pin.a==row.a and pin.b==row.b and pin.species==row.species
    local t=r.seedTask
    local why=reason(r,t,row,owner,pin and pin.a and not owner)
    local c=r.condition or {}
    local progress=type(r.progress)=="table" and r.progress or {}
    local state={a=row and row.a,b=row and row.b,child=row and row.species,uid=t and t.uid,
        target=goal.species,why=why,gen=s.prefsGeneration,cost=c.cost,threshold=t and t.threshold}
    local old=previous[slot]
    local mate=r.replacement or r.training and r or c
    if type(mate)~="table" then mate={} end
    state.left,state.right=mate.a,mate.b
    local changed=not old or old.a~=state.a or old.b~=state.b or old.target~=state.target
        or old.child~=state.child or old.uid~=state.uid or old.why~=why
        or old.left~=state.left or old.right~=state.right
        or old.cost~=state.cost or old.threshold~=state.threshold or old.gen~=state.gen
    if changed then
        local alt=comparisons[s] and comparisons[s][slot]
        if alt and (alt.a~=state.a or alt.b~=state.b) and (alt.a~=mate.a or alt.b~=mate.b) then alt=nil end
        trace.emit("route","plan",id,"source",source,"slot",slot,"goal",name(s.db,goal.species),
            "reason",why,"a",state.a,"b",state.b,"child",name(s.db,state.child),
            "task",state.uid,"level",state.threshold,"waiting_a",mate.a,"waiting_b",mate.b,
            "cost",state.cost,"ceiling",c.ceiling,"trained",c.trainedCost,
            "before",progress.before,"after",progress.after,"prev_reason",old and old.why,
            "prev_a",old and old.a,"prev_b",old and old.b,"prev_task",old and old.uid,
            "prev_gen",old and old.gen,"gen",state.gen,"prev_cost",old and old.cost,
            "prev_waiting_a",old and old.left,"prev_waiting_b",old and old.right,
            "preferred_for",alt and alt.why,"over_a",alt and alt.x,"over_b",alt and alt.y,
            "old_gap",alt and alt.from,"new_gap",alt and alt.to)
        if row then
            priority(s,id,slot,row.a,"parent")
            priority(s,id,slot,row.b,"parent")
        end
        previous[slot]=state
    end
    if pin and (changed or source=="selection") then
        for uid in pairs(pin.held or {}) do
            if not (pin.parents and pin.parents[uid]) then
                if changed and not owner then priority(s,id,slot,uid,"training") end
                trace.emit("hold","plan",id,"slot",slot,"uid",uid,"owner_a",pin.a,"owner_b",pin.b,
                    "result",owner and "conditional_release" or "protect","reason",why)
            end
        end
    end
    return changed
end

local function publish(source,s,rows,scope,action)
    local context=s.input and s.input.parentContext
    local p=context and context.policy or s.policy or {}
    local id=snapshot(s)
    local field=source=="field" or source=="background"
    local selected={}
    -- Every confirmation is self contained. Between previews only record
    -- rows whose inclusion, mate, child or reserve reason actually changed.
    local prior=source=="selection" and selections[s]
    local current=not field and scope and {}
    if not field then
        trace.emit("plan","plan",id,"source",source,"mode",scope and scope.mode,
            "action",action,"selected",#rows,"gen",s.prefsGeneration,"resume",s.resume,
            "refresh",s.batchReport~=nil,"cache",s.reused or false)
    end
    for i,row in ipairs(rows) do
        local slot=row.buildSlot
        if slot and (not selected[slot] or row.buildFinal) then selected[slot]=row end
        if not field then
            local last=prior and prior[row.a]
            if not last or last.excluded or last.b~=row.b or last.child~=row.species
                or last.slot~=slot then pair(s,source,id,i,row) end
            if current then current[row.a]={b=row.b,child=row.species,slot=slot} end
        end
    end
    if source=="confirmed" then return end
    if scope and scope.base and scope.byParent then
        for _,row in ipairs(scope.base) do
            if not scope.byParent[row.a] then
                local hold=scope.materialHolds and scope.materialHolds[row.a]
                local why=hold and "required_material"
                    or scope.excluded and scope.excluded[row.a] and "user" or "filter_or_reserve"
                local last=prior and prior[row.a]
                if not last or last.excluded~=why or last.b~=row.b or last.hold~=hold then
                    trace.emit("excluded","plan",id,"slot",row.buildSlot,"a",row.a,"b",row.b,
                        "protects",hold,"reason",why)
                end
                if current then current[row.a]={b=row.b,excluded=why,hold=hold} end
            end
        end
    end
    if current then selections[s]=current end
    if p.builds then
        local pins=p.buildFallback or s.policy and s.policy.buildFallback or {}
        for slot=1,4 do
            if p.builds[slot] then
                local changed=route(s,id,source,slot,p.builds[slot],selected[slot],pins[slot])
                if field and changed and selected[slot] then
                    for i,row in ipairs(rows) do
                        if row.buildSlot==slot then pair(s,source,id,i,row) end
                    end
                end
            else previous[slot]=nil end
        end
    end
end

function M.publish(source,s,rows,scope,action)
    if not trace.enabled() then return end
    if not pcall(publish,source,s,rows,scope,action) then trace.emit("diagnostic","reason","incomplete_plan") end
    return planIds[s]
end
return M
