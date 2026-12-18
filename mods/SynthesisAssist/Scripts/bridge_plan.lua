-- Choose an optional multi-birth rebuild only after normal routes and
-- verified one-birth replacements have had their turn. A future child
-- never enters the native matcher. Its own offer is required on return.
local gate=require("parent_policy")
local rework=require("build_rework")
local roster=require("build_roster")
local M={}

local function better(a,b)
    if not b then return true end
    if not not a.final~=not not b.final then return a.final end
    if a.after~=b.after then return a.after<b.after end
    if not not a.via~=not not b.via then return not a.via end
    if a.ready~=b.ready then return a.ready end
    if a.work~=b.work then return a.work<b.work end
    if a.previous~=b.previous then return a.previous end
    if a.fit~=b.fit then return (a.fit or 0)<(b.fit or 0) end
    if a.inputStats~=b.inputStats then return (a.inputStats or 0)<(b.inputStats or 0) end
    if a.uid~=b.uid then return a.uid<b.uid end
    if a.donor~=b.donor then return a.donor<b.donor end
    return (a.via or "")<(b.via or "")
end

-- Only a strictly better outcome can displace a useful direct offer.
local function threshold(p,slot,report,scan)
    if report.finished or report.pendingDex then return end
    if report.autoFresh then return report.progress and report.progress.after end
    local pair,c=report.pair,report.condition
    if pair and pair.final then
        local a,b=scan.byId[pair.a],scan.byId[pair.b]
        if rework.freshFits(p,slot,a,b) then return end
        if report.progress then return report.progress.after end
        local value=require("build_inheritance").cost(p.builds[slot],a,b,p,slot)
        return value or 0
    end
    if c and not c.blocked then return c.improving and c.trainedCost or nil end
    if not c and report.training and p.builds[slot].rework then
        local body=p.buildBodies[slot]
        for id in pairs(report.held or {}) do
            if id~=body.id and scan.byId[id] then
                local stage,cost=require("build_condition").trainingStage(p,slot,body,scan.byId[id],scan.db)
                if stage==0 then return end
                if stage==1 then return cost end
            end
        end
    end
    return math.huge
end

local function candidates(scan,p,slot,body,report,busy,assigned,holds,info)
    local goal=p.builds[slot]
    local returning=goal.bridgeKind~=nil
    local limit=returning and math.huge or threshold(p,slot,report,scan)
    if not limit then return end
    local filter=scan.input.parentContext
    local policy=setmetatable({bridgeSlot=slot,buildAnchor=body.id,buildUse=true,minLevel=1},{__index=p})
    if not gate.eligible(body,policy) or p.buildAncestry and p.buildAncestry[body.id] then return end
    local function free(m)
        local id=m.id
        if m==body or m.completed or not m.pairIdentity or assigned[id] or (p.buildAnchors or {})[id] or (p.buildLocks or {})[id]
            or p.buildAncestry and p.buildAncestry[id] or gate.otherBridgeHold(p,slot,id)
            or filter.blocked and filter.blocked[id] or scan.claims and scan.claims[id] or not gate.eligible(m,policy) then return end
        local pair=report.pair
        if busy[id] or info.held[id] then
            if not (report.held and report.held[id] or pair and (pair.a==id or pair.b==id)) then return end
            for s,ids in pairs(holds) do if s~=slot and ids[id] then return end end
        end
        return true
    end
    local native,donors,spares,materials={},{},{},{}
    for _,edge in ipairs(scan.bridgeEdges and scan.bridgeEdges[slot] or {}) do
        native[edge.a==body.id and edge.b or edge.a]=edge
    end
    if not goal.rework then
        -- The old copy is a regular donor. Only inspect actual offers and
        -- carry the chosen skills as a normal intermediate. Never issue a
        -- bridge permission, synthetic favorite, or saved UID reservation.
        for i,e in ipairs(scan.input.pairs) do
            if i%128==0 and scan.input.pulse then scan.input.pulse() end
            if not e.routeOnly and (e.a==body.id or e.b==body.id) then
                local id=e.a==body.id and e.b or e.a
                local donor=scan.byId[id]
                for _,child in ipairs(e.children or {}) do
                    if donor and donor.kind~=goal.species and child.species==donor.kind then
                        native[id]={a=e.a,b=e.b,children={child}}
                    end
                end
            end
        end
    end
    local calc=require("build_bridge")
    local function canCross(m)
        -- A parent below the level requirement may be a training target.
        -- If both are ready, the game must already offer the retained species.
        return (native[m.id] or m.level<(p.minLevel or 10) or body.level<(p.minLevel or 10))
            and gate.pair(body,m,policy,filter.quota)
    end
    for _,m in ipairs(scan.raw.monsters) do
        if free(m) and roster.playable(scan.db,m.kind) then
            if m.kind==goal.species then spares[#spares+1]=m end
            if not returning then
                if m.kind~=goal.species and canCross(m) then donors[#donors+1]=m end
                materials[#materials+1]=m
            elseif m.id==goal.bridgeVia and m.kind==goal.bridgeViaKind then
                materials[1]=m
            end
        end
    end
    if #spares==0 or not returning and #donors==0 then return end
    local offers={}
    local evaluate=not returning and calc.search(p,slot,body,scan.db)
    local function consider(m,other,via)
        local edge=native[m.id]
        if returning and not canCross(m) then return end
        local plan
        if goal.bridgeVia then plan=calc.viaPlan(p,slot,body,m,other,scan.db)
        elseif returning then plan=calc.returnPlan(p,slot,body,m,scan.db)
        else plan=evaluate(m,other,via) end
        if not plan or plan.ready and not edge or not plan.final and plan.after>=limit then return end
        plan.donor,plan.body,plan.previous=m.id,body.id,goal.bridgeReturn==plan.uid
        plan.work=returning and not goal.bridgeVia and 0 or (plan.level or 1)-1+(plan.viaLevel or 1)-1
        for id,l in pairs(plan.training or {}) do plan.work=plan.work+math.max(0,l-scan.byId[id].level) end
        offers[#offers+1]={plan=plan,edge=edge}
    end
    -- The return pedigree depends on families. The forecast depends on
    -- actual individuals. Filter families once per spare, then compare all
    -- eligible donors, including those beyond the old 256-probe window.
    local groups={}
    local family=require("build_peak").family
    if not returning then
        for _,m in ipairs(materials) do
            local f=family(p.buildFamilies,m.kind)
            if f then
                groups[f]=groups[f] or {}
                groups[f][#groups[f]+1]=m
            end
        end
    end
    local pulse=scan.input.pulse
    for _,spare in ipairs(spares) do
        if returning then
            if goal.bridgeVia then
                if materials[1] then consider(materials[1],spare) end
            else consider(spare) end
            if pulse then pulse() end
        else
            local routes={}
            for _,donor in ipairs(donors) do
                local f=family(p.buildFamilies,donor.kind)
                if f then
                    local path=routes[f]
                    if not path then
                        path={direct=calc.viable(p,slot,body,donor,spare)}
                        if goal.rework and not path.direct then
                            for _,group in pairs(groups) do
                                if calc.viable(p,slot,body,donor,spare,group[1]) then path[#path+1]=group end
                            end
                        end
                        routes[f]=path
                    end
                    if path.direct then
                        consider(donor,spare)
                    else
                        for _,group in ipairs(path) do
                            for _,m in ipairs(group) do
                                if m~=donor and m~=spare then
                                    consider(donor,spare,m)
                                    if pulse then pulse() end
                                end
                            end
                        end
                    end
                end
                if pulse then pulse() end
            end
        end
    end
    table.sort(offers,function(a,b) return better(a.plan,b.plan) end)
    return offers
end

local function check(scan,slot,body,offer,info,verify)
    local p=scan.input.parentContext.policy
    local goal=p.builds[slot]
    local plan,e=offer.plan,offer.edge
    local child=e.children[1]
    local required={}
    for _,id in ipairs(goal.skills) do required[id]=true end
    local row={a=e.a,b=e.b,species=child.species,name=child.name,rank=child.rank,
        buildSlot=slot,buildTarget=goal.species,buildRequired=required,buildFinal=goal.bridgeKind~=nil and not goal.bridgeVia,
        bridge=(not goal.bridgeKind or goal.bridgeVia) and plan or nil,scoredEdge=e}
    local trial={}
    for _,other in ipairs(info.rows) do if other.buildSlot~=slot then trial[#trial+1]=other end end
    if scan.input.maxPairs and #trial>=scan.input.maxPairs then return end
    trial[#trial+1]=row
    if not goal.rework then
        row.bridge=nil
        local restore=scan.input.savePreviews()
        local checked=verify(scan,trial)
        restore()
        if checked and #checked==#trial then
            for _,r in ipairs(checked) do
                if r.buildSlot==slot and r.a==row.a and r.b==row.b and r.species==row.species
                    and not r.buildReserveLoss then return row end
            end
        end
        return
    end
    local offers,held,db=p.bridgeOffers,p.bridgeHolds,p.bridgeDb
    local function copy(t)
        local r={}
        for k,v in pairs(t or {}) do r[k]=v end
        return r
    end
    p.bridgeOffers,p.bridgeHolds=copy(offers),copy(held)
    gate.pinBridge(p,slot,scan.byId[e.a],scan.byId[e.b],body,scan.byId[plan.uid],plan,scan.db,scan.raw.pairSession,plan.via and scan.byId[plan.via])
    local restore=scan.input.savePreviews()
    local checked=verify(scan,trial)
    restore()
    if checked and #checked==#trial then
        for _,r in ipairs(checked) do
            if r.buildSlot==slot and r.a==row.a and r.b==row.b and not r.buildReserveLoss then return row end
        end
    end
    p.bridgeOffers,p.bridgeHolds,p.bridgeDb=offers,held,db
end

function M.select(scan,slot,info,busy,assigned,holds,add,verify,freeBody)
    local ctx=scan.input.parentContext
    local p=ctx.policy
    local goal=p.builds[slot]
    local body=freeBody or p.buildBodies and p.buildBodies[slot]
    local old=scan.buildReport[slot]
    if freeBody then
        local id=body.id
        if not (old and goal.fresh and not goal.rework and body.kind==goal.species and gate.flags(body,p))
            or old.missingSkills or old.pendingDex or old.finished or old.path or old.pair and not old.pair.final
            or assigned[id] and assigned[id]~=slot or scan.claims and scan.claims[id]
            or (busy[id] or info.held[id]) and not (old.held and old.held[id]
                or old.pair and (id==old.pair.a or id==old.pair.b)) then return end
        for n,ids in pairs(holds) do if n~=slot and ids[id] then return end end
    end
    if not (old and goal and goal.focus and p.buildMaxPlus and (freeBody or rework.matches(goal,body))
        and (scan.raw.nativeRoster or freeBody and scan.planningOnly and scan.raw.itemRoster)
        and scan.raw.pairSession and body.pairIdentity)
        or ctx.blocked and ctx.blocked[body.id] or p.blockedParents and p.blockedParents[body.id] then return end
    local options=candidates(scan,p,slot,body,old,busy,assigned,holds,info)
    for _,offer in ipairs(options or {}) do
        local plan=offer.plan
        local row=plan.ready and check(scan,slot,body,offer,info,verify)
        if row or not plan.ready then
            if p.autoFresh then p.autoFresh[slot]=nil end
            local function release(id)
                for n,ids in pairs(holds) do if n~=slot and ids[id] then return end end
                busy[id],info.held[id]=nil,nil
            end
            for id in pairs(old.held or {}) do release(id) end
            for i,prior in ipairs(info.rows) do
                if prior.buildSlot==slot then
                    release(prior.a)
                    release(prior.b)
                    table.remove(info.rows,i)
                    for j,edge in ipairs(scan.input.pairs) do
                        if edge==prior.scoredEdge and edge.buildCandidate then table.remove(scan.input.pairs,j); break end
                    end
                    break
                end
            end
            local held={}
            holds[slot]=held
            busy[body.id]=true
            local report=require("bridge_view").report(p,slot,plan,scan.db,scan.byId,row)
            for _,id in ipairs({body.id,plan.donor,plan.uid,plan.via}) do
                if not row or id~=row.a and id~=row.b then held[id],info.held[id]=true,true end
            end
            report.held=held
            if row and freeBody then
                -- The return offer is evidence for the current batch only.
                -- There is no archive token, lock or permission to spend it.
                local spare=scan.byId[plan.uid]
                p.bridgeDb=scan.db
                p.bridgeOffers=p.bridgeOffers or {}
                p.bridgeOffers[slot]={fresh=goal.fresh,session=scan.raw.pairSession,body=body.id,
                    a=row.a,b=row.b,first=scan.byId[row.a].pairIdentity,second=scan.byId[row.b].pairIdentity,
                    uid=spare.id,spare=spare.pairIdentity,key=plan.key,before=plan.before,after=plan.after}
            end
            if row then add(row,offer.edge) end
            scan.buildReport[slot]=report
            return
        end
    end
    if goal.bridgeKind then scan.buildReport[slot]=require("bridge_view").paused(p,slot,body,scan.db,scan.byId) end
end
return M
