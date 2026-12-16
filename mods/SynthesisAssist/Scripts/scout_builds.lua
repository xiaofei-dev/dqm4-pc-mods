-- The scouting HUD tracks physical copies, not Monsterpedia entries. A
-- registered species may still need several copies for different builds.
local tr=require("synth_locale").t
local M={target="\0build"}

local function active(p,raw)
    if not (p and next(p.builds or {})) then return end
    if next(p.buildAdjustments or {}) then return p end
    local complete={}
    for _,slot in pairs(p.buildLocks or {}) do complete[slot]=true end
    for slot in pairs(p.builds) do if not complete[slot] then return p end end
    -- The last breeding job can finish before training does. The tracker
    -- still needs the locked individual's level and seed checklist.
    for _,m in ipairs(raw and raw.monsters or {}) do
        local slot=(p.buildLocks or {})[m.id]
        if slot and m.baseStats and p.builds[slot] and p.builds[slot].focus then return p end
    end
end

function M.policy(search)
    local context=search.input and search.input.parentContext
    return active(context and context.policy or search.policy,search.raw)
end

local function has(m,tree)
    for _,skill in ipairs(m.skills or {}) do
        if skill==tree or type(skill)=="table" and skill.id==tree then return true end
    end
end

local function coverage(job,m)
    local n=0
    for _,tree in ipairs(job.skills) do
        if not job.owned[tree] and has(m,tree) then n=n+1 end
    end
    return n
end

-- Repeated species may request different sets of talents. A greedy
-- first slot can strand useful talents in another body, creating a
-- phantom recruit. Match the four slots jointly (at most 16 masks).
local function assignBodies(jobs,free)
    local best={[0]={score=0}}
    local last=(1<<#jobs)-1
    for _,m in ipairs(free) do
        local gains
        for i,job in ipairs(jobs) do
            if not m.completed and not job.pending and m.kind==job.kind then
                gains=gains or {}
                -- Bodies first, then requested talents, then levels.
                gains[i]=100000+coverage(job,m)*1000+m.level
            end
        end
        if gains then
            -- Descending masks ensure this individual is spent once.
            for mask=last-1,0,-1 do
                local prev=best[mask]
                if prev then
                    for i=1,#jobs do
                        local bit=1<<(i-1)
                        if gains[i] and mask&bit==0 then
                            local key,score=mask|bit,prev.score+gains[i]
                            if not best[key] or score>best[key].score then
                                local nextMatch={score=score}
                                for j=1,#jobs do nextMatch[j]=prev[j] end
                                nextMatch[i]=m
                                best[key]=nextMatch
                            end
                        end
                    end
                end
            end
        end
    end
    local result=best[0]
    for mask=1,last do
        if best[mask] and best[mask].score>result.score then result=best[mask] end
    end
    return result
end
M.assignBodies=assignBodies

-- The pair is reserved, but no level will fix this last cross. Bind the
-- notice to the actual body, even if the native offer lists the mate first.
local function blockedTask(items,db,body,mate,c)
    local condition=require("build_condition")
    local function name(m) return (db.species[m.kind] or {}).name or m.kind end
    local function parent(m) return name(m)..(m.level and " · Lv."..m.level or "") end
    local level=body.level and "Lv."..body.level
    local action=condition.blockedAction(c)
    local detail="\n"..condition.blockedDetail(c)
    local brief=name(body).." · "..action..(level and " · "..level or "")
    items[#items+1]={kind=body.kind,portraitKind=body.kind,uid=body.id,mateUid=mate.id,name=name(body),count=1,
        mode="build",location=require("build_peak").hint(),action=action,reason=level,
        brief=brief,text=parent(body).." × "..parent(mate)..detail,
        blockedDetail=name(body).." × "..name(mate)..detail}
end

-- Unlike a plain species task, an exact build cannot be paid for by a
-- second copy. A prepared partner also locks a specific physical monster.
local function peakTasks(p,slot,m,db,available,charge,items)
    local peak=require("build_peak")
    local labels=require("build_peak_text")()
    local b=p.builds[slot]
    local c=peak.check(p,slot,m)
    local name=db.species[m.kind].name
    local function instruction(action)
        local level=m.level and "Lv."..m.level
        local text=name.." · "..action..(level and " · "..level or "")
        items[#items+1]={kind=m.kind,uid=m.id,name=name,count=1,mode="build",location=peak.hint(),
            action=action,reason=level,brief=text,text=text}
    end
    -- The workshop owns verification, lineage and enhancement progress.
    -- The field checklist only asks for work the player can do here.
    if not c.known then return end
    if not c.breed then
        local tasks={}
        if not c.nature then tasks[#tasks+1]=peak.book(b.focus) end
        if not c.size then tasks[#tasks+1]=labels[9].." → "..b.size end
        if #tasks>0 and m.trainingNotice then tasks[#tasks+1]=m.trainingNotice end
        if #tasks==0 and m.baseStats then
            local g=require("build_growth").project(m,db,b)
            local action,trained=require("build_progress").training(g)
            if action and action~="" and not trained then
                if g.level==100 and g.target then
                    local quantities={}
                    for _,r in ipairs(g.target.rows) do
                        if r.seeds and r.seeds>0 then quantities[#quantities+1]=r.label.." ×"..r.seeds end
                    end
                    if #quantities>0 then action=action.." · "..table.concat(quantities," / ") end
                end
                tasks[1]=action
            end
        end
        if #tasks>0 then instruction(table.concat(tasks," · ")) end
        return
    end
    if not p.buildMaxPlus or not c.direct then return end
    local need=peak.complement(b,m,p.buildFamilies)
    local selected,missing,direct,families,levels=peak.sources(b,m,p.buildFamilies,available,p,slot,db)
    if direct and (peak.predict(b,m,selected[1],p.buildFamilies) or -1)<c.goal then return end
    -- Even ready parents must stay committed to this slot. Charging a
    -- ready UID updates the reservation ledger without adding a task.
    if direct then
        local blocked
        levels,blocked=require("build_condition").levels(p,slot,m,selected[1],db,levels)
        if blocked then
            charge(m,nil,true,0)
            charge(selected[1],nil,true,0)
            blockedTask(items,db,m,selected[1],blocked)
            return
        end
    end
    local estimated=levels and levels.estimated
    charge(m,nil,nil,levels and levels[1],estimated and estimated[1])
    for _,other in ipairs(selected) do charge(other,nil,true,levels and levels[2],estimated and estimated[2]) end
    local function recruit(names,keys)
        local choices=table.concat(names," / ")
        local action=tr("按系别捕获","Scout by family")
        local reason=name.." · "..labels[6].." "..c.goal.."/"..c.goal
        local text=choices.." × 1 · "..reason
        -- The tracker matches family keys, never a translated display
        -- string. Keep alternatives together but bill both required
        -- grandparent families independently.
        items[#items+1]={kind="\0bf:"..table.concat(keys,"+"),family=true,familyKeys=keys,
            name=choices,count=1,mode="required",location=action,action=action,reason=reason,
            brief=text,text=text}
    end
    if #missing>0 then
        if need then
            for i,f in ipairs(families) do recruit({missing[i]},{f}) end
        else recruit(missing,families) end
    end
end

-- Add only new work. Keep the checked recipe and its assignments intact;
-- use a separate ledger for the remaining inventory, shared by all slots.
function M.append(raw,db,p,route,rows,claims,sections,moleDlc,reports,index)
    if not (active(p,raw) and raw and raw.monsters and raw.registered and raw.pairSession) then return end
    local owners=claims.owners or {}
    claims.owners,claims.builds=owners,true
    local busy,done,anchor,incoming={},{},{},{}
    for uid,slot in pairs(p.buildLocks or {}) do done[slot],busy[uid]=true,true end
    -- The finished UID is never a material. Keep its book/size task
    -- visible even after it is marked as an in-game favorite.
    for uid,slot in pairs(p.buildAdjustments or {}) do
        if p.buildLocks[uid]==slot then done[slot],anchor[slot]=nil,uid end
    end
    -- A locked UID stays out of the parent pool. Only actual roster stats
    -- can turn it into a training task. Never count a spare as this UID.
    for _,m in ipairs(raw.monsters) do
        local slot=p.buildLocks and p.buildLocks[m.id]
        if slot and m.baseStats and p.builds[slot] and p.builds[slot].focus then
            done[slot],anchor[slot]=nil,m.id
        end
    end
    for uid,slot in pairs(p.buildAnchors or {}) do anchor[slot],busy[uid]=uid,true end
    for uid in pairs(owners) do busy[uid]=true end
    for uid in pairs(route.held or {}) do busy[uid]=true end
    for uid in pairs(route.treeLocksByUid or {}) do busy[uid]=true end
    -- An unregistered goal will provide one copy. Never send the player
    -- down its entire recipe twice while the unlock is in progress.
    for id in pairs(route.goals or {}) do
        if id~=M.target and not raw.registered[id] then incoming[id]=1 end
    end
    for _,row in ipairs(rows or {}) do
        if row.a then busy[row.a]=true end
        if row.b then busy[row.b]=true end
        if row.buildSlot then
            done[row.buildSlot]=true -- reprice after the verified birth
        elseif row.species and not row.wantedTarget then
            incoming[row.species]=(incoming[row.species] or 0)+1
        end
    end
    local minimum=p.minLevel or 10
    local free,byId,training,partners={},{},{},{}
    for _,m in ipairs(raw.monsters) do
        byId[m.id]=m
        if not m.completed and not busy[m.id] and not (route.blocked or {})[m.id]
            and not (p.protectFavorite~=false and m.favorite)
            and not (m.protected and not (m.party or m.reserve or m.favorite)) then
            if p.protectTeam~=false and (m.party or m.reserve) then
                partners[#partners+1]=m
            else free[#free+1]=m end
        end
    end
    local function charge(m,slot,partner,threshold,estimated)
        busy[m.id]=true
        owners[m.id]={target=M.target,slot=slot or m.kind,partner=partner}
        local level=threshold or minimum
        if m.level and m.level<level and db.species[m.kind] then
            local name=db.species[m.kind].name
            local action=estimated and ("≈ Lv.%d"):format(level) or tr("练到 %d 级","Train to level %d"):format(level)
            local brief=name.." · Lv."..m.level.." → "..action
            training[#training+1]={kind=m.kind,uid=m.id,name=name,count=1,mode="training",
                threshold=level,estimated=estimated,location="",action=action,reason="Lv."..m.level,brief=brief,text=brief}
        end
    end
    local slots,anchors,cache={},{},{}
    for i=1,4 do
        local b=p.builds[i]
        local report=reports and reports[i]
        -- A verified final pair supersedes the provisional field forecast.
        local ready=report and report.checkedPair
        if b and not done[i] and ready and byId[ready.a] and byId[ready.b] then
            charge(byId[ready.a],nil,true,0)
            charge(byId[ready.b],nil,true,0)
            done[i]=true
        end
        -- Independent replacement recipes can need two specific parents
        -- to level up, while the existing body cannot be bred again.
        local c=report and (report.condition or report.replacement)
        if b and c and not done[i] then
            local a,d=byId[c.a],byId[c.b]
            if a and d and (report.training or c.blocked) then
                claims.peakTasks=true
                claims.checkedBuilds=claims.checkedBuilds or {}
                claims.checkedBuilds[i]={body=report.body,condition=report.condition,
                    replacement=report.replacement,training=report.training}
                -- A checked hold reserves both UIDs. Only an explicit
                -- training goal can ask the player to level either parent.
                charge(a,nil,true,not c.blocked and report.training[c.a] or 0,c.estimated)
                charge(d,nil,true,not c.blocked and report.training[c.b] or 0,c.estimated)
                if c.blocked then
                    local uid=report.body or anchor[i]
                    if uid==d.id or uid~=a.id and d.kind==b.species then a,d=d,a end
                    blockedTask(training,db,a,d,c)
                end
                done[i]=true
            end
        end
        -- An assigned anchor already has all requested talents. Its own
        -- completed copies are unavailable only to other slots.
        if b and not anchor[i] and db.species[b.species] and (not done[i] or report and report.missingSkills) then
            -- A parallel talent pair marks the slot as busy, but does not
            -- satisfy a missing egg or recruit. Refresh just the task text
            -- if the language or DLC setting changes on this same roster.
            local missing,leaves=require("build_donors").missing(b,db,index,raw,report,cache)
            if missing or report and not report.needsScan then
                claims.checkedBuilds=claims.checkedBuilds or {}
                claims.checkedBuilds[i]={missingSkills=missing,missingSources=leaves}
            end
            if missing then
                require("scout_talents").waiting(db,missing,leaves,claims)
                done[i]=true
            end
        end
        if b and not done[i] and db.species[b.species] then
            if anchor[i] then
                local m=byId[anchor[i]]
                if m then
                    owners[m.id]={target=M.target,slot=m.kind}
                    if b.focus then anchors[#anchors+1]={slot=i,body=m} else charge(m) end
                end
            else slots[#slots+1]={slot=i,kind=b.species,skills=b.skills,owned={}} end
        end
    end
    table.sort(slots,function(a,b)
        if #a.skills~=#b.skills then return #a.skills>#b.skills end
        return a.slot<b.slot
    end)
    local function assign(job,m)
        charge(m)
        for _,tree in ipairs(job.skills) do if has(m,tree) then job.owned[tree]=true end end
    end
    local function selectDonor(job)
        local best,score
        for _,m in ipairs(free) do
            if not busy[m.id] then
                local n=coverage(job,m)
                if n>0 and (not best or n>score or n==score and
                    (m.level>best.level or m.level==best.level and m.id<best.id)) then
                    best,score=m,n
                end
            end
        end
        if not best then return end
        assign(job,best)
        return true
    end
    local context
    local function inventory()
        if not context then
            context=require("wanted_view").guidanceContext(raw,db,route,rows,nil,moleDlc)
            context.settings=p
        end
        return context
    end
    local requests,byKind,items={},{},{}
    local function need(id)
        local row=byKind[id]
        if not row then
            row={id=id,n=0}
            requests[#requests+1],byKind[id]=row,row
        end
        row.n=row.n+1
    end
    for _,job in ipairs(slots) do
        if (incoming[job.kind] or 0)>0 then
            incoming[job.kind]=incoming[job.kind]-1
            job.pending=true
        else
            local innate=db.species[job.kind].innate
            if innate then job.owned[innate]=true end
        end
    end
    local bodies=assignBodies(slots,free)
    for i,job in ipairs(slots) do
        if not job.pending then
            if bodies[i] then assign(job,bodies[i])
            elseif require("scout_path").source(inventory(),job.kind) then need(job.kind)
            elseif require("scout_path").gift(inventory(),job.kind) then
                -- No field or Mole Hole source. Wait for a real copy before
                -- charging a talent donor or asking for another recruit.
                job.pending=true
            else job.expand=true end
        end
    end
    -- A recipe ingredient may supply a requested talent too. Price bodies
    -- before looking for standalone donors. Share the ledger across slots.
    for _,job in ipairs(slots) do
        if job.expand then
            local c=inventory()
            if not c.ledger then
                local ledger={target=M.target,ids={},used={},held={},own={},claims={owners={}}}
                c.ledger,c.stock,c.kindByUid=ledger,{},{}
                for _,m in ipairs(free) do
                    if not busy[m.id] then
                        local ids=ledger.ids[m.kind] or {}
                        ids[#ids+1]=m.id
                        ledger.ids[m.kind],c.stock[m.kind],c.kindByUid[m.id]=ids,#ids,m.kind
                    end
                end
            end
            local leaves=require("route_advice").replacements(c,{{id=job.kind,n=1}})
            for _,item in ipairs(leaves) do
                items[#items+1]=item
                local row=db.species[item.kind]
                if row and row.innate then job.owned[row.innate]=true end
            end
            for _,m in ipairs(free) do
                if c.ledger.used[m.id] and not busy[m.id] then
                    local claim=c.ledger.claims.owners[m.id]
                    charge(m,claim and claim.slot)
                    for _,tree in ipairs(job.skills) do if has(m,tree) then job.owned[tree]=true end end
                end
            end
        end
    end
    for _,job in ipairs(slots) do
        if not job.pending then
            while selectDonor(job) do end
            for _,tree in ipairs(job.skills) do
                if not job.owned[tree] then
                    claims.buildNeeds=claims.buildNeeds or {}
                    claims.buildNeeds[tree]=true
                    claims.buildTalentCounts=claims.buildTalentCounts or {}
                    claims.buildTalentCounts[tree]=(claims.buildTalentCounts[tree] or 0)+1
                    local ids=require("build_donors").sources(db,tree,raw,moleDlc,inventory())
                    if ids and ids[1] then need(ids[1]) end
                end
            end
        end
    end
    -- An exact body or needed talent must never double as another slot's
    -- flexible family ingredient. Reuse the same paid-UID ledger.
    for _,entry in ipairs(anchors) do
        local available={}
        for _,pool in ipairs({free,partners}) do
            for _,other in ipairs(pool) do
                if not busy[other.id] then available[#available+1]=other end
            end
        end
        claims.peakTasks=true
        peakTasks(p,entry.slot,entry.body,db,available,charge,training)
    end
    if requests[1] then
        for _,item in ipairs(require("route_advice").replacements(inventory(),requests)) do
            items[#items+1]=item
        end
    end
    for _,item in ipairs(training) do items[#items+1]=item end
    if items[1] then
        sections[#sections+1]={label=tr("怪物","Monsters"),role="gold",members=items,buildTasks=true,scouting=true}
    end
end
return M
