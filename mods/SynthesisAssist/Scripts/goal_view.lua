local tr=require("synth_locale").t
local planner=require("goal_planner")
local reserves=require("reserve_view")
local priorityView=require("priority_view")
local M={cleanupId="@cleanup"}

local function chainText(names)
    local pattern=names[1]:match("%s+[IV]+$") and "^(.-)%s+([IV]+)$" or "^(.-)%s*(%d+)$"
    local base=names[1]:match(pattern)
    if base and base~="" then
        local tiers={}
        for i,n in ipairs(names) do
            local prefix,rank=n:match(pattern)
            if prefix~=base then return table.concat(names," → ") end
            tiers[i]=rank
        end
        return base.." "..table.concat(tiers," → ")
    end
    return table.concat(names," → ")
end

function M.build(picker,raw,db,index,current,report,order,wantedSpecies,policy)
    -- The picker can be opened before the first pairing scan. Bind a
    -- local copy so the displayed ingredients use the same build locks.
    if policy and next(policy.builds or {}) then
        local safety=require("parent_policy")
        policy=safety.copy(policy)
        if policy then safety.bindBuilds(policy,raw.monsters) end
    end
    local function name(id)
        return db.skills[id] and db.skills[id].name or id
    end
    local stock={}
    for _,monster in ipairs(raw.monsters) do
        local seen={}
        for _,skill in ipairs(monster.skills) do
            if not seen[skill.id] then
                stock[skill.id]=(stock[skill.id] or 0)+1
                seen[skill.id]=true
            end
        end
    end
    local mode=current and tr("定向培育","Target breeding") or tr("清理＋满足预留","Cleanup + reserves")
    local active=current and current.target or M.cleanupId
    local model={screen="goals",title=tr("合成目标","Synthesis goals"),rows={},queryable=true,skillCostFilter=true,pageSize=6,
        searchHint=tr("搜索目标技能，例如「智力」","Find a talent, e.g. Wisdom"),
        description=tr("选择技能可定向培育，先做成品，再补材料。预览只计算配对，执行时再确认。","Pick a talent to breed. The planner looks for a finished tree first, then for usable ingredients. You can review the pairs before synthesis."),
        metrics={{label=tr("当前方案","Mode"),value=mode},{label=tr("当前目标","Target"),value=current and name(active) or tr("不限技能","Any talent")},
            {label=tr("持有 / 目标","Owned / goal"),value=current and ((tr("%d / %d 份","%d / %d")):format(stock[active] or 0,current.copies)) or "—"}},
        fields={{id="copies",label=tr("目标总份数","Target copies"),type="number",value=picker.copies,min=1,max=99}},
        actions={{id="back",label=tr("返回预览","Back to preview")}},selectedId=picker.items[picker.cursor].id or M.cleanupId}
    if current then
        table.insert(model.actions,1,{id="browseCleanup",label=tr("查看清理方案","View paddock cleanup"),focusId=M.cleanupId,discardEdits=true})
    end
    model.facets=reserves.facets(false)
    local fusion=reserves.fusions(index)
    for _,item in ipairs(picker.items) do
        local id=item.id or M.cleanupId
        local title=item.id and item.name or tr("清理＋满足预留","Cleanup + reserves")
        local action=item.id and {id="target",label=tr("按此目标预览","Preview this goal")} or {id="cleanup",label=tr("预览清理方案","Preview cleanup"),discardEdits=true}
        local actions={action}
        if not item.id then
            actions[2]={id="wanted",label=tr("图鉴目标","Monsterpedia goals"),discardEdits=true}
        end
        model.rows[#model.rows+1]={id=id,label=title,held=stock[id] or 0,keywords=reserves.boosterAlias(title),
            facets=item.id and {owned=stock[id]~=nil,missing=not stock[id],fusion=fusion[id]} or {},
            displayLabel=title..(id==active and tr("　· 当前方案"," · Current plan") or ""),
            cap=index.caps and index.caps[id],heading=title,editCopies=item.id~=nil,detailActions=actions}
    end
    -- Expand only the viewed skill. The same native recipe evaluator is used
    -- for the breeding plan, including distinct ingredients in choice groups.
    local cache={}
    local function routes(id)
        if not cache[id] then cache[id]=index.recipes and planner.routes(index,id) or {} end
        return cache[id]
    end
    local function bestRecipe(choices)
        local best,missing
        for _,route in ipairs(choices) do
            local gap=0
            for _,id in ipairs(route) do if not stock[id] then gap=gap+1 end end
            if not best or gap<missing then best,missing=route,gap end
        end
        return best
    end
    local goalSummary,reserveSummary=priorityView.goalSummary(raw,db,wantedSpecies)
    function model.goalSections(row,copies)
        if row.id==M.cleanupId then return {
            {label=tr("图鉴目标","Monsterpedia goals"),text=goalSummary.."\n"..tr("优先让子代继承三项技能。按亲本技能数，先配 2＋2，再配 2＋3，最后配 3＋3。","Aim for three talents on the child. Pair parents by talent count in this order, 2 + 2, then 2 + 3, then 3 + 3.")},
            {label=tr("技能预留","Talent reserves"),text=reserveSummary},
            {label=tr("合成优先级","Synthesis priorities"),text=priorityView.summary(order)},
            {label=tr("排序规则","How priorities work"),text=tr("从上到下比较，上一项相同才比较下一项。","Compare from top to bottom. A tie moves to the next priority.")},
            {label=tr("配对范围","Eligible pairs"),text=tr("沿用亲本筛选。确认合成前，请核对所选配对和技能变化。","Parent filters apply. Check selected pairs and talent changes before confirming.")},
        } end
        local id=row.id
        local held=stock[id] or 0
        local quantity=tonumber(copies)
        local progress=(tr("现有 %d 份。","Owned: %d.")):format(held)
        if quantity and quantity%1==0 and quantity>=1 and quantity<=99 then
            progress=progress..(held>=quantity and tr("已达到目标份数。"," Target reached.") or (tr("还需 %d 份。"," Still needed: %d.")):format(quantity-held))
        end
        local sections={}
        local choices=routes(id)
        local best=bestRecipe(choices)
        local tip=require("scout_talents").detail(raw,db,id,math.tointeger(quantity or 1),policy)
        if tip then sections[#sections+1]=tip end
        if best then
            local parts={}
            for _,input in ipairs(best) do
                parts[#parts+1]=(tr("%s　%d 点 · 持有 %d 份","%s   %d SP · Owned: %d")):format(name(input),index.caps[input],stock[input] or 0)
            end
            local caption=#choices==1 and tr("所需材料","Required ingredients") or (tr("材料示例 · 共 %d 种配方","Example recipe · %d available")):format(#choices)
            sections[#sections+1]={label=caption,text=table.concat(parts,"\n")}
        elseif not tip then
            sections[#sections+1]={label=tr("取得方式","How to obtain"),text=tr("未查到技能进化配方。搜索时会检查可选子代是否自带这棵树。","No evolution recipe found. The search checks whether any offspring has this talent naturally.")}
        end
        sections[#sections+1]={label=tr("持有进度","Progress"),text=progress}
        if report and report.target==id then
            sections[#sections+1]={label=tr("当前所选配对","Selected pairs"),text=(tr("预计持有 %d → %d 份，原目标 %d 份。","Owned: %d → %d after synthesis. Goal: %d.")):format(report.before,report.after,report.wanted)}
        end
        if best then
            local path,seen={name(id)},{[id]=true}
            local chain=choices
            while #chain==1 and #chain[1]==1 and not seen[chain[1][1]] do
                local previous=chain[1][1]
                seen[previous]=true
                table.insert(path,1,name(previous))
                chain=routes(previous)
            end
            if #path>2 then sections[#sections+1]={label=tr("进化顺序","Evolution order"),text=chainText(path)} end
            sections[#sections+1]={label=tr("可用亲本","Eligible parents"),text=tr("持有数含受保护的怪物。预览会核对亲本条件、技能点及预留份数。","Owned counts include protected monsters. The preview checks eligibility, SP and reserve requirements.")}
        end
        return sections
    end
    return model
end
return M
