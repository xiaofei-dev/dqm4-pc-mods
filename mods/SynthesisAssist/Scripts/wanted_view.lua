local tr=require("synth_locale").t
local search=require("pair_search")
local speciesGraph=require("species_route_graph")
local M={}
local grades={[8]="S",[9]="X"}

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

local function selection(ids)
    local selected={}
    for _,id in ipairs(ids or {}) do selected[id]=true end
    return selected
end

function M.achieved(raw,settings,db)
    local result={}
    if settings.wantedEnabled and raw and type(raw.registered)=="table" then
        for id in pairs(selection(settings.wantedSpecies)) do
            if raw.registered[id] and (not db or speciesGraph.canPlan(db,id)) then result[#result+1]=id end
        end
    end
    table.sort(result)
    return result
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
                if why.locked then flags[#flags+1]=tr("已锁材料","Locked parents") end
                if why.filter then flags[#flags+1]=tr("亲本筛选","Parent filters") end
                if why.reserve then flags[#flags+1]=tr("技能预留","Talent reserves") end
                line=line.."  ("..table.concat(flags," / ")..")"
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
            -- Family placeholders and pedigree keys are internal IDs.
            if not species or not species.name or kind:find("%z") then return end
            local note=tr("持有","Owned").." "..(stock[kind] or 0)
            parts[#parts+1]=child and species.name or species.name.."  ("..note..")"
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

-- A four-grandparent slot is a pedigree, not a specific future species.
-- Number its planned offspring locally, or show the existing lineage in
-- parentheses when the two grandparents are already accounted for.
local function futureSteps(db,graph,plan)
    local lines,children={},{}
    local function parent(id)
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
        if line then lines[#lines+1]=(#lines+1)..". "..line end
    end
    return table.concat(lines,"\n")
end

local function sections(db,graph,id,selected,plan,rows,stock,byUid)
    local parts={}
    local function section(label,text,role)
        if text~="" then parts[#parts+1]={label=label,text=text,role=role} end
    end
    local title=tr("图鉴解锁条件","Unlock requirements")
    if not plan then
        section(title,selected and tr("重新搜索，按当前牧场核对材料。","Search again to check your current roster.") or
            tr("加入目标后重新搜索，可查看还缺哪些材料。","Add this goal and search again to see missing ingredients."))
    else
        local births,final={},false
        for _,step in ipairs(rows or {}) do
            if step.species==id or step.wantedTarget==id or (plan.shared and plan.shared[step.species]) then
                if step.species==id then final=true end
                local child=speciesName(db,step.species)
                births[#births+1]=combination(byUid[step.a],byUid[step.b],child) or child
            end
        end
        local status=tr("上次搜索的路线","Route at last search")
        if plan.limited and plan.missing>0 and not final then
            section(status,tr("本次搜索已达上限，可能还有其他路线。","Search limit reached. Other routes may exist."),"warn")
        end
        if final then
            section(status,tr("本批可解锁图鉴","Can unlock this batch"),"ok")
        elseif plan.unresolved then
            section(status,tr("当前规则下没有可用路线。","No route under the current rules."),"warn")
        else
            if plan.stalled then
                section(status,tr("所需配对暂不可用，已预留现有材料。","Required pairing unavailable. Current ingredients are reserved."),"warn")
            end
            local shortage=plan.missing-(plan.stalled or 0)
            if shortage>0 then
                local gap=tr("还缺 %d 只可用怪物","Eligible monsters missing: %d"):format(shortage)
                local missing=names(db,plan.needs)
                section(status,gap..(missing~="" and "\n"..missing or ""),"warn")
                section(tr("已有但不可用","Owned but unavailable"),names(db,plan.unavailable,plan.reasons),"warn")
            elseif not plan.stalled and not plan.rejected and plan.remaining and plan.remaining>1 then
                section(status,tr("材料已齐","All ingredients accounted for"),"ok")
            end
            if plan.training and next(plan.training) then
                section(tr("需练到 %d 级","Train to level %d"):format(plan.minLevel),names(db,plan.training),"warn")
            end
            if plan.remaining and plan.remaining>0 then
                section(title,tr("预计还需合成 %d 次","Estimated syntheses left: %d"):format(plan.remaining))
            end
            if plan.rejected then
                section(tr("配对规则","Pairing rules"),tr("本批已移除未通过最终核对的路线配对。","Route pairs that failed the final check were removed from this batch."),"warn")
            elseif #births==0 and (plan.ready>0 or plan.shared) then
                section(tr("配对预览","Pairs"),tr("本批未选中目标路线配对","No monster goal steps selected in this batch"),"warn")
            elseif #births==0 and plan.missing==0 and not next(plan.training or {}) then
                section(tr("配对规则","Pairing rules"),tr("材料已有，但目前的亲本组合不满足配对或预留条件。","You have the materials, but no current pair meets the pairing and reserve requirements."),"warn")
            end
        end
        section(tr("本批先合成","Breed this batch"),table.concat(births,"\n"),"ok")
        if final then return parts end
        section(tr("后续合成计划","Planned later steps"),futureSteps(db,graph,plan))
    end
    local recipe=requirements(db,graph,id,plan,stock)
    if recipe then parts[#parts+1]=recipe end
    return parts
end

function M.model(raw,db,settings,lastRoute,selectedRows)
    local enabled=settings.wantedEnabled==true
    local warning=tr("开启后，列表会显示你尚未获得的 S、X 级怪物名称。","Enabling this reveals the names of S and X monsters you have not collected.")
    local toggle=enabled and {id="disableWanted"} or {id="enableWanted",destructive=true,
        label=tr("开启怪物目标","Enable monster goals"),confirmTitle=tr("显示未获得的怪物？","Reveal uncollected monsters?"),
        confirmText=warning,confirmLabel=tr("显示并开启","Reveal and enable"),confirmRole="primary",cancelLabel=tr("返回","Back")}
    local model={screen="wanted",key=enabled and "wanted-on" or "wanted-off",title=tr("怪物规划","Monster planning"),
        fields={{id="wantedEnabled",label=tr("启用怪物目标","Enable monster goals"),type="toggle",value=enabled,onToggle=toggle}},
        actions={}}
    if not enabled then model.description=warning; return model end
    local ids=speciesGraph.goals(db,settings.wantedSpecies)
    local selected=selection(ids)
    local achieved=M.achieved(raw,settings,db)
    local count=#ids
    -- Completed goals remain removable. Unsupported rows from earlier builds
    -- do not take up a slot, even before the next explicit goal edit.
    model.pool={}
    for _,id in ipairs(ids) do
        local species=db.species[id]
        model.pool[#model.pool+1]={id=id,label=species and species.name or id,
            rank=species and grades[search.grade(species.rank)] or "",
            done=raw and raw.registered and raw.registered[id]==true or false}
    end
    model.queryable,model.pageSize,model.rows=true,8,{}
    model.searchHint=tr("搜索尚未获得的 S、X 级怪物","Find uncollected S and X monsters")
    model.description=(tr("已选 %d / 8。每个目标只需开图鉴一次。材料按当前牧场重算。","Selected %d / 8. Unlock each entry once. Ingredients are recalculated from your current roster.")):format(count)
    model.facets={{id="all",label=tr("全部","All")},{id="selected",label=tr("已选择","Selected")}}
    model.columns={{label=tr("怪物","Monster")},{label=tr("评级","Rank"),width=55}}
    model.emptyText=tr("没有符合条件的怪物。","No matching monsters.")
    -- Keep the same column width for unselected rows, stale plans and even
    -- an empty search. A missing plan never means the goal is complete.
    model.detailTitle=tr("图鉴解锁条件","Unlock requirements")
    model.detail=model.emptyText
    local graph=speciesGraph.build(db)
    local stock,byUid={},{}
    for _,m in ipairs(raw.monsters or {}) do
        stock[m.kind]=(stock[m.kind] or 0)+1
        if m.id then byUid[m.id]=speciesName(db,m.kind) end
    end
    model.actions[#model.actions+1]={id="search",label=tr("重新搜索","Search again")}
    if #achieved>0 then
        model.actions[#model.actions+1]={id="wantedDone",label=tr("已达成 (%d)","Completed (%d)"):format(#achieved)}
    end
    for id,species in pairs(db.species) do
        if M.allowed(raw,db,id) then
            local grade=search.grade(species.rank)
            local action=selected[id] and {id="removeWanted",label=tr("移除目标","Remove goal")} or
                {id="addWanted",label=tr("加入目标","Add goal"),disabled=count>=8}
            local row={id=id,label=species.name,grade=grade,rank=grades[grade],facets={selected=selected[id]},
                cells={{text=grades[grade]}},actions={action}}
            local plan=selected[id] and lastRoute and lastRoute.goals[id]
            row.heading=row.label
            row.sections=sections(db,graph,id,selected[id],plan,selectedRows or (lastRoute and lastRoute.rows),
                stock,byUid)
            model.rows[#model.rows+1]=row
        end
    end
    sortSpecies(model.rows)
    return model
end

function M.completedModel(ids,db)
    local model={screen="wantedDone",title=tr("已达成的怪物目标","Completed monster goals"),rows={},
        description=tr("这些怪物已登记图鉴。移除目标可腾出名额，保留时也会停止规划这条路线。","These entries are unlocked. Remove a goal to free a slot, or keep it. Its route is already inactive."),
        actions={{id="continueWanted",label=tr("继续搜索","Continue search")}}}
    for _,id in ipairs(ids) do
        local species=db.species[id]
        if speciesGraph.canPlan(db,id) then model.rows[#model.rows+1]={id=id,label=species.name,rank=grades[search.grade(species.rank)],
            actions={{id="removeWanted",label=tr("移除目标","Remove goal")}}} end
    end
    return model
end
return M
