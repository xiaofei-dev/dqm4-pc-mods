local tr=require("synth_locale").t
local priorities=require("synthesis_priorities")
local M={}

function M.xReserveHelp()
    return tr("首次登记 X 级目标前，路线各步都可能用掉普通技能的最后一份。共斗稀有及衍生技能仍按已启用的预留份数保护。","Until you register a selected X goal, any step can use the last copy of an ordinary talent. Active minimums still protect rare co-op talents and their evolutions.")
end

-- Describe the active goals for this roster, not saved goals from another
-- roster or a route that has already unlocked its Monsterpedia entry.
function M.goalSummary(raw,db,wantedSpecies)
    local names={}
    local registered=raw and raw.registered or {}
    local graph=require("species_route_graph")
    local goals=graph.goals(db,wantedSpecies,registered)
    local automatic=graph.xGoals(db,goals,registered)
    local reserves=tr("想补齐缺少的份数，请选择具体技能目标。","Select a talent goal to breed missing copies.")
    for _,id in ipairs(goals) do
        local rank=graph.grade(db.species[id].rank)
        names[#names+1]=("GFEDCBASX"):sub(rank,rank).." · "..(db.species[id].name or id)
    end
    local list=table.concat(names," / ")
    if next(automatic) then
        return list.."\n"..tr("先安排未解锁的 X 级目标，再安排其他图鉴目标。剩余亲本参与清理。","Unregistered X goals go first, then other Monsterpedia goals. Cleanup uses the remaining parents."),
            M.xReserveHelp().."  "..reserves
    end
    local status=names[1] and list or
        tr("当前没有定向目标。普通配对按原有优先级顺带解锁新图鉴。","No selected goals. Ordinary pairs can unlock new entries according to your priorities.")
    return status,reserves
end

function M.plusCheckboxHelp()
    return tr("最高强化设为 +99 时可勾选，让 +100 亲本参与合成。调低上限会自动取消勾选。","At +99, check this box to allow +100 parents. Lowering the limit clears the checkbox.")
end

function M.plusHelp()
    return tr("两只亲本的强化都要在上限以内。填 0 只选 +0 的怪物。","Both parents must be at or below this value. Use 0 for +0 monsters only.")
end

function M.routeLimitsHelp()
    return tr("图鉴路线忽略强化上限和技能点差，仍须满足最低等级。普通配对不变。","Monsterpedia routes ignore the enhancement cap and SP gap. The minimum level still applies. Ordinary pairs keep your filters.")
end

function M.options()
    return {
        discovery={label=tr("新图鉴","New species"),help=tr("每个首次登记的种族只计一次。","Count each new Monsterpedia entry once.")},
        enhancement={label=tr("强化等级","Enhancement"),help=tr("先减少强化倒退，再减少超出子代评级上限的强化值。","Minimize lost enhancement first, then waste above the offspring’s rank cap.")},
        diversity={label=tr("子代多样性","Offspring variety"),help=tr("优先增加不同的子代种族，减少同种重复。","Favor distinct offspring species and fewer repeats.")},
        talents={label=tr("技能匹配","Talent matching"),help=tr("优先增加毕业树、补齐技能，再比较合并和进化。","Favor endgame talents, missing trees, fusions and evolutions.")},
        rank={label=tr("子代评级","Offspring rank"),help=tr("先比较最高评级的子代数量，再比较下一档。","Compare offspring counts at the highest rank first, then at each lower rank.")},
    }
end

function M.summary(order)
    local names,options={},M.options()
    for i,id in ipairs(priorities.normalize(order)) do names[i]=options[id].label end
    return table.concat(names," → ")
end

function M.adjust(state,action,id)
    local order=state.priorityOrder
    if not order then return false end
    local i=state.priorityCursor or 1
    if id then
        for n,key in ipairs(order) do if key==id then i=n; break end end
    end
    if action=="reset" then
        state.priorityOrder,i=priorities.normalize(),1
    elseif action=="up" or action=="down" then
        i=math.max(1,math.min(#order,i+(action=="up" and -1 or 1)))
    elseif action=="raise" or action=="lower" then
        local dest=math.max(1,math.min(#order,i+(action=="raise" and -1 or 1)))
        order[i],order[dest]=order[dest],order[i]
        i=dest
    elseif action~="select" then return false end
    state.priorityCursor=i
    return true
end

function M.keys()
    return tr("PgUp / PgDn 选择 · Insert 上移 · End 下移 · Home 恢复默认 · F6 重新搜索","PgUp / PgDn select · Insert move up · End move down · Home reset · F6 Search again")
end

return M
