-- Read-only projection. Keep the pair selected by the native preview
-- separate from the recipe and enhancement estimates for later batches.
local tr=require("synth_locale").t
local plus=require("synthesis_priorities")
local graph=require("species_route_graph")
local M={}

local function name(list,id) return list[id] and list[id].name or id end
local function holder(m,id)
    for _,s in ipairs(m.skills or {}) do
        if (type(s)=="table" and s.id or s)==id then return true end
    end
end
local function tag(m)
    return ("ID %s · Lv.%s · +%s"):format(m.id,m.level or "?",m.plus or "?")
end

-- Show a shortest available upgrade chain for missing non-event talents.
-- Do not expand an already owned tree. Alternative recipes are exclusive.
local function upgrades(index,db,stock)
    local cache,visiting={},{}
    local function visit(id,depth)
        if stock[id] then return {steps=0,missing=0,lines={}} end
        if visiting[id] or depth>12 then return end
        if cache[id] then return cache[id] end
        visiting[id]=true
        local best
        if index and index.recipes and index.recipes.nextSkills then
            for _,recipe in ipairs(require("goal_planner").routes(index,id)) do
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
local function count(n) return tr("预计还需合成 %d 次","Estimated syntheses left: %d"):format(n) end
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
            local _,_,after=plus.enhancement({plus=0,level=level},{plus=0,level=level},cap.rank)
            return n+math.ceil((cap.cap-base.plus)/math.max(1,after or 1))
        end
        pool[at]=pool[#pool]
        pool[#pool]=nil
        base.level,base.plus,n=level,best,n+1
    end
    return n
end

function M.project(raw,db,index,item,slot,report,p)
    report,p=report or {},p or {}
    local species=item.species
    local goal=db.species[species] or {}
    local pair=report.pair
    local locked,anchors=p.buildLocks or {},p.buildAnchors or {}
    local byId,stock={},{}
    local body,anchor,finished,quality=nil,nil,report.finished,-1
    for _,m in ipairs(raw.monsters or {}) do
        if m.id then byId[m.id]=m end
        local owner=locked[m.id] or anchors[m.id]
        if owner==slot then
            body,anchor,finished,quality=m,anchors[m.id],locked[m.id]~=nil,100
        elseif not owner and (not (p.buildUnavailable or {})[m.id] or p.buildUnavailable[m.id]==slot)
            and not (p.protectFavorite~=false and m.favorite)
            and not (p.protectTeam~=false and (m.party or m.reserve)) then
            local n=0
            for _,id in ipairs(item.skills) do
                if holder(m,id) then
                    n=n+1
                    if not stock[id] or report.held and report.held[m.id] then stock[id]=m end
                end
            end
            for _,s in ipairs(m.skills or {}) do
                local id=type(s)=="table" and s.id or s
                if id then stock[id]=stock[id] or m end
            end
            if m.kind==species then
                if m.id==report.body then n=10 end
                if n>quality then quality,body=n,m end
            end
        end
    end
    local a,b=pair and byId[pair.a],pair and byId[pair.b]
    if not a or not b or finished then pair=nil end
    local root={id="build",label=name(db.species,species),portraitKind=species,sections={},actions={}}
    local rows={root}
    local result={rows=rows,hints={}}
    local function page(id,title,sections,kind,pic)
        local entry={id=id,label=title,sections=sections,actions={},portraitKind=kind,routePicture=pic}
        rows[#rows+1]=entry
        return entry
    end
    local function section(label,text,mark)
        root.sections[#root.sections+1]={label=label,text=text,mark=mark}
    end
    if report.detail then section(report.status,report.detail,"target") end
    if pair then
        local pic=picture(db,pair,a,b)
        if pair.species==species then root.routePicture=pic end
        page("pair",tr("本批先合成","Breed this batch"),{progress(report.detail.."\n"..tag(a).."\n"..tag(b))},pair.species,pic)
    end
    local base,materials=0,{}
    local acquired=body or pair and pair.species==species
    if body then
        section(name(db.species,species),tag(body),"paw")
    elseif not acquired and goal.rank and not report.gift then
        local path=report.path
        local tree=require("plan_tree").build(raw,db,species,path,path and path.rows,nil,
            {build=true,locked=report.held,pedigree=raw.pedigree,moleDlc=p.moleDlc})
        local planned=path and path.goals and path.goals[species]
        materials=tree.materials or materials
        base=planned and planned.remaining or tree.steps or 0
        if tree.truncated then base=0 end
        for _,row in ipairs(tree.rows) do rows[#rows+1]=row end
        if tree.rows[1] then root.routePicture=tree.rows[1].routePicture end
    end
    local evolution,donors=0,{}
    local resolve=upgrades(index,db,stock)
    local summary={}
    for _,id in ipairs(item.skills) do
        local title=name(db.skills,id)
        local state,detail,pic
        if body and holder(body,id) then
            state,detail=tr("已持有","Owned"),tag(body)
        elseif pair and (pair.required or {})[id] then
            state,detail=tr("本批产出","This batch"),report.detail
        elseif goal.innate==id then
            state,detail=tr("固有技能","Innate talent"),root.label
        elseif stock[id] then
            local m=stock[id]
            state,detail=tr("已持有","Owned"),name(db.species,m.kind).." · "..tag(m)
            -- Count a carrier already on the body branch once. The actual
            -- inheritance slots will still be checked before committing.
            if m.id and not materials[m.id] then donors[m.id]=true end
        else
            local tip=require("scout_talents").detail(raw,db,id,1,p)
            local plan=not tip and resolve(id)
            pic=tip and tip.picture
            state=tip and tip.label or tr("待合成","To synthesize")
            detail=tip and tip.text or table.concat(plan.lines,"\n")
            evolution=evolution+(tip or plan).steps
            if tip and tip.missing>0 then
                result.hints[#result.hints+1]={label=tip.label,text=tip.text,mark="flag"}
            end
        end
        summary[#summary+1]=title.." · "..state
        page("skill:"..id,title,{{label=state,text=detail,mark="book"}},nil,pic)
    end
    section(tr("目标技能","Target talents"),table.concat(summary,"\n"),"book")
    local total=0
    local cap=p.buildCaps and p.buildCaps[slot]
    local value=body and body.plus or 0
    if pair and pair.species==species then
        local _,_,after=plus.enhancement(a,b,graph.grade(goal.rank))
        value=after or value
    end
    if not finished then
        if pair and pair.final then
            total=1
        elseif not anchor then
            local transfers=0
            for uid in pairs(donors) do
                if not pair or (uid~=a.id and uid~=b.id) then transfers=transfers+1 end
            end
            -- A chosen intermediate is already part of its species route.
            -- A planned donor birth still needs one transfer into the body.
            total=base+evolution+math.max((base>0 and evolution==0) and 0 or 1,transfers)
            if pair and base==0 then total=total+1 end
        end
    end
    if cap then
        local levels=p.minLevel or 10
        local estimate=0
        if not finished and value<cap.cap then
            for uid in pairs(materials) do donors[uid]=true end
            for uid in pairs(donors) do
                local m=byId[uid]
                if m and m.plus and not materials[uid] then value=math.min(cap.cap,math.max(value,m.plus)) end
            end
            estimate=boosts(raw,p,cap,levels,value,body,pair,donors)
        end
        local text=("+%d / +%d"):format(value,cap.cap)
        if estimate>0 then
            result.note=tr("按可用搭档和最低 %d 级估算，搭档不足按 +0 补算。","Uses available partners and minimum level %d. Extra partners are estimated at +0."):format(levels)
            text=text.." · "..count(estimate).."\n"..result.note
            total=total+estimate
        end
        section(tr("强化等级","Enhancement"),text,"evo")
    end
    result.remaining=not report.gift and total or nil
    result.text=result.remaining and count(total) or tr("待核对","To verify")
    table.insert(root.sections,1,progress(result.text))
    return result
end

function M.guide(raw,db,index,item,slot,report,p)
    local tree=M.project(raw,db,index,item,slot,report,p)
    return {screen="guide",treeGoal=item.species,title="#"..slot.."  "..tree.rows[1].label.." · "..tr("方案树","Plan tree"),
        description=tree.text,rows=tree.rows,pageSize=8,columns={{label=tr("方案树","Plan tree")}},
        actions={{id="back",label=tr("返回","Back")}}}
end
return M
