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

-- needs counts open slots in the chosen branch, including spare copies
-- already in the paddock but excluded by the rules. Only the difference
-- is a shortage. A search limit or unnamed family slot is not a count.
local function namedNeeds(db,plan)
    local missing,held={},{}
    local function tally(id,need)
        local species=db and db.species and db.species[id]
        if not (species and species.name and species.name~="" and type(need)=="number" and need>0) then return end
        local unavailable=(plan.unavailable or {})[id]
        local blocked=math.min(need,unavailable==true and need or unavailable or 0)
        if need>blocked then missing[#missing+1]=species.name.." × "..(need-blocked) end
        if blocked>0 then held[#held+1]=species.name.." × "..blocked end
    end
    for id,count in pairs(plan.needs or {}) do tally(id,count) end
    if not next(plan.needs or {}) and not plan.unresolved then
        for _,item in ipairs(plan.recruit and plan.recruit.materials or {}) do tally(item.id,item.count) end
    end
    table.sort(missing)
    table.sort(held)
    return missing,held
end

local function shortageList(text)
    return tr("缺 %s","This route needs %s"):format(text)
end

local function reserveTalent(db,step)
    local conflict=step and step.reserveConflict
    local tree=conflict and db and db.skills and db.skills[conflict.id]
    if tree and tree.name and tree.name~="" then return tree.name,conflict end
end

local function waiting(db,plan)
    local owner=db and db.species and db.species[plan.waitingFor]
    return tr("先完成「%s」的练级任务，这条路线会一起合成。","Finish training for %s. The same route will also make this monster."):format(owner and owner.name or plan.waitingFor)
end

function M.message(db,plan,policy,showSupplyHint,guideShown)
    if plan and plan.waitingFor then return waiting(db,plan) end
    local shortage=not (plan and plan.blockedStep and plan.blockedStep.requiredSlots) and M.shortageMessage(db,plan)
    if shortage then return guideShown and "" or shortage end
    if not plan or not plan.manual then return end
    local reasons={}
    local flags=plan.blockers or {}
    local missing,held=namedNeeds(db,plan)
    if not guideShown and #missing>0 then reasons[#reasons+1]=shortageList(table.concat(missing," + ")) end
    if #held>0 then reasons[#reasons+1]=tr("已有但不可用","Owned but unavailable").." "..table.concat(held," + ") end
    local rules=flags.maxPlus or flags.maxed or flags.gap or flags.filter
    local constrained=flags.protected or flags.allocated or flags.locked or #held>0
    local nativeOnly=flags.native and not (guideShown or flags.training or flags.reserve or rules or constrained
        or flags.missing or #missing>0 or plan.gateTrainingById or flags.limited or plan.limited)
    local step=plan.blockedStep or {}
    local species=db and db.species or {}
    local a,b=species[step.a],species[step.b]
    if flags.training and not (rules or flags.reserve or constrained or step.requiredSlots or step.reserveConflict
        or plan.gateTrainingById) and next(plan.training or {}) then
        local names={}
        for kind in pairs(plan.training) do
            if species[kind] and species[kind].name then names[#names+1]=species[kind].name end
        end
        table.sort(names)
        if #names>0 then reasons[#reasons+1]=table.concat(names," / ") end
    elseif (rules or flags.reserve or nativeOnly or flags.training or (constrained and #held==0)) and a and b and a.name and b.name then
        reasons[#reasons+1]=a.name.." / "..b.name
    end
    local function add(key,text,value)
        if flags[key] then reasons[#reasons+1]=text..(value and (" ("..value..")") or "") end
    end
    add("maxPlus",tr("最高强化","Max plus value"),policy and policy.maxPlus)
    add("maxed",tr("未开启 +100 合成","+100 synthesis off"))
    add("gap",tr("最大技能点差","Max SP difference"),policy and policy.maxPointGap)
    if not plan.gateTrainingById or next(plan.training or {}) then
        add("training",plan.minLevel and tr("需练到 %d 级","Train to level %d"):format(plan.minLevel) or tr("最低亲本等级","Minimum parent level"))
    end
    if plan.gateTrainingById then
        local levels=showSupplyHint and M.gateLevels(db,plan.gateTraining)
        add("training",M.gateLabel(),levels and levels~="" and levels)
    end
    add("protected",tr("保护名单","Protected monsters"))
    add("locked",tr("已锁亲本","Locked parents"))
    add("allocated",tr("材料已预留给其他目标","Ingredients reserved for another goal"))
    if nativeOnly then add("native",tr("这对亲本未通过游戏校验","Pair failed the in-game check")) end
    if flags.reserve or step.requiredSlots or step.reserveConflict then
        local tab=require("reserve_controls").words()[1].." / "..require("reserve_controls").words()[5]
        local name,conflict=reserveTalent(db,step)
        local detail
        if name then
            detail=tr("两只都有「%s」。现有 %d 份，合成后最多剩 %d 份，需预留 %d 份。","Both have %s. You have %d copies. At most %d would remain, but you need %d."):format(name,conflict.stock,conflict.after,conflict.minimum)
        end
        if step.requiredSlots then
            local slots=tr("这对需传给子代 %d 条预留技能，最多只能传 3 条。","This pair needs to pass on %d reserved talents, but offspring can inherit only 3."):format(step.requiredSlots)
            local names={}
            for _,id in ipairs(step.requiredSkills or {}) do
                local skill=db and db.skills and db.skills[id]
                if skill and skill.name and skill.name~="" then names[#names+1]=skill.name end
            end
            if #names==step.requiredSlots then slots=slots.." "..table.concat(names," / ") end
            detail=detail and detail.." "..slots or slots
        end
        if detail then
            reasons[#reasons+1]=detail.." "..tr("换亲本，或检查「%s」。","Try different parents or check %s."):format(tab)
        else
            -- A failed native preview alone cannot identify a lost talent.
            reasons[#reasons+1]=tr("这对可能保不住预留技能。换亲本，或到「%s」核对份数。","This pair may leave too few talent copies. Try different parents or check the counts under %s."):format(tab)
        end
    elseif rules then
        local tab=tr("配对规则","Pairing rules").." / "..tr("亲本筛选","Parent filters")
        reasons[#reasons+1]=tr("换亲本，或检查「%s」。","Try different parents or check %s."):format(tab)
    elseif (constrained and not guideShown) or nativeOnly then
        reasons[#reasons+1]=tr("换用其他亲本后重新扫描。","Try different parents and rescan.")
    end
    local warning=M.limitMessage(db,plan)
    if warning then reasons[#reasons+1]=warning end
    if not guideShown then
        if plan.recruit and plan.recruit.targetMissing then
            reasons[#reasons+1]=tr("以当前牧场的怪物为起点，已知配方无法合出这个目标。","No known recipe chain can reach this goal from your current roster.")
        elseif #reasons==0 then
            reasons[1]=tr("尚未找到完整路线。","No complete route found yet.")
        end
    end
    return table.concat(reasons," · ")
end

function M.targets(search)
    local policy=search.policy or (search.input and search.input.parentContext and search.input.parentContext.policy) or {}
    if policy.wantedEnabled==false or policy.onlyTwoSkills then return {} end
    local registered=search.raw and search.raw.registered or {}
    local current,targets={},{}
    for _,id in ipairs(policy.wantedSpecies or search.wanted or {}) do current[id]=true end
    for _,id in ipairs(search.wanted or policy.wantedSpecies or {}) do
        if current[id] and not registered[id] then targets[#targets+1]=id end
    end
    return targets
end

-- One actionable line for the fixed-height goal card. The full report,
-- including all other constraints and blocked parents, stays in details.
function M.brief(plan,db)
    if not plan then return end
    if plan.waitingFor then return waiting(db,plan) end
    local slots=plan.blockedStep and plan.blockedStep.requiredSlots
    if slots and not reserveTalent(db,plan.blockedStep) then return tr("技能预留","Talent reserves").." · "..slots.." / 3" end
    local flags=plan.blockers or {}
    local f=plan.feasibility
    if f and f.impossible then
        local kind=db and db.species and db.species[f.shortageKind]
        if kind and kind.name and f.shortageHave and f.shortageNeed and f.shortageNeed>f.shortageHave then
            return shortageList(kind.name.." × "..(f.shortageNeed-f.shortageHave))
        end
        return tr("核对亲本","Check parents")
    end
    if not plan.manual and not plan.unresolved and not plan.stalled and not flags.limited then return end
    local missing,held=namedNeeds(db,plan)
    if missing[1] then return shortageList(missing[1]) end
    if held[1] then return tr("已有但不可用","Owned but unavailable").." "..held[1] end
    if flags.training and plan.minLevel and (not plan.gateTrainingById or next(plan.training or {})) then
        return tr("需练到 %d 级","Train to level %d"):format(plan.minLevel)
    end
    if flags.maxed then return tr("未开启 +100 合成","+100 synthesis off") end
    if flags.maxPlus then return tr("最高强化","Max plus value") end
    if flags.gap then return tr("最大技能点差","Max SP difference") end
    if flags.protected then return tr("保护名单","Protected monsters") end
    if flags.locked then return tr("已锁亲本","Locked parents") end
    if flags.reserve then
        local name=reserveTalent(db,plan.blockedStep)
        return tr("技能预留","Talent reserves")..(name and " · "..name or "")
    end
    if M.limitMessage(nil,plan) then return tr("路线未查完","Search incomplete") end
    if flags.allocated then return tr("材料已预留给其他目标","Ingredients reserved for another goal") end
    if flags.native or plan.stalled then return tr("核对亲本","Check parents") end
    if flags.missing or plan.unresolved or flags.filter then return tr("核对亲本","Check parents") end
end

function M.summary(search,reviewRows,entries,guideShownByGoal)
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
        local guideShown=guideShownByGoal and guideShownByGoal[id]
        if plan and plan.feasibility and plan.feasibility.impossible then
            if not reviewRows and not guideShown then detail=M.shortageMessage(search.db,plan) end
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
            detail=M.message(search.db,plan,search.policy,true,guideShown)
            if detail=="" then detail=nil end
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
