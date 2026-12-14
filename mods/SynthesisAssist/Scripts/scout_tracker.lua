-- Owns a single read-only shopping list from a field request or preview.
-- Keep plain values across map loads, never an engine object, scanner, pair
-- graph, callback or confirmation. A new scan supersedes this entire plan.
local M={}
local plan,visible,due,overlay
local override,notice,expires
local locale=require("synth_locale")
local party=require("scout_party")
local limits=require("scout_limit")

local function allSections(model)
    local notice=model.routeNotice
    return model.scoutClaims and model.scoutClaims.fullSections or notice and notice.scouting and notice.sections or {}
end

function M.hide()
    if visible and overlay then overlay.close() end
    visible,due=nil,nil
    notice,expires=nil,nil
end

function M.reset()
    M.hide()
    if overlay and overlay.forget then overlay.forget() end
    plan=nil
end

function M.useDefault()
    override=nil
    M.hide()
end

function M.enabled(default)
    if override~=nil then return override end
    return default
end

function M.page(delta)
    if visible and plan and overlay and overlay.page(delta) then due=nil;return true end
    return false
end

function M.remember(p,model,moleDlc)
    M.reset()
    local search=p.search
    local raw=search.raw
    local route=search.wantedRoute
    if not (route and route.goals and raw and raw.pairSession and raw.registered) then return end
    local targets=require("rare_route_status").targets(search)
    if not targets[1] then return end
    local goals,rows,monsters,original={},{},{},{}
    for _,id in ipairs(targets) do
        local v=route.goals[id]
        if v then
            goals[id]={manual=v.manual,blockers=v.blockers,needs=v.needs,unavailable=v.unavailable,
                branches=v.branches,blockedStep=v.blockedStep,unusableStock=v.unusableStock,
                reasons=v.reasons,training=v.training,minLevel=v.minLevel,gateTrainingById=v.gateTrainingById,missing=v.missing,
                recruit=v.recruit,feasibility=v.feasibility,state=v.state,held=v.held,unresolved=v.unresolved,
                shared=v.shared}
        end
    end
    for _,row in ipairs(p.rows or route.rows or {}) do
        rows[#rows+1]={a=row.a,b=row.b,species=row.species,wantedTarget=row.wantedTarget,wantedFinal=row.wantedFinal}
    end
    for _,m in ipairs(raw.monsters) do
        local trees,points={},{}
        for i,t in ipairs(m.skills or {}) do
            trees[i]=type(t)=="table" and t.id or t
            if type(t)=="table" then points[i]=t.points end
        end
        monsters[#monsters+1]={id=m.id,kind=m.kind,level=m.level,party=m.party,reserve=m.reserve,
            protected=m.protected,favorite=m.favorite,plus=m.plus,skills=trees,points=points,pairIdentity=m.pairIdentity}
        original[m.id]=m.kind
    end
    local sections=allSections(model)
    plan={db=search.db,targets=targets,generation=search.prefsGeneration or route.generation,
        incomplete=model.scoutClaims and model.scoutClaims.incomplete,
        route={goals=goals,rows=rows,held=route.held,blocked=route.blocked or {},field=route.field,
            taskSlots=route.taskSlots,scoutPolicy=route.scoutPolicy or search.policy or {}},
        session=raw.pairSession,original=original,monsters=monsters,pedigree=raw.pedigree,
        registered=raw.registered,language=locale.current(),moleDlc=moleDlc,
        sections=sections,deferred=model.scoutClaims and model.scoutClaims.deferred or limits.start(sections)}
    party.pin(plan,model.scoutClaims)
end

local function refresh(s,registered,moleDlc,paid)
    local raw={monsters=s.monsters,pedigree=s.pedigree,registered=registered}
    local claims={paid=paid}
    local sections=require("scout_tasks").sections(raw,s.db,s.targets,s.route,moleDlc,claims)
    s.sections,s.registered,s.language,s.moleDlc=sections,registered,locale.current(),moleDlc
    if not paid then
        s.locations,s.groupOrder,s.rowOrder,s.paid=nil,nil,nil,nil
        s.deferred=limits.start(sections)
    end
    party.pin(s,claims)
end

-- Only a change to a previously expanded ingredient needs its lower
-- tiers redrawn. Keep the original scan, group order and pair decisions.
local function settleExpanded(s,live,delta)
    if not next(s.expanded) then return delta end
    local paid,changed={},false
    for id,n in pairs(s.expanded) do
        paid[id]=math.min(n,(delta.gained[id] or 0)+#(delta.low[id] or {}))
        if paid[id]~=((s.paid or {})[id] or 0) then changed=true end
    end
    if changed then
        local balance={}
        for id,n in pairs(paid) do balance[id]=n end
        refresh(s,s.registered,s.moleDlc,balance)
        s.paid=paid
        delta=party.compare(s,live)
    end
    return delta
end

-- Outstanding demand is relative to stock already accounted for by F6.
-- Sum shared species BEFORE subtracting additions. A sighting, party reorder
-- or reading the same ID twice must never pay for another parent.
function M.remaining(live,moleDlc,unlimited)
    local s=plan
    if not (s and live and live.pairSession and live.monsters and live.registered) then return end
    if s.session~=live.pairSession then M.reset(); return end
    local changed=s.moleDlc~=moleDlc or s.language~=locale.current()
    if changed then refresh(s,live.registered,moleDlc) end
    local delta=party.compare(s,live)
    if not delta then return end
    delta=settleExpanded(s,live,delta)
    local gained,seen,levels=delta.gained,delta.seen,delta.levels
    local active=false
    for _,id in ipairs(s.targets) do if delta.active(id) then active=true end end
    if not active then M.reset();return end
    -- Keep the original group order even if this scan's first item in a
    -- location disappears or an entire target has just been completed.
    if not s.groupOrder then
        s.groupOrder,s.rowOrder,s.groups,s.lines={},{},0,0
    end
    local order,byKind={},{}
    local function add(member,include)
        local key,place=limits.key(member),member.location or ""
        if not s.rowOrder[key] then s.lines=s.lines+1;s.rowOrder[key]=s.lines end
        if not s.groupOrder[place] then s.groups=s.groups+1;s.groupOrder[place]=s.groups end
        if not include then return end
        local row=byKind[key]
        if not row then
            row={name=member.name,location=member.location,kind=member.kind,count=0,
                mole=member.mole,grade=member.grade,familyName=member.familyName,
                mode=member.mode,action=member.action,reason=member.reason,
                partyCount=member.partyCount,groupOrder=s.groupOrder[place],order=s.rowOrder[key],
                uid=member.uid,threshold=member.threshold,
                family=member.family,rank=member.rank}
            byKind[key]=row
            order[#order+1]=row
        end
        row.count=row.count+member.count
    end
    for _,section in ipairs(s.sections) do
        for _,member in ipairs(section.members) do add(member,delta.active(section.portraitKind)) end
    end
    party.promote(s,delta,order,add)
    -- A new recruit is one individual even when several goals could use
    -- it. Satisfy exact recipes, then ranked slots, then any family slots.
    -- Keep the display order stable regardless of the order of recruitment.
    local function credit(row,id)
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
        local n=math.min(row.count,gained[id] or 0)
        if n>0 then gained[id],row.count=gained[id]-n,row.count-n end
        local young=delta.low[id]
        while young and #young>0 and row.count>0 do
            local m=table.remove(young)
            add({name=s.db.species[id].name,kind=id,uid=m.uid,count=1,mode="training",location="",
                threshold=s.minimum,action=locale.t("练到 %d 级","Train to level %d"):format(s.minimum),
                reason="Lv."..m.level},true)
            row.count=row.count-1
        end
    end
    for id,n in pairs(s.paid or {}) do credit({count=n},id) end
    for id in pairs(delta.lost) do
        for _,uid in ipairs(delta.fresh[id] or {}) do s.watch[uid]=true end
    end
    for _,member in ipairs(party.replace(s,delta,live)) do add(member,true) end
    table.sort(order,function(a,b) return a.order<b.order end)
    local ranked,open,optional={},{},{}
    for _,row in ipairs(order) do
        if row.mode=="training" then
            local level=levels[row.uid]
            if not seen[row.uid] or delta.blocked[row.uid] or (level and level>=row.threshold) then row.count=0
            elseif level then row.reason="Lv."..level end
        elseif row.mode=="optional" then optional[#optional+1]=row
        elseif not row.family then credit(row,row.kind)
        elseif row.rank then ranked[#ranked+1]=row
        else open[#open+1]=row end
    end
    if ranked[1] or open[1] or optional[1] then
        s.domains=s.domains or {}
        local graph=require("species_route_graph").build(s.db)
        for _,group in ipairs({ranked,open,optional}) do
            for _,row in ipairs(group) do
                local members=s.domains[row.kind] or (row.family and require("scout_path").members(graph,row.kind) or {row.kind})
                s.domains[row.kind]=members
                for _,id in ipairs(members) do
                    credit(row,id)
                    if row.count==0 then break end
                end
            end
        end
    end
    local items={}
    for _,row in ipairs(order) do
        if row.count>0 then
            party.label(delta,row)
            if moleDlc and row.mode~="training" and not row.family and live.registered[row.kind] and not s.registered[row.kind] then
                s.locations=s.locations or {}
                if s.locations[row.kind]==nil then
                    local where,item=require("wanted_view").recruitLocation(s.db,live.registered,row.kind)
                    s.locations[row.kind]=item or (where and {location=where}) or false
                end
                local loc=s.locations[row.kind]
                if loc then row.location,row.mole,row.grade,row.familyName=loc.location,loc.mole,loc.grade,loc.familyName end
            end
            items[#items+1]=row
        end
    end
    if items[1] then
        if unlimited then return {items=items} end
        return limits.hud(s,items)
    end
    -- A completed list goes dormant. Its last available parent may
    -- move to the party a minute later. Legacy snapshots cannot tell.
    if not delta.flags and s.sections[1] then M.reset() end
end

-- A field-only forecast cannot disprove a checked pairing or a talent
-- conflict. Reconcile catches, levels and party moves on that same tree.
-- A real birth, a different individual, a changed rule or an explicit lock
-- invalidates its original assignments and needs a fresh inventory walk.
local function compatible(search,locks,moleDlc)
    local s,raw,route=plan,search.raw,search.wantedRoute
    if not s or s.recheck or s.incomplete or s.session~=raw.pairSession
        or s.generation~=route.generation or s.moleDlc~=moleDlc or s.language~=locale.current()
        or #s.targets~=#search.wanted then return end
    for _,id in ipairs(s.targets) do if not route.goals[id] then return end end
    for id in pairs(s.registered) do if not raw.registered[id] then return end end
    local by={}
    for _,m in ipairs(raw.monsters) do
        -- The workshop records explicit locks separately from the + cap.
        if locks[m.id]~=s.route.blocked[m.id] or not s.original[m.id] and route.blocked[m.id] then return end
        by[m.id]=m
    end
    for _,old in ipairs(s.monsters) do
        local m=by[old.id]
        if not m or m.kind~=old.kind or m.pairIdentity~=old.pairIdentity
            or m.plus~=old.plus or m.level<old.level then return end
        if #old.skills~=#(m.skills or {}) then return end
        for i,t in ipairs(m.skills or {}) do
            local tree,points=t,nil
            if type(t)=="table" then tree,points=t.id,t.points end
            if tree~=old.skills[i] or points~=old.points[i] then return end
        end
        if s.route.field and (m.party~=old.party or m.reserve~=old.reserve or m.favorite~=old.favorite) then return end
    end
    return true
end

local function cost(items)
    local n,training=0,0
    for _,r in ipairs(items or {}) do
        if r.mode=="training" then training=training+r.count else n=n+r.count end
    end
    return n,training
end

local function keepWorkshop(search,locks,moleDlc)
    local s=plan
    if not s or s.route.field or not compatible(search,locks,moleDlc) then return end
    local due=M.remaining(search.raw,moleDlc,true)
    if plan~=s then return end
    if due then limits.hud(s,due.items,true) end
    local n,t=cost(due and due.items)
    return n+t
end

-- Compare costs only between field forecasts. A fresh workshop preview
-- always supersedes both, including its paid ingredients and locked slots.
local function retained(search,model,moleDlc)
    local s=plan
    if not s or not s.route.field or not model.routeNotice.sections[1]
        or not compatible(search,search.wantedRoute.blocked,moleDlc) then return end
    local due=M.remaining(search.raw,moleDlc,true)
    if plan~=s then return end
    local a,b=cost(due and due.items)
    local c,d=0,0
    for _,section in ipairs(allSections(model)) do
        local n,t=cost(section.members)
        c,d=c+n,d+t
    end
    if a<c or a==c and b<=d then
        -- Repricing uses the full ledger. Only an explicit refresh after
        -- finishing the current catches starts a new hundred on a tie.
        if due then limits.hud(s,due.items,true) end
        return a+b
    end
end

-- An explicit command affects only this session. A subsequent change in
-- Mod Hub takes precedence. Hiding retains the ledger and does not rescan.
function M.command(action,default,prefs,reserve,journal,db,moleDlc,log)
    if action=="toggle" and M.enabled(default) and (plan or visible) then
        override=false
        M.hide()
        return
    end
    override=true
    due=nil
    if action=="toggle" and plan then
        plan.justShown=true
        return
    end
    local ok,p,model=pcall(require("scout_tasks").read,prefs,reserve,journal,db,moleDlc,keepWorkshop)
    if not ok then
        log("field task refresh: "..tostring(p))
        notice=locale.t("牧场数据暂不可用，请稍后重试。","Paddock data unavailable. Please try again shortly.")
    elseif not p then
        M.reset()
        notice=model
    else
        local count=model.workshopCount or retained(p.search,model,moleDlc)
        local kept=count~=nil
        if not kept then
            M.remember(p,model,moleDlc)
            count=0
            for _,section in ipairs(allSections(model)) do
                for _,r in ipairs(section.members) do count=count+r.count end
            end
        end
        log(("field tasks refreshed targets=%d remaining=%d retained=%s source=%s"):format(
            #p.search.wanted,count,tostring(kept),model.workshopCount and "workshop" or "field"))
        expires=nil
        notice=count==0 and locale.t("暂无抓怪或练级任务。","No scouting or training tasks right now.") or nil
        if plan and count>0 then plan.refreshed=os.time()+2 end
    end
    if notice then expires=os.time()+3 end
end

-- The old checklist charged the parents, not the resulting child. Rebase
-- once after the last confirmed birth, including a partially stopped batch.
-- Do not read the field roster during the animation or keep a world handle.
function M.born()
    if plan then plan.recheck=true end
end

local function sample(moleDlc,hubVisible,position,prefs,reserve,journal)
    local helpers=require("UEHelpers")
    local owner=helpers.GetPlayerController()
    if not (owner and owner:IsValid() and require("game_language").inField(helpers,owner))
        or hubVisible(true,owner) then return end
    local model
    if notice then model={status=notice}
    else
        local live=require("roster").scoutSnapshot(plan.watch)
        if plan.recheck and live and live.pairSession==plan.session then
            local p,fresh=require("scout_tasks").read(prefs,reserve,journal,plan.db,moleDlc)
            if not p or p.search.raw.pairSession~=plan.session then M.reset();return end
            M.remember(p,fresh,moleDlc)
            if not plan then return end
            live=p.search.raw
        end
        local report=plan.justShown
        plan.justShown=nil
        model=M.remaining(live,moleDlc)
        if model and plan and plan.refreshed and os.time()<plan.refreshed then
            model.title=locale.t("抓怪任务已刷新","Scouting tasks refreshed")
        elseif not model and report then
            notice=locale.t("暂无抓怪或练级任务。","No scouting or training tasks right now.")
            expires=os.time()+3
            model={status=notice}
        end
    end
    if model then
        overlay=overlay or require("scout_overlay")
        local ok,err=overlay.show(owner,model,position)
        if not ok then error(err) end
        return true
    end
end

function M.tick(show,moleDlc,hubVisible,log,position,prefs,reserve,journal)
    local now=os.time()
    if expires and now>=expires then M.hide() end
    if not show or not (notice or plan) then
        if visible then M.hide() end
        return
    end
    if plan and plan.position~=position then plan.position,due=position,nil end
    if due and now<due and now>=due-1 then return end
    if not notice and not plan.recheck and not plan.justShown and not plan.sections[1] and not next(plan.assigned)
        and not next(plan.expanded) and plan.moleDlc==moleDlc then return end
    local ok,result=pcall(sample,moleDlc,hubVisible,position,prefs,reserve,journal)
    if not ok or not result then M.hide() else visible=true end
    due=now+1
    if not ok and plan and plan.lastError~=tostring(result) then
        plan.lastError=tostring(result)
        log("scouting overlay: "..plan.lastError)
    end
end
return M
