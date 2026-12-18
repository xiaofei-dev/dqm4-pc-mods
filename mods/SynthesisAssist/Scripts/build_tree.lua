-- Read-only projection. Keep the pair selected by the native preview
-- separate from the recipe and enhancement estimates for later batches.
local tr=require("synth_locale").t
local plus=require("synthesis_priorities")
local graph=require("species_route_graph")
local M={}
local recovery={
    ["zh-Hans"]={"接回已出生的子代","另做的子代已出生，原个体保持锁定。"},
    ["zh-Hant"]={"接回已出生的子代","另做的子代已出生，原個體保持鎖定。"},
    en={"Link verified offspring","The new monster was born. The original stays protected."},
    ja={"生まれた子を引き継ぐ","別の親から子が生まれました。元の個体は保護中です。"},
    ko={"태어난 자식 연결","새 개체가 태어났습니다. 기존 개체는 계속 보호됩니다."},
    fr={"Rattacher le descendant","Le nouveau monstre est né. Le précédent reste protégé."},
    it={"Collega il figlio","Il nuovo mostro è nato. Il precedente rimane protetto."},
    de={"Nachwuchs zuordnen","Der Nachwuchs ist da. Das ursprüngliche Monster bleibt geschützt."},
    es={"Vincular cría","La cría ya ha nacido. El monstruo original sigue protegido."},
}

local function name(list,id) return list[id] and list[id].name or id end
local function holder(m,id)
    for _,s in ipairs(m.skills or {}) do
        if (type(s)=="table" and s.id or s)==id then return true end
    end
end
local function tag(m)
    return ("ID %s · Lv.%s · +%s"):format(m.id or "?",m.level or "?",m.plus or "?")
end

-- Show a shortest available upgrade chain for missing non-event talents.
-- Do not expand an already owned tree. Alternative recipes are exclusive.
local function upgrades(index,db,stock,routeCache)
    local cache,visiting={},{}
    local function visit(id,depth)
        if stock[id] then return {steps=0,missing=0,lines={}} end
        if visiting[id] or depth>12 then return end
        if cache[id] then return cache[id] end
        visiting[id]=true
        local best
        if index and index.recipes and index.recipes.nextSkills then
            for _,recipe in ipairs(require("build_skill_gate").routes(index,id,routeCache)) do
                local path={steps=1,missing=0,lines={}}
                local parents={}
                for _,part in ipairs(recipe) do
                    local r=visit(part,depth+1)
                    if not r then path=nil;break end
                    parents[#parents+1]=name(db.skills,part)
                    path.steps,path.missing=path.steps+r.steps,path.missing+r.missing
                    for _,v in ipairs(r.lines) do path.lines[#path.lines+1]=v end
                end
                if path and (not best or path.missing<best.missing or
                    (path.missing==best.missing and path.steps<best.steps)) then
                    path.lines[#path.lines+1]=table.concat(parents," + ").." → "..name(db.skills,id)
                    best=path
                end
            end
        end
        visiting[id]=nil
        cache[id]=best or {steps=0,missing=1,lines={tr("还需要技能 %s","Talents needed: %s"):format(name(db.skills,id))}}
        return cache[id]
    end
    return function(id) return visit(id,0) end
end

local function monster(db,m)
    return {name=name(db.species,m.kind),kind=m.kind,caption="Lv."..(m.level or "?").."  +"..(m.plus or "?")}
end
local function picture(db,pair,a,b)
    return {kind=pair.species,name=name(db.species,pair.species),state="batch",first=monster(db,a),second=monster(db,b)}
end
local function progress(text) return {label=tr("当前进度","Current progress"),mark="target",text=text} end

-- Forecast only. The actual donor and child are always picked by a new
-- native scan. Never price the same monster twice, or borrow a sibling's
-- reserved donor. When stock runs out, assume a fresh +0 training partner.
local function boosts(raw,p,cap,level,value,body,pair,spent)
    local pool={}
    local policy=require("parent_policy")
    for _,m in ipairs(raw.monsters) do
        if m~=body and not spent[m.id] and not (p.buildUnavailable or {})[m.id]
            and not (pair and (pair.a==m.id or pair.b==m.id)) and policy.eligible(m,p) then
            pool[#pool+1]=m
        end
    end
    local base={plus=value,level=level}
    if body and not pair then base.level=math.max(level,body.level or level) end
    local n=0
    while base.plus<cap.cap do
        local best,at=base.plus
        for i,m in ipairs(pool) do
            local _,_,after=plus.enhancement(base,m,cap.rank)
            if after and (after>best or (after==best and at and m.level<pool[at].level)) then
                best,at=after,i
            end
        end
        if not at then
            local extra={plus=0,level=level}
            local _,_,first=plus.enhancement(base,extra,cap.rank)
            local _,_,after=plus.enhancement(extra,extra,cap.rank)
            return n+1+math.ceil((cap.cap-first)/math.max(1,after or 1))
        end
        pool[at]=pool[#pool]
        pool[#pool]=nil
        base.level,base.plus,n=level,best,n+1
    end
    return n
end

function M.project(raw,db,index,item,slot,report,p,cache)
    -- A birth receipt supersedes any cached proposal, including a fresh
    -- cross that did not consume the original. Never display it a second time.
    local proof=p and p.rebuilds and p.rebuilds[slot]
    if proof and proof.slot==slot and item.rework and proof.token==item.rework
        and p.buildsEnabled~=false and not (report and report.finished) then
        for _,m in ipairs(raw.monsters or {}) do
            if m.id==proof.id and m.kind==(proof.bridge and proof.bridge.kind or item.species) and not m.completionUnverified
                and (not m.completed or proof.archived==true) then
                local words=recovery[require("synth_locale").current()] or recovery.en
                local label=words[1].."  #"..m.id
                local detail=proof.fresh and words[2] or tag(m)
                local root={id="build",label=name(db.species,item.species),portraitKind=item.species,
                    actions={},estimate=words[1],sections={{label=label,text=detail,mark="lock"}}}
                return {rows={root},hints={},text=words[1],scanned=true,recoverId=m.id,recoverLabel=label,
                    waiting={status=words[1],short=words[1],detail=detail,reworkPaused=true}}
            end
        end
    end
    if report and report.cross then
        return require("bridge_view").tree(db,item,report)
    end
    -- An unavailable archived parent cannot be replaced by another copy's
    -- stats, talent stock or a generic recipe estimate.
    if report and (report.budgetPending or report.reworkPaused and not report.body) then
        local root={id="build",label=name(db.species,item.species),portraitKind=item.species,
            actions={},estimate=report.status,sections={{label=report.status,text=report.detail,mark="flag",role="warn"}}}
        return {rows={root},hints={},text=report.status,scanned=true,waiting=report.budgetPending and report or nil}
    end
    cache=cache or {}
    local assigned
    for _,done in pairs(p and p.buildLocks or {}) do
        if done==slot then assigned=true;break end
    end
    if not assigned and p and (not report or not report.pair and not report.finished)
        and require("build_seed_mode").bound(p,slot) then
        local state=require("build_seed_mode").terminal()
        local root={id="build",label=name(db.species,item.species),portraitKind=item.species,
            actions={},estimate=state.short,sections={{label=state.short,text=state.detail,mark="flag",role="warn"}}}
        return {rows={root},hints={},text=state.short,scanned=true,waiting=state}
    end
    if not assigned then report=require("build_donors").forecast(item,db,index,raw,report,p,cache) end
    local hasReport=report~=nil and not report.needsScan
    report,p=report or {},p or {}
    local species=item.species
    local goal=db.species[species] or {}
    local blockedCross=report.condition and report.condition.blocked
    local pair=not blockedCross and report.pair
    local locked,anchors=p.buildLocks or {},p.buildAnchors or {}
    local byId,stock,available={},{},{monsters={}}
    local coverage={}
    local body,anchor,finished,quality=nil,nil,report.finished,-1
    for _,m in ipairs(raw.monsters or {}) do
        if m.id then byId[m.id]=m end
        local owner=locked[m.id] or anchors[m.id]
        if owner==slot and m.kind==species then
            body,anchor,finished,quality=m,anchors[m.id],locked[m.id]~=nil,100
        elseif not m.completed and not owner and (not (p.buildUnavailable or {})[m.id] or p.buildUnavailable[m.id]==slot)
            and not (p.blockedParents and p.blockedParents[m.id])
            and not (m.protected and not (m.favorite or m.party or m.reserve))
            and not (p.protectFavorite~=false and m.favorite)
            and not (p.protectTeam~=false and (m.party or m.reserve)) then
            local n=0
            for _,id in ipairs(item.skills) do
                if holder(m,id) then n=n+1 end
            end
            -- A single consolidated donor may cover two or three talents.
            -- Mirror the planner's preference instead of taking the first
            -- loose copy of each talent in paddock order.
            coverage[m]=n+(report.held and report.held[m.id] and 4 or 0)
            available.monsters[#available.monsters+1]=m
            if m.kind==species then
                if m.id and m.id==report.body then n=10 end
                if n>quality then quality,body=n,m end
            end
        end
    end
    local a,b=pair and byId[pair.a],pair and byId[pair.b]
    local retry=require("build_rework")
    local stale=pair and (not a or not b or a.completed and not retry.matches(item,a)
        or b.completed and not retry.matches(item,b))
    if stale or finished then pair=nil end
    local projected
    if pair then
        local row=db.species[pair.species]
        local _,_,plusAfter=plus.enhancement(a,b,graph.grade(row and row.rank))
        projected={kind=pair.species,skills={},plus=plusAfter,level=1}
        for id in pairs(pair.required or {}) do projected.skills[#projected.skills+1]={id=id} end
        -- Only the selected output survives. Counting an already produced
        -- intermediate again adds a spurious step to both talent trees.
        coverage[projected]=9
        available.monsters[#available.monsters+1]=projected
    end
    for i=#available.monsters,1,-1 do
        local m=available.monsters[i]
        if pair and (m==a or m==b) then
            table.remove(available.monsters,i)
        else
            for _,s in ipairs(m.skills or {}) do
                local id=type(s)=="table" and s.id or s
                if id and (not stock[id] or coverage[m]>=coverage[stock[id]]) then stock[id]=m end
            end
        end
    end
    local root={id="build",label=name(db.species,species),portraitKind=species,sections={},actions={}}
    local rows={root}
    local result={rows=rows,hints={},waiting=report.missingSkills and report or nil}
    local function page(id,title,sections,kind,pic)
        local entry={id=id,label=title,sections=sections,actions={},portraitKind=kind,routePicture=pic}
        rows[#rows+1]=entry
        return entry
    end
    local function section(label,text,mark)
        root.sections[#root.sections+1]={label=label,text=text,mark=mark}
    end
    local spec=p.builds and p.builds[slot] or item
    -- Applying a team invalidates the old pair scan. A fresh, bound roster
    -- still suffices for a forecast. Never reuse an offer or claim a UID.
    result.preliminary=not (hasReport or finished or anchor) and p.buildUnavailable~=nil
        and raw.registered~=nil and spec.focus~=nil
    result.scanned=not not (hasReport or finished or anchor or not spec.focus or result.preliminary)
    if result.preliminary and not body and require("scout_path").gift({db=db},species) then
        report=setmetatable({gift=true},{__index=report})
    end
    local lineage,actual,birthForecast
    if spec.focus then
        -- A stock candidate is enough to avoid pricing the species recipe
        -- again, but it is not this slot's verified individual.
        if body and body.id and (anchor or locked[body.id]==slot or report.body==body.id) then actual=body end
        if finished and report.body and not anchor then
            local owner=byId[report.body]
            if owner and owner.kind==species and owner.completed then actual=owner end
        end
        if finished and spec.secondary and (report.secondaryPending or not actual or actual.completionUnverified
            or not require("build_dual").met(spec,actual,p.buildFamilies or require("build_peak").families(db))) then
            -- The archive lock stays in force. Showing zero remaining births
            -- would paint every progress counter as a completed build.
            report=setmetatable({secondaryPending=true},{__index=report})
            result.secondaryPending=true
        end
        if pair and not anchor and pair.species==species then
            -- Only compare against an actual participant. The highest
            -- talent count may belong to a different copy in the paddock.
            actual=a.kind~=b.kind and ((a.kind==species and a) or (b.kind==species and b)) or nil
            body=actual
        end
        -- Keep the browser and the tree on the same verified individual.
        -- A batch may have a parent here without a report.body yet.
        result.currentId=actual and actual.id
        lineage=require("build_lineage_tree").project(db,spec,p,slot,actual,anchor,finished,pair,a,b,report,byId)
        root.routePicture=lineage.picture
        if lineage.heading then root.heading=root.label.." · "..lineage.heading end
        root.sections=lineage.sections
    end
    if result.waiting or report.condition then
        table.insert(root.sections,1,{label=report.status,text=report.detail,mark="flag",role="warn"})
    elseif report.detail and not (lineage and (finished or anchor and not pair)) then
        section(report.status,report.detail,"target")
    end
    if pair then
        result.batch=true
        local pic=lineage and lineage.pairPicture or picture(db,pair,a,b)
        if pair.species==species and not root.routePicture then root.routePicture=pic end
        local details={progress((report.detail or pic.name).."\n"..tag(a).."\n"..tag(b))}
        if lineage then table.insert(details,1,lineage.pair) end
        if pair.final and not finished then
            local hint,child=require("build_seed_tip")(p,slot,pair.species,a,b,db)
            if child then
                result.seedHint=hint
                local headers={table.unpack(require("build_growth_text")().headers)}
                headers[3]="Lv.1"
                local names=require("build_peak_text")()[1]
                local peak=require("build_peak")
                for i,r in ipairs(child.rows) do
                    r.label=names[i]
                    r.goal=peak.goalScore({species=species,focus=i},p.buildFamilies)
                end
                birthForecast={mark="target",role="value",label=child.title,caption=child.caption,
                    headers=headers,growth=child,text=child.caption}
                details[#details+1]=birthForecast
            end
        end
        page("pair",tr("本批先合成","Breed this batch"),details,pair.species,pic)
    end
    if lineage and lineage.currentPage then
        page("lineage",tr("当前进度","Current progress"),{lineage.currentPage},species,lineage.currentPicture)
    end
    local base,materials,unknownPath=0,{}
    local acquired=body or pair and pair.species==species
    if body and not lineage then
        section(name(db.species,species),tag(body),"paw")
    elseif not acquired and goal.rank and not report.gift and not report.pendingDex then
        local path=report.path
        local tree=require("plan_tree").build(raw,db,species,path,path and path.rows,nil,
            {build=true,locked=report.held,pedigree=raw.pedigree,moleDlc=p.moleDlc})
        local planned=path and path.goals and path.goals[species]
        materials=tree.materials or materials
        base=planned and planned.remaining or tree.steps or 0
        if tree.truncated then unknownPath=true end
        for _,row in ipairs(tree.rows) do rows[#rows+1]=row end
        if tree.rows[1] then root.routePicture=tree.rows[1].routePicture end
    end
    local carriesBody=pair and pair.species==species and (not lineage or lineage.changesBody)
    local speciesStep=base>0 and report.path and (report.path.rows or {})[1]
    local onRoute=speciesStep and pair and speciesStep.a==pair.a and speciesStep.b==pair.b
    local evolution,donors,transfers=0,{},{}
    local function transfer(m)
        if m.id then
            if donors[m.id] or materials[m.id] then return end
            donors[m.id]=true
        end
        transfers[#transfers+1]=m
    end
    local resolve=upgrades(index,db,stock,cache)
    local summary,blocked={},{}
    for _,id in ipairs(report.missingSkills or {}) do blocked[id]=true end
    for _,id in ipairs(item.skills) do
        local title=name(db.skills,id)
        local state,detail,pic
        if body and holder(body,id) and not report.autoFresh then
            state,detail=tr("已持有","Owned"),tag(body)
        elseif pair and (pair.required or {})[id] then
            state,detail=tr("本批产出","This batch"),report.detail
            if not carriesBody and not onRoute and not anchor then
                if not projected.inTransfer then transfer(projected) end
                projected.inTransfer=true
            end
        elseif goal.innate==id then
            state,detail=tr("固有技能","Innate talent"),root.label
        elseif stock[id] then
            local m=stock[id]
            state,detail=tr("已持有","Owned"),name(db.species,m.kind).." · "..tag(m)
            -- Count a carrier already on the body branch once. The actual
            -- inheritance slots will still be checked before committing.
            transfer(m)
        else
            local tip=require("scout_talents").detail(available,db,id,1)
            local plan=not tip and resolve(id)
            pic=tip and tip.picture
            state=tip and tip.label or tr("待合成","To synthesize")
            detail=tip and tip.text or table.concat(plan.lines,"\n")
            evolution=evolution+(tip or plan).steps
            -- A missing talent's last carrier must still enter the body.
            -- Assume a separate +0 carrier until a scan consolidates them.
            transfer({})
            if tip and tip.missing>0 then
                result.hints[#result.hints+1]={label=tip.label,text=tip.text,mark="flag"}
                if blocked[id] and tip.picture and not (lineage and lineage.picture) then
                    root.routePicture=tip.picture
                end
            elseif blocked[id] then
                state=report.status
                detail=report.detail.."\n"..detail
            end
        end
        summary[#summary+1]=title.." · "..state
        page("skill:"..id,title,{{label=state,text=detail,mark="book"}},nil,pic)
    end
    section(tr("目标技能","Target talents"),table.concat(summary,"\n"),"book")
    local total=0
    local cap=p.buildCaps and p.buildCaps[slot]
    local value=body and body.plus or 0
    if carriesBody then value=projected.plus or value end
    if not finished then
        if pair and pair.final then
            total=1
        elseif not anchor then
            -- Count a scheduled species step once. Off-route talent
            -- preparation and its transfer are two different births.
            if base==0 and #transfers==0 then transfer({}) end
            total=base+evolution+#transfers+(pair and not onRoute and 1 or 0)
        end
    end
    if cap and not (report.pendingDex or report.gift) then
        local levels=p.minLevel or 10
        local estimate=0
        if result.scanned and not finished and not blockedCross and value<cap.cap and not (lineage and lineage.uncertain) then
            for uid in pairs(materials) do donors[uid]=true end
            if body and body.id then donors[body.id]=true end
            -- Mandatory transfers also raise enhancement. Simulate the
            -- body at its real level once and newborns at the configured
            -- minimum. Charging these births again inflated the count.
            local start={plus=value,level=math.max(levels,not carriesBody and body and body.level or 0)}
            table.sort(transfers,function(x,y)
                if (x.plus or 0)==(y.plus or 0) then return (x.level or 0)>(y.level or 0) end
                return (x.plus or 0)>(y.plus or 0)
            end)
            for _,m in ipairs(transfers) do
                local donor={plus=m.plus or 0,level=math.max(levels,m.level or 0)}
                local _,_,after=plus.enhancement(start,donor,cap.rank)
                start.level,start.plus=levels,after
            end
            local mate=lineage and lineage.nextMate
            if mate then
                -- The reserved complement belongs to this build. Its plus
                -- value and the living body's level apply exactly once.
                local left={plus=value,level=lineage.leftLevel or levels}
                if body and not (pair and pair.final) then left.level=math.max(left.level,body.level or 0) end
                local right={plus=mate.plus,level=math.max(lineage.rightLevel or levels,mate.level or 0)}
                if mate.id then donors[mate.id]=true end
                local _,_,after=plus.enhancement(left,right,cap.rank)
                if after then
                    total=pair and 1 or 0
                    estimate=1+boosts(raw,p,cap,levels,after,nil,pair,donors)
                end
            end
            if estimate==0 then estimate=boosts(raw,p,cap,levels,start.plus,#transfers==0 and body or nil,pair,donors) end
        end
        local text=("+%d / +%d"):format(value,cap.cap)
        if estimate>0 then
            if not (lineage and lineage.nextMate and estimate==1) then
                result.note=tr("按可用搭档和最低 %d 级估算，搭档不足按 +0 补算。","Uses available partners and minimum level %d. Extra partners are estimated at +0."):format(levels)
                text=text.."\n"..result.note
            end
            total=total+estimate
        end
        section(tr("强化等级","Enhancement"),text,"evo")
    end
    local uncertain=report.gift or stale or unknownPath
    local lowerBound=false
    if lineage then
        uncertain=uncertain or lineage.uncertain
        if lineage.minimum and lineage.minimum>=total then
            total=lineage.minimum
            -- A priced final cross is an estimate. The +0 fallback for
            -- enhancement is also an estimate, never a hard lower bound.
            lowerBound=not lineage.nextMate
        end
        if actual then
            local target=not spec.rework and spec or nil
            local growth=require("build_growth").section(actual,db,target)
            if growth then root.sections[#root.sections+1]=growth end
        end
    end
    -- The selected Monsterpedia pair may produce a complete build. Its
    -- inheritance will be known only after birth. Never price it twice.
    if birthForecast then root.sections[#root.sections+1]=birthForecast end
    if not finished and require("build_seed_band").reference(p,slot) then
        local adults={table.unpack(available.monsters)}
        if anchor and body and not body.completed then adults[#adults+1]=body end
        local route=require("build_seed_route").plan(p,slot,db,adults,nil,body)
        page("seedRoute",route.heading,route.sections,species)
    end
    -- A rejected pair is still reserved, but the replacement is unknown.
    -- Even at the plus and lineage caps this slot needs at least one birth.
    if (report.pendingDex or blockedCross) and not finished then total,lowerBound,uncertain=1,true,false end
    if lineage and lineage.replacement and not stale then total,lowerBound,uncertain=1,false,false end
    if not finished and (report.progress or report.condition and report.condition.improving) then
        total,lowerBound,uncertain=math.max(total,2),true,false
    end
    if result.preliminary and not uncertain and total==0 and not finished then total,lowerBound=1,true end
    result.remaining=result.scanned and not uncertain and total or nil
    if result.preliminary then
        local note=require("build_progress").copy()[6]
        result.note=result.note and (note.." "..result.note) or note
        section(tr("预览制作","Preview builds"),note,"target")
    end
    result.lowerBound=not not (result.remaining and lowerBound)
    if result.secondaryPending then
        result.remaining,result.lowerBound,result.text=nil,false,require("build_secondary").words()[5]
    elseif report.reworkPaused then
        result.remaining,result.lowerBound,result.text=nil,false,report.status
    else
        result.text=require("synthesis_count").label(result.remaining,result.lowerBound,result.scanned)
    end
    root.estimate=result.text
    local first=progress(result.text)
    first.countSummary=true
    table.insert(root.sections,1,first)
    return result
end

function M.guide(raw,db,index,item,slot,report,p)
    return M.fromProjection(M.project(raw,db,index,item,slot,report,p),db,item,slot)
end

function M.fromProjection(tree,db,item,slot)
    return {screen="guide",treeGoal=item.species,title="#"..slot.."  "..tree.rows[1].label.." · "..tr("方案树","Plan tree"),
        monsterCatalog=db,
        description=tree.text,routeEstimate=tree.text,rows=tree.rows,pageSize=8,
        columns={{label=tr("方案树","Plan tree")},{label=tr("评级","Rank"),width=50}},
        actions={{id="back",label=tr("返回","Back")}}}
end
return M
