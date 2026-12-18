-- Each slot buys one actual monster with an exact set of native talent IDs.
-- A recipe graph is only a source of suggestions. Every step must exist in
-- the current game offers and survive the same inheritance checks as F9.
local stages=require("build_seed_mode").stages
local tr=require("synth_locale").t
local roster=require("build_roster")
local peak=require("build_peak")
local routes=require("species_routes")
local skillGate=require("build_skill_gate")
local safety=require("parent_policy")
local priorities=require("synthesis_priorities")
local rework=require("build_rework")
local M={}

local paused={
    ["zh-Hans"]={"待核对","请重新扫描牧场，核对当前个体。","这只亲本无法保留目标血统，请重新规划。"},
    ["zh-Hant"]={"待核對","請重新掃描牧場，核對目前個體。","這隻親本無法保留目標血統，請重新規劃。"},
    en={"Check needed","Rescan the paddock to check this monster.","This parent cannot keep the target lineage. Plan again."},
    fr={"À vérifier","Vérifiez le monstre dans le parc.","Ce parent ne peut pas préserver la lignée. Recalculez le plan."},
    it={"Da verificare","Controlla il mostro nel recinto.","Questo genitore non conserva il lignaggio. Ricalcola il piano."},
    de={"Überprüfen","Prüfe das Monster im Gehege.","Die Zielabstammung ist mit diesem Elternteil unerreichbar. Plane neu."},
    es={"Por revisar","Comprueba el monstruo en el prado.","Este progenitor no conserva el linaje. Recalcula el plan."},
    ja={"要確認","牧場を再確認してください。","この親では目標の血統を維持できません。再検索してください。"},
    ko={"확인 필요","목장을 다시 확인하세요.","이 부모로는 목표 혈통을 유지할 수 없습니다. 다시 계획하세요."}}
local function pausedRework(body,details)
    local text=paused[require("synth_locale").current()] or paused.en
    local note=text[body and 3 or 2]
    return {status=text[1],short=text[1],body=body,note=note,
        detail=details and (note.."\n"..details) or note,reworkPaused=true}
end

local function name(list,id)
    local n=list[id] and list[id].name
    return n and n~="" and n or id
end

local function pendingBudget(uid)
    local label=(paused[require("synth_locale").current()] or paused.en)[1]
    local note=require("build_seed_mode").words()[8]
    return {body=uid,budgetPending=true,status=label,short=label,note=note,detail="ID "..uid.." · "..note}
end

local function enhancementStatus(p,m,slot,blocked)
    if p.builds[slot].bridgeKind then
        return require("bridge_view").pending(p,slot,m)
    end
    local need
    local summary,detail,check
    if p.builds[slot].focus then
        summary,detail,check=peak.describe(p,slot,m)
    end
    if p.buildAncestry and p.buildAncestry[m.id] then
        need=tr("此个体同时满足特殊血统，已暂停强化。请先准备替代个体。","This monster also carries a required lineage. Enhancement is paused until a substitute is available.")
    elseif (m.level or 0)<(p.minLevel or 10) then
        need=tr("需练到 %d 级","Train to level %d"):format(p.minLevel or 10)
    elseif blocked or not safety.anchorEligible(m,p) then
        need=tr("亲本保护或筛选条件阻止强化。","Parent safeguards or filters prevent enhancement.")
    else
        need=tr("配装已齐，等待可提升强化值的搭档。","The build is ready. Waiting for a compatible partner who can raise its plus value.")
    end
    if check and check.reworking then
        -- An off-family special recipe may require two other parents.
        -- Use the same branch test as anchorEligible, never the score alone.
        if check.known and not check.direct then return pausedRework(m.id,detail) end
        summary=rework.label()
        if not blocked and safety.anchorEligible(m,p) then need=nil end
    end
    if check then
        local note
        if need and check.breed and check.direct and p.buildMaxPlus and
            (blocked or not safety.anchorEligible(m,p) or check.score>=check.goal) then
            note=need
            detail=detail.."\n"..note
        end
        return {body=m.id,status=summary,short=summary,note=note,detail=("ID %s · "):format(m.id)..detail}
    end
    return {status=tr("配装已齐，待强化","Build ready for enhancement"),short=tr("待强化","Needs boost"),
        detail=("ID %s · +%d / +%d · %s"):format(m.id,m.plus,p.buildCaps[slot].cap,need)}
end

local function dexFirst()
    return {pendingDex=true,status=tr("图鉴优先","Monsterpedia first"),
        detail=tr("本批先开图鉴。合成后重新搜索，再按实际技能继续制作。","Unlock the entry first. Search again after synthesis to plan from the actual talents.")}
end

-- The same not-yet-equipped individual cannot be the body of four
-- duplicate targets. Use the HUD's small joint assignment both before
-- scanning and after direct offers consume parents. These are tentative
-- claims only, never a completed build or a saved individual ID.
local function partialBodies(items,raw,p,busy,blocked,progress)
    local jobs,free,chosen={},{},{}
    for slot=1,4 do
        local item=items[slot]
        if item then
            jobs[#jobs+1]={slot=slot,kind=item.species,skills=item.skills,owned={}}
        end
    end
    if #jobs==0 then return chosen end
    for _,m in ipairs(raw.monsters) do
        if m.level and not busy[m.id] and not (blocked and blocked[m.id]) and safety.flags(m,p)
            and not (p.protectFavorite~=false and m.favorite)
            and not (p.protectTeam~=false and (m.party or m.reserve)) then
            free[#free+1]=m
        end
    end
    local result=require("build_assignment").assignBodies(jobs,free,nil,progress)
    for i,job in ipairs(jobs) do chosen[job.slot]=result[i] end
    return chosen
end

function M.report(builds,raw,db,scan,settings,moleDlc)
    local report={}
    for slot,value in pairs(scan and scan.buildReport or {}) do report[slot]=value end
    local context=scan and scan.input and scan.input.parentContext
    local p=context and context.policy or scan and scan.policy
    if not p or not p.buildLocks then
        p=safety.copy(settings or {}) or {}
        p.builds=builds
        roster.setCaps(p,db)
        if settings and settings.wantedEnabled then require("species_route_graph").bindGoals(p,db,raw.registered) end
        safety.bindBuilds(p,raw.monsters,raw)
    end
    local verified={}
    for _,m in ipairs(raw.monsters) do
        local slot=p.buildLocks[m.id]
        local anchor=p.buildAnchors and p.buildAnchors[m.id]
        if anchor and rework.matches(builds[anchor],m) then verified[anchor]=m end
        if slot and builds[slot] then
            local extra=""
            local status,short=tr("已完成并锁定","Completed and protected"),tr("已完成","Completed")
            local adjust,pending
            if p.builds[slot].focus then
                local step,detail,check=peak.describe(p,slot,m)
                if not check.met and m.completed and p.builds[slot].secondary then
                    pending=true
                    status,short=tr("已锁定","Locked"),tr("已锁定","Locked")
                elseif not check.strict then
                    status=tr("已锁定","Locked").." · "..step
                    short=step
                    adjust=true
                end
                extra="\n"..detail
            end
            report[slot]={status=status,short=short,strict=not (pending or adjust),adjust=adjust,secondaryPending=pending,
                body=m.id,finished=true,detail=name(db.species,m.kind).." · ID "..m.id..
                    (m.favorite and " · "..tr("已收藏","Favorite") or "")..extra}
        elseif anchor and p.buildPending and p.buildPending[anchor]==m.id then
            report[anchor]=pendingBudget(m.id)
        elseif anchor and not report[anchor] then report[anchor]=enhancementStatus(p,m,anchor) end
    end
    -- Rework names one archived UID. If the original is absent or ambiguous
    -- neither a cached scan nor partialBodies may show a stand-in.
    local bodies
    for slot,b in pairs(builds or {}) do
        if b.rework and not verified[slot] then
            report[slot]=pausedRework()
            if not bodies then
                bodies={}
                for k,v in pairs(p.buildBodies or {}) do bodies[k]=v end
            end
            bodies[slot]=nil
        end
    end
    -- Forecasts may use only free partners. Keep the snapshot of claims
    -- local to the view so it cannot affect F9 or the planning cache.
    local busy={}
    local route=scan and scan.wantedRoute or {}
    for _,group in ipairs({route.held or {},route.treeLocksByUid or {},context and context.blocked or {},p.blockedParents or {}}) do
        for uid in pairs(group) do busy[uid]=true end
    end
    for _,row in ipairs(route.rows or {}) do
        if row.a and row.b then busy[row.a],busy[row.b]=true,true end
    end
    for slot,r in pairs(report) do
        if r.pair then busy[r.pair.a],busy[r.pair.b]=slot,slot end
        for uid in pairs(r.held or {}) do busy[uid]=slot end
    end
    local waiting={}
    for slot,b in pairs(builds or {}) do
        if not report[slot] then waiting[slot]=b end
    end
    for slot,m in pairs(partialBodies(waiting,raw,p,busy)) do
        report[slot]={body=m.id,needsScan=true}
        busy[m.id]=slot
    end
    -- Checked material tasks are priced without a bag in the solver.
    -- Resolve only the displayed action on a new UI snapshot. Keep the
    -- original route, holds and any unrelated pair status untouched.
    for slot,r in pairs(report) do
        local t=r.seedTask
        if t and t.mode=="training" and t.seedSize and t.seedNature and t.brief and r.status==t.brief then
            local rows={t}
            require("material_guidance").decorate(raw,rows,{},settings or p)
            local view=rows[1]
            if view~=t and view.brief then
                local copy={}
                for k,v in pairs(r) do copy[k]=v end
                copy.status=view.brief
                copy.detail=view.text..((t.text or ""):match("\n.*") or "")
                if r.note==t.text then copy.note=copy.detail end
                report[slot]=copy
            end
        end
    end
    if moleDlc==nil and scan then moleDlc=scan.moleDlc end
    if moleDlc==nil and settings then moleDlc=settings.moleDlc end
    return report,setmetatable({buildUnavailable=busy,moleDlc=moleDlc,buildBodies=bodies},{__index=p})
end

local function profile(scan)
    local bag={}
    for _,m in ipairs(scan.raw.monsters) do
        local set={}
        for _,skill in ipairs(m.skills) do set[skill.id]=true end
        bag[m.id]=set
    end
    return bag
end

-- Track exact upgrades separately from the floor of an evolution family.
-- A lower tier counts for reserves, but is never a finished build talent.
local function request(scan,slot,item,busy,bag,cache,finishing,progress)
    local job={slot=slot,item=item,offers={},steps={},needs={},sources={},talents={},best=-1,combined=0,
        finishing=finishing}
    local queue,available,free={},{},{}
    local ctx=scan.input.parentContext
    job.policy=ctx.policy
    local innate=scan.db.species[item.species].innate
    if innate then available[innate]=true end
    for _,m in ipairs(scan.raw.monsters) do
        if not busy[m.id] and (not progress[m.id] or progress[m.id]==slot)
            and not (ctx.blocked and ctx.blocked[m.id]) and safety.flags(m,ctx.policy) then
            free[m.id]=true
            for id in pairs(bag[m.id]) do available[id]=true end
        end
    end
    for _,id in ipairs(item.skills) do
        job.needs[id]=0
        queue[#queue+1]=id
    end
    local recipes=scan.index.recipes
    if recipes and recipes.nextSkills then
        for _,id in ipairs(queue) do
            -- Keep the option to evolve a direct target in place. Never
            -- manufacture a lower tier after its result is already present.
            for _,recipe in ipairs(skillGate.routes(scan.index,id,cache)) do
                for _,part in ipairs(recipe) do
                    job.sources[part]=true
                    if not available[id] and not job.needs[part] then
                        queue[#queue+1]=part
                        job.needs[part]=job.needs[id]+1
                    end
                end
            end
        end
    end
    local coverage={}
    for _,m in ipairs(scan.raw.monsters) do
        if free[m.id] then
            local count=0
            for _,id in ipairs(item.skills) do if bag[m.id][id] then count=count+1 end end
            coverage[m.id]=count
            for id in pairs(bag[m.id]) do
                if job.needs[id] then
                    local other=job.talents[id]
                    -- A newly consolidated donor is worth more than isolated
                    -- copies on older monsters, even before it can breed.
                    if not other or count>coverage[other.id] or count==coverage[other.id] and m.level>other.level then
                        job.talents[id]=m
                    end
                end
            end
            job.combined=math.max(job.combined,count)
            if m.kind==item.species and (count>job.best or count==job.best and m.level>job.base.level) then
                job.best,job.base=count,m
            end
        elseif busy[m.id] and m.kind==item.species and not scan.input.parentContext.policy.buildLocks[m.id]
            and not (scan.input.parentContext.policy.buildAnchors or {})[m.id] then
            -- A Monsterpedia claim is temporary. Do not rebuild its entire
            -- tree while a trained (or trainable) copy is waiting there.
            job.reserved=m
        end
    end
    if scan.wantedRoute then
        for _,row in ipairs(scan.wantedRoute.rows) do
            if row.species==item.species then job.incoming=true end
        end
    end
    return job
end

-- Compare the birth goal first. Even a very large stat or seed deficit
-- cannot outweigh a required pedigree, enhancement or talent constraint.
local function outranks(prior,score,quality,focus,tie)
    if prior.score~=score then return score>prior.score end
    if prior.quality~=quality then return quality>prior.quality end
    if prior.focus~=focus then return focus>prior.focus end
    return tie>prior.tie
end

-- Keep the strongest offers with different parent choices. The bounded
-- shortlist limits native inheritance probes even on a full paddock.
local function offer(job,edge,child,required,score,final,quality,focus,tie)
    quality,focus,tie=quality or 0,focus or 0,tie or 0
    local list=final and job.offers or job.steps
    -- Thousands of equally good pairs can all start with the same monster.
    -- Keep a few independent alternatives for repeated slots as well.
    if not list.backup then list.backup,list.seen={},{} end
    if #list.backup<8 and not list.seen[edge.a] and not list.seen[edge.b] then
        list.seen[edge.a],list.seen[edge.b]=true,true
        list.backup[#list.backup+1]={edge=edge,child=child,required=required,score=score,final=final,
            quality=quality,focus=focus,tie=tie}
    end
    -- All legal partners may share a single anchor. An independent-edge
    -- backup alone would discard the only in-budget choice after 40 offers.
    if final and quality<=0 and quality>-10000 and job.item and job.item.focus and
        (not list.within or outranks(list.within,score,quality,focus,tie)) then
        list.within={edge=edge,child=child,required=required,score=score,final=final,
            quality=quality,focus=focus,tie=tie}
    end
    if #list>=40 and not outranks(list[#list],score,quality,focus,tie) then
        -- A fixed body has at most one offer per donor. Keep alternatives
        -- outside the ordinary shortlist for stat-gated partner changes.
        if job.body and quality<=0 and quality>-math.huge then
            return {edge=edge,child=child,required=required,score=score,final=final,
                quality=quality,focus=focus,tie=tie}
        end
        return
    end
    local pos=#list+1
    for i,v in ipairs(list) do
        local higher=outranks(v,score,quality,focus,tie)
        if v.edge==edge and (final or v.child.species==child.species) then
            if not higher then return end
            table.remove(list,i)
            -- An improved variant cannot move behind its old position.
            pos=math.min(pos,i)
            break
        end
        if higher and pos>i then pos=i end
    end
    table.insert(list,pos,{edge=edge,child=child,required=required,score=score,final=final,
        quality=quality,focus=focus,tie=tie})
    local dropped=list[41]
    list[41]=nil
    return dropped
end

-- Compare equally productive pairs by the co-op talents that cannot fit
-- after the requested talents. The native preview still decides the loss.
local function onlineCost(job,a,b,required,room)
    local left,right=job.online[a],job.online[b]
    if not left and not right then return 0 end
    local duplicates,other,last=0,0,0
    if left then
        for id,stock in pairs(left) do
            local both=right and right[id]
            if both then duplicates=duplicates+1 end
            if not required[id] then
                other=other+1
                if stock<=(both and 2 or 1) then last=last+1 end
            end
        end
    end
    if right then
        for id,stock in pairs(right) do
            if not (left and left[id]) and not required[id] then
                other=other+1
                if stock<=1 then last=last+1 end
            end
        end
    end
    -- Losing one last copy costs more than six replaceable copies.
    return 8*math.max(0,last-room)+duplicates+math.max(0,other-room)
end

local function canFinish(p,slot,a,b,rank)
    if p.builds[slot].focus then return require("build_rework").freshFits(p,slot,a,b) end
    return not p.buildMaxPlus or select(3,priorities.enhancement(a,b,rank))==priorities.cap(rank)
end

local function consider(job,edge,child,db,bag,plan,byId)
    local a,b=edge.a,edge.b
    local item=job.item
    local target=child.species==item.species
    -- Do not create or rebreed a partial body while a talent still needs
    -- outside acquisition. Only a new, independently reachable talent
    -- justifies spending a pair during this wait.
    if job.missingSkills and target then return end
    local innate=db.species[child.species].innate
    local left,right=bag[a],bag[b]
    local made=plan and plan.targetSet
    local count=0
    for _,id in ipairs(item.skills) do
        if id==innate or left[id] or right[id] or made and made[id] then count=count+1 end
    end
    local final=target and count==#item.skills
    -- Only another complete build may compete with a ready final pair.
    -- Inheriting the right talents on a low-plus intermediate is not enough.
    if job.finishing[a] or job.finishing[b] then
        if not final or not canFinish(job.policy,job.slot,byId[a],byId[b],child.rank) then return end
        job.direct=true
    end
    -- The best free donor can already carry every requested talent.
    -- Its presence is not a completion proof. Finished slots were removed
    -- before collection, so still evaluate native full matches.
    local progress=final or target and count>job.best and (count>0 or not (job.reserved or job.incoming))
    local merge=not job.missingSkills and count>math.max(job.combined,1)
    local fresh,depth
    if not (progress or merge) then
        -- A partial body can be the only carrier of a fusion ingredient.
        -- Keep its species and every finished tree when upgrading that
        -- ingredient in place. Never spend it solely to move a talent.
        local retained=byId[a].kind==item.species or byId[b].kind==item.species
        if retained and not target then return end
        local function check(id)
            if job.preparable and not job.preparable[id] then return end
            local d=job.needs[id]
            if d and not job.talents[id] and (not depth or d<depth or d==depth and id<fresh) then fresh,depth=id,d end
        end
        check(innate)
        if made then for id in pairs(made) do check(id) end end
        if not fresh or retained and not (made and made[fresh]) then return end
    elseif not target and (byId[a].kind==item.species or byId[b].kind==item.species) then return end
    local required={}
    for _,id in ipairs(item.skills) do
        if id==innate or left[id] or right[id] or made and made[id] then required[id]=true end
    end
    if fresh and depth>0 then
        if count>=3 then return end
        required[fresh]=true
    end
    local value=(progress and 500000 or merge and 300000 or 100000-depth*1000)+count*10000
    local room=3-count-((fresh and depth>0) and 1 or 0)
    if job.keep then
        for id in pairs(job.keep) do
            if not required[id] and (left[id] or right[id]) then
                if room==0 then return end
                required[id],room=true,room-1
            end
        end
    end
    value=value*1000-onlineCost(job,a,b,required,room)*10000+child.rank*100
    local tie=byId[a].plus+byId[b].plus-(plan and plan.cost or 0)
    local after
    if target and (job.maxPlus or item.focus) then
        after=select(3,priorities.enhancement(byId[a],byId[b],child.rank))
        -- Disabling further crosses must not demote a birth which
        -- already reaches the required cap in this batch.
        if job.maxPlus or final then value=value+(after or 0)*1000 end
    end
    if item.focus and target then
        -- All talent-evolution variants of this edge share the same birth.
        if job.lastEdge~=edge or job.lastFinal~=final then
            job.lastEdge,job.lastFinal=edge,final
            job.ancestry=peak.predict(item,byId[a],byId[b],job.families) or -1
            job.side=item.secondary and require("build_dual").predict(item,byId[a],byId[b],job.families) or 0
            local interim=not final or job.ancestry<peak.goalScore(item,job.families) or after~=priorities.cap(child.rank)
                or item.secondary and not require("build_dual").canPair(item,byId[a],byId[b],job.families)
            job.quality,job.focus=peak.offerQuality(item,byId[a],byId[b],job.policy,job.slot,interim)
        end
        if final then value=value+job.ancestry*120000+job.side*1000 end
        offer(job,edge,child,required,value,final,job.quality,job.focus,tie)
    else
        offer(job,edge,child,required,value+tie,final)
    end
end

local function collect(scan,jobs,busy,bag,parents,protected)
    local input,db=scan.input,scan.db
    local ctx,online=input.parentContext,{}
    for uid,set in pairs(bag) do
        for id in pairs(set) do
            if safety.online(ctx.policy,id) then
                online[uid]=online[uid] or {}
                online[uid][id]=ctx.stock[id] or 0
            end
        end
    end
    local active={}
    for _,job in ipairs(jobs) do
        if job.preparable and not next(job.preparable) then goto nextJob end
        active[#active+1]=job
        job.online=online
        job.maxPlus=ctx.policy.buildMaxPlus
        job.families=ctx.policy.buildFamilies
        local relevant={}
        for uid,set in pairs(bag) do
            for id in pairs(set) do
                if job.sources[id] then relevant[uid]=2
                elseif job.needs[id] then relevant[uid]=relevant[uid] or 1 end
            end
        end
        job.relevant=relevant
        ::nextJob::
    end
    if #active==0 then return online end
    -- Ordinary and reserve-only edges share native child records. Walk
    -- both in place so a full paddock needs no second copy of the graph.
    local ordinary,extra=#input.pairs,scan.buildExtras or {}
    for i=1,ordinary+#extra do
        local e=input.pairs[i] or extra[i-ordinary]
        if i%128==0 then input.pulse() end
        if not e.routeOnly and not busy[e.a] and not busy[e.b] then
            local plans
            for _,job in ipairs(active) do
                if protected[e.a] and protected[e.a]~=job.slot or protected[e.b] and protected[e.b]~=job.slot then goto skip end
                local a,b=job.relevant[e.a],job.relevant[e.b]
                local evolve=a==2 or b==2
                if evolve and not plans then plans=scan.index:options(parents(scan,e.a,e.b)) end
                for _,child in ipairs(e.children) do
                    local target=child.species==job.item.species
                    if target and not job.finishing[e.a] and not job.finishing[e.b] then job.direct=true end
                    local innate=db.species[child.species].innate
                    if target or evolve or a and b or job.needs[innate] then
                        if evolve and plans then
                            for _,plan in ipairs(plans) do consider(job,e,child,db,bag,plan,scan.byId) end
                        else consider(job,e,child,db,bag,nil,scan.byId) end
                    end
                end
                ::skip::
            end
        end
    end
    for _,job in ipairs(jobs) do
        for _,list in ipairs({job.offers,job.steps}) do
            local seen={}
            for _,o in ipairs(list) do seen[o.edge]=true end
            for _,o in ipairs(list.backup or {}) do
                if not seen[o.edge] then list[#list+1]=o end
            end
        end
    end
    return online
end

local function waiting(scan,job,hold,busy)
    local db=scan.db
    local missing,young={}
    local function keep(m)
        if not m or busy[m.id] then return end
        hold(job,m.id)
        if m.level<scan.input.parentContext.policy.minLevel then young=young or m end
    end
    keep(job.base)
    if job.path then
        for uid in pairs(job.path.held) do keep(scan.byId[uid]) end
    end
    for _,id in ipairs(job.item.skills) do
        -- The target species supplies its innate talent at birth. An
        -- unrelated carrier neither has to be captured nor reserved.
        if id~=db.species[job.item.species].innate then
            local m=job.talents[id]
            if not m or busy[m.id] then missing[#missing+1]=name(db.skills,id) else keep(m) end
        end
    end
    if #missing>0 then
        for id,m in pairs(job.talents) do
            if job.needs[id]>0 then keep(m) end
        end
    end
    local detail,status
    if not job.base and (job.reserved or job.incoming) then
        local label=name(db.species,job.item.species)
        local level=scan.input.parentContext.policy.minLevel
        status=job.incoming and tr("图鉴本批产出","From dex route") or tr("图鉴已预留","Held for dex")
        if job.reserved and job.reserved.level<level then
            label=tr("%s · 需练到 %d 级","%s · Train to level %d"):format(label,level)
        end
        detail=label.." · "..tr("图鉴目标","Monsterpedia goals").." · "..(job.incoming and tr("本批产出","This batch") or tr("已预留","Reserved"))
    elseif young then
        status=tr("需要练级","Training")
        detail=tr("%s · 需练到 %d 级","%s · Train to level %d"):format(name(db.species,young.kind),scan.input.parentContext.policy.minLevel)
    elseif job.missingBody and not job.base then
        status=job.missingBody.status
        detail=tr("还需要怪物 %s","Monster needed: %s"):format(name(db.species,job.item.species))
        if #missing>0 then detail=detail.." · "..tr("还需要技能 %s","Talents needed: %s"):format(table.concat(missing," / ")) end
    elseif #missing>0 then detail=tr("还需要技能 %s","Talents needed: %s"):format(table.concat(missing," / "))
    elseif not job.base then detail=tr("还需要怪物 %s","Monster needed: %s"):format(name(db.species,job.item.species))
    else
        status=tr("核对亲本","Check parents")
        detail=tr("请检查亲本是否符合配对条件，或已被图鉴路线占用。","Check whether the parents are eligible or reserved for a Monsterpedia route.")
    end
    return {status=status or tr("等待材料","Waiting for materials"),short=not status and tr("缺材料","Needs items") or nil,detail=detail}
end

local function result(scan,row)
    local db=scan.db
    local p=scan.input.parentContext.policy
    local a,b=scan.byId[row.a],scan.byId[row.b]
    local report={pair={a=a.id,b=b.id,species=row.species,required=row.buildRequired,final=row.buildFinal,seedStep=row.seedStep},
        status=row.buildFinal and tr("本批可完成","Ready this batch") or tr("本批准备材料","Preparing materials"),
        detail=name(db.species,a.kind).." × "..name(db.species,b.kind).." → "..name(db.species,row.species)}
    if row.buildFinal and p.buildCaps and p.buildCaps[row.buildSlot] then
        local _,_,after,cap=priorities.enhancement(a,b,p.buildCaps[row.buildSlot].rank)
        report.enhancing=p.buildAnchors and (p.buildAnchors[row.a] or p.buildAnchors[row.b])
        if after<cap then
            report.status=report.enhancing and tr("本批强化","Enhancing this batch")
                or tr("配装已齐，待强化","Build ready for enhancement")
            report.short=report.enhancing and tr("强化中","Enhancing") or tr("待强化","Needs boost")
        end
        report.detail=report.detail..("  +%d / +%d"):format(after,cap)
        local goal=p.builds[row.buildSlot]
        if goal.focus then
            local score=peak.predict(goal,a,b,p.buildFamilies)
            local target=peak.goalScore(goal,p.buildFamilies)
            local side=goal.secondary and require("build_dual")
            local staging=score and (score<target or side and not side.canPair(goal,a,b,p.buildFamilies)) and report.enhancing
            report.status=staging and require("build_peak_text")()[10] or peak.preview()
            report.short=require("build_peak_text")()[staging and 10 or 11]
            report.detail=report.detail.."\n"..require("build_peak_text")()[6].." "..(score or "?").."/"..target
            if side then
                report.detail=report.detail.." · "..side.label(goal.secondary).." "..
                    (side.predict(goal,a,b,p.buildFamilies) or "?").."/"..(side.target(goal,p.buildFamilies) or "?")
            end
            if goal.rework or stages(p,goal) then
                local step=require("build_condition").progress(p,row.buildSlot,a,b)
                if step then
                    local strategy=require("build_strategy")
                    report.progress=step
                    report.body=a.kind==goal.species and a.id or b.kind==goal.species and b.id or nil
                    report.status,report.short=strategy.words()[1],strategy.words()[1]
                    report.detail=report.detail.."\n"..strategy.step(step)
                end
            end
        end
    end
    return report
end

-- A cross can offer two different builds but consumes both donors. Look
-- ahead across all four slots before choosing either. Search strongest
-- offers first, retaining the best conflict-free plan on budget exhaustion.
local function directPlan(jobs,busy,pulse)
    local best,trial,taken={}, {}, {}
    local visits,limit=0,4096
    local function visit(pos)
        if #trial>#best then best={table.unpack(trial)} end
        if #trial+#jobs-pos+1<=#best or visits>=limit then return end
        visits=visits+1
        if visits%64==0 then pulse() end
        local job=jobs[pos]
        if not job.row then
            for _,o in ipairs(job.offers) do
                local a,b=o.edge.a,o.edge.b
                if not job.rejected[o.edge] and not busy[a] and not busy[b] and not taken[a] and not taken[b] then
                    taken[a],taken[b]=true,true
                    trial[#trial+1]={job=job,offer=o}
                    visit(pos+1)
                    trial[#trial]=nil
                    taken[a],taken[b]=nil,nil
                    if #trial+#jobs-pos+1<=#best or visits>=limit then return end
                end
            end
        end
        visit(pos+1)
    end
    visit(1)
    -- A scarce donor may save two seeds for the first slot and fifty
    -- for the second. Preserve the exact set of jobs and their priority
    -- scores, then spend the remaining search budget on total seed cost.
    -- Keep intermediates and unknown forecasts fixed.
    if #best<2 or visits>=limit then return best end
    local slots,options,minimum={}, {}, {}
    local total=0
    local function estimated(o) return o.quality<=0 and o.quality>-math.huge end
    for _,choice in ipairs(best) do
        local o=choice.offer
        if choice.job.item.focus and estimated(o) then
            slots[#slots+1]=choice
            total=total-o.quality
        else
            taken[o.edge.a],taken[o.edge.b]=true,true
        end
    end
    if #slots<2 or total==0 then return best end
    minimum[#slots+1]=0
    for i=#slots,1,-1 do
        local choice=slots[i]
        local list,low={},math.huge
        for _,o in ipairs(choice.job.offers) do
            local a,b=o.edge.a,o.edge.b
            if o.score==choice.offer.score and estimated(o) and not choice.job.rejected[o.edge]
                and not busy[a] and not busy[b] and not taken[a] and not taken[b] then
                list[#list+1]=o
                low=math.min(low,-o.quality)
            end
        end
        options[i],minimum[i]=list,minimum[i+1]+low
    end
    local function reduce(pos,spent)
        if visits>=limit or spent+minimum[pos]>=total then return end
        if pos>#slots then
            for i,choice in ipairs(slots) do choice.offer=trial[i] end
            total=spent
            return
        end
        for _,o in ipairs(options[pos]) do
            if visits>=limit or spent+minimum[pos]>=total then return end
            visits=visits+1
            if visits%128==0 then pulse() end
            local a,b=o.edge.a,o.edge.b
            if not taken[a] and not taken[b] then
                taken[a],taken[b],trial[pos]=true,true,o
                reduce(pos+1,spent-o.quality)
                taken[a],taken[b]=nil,nil
            end
        end
    end
    reduce(1,0)
    return best
end

local function missingReport(scan,job,report)
    local status,detail=require("build_donors").blocked(job.missingSkills,scan.db,job.missingSources,
        scan.raw,scan.moleDlc,scan.input.parentContext.policy)
    report.missingSkills,report.missingSources=job.missingSkills,job.missingSources
    if report.pair then
        detail=detail.."\n"..report.status.." · "..report.detail
    elseif job.missingBody and not job.base then
        detail=detail.."\n"..job.missingBody.status.." · "..
            tr("还需要怪物 %s","Monster needed: %s"):format(name(scan.db.species,job.item.species))
    end
    report.status,report.detail,report.short=status,detail,nil
    return report
end

-- F5 can replay an old pair after an unrelated donor has left the ranch.
-- Recheck availability without broadening the authorized recovery batch.
local function canResume(scan,job,pair)
    if not job.missingSkills then return true end
    local a,b=scan.byId[pair[1]],scan.byId[pair[2]]
    local target=job.item.species
    if pair.species==target or a.kind==target or b.kind==target then return false end
    local required=pair.buildRequired or {}
    for _,id in ipairs(job.item.skills) do job.keep[id]=true end
    for _,m in ipairs({a,b}) do
        for _,t in ipairs(m.skills) do
            if job.keep[t.id] and not required[t.id] then return false end
        end
    end
    for id in pairs(required) do if job.preparable[id] then return true end end
    return false
end

-- Compare a fresh birth only with a verified rebuild. An equally ready
-- original wins ties. Roster previews without live identities can only
-- suggest another pair, never authorize it for execution.
local function freshAlternative(scan,slot,info,busy,assigned,bag,parents,verify,holds)
    local input=scan.input
    local context=input.parentContext
    local p=context.policy
    local spec,cap=p.builds[slot],p.buildCaps and p.buildCaps[slot]
    local report=scan.buildReport[slot]
    if not (report and cap and spec.focus and p.buildMaxPlus
        and rework.matches(spec,p.buildBodies and p.buildBodies[slot])) then return end
    local original=p.buildBodies[slot]
    -- The previous birth may be waiting for an explicit relink. Even if
    -- neither proposed parent is locked, do not repeat that slot's birth.
    if (p.blockedParents and p.blockedParents[original.id])
        or (context.blocked and context.blocked[original.id]) then return end
    local live=scan.raw.nativeRoster and scan.raw.pairSession and original.pairIdentity
    local function fits(a,b)
        return rework.freshFits(p,slot,a,b)
    end
    local pair=report.pair
    if pair and pair.final and not report.progress and fits(scan.byId[pair.a],scan.byId[pair.b]) then return end
    local usable=require("reserve_materials").usableForBuild
    local function free(id)
        local own=live and (report.held and report.held[id] or pair and (id==pair.a or id==pair.b))
        if own then
            for n,ids in pairs(holds) do if n~=slot and ids[id] then return false end end
        end
        return not ((not own and (busy[id] or info.held[id])) or assigned[id] or p.buildAnchors[id] or p.buildLocks[id]
            or context.blocked and context.blocked[id])
            and usable(scan.byId[id],scan.claims and scan.claims[id])
    end
    local innate=scan.db.species[spec.species].innate
    local required={}
    for _,id in ipairs(spec.skills) do required[id]=true end
    local function talents(e)
        local left,right=bag[e.a],bag[e.b]
        local function available(made)
            for id in pairs(required) do
                if id~=innate and not (left[id] or right[id] or made and made[id]) then return false end
            end
            return true
        end
        if available() then return true end
        for _,plan in ipairs(scan.index:options(parents(scan,e.a,e.b)) or {}) do
            if available(plan.targetSet) then return true end
        end
    end
    local trial,preview={}
    for _,row in ipairs(info.rows) do
        if row.buildSlot~=slot then trial[#trial+1]=row end
    end
    if input.maxPairs and #trial>=input.maxPairs then return end
    local function check(e,child,step)
        if not preview then
            -- Probe against an isolated policy. A live proposal retains
            -- its verified archive anchor until the replacement is born.
            local fresh=safety.copy(p)
            if not fresh then return end
            if not live then
                fresh.builds[slot].fresh,fresh.builds[slot].rework,fresh.builds[slot].reworkBest,fresh.builds[slot].reworkMiss=spec.rework,nil,nil,nil
                safety.bindBuilds(fresh,scan.raw.monsters,scan.raw)
            end
            local filter=setmetatable({policy=fresh},{__index=context})
            local snapshot=setmetatable({parentContext=filter},{__index=input})
            preview=setmetatable({input=snapshot,policy=fresh},{__index=scan})
        end
        local proposal
        if live then
            if not (context.originalById[e.a].pairIdentity and context.originalById[e.b].pairIdentity) then return end
            proposal={a=e.a,b=e.b,original=original.id,token=spec.rework,session=scan.raw.pairSession,
                first=context.originalById[e.a].pairIdentity,second=context.originalById[e.b].pairIdentity,
                anchor=original.pairIdentity}
            if step then proposal.improving,proposal.before,proposal.after=true,step.before,step.after end
            preview.policy.autoFresh=preview.policy.autoFresh or {}
            preview.policy.autoFresh[slot]=proposal
        end
        local planned={a=e.a,b=e.b,species=child.species,name=child.name,rank=child.rank,
            buildSlot=slot,buildTarget=spec.species,buildRequired=required,buildFinal=true}
        trial[#trial+1]=planned
        local restore=input.savePreviews()
        local checked=verify(preview,trial)
        restore()
        local ok=checked and #checked==#trial
        trial[#trial]=nil
        if ok then
            for _,row in ipairs(checked) do
                if row.buildSlot==slot and not row.buildReserveLoss then
                    if proposal then planned.scoredEdge=e end
                    return {a=e.a,b=e.b},proposal,planned
                end
            end
        end
    end
    local ready,improving={},{}
    local c=report.condition
    local limit=report.progress and report.progress.after or c and c.improving and c.trainedCost
    if not limit and not (c and not c.blocked or report.training and next(report.training) or pair and pair.final) then limit=math.huge end
    for i,e in ipairs(input.pairs) do
        if i%128==0 then input.pulse() end
        if not (e.routeOnly or e.buildCandidate or e.buildSlot) and free(e.a) and free(e.b) then
            for _,child in ipairs(e.children) do
                if child.species==spec.species then
                    local a,b=scan.byId[e.a],scan.byId[e.b]
                    local final,seeds,fit=fits(a,b)
                    if (final or live and limit) and safety.pair(a,b,p,context.quota) and talents(e) then
                        if final then
                            ready[#ready+1]={e=e,child=child,seeds=seeds or 0,fit=fit or 0,index=i}
                        else
                            local step=require("build_condition").freshProgress(p,slot,original,a,b)
                            if step and step.after<limit then
                                improving[#improving+1]={e=e,child=child,step=step,fit=fit or 0,index=i}
                            end
                        end
                    end
                    break
                end
            end
        end
    end
    -- Rank before native verification. A rejected winner must not
    -- prevent the next eligible pair from being checked.
    table.sort(ready,function(x,y)
        if x.seeds~=y.seeds then return x.seeds<y.seeds end
        if x.fit~=y.fit then return x.fit<y.fit end
        return x.index<y.index
    end)
    for i,candidate in ipairs(ready) do
        if i%128==0 then input.pulse() end
        local alt,pin,row=check(candidate.e,candidate.child)
        if alt then return alt,pin,row end
    end
    table.sort(improving,function(x,y)
        if x.step.after~=y.step.after then return x.step.after<y.step.after end
        if x.fit~=y.fit then return x.fit<y.fit end
        return x.index<y.index
    end)
    for _,offer in ipairs(improving) do
        local alt,pin,row=check(offer.e,offer.child,offer.step)
        if alt then return alt,pin,row end
    end
end

-- A row is admitted only if every earlier priority row remains legal.
-- Probes cannot replace the point previews that belong to the winning rows.
function M.plan(scan,parents,verify)
    local input,existing=scan.input,scan.wantedRoute
    local context=input.parentContext
    local builds=context.policy.builds
    if not next(builds or {}) or not input.smart or scan.goal or (scan.onlyPairs and not scan.resume) then return end
    local busy,done,info={},{},{rows={},held={}}
    local function add(row,edge)
        -- The common batch matcher must see the chosen native edge, but
        -- no other reserve-only candidate may leak into cleanup.
        if edge and edge.buildCandidate then input.pairs[#input.pairs+1]=row.scoredEdge end
        info.rows[#info.rows+1]=row
        busy[row.a],busy[row.b]=true,true
    end
    for uid,slot in pairs(context.policy.buildLocks or {}) do busy[uid],done[slot]=true,true end
    if existing then
        for _,row in ipairs(existing.rows) do add(row) end
        for uid in pairs(existing.held) do busy[uid],info.held[uid]=true,true end
        for uid in pairs(existing.treeLocksByUid or {}) do busy[uid],info.held[uid]=true,true end
    end
    local skillCache={}
    local offered=skillGate.offers(scan,busy)
    local function checkSkills(job)
        job.missingSkills,job.missingSources,job.preparable,job.keep=
            skillGate.check(job.item,scan.db,scan.index,scan.raw,offered,skillCache)
    end
    -- Resolve guidance after all slot swaps and route assignments. Do not
    -- let an obsolete blocked trial reserve stock in a different build.
    local function guided()
        for slot=1,4 do
            local report=scan.buildReport[slot]
            if report and not scan.resume and not scan.onlyPairs and (report.condition and report.condition.blocked
                or builds[slot] and builds[slot].rework and report.body and not report.pair and not report.cross
                and not report.reworkPaused and not report.finished and not report.pendingDex) then
                require("build_materials").apply(scan,slot,info,busy,verify,add,result)
            end
        end
        return info
    end
    -- A selected entry already pinned for its first birth can itself
    -- satisfy a build. Only the next live roster proves its talents. Defer
    -- this species, not independent slots or unrelated intermediate births.
    local registering={}
    for _,row in ipairs(info.rows) do
        if row.wantedFinal and not scan.raw.registered[row.species] then registering[row.species]=true end
    end
    -- Share one assignment across direct crosses, recipe branches and
    -- restricted recovery. A reserved body stays available to its owner.
    info.progress=require("build_seed_steps").progress(context.policy,scan.raw,busy,context.blocked,done,registering,scan.db,input.pulse)
    -- A candidate final cross may fall back to a training branch. Reserve
    -- its ingredients before the next slot chooses from the roster, while
    -- keeping them available to the original slot's own final check.
    local function reserveFallback(slot)
        local held=scan.buildFallback and scan.buildFallback[slot]
        for uid in pairs(held or {}) do info.progress[uid]=slot end
    end
    if scan.resume then
        local p=context.policy
        if scan.raw.nativeRoster and scan.raw.pairSession and p.buildMaxPlus
            and (p.buildSeedMode=="best" or p.buildSeedMode=="strict") then
            for slot=1,4 do
                local goal=builds[slot]
                if goal and not done[slot] and not registering[goal.species]
                    and not (p.buildPending and p.buildPending[slot]) and not require("build_seed_mode").bound(p,slot) then
                    require("build_seed_steps").fallback(scan,slot,info,busy)
                    reserveFallback(slot)
                end
            end
        end
        scan.buildReport={}
        for _,pair in ipairs(scan.onlyPairs or {}) do
            if pair.buildSlot and builds[pair.buildSlot] then
                local job={item=builds[pair.buildSlot]}
                checkSkills(job)
                for _,e in ipairs(scan.buildExtras or {}) do
                    if e.buildSlot==pair.buildSlot and e.a==pair[1] and e.b==pair[2] then
                        local child=e.children[1]
                        local owners=info.progress
                        if child and child.species==pair.species and not busy[e.a] and not busy[e.b]
                            and not (owners[e.a] and owners[e.a]~=pair.buildSlot
                                or owners[e.b] and owners[e.b]~=pair.buildSlot) and canResume(scan,job,pair) then
                            local row={a=e.a,b=e.b,species=child.species,name=child.name,rank=child.rank,buildSlot=pair.buildSlot,
                                buildTarget=builds[pair.buildSlot].species,buildFinal=pair.buildFinal,
                                buildRequired=pair.buildRequired,scoredEdge=e,seedStep=pair.seedStep}
                            local train=row.buildFinal and require("build_condition").assess(context.policy,
                                pair.buildSlot,scan.byId[e.a],scan.byId[e.b],scan.db)
                            if train then
                                local body=context.policy.buildBodies and context.policy.buildBodies[pair.buildSlot]
                                if body and (body.id==e.a or body.id==e.b) then train.body=body.id end
                                train.held={[e.a]=true,[e.b]=true}
                                busy[e.a],busy[e.b]=true,true
                                scan.buildReport[pair.buildSlot]=train
                            else
                                add(row,e)
                                scan.buildReport[pair.buildSlot]=result(scan,row)
                            end
                        end
                    end
                end
                if job.missingSkills then
                    scan.buildReport[pair.buildSlot]=missingReport(scan,job,scan.buildReport[pair.buildSlot] or {})
                end
                info.held[pair[1]],info.held[pair[2]]=true,true
            end
        end
        return guided()
    end
    local jobs,bag,deferred={},profile(scan),false
    scan.buildReport={}
    -- A necessary-condition failure covers every parent on this exact
    -- goal. A rejected pair alone must never suppress the remaining search.
    local seeds=require("build_seed_mode")
    for slot=1,4 do
        local uid=context.policy.buildPending and context.policy.buildPending[slot]
        if uid then
            busy[uid],done[slot]=true,true
            scan.buildReport[slot]=pendingBudget(uid)
        elseif not done[slot] and seeds.bound(context.policy,slot) then
            done[slot]=true
            scan.buildReport[slot]=seeds.terminal()
        end
    end
    if context.policy.buildSeedMode=="best" or context.policy.buildSeedMode=="strict" then
        info.finalists=require("build_seed_steps").finalists(scan,done,busy,registering,info.rows,verify,info.progress)
        for slot=1,4 do
            local goal=builds[slot]
            if goal and not done[slot] and not registering[goal.species] and require("build_seed_band").reference(context.policy,slot) then
                if require("build_seed_steps").apply(scan,slot,info,busy,verify,add,result) then
                    deferred,done[slot]=true,true
                else reserveFallback(slot) end
            end
        end
    end
    local upgrades,bySlot,replacements={},{},{}
    for uid,slot in pairs(context.policy.buildAnchors or {}) do
        local m,b=scan.byId[uid],builds[slot]
        local blocked=context.blocked and context.blocked[uid] or context.policy.blockedParents and context.policy.blockedParents[uid]
        if m and b and not done[slot] then
            scan.buildReport[slot]=enhancementStatus(context.policy,m,slot,blocked)
            local c=peak.check(context.policy,slot,m)
            if c and c.breed and not c.reworking and not c.direct and context.policy.buildMaxPlus then replacements[slot]=m end
            if not b.bridgeKind and not busy[uid] and not blocked and safety.anchorEligible(m,context.policy) then
                local job={slot=slot,item=b,body=m,offers={},required={}}
                for _,id in ipairs(b.skills) do job.required[id]=true end
                upgrades[#upgrades+1],bySlot[slot]=job,job
            end
            busy[uid],done[slot]=true,true
        end
    end
    -- A donor can be waiting for several slots. Keep actual reservations
    -- with the cached report, separate from the combined matcher exclusion
    -- set (which also contains Monsterpedia locks and scheduled parents).
    local holds={}
    local assigned={}
    -- A failed seed estimate is evidence only. Retain a possible talent
    -- donor until the body can supply every requested tree at birth. Live
    -- recipes and return branches can still reclaim a comparison mate.
    local function comparisonOnly(slot,report)
        local c=report and report.condition
        local body=report and report.body
        if not (c and c.blocked and c.cost and body and bag[body]) then return end
        local spec=builds[slot]
        local innate=scan.db.species[spec.species].innate
        for _,id in ipairs(spec.skills) do
            if id~=innate and not bag[body][id] then return end
        end
        if c.a==body then return c.b end
        if c.b==body then return c.a end
    end
    local function hold(job,uid)
        local owner=info.progress[uid] or assigned[uid]
        if owner and owner~=job.slot then return end
        local slot=job.slot
        holds[slot]=holds[slot] or {}
        if uid==comparisonOnly(slot,scan.buildReport[slot]) then return end
        info.held[uid]=true
        holds[slot][uid]=true
    end
    local function rememberLevels(slot,body,mate,levels)
        local assess=require("build_condition")
        local condition
        levels,condition=assess.levels(context.policy,slot,body,mate,scan.db,levels)
        local report=scan.buildReport[slot]
        if condition and condition.blocked and body.id and report and report.body==body.id and not report.pair then
            local blocked=assess.assess(context.policy,slot,body,mate,scan.db)
            for k,v in pairs(blocked) do report[k]=v end
            report.estimatedLevels=nil
            return
        end
        if levels and (levels[1]>(context.policy.minLevel or 10) or levels[2]>(context.policy.minLevel or 10)) then
            local r=scan.buildReport[slot]
            r.training={[body.id or ""]=levels[1],[mate.id]=levels[2]}
            local minimum=context.policy.minLevel or 10
            if body.id and body.level and body.level<minimum and levels[1]>minimum and r.note
                and r.note==tr("需练到 %d 级","Train to level %d"):format(minimum)
                and r.detail:sub(-#r.note-1)=="\n"..r.note then
                -- Replace the generic gate with the actual checkpoint.
                r.detail,r.note=r.detail:sub(1,-#r.note-2),nil
            end
            if levels.estimated then
                r.estimatedLevels={[body.id or ""]=levels.estimated[1],[mate.id]=levels.estimated[2]}
            end
        end
    end
    local function finish()
        -- A low-level branch and the other half of this batch's projected
        -- pedigree must not be fed straight back to ordinary cleanup.
        local p=context.policy
        for slot=1,4 do
            local spec,report=builds[slot],scan.buildReport[slot]
            local body=p.buildBodies and p.buildBodies[slot]
            local row=report and (report.pair or report.condition)
            if p.buildMaxPlus and spec and spec.focus and not spec.bridgeKind and report and not report.missingSkills and not report.seedLimit and not report.seedRoute
                and (not holds[slot] or report.condition) then
                local projected=row and (row.final or report.condition)
                if projected then
                    local a,d=scan.byId[row.a],scan.byId[row.b]
                    local score=peak.predict(spec,a,d,p.buildFamilies)
                    local cap=p.buildCaps and p.buildCaps[slot]
                    local _,_,plus=priorities.enhancement(a,d,cap and cap.rank)
                    body=score and (score<peak.goalScore(spec,p.buildFamilies) or plus and plus<cap.cap
                        or spec.secondary and not require("build_dual").canPair(spec,a,d,p.buildFamilies)) and
                        {kind=spec.species,parents={a.kind,d.kind},plus=plus,level=1} or nil
                elseif body then
                    local check=peak.check(p,slot,body)
                    if row or not check.breed or not check.direct or (context.blocked and context.blocked[body.id])
                        or (p.blockedParents and p.blockedParents[body.id]) then body=nil end
                end
                if body and (not projected or peak.branch(spec,body,p.buildFamilies)) then
                    local available={}
                    for _,m in ipairs(scan.raw.monsters) do
                        if not busy[m.id] and not info.held[m.id] and safety.flags(m,p)
                            and m.plus<=safety.effectiveMax(p) and not (context.blocked and context.blocked[m.id]) then
                            available[#available+1]=m
                        end
                    end
                    local selected,_,_,_,levels=peak.sources(spec,body,p.buildFamilies,available,p,slot,scan.db)
                    if not report.condition then rememberLevels(slot,body,selected[1],levels) end
                    for _,m in ipairs(selected) do hold({slot=slot},m.id) end
                end
            end
        end
        for slot,ids in pairs(holds) do
            local report=scan.buildReport[slot]
            for uid in pairs(ids) do
                if busy[uid] and not report.condition then ids[uid]=nil end
            end
            report.held=ids
            if not report.condition and builds[slot].focus and (report.body or report.pair and report.pair.final) then
                local lines={}
                local function trainingText(id,level)
                    if report.estimatedLevels and report.estimatedLevels[id] then return "≈ Lv."..level end
                    return tr("需练到 %d 级","Train to level %d"):format(level)
                end
                if report.training then
                    local body=report.body and scan.byId[report.body]
                    local threshold=report.training[report.body or ""]
                    if threshold and (not body or body.level<threshold) then
                        lines[#lines+1]=name(scan.db.species,builds[slot].species).." · "..
                            trainingText(report.body,threshold)
                    end
                end
                for uid in pairs(ids) do
                    local m=scan.byId[uid]
                    local level=report.training and report.training[uid] or p.minLevel or 10
                    local train=m.level<level and trainingText(uid,level)
                    lines[#lines+1]=tr("已预留","Reserved").." · "..name(scan.db.species,m.kind).." · ID "..m.id..
                        (train and " · "..train or "")
                end
                if lines[1] then
                    table.sort(lines)
                    local extra=table.concat(lines,"\n")
                    report.note=(report.note and report.note.."\n" or "")..extra
                    report.detail=report.detail.."\n"..extra
                end
            end
        end
        for slot=1,4 do
            local spec,report=builds[slot],scan.buildReport[slot]
            if spec and spec.rework and not spec.bridgeKind and report and not registering[spec.species] then
                local alt,pin,planned=freshAlternative(scan,slot,info,busy,assigned,bag,parents,verify,holds)
                if pin then
                    -- Swap only this slot's proposal. Do not change the saved
                    -- settings, consume its anchor, or remove any other lock.
                    for i,row in ipairs(info.rows) do
                        if row.buildSlot==slot then
                            busy[row.a],busy[row.b]=nil,nil
                            table.remove(info.rows,i)
                            break
                        end
                    end
                    for id in pairs(report.held or {}) do
                        local shared=false
                        for n,ids in pairs(holds) do if n~=slot and ids[id] then shared=true end end
                        if not shared then busy[id],info.held[id]=nil,nil end
                    end
                    holds[slot]=nil
                    busy[pin.original]=true
                    p.autoFresh=p.autoFresh or {}
                    p.autoFresh[slot]=pin
                    add(planned)
                    local nextReport=result(scan,planned)
                    nextReport.autoFresh,nextReport.body=true,pin.original
                    local words=require("build_strategy").words()
                    nextReport.short,nextReport.status=words[4],words[6]
                    if pin.improving then
                        local actions=require("build_strategy").actions()
                        nextReport.progress={before=pin.before,after=pin.after}
                        nextReport.short,nextReport.status=actions[5],actions[5]
                        nextReport.detail=actions[6].."\n"..words[2]:format(pin.before,pin.after).."\n"..nextReport.detail
                    else
                        nextReport.detail=words[5].."\n"..nextReport.detail
                    end
                    scan.buildReport[slot]=nextReport
                else
                    report.freshAlternative=alt
                end
            end
        end
        for slot=1,4 do
            local spec=builds[slot]
            if spec and spec.rework and not registering[spec.species] then
                require("bridge_plan").select(scan,slot,info,busy,assigned,holds,add,verify)
            end
        end
        -- A free body may take a shorter route through another species.
        -- Its next scan starts from the actual offspring, like any other
        -- new build. A locked copy is never a candidate or a fallback.
        for _,job in ipairs(jobs) do
            if job.item.fresh and job.base and not registering[job.item.species] then
                require("bridge_plan").select(scan,job.slot,info,busy,assigned,holds,add,verify,job.base)
            end
        end
        return guided()
    end
    -- A trained finisher is already committed to an eligible upgrade.
    -- Keep it out of other slots' talent requests, partial bodies and
    -- waiting lists. Only borrow free IDs for this pass, never clear a
    -- Monsterpedia hold, scheduled parent or body when returning them.
    local finishing={}
    for uid,slot in pairs(info.finalists or {}) do
        if bySlot[slot] and not busy[uid] and not info.held[uid] then
            finishing[uid]=slot
        end
    end
    info.finalists=nil
    local function preparing(on)
        for uid in pairs(finishing) do
            if on and not busy[uid] then busy[uid]=finishing
            elseif not on and busy[uid]==finishing then busy[uid]=nil end
        end
    end
    -- Independent replacements also score talent combinations. Use the
    -- same scan-local reservations for every job, including late searches.
    local function slotRequest(slot)
        return request(scan,slot,builds[slot],busy,bag,skillCache,finishing,info.progress)
    end
    preparing(true)
    for slot=1,4 do
        local b=builds[slot]
        if b and not b.rework and not done[slot] then
            local valid=roster.playable(scan.db,b.species)
            for _,id in ipairs(b.skills) do valid=valid and roster.talent(scan.db,id) end
            if valid and registering[b.species] then
                deferred=true
                waiting(scan,slotRequest(slot),hold,busy)
                scan.buildReport[slot]=dexFirst()
            elseif valid then jobs[#jobs+1]=slotRequest(slot)
            else scan.buildReport[slot]={needsScan=true,status=tr("待扫描","Scan needed"),
                detail=tr("制作方案已变化，请重新搜索。","The build changed. Search again.")} end
        end
    end
    if #jobs==0 and #upgrades==0 and not next(replacements) then return (deferred or context.policy.buildBodies) and finish() or nil end
    local function distribute()
        local items={}
        for _,job in ipairs(jobs) do
            if not job.row then items[job.slot]=job.item end
        end
        local chosen=partialBodies(items,scan.raw,context.policy,busy,context.blocked,info.progress)
        assigned={}
        for _,job in ipairs(jobs) do
            if not job.row then
                local m=chosen[job.slot]
                job.base,job.best=m,-1
                if m then
                    assigned[m.id],job.best=job.slot,0
                    for _,id in ipairs(job.item.skills) do
                        if bag[m.id][id] then job.best=job.best+1 end
                    end
                end
            end
        end
    end
    distribute()
    local protected={}
    for uid,slot in pairs(info.progress) do protected[uid]=slot end
    for _,job in ipairs(jobs) do
        checkSkills(job)
        if job.missingSkills then
            -- Keep the partial body and one copy of each finished talent.
            -- Never reserve another slot's assigned body as a donor.
            if job.base then protected[job.base.id]=true end
            for id,m in pairs(job.talents) do
                if not assigned[m.id] and id~=scan.db.species[job.item.species].innate then
                    -- Its own preparation step must pass on acquired goals
                    -- and the ingredients of every blocked chain. A donor
                    -- shared with another waiting slot may not be spent.
                    local owner=protected[m.id]
                    protected[m.id]=owner and owner~=job.slot or job.slot
                end
            end
        end
    end
    preparing(false)
    local online=collect(scan,jobs,busy,bag,parents,protected)
    local availability=require("build_availability")
    local inventory=availability.snapshot(scan.raw)
    for i=#jobs,1,-1 do
        local job=jobs[i]
        job.missingBody=availability.missing(inventory,scan.db,job.item.species)
        -- A known gift with no copy and no native offer has no recipe or
        -- recruitment site. Do not use up donors preparing this slot alone.
        if not job.missingSkills and job.missingBody and job.missingBody.gift and not job.direct and not job.incoming then
            scan.buildReport[job.slot]=job.missingBody
            table.remove(jobs,i)
        end
    end
    -- A checked offer may have no chance of meeting the final budget.
    -- Young partners are absent from that offer list. If one has a viable
    -- branch, reserve it for training only. It must pass a fresh scan before
    -- becoming an executable pair.
    local function waitForYoung(job,alreadyImproving,remaining)
        local p,body=context.policy,job.body
        if not body or not peak.complement(job.item,body,p.buildFamilies) then return end
        local available={}
        for _,m in ipairs(scan.raw.monsters) do
            if m.level and m.level<(p.minLevel or 10) and not busy[m.id] and not info.held[m.id]
                and not assigned[m.id] and not (context.blocked and context.blocked[m.id])
                and safety.flags(m,p) and m.plus<=safety.effectiveMax(p)
                and safety.validTrees(m.skills,p.onlyTwoSkills) then
                available[#available+1]=m
            end
        end
        local selected,_,direct,_,levels=peak.sources(job.item,body,p.buildFamilies,available,p,job.slot,scan.db)
        if not direct then return end
        local mate=selected[1]
        -- Keep an equally good verified pair. Switch to a younger branch
        -- only for a final solution or a strictly better measured forecast.
        local stage,projected=require("build_condition").trainingStage(p,job.slot,body,mate,scan.db)
        if stage==2 or stage==1 and alreadyImproving and
            (not projected or not remaining or projected>=remaining) then return end
        hold(job,mate.id)
        rememberLevels(job.slot,body,mate,levels)
        busy[body.id]=true
        return true
    end
    local function attempt(job,suggestion)
        local edge,child=suggestion.edge,suggestion.child
        if busy[edge.a] or busy[edge.b] or edge.routeOnly or input.maxPairs and #info.rows>=input.maxPairs then return end
        if suggestion.final and not suggestion.seedStep and require("build_cycle").repeats(
            scan.raw,context.policy,job.slot,scan.byId[edge.a],scan.byId[edge.b]) then return end
        local row={a=edge.a,b=edge.b,species=child.species,name=child.name,rank=child.rank,
            buildSlot=job.slot,buildTarget=job.item.species,buildRequired=suggestion.required,
            buildFinal=suggestion.final or false,seedStep=suggestion.seedStep}
        local trial={table.unpack(info.rows)}
        trial[#trial+1]=row
        local restore=input.savePreviews()
        local checked=verify(scan,trial)
        restore()
        if not checked or #checked~=#trial then return end
        -- Preserve this particular verified cross while the parents train.
        -- Do not append it to the executable batch or report a birth.
        if row.buildFinal and job.item.focus then
            local train=require("build_condition").assess(context.policy,job.slot,
                scan.byId[row.a],scan.byId[row.b],scan.db)
            local interim=(job.item.rework or stages(context.policy,job.item)) and (train and train.condition.improving
                or not train and suggestion.stage==1)
            if (interim or train and train.condition.blocked) and waitForYoung(job,interim,train and suggestion.remaining) then
                job.row=row
                return true
            end
            -- A guaranteed talent consolidation is a material step. This
            -- is only allowed when neither parent is already a carrier.
            -- Never use a rejected final price to repeat a finished skill set.
            if train and train.condition.blocked and scan.raw.nativeRoster and scan.raw.pairSession
                and not job.body and not job.item.rework
                and require("build_seed_band").reference(context.policy,job.slot)
                and require("build_seed_steps").consolidates(job.item,scan.byId[row.a],scan.byId[row.b]) then
                row.buildFinal=false
                local undo=input.savePreviews()
                local prepared=verify(scan,trial)
                undo()
                if prepared and #prepared==#trial then train=nil else row.buildFinal=true end
            end
            if train then
                if job.body then train.body=job.body.id end
                holds[job.slot]={[row.a]=true,[row.b]=true}
                local mate=comparisonOnly(job.slot,train)
                if mate then holds[job.slot][mate]=nil end
                for uid in pairs(holds[job.slot]) do info.held[uid],busy[uid]=true,true end
                scan.buildReport[job.slot],job.row=train,row
                return true
            end
        end
        row.scoredEdge=edge.children and edge or {a=row.a,b=row.b,children={child}}
        add(row,edge)
        job.row=row
        scan.buildReport[job.slot]=result(scan,row)
        return true
    end
    -- Rank a checked final cross as reachable, improving, or blocked.
    -- The native trial and live assessment still gate any executable row.
    local function stage(job,candidate)
        if candidate.stage then return candidate.stage end
        if candidate.quality>-10000 then return 0 end
        local e=candidate.edge
        local a,b=scan.byId[e.a],scan.byId[e.b]
        if not stages(context.policy,job.item) and candidate.quality>-math.huge and a.level==100 and b.level==100 then
            -- No levels remain. Reuse the six-stat score for legacy locks.
            candidate.stage=2
            if job.item.rework and job.body then
                if not job.baseline then
                    local prior,estimate,best,miss=require("build_growth").reworkTarget(job.body,context.policy,job.slot)
                    job.baseline=prior and not estimate and math.min(best,miss or math.huge) or 0
                end
                candidate.remaining=-candidate.quality-10000
                if candidate.remaining<job.baseline then candidate.stage=1 end
            end
        else
            local t=require("build_condition").assess(context.policy,job.slot,a,b,scan.db)
            candidate.stage=t and t.condition.blocked and 2 or
                (t and t.condition.improving or not t and (job.item.rework or stages(context.policy,job.item))) and 1 or 0
            if candidate.stage==1 then
                candidate.preparing=t and true or nil
                local progress=not t and stages(context.policy,job.item) and require("build_condition").progress(context.policy,job.slot,a,b)
                candidate.remaining=t and t.condition.trainedCost or progress and progress.after or -candidate.quality-10000
            end
        end
        return candidate.stage
    end
    -- Give the least flexible slot first choice, and always attempt all
    -- immediately completable slots before consuming a parent for preparation.
    local function takeReady(list)
        table.sort(list,function(a,b)
            if #a.offers~=#b.offers then return #a.offers<#b.offers end
            if #a.item.skills~=#b.item.skills then return #a.item.skills>#b.item.skills end
            return a.slot<b.slot
        end)
        for _,job in ipairs(list) do
            job.rejected={}
            local extra=job.offers.within
            if job.trainingFallbacks then
                -- A fixed body has a linear number of donors. Retain the
                -- tail even after a higher-rated native offer is rejected.
                table.sort(job.trainingFallbacks,function(a,b)
                    return outranks(b,a.score,a.quality,a.focus,a.tie)
                end)
                for _,o in ipairs(job.trainingFallbacks) do job.offers[#job.offers+1]=o end
            elseif extra and context.policy.buildSeedMode and context.policy.buildSeedMode~="ignore" then
                for _,candidate in ipairs(job.offers) do
                    if candidate.edge==extra.edge then extra=nil; break end
                end
                if extra then job.offers[#job.offers+1]=extra end
            end
        end
        while true do
            local plan=directPlan(list,busy,input.pulse)
            if #plan==0 then break end
            -- An over-budget last cross may outrank a usable one on another
            -- tie-break. Try other final offers without stealing the parent
            -- selected for another slot or relaxing the native preview.
            local reserved={}
            for _,choice in ipairs(plan) do
                local e=choice.offer.edge
                if #plan==1 or not choice.job.body or not context.policy.buildSeedMode
                    or choice.offer.quality==-math.huge or stage(choice.job,choice.offer)~=2 then
                    reserved[e.a],reserved[e.b]=choice.job,choice.job
                end
            end
            for _,choice in ipairs(plan) do
                local job,o=choice.job,choice.offer
                if o.quality<=-10000 and context.policy.buildSeedMode then
                    local function available(alt)
                        local e=alt.edge
                        return alt~=o and alt.final and alt.quality<=0 and not job.rejected[e]
                            and not busy[e.a] and not busy[e.b] and not e.routeOnly
                            and (not reserved[e.a] or reserved[e.a]==job)
                            and (not reserved[e.b] or reserved[e.b]==job)
                    end
                    local current=stage(job,o)
                    for i,alt in ipairs(job.offers) do
                        if i%32==0 then input.pulse() end
                        if available(alt) then
                            if alt.quality>-10000 then o,current=alt,0; break end
                            if current>0 then
                                local nextStage=stage(job,alt)
                                if nextStage<current or nextStage==1 and current==1 and alt.score>=o.score
                                    and (o.preparing and not alt.preparing or o.preparing==alt.preparing
                                        and alt.remaining and o.remaining and alt.remaining<o.remaining) then
                                    o,current=alt,nextStage
                                end
                            end
                        end
                    end
                end
                -- A failed native check must not turn the same parents into a
                -- lesser substitute just because it would use fewer slots.
                if not attempt(job,o) then job.rejected[o.edge]=true;break end
                if o~=choice.offer then require("plan_diagnostics").compared(scan,job.slot,choice.offer,o) end
            end
        end
        -- A projected finish can fail the game's inheritance check. Give
        -- its retained branch one pass after all direct alternatives, with
        -- every accepted sibling still present in the native trial.
        if info.deferredSteps then
            local i=1
            local recover=require("build_seed_steps").recover
            while i<=#list do
                if recover(scan,list[i],info,busy,verify,add,result) then table.remove(list,i) else i=i+1 end
            end
        end
    end
    takeReady(jobs)
    preparing(true)
    distribute()
    for _,job in ipairs(jobs) do
        if not job.missingSkills and not job.row and not job.base and not job.direct and not job.reserved and not job.incoming then
            local occupied=busy
            if next(protected) then
                occupied={}
                for id in pairs(busy) do occupied[id]=true end
                for id in pairs(protected) do occupied[id]=true end
            end
            local path=routes.forBuild(scan,job.item.species,occupied)
            if path then
                job.path=path
                for uid in pairs(path.held) do hold(job,uid) end
                for _,row in ipairs(path.rows) do
                    if not row.unavailable then
                        hold(job,row.a)
                        hold(job,row.b)
                        if not job.row then
                            local required={}
                            for _,id in ipairs(job.item.skills) do
                                if bag[row.a][id] or bag[row.b][id] or scan.db.species[row.species].innate==id then required[id]=true end
                            end
                            attempt(job,{edge=row,child=row,required=required})
                        end
                    end
                end
            end
        end
        if not job.row then
            for _,o in ipairs(job.steps) do
                if not job.rejected[o.edge] and not info.held[o.edge.a] and not info.held[o.edge.b]
                    and (not assigned[o.edge.a] or assigned[o.edge.a]==job.slot)
                    and (not assigned[o.edge.b] or assigned[o.edge.b]==job.slot)
                    and attempt(job,o) then break end
            end
        end
        if not job.row or not job.row.buildFinal then
            local why=waiting(scan,job,hold,busy)
            if not job.row then scan.buildReport[job.slot]=why end
            local report=scan.buildReport[job.slot]
            report.body=job.base and job.base.id
            if job.missingSkills then missingReport(scan,job,report) end
            -- forBuild may propose several siblings. Only one pair per
            -- slot is scheduled, so only show that pair as this batch.
            if job.path then
                local path=job.path
                report.path={goals=path.goals,held=path.held,rows={},blocked=path.blocked}
                for _,r in ipairs(path.rows) do
                    if report.pair and r.a==report.pair.a and r.b==report.pair.b and r.species==report.pair.species then
                        report.path.rows[1]=r
                    end
                end
            end
        end
    end
    -- Complete the other requested talent sets first. An enhancement may
    -- only use its own retained body and a donor still free after all holds.
    if #upgrades>0 then
        preparing(false)
        for _,job in ipairs(upgrades) do
            job.online=online
            busy[job.body.id]=nil
            local p=context.policy
            if job.item.focus and not peak.branch(job.item,job.body,p.buildFamilies) then
                -- Look ahead one generation. A trained sibling must not
                -- become a raw ingredient while the first mate levels up.
                local available={}
                for _,m in ipairs(scan.raw.monsters) do
                    if not busy[m.id] and not info.held[m.id] and not p.buildAnchors[m.id]
                        and not (context.blocked and context.blocked[m.id])
                        and safety.flags(m,p) and m.plus<=safety.effectiveMax(p) then
                        available[#available+1]=m
                    end
                end
                local _,_,_,_,_,sibling=peak.sources(job.item,job.body,p.buildFamilies,available,p,job.slot,scan.db)
                job.sibling=sibling
            end
        end
        for i,e in ipairs(scan.buildExtras or {}) do
            if i%256==0 then input.pulse() end
            local job=bySlot[e.buildSlot]
            if job then
                local m=job.body
                local mate=scan.byId[e.a==m.id and e.b or e.a]
                local child=e.children[1]
                if not busy[mate.id] and not info.held[mate.id] and child and child.species==m.kind
                    and (not info.progress[mate.id] or info.progress[mate.id]==job.slot)
                    and (not finishing[mate.id] or finishing[mate.id]==job.slot
                        or canFinish(context.policy,job.slot,m,mate,child.rank)) then
                    local _,_,after=priorities.enhancement(m,mate,child.rank)
                    if peak.gain(context.policy,job.slot,m,mate,after) then
                        local loss=onlineCost(job,m.id,mate.id,job.required,3-#job.item.skills)
                        local score=after*1000-loss*10000
                        local quality,focus
                        if job.item.focus then
                            local map=context.policy.buildFamilies
                            local predicted=peak.predict(job.item,m,mate,map)
                            score=score+predicted*120000
                            local dual=job.item.secondary and require("build_dual")
                            local branchNeeded=predicted<peak.goalScore(job.item,map)
                                or dual and not dual.canPair(job.item,m,mate,map)
                            if dual then score=score+(dual.predict(job.item,m,mate,map) or 0)*1000 end
                            if job.sibling and branchNeeded then
                                local branch={kind=m.kind,parents={m.kind,mate.kind},plus=after}
                                local need=peak.complement(job.item,branch,map)
                                if job.sibling==mate or not peak.fits(need,peak.branch(job.item,job.sibling,map))
                                    or dual and not dual.canPair(job.item,branch,job.sibling,map)
                                    or not peak.partnerLevels(context.policy,job.slot,branch,job.sibling) then
                                    score=nil
                                end
                            end
                            if score then
                                local interim=branchNeeded or after~=priorities.cap(child.rank)
                                quality,focus=peak.offerQuality(job.item,m,mate,context.policy,job.slot,interim)
                            end
                        end
                        if score then
                            local dropped=offer(job,e,child,job.required,score,true,quality,focus,mate.plus)
                            if dropped and dropped.quality<=0 and dropped.quality>-math.huge and job.item.focus
                                and context.policy.buildSeedMode and context.policy.buildSeedMode~="ignore" then
                                job.trainingFallbacks=job.trainingFallbacks or {}
                                table.insert(job.trainingFallbacks,dropped)
                            end
                        end
                    end
                end
            end
        end
        takeReady(upgrades)
        -- The first branch already exists. Prefer a complementary partner
        -- in the paddock (including one still training) to breeding another.
        -- Otherwise prepare it from a verified native offer. Only one birth
        -- per slot per batch, then rescan the newborn's actual ancestry.
        local policy=context.policy
        for _,job in ipairs(upgrades) do
            local spec,body=job.item,job.body
            if not job.row and spec.focus and peak.complement(spec,body,policy.buildFamilies) then
                local function free(uid)
                    return not (busy[uid] or info.held[uid] or policy.buildAnchors[uid] or policy.buildLocks[uid]
                        or info.progress[uid] and info.progress[uid]~=job.slot
                        or context.blocked and context.blocked[uid])
                end
                local available={}
                for _,m in ipairs(scan.raw.monsters) do
                    if free(m.id) and safety.flags(m,policy) and m.plus<=safety.effectiveMax(policy) then
                        available[#available+1]=m
                    end
                end
                local reserved,_,ready,_,levels=peak.sources(spec,body,policy.buildFamilies,available,policy,job.slot,scan.db)
                if not ready then
                    local choices={steps={}}
                    local ordinary,extras=#input.pairs,scan.buildExtras or {}
                    for i=1,ordinary+#extras do
                        if i%256==0 then input.pulse() end
                        local e=input.pairs[i] or extras[i-ordinary]
                        if not e.routeOnly and free(e.a) and free(e.b) then
                            local a,d=scan.byId[e.a],scan.byId[e.b]
                            for _,child in ipairs(e.children) do
                                if peak.partner(policy,job.slot,body,a,d,child.species,child.rank) then
                                    local loss=onlineCost(job,e.a,e.b,{},3)
                                    local quality,focus=peak.quality(spec,a,d,policy,job.slot,true)
                                    offer(choices,e,child,{},(child.rank or 0)*10-loss*100000,false,quality,focus)
                                end
                            end
                        end
                    end
                    for _,o in ipairs(choices.steps) do if attempt(job,o) then break end end
                end
                if not job.row then
                    rememberLevels(job.slot,body,reserved[1],levels)
                    for _,m in ipairs(reserved) do hold(job,m.id) end
                end
            end
        end
    end
    if next(replacements) then
        local p=context.policy
        for slot=1,4 do
            local body=replacements[slot]
            if body then
                local job=slotRequest(slot)
                job.online,job.families=online,p.buildFamilies
                local train,effort,foundation,primary
                local ordinary,extras=#input.pairs,scan.buildExtras or {}
                for i=1,ordinary+#extras do
                    if i%256==0 then input.pulse() end
                    local e=input.pairs[i] or extras[i-ordinary]
                    if not e.routeOnly and not busy[e.a] and not busy[e.b] and not info.held[e.a] and not info.held[e.b]
                        and not p.buildAnchors[e.a] and not p.buildAnchors[e.b] then
                        for _,child in ipairs(e.children) do
                            if child.species==body.kind then
                                local a,d=scan.byId[e.a],scan.byId[e.b]
                                local ready,left,right=peak.replacement(p,slot,body,a,d)
                                if ready then
                                    consider(job,e,child,scan.db,bag,nil,scan.byId)
                                elseif left and right then
                                    local steps=math.max(0,left-a.level)+math.max(0,right-d.level)
                                    if steps>0 and (not effort or steps<=effort) then
                                        local inherit=true
                                        for _,id in ipairs(job.item.skills) do
                                            if not (bag[e.a][id] or bag[e.b][id] or scan.db.species[body.kind].innate==id) then
                                                inherit=false; break
                                            end
                                        end
                                        if inherit then
                                            local quality,focus=peak.quality(job.item,a,d,p,slot,true)
                                            if not effort or steps<effort or quality>foundation or
                                                quality==foundation and focus>primary then
                                                train={a=e.a,b=e.b,levels={[e.a]=left,[e.b]=right}}
                                                effort,foundation,primary=steps,quality,focus
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                -- Give independent replacements the same fallback as a
                -- normal final cross. A higher-ranked but impossible pair
                -- must not mask an in-budget, fully verified alternative.
                takeReady({job})
                if not job.row and train then
                    local report=scan.buildReport[slot]
                    report.replacement={a=train.a,b=train.b}
                    report.training=train.levels
                    hold(job,train.a)
                    hold(job,train.b)
                end
            end
        end
    end
    return finish()
end
return M
