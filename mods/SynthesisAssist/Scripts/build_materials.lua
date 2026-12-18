-- Reserve actual recipe inputs only after higher-priority routes and
-- other builds have chosen their rows. A guide is never a native offer.
local stages=require("build_seed_mode").stages
local safety=require("parent_policy")
local rework=require("build_rework")
local peak=require("build_peak")
local M={}

local function claimed(scan,info,busy,slot)
    local ctx=scan.input.parentContext
    local p=ctx.policy
    local excluded={}
    for _,set in ipairs({busy,ctx.blocked or {},p.blockedParents or {},p.buildUnavailable or {},
        p.buildAnchors or {},p.buildLocks or {},p.buildAncestry or {},
        scan.wantedRoute and scan.wantedRoute.held or {}}) do
        for id in pairs(set) do excluded[id]=true end
    end
    local usable=require("reserve_materials").usableForBuild
    for id,claim in pairs(scan.claims or {}) do
        if not usable(scan.byId[id],claim) then excluded[id]=true end
    end
    local report=scan.buildReport[slot]
    local c=report.condition or {}
    local compare=c.blocked and (report.body==c.a and c.b or report.body==c.b and c.a)
    for id in pairs(info.held) do
        if id~=compare or not (report.held and report.held[id]) then excluded[id]=true end
    end
    for i,r in pairs(scan.buildReport) do
        if i~=slot and r.held then
            for id in pairs(r.held) do excluded[id]=true end
        end
    end
    return excluded
end

-- Do not spend the last possible return parent in unrelated cleanup
-- while the authorized original waits for a viable direct cross.
local function keepReturn(scan,slot,body,excluded,guide)
    local p=scan.input.parentContext.policy
    local b=p.builds[slot]
    if not (b and b.rework and not b.bridgeKind and b.focus and p.buildMaxPlus
        and rework.matches(b,body) and require("build_seed_mode").mode(p)~="ignore") then return end
    local best
    for _,m in ipairs(scan.raw.monsters) do
        if m.kind==b.species and m.id~=body.id and not m.completed then
            if guide and guide.held and guide.held[m.id] then return end
            if not excluded[m.id] and safety.flags(m,p) and m.plus and m.plus<=safety.effectiveMax(p)
                and m.level and (not best or m.plus>best.plus or m.plus==best.plus and
                (m.level>best.level or m.level==best.level and m.id<best.id)) then best=m end
        end
    end
    return best
end

local guidance=require("build_guidance")
local readyBranch=guidance.readyBranch
-- An existing, over-budget partner can hide a different pair in stock.
-- Only evaluate verified workshop offers. Never reserve a hypothetical
-- replacement or re-use an individual assigned to an earlier goal.
-- A new copy can already have the requested lineage and enhancement
-- while the six actual stats still need work. Such a free individual is
-- not a lineage anchor. Require ordinary eligibility and the current
-- blocked offer, and never let that exception release a locked parent.
local function canPrepare(scan,slot,body,p)
    local anchor=p.buildAnchors and p.buildAnchors[body.id]
    if anchor then return anchor==slot and safety.anchorEligible(body,p) end
    local goal=p.builds[slot]
    local report=scan.buildReport[slot]
    local c=report and report.condition
    return goal.fresh and not goal.rework and body.kind==goal.species and not body.completionUnverified
        and c and c.blocked and c.original and (body.id==c.a or body.id==c.b)
        and require("reserve_materials").usableForBuild(body,scan.claims and scan.claims[body.id])
        and not (scan.wantedRoute and scan.wantedRoute.held and scan.wantedRoute.held[body.id])
        and not (p.buildUnavailable and p.buildUnavailable[body.id])
        and not (p.buildAncestry and p.buildAncestry[body.id])
        and safety.eligible(body,p)
end

local function prefer(a,b)
    if a.stage~=b.stage then return a.stage<b.stage end
    if (not a.manual)~=(not b.manual) then return not a.manual end
    if a.estimate~=b.estimate then return a.estimate<b.estimate end
    if a.exact~=b.exact then return a.exact end
    if a.edge.a~=b.edge.a then return a.edge.a<b.edge.a end
    if a.edge.b~=b.edge.b then return a.edge.b<b.edge.b end
    return a.nextKind<b.nextKind
end

local function shortlist(choices,offer)
    -- The same native option may occur in both the common and build-only
    -- lists. Keep only eight distinct offers, even in a crowded paddock.
    local n=#choices
    local i=n+1
    local a,b=offer.edge.a,offer.edge.b
    for j=1,n do
        local old=choices[j]
        if old.nextKind==offer.nextKind and old.held[a] and old.held[b] then return end
        if i>j and prefer(offer,old) then i=j end
    end
    if i<=8 then
        table.insert(choices,i,offer)
        choices[9]=nil
    end
end

local function inStock(scan,slot,body,excluded,guide)
    local input=scan.input
    local p=input.parentContext.policy
    local goal=p.builds[slot]
    if not (goal and not goal.rework and goal.focus and body.kind==goal.species and not body.completed
        and scan.raw.nativeRoster and scan.raw.pairSession and body.pairIdentity
        and canPrepare(scan,slot,body,p) and not scan.onlyPairs and not scan.resume) then return end
    local held={}
    for _,v in ipairs(body.skills or {}) do held[v.id]=true end
    for _,id in ipairs(goal.skills) do if not held[id] then return end end
    local function free(m)
        return m and not excluded[m.id] and m~=body and not m.completed and m.pairIdentity
            and m.level>=(p.minLevel or 10) and m.kind~=goal.species
    end
    local choices={}
    local condition=scan.buildReport[slot].condition
    local before=stages(p,goal) and condition and condition.original
    local mask=peak.complement(goal,body,p.buildFamilies)
    if not mask then return end
    local possible,ready={},{}
    for id,m in pairs(scan.byId) do
        local f=peak.family(p.buildFamilies,m.kind)
        if f and mask&(1<<f)~=0 and free(m) then
            possible[id]=f
            ready[id]=readyBranch(goal,body,m,p.buildFamilies)
        end
    end
    for _,edges in ipairs({input.pairs,scan.buildExtras or {}}) do
        for i,e in ipairs(edges) do
            if i%128==0 then input.pulse() end
            if possible[e.a] and possible[e.b] and possible[e.a]~=possible[e.b]
                and not e.routeOnly and (not e.buildSlot or e.buildSlot==slot) then
                local a,b=scan.byId[e.a],scan.byId[e.b]
                for _,child in ipairs(e.children or {}) do
                    local k=child.species
                    if k~=goal.species and (k==a.kind and not ready[e.a] or k==b.kind and not ready[e.b]
                        or before and k~=a.kind and k~=b.kind)
                        and peak.partner(p,slot,body,a,b,k,child.rank) and safety.pair(a,b,p,input.parentContext.quota) then
                        local cost,_,stage=guidance.trainedMate(p,slot,body,a,b,child,false,before)
                        local manual
                        if not cost and p.reworkItems and p.reworkItems[slot] then
                            cost,manual,stage=guidance.trainedMate(p,slot,body,a,b,child,true,before)
                        end
                        if cost then
                            local exact=guide and guide.nextUids and guide.nextKind==k
                                and guide.held[e.a] and guide.held[e.b]
                            shortlist(choices,{stage=stage,previous=before,nextKind=k,donorKind=k,
                                nextUids={e.a,e.b},held={[e.a]=true,[e.b]=true},estimate=cost,
                                exact=not not exact,edge=e,manual=manual})
                        end
                    end
                end
            end
        end
    end
    return choices
end


-- A captured donor can be one step short of its pedigree. Offer the
-- retained species only when the game lists it for these exact parents.
-- This step cannot consume the original or confer a completion lock.
local function prepare(scan,slot,info,body,guide,verify,add)
    local input=scan.input
    local p=input.parentContext.policy
    local goal=p.builds[slot]
    if not (guide and guide.held and (guide.stage==0 or guide.stage==1) and guide.nextKind and guide.nextKind==guide.donorKind and guide.nextUids
        and goal and (goal.rework and rework.matches(goal,body) or not goal.rework and guide.edge)
        and guide.nextKind~=goal.species
        and not goal.bridgeKind and scan.raw.nativeRoster and scan.raw.pairSession and body.pairIdentity
        and canPrepare(scan,slot,body,p) and not scan.onlyPairs and not scan.resume)
        or input.maxPairs and #info.rows>=input.maxPairs then return end
    for _,r in ipairs(info.rows) do
        if r.buildSlot==slot or r.a==body.id or r.b==body.id then return end
    end
    local x,y=table.unpack(guide.nextUids,1,2)
    if not (x and y and x~=y and guide.held[x] and guide.held[y]) then return end
    -- Do not keep rebirthing the same donor after its required branch
    -- already exists. Training and direct pricing own that transition.
    for _,id in ipairs({x,y}) do
        local m=scan.byId[id]
        if m and m.kind==guide.nextKind and readyBranch(goal,body,m,p.buildFamilies) then return end
    end
    local extras=scan.buildExtras or {}
    local n=#input.pairs
    for i=1,guide.edge and 1 or n+#extras do
        if i%256==0 then input.pulse() end
        local e=guide.edge or input.pairs[i] or extras[i-n]
        if not e.routeOnly and (not e.buildSlot or e.buildSlot==slot)
            and (e.a==x and e.b==y or e.a==y and e.b==x) then
            local a,b=scan.byId[e.a],scan.byId[e.b]
            if not (a and b and a.pairIdentity and b.pairIdentity and not a.completed and not b.completed
                and safety.pair(a,b,p,input.parentContext.quota)) then return end
            for _,child in ipairs(e.children or {}) do
                if child.species==guide.nextKind and peak.partner(p,slot,body,a,b,child.species,child.rank) then
                    local row={a=e.a,b=e.b,species=child.species,name=child.name,rank=child.rank,
                        buildSlot=slot,buildTarget=goal.species,buildRequired={},buildFinal=false,scoredEdge=e}
                    local trial={table.unpack(info.rows)}
                    trial[#trial+1]=row
                    local restore=input.savePreviews()
                    local checked=verify(scan,trial)
                    restore()
                    if not checked or #checked~=#trial then return end
                    for _,r in ipairs(checked) do
                        if r.a==row.a and r.b==row.b and r.buildSlot==slot and r.species==row.species
                            and not r.buildReserveLoss then
                            add(row,e)
                            return row
                        end
                    end
                end
            end
        end
    end
end

function M.apply(scan,slot,info,busy,verify,add,result)
    local input,report=scan.input,scan.buildReport[slot]
    local p=input.parentContext.policy
    local uid=report.body
    if uid and (p.blockedParents and p.blockedParents[uid]
        or input.parentContext.blocked and input.parentContext.blocked[uid]) then return end
    local excluded=claimed(scan,info,busy,slot)
    local guide=guidance.attach(p,slot,scan.db,scan.raw,scan.moleDlc,report,excluded,input.pulse,true)
    local body=report.body and scan.byId[report.body]
    if not body then return end
    -- A fully levelled recipe without its listed native result cannot
    -- tie up either input. Young copies are kept until F6 can price them.
    if guide and guide.nextUids and guide.nextKind then
        local x,y=table.unpack(guide.nextUids,1,2)
        local a,b=scan.byId[x],scan.byId[y]
        local level=p.minLevel or 10
        if a and b and a.level>=level and b.level>=level then
            local found=false
            for _,edges in ipairs({input.pairs,scan.buildExtras or {}}) do
                for i,e in ipairs(edges) do
                    if i%256==0 then input.pulse() end
                    if not e.routeOnly and (not e.buildSlot or e.buildSlot==slot)
                        and (e.a==x and e.b==y or e.a==y and e.b==x) then
                        for _,child in ipairs(e.children or {}) do
                            if child.species==guide.nextKind then found=true;break end
                        end
                    end
                    if found then break end
                end
                if found then break end
            end
            if not found then
                guide.held,guide.used,guide.nextUids,guide.incompatible={},{},nil,true
                guide.action=require("synth_locale").keys("F6 · "..require("build_strategy").actions()[1])
            end
        end
    end
    local spare=keepReturn(scan,slot,body,excluded,guide)
    local function reserve(id)
        if not id or excluded[id] then return end
        report.held=report.held or {}
        report.held[id],info.held[id],busy[id]=true,true,true
    end
    if spare then
        reserve(spare.id)
        report.returnSpare=spare.id
    end
    local choices=inStock(scan,slot,body,excluded,guide)
    local candidate,row
    if choices then
        -- A projected donor can still lose a reserve in the checked batch.
        -- Bound expensive full revalidations, and never execute the forecast.
        for _,offer in ipairs(choices) do
            row=prepare(scan,slot,info,body,offer,verify,add)
            if row then candidate=offer;break end
        end
    elseif p.builds[slot].rework then
        row=prepare(scan,slot,info,body,guide,verify,add)
    end
    if not row and guide and guide.nextUids and not guide.training and guide.nextKind==guide.donorKind
        and not p.builds[slot].rework and not scan.resume and not scan.onlyPairs then
        local a,b=scan.byId[guide.nextUids[1]],scan.byId[guide.nextUids[2]]
        local level=p.minLevel or 10
        if a and b and a.level>=level and b.level>=level then
            -- Releasing a failed forecast must not unlock an archive,
            -- a held branch from another slot or an unrelated parent.
            guidance.reject(guide,body,scan.db)
        end
    end
    if row then
        local ready=result(scan,row)
        if candidate then guide=nil end
        ready.body,ready.guide,ready.returnSpare=report.body,guide,report.returnSpare
        ready.preparedMate=true
        ready.held=report.held or {}
        ready.held[row.a],ready.held[row.b]=nil,nil
        info.held[row.a],info.held[row.b]=nil,nil
        if guide then ready.detail=ready.detail.."\n"..guide.text end
        if candidate and candidate.stage==1 then
            ready.detail=ready.detail.."\n"..require("build_guidance_text")()[16]:format(candidate.previous,candidate.estimate)
        end
        if candidate and candidate.manual then
            local m=candidate.manual
            local t=require("training_text").words()
            ready.detail=ready.detail.."\n"..t.open.." · "..t.seed:format(m.size.." "..require("build_peak_text")()[21])
                .." / "..t.book:format(require("completed_compare").nature(m.personality)).."\n"..t.buy
        end
        scan.buildReport[slot]=ready
        report=ready
    end
    local names={}
    for id in pairs(guide and guide.held or {}) do
        if not (row and (row.a==id or row.b==id)) then
            reserve(id)
            local m=scan.byId[id]
            if m and scan.db.species[m.kind] then names[#names+1]=scan.db.species[m.kind].name.." #"..id end
        end
    end
    table.sort(names)
    local words=require("build_strategy").actions()
    if not row and report.condition and report.condition.blocked and report.condition.cost then
        local over=guide and guide.incompatible and not p.builds[slot].rework
        report.status=guide and guide.reference and guide.action or over and require("build_seed_mode").blocked() or words[1]
        report.short=report.status
        if over then
            report.detail=report.blockedSummary or report.detail
        elseif guide then
            local nextStep=guide.name.." · "..guide.action
            report.detail=nextStep.."\n"..report.detail
        end
    end
    if names[1] then report.detail=words[2].." · "..table.concat(names," / ").."\n"..report.detail end
    if spare then
        report.detail=report.detail.."\n"..require("bridge_view").words()[3].." · "..scan.db.species[spare.kind].name.." #"..spare.id
    end
    if row or names[1] or spare or guide then report.note=report.detail end
end
return M
