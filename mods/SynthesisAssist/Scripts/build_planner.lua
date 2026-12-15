-- Each slot buys one actual monster with an exact set of native talent IDs.
-- A recipe graph is only a source of suggestions. Every step must exist in
-- the current game offers and survive the same inheritance checks as F9.
local tr=require("synth_locale").t
local roster=require("build_roster")
local routes=require("species_routes")
local goals=require("goal_planner")
local safety=require("parent_policy")
local priorities=require("synthesis_priorities")
local M={}

local function name(list,id)
    local n=list[id] and list[id].name
    return n and n~="" and n or id
end

local function enhancementStatus(p,m,slot,blocked)
    local need
    if p.buildAncestry and p.buildAncestry[m.id] then
        need=tr("此个体同时满足特殊血统，已暂停强化。请先准备替代个体。","This monster also carries a required lineage. Enhancement is paused until a substitute is available.")
    elseif m.level<(p.minLevel or 10) then
        need=tr("需练到 %d 级","Train to level %d"):format(p.minLevel or 10)
    elseif blocked or not safety.anchorEligible(m,p) then
        need=tr("亲本保护或筛选条件阻止强化。","Parent safeguards or filters prevent enhancement.")
    else
        need=tr("配装已齐，等待可提升强化值的搭档。","The build is ready. Waiting for a compatible partner who can raise its plus value.")
    end
    return {status=tr("配装已齐，待强化","Build ready for enhancement"),short=tr("待强化","Needs boost"),
        detail=("ID %s · +%d / +%d · %s"):format(m.id,m.plus,p.buildCaps[slot].cap,need)}
end

local function dexFirst()
    return {status=tr("图鉴优先","Monsterpedia first"),
        detail=tr("本批先开图鉴。合成后重新搜索，再按实际技能继续制作。","Unlock the entry first. Search again after synthesis to plan from the actual talents.")}
end

function M.report(builds,raw,db,scan,settings)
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
    for _,m in ipairs(raw.monsters) do
        local slot=p.buildLocks[m.id]
        local anchor=p.buildAnchors and p.buildAnchors[m.id]
        if slot and builds[slot] then
            report[slot]={status=tr("已完成并锁定","Completed and protected"),short=tr("已完成","Completed"),
                body=m.id,finished=true,detail=name(db.species,m.kind).." · ID "..m.id..
                    (m.favorite and " · "..tr("已收藏","Favorite") or "")}
        elseif anchor and not report[anchor] then report[anchor]=enhancementStatus(p,m,anchor) end
    end
    -- Forecasts may use only free partners. Keep the snapshot of claims
    -- local to the view so it cannot affect F9 or the planning cache.
    local busy={}
    local route=scan and scan.wantedRoute or {}
    for _,group in ipairs({route.held or {},route.treeLocksByUid or {},context and context.blocked or {}}) do
        for uid in pairs(group) do busy[uid]=true end
    end
    for _,row in ipairs(route.rows or {}) do
        if row.a and row.b then busy[row.a],busy[row.b]=true,true end
    end
    for slot,r in pairs(report) do
        if r.pair then busy[r.pair.a],busy[r.pair.b]=slot,slot end
        for uid in pairs(r.held or {}) do busy[uid]=slot end
    end
    return report,setmetatable({buildUnavailable=busy},{__index=p})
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
local function request(scan,slot,item,busy,bag)
    local job={slot=slot,item=item,offers={},steps={},needs={},sources={},talents={},best=-1,combined=0}
    local queue,available={},{}
    for uid,skills in pairs(bag) do
        if not busy[uid] then for id in pairs(skills) do available[id]=true end end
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
            for _,recipe in ipairs(goals.routes(scan.index,id)) do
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
        if not busy[m.id] then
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
        elseif m.kind==item.species and not scan.input.parentContext.policy.buildLocks[m.id]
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

-- Keep the strongest offers with different parent choices. The bounded
-- shortlist limits native inheritance probes even on a full paddock.
local function offer(job,edge,child,required,score,final)
    local list=final and job.offers or job.steps
    -- Thousands of equally good pairs can all start with the same monster.
    -- Keep a few independent alternatives for repeated slots as well.
    if not list.backup then list.backup,list.seen={},{} end
    if #list.backup<8 and not list.seen[edge.a] and not list.seen[edge.b] then
        list.seen[edge.a],list.seen[edge.b]=true,true
        list.backup[#list.backup+1]={edge=edge,child=child,required=required,score=score,final=final}
    end
    if #list>=40 and score<=list[#list].score then return end
    local pos=#list+1
    for i,v in ipairs(list) do
        if v.edge==edge and (final or v.child.species==child.species) then
            if v.score>=score then return end
            table.remove(list,i)
            pos=math.min(pos,#list+1)
            break
        end
        if v.score<score and pos>i then pos=i end
    end
    table.insert(list,pos,{edge=edge,child=child,required=required,score=score,final=final})
    list[41]=nil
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

local function consider(job,edge,child,db,bag,plan,byId)
    local a,b=edge.a,edge.b
    local item=job.item
    local target=child.species==item.species
    local innate=db.species[child.species].innate
    local left,right=bag[a],bag[b]
    local made=plan and plan.targetSet
    local count=0
    for _,id in ipairs(item.skills) do
        if id==innate or left[id] or right[id] or made and made[id] then count=count+1 end
    end
    local final=target and count==#item.skills
    local progress=target and count>job.best and (final or count>0 or not (job.reserved or job.incoming))
    local merge=count>math.max(job.combined,1)
    local fresh,depth
    if not (progress or merge) then
        -- Never sacrifice a partial build just to transfer one of its talents.
        if byId[a].kind==item.species or byId[b].kind==item.species then return end
        local function check(id)
            local d=job.needs[id]
            if d and not job.talents[id] and (not depth or d<depth or d==depth and id<fresh) then fresh,depth=id,d end
        end
        check(innate)
        if made then for id in pairs(made) do check(id) end end
        if not fresh then return end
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
    value=value*1000-onlineCost(job,a,b,required,room)*10000
        +child.rank*100+byId[a].plus+byId[b].plus-(plan and plan.cost or 0)
    if job.maxPlus and target then
        local _,_,after=priorities.enhancement(byId[a],byId[b],child.rank)
        value=value+(after or 0)*1000
    end
    offer(job,edge,child,required,value,final)
end

local function collect(scan,jobs,busy,bag,parents)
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
    for _,job in ipairs(jobs) do
        job.online=online
        job.maxPlus=ctx.policy.buildMaxPlus
        local relevant={}
        for uid,set in pairs(bag) do
            for id in pairs(set) do
                if job.sources[id] then relevant[uid]=2
                elseif job.needs[id] then relevant[uid]=relevant[uid] or 1 end
            end
        end
        job.relevant=relevant
    end
    -- Ordinary and reserve-only edges share native child records. Walk
    -- both in place so a full paddock needs no second copy of the graph.
    local ordinary,extra=#input.pairs,scan.buildExtras or {}
    for i=1,ordinary+#extra do
        local e=input.pairs[i] or extra[i-ordinary]
        if i%128==0 then input.pulse() end
        if not e.routeOnly and not busy[e.a] and not busy[e.b] then
            local plans
            for _,job in ipairs(jobs) do
                local a,b=job.relevant[e.a],job.relevant[e.b]
                local evolve=a==2 or b==2
                if evolve and not plans then plans=scan.index:options(parents(scan,e.a,e.b)) end
                for _,child in ipairs(e.children) do
                    local target=child.species==job.item.species
                    if target then job.direct=true end
                    local innate=db.species[child.species].innate
                    if target or evolve or a and b or job.needs[innate] then
                        if evolve and plans then
                            for _,plan in ipairs(plans) do consider(job,e,child,db,bag,plan,scan.byId) end
                        else consider(job,e,child,db,bag,nil,scan.byId) end
                    end
                end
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
        local m=job.talents[id]
        if not m or busy[m.id] then missing[#missing+1]=name(db.skills,id) else keep(m) end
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
    local report={pair={a=a.id,b=b.id,species=row.species,required=row.buildRequired,final=row.buildFinal},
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
    return best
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
    if scan.resume then
        scan.buildReport={}
        for _,pair in ipairs(scan.onlyPairs or {}) do
            if pair.buildSlot then
                for _,e in ipairs(scan.buildExtras or {}) do
                    if e.buildSlot==pair.buildSlot and e.a==pair[1] and e.b==pair[2] then
                        local child=e.children[1]
                        if child and child.species==pair.species and not busy[e.a] and not busy[e.b] and builds[pair.buildSlot] then
                            local row={a=e.a,b=e.b,species=child.species,name=child.name,rank=child.rank,buildSlot=pair.buildSlot,
                                buildTarget=builds[pair.buildSlot].species,buildFinal=pair.buildFinal,
                                buildRequired=pair.buildRequired,scoredEdge=e}
                            add(row,e)
                            scan.buildReport[pair.buildSlot]=result(scan,row)
                        end
                    end
                end
                info.held[pair[1]],info.held[pair[2]]=true,true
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
    local jobs,bag,deferred={},profile(scan),false
    scan.buildReport={}
    local upgrades,bySlot={},{}
    for uid,slot in pairs(context.policy.buildAnchors or {}) do
        local m,b=scan.byId[uid],builds[slot]
        local blocked=context.blocked and context.blocked[uid]
        if m and b then
            scan.buildReport[slot]=enhancementStatus(context.policy,m,slot,blocked)
            if not busy[uid] and not blocked and safety.anchorEligible(m,context.policy) then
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
    local function hold(job,uid)
        info.held[uid]=true
        local slot=job.slot
        holds[slot]=holds[slot] or {}
        holds[slot][uid]=true
    end
    local function finish()
        for slot,ids in pairs(holds) do
            for uid in pairs(ids) do if busy[uid] then ids[uid]=nil end end
            scan.buildReport[slot].held=ids
        end
        return info
    end
    for slot=1,4 do
        local b=builds[slot]
        if b and not done[slot] then
            local valid=roster.playable(scan.db,b.species)
            for _,id in ipairs(b.skills) do valid=valid and roster.talent(scan.db,id) end
            if valid and registering[b.species] then
                deferred=true
                waiting(scan,request(scan,slot,b,busy,bag),hold,busy)
                scan.buildReport[slot]=dexFirst()
            elseif valid then jobs[#jobs+1]=request(scan,slot,b,busy,bag)
            else scan.buildReport[slot]={status=tr("待扫描","Scan needed"),
                detail=tr("制作方案已变化，请重新搜索。","The build changed. Search again.")} end
        end
    end
    if #jobs==0 and #upgrades==0 then return deferred and finish() or nil end
    local online=collect(scan,jobs,busy,bag,parents)
    local availability=require("build_availability")
    local inventory=availability.snapshot(scan.raw)
    for i=#jobs,1,-1 do
        local job=jobs[i]
        job.missingBody=availability.missing(inventory,scan.db,job.item.species)
        -- A known gift with no copy and no native offer has no recipe or
        -- recruitment site. Do not use up donors preparing this slot alone.
        if job.missingBody and job.missingBody.gift and not job.direct and not job.incoming then
            scan.buildReport[job.slot]=job.missingBody
            table.remove(jobs,i)
        end
    end
    local function attempt(job,suggestion)
        local edge,child=suggestion.edge,suggestion.child
        if busy[edge.a] or busy[edge.b] or edge.routeOnly or input.maxPairs and #info.rows>=input.maxPairs then return end
        local row={a=edge.a,b=edge.b,species=child.species,name=child.name,rank=child.rank,
            buildSlot=job.slot,buildTarget=job.item.species,buildRequired=suggestion.required,
            buildFinal=suggestion.final or false}
        local trial={table.unpack(info.rows)}
        trial[#trial+1]=row
        local restore=input.savePreviews()
        local checked=verify(scan,trial)
        restore()
        if not checked or #checked~=#trial then return end
        row.scoredEdge=edge.children and edge or {a=row.a,b=row.b,children={child}}
        add(row,edge)
        job.row=row
        scan.buildReport[job.slot]=result(scan,row)
        return true
    end
    -- Give the least flexible slot first choice, and always attempt all
    -- immediately completable slots before consuming a parent for preparation.
    local function takeReady(list)
        table.sort(list,function(a,b)
            if #a.offers~=#b.offers then return #a.offers<#b.offers end
            if #a.item.skills~=#b.item.skills then return #a.item.skills>#b.item.skills end
            return a.slot<b.slot
        end)
        for _,job in ipairs(list) do job.rejected={} end
        while true do
            local plan=directPlan(list,busy,input.pulse)
            if #plan==0 then break end
            for _,choice in ipairs(plan) do
                local job,o=choice.job,choice.offer
                -- A failed native check must not turn the same parents into a
                -- lesser substitute just because it would use fewer slots.
                if not attempt(job,o) then job.rejected[o.edge]=true;break end
            end
        end
    end
    takeReady(jobs)
    for _,job in ipairs(jobs) do
        if not job.row and not job.base and not job.direct and not job.reserved and not job.incoming then
            local path=routes.forBuild(scan,job.item.species,busy)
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
                    and attempt(job,o) then break end
            end
        end
        if not job.row or not job.row.buildFinal then
            local why=waiting(scan,job,hold,busy)
            if not job.row then scan.buildReport[job.slot]=why end
            local report=scan.buildReport[job.slot]
            report.body=job.base and job.base.id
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
        for _,job in ipairs(upgrades) do
            job.online=online
            busy[job.body.id]=nil
        end
        for i,e in ipairs(scan.buildExtras or {}) do
            if i%256==0 then input.pulse() end
            local job=bySlot[e.buildSlot]
            if job then
                local m=job.body
                local mate=scan.byId[e.a==m.id and e.b or e.a]
                local child=e.children[1]
                if not busy[mate.id] and not info.held[mate.id] and child and child.species==m.kind then
                    local _,_,after=priorities.enhancement(m,mate,child.rank)
                    if after and after>m.plus then
                        local loss=onlineCost(job,m.id,mate.id,job.required,3-#job.item.skills)
                        local score=after*1000+mate.plus-loss*10000
                        offer(job,e,child,job.required,score,true)
                    end
                end
            end
        end
        takeReady(upgrades)
    end
    return finish()
end
return M
