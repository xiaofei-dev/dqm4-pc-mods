local tr=require("synth_locale").t
local M={}

function M.gateLabel()
    return tr("强化门槛所需等级","Parent level for required enhancement")
end

function M.gateLevels(db,levels)
    local lines={}
    for id,level in pairs(levels or {}) do
        local species=db and db.species and db.species[id]
        if species and species.name then
            lines[#lines+1]=species.name.." · "..tr("需练到 %d 级","Train to level %d"):format(level)
        end
    end
    table.sort(lines)
    return table.concat(lines,"\n")
end

-- These bounds describe the entire roster. A shortfall in just one candidate
-- recipe is not enough to declare the goal impossible.
function M.shortageMessage(db,plan,detail)
    local f=plan and plan.feasibility
    if not (f and f.impossible) then return end
    local species=db and db.species and db.species[f.shortageKind]
    local specific
    if species and species.name and species.name~="" and f.shortageNeed and f.shortageHave and f.shortageNeed>f.shortageHave then
        specific=tr("「%s」至少需要 %d 只，牧场现有 %d 只。","%s · At least %d needed, %d in the paddock."):format(species.name,f.shortageNeed,f.shortageHave)
    end
    if (detail or not specific) and f.minimumParents and f.availableParents and f.minimumParents>f.availableParents then
        local total=tr("按现有种类，起步至少需要 %d 只怪物，牧场共有 %d 只。","With these species, you need at least %d starting monsters. You have %d."):format(f.minimumParents,f.availableParents)
        return specific and (specific.."\n"..total) or total
    end
    return specific or tr("以当前牧场的怪物为起点，已知配方无法合出这个目标。","No known recipe chain can reach this goal from your current roster.")
end

function M.forecast(plan,policy)
    local f=plan and plan.feasibility
    if not f or f.impossible or (plan.recruit and plan.recruit.targetMissing) or (policy and policy.wantedIgnoreLimits) then return end
    if f.minimumCap and f.configuredCap and f.forecastLevel and f.minimumCap>f.configuredCap then
        local note=tr("若子代练至 %d 级再合成，预计亲本强化上限至少需 +%d（当前 +%d）。","If offspring breed at level %d, the estimated minimum parent cap is +%d (currently +%d)."):format(f.forecastLevel,f.minimumCap,f.configuredCap)
        if f.latestTrainingLevel then
            note=note.." "..tr("子代尽量在最低亲本等级合成，当前估算别超过 %d 级。每批重扫，即使上限提高也别调高练级目标。","Breed offspring at the minimum eligible level when possible. Stay at or below the estimated limit of level %d. Rescan each batch. Keep the training goal low even if the limit rises."):format(f.latestTrainingLevel)
        end
        return note
    end
end

function M.limitMessage(db,plan)
    if plan.feasibility and plan.feasibility.impossible then return end
    local flags=plan.blockers or {}
    if not (plan.limited or flags.limited) or (plan.recruit and plan.recruit.targetMissing) then return end
    if not (plan.unresolved or (plan.missing or 0)>0 or flags.limited or flags.missing) then return end
    if plan.limitScope=="scan" then
        return tr("本轮扫描已达搜索上限，这个目标还有路线未查完。","The scan reached its search limit before checking all routes to this goal.")
    end
    if plan.limitScope=="branch" then
        local species=db and db.species and db.species[plan.limitIngredient]
        if species and species.name then
            return tr("合成「%s」的路线未查完，这个分支已达搜索上限。","The search for %s reached its branch limit. More routes may exist."):format(species.name)
        end
        return tr("这个目标的一条配方分支已达搜索上限，可能还有其他路线。","One recipe branch reached its search limit. Other routes to this goal may exist.")
    end
    return tr("本次搜索已达上限，可能还有其他路线。","Search limit reached. Other routes may exist.")
end

function M.message(db,plan,policy,showSupplyHint)
    local shortage=M.shortageMessage(db,plan)
    if shortage then return shortage end
    if not plan or not plan.manual then return end
    local reasons={}
    local flags=plan.blockers or {}
    local function add(key,text,value)
        if flags[key] then reasons[#reasons+1]=text..(value and (" ("..value..")") or "") end
    end
    add("maxPlus",tr("最高强化","Max plus value"),policy and policy.maxPlus)
    add("maxed",tr("未开启 +100 合成","+100 synthesis off"))
    add("gap",tr("最大技能点差","Max SP difference"),policy and policy.maxPointGap)
    if not plan.gateTrainingById or next(plan.training or {}) then
        add("training",tr("最低亲本等级","Minimum parent level"),plan.minLevel)
    end
    if plan.gateTrainingById then
        local levels=showSupplyHint and M.gateLevels(db,plan.gateTraining)
        add("training",M.gateLabel(),levels and levels~="" and levels)
    end
    add("protected",tr("保护名单","Protected monsters"))
    add("locked",tr("已锁材料","Locked parents"))
    add("reserve",tr("技能预留","Talent reserves"))
    add("filter",tr("亲本筛选","Parent filters"))
    local warning=M.limitMessage(db,plan)
    if plan.recruit and plan.recruit.targetMissing then
        reasons[#reasons+1]=tr("以当前牧场的怪物为起点，已知配方无法合出这个目标。","No known recipe chain can reach this goal from your current roster.")
    elseif not (warning and plan.unresolved) then
        add("missing",tr("所需材料不足","Missing ingredients"))
    end
    add("allocated",tr("材料已预留给其他目标","Ingredients reserved for another goal"))
    add("native",tr("所需配对暂不可用，已预留现有材料。","Required pairing unavailable. Current ingredients are reserved."))
    local material=plan.recruit and plan.recruit.materials[1]
    if warning and #reasons==0 and not plan.blockedStep and not material then return warning end
    if warning then reasons[#reasons+1]=warning end
    if #reasons==0 then reasons[1]=tr("尚未找到完整路线。","No complete route found yet.") end
    local function name(id)
        local species=db and db.species and db.species[id]
        return species and species.name
    end
    local step=plan.blockedStep or {}
    local a,b,out=name(step.a),name(step.b),name(step.out)
    if a and b and out then reasons[#reasons+1]=a.." × "..b.." → "..out end
    if showSupplyHint and material and name(material.id) then
        reasons[#reasons+1]=tr("当前路线缺 %s × %d，补充方案见目标详情。","This route needs %s × %d. See the goal details for alternatives."):format(name(material.id),material.count)
    end
    if material and (#material.options>0 or material.pedigree and #material.pedigree.missing>0) then
        return table.concat(reasons," · ").." — "..tr("补充亲本后重新扫描。","Scan again after adding parents.")
    end
    return table.concat(reasons," · ").." — "..tr("路线已暂停。手动完成受阻步骤或调整条件后，重新扫描。","Route paused. Complete the blocked step manually or change the conditions, then scan again.")
end

function M.targets(search)
    local policy=search.policy or (search.input and search.input.parentContext and search.input.parentContext.policy) or {}
    if policy.wantedEnabled==false or policy.onlyTwoSkills then return {} end
    if not search.wanted or not policy.wantedSpecies then return search.wanted or policy.wantedSpecies or {} end
    local current,targets={},{}
    for _,id in ipairs(policy.wantedSpecies) do current[id]=true end
    for _,id in ipairs(search.wanted) do
        if current[id] then targets[#targets+1]=id end
    end
    return targets
end

-- One actionable line for the fixed-height goal card. The full report,
-- including all other constraints and the blocked recipe, stays in details.
function M.brief(plan)
    if not plan then return end
    local flags=plan.blockers or {}
    if (plan.feasibility and plan.feasibility.impossible) or (plan.recruit and plan.recruit.targetMissing) then
        return tr("所需材料不足","Missing ingredients")
    end
    if not plan.manual and not plan.unresolved and not plan.stalled and not flags.limited then return end
    if flags.training and plan.minLevel and (not plan.gateTrainingById or next(plan.training or {})) then
        return tr("需练到 %d 级","Train to level %d"):format(plan.minLevel)
    end
    if flags.maxed then return tr("未开启 +100 合成","+100 synthesis off") end
    if flags.maxPlus then return tr("最高强化","Max plus value") end
    if flags.gap then return tr("最大技能点差","Max SP difference") end
    if flags.protected then return tr("保护名单","Protected monsters") end
    if flags.locked then return tr("已锁材料","Locked parents") end
    if flags.reserve then return tr("技能预留","Talent reserves") end
    if M.limitMessage(nil,plan) then return tr("路线未查完","Search incomplete") end
    if flags.missing then return tr("所需材料不足","Missing ingredients") end
    if flags.allocated then return tr("材料已预留给其他目标","Ingredients reserved for another goal") end
    if flags.native or plan.stalled then return tr("配对暂不可用","Pair unavailable") end
end

function M.summary(search,reviewRows,entries)
    if type(search.wantedRoute)~="table" or not search.wantedRoute.goals then return "" end
    local goals=search.wantedRoute.goals
    local selected,offspring={},{}
    for _,row in ipairs(reviewRows or search.wantedRoute.rows or {}) do
        if row.wantedTarget then
            selected[row.wantedTarget]=true
            if row.species then
                offspring[row.species]=true
                if row.wantedFinal then selected[row.species]=true end
            end
            for id in pairs(row.alsoTargets or {}) do selected[id]=true end
        end
    end
    local lines={}
    for _,id in ipairs(M.targets(search)) do
        local plan=goals[id]
        if offspring[id] or (search.raw and search.raw.registered and search.raw.registered[id]) then plan=nil end
        local detail
        if plan and plan.feasibility and plan.feasibility.impossible then
            if not reviewRows then detail=M.shortageMessage(search.db,plan) end
        elseif plan and not plan.manual then
            local relevant=not reviewRows or selected[id]
            for shared in pairs(plan.shared or {}) do
                if offspring[shared] then relevant=true end
            end
            if relevant and plan.gateTraining then
                local levels=M.gateLevels(search.db,plan.gateTraining)
                if levels~="" then detail=M.gateLabel().." · "..levels end
            end
            local warning=not reviewRows and M.limitMessage(search.db,plan)
            if warning then detail=detail and (detail.." · "..warning) or warning end
        elseif not reviewRows then
            detail=M.message(search.db,plan,search.policy,true)
        end
        local forecast=not reviewRows and M.forecast(plan,search.policy)
        if forecast then detail=detail and (detail.." · "..forecast) or forecast end
        if detail then
            local species=search.db.species[id]
            local name=species and species.name or id
            if entries then entries[#entries+1]={label=name,text=detail,role="warn",portraitKind=id} end
            lines[#lines+1]=name.." · "..detail
        end
    end
    return table.concat(lines,"\n")
end
return M
