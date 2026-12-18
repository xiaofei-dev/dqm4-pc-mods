local locale=require("synth_locale")
local tr=locale.t
local search=require("pair_search")
local speciesGraph=require("species_route_graph")
local routeStatus=require("rare_route_status")
local picture=require("route_picture")
local trees=require("plan_tree")
local countLabel=require("synthesis_count").label
local M={}
local grades={"G","F","E","D","C","B","A","S","X"}
local familyNames={
    slime={"史莱姆系","Slime family"},dragon={"龙系","Dragon family"},
    nature={"自然系","Nature family"},beast={"魔兽系","Beast family"},
    material={"物质系","Material family"},demon={"恶魔系","Demon family"},
    undead={"僵尸系","Undead family"},unknown={"？？？系","??? family"},
}

local function treeStatus(automatic)
    if automatic then
        return tr("X 级自动锁定整树，已有材料按配方用量预留。解锁图鉴或移除目标后释放。","X trees lock automatically. Required ingredients stay reserved until you register or remove the goal.")
    end
    return tr("已锁定整树。材料只用于此目标，图鉴解锁后自动释放。","Tree locked. Ingredients are for this goal until its entry unlocks.")
end

local function familyName(family,rank)
    local label=familyNames[family]
    if not label then return end
    local name=tr(label[1],label[2])
    if not rank then return name end
    local upper=tonumber(rank:match("^<(%d+)$"))
    local grade=upper and "< "..("GFEDCBASX"):sub(upper,upper) or (rank=="B" and "B–X" or rank)
    return name.." ("..grade..")"
end

function M.allowed(raw,db,id)
    return raw and type(raw.registered)=="table" and not raw.registered[id] and speciesGraph.canPlan(db,id)
end

local function sortSpecies(rows)
    table.sort(rows,function(a,b)
        if a.grade~=b.grade then return a.grade>b.grade end
        if a.label~=b.label then return a.label<b.label end
        return a.id<b.id
    end)
end

local function names(db,counts,reasons)
    local lines={}
    for id,n in pairs(counts or {}) do
        local species=db.species[id]
        if species and species.name and n>0 then
            local line=species.name..(n>1 and ("  ×%d"):format(n) or "")
            local why=reasons and reasons[id]
            if why then
                local flags={}
                if why.protected then flags[#flags+1]=tr("保护名单","Protected monsters") end
                if why.locked then flags[#flags+1]=tr("已锁亲本","Locked parents") end
                if why.filter then flags[#flags+1]=tr("亲本筛选","Parent filters") end
                if why.reserve then flags[#flags+1]=tr("技能预留","Talent reserves") end
                if why.allocated then flags[#flags+1]=tr("材料已预留给其他目标","Ingredients reserved for another goal") end
                if why.maxed then flags[#flags+1]=tr("未开启 +100 合成","+100 synthesis off") end
                if why.maxPlus then flags[#flags+1]=tr("最高强化","Max plus value") end
                if why.training then flags[#flags+1]=tr("最低亲本等级","Minimum parent level") end
                if #flags>0 then line=line.."  ("..table.concat(flags," / ")..")" end
            end
            lines[#lines+1]=line
        end
    end
    table.sort(lines)
    return table.concat(lines,"\n")
end

-- The catalogue can show a recipe before the first search or after an edit.
-- Stock here is deliberately raw. Only the planner can assess eligibility,
-- count pedigree carriers, or allocate an individual to a particular goal.
local function requirements(db,graph,id,plan,stock,tree)
    local recipe=plan and plan.recipe or (graph.rules[id] or {})[1]
    if not recipe then return end
    local groups,quad={},false
    for i,slot in ipairs(recipe) do
        local pair=graph.carriers[slot]
        quad=quad or pair~=nil
        local node=pair and tree and (i==1 and tree.first or tree.second)
        local child=node and node.lineageMet and node.name
        if node and node.first and node.first.kind and node.second.kind then
            pair={node.first.kind,node.second.kind}
        end
        local parts={}
        for _,kind in ipairs(pair or {slot}) do
            local species=db.species[kind]
            local family,rank=speciesGraph.familySlot(kind)
            if family then
                parts[#parts+1]=familyName(family,rank)
            elseif species and species.name and not kind:find("%z") then
                local note=tr("持有","Owned").." "..(stock[kind] or 0)
                parts[#parts+1]=child and species.name or species.name.."  ("..note..")"
            else
                return
            end
        end
        local note=child and "  →  "..child.."  ("..tr("血统已满足","Lineage met")..")" or ""
        groups[#groups+1]=table.concat(parts,"  +  ")..note
    end
    return {label=quad and tr("四体合成配方","Four-grandparent recipe") or tr("直接所需的亲本","Direct parents"),
        text=table.concat(groups,"\n")}
end

local function speciesName(db,id)
    local species=db.species[id]
    if species and (type(id)~="string" or not id:find("%z")) then return species.name end
end

local function combination(a,b,out)
    if a and b and out then return a.." × "..b.." → "..out end
end

local function guidanceContext(raw,db,route,selectedRows,scanPedigree,moleDlc)
    local stock,byUid,kindByUid={},{},{}
    for _,m in ipairs(raw.monsters or {}) do
        stock[m.kind]=(stock[m.kind] or 0)+1
        if m.id then byUid[m.id],kindByUid[m.id]=speciesName(db,m.kind),m.kind end
    end
    return {db=db,graph=speciesGraph.build(db),stock=stock,kindByUid=kindByUid,route=route,
        monsters=raw.monsters or {},blocked=route and route.blocked,
        rows=selectedRows or (route and route.rows),registered=raw.registered,moleDlc=moleDlc,
        held=route and route.held,pedigree=raw.pedigree or scanPedigree,familyName=familyName},byUid
end

-- Refresh the location of a pinned, previously unregistered catch
-- without repricing the rest of the shopping list while in the field.
function M.recruitLocation(db,registered,id)
    local c={db=db,graph=speciesGraph.build(db),stock={},registered=registered,moleDlc=true,familyName=familyName}
    local source=require("scout_path").source(c,id)
    if source and source.mole then
        local item=require("route_advice").preview(c,id).items[1]
        return item.location,item
    end
end

function M.replacements(db,registered,moleDlc,stock,requests)
    local c={db=db,graph=speciesGraph.build(db),stock=stock,registered=registered,moleDlc=moleDlc,
        familyName=familyName}
    return require("route_advice").replacements(c,requests)
end

-- The preview and reserves show only a concrete scouting step for the
-- current plan. A reference recipe alone must not turn into a shopping list.
M.guidanceContext=guidanceContext
function M.scouting(raw,db,settings,route,selectedRows,scanPedigree,adviceById,claims,pulse)
    local guides={}
    if not (settings and settings.wantedEnabled and not settings.onlyTwoSkills
        and raw and raw.registered and db and route and route.goals) then return guides end
    local context
    local final={}
    local policy=route.scoutPolicy or settings
    local ledger={used={},held=route.held or {},ids={},claims=claims,field=route.field}
    for _,step in ipairs(selectedRows or route.rows or {}) do
        if step.species then final[step.species]=true end
        -- Ordinary offers for a charged slot have already been narrowed
        -- by scout_tasks.protect. Keep its one original credit until a
        -- verified birth replaces the roster, even for a flexible slot.
        local slots=not step.wantedTarget and step.species and route.taskSlots
        if step.a and not (slots and slots[step.a]) then ledger.used[step.a]=true end
        if step.b and not (slots and slots[step.b]) then ledger.used[step.b]=true end
    end
    for _,m in ipairs(raw.monsters or {}) do
        if m.id then
            local ids=ledger.ids[m.kind] or {}
            ids[#ids+1]=m.id
            ledger.ids[m.kind]=ids
            -- A lower-tier replacement and a flexible family slot must
            -- respect the same protected individuals as the exact recipe.
            if (route.blocked or {})[m.id] or
                (policy.protectTeam~=false and (m.party or m.reserve)) or
                m.completed or (policy.protectFavorite~=false and m.favorite) then ledger.used[m.id]=true end
        end
    end
    local targets,others={},{}
    for _,id in ipairs(speciesGraph.goals(db,settings.wantedSpecies,raw.registered)) do
        local group=speciesGraph.grade(db.species[id].rank)==9 and targets or others
        group[#group+1]=id
    end
    for _,id in ipairs(others) do targets[#targets+1]=id end
    -- A checked final birth can supply one future ingredient. Exclude
    -- births already consumed inside another route or shared by the
    -- scheduler. Do not register them or expose them as living parents.
    local allocated={}
    for _,id in ipairs(targets) do
        local plan=route.goals[id]
        for owner in pairs(plan and plan.shared or {}) do allocated[owner]=true end
    end
    local batch
    for _,id in ipairs(targets) do
        if pulse then pulse() end
        local plan=route.goals[id]
        if plan and not final[id] then
            if not batch then
                context=guidanceContext(raw,db,route,selectedRows,scanPedigree,settings.moleDlc)
                context.pulse=pulse
                context.settings=policy
                context.ledger=ledger
                local function credit(kind,uid)
                    if allocated[kind] then return end
                    context.stock[kind]=(context.stock[kind] or 0)+1
                    context.kindByUid[uid]=kind
                    ledger.ids[kind]=ledger.ids[kind] or {}
                    table.insert(ledger.ids[kind],uid)
                    ledger.planned=ledger.planned or {}
                    ledger.planned[kind]=uid
                end
                for index,r in ipairs(context.rows or {}) do
                    local kind=r.species
                    if kind and r.wantedFinal and r.wantedTarget==kind then credit(kind,"\0planned"..index) end
                end
                -- An unresolved outer goal can have no branches yet. Its
                -- shopping walk may still use an unallocated forecast once.
                for _,kind in ipairs(targets) do
                    local d=route.goals[kind]
                    if d and d.forecastUid and not final[kind] then credit(kind,d.forecastUid) end
                end
                batch=require("route_advice").batch(context,targets,route.goals,final,ledger)
            end
            local advice=batch[id]
            if adviceById then adviceById[id]=advice or false end
            if advice and advice.scoutGuide and advice.location then
                local copy={}
                for k,v in pairs(advice) do copy[k]=v end
                if advice.location~="" then copy.brief=advice.brief.." · "..advice.location end
                guides[#guides+1]={id=id,name=speciesName(db,id),advice=copy}
            end
        end
    end
    return require("scout_limit").guides(guides,adviceById,claims)
end

-- Use the same concrete individuals for the counter, report and list. A
-- shared donor is counted once but all its build slots remain visible.
function M.reserveGroups(raw,db,targets,route,scan,settings)
    if not raw or not db then return end
    local context=scan and scan.input and scan.input.parentContext
    local policy=context and context.policy or (scan and scan.policy)
    local builds=require("parent_policy").activeBuilds(settings or policy)
    local goals=raw.registered and type(route)=="table" and route.goals and speciesGraph.goals(db,targets,raw.registered) or {}
    if #goals==0 and not next(builds) then return end
    local automatic=speciesGraph.xGoals(db,goals,raw.registered)
    local byId,seen,groups,total={},{},{},0
    for _,m in ipairs(raw.monsters or {}) do if m.id then byId[m.id]=m end end
    local function member(group,uid,slot)
        local item=seen[uid]
        if not item and byId[uid] then
            item={monster=byId[uid],slot=slot}
            group.members[#group.members+1]=item
            seen[uid]=item
            total=total+1
        end
        return item
    end
    for _,id in ipairs(goals) do
        local plan=route.goals[id]
        if plan then
            local group={id=id,name=speciesName(db,id),members={},automatic=automatic[id]}
            for uid,slot in pairs(plan.held or {}) do
                if route.held and route.held[uid] then member(group,uid,slot) end
            end
            groups[#groups+1]=group
        end
    end
    if next(builds) then
        -- Finished builds are locked even before the first search. Reuse
        -- the planner's exact matching and tie breaks on a private policy.
        local bound=policy
        if not (bound and bound.buildLocks) then
            local parents=require("parent_policy")
            local p=parents.copy(settings or policy)
            if p then
                p.wantedSpecies=targets or {}
                speciesGraph.bindGoals(p,db,raw.registered)
                require("build_roster").setCaps(p,db)
                parents.bindBuilds(p,raw.monsters,raw)
                bound=p
            end
        end
        local locks=bound and bound.buildLocks or {}
        local anchors=bound and bound.buildAnchors or {}
        for n=1,4 do
            local b=builds[n]
            if b then
                local name=speciesName(db,b.species) or b.species
                local group={name="#"..n.." · "..name,members={},buildSlot=n}
                local report=scan and scan.buildReport and scan.buildReport[n]
                local function reserve(uid,finished,cap)
                    local item=member(group,uid)
                    if not item then return end
                    item.builds=item.builds or {}
                    item.builds[#item.builds+1]={slot=n,name=name,skills=b.skills,finished=finished,cap=cap,
                        policy=bound and bound.builds and bound.builds[n] and bound.builds[n].focus and bound or nil}
                end
                for uid,slot in pairs(locks) do if slot==n then reserve(uid,true) end end
                for uid,slot in pairs(anchors) do
                    if slot==n and not (report and report.enhancing) then
                        reserve(uid,false,bound.buildCaps and bound.buildCaps[slot] and bound.buildCaps[slot].cap)
                    end
                end
                for uid in pairs(report and report.held or {}) do
                    if not (locks[uid] or anchors[uid]) then reserve(uid,false) end
                end
                if #group.members>0 then groups[#groups+1]=group end
            end
        end
    end
    if #groups>0 then return groups,total end
end

-- Display only individual allocations made by the route solver. A copy of the
-- same species in the paddock can be free, scheduled to breed, or reserved.
function M.reserves(raw,db,settings,route,selectedRows,scanPedigree,scan)
    local model={screen="routeReserves",reserveCards=true,title=tr("毕业和图鉴预留","Build & dex reserves")}
    model.monsterCatalog=db
    local dex=settings.wantedEnabled and not settings.onlyTwoSkills
    local builds=next(require("parent_policy").activeBuilds(settings))~=nil
    if not dex and not builds then
        if settings.buildsEnabled==false then
            local t=require("reserve_controls").words()
            model.description=t[9].." · "..t[8]
        else
            model.description=tr("定向开图鉴已关闭，也没有毕业制作方案。","Targeted entries are turned off and no builds are set.")
        end
        return model
    end
    local targets=dex and raw and db and speciesGraph.goals(db,settings.wantedSpecies,raw.registered) or {}
    if dex and raw and db and #targets==0 and not builds then
        model.description=tr("当前没有已选且尚未登记的图鉴目标。","No selected goals are missing from the Monsterpedia.")
        return model
    end
    if not raw or not db or (not builds and (not route or not raw.registered)) then
        model.description=tr("请重新搜索，以查看当前牧场和目标的预留个体。","Search again to see which parents are reserved for your current roster and goals.")
        return model
    end
    local groups=M.reserveGroups(raw,db,targets,route,scan,settings)
    local graph=#targets>0 and speciesGraph.build(db)
    local guides={}
    for _,row in ipairs(M.scouting(raw,db,settings,route,selectedRows,scanPedigree)) do
        guides[row.id]=row.advice
    end
    local parentSummary=require("workshop_ui").parentSummary
    model.rows={}
    for _,entry in ipairs(groups or {}) do
        local goal=entry.name
        local plan=entry.id and route.goals[entry.id]
        local group={}
        for _,item in ipairs(entry.members) do
            local m,slot=item.monster,item.slot
            local uid=m.id
            local species=speciesName(db,m.kind) or m.kind
            local nickname=locale.monsterName(m,species)
            local name=nickname==species and species or (nickname.." · "..species)
            local family,rank=speciesGraph.familySlot(slot)
            local parents=graph and graph.carriers[slot]
            local reason=familyName(family,rank) or speciesName(db,slot)
            if parents then
                local a,b=speciesName(db,parents[1]),speciesName(db,parents[2])
                if a and b then reason=tr("四体合成配方","Four-grandparent recipe").." · "..a.." × "..b end
            end
            local build=item.builds and item.builds[1]
            local origin=entry.id and tr("图鉴","Dex")
            if build then origin=(origin and origin.." + " or "")..tr("毕业","Build") end
            local keywords=origin.." "..goal.." "..uid
            local sections={{label=origin.." · "..tr("目标","Target"),text=goal,mark="target"},
                {label=tr("怪物","Monster"),text=parentSummary(m,db),mark="paw"}}
            if reason then sections[#sections+1]={label=tr("预留用途","Reserved for"),text=reason,mark="lock"} end
            local guide=guides[entry.id]
            -- This view already shows the selected individual's exact
            -- current/required level below. Never show a sibling's training.
            if guide and guide.items and guide.items[1].mode~="training" then table.insert(sections,1,guide) end
            if entry.automatic then
                sections[#sections+1]={label=tr("方案树","Plan tree"),mark="lock",text=treeStatus(true)}
            elseif plan and plan.singleReserve then
                sections[#sections+1]={label=tr("图鉴目标","Monsterpedia goals"),
                    text=tr("这条路线还没凑齐，只留这 1 只。","This route is incomplete. Only this parent is reserved.")}
            end
            for _,b in ipairs(item.builds or {}) do
                local skills={}
                for _,id in ipairs(b.skills) do
                    local skill=db.skills and db.skills[id]
                    skills[#skills+1]=skill and skill.name or id
                end
                local status=b.finished and tr("已完成并锁定","Completed and protected") or tr("制作材料","Build material")
                if b.cap then
                    status=tr("配装已齐，待强化","Build ready for enhancement")..(" · +%d / +%d"):format(m.plus,b.cap)
                    if b.policy then
                        local short,detail=require("build_peak").describe(b.policy,b.slot,m)
                        status=short.." · "..detail
                    end
                end
                local title=tr("制作 #%d","Build #%d"):format(b.slot).." · "..b.name
                local content=status.."\n"..table.concat(skills," / ")
                sections[#sections+1]={label=title,text=content,mark="lock",role=b.finished and "ok" or "value"}
                keywords=keywords.." "..title.." "..content
            end
            local gate=plan and plan.gateTrainingById and plan.gateTrainingById[uid]
            local level=plan and plan.minLevel or (build and not build.finished and settings.minLevel)
            if not plan and build and build.policy and build.cap then
                local c=require("build_peak").check(build.policy,build.slot,m)
                if not (c.breed and c.direct and build.policy.buildMaxPlus) then level=nil end
            end
            if gate and m.level<gate then
                sections[#sections+1]={label=routeStatus.gateLabel(),text=m.level.." / "..gate,role="warn"}
            elseif level and m.level<level then
                sections[#sections+1]={label=tr("最低亲本等级","Minimum parent level"),text=m.level.." / "..level}
            end
            local entryData=db.species[m.kind]
            local grade=entryData and speciesGraph.grade(entryData.rank)
            group[#group+1]={id=uid,portraitKind=m.kind,level=m.level,plus=m.plus,reserveGoalId=entry.id,
                facets={dex=entry.id~=nil,builds=build~=nil},reserveOrigin=origin,reserveBuildSlot=build and build.slot,reserveAction=entry.id and "viewReserveGoal" or "viewReserveBuild",
                reserveGrade=grade and ("GFEDCBASX"):sub(grade,grade),reserveTarget=goal,label=name,displayLabel=name.."  #"..uid,heading=name,sections=sections,
                keywords=keywords,cells={{text=goal}}}
        end
        table.sort(group,function(a,b)
            if a.label~=b.label then return a.label<b.label end
            return tostring(a.id)<tostring(b.id)
        end)
        for _,row in ipairs(group) do model.rows[#model.rows+1]=row end
    end
    if #model.rows==0 and builds and not scan then
        model.emptyText=tr("请重新搜索，以查看当前牧场和目标的预留个体。","Search again to see which parents are reserved for your current roster and goals.")
    elseif #model.rows==0 then
        model.emptyText=tr("当前路线没有预留的亲本。","No parents are reserved for the current routes.")
    else
        model.queryable,model.pageSize=true,8
        local dexCount,buildCount=0,0
        for _,row in ipairs(model.rows) do
            if row.facets.dex then dexCount=dexCount+1 end
            if row.facets.builds then buildCount=buildCount+1 end
        end
        local t=require("reserve_controls").words()
        model.facets={{id="all",label=tr("全部","All").." "..#model.rows},
            {id="dex",label=t[3].." "..dexCount},{id="builds",label=t[4].." "..buildCount}}
        model.emptyText=tr("当前路线没有预留的亲本。","No parents are reserved for the current routes.")
        model.searchHint=tr("搜索怪物、个体编号或目标","Find a monster, individual ID or goal")
        model.columns={{label=tr("怪物","Monster")},{label=tr("目标","Target"),width=120}}
    end
    return model
end

local function amounts(db,items)
    local names={}
    for _,part in ipairs(items) do
        local name=speciesName(db,part.id)
        if not name then return end
        names[#names+1]=name.." × "..part.count
    end
    return table.concat(names," + ")
end

local function ingredientOptions(db,material)
    local lines={}
    for _,option in ipairs(material.options) do
        if #option>0 then lines[#lines+1]=amounts(db,option) end
    end
    return table.concat(lines,"\n")
end

local function pedigreeOption(db,plan)
    local lines={}
    for _,group in ipairs(plan.groups) do
        local a,b=group.a,group.b
        local x,y=speciesName(db,a[1]),speciesName(db,a[2])
        local u,v=speciesName(db,b[1]),speciesName(db,b[2])
        if x and y and u and v then
            local line="("..x.." × "..y..") + ("..u.." × "..v..")"
            lines[#lines+1]=line..(group.count>1 and " × "..group.count or "")
        end
    end
    local missing,stock=amounts(db,plan.missing),amounts(db,plan.stock)
    if stock and stock~="" then
        local label=plan.adviceOnly and tr("计入此配方的现有材料：%s","Current stock counted for this recipe: %s")
            or tr("已为此配方预留：%s","Reserved for this recipe: %s")
        lines[#lines+1]=label:format(stock)
    end
    if missing and missing~="" then
        lines[#lines+1]=tr("采用这条配方还需补充：%s","To use this recipe, add: %s"):format(missing)
    else
        lines[#lines+1]=tr("已配齐可用材料，请核对游戏中的子代预览。","The ingredients are available. Check the offspring preview in game.")
    end
    return table.concat(lines,"\n")
end

-- A four-grandparent slot is a pedigree, not a specific future species.
-- Number its planned offspring locally, or show the existing lineage in
-- parentheses when the two grandparents are already accounted for.
local function futureSteps(context,plan)
    local db,graph=context.db,context.graph
    local lines,children={},{}
    local function parent(id,uid)
        local family,rank=speciesGraph.familySlot(id)
        if family then return familyName(family,rank) end
        local pair=graph.carriers[id]
        if not pair then return speciesName(db,id) end
        if trees.lineageSlot(context,uid)==id then
            local name=speciesName(db,context.kindByUid[uid])
            if name then return name.." ("..tr("血统已满足","Lineage met")..")" end
        end
        if children[id] and #children[id]>0 then return table.remove(children[id],1) end
        local a,b=speciesName(db,pair[1]),speciesName(db,pair[2])
        if a and b then return "("..a.." × "..b..")" end
    end
    for _,branch in ipairs(plan.branches or {}) do
        local out=speciesName(db,branch.out)
        if graph.carriers[branch.out] then
            out=tr("子代","Offspring").." "..(#lines+1)
            children[branch.out]=children[branch.out] or {}
            table.insert(children[branch.out],out)
        end
        local line=combination(parent(branch.a,branch.leftUid),parent(branch.b,branch.rightUid),out)
        if line and branch.gateLevel then
            local kind=speciesName(db,branch.gateKind)
            if kind then line=line.."  ("..kind.." · "..tr("需练到 %d 级","Train to level %d"):format(branch.gateLevel)..")" end
        end
        if line then lines[#lines+1]=(#lines+1)..". "..line end
    end
    return table.concat(lines,"\n")
end

local function scanHint(selected)
    return selected and tr("按 F6 扫描牧场，查看缺料和捕获建议。","Press F6 to scan your paddock for missing ingredients and scouting tips.") or
        tr("先加入目标，再按 F6 扫描牧场。","Add the goal, then press F6 to scan your paddock.")
end

local function sections(context,id,selected,plan,byUid,settings,tree,automatic,estimate)
    local db,graph,stock,rows=context.db,context.graph,context.stock,context.rows
    local parts={}
    local function section(label,text,role)
        if text and text~="" then parts[#parts+1]={label=label,text=text,role=role} end
    end
    local function withRecipe()
        local recipe=requirements(db,graph,id,plan,stock,tree)
        if recipe then
            recipe.previewOnly=not plan
            parts[#parts+1]=recipe
        end
        return parts
    end
    local title=tr("图鉴解锁条件","Unlock requirements")
    local function summary()
        parts[#parts+1]={label=title,text=estimate,countSummary=true}
    end
    if not plan then
        section(tr("下一步","Next step"),scanHint(selected))
        parts[1].scanLead=""
        parts[1].nextStep=true
        parts[1].brief=selected and tr("待扫描","Scan needed") or tr("加入目标","Add goal")
        local preview=require("scout_limit").preview(require("route_advice").preview(context,id))
        if preview then
            parts[1].label=tr("抓怪参考 · 扫描后核对缺料","Scouting preview · Scan to check shortages")
            parts[1].scanLead=preview.text.."\n"
            parts[1].text=parts[1].scanLead..parts[1].text
            parts[1].portraitKind=preview.kind
        end
    else
        local births,final,hasPair={},false,false
        for _,step in ipairs(rows or {}) do
            if picture.forGoal(step,id,plan) then
                if step.species==id then final=true end
                local child=speciesName(db,step.species)
                local pair=combination(byUid[step.a],byUid[step.b],child)
                if pair then hasPair=true end
                births[#births+1]=pair or child
            end
        end
        local status=tr("当前进度","Current progress")
        local shortageProof=not final and routeStatus.shortageMessage(db,plan,true)
        local limit=not final and routeStatus.limitMessage(db,plan)
        local advice=context.adviceById[id]
        if advice==nil and not final then advice=require("scout_limit").preview(require("route_advice").next(context,plan,id)) end
        local function showBirths()
            section(tr("本批先合成","Breed this batch"),table.concat(births,"\n"),"ok")
        end
        local missing=(plan.missing or 0)>0 or (plan.blockers or {}).missing
        -- Show a checked branch before advice for its unfinished sibling.
        local progress=automatic and not final and hasPair and missing
        if progress then showBirths() end
        if advice and advice.scoutGuide then
            parts[#parts+1]=advice
        end
        if not progress and not final and not shortageProof then showBirths() end
        if advice then
            if not advice.scoutGuide then parts[#parts+1]=advice end
        elseif plan.manual and plan.gateTrainingById and #births==0 then
            section(routeStatus.gateLabel(),routeStatus.gateLevels(db,plan.gateTraining),"warn")
        elseif plan.manual and plan.minLevel and next(plan.training or {}) and #births==0 then
            section(tr("需练到 %d 级","Train to level %d"):format(plan.minLevel),names(db,plan.training),"warn")
        end
        if final then
            section(status,tr("本批可解锁图鉴","Can unlock this batch"),"ok")
            showBirths()
            summary()
        elseif shortageProof then
            if not (advice and advice.scoutGuide and advice.complete) then section(status,shortageProof,"warn") end
            if not progress then showBirths() end
        elseif plan.manual then
            section(status,routeStatus.message(db,plan,settings,false,advice and (advice.stockReady or advice.scoutGuide)),"warn")
        elseif limit then
            section(status,limit,"warn")
        elseif plan.unresolved then
            local note=plan.familyReserves and tr("尚未找到完整路线。","No complete route found yet.") or
                tr("当前规则下没有可用路线。","No route under the current rules.")
            section(status,note,"warn")
        end
        if not final then
            if plan.singleReserve and not automatic then
                local uid=next(plan.held or {})
                if uid and byUid[uid] then
                    section(tr("路线未齐 · 仅预留 1 只","Incomplete route · 1 held"),byUid[uid])
                end
            end
            local forecast=routeStatus.forecast(plan,settings)
            if forecast then section(tr("强化预测","Enhancement forecast"),forecast,"warn") end
            local guided=advice and (advice.stockReady or advice.scoutGuide and advice.complete)
            local showSupply=not guided and (not shortageProof or plan.feasibility.sourceMissing)
            for _,material in ipairs(showSupply and plan.recruit and plan.recruit.materials or {}) do
                local name=speciesName(db,material.id)
                if name then
                    section(tr("补足 %s × %d（任选一组）","Supply %s × %d (choose one group)"):format(name,material.count),
                        ingredientOptions(db,material),"warn")
                    if material.pedigree then
                        section(tr("四祖补料方案 · %s × %d","Four-grandparent option · %s × %d"):format(name,material.count),
                            pedigreeOption(db,material.pedigree))
                    end
                end
            end
            -- A sibling can still be in this batch. Keep actual rows, but
            -- never present an abandoned branch as the remaining route.
            if shortageProof then
                return withRecipe()
            end
            if not plan.manual and plan.stalled then
                section(status,tr("配对暂不可用","Pair unavailable"),"warn")
            end
            local shortage=(plan.missing or 0)-(plan.stalled or 0)
            if not guided and shortage>0 and (not plan.unresolved or (not limit and plan.blockers and plan.blockers.missing)) then
                local gap=tr("还缺 %d 只可用怪物","Eligible monsters missing: %d"):format(shortage)
                local missing=names(db,plan.needs)
                section(tr("所需材料","Required ingredients"),gap..(missing~="" and "\n"..missing or ""),"warn")
            elseif not missing and not plan.manual and not plan.unresolved and not plan.stalled and not plan.rejected and plan.remaining and plan.remaining>1 then
                section(status,tr("材料已齐","All ingredients accounted for"),"ok")
            end
            section(tr("已有但不可用","Owned but unavailable"),names(db,plan.unavailable,plan.reasons),"warn")
            if plan.training and next(plan.training) and (not plan.manual or advice or plan.gateTrainingById or #births>0) then
                section(tr("需练到 %d 级","Train to level %d"):format(plan.minLevel),names(db,plan.training),"warn")
            end
            if plan.gateTraining and (not plan.manual or not plan.gateTrainingById or advice or #births>0) then
                section(routeStatus.gateLabel(),routeStatus.gateLevels(db,plan.gateTraining),"warn")
            end
            if plan.remaining and plan.remaining>0 and not (advice and advice.shortcut) then
                summary()
            end
            if not plan.manual and plan.rejected then
                section(tr("配对规则","Pairing rules"),tr("本批已移除未通过最终核对的路线配对。","Route pairs that failed the final check were removed from this batch."),"warn")
            elseif not plan.manual and #births==0 and ((plan.ready or 0)>0 or plan.shared) then
                section(tr("配对预览","Pairs"),tr("本批未选中目标路线配对","No monster goal steps selected in this batch"),"warn")
            elseif not plan.manual and #births==0 and plan.missing==0 and not plan.gateTraining and not next(plan.training or {}) then
                section(tr("配对规则","Pairing rules"),tr("材料已有，但目前的亲本组合不满足配对或预留条件。","You have the materials, but no current pair meets the pairing and reserve requirements."),"warn")
            end
        end
        if final then return parts end
        local reserved={}
        for _,slot in ipairs(plan.familyReserves or {}) do
            local label=familyName(slot.family,slot.rank)
            if label then
                reserved[#reserved+1]=tr("%s　需要 %d 只，符合 %d 只，已预留 %d 只","%s   Needed %d · Eligible %d · Reserved %d")
                    :format(label,slot.required,slot.eligible,slot.held)
            end
        end
        section(tr("按系别预留的亲本","Parent reserves by family"),table.concat(reserved,"\n"))
        if not (advice and advice.shortcut) then
            section(tr("后续合成计划","Planned later steps"),futureSteps(context,plan))
        end
    end
    return withRecipe()
end

function M.spoilerPrompt()
    return {id="allowMonsters",destructive=true,confirmRole="primary",
        confirmTitle=tr("剧透提示 · 打开怪物页？","Spoiler warning · Open Monsters?"),
        confirmText=tr("这里会显示所有评级的未获得怪物、配方和推荐队伍。开启后可指定图鉴目标，并恢复已保存的方案。取消则继续按普通规则配对。","This reveals undiscovered monsters of every rank, recipes and recommended teams. Continue to choose targets and resume saved plans. Cancel to keep ordinary pairing."),
        confirmLabel=tr("显示并开启","Reveal and enable"),cancelLabel=tr("返回","Back")}
end

function M.controls(settings)
    local locked=settings.onlyTwoSkills==true
    local enabled=settings.wantedEnabled==true and not locked
    local title=tr("定向开图鉴","Targeted entries")
    local toggle={id=enabled and "disableWanted" or "enableWanted",disabled=locked}
    local caption=locked and tr("请先关闭配对规则中的「只考虑两条技能树」。","Turn off Exactly two talent trees in Pairing rules first.")
        or tr("最多指定 4 种怪物。关闭后保留选择，暂停定向路线，普通配对仍可开新图鉴。","Choose up to four species. Turning this off saves your choices and pauses their routes. Ordinary pairs can still unlock entries.")
    local model={screen="monsterSettings",title=tr("怪物设置","Monster settings"),
        fields={{id="wantedEnabled",label=title,type="toggle",value=enabled,disabled=locked,onToggle=toggle,
            section=tr("图鉴目标","Monsterpedia goals"),sectionRole="green",caption=caption,help=caption}},
        actions={{id="back",label=tr("返回预览","Back to preview")}}}
    model.fields[2]={id="wantedIgnoreLimits",type="toggle",value=settings.wantedIgnoreLimits==true,
        disabled=not enabled,sectionRole="green",
        label=tr("图鉴路线忽略强化与技能点差","Ignore enhancement and SP gap for Monsterpedia routes"),
        caption=settings.wantedIgnoreLimits and require("priority_view").routeLimitsHelp() or
            tr("图鉴路线也遵守强化上限和技能点差。","Monsterpedia routes also respect the enhancement cap and SP gap."),
        onToggle={id="toggleWantedLimits",disabled=not enabled}}
    model.fields[3]={id="buildMaxPlus",type="toggle",value=settings.buildMaxPlus==true,
        label=require("training_text").words().blood,section=tr("毕业制作","Monster builds"),
        caption=require("build_peak").caption(),
        onToggle={id="toggleBuildMaxPlus"}}
    local seed=require("build_seed_mode")
    local l=seed.words()
    model.fields[4]={id="buildTrain",type="toggle",value=settings.buildTrain~=false,
        label=l[9],caption=l[10],help=l[10],onToggle={id="toggleBuildTrain"}}
    model.fields[5]={id="buildSeedMode",type="choice",label=l[1],caption=l[5],help=l[5],
        value=settings.buildSeedMode=="ignore" and "ignore" or "best",
        options=seed.modes,names={l[2],l[4]},onChoose={id="setSeedMode"}}
    local hide=tr("隐藏怪物内容","Hide monster details")
    local pause=tr("关闭后暂停图鉴目标和毕业制作，保留方案。再次进入怪物页时会提示剧透。","Turning this off pauses goals and builds and keeps your plans. Opening Monsters again will show the spoiler warning.")
    require("training_text").settings(model.fields,settings)
    local controls=require("reserve_controls")
    local build=controls.switches(settings)[2]
    table.insert(model.fields,3,{id="buildsEnabled",type="toggle",value=build.on,
        section=model.fields[3].section,label=build.name,caption=build.help,help=build.help,
        onToggle={id="reserveBuild"}})
    model.fields[4].section=nil
    if locked then
        for _,field in ipairs(model.fields) do
            local action=field.onToggle or field.onChoose
            if action and controls.routeAction(action.id) then
                field.disabled,action.disabled=true,true
                field.help=caption
            end
        end
    end
    model.fields[#model.fields+1]={id="monsterConsent",type="toggle",value=true,
        section=tr("怪物","Monsters"),label=tr("显示怪物内容","Show monster details"),caption=pause,
        onToggle={id="hideMonsters",label=hide,destructive=true,confirmTitle=hide,
            confirmText=pause,confirmLabel=hide,cancelLabel=tr("取消","Cancel")}}
    return model
end

-- Share a per-snapshot reference index across the at most four targets.
-- Pair preview must use the same checked rows, locks and scouting choices
-- as the detailed goal, without constructing the entire catalog UI.
function M.estimator(raw,db,lastRoute,selectedRows,scanPedigree,moleDlc,claims,adviceById,locks)
    local reference={}
    local function project(id,plan,countOnly)
        return trees.build(raw,db,id,plan and lastRoute or nil,plan and selectedRows or nil,
            plan and claims or {},{locked=locks[id] and plan and plan.held or {},pedigree=raw.pedigree or scanPedigree,
                moleDlc=moleDlc,countOnly=countOnly,reference=reference})
    end
    -- One total, including the current batch, for the goal and every page
    -- of its plan. A catch can replace an entire checked subtree. Never
    -- print the old plan's length after that or after a failed proof.
    local function remaining(row,plan,tree)
        if row.facets.collected or row.advisory then return 0 end
        local id=row.id
        local shortage
        local advice=adviceById[id] or {}
        if plan then
            for _,step in ipairs(selectedRows or lastRoute and lastRoute.rows or {}) do
                if step.species==id then return 1 end
            end
            shortage=routeStatus.shortageMessage(db,plan,true)
            if shortage and not (advice.scoutGuide and advice.complete) then return end
        end
        local shortcut=shortage or advice.shortcut or (claims.shortcuts or {})[id]
        local scanned=plan and plan.remaining
        local partial=plan and (plan.unresolved or (plan.missing or 0)>0 or (plan.blockers or {}).missing)
        if scanned and scanned>0 and not partial and not shortcut then return scanned end
        tree=tree or project(id,plan,true)
        if not tree or tree.truncated then return end
        local n=tree.steps or 0
        if scanned and not shortcut then n=math.max(n,scanned) end
        if n>0 then return n,tree.incomplete end
    end
    local function estimate(row,plan,tree)
        local n,bound=remaining(row,plan,tree)
        row.remaining,row.lowerBound,row.scanned=n,not not bound,not not plan
        row.estimate=countLabel(n,row.lowerBound,row.scanned)
    end
    return estimate,project
end

function M.model(raw,db,settings,lastRoute,selectedRows,scanPedigree)
    local fields=M.controls(settings).fields
    local enabled=fields[1].value
    local model={screen="wanted",key=enabled and "wanted-on" or "wanted-off",title=tr("图鉴目标","Monsterpedia goals"),actions={}}
    if not enabled then
        model.description=fields[1].caption
        model.actions[1]={id="monsterSettings",label=tr("怪物设置","Monster settings")}
        if not fields[1].disabled then model.actions[2]={id="enableWanted",label=fields[1].label} end
        return model
    end
    model.monsterCatalog=db
    model.routeCaption=fields[2].caption
    model.routeLabel=fields[2].value and tr("忽略强化与 SP 限制","Ignoring enhancement and SP limits")
        or tr("遵守强化与 SP 限制","Enhancement and SP limits apply")
    local selected,count={},0
    local goals=speciesGraph.goals(db,settings.wantedSpecies,raw.registered)
    local automatic=speciesGraph.xGoals(db,goals,raw.registered)
    local locks=speciesGraph.treeLocks(goals,automatic,settings.treeLocks)
    for _,id in ipairs(goals) do
        if not selected[id] then
            selected[id]=true
            count=count+1
        end
    end
    model.queryable,model.pageSize,model.rows=true,8,{}
    model.searchHint=tr("搜索所有评级的怪物","Find monsters of any rank")
    model.facets={{id="selected",label=tr("已选取","Selected")},{id="unselected",label=tr("未选取","Unselected")},
        {id="collected",label=tr("已获得","Collected")}}
    model.defaultFacet=count>0 and "selected" or "unselected"
    model.columns={{label=tr("怪物","Monster")},{label=tr("评级","Rank"),width=55}}
    model.emptyText=tr("没有符合条件的怪物。","No matching monsters.")
    model.detailTitle=tr("图鉴解锁条件","Unlock requirements")
    model.detail=model.emptyText
    local context,byUid=guidanceContext(raw,db,lastRoute,selectedRows,scanPedigree,settings.moleDlc)
    context.adviceById={}
    local claims={}
    if lastRoute then M.scouting(raw,db,settings,lastRoute,selectedRows,scanPedigree,context.adviceById,claims) end
    local estimate,project=M.estimator(raw,db,lastRoute,selectedRows,scanPedigree,settings.moleDlc,
        claims,context.adviceById,locks)
    model.planTree=function(row)
        if not row or row.facets.collected or row.advisory then return end
        local id=row.id
        local scanned=selected[id] and lastRoute and lastRoute.goals[id]
        local locked=locks[id]
        local tree=project(id,scanned,false)
        if not tree or not tree.rows or not tree.rows[1] then return end
        estimate(row,scanned,tree)
        local model={screen="guide",treeGoal=id,title=row.label.." · "..tr("方案树","Plan tree"),
            monsterCatalog=db,routeEstimate=row.estimate,
            rows=tree.rows,pageSize=8,columns={{label=tr("怪物","Monster")},{label=tr("评级","Rank"),width=50}},
            actions={{id="back",label=tr("返回","Back")}}}
        local prefix=tree.truncated and tr("路线未查完","Search incomplete").." · " or ""
        if not selected[id] then
            model.description=prefix..tr("参考配方。加入目标并扫描牧场后可锁定材料。","Reference recipe. Add this goal and scan to reserve ingredients.")
        else
            local status=locked and treeStatus(automatic[id])
                or tr("锁定后，普通配对和其他目标都不能使用这条路线的材料。","Lock to keep this route’s ingredients out of cleanup and other goals.")
            if scanned then model.description=prefix..status
            else
                function model.descriptionForKeys()
                    return prefix..tr("参考配方。按 F6 扫描后更新。","Reference recipe. Scan with F6 to update.").."  "..status
                end
                model.description=model.descriptionForKeys()
            end
            if not automatic[id] then
                model.actions[2]={id="treeLock",label=locked and tr("解除整树锁定","Unlock tree") or tr("锁定整棵树","Lock tree")}
            end
        end
        local root=model.rows[1]
        root.estimate,root.remaining,root.lowerBound,root.scanned=row.estimate,row.remaining,row.lowerBound,row.scanned
        if row.remaining then
            table.insert(root.sections,{label=tr("当前进度","Current progress"),text=row.estimate,countSummary=true})
        end
        return model
    end
    -- A full catalog can contain hundreds of reference trees. The list needs
    -- only rank, name and status. Compute guidance when the detail pane opens.
    function model.ensureDetails(row)
        if not row then return end
        if row.sections or row.detail then
            -- Cached guidance may contain player names. Only localize the
            -- instruction again after a shortcut edit, keeping the recipe.
            local first=row.sections and row.sections[1]
            if first and first.scanLead then first.text=first.scanLead..scanHint(selected[row.id]) end
            return
        end
        local id=row.id
        local plan=selected[id] and lastRoute and lastRoute.goals[id]
        estimate(row,plan)
        if row.facets.collected then
            row.detail=tr("已登记图鉴。","Entry unlocked.")
            local guide=require("scout_limit").preview(require("route_advice").preview(context,id))
            if guide then
                guide.label=guide.kind==id and tr("再次捕获","Scout again") or tr("抓怪指引","Scouting guide")
                guide.nextStep=true
                row.sections={guide,{label=row.detail,text=tr("持有","Owned").." "..(context.stock[id] or 0)}}
            end
            return
        end
        if row.advisory then
            local gift=require("scout_path").gift(context,id)
            local guide=not gift and require("scout_limit").preview(require("route_advice").preview(context,id))
            row.brief=gift and tr("联动特典","Event gift") or tr("抓怪指引","Scouting guide")
            row.sections={{label=row.brief,nextStep=true,text=gift
                and tr("联动特典，查看对应活动的领取条件。","Event gift. Check the promotion's redemption requirements.")
                or tr("首次获得需捕获，无法通过合成解锁。","Scout this monster first. Synthesis cannot unlock this entry.")}}
            if guide then row.sections[2]=guide end
            return
        end
        row.routePicture=picture.build(context,id,plan)
        row.sections=sections(context,id,selected[id],plan,byUid,settings,row.routePicture,automatic[id],row.estimate)
        if plan and plan.finishedLineage and search.lineagePair(raw,db,settings,lastRoute,id,context.pedigree) then
            row.lineagePreview={id="lineagePreview",label=tr("单对预览","Preview pair")}
            row.sections[#row.sections+1]={label=row.lineagePreview.label,role="warn",
                text=tr("仅此配对可将普通技能的默认预留降至 1 份。共斗稀有及衍生技能的预留和手动设置均不变。确认前请核对技能变化。","Only this pair can lower ordinary default reserves to one copy. Rare co-op talents, their evolutions and custom minimums stay protected. Check talent changes before confirming.")}
        end
        if locks[id] then
            row.treeLocked=true
            row.sections[#row.sections+1]={label=tr("方案树","Plan tree"),mark="lock",text=treeStatus(automatic[id])}
        end
        local first=row.sections[1]
        if first then
            first.nextStep=true
            local item=first.items and first.items[1]
            row.brief=(item and item.partyCount and item.name and item.count and item.mode~="training" and
                (item.name.." × "..item.count)) or first.brief or (first.role=="warn" and routeStatus.brief(plan,db))
                or (first.role=="ok" and first.label) or nil
        end
    end
    local missing=0
    for id,species in pairs(db.species) do
        if type(raw.registered)=="table" and speciesGraph.isEntry(db,id) then
            local collected=raw.registered[id]==true
            local grade=speciesGraph.grade(species.rank)
            local row={id=id,portraitKind=id,label=species.name,heading=species.name,grade=grade,rank=grades[grade],
                familyLabel=familyName(speciesGraph.entryFamily(db,id)),
                facets={collected=collected,selected=selected[id],unselected=not collected and not selected[id]},
                cells={{text=grades[grade]}},actions={}}
            if collected then
                estimate(row)
                row.brief=tr("持有","Owned").." "..(context.stock[id] or 0)
            else
                missing=missing+1
                if not speciesGraph.canPlan(db,id) then
                    row.advisory=true
                    model.ensureDetails(row)
                elseif selected[id] then
                    row.actions[1]={id="removeWanted",label=tr("移除目标","Remove goal")}
                    model.ensureDetails(row)
                else
                    row.actions[1]={id="addWanted",label=tr("加入目标","Add goal"),disabled=count>=speciesGraph.maxGoals}
                end
            end
            model.rows[#model.rows+1]=row
        end
    end
    if missing==0 and #model.rows>0 then
        model.description=tr("已集齐全部图鉴。","All Monsterpedia entries unlocked.")
        model.defaultFacet="collected"
        model.key="wanted-complete"
    else
        model.description=tr("已选 %d / %d · 未获得 %d 种","Selected %d / %d · %d uncollected"):format(count,speciesGraph.maxGoals,missing)
        model.actions[1]={id="search",label=tr("扫描牧场","Scan paddock")}
    end
    sortSpecies(model.rows)
    return model
end
return M
