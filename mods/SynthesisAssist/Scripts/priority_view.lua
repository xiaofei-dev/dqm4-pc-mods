local tr=require("synth_locale").t
local priorities=require("synthesis_priorities")
local M={}

function M.plusProtectionHelp()
    return tr("默认开启。要让强化 +100 的怪物参与合成，请关闭此项并将最高强化设为 100。","On by default. Excludes +100 parents. To use them, turn this off and set Max plus value to 100.")
end

function M.plusHelp()
    return tr("两只亲本的强化都要在上限以内。填 0 只选 +0 的怪物。","Both parents must be at or below this value. Use 0 for +0 monsters only.")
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
