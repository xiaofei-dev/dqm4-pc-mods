-- The scouting HUD tracks physical copies, not Monsterpedia entries. A
-- registered species may still need several copies for different builds.
local tr=require("synth_locale").t
local M={target="\0build"}

local function active(p)
    if not (p and next(p.builds or {})) then return end
    local complete={}
    for _,slot in pairs(p.buildLocks or {}) do complete[slot]=true end
    for slot in pairs(p.builds) do if not complete[slot] then return p end end
end

function M.policy(search)
    local context=search.input and search.input.parentContext
    return active(context and context.policy or search.policy)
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
            if not job.pending and m.kind==job.kind then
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

-- Add only new work. Keep the checked recipe and its assignments intact;
-- use a separate ledger for the remaining inventory, shared by all slots.
function M.append(raw,db,p,route,rows,claims,sections,moleDlc)
    if not (active(p) and raw and raw.monsters and raw.registered and raw.pairSession) then return end
    local owners=claims.owners or {}
    claims.owners,claims.builds=owners,true
    local busy,done,anchor,incoming={},{},{},{}
    for uid,slot in pairs(p.buildLocks or {}) do done[slot],busy[uid]=true,true end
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
    local level=p.minLevel or 10
    local free,byId,training={},{},{}
    for _,m in ipairs(raw.monsters) do
        byId[m.id]=m
        if not busy[m.id] and not (route.blocked or {})[m.id]
            and not (p.protectTeam~=false and (m.party or m.reserve))
            and not (p.protectFavorite~=false and m.favorite)
            and not (m.protected and not (m.party or m.reserve or m.favorite)) then
            free[#free+1]=m
        end
    end
    local function charge(m,slot)
        busy[m.id]=true
        owners[m.id]={target=M.target,slot=slot or m.kind}
        if m.level and m.level<level and db.species[m.kind] then
            local name=db.species[m.kind].name
            local action=tr("练到 %d 级","Train to level %d"):format(level)
            local brief=name.." · Lv."..m.level.." → "..action
            training[#training+1]={kind=m.kind,uid=m.id,name=name,count=1,mode="training",
                threshold=level,location="",action=action,reason="Lv."..m.level,brief=brief,text=brief}
        end
    end
    local slots={}
    for i=1,4 do
        local b=p.builds[i]
        if b and not done[i] and db.species[b.species] then
            if anchor[i] then
                local m=byId[anchor[i]]
                if m then charge(m) end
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
