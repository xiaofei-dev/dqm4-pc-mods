local locale=require("synth_locale")
local tr=locale.t
local priorityView=require("priority_view")
local parentPolicy=require("parent_policy")
local M = {}
local grade = {"G","F","E","D","C","B","A","S","X"}

local function name(row,id)
    return row and row.name ~= "" and row.name or id
end

local function parent(m,db)
    local species = name(db.species[m.kind],m.kind)
    local label = locale.monsterName(m,species)
    return (tr("%s　%d级 +%d（个体编号 %s）","%s   Lv. %d  +%d (ID %s)")):format(label,m.level,m.plus,m.id)
end

local function appendDetails(lines,search,r,flags)
    local names = {}
    local points = search.inherited[r.a] or {}
    local tags={}
    for _,id in ipairs(r.graduates or {}) do tags[id]=tr("毕业","Endgame") end
    for _,id in ipairs(r.upgrades or {}) do tags[id]=tags[id] and tr("升至毕业","Evolves to endgame") or tr("进化","Evolution") end
    for _,id in ipairs(r.combinations or {}) do tags[id]=tr("双材料合成","Two-talent fusion") end
    for j,id in ipairs(r.skills) do
        local value=r.skillPoints and r.skillPoints[j] or points[id]
        names[#names+1]=name(search.db.skills[id],id)..(value and ("("..value..")") or "")..
            (tags[id] and (tr("〔"," [")..tags[id]..tr("〕","]")) or "")
    end
    lines[#lines+1] = (tr("　→ %s  [%s]%s　｜　%s","  → %s [%s]%s  |  %s")):format(r.name,grade[r.rank],flags,table.concat(names,tr("、",", ")))
    if (r.spend or 0)>0 then
        local changes={}
        for n,id in ipairs({r.a,r.b}) do
            for _,sk in ipairs(r.allocation[id].skills) do
                if sk.add>0 then
                    changes[#changes+1]=(tr("亲%d %s +%d","P%d %s +%d")):format(n,name(search.db.skills[sk.id],sk.id),sk.add)
                end
            end
        end
        local carry=r.progressSkill and (tr("　下代 ","   Next generation: ")..name(search.db.skills[r.progressSkill],r.progressSkill)..
            tr(" 多继承 "," inherits an extra ")..r.progressGain..tr(" 点"," SP")) or ""
        lines[#lines+1]=tr("　投点　","  Spend: ")..table.concat(changes,tr("、",", "))..carry
    end
end

function M.make(search, rows, canConfirm, selection,goal)
    local modeNames={all=tr("全部","All"),upgrades=tr("本代进化","Evolutions"),graduates=tr("新增毕业树","New endgame talents"),manual=tr("手动勾选","Custom selection")}
    local pages,newKinds = {},{}
    local known=require("synthesis_priorities").known(search.raw,search.input and search.input.previousBirths) or {}
    local display=selection and selection.base or rows
    local cost, upgrades, graduates, combinations, copies = 0,0,0,0,{}
    for _,r in ipairs(rows) do
        if not known[r.species] then newKinds[r.a]=true; known[r.species]=true end
        cost,upgrades=cost+(r.spend or 0),upgrades+#(r.upgrades or {})
        combinations=combinations+#(r.combinations or {})
        for _,id in ipairs(r.graduates or {}) do
            if not copies[id] then copies[id],graduates=true,graduates+1 end
        end
    end
    local pageCount = math.max(1,(#display+2)//3)
    for p=1,pageCount do
        local lines = {(tr("合成搜索　｜　合格亲本 %d 只　配成 %d 对","Synthesis search  |  Eligible parents: %d   Pairs: %d")):format(#search.eligible,#rows)}
        if selection then
            lines[1]=(tr("合成搜索　｜　%s　｜　已勾选 %d / %d 对","Synthesis search  |  %s  |  Selected: %d / %d")):format(modeNames[selection.mode],#rows,#display)
        end
        if search.reused then lines[1]=lines[1].."   ·   "..tr("已沿用上次扫描","Previous scan reused") end
        if p==1 then lines[#lines+1]=priorityView.summary(search.priorities).."   "..tr("F3 配对规则","F3  Pairing rules") end
        if p==1 then
            local paused=require("rare_route_status").summary(search)
            if paused~="" then lines[#lines+1]=paused end
        end
        if goal then
            local id=goal.target or (search.goal and search.goal.target)
            local label=id and name(search.db.skills[id],id) or tr("目标技能","Target talent")
            lines[#lines+1]=(tr("目标　%s　%d → %d 份　需要 %d 份","Target: %s   Owned: %d → %d   Goal: %d")):format(label,goal.before,goal.after,goal.wanted)
        end
        lines[#lines+1]=(tr("本次计划用 %d 点，升出 %d 条树（含双材料 %d 条），子代保有 %d 种毕业树","Planned SP: %d. Evolutions: %d, including %d two-talent fusions. Distinct endgame talents kept: %d.")):format(cost,upgrades,combinations,graduates)
        if (search.withheld or 0)>0 then
            lines[#lines+1]=(tr("核对毕业树和技能预留后，暂缓 %d 对","Pairs held back to protect endgame talents and reserves: %d.")):format(search.withheld)
        end
        for i=(p-1)*3+1,math.min(p*3,#display) do
            local baseline=display[i]
            local r=selection and selection.byParent[baseline.a] or baseline
            local prefix=i..". "
            local checked=not selection or selection.byParent[baseline.a]~=nil
            if selection then
                local box=checked and tr("已选","Selected") or tr("已排除","Excluded")
                prefix=(selection.cursor==i and "> " or tr("　","  "))..box.." "..prefix
            end
            lines[#lines+1]=prefix..parent(search.byId[r.a],search.db).." × "..parent(search.byId[r.b],search.db)
            if checked then
                local flags=newKinds[r.a] and tr("　新图鉴"," · New species") or ""
                appendDetails(lines,search,r,flags)
            else
                local reason=selection.held[baseline.a] and tr("暂缓以保留毕业树","Held to keep endgame talents") or tr("未勾选","Excluded")
                lines[#lines+1]=(tr("　%s　｜　%s [%s]","  %s  |  %s [%s]")):format(reason,baseline.name,grade[baseline.rank])
            end
        end
        if #display==0 and (search.withheld or 0)==0 then
            local policy=search.policy or {}
            local empty=(tr("当前条件下无可用配对。最低 %d 级，强化上限 +%d，%s。","No pairs meet the current settings. Minimum level: %d. Maximum plus value: +%d. %s.")):format(
                policy.minLevel or 10,parentPolicy.effectiveMax(policy),policy.onlyTwoSkills and tr("仅两条技能树","Exactly two talent trees") or tr("允许一至三条技能树","One to three talent trees"))
            if goal then
                empty=goal.before>=goal.wanted and tr("目标份数已齐。","Target reached.") or tr("本代没有能推进目标的配对。按 F2 查看材料和点数。","No pairs advance the target this generation. Press F2 to see ingredients and SP.")
            end
            lines[#lines+1]=empty
        end
        if not search.rankUpKnown then lines[#lines+1] = tr("技能按整批保留。进化优先级尚未核实。","Talent retention is planned for the whole batch. Evolution priorities are unverified.") end
        if selection then
            lines[#lines+1]=tr("PgUp/PgDn 选行　Insert 勾选　End 筛选　Home 目标","PgUp/PgDn: select   Insert: toggle   End: filter   Home: goals")
        end
        local confirm = canConfirm and #rows>0 and tr("\nF9 核对所选配对","\nF9  Review selected pairs") or ""
        lines[#lines+1] = (tr("第 %d/%d 页　F7 翻页　F8 收起%s","Page %d/%d   F7: next page   F8: close%s")):format(p,pageCount,confirm)
        pages[#pages+1] = table.concat(lines,"\n")
    end
    return pages
end

-- The text-only fallback has no scrollbar. Keep each page short enough to
-- read at 720p, and repeat the category so a continued page is unambiguous.
function M.batchReview(action)
    local content={}
    local function section(title,entries,loss)
        for start=1,#entries,8 do
            local lines={title}
            for i=start,math.min(start+7,#entries) do
                local item=entries[i]
                local stock=loss~=nil and locale.reviewStock(item.stockAfter,loss)
                lines[#lines+1]=(tr("%s　×%d","%s  ×%d")):format(item.name,item.count)
                    ..(stock and "  ·  "..stock or "")..(item.new and tr("　新图鉴","   New entry") or "")
            end
            content[#content+1]=table.concat(lines,"\n")
        end
    end
    section(tr("减少","Losses"),action.skillChanges.decreases,true)
    section(tr("新增","Gains"),action.skillChanges.increases,false)
    if #content==0 then content[1]=tr("整批合成后，各技能树的持有份数均无变化。","The number of copies of every talent stays the same.") end
    if action.offspring then section(tr("子代种族明细","Offspring by species"),action.offspring.kinds) end
    for i,body in ipairs(content) do
        local navigation=#content>1 and (tr("第 %d/%d 页　F7 翻页　","Page %d/%d   F7: next page   ")):format(i,#content) or ""
        content[i]=table.concat({action.confirmTitle,action.confirmText,body,
            navigation..tr("Enter 确认并开始合成　F8 返回预览","Enter: start synthesis   F8: back to preview")},"\n")
    end
    return content
end

return M
