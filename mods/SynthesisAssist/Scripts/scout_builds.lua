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

local assignment=require("build_assignment")
local has,coverage,assignBodies=assignment.has,assignment.coverage,assignment.assignBodies

-- Reuse only the ingredients reserved by this very recipe. Show the
-- actual minimum-level work even if the partner is still being built.
-- The next scan must still verify the resulting child's ancestry and stats.
local function preparation(guide,pool,context)
    local inputs=guide and (guide.nextParents or guide.parents)
    if not inputs or guide.kind then return end
    local chosen={}
    for i=1,2 do
        local best
        for _,m in ipairs(pool) do
            if m~=chosen[1] and m.kind==inputs[i] and m.level and
                (not guide.nextUids or guide.nextUids[i]==m.id) and
                (not best or m.level>best.level or m.level==best.level and m.id<best.id) then best=m end
        end
        if not best then return end
        chosen[i]=best
    end
    for _,m in ipairs(chosen) do
        context.charge(m,nil,true,guide.training and guide.training[m.id],guide.training~=nil)
    end
end

-- The body is the stable identity. A suggested wild catch is a starting
-- material, not proof of a usable mate, so it cannot retire this task.
local function blockedTask(items,db,body,mate,c,context)
    local condition=require("build_condition")
    local function name(m) return (db.species[m.kind] or {}).name or m.kind end
    local function parent(m) return name(m)..(m.level and " · Lv."..m.level or "") end
    local level=body.level and "Lv."..body.level
    local action=condition.blockedAction(c)
    local detail="\n"..condition.blockedDetail(c)
    local guide
    if c.cost and context and context.report and context.report.rejectedGuide
        and not context.policy.builds[context.slot].rework then
        -- Field data alone can suggest the same donor recipe that failed
        -- workshop validation. Wait for a different mate or a new scan.
        context.stalled[context.slot]=body.id
        action=condition.blockedAction(c,require("build_seed_mode").blocked())
    elseif c.cost and context then
        local pool,policy={},require("parent_policy")
        for _,other in ipairs(context.available) do
            if other.id~=body.id and not context.busy[other.id]
                and policy.flags(other,context.policy) and other.plus and other.plus<=policy.effectiveMax(context.policy)
                and not (context.policy.buildUnavailable and context.policy.buildUnavailable[other.id]) then
                pool[#pool+1]=other
            end
        end
        guide=require("build_guidance").replacement(context.policy,context.slot,db,context.raw,context.moleDlc,
            body,mate,c,pool,context.pulse)
        context.stalled[context.slot]=body.id
        local before=#items
        if guide and guide.reference then
            -- A stat route is an example, never a request to scout the body.
            context.stalled[context.slot]=nil
        elseif guide and guide.incompatible and not context.policy.builds[context.slot].rework then
            if context.report then
                guide.action=condition.blockedAction(c,require("build_seed_mode").blocked())
            else
                -- Field forecasts cannot see all native donor recipes.
                guide.action=require("synth_locale").keys("F6 · "..tr("核对亲本","Check parents"))
                guide.location=require("build_guidance_text")()[12]
                guide.reason=name(body).." × "..name(mate)
            end
        elseif guide and (guide.incompatible or c.original and guide.stage==2) then
            -- Even the optimistic benchmark misses this rework's budget.
            -- Keep its source visible, but don't prescribe wasted levels.
            guide.action=require("synth_locale").keys("F6 · "..tr("核对亲本","Check parents"))
                .." · "..guide.donorName.." → "..name(body)
        else
            preparation(guide,pool,context)
        end
        for id in pairs(guide and guide.held or {}) do
            if not context.busy[id] then
                for _,m in ipairs(pool) do
                    if m.id==id then context.charge(m,nil,true,0);break end
                end
            end
        end
        if #items>before then
            for j=before+1,#items do items[j].preparing=body.id end
            guide.action=condition.words()[3].." → "..guide.donorName
        end
        if guide then detail=detail.."\n"..guide.text end
    end
    local title=guide and guide.name or name(body)
    local step=guide and guide.action or action
    items[#items+1]={kind=body.kind,portraitKind=guide and not guide.incompatible and (guide.kind or guide.nextKind or guide.donorKind) or body.kind,
        uid=body.id,mateUid=mate.id,name=title,count=1,mode="build",replacement=guide~=nil and not guide.reference,
        location=guide and guide.location or require("build_peak").hint(),action=step,reason=guide and guide.reason or level,
        brief=title.." · "..step,text=parent(body).." × "..parent(mate)..detail,
        blockedDetail=name(body).." × "..name(mate)..detail}
end

-- Unlike a plain species task, an exact build cannot be paid for by a
-- second copy. A prepared partner also locks a specific physical monster.
local function peakTasks(p,slot,m,db,available,charge,items,context)
    local peak=require("build_peak")
    local labels=require("build_peak_text")()
    local b=p.builds[slot]
    local c=peak.check(p,slot,m)
    local name=db.species[m.kind].name
    local function instruction(action,adjustment,target)
        local level=not adjustment and m.level and "Lv."..m.level or nil
        local text=name.." · "..action..(level and " · "..level or "")
        items[#items+1]={kind=m.kind,uid=m.id,name=name,count=1,mode="build",location=peak.hint(),
            action=action,reason=level,brief=text,text=text,adjustment=adjustment,trainingTarget=target}
    end
    -- The workshop owns verification, lineage and enhancement progress.
    -- The field checklist only asks for work the player can do here.
    if p.buildPending and p.buildPending[slot]==m.id then
        instruction(require("build_seed_mode").words()[8])
        return
    end
    local stalled=context.report
    if stalled and not (c.known and c.breed and p.buildMaxPlus and c.direct) then
        context.rejected=stalled
        return
    end
    if not c.known then return end
    if not c.breed then
        local tasks={}
        if not c.nature then tasks[#tasks+1]=peak.book(b.focus) end
        if not c.size then tasks[#tasks+1]=labels[9].." → "..b.size end
        local adjusting=#tasks>0
        if adjusting and m.trainingNotice then tasks[#tasks+1]=m.trainingNotice end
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
        if #tasks>0 then
            -- At level 100 the remaining action is a manual stat top-up.
            -- It must keep its adjustment marker, with no level prompt.
            local target=not adjusting and m.level and m.level<100 and 100 or nil
            instruction(table.concat(tasks," · "),not target,target)
        end
        return
    end
    -- An archived match can predate a secondary lineage requirement.
    -- Keep it protected until the player explicitly requests another copy.
    if (p.buildLocks and p.buildLocks[m.id]==slot) or not p.buildMaxPlus or not c.direct then return end
    local need=peak.complement(b,m,p.buildFamilies)
    local selected,missing,direct,families,levels,_,recipe=peak.sources(b,m,p.buildFamilies,available,p,slot,db)
    local valid=direct and (peak.predict(b,m,selected[1],p.buildFamilies) or -1)>=c.goal
    if stalled and not valid then
        context.rejected=stalled
        return
    end
    if direct and not valid then return end
    -- Even ready parents must stay committed to this slot. Charging a
    -- ready UID updates the reservation ledger without adding a task.
    if direct then
        local blocked
        levels,blocked=require("build_condition").levels(p,slot,m,selected[1],db,levels)
        if blocked then
            charge(m,nil,true,0)
            if not blocked.cost then charge(selected[1],nil,true,0) end
            context.rejected=stalled or {mate=selected[1],condition=blocked}
            return
        end
    end
    local estimated=levels and levels.estimated
    local before=#items
    charge(m,nil,nil,levels and levels[1],estimated and estimated[1])
    for _,other in ipairs(selected) do charge(other,nil,true,levels and levels[2],estimated and estimated[2]) end
    if direct and context.switched then
        local mate=selected[1]
        if #items==before then
            local check=require("synth_locale").keys(require("build_guidance_text")()[12])
            local label=((db.species[mate.kind] or {}).name or mate.kind).." · Lv."..mate.level
            items[#items+1]={kind=m.kind,uid=m.id,mateUid=mate.id,name=name,count=1,mode="build",
                location=check,action="× "..label,reason="Lv."..m.level,
                brief=name.." × "..label,text=name.." × "..label.."\n"..check}
        else
            for j=before+1,#items do items[j].reviewOnReady=true end
        end
    end
    if recipe and #selected<2 then
        -- A family placeholder would claim an unrelated catch. Show the
        -- actual recipe as advice and keep ownership tied to the body UID.
        local names={}
        for id,row in pairs(db.species) do
            local key=row.catalogId or id
            if not names[key] or key==id then names[key]=row.name end
        end
        local function label(key) return names[key] or key end
        local function side(i)
            local a=recipe.ancestors
            local ingredients=a and (" ("..label(a[i*2-1]).." × "..label(a[i*2])..")") or ""
            return label(recipe.inputs[i])..ingredients
        end
        instruction(require("build_progress").copy()[5].." · "..side(1).." × "..side(2).." → "..label(recipe.output))
    end
    local function recruit(names,keys)
        local choices=table.concat(names," / ")
        local action=tr("按系别捕获","Scout by family")
        local reason=name.." · "..labels[6].." "..c.goal.."/"..c.goal
        local location=action
        if require("build_rework").matches(b,m) then
            local sources=require("parent_sources")
            local source=sources.family(sources.context(db,context.raw,context.moleDlc),keys,b,context.pulse)
            if source and source.location then
                choices=choices.." · "..require("build_guidance_text")()[17].." "..source.name
                location=source.location
                action=labels[1][b.focus].." "..c.goal.."/"..c.goal
                if b.secondary then
                    local goal=require("build_dual").target(b,p.buildFamilies)
                    if goal then action=action.." · "..labels[1][b.secondary].." "..goal.."/"..goal end
                end
                reason=name
            end
        end
        local text=choices.." × 1 · "..reason..(location~=action and "\n"..action.." · "..location or "")
        -- The tracker matches family keys, never a translated display
        -- string. Keep alternatives together but bill both required
        -- grandparent families independently.
        items[#items+1]={kind="\0bf:"..table.concat(keys,"+"),family=true,familyKeys=keys,
            name=choices,count=1,mode="required",location=location,action=action,reason=reason,
            brief=text,text=text}
    end
    if #missing>0 then
        if need then
            for i,f in ipairs(families) do recruit({missing[i]},{f}) end
        else recruit(missing,families) end
    end
end

local evidence=require("build_receipts")

local function newCopyStep(p,i,r,route,db,byId,busy,rows)
    local b=p.builds[i]
    local receipt=evidence.newCopy(b,r)
    if not receipt or not db.species[b.species] then return end
    local step,pair=receipt.cross,receipt.pair
    local price=step or receipt.progress
    if not (type(price)=="table" and type(price.after)=="number" and type(price.before)=="number"
        and price.after>=0 and price.after<price.before) then return end
    local first,second=receipt.body
    if step then
        if step.paused or step.body and step.body~=first or not step.uid or not step.donor then return end
        second=step.donor
        if not (byId[step.uid] and byId[step.uid].kind==b.species and byId[second]
            and byId[second].kind==step.kind and db.species[step.kind]) then return end
        if step.via and not (byId[step.via] and byId[step.via].kind==step.viaKind) then return end
    else
        if not (pair and pair.final and pair.species==b.species) then return end
        first=first or (byId[pair.a] and byId[pair.a].kind==b.species and pair.a or pair.b)
        second=first==pair.a and pair.b or pair.a
    end
    if not (first and second and byId[first] and byId[first].kind==b.species) then return end
    local function matches(row)
        return row.species==(step and step.kind or b.species)
            and (row.a==first and row.b==second or row.a==second and row.b==first)
    end
    if pair and not matches(pair) then return end
    local gate=require("parent_policy")
    local policy=setmetatable({bridgeSlot=i},{__index=p})
    local ids,seen={first,second,step and step.uid,step and step.via},{}
    for _,uid in ipairs(ids) do
        local m=byId[uid]
        if not m or not db.species[m.kind] or seen[uid] or busy[uid] or m.completed or m.completionUnverified
            or not m.level or not m.plus or m.plus>gate.effectiveMax(p)
            or (route.blocked or {})[uid] or (p.buildUnavailable or {})[uid]
            or (p.buildAncestry or {})[uid] or not gate.flags(m,policy) then return end
        seen[uid]=true
    end
    for _,row in ipairs(rows or {}) do
        if row.buildSlot==i then
            if not pair or not matches(row) then return end
        elseif seen[row.a] or seen[row.b] then return end
    end
    local levels=receipt.training or step and step.training or {}
    for uid,n in pairs(levels) do
        if not seen[uid] or math.type(n)~="integer" or n>100 or n<1 then return end
    end
    receipt.body,receipt.training,receipt.materials=first,levels,ids
    return receipt
end

-- A missing book or size seed is an instruction for a specific child, never
-- a reason to reserve it, suppress the slot's training, or scout another copy.
-- Resolve the bag only when creating a checklist from a fresh roster.
local function itemTasks(raw,db,p,claims,items)
    local advice=require("training_items").advice
    local known,paired={},{}
    for _,item in ipairs(items) do
        if item.mode=="build" and item.uid then known[item.uid]=item end
        if item.nextPair and item.uid then
            paired[item.uid]=true
            if item.mateUid then paired[item.mateUid]=true end
        end
    end
    local saved=claims.savedAdvice
    for _,m in ipairs(raw.monsters) do
        local id=m.id
        -- A verified pair needs no further adjustment of either parent.
        -- A trainee already has its own resolved, route-specific advice.
        local skip=paired[id] or claims.parentAdvice and claims.parentAdvice[id]
        local note=not skip and saved and saved[id]
        if not skip and not saved then
            local brief,detail,slot=advice(raw,m,p)
            if brief then note={brief=brief,detail=detail or brief,slot=slot} end
        end
        if note and db.species[m.kind] then
            claims.itemAdvice=claims.itemAdvice or {}
            claims.itemAdvice[id]=note
            local row=known[id]
            if row and not row.adjustment then
                -- The HUD groups build tasks by UID. Keep the verified pair
                -- or blocked-parent step next to the reminder in the same row.
                row.action=row.action.." · "..note.brief
                row.brief=row.brief.." · "..note.brief
                row.text=row.text.."\n"..note.detail
            else
                -- Replace a generic book/size instruction with live stock.
                if not row then
                    row={mode="build",kind=m.kind,uid=id,count=1,name=db.species[m.kind].name}
                    items[#items+1]=row
                end
                row.location=require("training_text").words().open
                row.action=note.brief
                row.brief=row.name.." · "..note.brief
                row.text=row.name.." · "..note.detail
            end
            row.adjustment,row.itemDetail=true,note.detail
            row.buildSlot=row.buildSlot or note.slot
        end
    end
end

-- Add only new work. Keep the checked recipe and its assignments intact;
-- use a separate ledger for the remaining inventory, shared by all slots.
function M.append(raw,db,p,route,rows,claims,sections,moleDlc,reports,index,pulse)
    local function publish(slot,task)
        claims.checkedBuilds=claims.checkedBuilds or {}
        claims.checkedBuilds[slot]=task
    end
    if not (active(p,raw) and raw and raw.monsters and raw.registered and raw.pairSession) then return end
    local owners=claims.owners or {}
    claims.owners,claims.builds=owners,true
    local busy,done,anchor,incoming,locked={},{},{},{},{}
    -- The slot stays finished even if its exact UID needs training or
    -- items. Reopening it here would let a spare start another seed route.
    for uid,slot in pairs(p.buildLocks or {}) do done[slot],busy[uid],locked[slot]=true,true,uid end
    for uid,slot in pairs(p.buildAnchors or {}) do anchor[slot],busy[uid]=uid,true end
    for uid in pairs(owners) do busy[uid]=true end
    for uid in pairs(route.held or {}) do busy[uid]=true end
    for uid in pairs(route.treeLocksByUid or {}) do busy[uid]=true end
    local byId,newSteps,stopped={},{},{}
    local seeds=require("build_seed_mode")
    for _,m in ipairs(raw.monsters) do byId[m.id]=m end
    for i=1,4 do
        if not done[i] and not anchor[i] and seeds.bound(p,i) then
            stopped[i]=seeds.terminal()
        elseif not done[i] and not anchor[i] and not require("build_seed_band").reference(p,i) then
            local step=newCopyStep(p,i,reports and reports[i],route,db,byId,busy,rows)
            if step then
                newSteps[i]=step
                for _,uid in ipairs(step.materials) do busy[uid]=true end
            end
        end
    end
    for uid in pairs(p.bridgeHolds or {}) do busy[uid]=true end
    for slot,r in pairs(reports or {}) do
        local step=r.cross
        if step and not locked[slot] and r.body==anchor[slot] then
            for _,uid in pairs({step.donor,step.uid,step.via}) do busy[uid]=true end
        end
    end
    -- An unregistered goal will provide one copy. Never send the player
    -- down its entire recipe twice while the unlock is in progress.
    for id in pairs(route.goals or {}) do
        if id~=M.target and not raw.registered[id] then incoming[id]=1 end
    end
    local scheduled={}
    for _,row in ipairs(rows or {}) do
        if row.a then busy[row.a]=true end
        if row.b then busy[row.b]=true end
        if row.buildSlot then
            scheduled[row.buildSlot]=row
            done[row.buildSlot]=true -- do not allocate a second recipe to this slot
        elseif row.species and not row.wantedTarget then
            incoming[row.species]=(incoming[row.species] or 0)+1
        end
    end
    local minimum=p.minLevel or 10
    local free,training,partners={},{},{}
    for _,m in ipairs(raw.monsters) do
        if not m.completed and not busy[m.id] and not (route.blocked or {})[m.id]
            and not (p.protectFavorite~=false and m.favorite)
            and not (m.protected and not (m.party or m.reserve or m.favorite)) then
            if p.protectTeam~=false and (m.party or m.reserve) then
                partners[#partners+1]=m
            else free[#free+1]=m end
        end
    end
    local function charge(m,slot,partner,threshold,estimated,buildSlot)
        busy[m.id]=true
        owners[m.id]={target=M.target,slot=slot or m.kind,partner=partner}
        local level=threshold or minimum
        if m.level and m.level<level and db.species[m.kind] then
            local name=db.species[m.kind].name
            local action=estimated and ("≈ Lv.%d"):format(level) or tr("练到 %d 级","Train to level %d"):format(level)
            local brief=name.." · Lv."..m.level.." → "..action
            training[#training+1]={kind=m.kind,uid=m.id,name=name,count=1,mode="training",buildSlot=buildSlot,
                threshold=level,estimated=estimated,location="",action=action,reason="Lv."..m.level,brief=brief,text=brief}
        end
    end
    local slots,anchors,cache={},{},{}
    local losses,receipts={},{}
    claims.stalled={}
    -- A verified intermediate is also a workshop task. A forecast alone
    -- (or a selected slot without this exact pair) cannot mark it ready.
    local function material(i,report)
        if not report or locked[i] then return end
        local row=scheduled[i]
        local pair=report.seedPair or report.seedRoute and report.pair
        if not pair or pair.final or not pair.skills or not db.species[pair.species] then return end
        if row then
            if not row.seedStep or row.a~=pair.a or row.b~=pair.b or row.species~=pair.species then return end
        elseif not (route.field and report.seedPair) then return end
        local a,d=byId[pair.a],byId[pair.b]
        if not (a and d and a~=d and db.species[a.kind] and db.species[d.kind])
            or a.completed or d.completed or a.completionUnverified or d.completionUnverified then return end
        if not row then
            for _,m in ipairs({a,d}) do
                if anchor[i]~=m.id and (busy[m.id] or (route.blocked or {})[m.id]) then return end
            end
        end
        local step=row and row.seedStep or pair.step
        local skills=row and row.skills or pair.skills
        local receipt={a=a.id,b=d.id,step=step,species=pair.species,skills={table.unpack(skills)}}
        publish(i,{seedPair=receipt})
        charge(a,nil,true,0)
        charge(d,nil,true,0)
        local name=db.species[a.kind].name
        local line=name.." · ID "..a.id.." × "..db.species[d.kind].name.." · ID "..d.id.." → "..db.species[pair.species].name
        local action=require("synth_locale").keys("F6 · "..tr("本批准备材料","Preparing materials"))..(step and " · #"..step or "")
        training[#training+1]={mode="build",kind=a.kind,uid=a.id,mateUid=d.id,nextPair=true,seedSlot=i,
            name=name,count=1,action=action,location=line,recipe=true,verifiedPair=true,inherited=receipt.skills,
            brief=name.." · "..action,text=name.." · "..action.."\n"..line}
        done[i],claims.peakTasks=true,true
        return true
    end
    -- An actual terminal offer can skip a provisional field ingredient.
    -- Show the replacement explicitly, including on the next field refresh.
    -- Merely selecting a material or talent step is not such evidence.
    local function finish(i,b,report)
        if not report or locked[i] or not require("build_seed_band").reference(p,i) then return end
        local row=scheduled[i]
        local receipt=report.finish and report or row and evidence.finish(b,report)
        local pair=receipt and receipt.finish
        if not pair or receipt.request~=b.fresh or pair.species~=b.species then return end
        if row then
            if row.a~=pair.a or row.b~=pair.b or row.species~=pair.species then return end
        elseif not route.field then return end
        local gate=require("parent_policy")
        local function available(m)
            if not m or not db.species[m.kind] or m.completed or m.completionUnverified
                or (p.buildUnavailable or {})[m.id] or (p.buildAncestry or {})[m.id] then return false end
            if anchor[i]==m.id then return gate.anchorEligible(m,p) end
            return (row or not busy[m.id]) and not (route.blocked or {})[m.id] and gate.eligible(m,p)
        end
        local a,d=byId[pair.a],byId[pair.b]
        if not (available(a) and available(d) and require("build_rework").freshFits(p,i,a,d)) then return end
        publish(i,receipt)
        charge(a,nil,true,0)
        charge(d,nil,true,0)
        local label=tr("制作 #%d","Build #%d"):format(i).." · "..db.species[b.species].name
        local action=require("synth_locale").keys("F6 · "..tr("本批可完成","Ready this batch"))
        local line=db.species[a.kind].name.." × "..db.species[d.kind].name
        training[#training+1]={mode="build",kind=a.kind,portraitKind=b.species,uid=a.id,mateUid=d.id,nextPair=true,
            seedFinish=true,seedSlot=i,name=label,count=1,action=action,reason=line,location=line,recipe=true,
            verifiedPair=true,inherited=(row and row.skills) or pair.skills,
            brief=label.." · "..action,text=label.." · "..action.."\n"..line}
        done[i],claims.peakTasks=true,true
        return true
    end
    for i=1,4 do
        if pulse then pulse() end
        local b=p.builds[i]
        local report=reports and reports[i]
        local ready=b and (finish(i,b,report) or material(i,report))
        -- Parallel preparatory work cannot cancel a checked training task
        -- for a different, living parent. Never reopen a completed slot.
        local reserve=not ready and not locked[i] and (not done[i] or report and report.seedTask)
            and evidence.seedReceipt(b,report)
        if reserve and reserve.seedTask then
            -- An exact alternative selected by native preview takes
            -- precedence over a forecast from species and stats alone.
            local task=reserve.seedTask
            local trainee=byId[task.uid]
            local row=scheduled[i]
            if task.seedInput and db.species[task.seedInput] or trainee and trainee.kind==task.kind
                and not trainee.completed and not trainee.completionUnverified and trainee.level and trainee.level<task.threshold
                and not (row and (row.a==task.uid or row.b==task.uid))
                and not (p.buildUnavailable or {})[task.uid] and not (p.buildAncestry or {})[task.uid]
                and (anchor[i]==task.uid or not busy[task.uid] and not (route.blocked or {})[task.uid])
                and require("parent_policy").flags(trainee,anchor[i]==task.uid
                    and setmetatable({buildAnchor=task.uid},{__index=p}) or p) then
                for uid in pairs(reserve.held) do
                    if byId[uid] and (anchor[i]==uid or not busy[uid]) then charge(byId[uid],nil,true,0) end
                end
                task.buildSlot=i
                publish(i,reserve)
                training[#training+1]=task
                done[i],claims.peakTasks=true,true
            end
        elseif reserve then
            receipts[i]=reserve
        end
    end
    for i,reserve in pairs(receipts) do
        local report=reports[i]
        local loss=reserve.seedLoss
        local function available(uid)
            local m=byId[uid]
            return m and (not busy[uid] or not owners[uid] and report.held and report.held[uid])
                and not m.completed and not m.completionUnverified
                and not (route.blocked or {})[uid] and not (p.buildUnavailable or {})[uid]
                and not (p.buildAncestry or {})[uid] and require("parent_policy").flags(m,p)
        end
        if available(loss.a) and available(loss.b) then losses[i]=loss end
    end
    if next(losses) then
        local pending=require("build_seed_reserve").pending(losses,db,raw,moleDlc)
        for i=1,4 do
            if pending[i] then
                publish(i,receipts[i])
                claims.buildNeeds=claims.buildNeeds or {}
                for _,need in ipairs(losses[i].needs) do
                    for _,id in ipairs(need.members) do claims.buildNeeds[id]=true end
                end
                for _,item in ipairs(pending[i]) do item.buildSlot=i;training[#training+1]=item end
                for _,uid in ipairs(receipts[i].materials) do charge(byId[uid],nil,true,0) end
                done[i],claims.peakTasks,claims.trackTalents=true,true,true
            end
        end
    end
    local progress
    for i=1,4 do
        local start=#training+1
        local b=p.builds[i]
        local report=not locked[i] and reports and reports[i]
        local step=newSteps[i]
        local fixed=anchor[i] and byId[anchor[i]]
        if b and report and report.seedRejected and not report.pair then
            stopped[i]=report
            publish(i,evidence.rejection(b,report))
        elseif b and fixed and not done[i] and not (report and report.pair) then
            stopped[i]=require("build_cycle").retryNotice(raw,p,i,fixed) or stopped[i]
        end
        if b and not done[i] and not stopped[i] and require("build_seed_band").reference(p,i) then
            local pool={}
            if fixed and not fixed.completed and not (p.blockedParents and p.blockedParents[fixed.id]) then pool[1]=fixed end
            progress=progress or require("build_seed_steps").progress(p,raw,busy,route.blocked,locked,nil,db,pulse)
            for _,m in ipairs(free) do
                if not busy[m.id] and (not progress[m.id] or progress[m.id]==i) then pool[#pool+1]=m end
            end
            local task,held=require("build_seed_steps").task(p,i,db,raw,moleDlc,pool,pulse)
            if task then
                for id in pairs(held) do charge(byId[id],nil,true,0) end
                training[#training+1]=task
                done[i],claims.peakTasks=true,true
            end
        end
        if stopped[i] and not done[i] and db.species[b.species] then
            -- No UID, capture target or material hold. Keep other slots
            -- actionable and leave actual completed monsters alone.
            local state,label=stopped[i],db.species[b.species].name
            done[i],claims.peakTasks=true,true
            training[#training+1]={kind=b.species,mode="build",name=label,count=1,seedLimit=state.seedLimit,
                action=state.status,brief=label.." · "..state.status,text=label.." · "..state.detail,seedRejected=state.seedRejected,
                retryNotice=state.retryNotice,reason=state.short,location=state.detail}
        elseif step then
            publish(i,step)
            claims.peakTasks=true
            local before=#training
            for _,uid in ipairs(step.materials) do
                charge(byId[uid],nil,false,step.training[uid] or 0,true)
            end
            if #training==before then
                local body,mate=byId[step.body],byId[step.materials[2]]
                local label=db.species[body.kind].name
                local dest=db.species[step.cross and step.cross.kind or b.species].name
                local nextPair=db.species[mate.kind].name.." #"..mate.id.." → "..dest
                local line=label.." × "..nextPair
                local action=(step.status or require("build_strategy").words()[1]).." · F6"
                training[#training+1]={kind=body.kind,uid=body.id,mateUid=mate.id,mode="build",recipe=true,
                    count=1,name=label,action=action,reason=nextPair,location=line,nextPair=true,
                    text=step.detail or line,brief=line.." · "..action}
            end
            done[i]=true
        end
        -- Keep the current carrier and all detour materials together. A
        -- field receipt can suggest tasks, never authorize a birth.
        if b and b.rework and anchor[i] and not done[i] and (b.bridgeKind or report and report.cross and report.body==anchor[i]) then
            local body=byId[anchor[i]]
            if body and require("build_rework").matches(b,body) then
                local view=require("bridge_view")
                if not (report and report.cross and report.body==body.id) then
                    report=view.field(p,i,body,db,byId,route.blocked)
                end
                local step=report.cross
                claims.peakTasks=true
                claims.stalled[i]=body.id
                publish(i,{body=body.id,cross=step,detail=report.detail,status=report.status})
                local paid,trained={},false
                for _,uid in ipairs({body.id,step.donor or false,step.uid or false,step.via}) do
                    if not paid[uid] and byId[uid] then
                        local required=step.training and step.training[uid]
                        if required and byId[uid].level<required then trained=true end
                        charge(byId[uid],nil,true,required or 0,true)
                        paid[uid]=true
                    end
                end
                if not trained then
                    local label=db.species[body.kind].name
                    local target=db.species[b.species].name
                    local action=report.status.." · F6"
                    local dest=step.paused and target.." #"..step.uid or b.bridgeKind and not b.bridgeVia and target or db.species[step.kind].name
                    training[#training+1]={kind=body.kind,uid=body.id,mateUid=step.donor,mode="build",count=1,
                        name=label,action=action,reason=dest,location=dest,
                        text=report.detail,brief=label.." → "..dest.." · "..action}
                end
                done[i]=true
            end
        end
        -- A checked material recipe can supersede the provisional field
        -- forecast too. Its parent UIDs are distinct from the waiting body.
        local ready=report and report.checkedPair
        if b and not done[i] and ready and ready.species then
            local gate=require("parent_policy")
            local function available(uid)
                local m=byId[uid]
                return m and db.species[m.kind] and not busy[uid] and not m.completed
                    and not m.completionUnverified and not (route.blocked or {})[uid]
                    and not (p.buildUnavailable or {})[uid] and gate.flags(m,p)
            end
            if not (available(ready.a) and available(ready.b) and ready.a~=ready.b
                and db.species[ready.species] and byId[ready.body] and byId[ready.body].kind==b.species) then
                ready=nil
            end
        end
        if b and not done[i] and ready and byId[ready.a] and byId[ready.b] then
            publish(i,{checkedPair={a=ready.a,b=ready.b,species=ready.species,body=ready.body,skills=ready.skills}})
            if ready.species then
                claims.peakTasks=true
                local a,d=byId[ready.a],byId[ready.b]
                local label=db.species[a.kind].name.." #"..a.id
                local dest=db.species[d.kind].name.." #"..d.id.." → "..db.species[ready.species].name
                local line=label.." × "..dest
                local action=require("synth_locale").keys("F6 · "..tr("本批准备材料","Preparing materials"))
                training[#training+1]={kind=a.kind,uid=a.id,mateUid=d.id,mode="build",nextPair=true,
                    verifiedPair=true,inherited=ready.skills,recipe=true,
                    count=1,name=label,action=action,reason=dest,location=line,text=line,brief=line.." · "..action}
            end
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
                local checked=evidence.checkedCondition(report)
                publish(i,checked)
                -- A known failed forecast is diagnostic, not an exclusive
                -- claim on the rejected mate. Respect real training holds
                -- and keep both parents until unreadable data is resolved.
                if c.blocked then
                    local uid=report.body or anchor[i]
                    if uid==d.id or uid~=a.id and d.kind==b.species then a,d=d,a end
                end
                if c.blocked and c.cost and b.focus then
                    charge(a,nil,true,0)
                    anchors[#anchors+1]={slot=i,body=a,report={mate=d,condition=c,rejectedGuide=checked.rejectedGuide}}
                else
                    local before=#training
                    charge(a,nil,true,not c.blocked and report.training[c.a] or 0,c.estimated)
                    charge(d,nil,true,not c.blocked and report.training[c.b] or 0,c.estimated)
                    -- Exact levels also need a fresh check once both parents
                    -- are ready. Their inherited stats may now open a route.
                    for j=before+1,#training do
                        training[j].checkSlot=i
                        training[j].mateUid=training[j].uid==a.id and d.id or a.id
                    end
                    if c.blocked then blockedTask(training,db,a,d,c) end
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
                publish(i,{missingSkills=missing,missingSources=leaves})
            end
            if missing then
                require("scout_talents").waiting(db,missing,leaves,claims)
                done[i]=true
            end
        end
        if b and (not done[i] or locked[i]) and db.species[b.species] then
            local uid=locked[i] or anchor[i]
            if uid then
                local m=byId[uid]
                if m and (not locked[i] or b.focus and (m.baseStats or (p.buildAdjustments or {})[uid]==i)) then
                    owners[m.id]={target=M.target,slot=m.kind}
                    if b.focus then anchors[#anchors+1]={slot=i,body=m} else charge(m) end
                end
            else slots[#slots+1]={slot=i,kind=b.species,skills=b.skills,owned={}} end
        end
        for j=start,#training do training[j].buildSlot=i end
    end
    table.sort(slots,function(a,b)
        if #a.skills~=#b.skills then return #a.skills>#b.skills end
        return a.slot<b.slot
    end)
    local function record(job,m)
        job.carriers=job.carriers or {}
        job.carriers[#job.carriers+1]=m
        for _,tree in ipairs(job.skills) do if has(m,tree) then job.owned[tree]=true end end
    end
    local function assign(job,m)
        charge(m,nil,nil,nil,nil,job.slot)
        record(job,m)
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
    local function need(id,slot)
        local row=byKind[id]
        if not row then
            row={id=id,n=0,slots={}}
            requests[#requests+1],byKind[id]=row,row
        end
        row.n=row.n+1
        row.slots[slot]=(row.slots[slot] or 0)+1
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
    local bodies=assignBodies(slots,free,nil,progress)
    for i,job in ipairs(slots) do
        if not job.pending then
            if bodies[i] then assign(job,bodies[i])
            elseif require("scout_path").source(inventory(),job.kind) then need(job.kind,job.slot)
            elseif require("scout_path").gift(inventory(),job.kind) then
                -- Never count an unlocked entry as an available parent.
                local title,action=require("scout_path").giftHint(db,job.kind)
                local text=title.." · "..action
                items[#items+1]={kind=job.kind,mode="gift",giftSource=job.kind,count=1,
                    name=title,action=action,location=action,brief=text,text=text,buildSlot=job.slot}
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
                item.buildSlot=job.slot
                items[#items+1]=item
                local row=db.species[item.kind]
                if row and row.innate then job.owned[row.innate]=true end
            end
            for _,m in ipairs(free) do
                if c.ledger.used[m.id] and not busy[m.id] then
                    local claim=c.ledger.claims.owners[m.id]
                    charge(m,claim and claim.slot,nil,nil,nil,job.slot)
                    record(job,m)
                end
            end
        end
    end
    -- Pay every slot's exact trees before looking for a lower tier. One
    -- recruit can supply several tiers on its own route but not two slots.
    for _,job in ipairs(slots) do
        if not job.pending then while selectDonor(job) do end end
    end
    local donors=require("build_donors")
    local function booster(job,stem,target)
        local best,tier
        local function inspect(m)
            for i,t in ipairs(m.skills or {}) do
                local id=type(t)=="table" and t.id or t
                local line,n=donors.booster(db,id)
                if line==stem and n<target then
                    claims.buildNeeds[id]=true
                    -- An exact tree still transfers without SP. A lower
                    -- tier must evolve before it can satisfy this target.
                    if not ((m.favorite or m.party or m.reserve) and donors.needsInvestment(db,m,i))
                        and (not best or n>tier or n==tier and m.level>best.level) then best,tier=m,n end
                end
            end
        end
        for _,m in ipairs(job.carriers or {}) do inspect(m) end
        if best then return end
        for _,m in ipairs(free) do if not busy[m.id] then inspect(m) end end
        if best then assign(job,best);return end
        local root=stem.."1"
        claims.external=claims.external or {}
        claims.external[root]=(claims.external[root] or 0)+1
    end
    for _,job in ipairs(slots) do
        if not job.pending then
            local lines={}
            for _,tree in ipairs(job.skills) do
                if not job.owned[tree] then
                    claims.buildNeeds=claims.buildNeeds or {}
                    claims.buildNeeds[tree]=true
                    claims.buildTalentCounts=claims.buildTalentCounts or {}
                    claims.buildTalentCounts[tree]=(claims.buildTalentCounts[tree] or 0)+1
                    local ids=donors.sources(db,tree,raw,moleDlc,inventory())
                    if ids and ids[1] then need(ids[1],job.slot)
                    else
                        local stem,tier=donors.booster(db,tree)
                        if stem then lines[stem]=math.min(lines[stem] or tier,tier) end
                    end
                end
            end
            for _,tree in ipairs(job.skills) do
                local stem=donors.booster(db,tree)
                if lines[stem] then booster(job,stem,lines[stem]);lines[stem]=nil end
            end
        end
    end
    -- An exact body or needed talent must never double as another slot's
    -- flexible family ingredient. Reuse the same paid-UID ledger.
    local suggestions={}
    for _,entry in ipairs(anchors) do
        if pulse then pulse() end
        local available={}
        local switched=entry.report~=nil or (route.previousBlocks or {})[entry.slot]==entry.body.id
        for _,pool in ipairs(switched and {free} or {free,partners}) do
            for _,other in ipairs(pool) do
                if not busy[other.id] and not (entry.report and entry.report.mate.id==other.id) then
                    available[#available+1]=other
                end
            end
        end
        claims.peakTasks=true
        local context={policy=p,slot=entry.slot,available=free,raw=raw,moleDlc=moleDlc,
            busy=busy,charge=charge,body=entry.body,
            report=entry.report,switched=switched,stalled=claims.stalled,pulse=pulse}
        local start=#training+1
        peakTasks(p,entry.slot,entry.body,db,available,charge,training,context)
        for j=start,#training do training[j].buildSlot=entry.slot end
        if context.rejected then suggestions[#suggestions+1]=context end
    end
    -- Advisory ingredient requests cannot take another build's ready mate.
    for _,context in ipairs(suggestions) do
        if pulse then pulse() end
        local rejected=context.rejected
        local start=#training+1
        blockedTask(training,db,context.body,rejected.mate,rejected.condition,context)
        for j=start,#training do training[j].buildSlot=context.slot end
    end
    if requests[1] then
        for _,item in ipairs(require("route_advice").replacements(inventory(),requests)) do
            local demand=byKind[item.kind]
            if demand and demand.n==item.count then item.slotCounts=demand.slots end
            items[#items+1]=item
        end
    end
    require("material_guidance").decorate(raw,training,claims,p)
    for _,item in ipairs(training) do items[#items+1]=item end
    itemTasks(raw,db,p,claims,items)
    if items[1] then
        require("material_guidance").identify(items,p,db,byId)
        sections[#sections+1]={label=tr("怪物","Monsters"),role="gold",members=items,buildTasks=true,scouting=true}
    end
end
return M
