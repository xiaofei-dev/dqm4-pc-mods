local locale=require("synth_locale")
local tr=locale.t
local search=require("pair_search")
local speciesGraph=require("species_route_graph")
local routeStatus=require("rare_route_status")
local picture=require("route_picture")
local M={}
local grades={[8]="S",[9]="X"}
local familyNames={
    slime={"史莱姆系","Slime family"},dragon={"龙系","Dragon family"},
    nature={"自然系","Nature family"},beast={"魔兽系","Beast family"},
    material={"物质系","Material family"},demon={"恶魔系","Demon family"},
    undead={"僵尸系","Undead family"},unknown={"？？？系","??? family"},
}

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
local function requirements(db,graph,id,plan,stock)
    local recipe=plan and plan.recipe or (graph.rules[id] or {})[1]
    if not recipe then return end
    local groups,quad,used={},false,{}
    for _,slot in ipairs(recipe) do
        local pair=graph.carriers[slot]
        quad=quad or pair~=nil
        used[slot]=(used[slot] or 0)+1
        local child=plan and plan.pedigree and plan.pedigree[slot] and db.species[plan.pedigree[slot][used[slot]]]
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
        groups[#groups+1]=table.concat(parts,"  +  ")..(child and child.name and "  →  "..child.name or "")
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
    return {db=db,graph=speciesGraph.build(db),stock=stock,kindByUid=kindByUid,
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
function M.scouting(raw,db,settings,route,selectedRows,scanPedigree,adviceById,claims)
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
                (policy.protectFavorite~=false and m.favorite) then ledger.used[m.id]=true end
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
        local plan=route.goals[id]
        if plan and not final[id] then
            if not batch then
                context=guidanceContext(raw,db,route,selectedRows,scanPedigree,settings.moleDlc)
                context.settings=policy
                context.ledger=ledger
                for index,r in ipairs(context.rows or {}) do
                    local kind=r.species
                    if kind and r.wantedFinal and r.wantedTarget==kind and not allocated[kind] then
                        local uid="\0planned"..index
                        context.stock[kind]=(context.stock[kind] or 0)+1
                        context.kindByUid[uid]=kind
                        ledger.ids[kind]=ledger.ids[kind] or {}
                        table.insert(ledger.ids[kind],uid)
                        ledger.planned=ledger.planned or {}
                        ledger.planned[kind]=uid
                    end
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

-- Use one inventory for the count, report and individual list. Counts belong
-- to the scan, so deselecting a pair cannot turn it into a route reserve.
function M.reserveGroups(raw,db,targets,route)
    if not raw or not raw.registered or not db or type(route)~="table" or not route.goals then return end
    local goals=speciesGraph.goals(db,targets,raw.registered)
    if #goals==0 then return end
    local byId,seen,groups,total={},{},{},0
    for _,m in ipairs(raw.monsters or {}) do if m.id then byId[m.id]=m end end
    for _,id in ipairs(goals) do
        local plan=route.goals[id]
        if plan then
            local group={id=id,name=speciesName(db,id),members={}}
            for uid,slot in pairs(plan.held or {}) do
                if route.held and route.held[uid] and byId[uid] and not seen[uid] then
                    group.members[#group.members+1]={monster=byId[uid],slot=slot}
                    seen[uid]=true
                    total=total+1
                end
            end
            groups[#groups+1]=group
        end
    end
    if #groups>0 then return groups,total end
end

-- Display only individual allocations made by the route solver. A copy of the
-- same species in the paddock can be free, scheduled to breed, or reserved.
function M.reserves(raw,db,settings,route,selectedRows,scanPedigree)
    local model={screen="routeReserves",reserveCards=true,title=tr("进化线预留","Route reserves")}
    if not settings.wantedEnabled or settings.onlyTwoSkills then
        model.description=tr("开放稀有图鉴已关闭，当前没有进化线预留。","Rare entries are turned off. No route parents are reserved.")
        return model
    end
    local targets=speciesGraph.goals(db,settings.wantedSpecies,raw.registered)
    if #targets==0 then
        model.description=tr("当前没有已选且尚未登记的图鉴目标。","No selected goals are missing from the Monsterpedia.")
        return model
    end
    if not route or not raw.registered then
        model.description=tr("请重新搜索，以查看当前牧场和目标的预留个体。","Search again to see which parents are reserved for your current roster and goals.")
        return model
    end
    local groups=M.reserveGroups(raw,db,targets,route)
    local graph=speciesGraph.build(db)
    local guides={}
    for _,row in ipairs(M.scouting(raw,db,settings,route,selectedRows,scanPedigree)) do
        guides[row.id]=row.advice
    end
    local parentSummary=require("workshop_ui").parentSummary
    model.rows={}
    for _,entry in ipairs(groups or {}) do
        local goal=entry.name
        local plan=route.goals[entry.id]
        local group={}
        for _,item in ipairs(entry.members) do
            local m,slot=item.monster,item.slot
            local uid=m.id
            local species=speciesName(db,m.kind) or m.kind
            local nickname=locale.monsterName(m,species)
            local name=nickname==species and species or (nickname.." · "..species)
            local family,rank=speciesGraph.familySlot(slot)
            local parents=graph.carriers[slot]
            local reason=familyName(family,rank) or speciesName(db,slot)
            if parents then
                local a,b=speciesName(db,parents[1]),speciesName(db,parents[2])
                if a and b then reason=tr("四体合成配方","Four-grandparent recipe").." · "..a.." × "..b end
            end
            local sections={{label=tr("目标","Target"),text=goal,mark="target"},
                {label=tr("怪物","Monster"),text=parentSummary(m,db),mark="paw"}}
            if reason then sections[#sections+1]={label=tr("预留用途","Reserved for"),text=reason,mark="lock"} end
            local guide=guides[entry.id]
            -- This view already shows the selected individual's exact
            -- current/required level below. Never show a sibling's training.
            if guide and guide.items and guide.items[1].mode~="training" then table.insert(sections,1,guide) end
            if plan.singleReserve then
                sections[#sections+1]={label=tr("进化线预留","Route reserves"),
                    text=tr("这条路线还没凑齐，只留这 1 只。","This route is incomplete. Only this parent is reserved.")}
            end
            local gate=plan.gateTrainingById and plan.gateTrainingById[uid]
            if gate and m.level<gate then
                sections[#sections+1]={label=routeStatus.gateLabel(),text=m.level.." / "..gate,role="warn"}
            elseif plan.minLevel and m.level<plan.minLevel then
                sections[#sections+1]={label=tr("最低亲本等级","Minimum parent level"),text=m.level.." / "..plan.minLevel}
            end
            local entryData=db.species[m.kind]
            local grade=entryData and speciesGraph.grade(entryData.rank)
            group[#group+1]={id=uid,portraitKind=m.kind,level=m.level,plus=m.plus,reserveGoalId=entry.id,
                reserveGrade=grade and ("GFEDCBASX"):sub(grade,grade),reserveTarget=goal,label=name,displayLabel=name.."  #"..uid,heading=name,sections=sections,
                keywords=goal.." "..uid,cells={{text=goal}}}
        end
        table.sort(group,function(a,b)
            if a.label~=b.label then return a.label<b.label end
            return tostring(a.id)<tostring(b.id)
        end)
        for _,row in ipairs(group) do model.rows[#model.rows+1]=row end
    end
    if #model.rows==0 then
        model.emptyText=tr("当前路线没有预留的亲本。","No parents are reserved for the current routes.")
    else
        model.queryable,model.pageSize=true,8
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
local function futureSteps(db,graph,plan)
    local lines,children={},{}
    local function parent(id)
        local family,rank=speciesGraph.familySlot(id)
        if family then return familyName(family,rank) end
        local pair=graph.carriers[id]
        if not pair then return speciesName(db,id) end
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
        local line=combination(parent(branch.a),parent(branch.b),out)
        if line and branch.gateLevel then
            local kind=speciesName(db,branch.gateKind)
            if kind then line=line.."  ("..kind.." · "..tr("需练到 %d 级","Train to level %d"):format(branch.gateLevel)..")" end
        end
        if line then lines[#lines+1]=(#lines+1)..". "..line end
    end
    return table.concat(lines,"\n")
end

local function sections(context,id,selected,plan,byUid,settings)
    local db,graph,stock,rows=context.db,context.graph,context.stock,context.rows
    local parts={}
    local function section(label,text,role)
        if text and text~="" then parts[#parts+1]={label=label,text=text,role=role} end
    end
    local function withRecipe()
        local recipe=requirements(db,graph,id,plan,stock)
        if recipe then
            recipe.previewOnly=not plan
            parts[#parts+1]=recipe
        end
        return parts
    end
    local title=tr("图鉴解锁条件","Unlock requirements")
    if not plan then
        section(tr("下一步","Next step"),selected and tr("按 F6 扫描牧场，查看缺料和捕获建议。","Press F6 to scan your paddock for missing ingredients and scouting tips.") or
            tr("先加入目标，再按 F6 扫描牧场。","Add the goal, then press F6 to scan your paddock."))
        parts[1].nextStep=true
        parts[1].brief=selected and tr("待扫描","Scan needed") or tr("加入目标","Add goal")
        local preview=require("scout_limit").preview(require("route_advice").preview(context,id))
        if preview then
            parts[1].label=tr("抓怪参考 · 扫描后核对缺料","Scouting preview · Scan to check shortages")
            parts[1].text=preview.text.."\n"..parts[1].text
            parts[1].portraitKind=preview.kind
        end
    else
        local births,final={},false
        for _,step in ipairs(rows or {}) do
            if picture.forGoal(step,id,plan) then
                if step.species==id then final=true end
                local child=speciesName(db,step.species)
                births[#births+1]=combination(byUid[step.a],byUid[step.b],child) or child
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
        if advice and advice.scoutGuide then
            parts[#parts+1]=advice
        end
        if not final and not shortageProof then showBirths() end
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
        elseif shortageProof then
            if not (advice and advice.scoutGuide and advice.complete) then section(status,shortageProof,"warn") end
            showBirths()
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
            if plan.singleReserve then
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
            elseif not plan.manual and not plan.unresolved and not plan.stalled and not plan.rejected and plan.remaining and plan.remaining>1 then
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
                section(title,tr("预计还需合成 %d 次","Estimated syntheses left: %d"):format(plan.remaining))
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
            section(tr("后续合成计划","Planned later steps"),futureSteps(db,graph,plan))
        end
    end
    return withRecipe()
end

function M.controls(settings)
    local locked=settings.onlyTwoSkills==true
    local enabled=settings.wantedEnabled==true and not locked
    local warning=tr("开启后，列表会显示你尚未获得的 S、X 级怪物名称。","Enabling this reveals the names of S and X monsters you have not collected.")
    local title=tr("开放稀有图鉴","Unlock Rare Entries")
    local toggle=enabled and {id="disableWanted"} or {id="enableWanted",destructive=true,disabled=locked,
        label=title,confirmTitle=tr("显示未获得的怪物？","Reveal uncollected monsters?"),
        confirmText=warning,confirmLabel=tr("显示并开启","Reveal and enable"),confirmRole="primary",cancelLabel=tr("返回","Back")}
    local model={screen="wanted",key=enabled and "wanted-on" or "wanted-off",title=title,
        fields={{id="wantedEnabled",label=title,type="toggle",value=enabled,disabled=locked,onToggle=toggle}},
        actions={}}
    if not enabled then
        model.description=locked and tr("请先关闭配对规则中的「只考虑两条技能树」。","Turn off Exactly two talent trees in Pairing rules first.") or warning
        if locked then model.fields[1].help=model.description end
        return model
    end
    model.fields[2]={id="wantedIgnoreLimits",type="toggle",value=settings.wantedIgnoreLimits==true,
        label=tr("图鉴路线忽略强化与技能点差","Ignore enhancement and SP gap for rare routes"),
        caption=settings.wantedIgnoreLimits and tr("图鉴路线可使用 +100 亲本，普通配对仍按原规则筛选。","Allows +100 parents on rare routes. Ordinary pairs still follow your filters.") or
            tr("图鉴路线也遵守强化上限和技能点差。","Rare routes also respect the enhancement cap and SP gap."),
        onToggle={id="toggleWantedLimits"}}
    return model
end

function M.model(raw,db,settings,lastRoute,selectedRows,scanPedigree)
    local model=M.controls(settings)
    if not model.fields[2] then return model end
    local selected,count={},0
    for _,id in ipairs(speciesGraph.goals(db,settings.wantedSpecies,raw.registered)) do
        if not selected[id] then
            selected[id]=true
            count=count+1
        end
    end
    model.queryable,model.pageSize,model.rows=true,8,{}
    model.searchHint=tr("搜索 S、X 级怪物","Find S and X monsters")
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
    model.planTree=function(row)
        if not row or row.facets.collected then return end
        local id=row.id
        local scanned=selected[id] and lastRoute and lastRoute.goals[id]
        local locked=selected[id] and (settings.treeLocks or {})[id]
        local tree=require("plan_tree").build(raw,db,id,scanned and lastRoute or nil,scanned and selectedRows or nil,
            scanned and claims or {},{locked=locked and scanned and scanned.held or {},pedigree=raw.pedigree or scanPedigree,moleDlc=settings.moleDlc})
        if not tree or not tree.rows or not tree.rows[1] then return end
        local model={screen="guide",treeGoal=id,title=row.label.." · "..tr("方案树","Plan tree"),
            rows=tree.rows,pageSize=8,columns={{label=tr("怪物","Monster")},{label=tr("评级","Rank"),width=50}},
            actions={{id="back",label=tr("返回","Back")}}}
        if not selected[id] then
            model.description=tr("参考配方。加入目标并扫描牧场后可锁定材料。","Reference recipe. Add this goal and scan to reserve ingredients.")
        else
            model.description=(not scanned and tr("参考配方。按 F6 扫描后更新。","Reference recipe. Scan with F6 to update.").."  " or "")..
                (locked and tr("已锁定整树。材料只用于此目标，图鉴解锁后自动释放。","Tree locked. Ingredients are for this goal until its entry unlocks.")
                or tr("锁定后，普通配对和其他目标都不能使用这条路线的材料。","Lock to keep this route’s ingredients out of cleanup and other goals."))
            model.actions[2]={id="treeLock",label=locked and tr("解除整树锁定","Unlock tree") or tr("锁定整棵树","Lock tree")}
        end
        if tree.truncated then model.description=tr("路线未查完","Search incomplete").." · "..model.description end
        return model
    end
    local missing=0
    for id,species in pairs(db.species) do
        local collected=raw.registered and raw.registered[id]==true
        if type(raw.registered)=="table" and (collected and speciesGraph.isRareEntry(db,id) or speciesGraph.canPlan(db,id)) then
            local grade=search.grade(species.rank)
            local row={id=id,portraitKind=id,label=species.name,heading=species.name,grade=grade,rank=grades[grade],
                facets={collected=collected,selected=selected[id],unselected=not collected and not selected[id]},
                cells={{text=grades[grade]}},actions={}}
            if collected then
                row.detail=tr("已登记图鉴。","Entry unlocked.")
                local guide=require("scout_limit").preview(require("route_advice").preview(context,id))
                if guide then
                    guide.label=guide.kind==id and tr("再次捕获","Scout again") or tr("抓怪指引","Scouting guide")
                    guide.nextStep=true
                    row.sections={guide,{label=row.detail,text=tr("持有","Owned").." "..(context.stock[id] or 0)}}
                    row.brief=guide.label
                end
            else
                missing=missing+1
                row.actions[1]=selected[id] and {id="removeWanted",label=tr("移除目标","Remove goal")} or
                    {id="addWanted",label=tr("加入目标","Add goal"),disabled=count>=speciesGraph.maxGoals}
                local plan=selected[id] and lastRoute and lastRoute.goals[id]
                row.sections=sections(context,id,selected[id],plan,byUid,settings)
                if selected[id] and (settings.treeLocks or {})[id] then
                    row.sections[#row.sections+1]={label=tr("方案树","Plan tree"),mark="lock",
                        text=tr("已锁定整树。材料只用于此目标，图鉴解锁后自动释放。","Tree locked. Ingredients are for this goal until its entry unlocks.")}
                end
                local first=row.sections[1]
                if first then
                    first.nextStep=true
                    local item=first.items and first.items[1]
                    row.brief=(item and item.partyCount and item.name and item.count and item.mode~="training" and
                        (item.name.." × "..item.count)) or first.brief or (first.role=="warn" and routeStatus.brief(plan,db))
                        or (first.role=="ok" and first.label) or nil
                end
                row.routePicture=picture.build(context,id,plan)
            end
            model.rows[#model.rows+1]=row
        end
    end
    if missing==0 and #model.rows>0 then
        model.description=tr("所有可合成的稀有图鉴均已获得。","All obtainable rare synthesis entries are unlocked.")
        model.defaultFacet="collected"
        model.key="wanted-complete"
    else
        model.description=tr("已选 %d / %d。关闭「稀有图鉴」会清空目标。","Selected %d / %d. Turning this off clears your selections."):format(count,speciesGraph.maxGoals)
        model.actions[1]={id="search",label=tr("扫描牧场","Scan paddock")}
    end
    sortSpecies(model.rows)
    return model
end
return M
