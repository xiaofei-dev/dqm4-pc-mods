local locale=require("synth_locale")
local tr=locale.t
local M={}
local names=require("local_names").skills
local parents=require("parent_policy")
local lineage=require("skill_lineage")

local statOrder={HP=1,MP=2,["攻击力"]=3,["防御力"]=4,["敏捷"]=5,["智力"]=6}
local function narrow(s)
    return (s:gsub(utf8.charpattern,function(char)
        local c=utf8.codepoint(char)
        if c>=0xff01 and c<=0xff5e then return string.char(c-0xfee0) end
        return char
    end))
end

local function booster(name)
    local stat,tier=name:match("^(.-)提升(%d+)$")
    if stat and statOrder[stat] then return statOrder[stat],stat,tonumber(tier) end
end

local function series(tree)
    -- Prefer the verified catalog spelling when the active locale uses an alias.
    local name=narrow(names[narrow(tostring(tree.id))] or tree.name):gsub("%s+","")
    local group,stat,tier=booster(name)
    if group then return group,stat,tier end
    local element=name:match("^(.-)之心$")
    if element then return 7,element,1 end
    element=name:match("^(.-)之精髓$")
    if element then return 7,element,2 end
    local sortName=tree.name or tree.label
    return 8,sortName and narrow(sortName):lower() or name,0
end

local boosterTiers={I=1,II=2,III=3,IV=4}
function M.boosterAlias(name,id)
    -- Identify the tier from the catalogue, even if a translated title
    -- uses a different word order or Roman numerals. Keep HP4 / MP4
    -- available alongside the game's own short stat names (PV4, LP4…).
    local group,stat,n=booster(names[id] or names[narrow(tostring(id))] or narrow(name))
    if group then
        local localStat=require("build_peak_text")()[1][group]
        local base=narrow(name):match("^(.-)%s+[IV]+$")
        local aliases=localStat..n.." "..localStat.." "..n
        if stat~=localStat then aliases=aliases.." "..stat..n.." "..stat.." "..n end
        return base and aliases.." "..base.." "..n or aliases
    end
    -- Some runtime entries have no corresponding catalogue ID.
    local title,rank=name:match("^(.-)%s+[Bb]ooster%s+([IV]+)$")
    local tier=boosterTiers[rank]
    return tier and (title..tier.." "..title.." "..tier.." "..title.." Booster "..tier) or ""
end

-- Use the same family and tier order wherever a list of skills is shown.
-- Index binary recipes once per catalog, without expanding the route tree.
function M.fusions(index)
    local recipes=index and index.recipes or {}
    local out={}
    for _,outputs in pairs(recipes.special or {}) do
        for _,id in ipairs(outputs) do out[id]=true end
    end
    for id,groups in pairs(recipes.groups or {}) do
        if #groups==2 then
            for _,a in ipairs(groups[1]) do
                for _,b in ipairs(groups[2]) do if a~=b then out[id]=true; break end end
                if out[id] then break end
            end
        end
    end
    return out
end

function M.sortBySeries(rows)
    for _,row in ipairs(rows) do
        if not row.group then row.group,row.family,row.tier=series(row) end
    end
    table.sort(rows,function(a,b)
        if a.group~=b.group then return a.group<b.group end
        if a.family~=b.family then return a.family<b.family end
        if a.tier~=b.tier then return a.tier<b.tier end
        return tostring(a.id)<tostring(b.id)
    end)
end

local function customMinimum(stage)
    if stage.custom or stage.quota~=stage.suggested then
        return (tr("手动设置 %d 份","Custom minimum: %d")):format(stage.quota)
    end
end

local function recommendation(stage)
    local info=stage.info
    local lines={stage.label.."  ×"..stage.suggested}
    local modes,total={},0
    for _,pair in ipairs({{"pve","PvE"},{"pvp","PvP"},{"coop",tr("共斗","Co-op")}}) do
        local copies=info.team and info.team[pair[1]]
        if copies and copies>0 then
            modes[#modes+1]=pair[2].." ×"..copies
            total=total+copies
        end
    end
    if info.coopRare then
        lines[#lines+1]=tr("共斗稀有或衍生技能","Rare or evolved co-op talent")
    elseif info.fallback then
        lines[#lines+1]=tr("保留最后一份，供其他配法使用。","Keep the last copy for other builds.")
    elseif total==0 then
        lines[#lines+1]=info.unique and tr("专属技能","Signature talent")
            or (info.evolved and tr("进阶技能","Evolved talent") or tr("备用配法","Alternative build"))
    end
    if total>0 then lines[#lines+1]=table.concat(modes,"  ·  ") end
    if total>0 and not info.coopRare and stage.suggested>total then
        lines[#lines+1]=tr("额外培养备用","Extra training copies").." ×"..(stage.suggested-total)
    end
    return table.concat(lines,"\n")
end

function M.buildReserveHelp()
    return tr("毕业制作可动用技能预留，包括在线共斗技能及其衍生技能的最后一份。按 F9 核对具体技能。",
        "Builds can use reserves, even the last copy of an online co-op talent or its evolution. Press F9 to see which talents you would lose.")
end

local function finishRow(row,chain,paused)
    local keep
    local custom=customMinimum(row)
    if paused then
        keep=custom and (custom.."\n"..tr("预留已暂停。","Reserves are paused."))
            or (tr("已设置 %d 份，当前暂停生效。","Minimum set to %d. Reserves are paused.")):format(row.quota)
    elseif row.quota==0 then keep=custom or tr("未设置最低份数。","No minimum set.")
    elseif row.info and row.info.coopRare and row.held<=row.quota then
        keep=tr("现有 %d 份，普通配对全部保留。","Owned: %d. Regular pairs protect all copies."):format(row.held)
    elseif row.held<row.quota then keep=(tr("现有 %d 份，还差 %d 份。","Owned: %d. Still needed: %d.")):format(row.held,row.quota-row.held)
    elseif row.held==row.quota then keep=(tr("现有 %d 份，刚好达到下限。","Owned: %d, exactly the minimum.")):format(row.held)
    else keep=(tr("现有 %d 份，超出下限 %d 份。","Owned: %d. Available above the minimum: %d.")):format(row.held,row.held-row.quota) end
    if custom and row.quota>0 and not paused then keep=custom.."\n"..keep end
    if row.info and row.info.coopRare and row.quota>0 and not paused then
        keep=keep.."\n"..tr("若无法保住预留份数，X 级路线也会跳过该配对。","Even X routes skip a pair if it would cost a protected copy.")
    end
    if row.info and row.info.coopRare then keep=keep.."\n"..M.buildReserveHelp() end
    row.sections={{label=row.shared and tr("全线最低份数","Minimum across tiers") or tr("本阶预留","Minimum for this tier"),text=keep}}
    row.memberIds={}
    local aliases,stages,reasons={},{},{}
    local source
    for _,stage in ipairs(chain) do
        if row.facets then
            row.memberIds[#row.memberIds+1]=stage.id
            aliases[#aliases+1]=stage.label.." "..stage.id.." "..(names[narrow(stage.id)] or "").." "..M.boosterAlias(stage.label,stage.id)
            if stage.group<7 then aliases[#aliases+1]=stage.family..stage.tier end
            row.facets.owned=row.facets.owned or stage.held>0
            row.facets.reserved=row.facets.reserved or stage.quota>0
        end
        local summary=(tr("%s　持有 %d","%s   Owned: %d")):format(stage.label,stage.stageHeld)
        local override=not row.shared and stage~=row and customMinimum(stage)
        if override then summary=summary.."  ·  "..override
        elseif not row.shared and stage.quota>0 then summary=summary..(tr("　预留 %d","   Reserved: %d")):format(stage.quota) end
        stages[#stages+1]=summary
        if stage.info and not row.shared then reasons[#reasons+1]=recommendation(stage) end
        if row.shared and stage.info and stage.info.team and stage.stageSuggestion==row.suggested then source=stage end
        if row.detailActions and not row.shared and stage~=row and (stage.quota>0 or stage.suggested>0) then
            row.detailActions[#row.detailActions+1]={id="editQuota",targetId=stage.id,label=tr("调整","Edit ")..stage.label..tr("预留"," reserve")}
        end
    end
    row.keywords=table.concat(aliases," ")
    if #chain>1 then
        row.sections[#row.sections+1]={label=tr("升级顺序与库存","Evolution line and stock"),text=table.concat(stages,"\n")}
        if row.shared then
            reasons[1]=tr("推荐全线预留 %d 份。各阶合并计算，升级不消耗预留。填 0 取消。","Suggested minimum across all tiers: %d. Upgrades keep the same copy. Set 0 to remove the minimum."):format(row.suggested)
            if source then reasons[2]=recommendation(source) end
        elseif row.quota>row.held then
            row.sections[#row.sections+1]={label=tr("低阶材料","Lower-tier ingredients"),text=paused and tr("预留已暂停。","Reserves are paused.") or
                tr("按最高阶缺口保护可用的低阶材料，允许继续向上升级。","If the final tier is below its target, usable lower tiers are protected and can still evolve.")}
        end
    end
    if #reasons>0 then
        row.sections[#row.sections+1]={label=tr("推荐预留依据","Suggested reserves"),text=table.concat(reasons,"\n")}
    end
end

function M.list(items,raw,policy,index,inlineStock)
    local held=inlineStock or parents.stock(raw.monsters)
    local quotas=policy.configuredThresholds or policy.thresholds or {}
    local paused=policy.quotasPaused
    local t={title=tr("技能预留","Talent reserves"),queryable=true,skillCostFilter=true,rows={},reservesPaused=paused,
        searchHint=tr("搜索技能或系列，如「智力」或「HP4」","Find a talent or line, e.g. Wisdom or HP4"),
        facets={{id="all",label=tr("全部","All")},{id="owned",label=tr("已持有","Owned")},
            {id="missing",label=tr("未持有","Missing")},{id="fusion",label=tr("双材料","Fusion")}},
        actions={{id="toggleQuotas",label=paused and tr("启用技能预留","Enable reserves") or tr("暂停技能预留","Pause talent reserves")}}}
    local byId={}
    for _,tree in ipairs(items) do
        if not tree.id then goto continue end
        local shared=policy.families and policy.families[tree.id]~=nil
        local n,quota=shared and parents.poolCount(held,policy,tree.id) or held[tree.id] or 0,quotas[tree.id] or 0
        local row={id=tree.id,label=tree.name,held=n,stageHeld=held[tree.id] or 0,shared=shared,quota=quota,
            suggested=policy.suggested and policy.suggested[tree.id] or 0,
            stageSuggestion=policy.stageSuggestions and policy.stageSuggestions[tree.id],
            custom=policy.custom and policy.custom[tree.id]~=nil,
            info=policy.reserveDetails and policy.reserveDetails[tree.id]}
        if not inlineStock then
            row.group,row.family,row.tier=series(tree)
            row.pageGroup=row.group<8 and (row.group.."/"..row.family) or nil
            row.heading,row.cap=tree.name,index and index.caps and index.caps[tree.id]
            row.cells={{text=tostring(n),role=n>0 and "title" or "hint"},
                {text=tostring(quota),role=quota>0 and not paused and "ok" or "hint"}}
            row.facets={}
            row.detailActions={{id="editQuota",label=tr("调整预留份数","Edit minimum")}}
        end
        byId[tree.id]=row
        ::continue::
    end
    -- The reserve list shows each tier separately. Resolve the shared minimum
    -- from the same native family as the writer, and only format the visible
    -- card. In particular, a missing final tier is never "owned" by proxy.
    if inlineStock then
        function t.minimum(id) return byId[parents.key(policy,id)] end
        function t.details(id)
            local row=t.minimum(id)
            if not row then return {} end
            if not row.sections then
                local chain={}
                for _,member in ipairs(policy.families and policy.families[row.id] or {row.id}) do
                    if byId[member] then chain[#chain+1]=byId[member] end
                end
                finishRow(row,chain,paused)
            end
            return row.sections
        end
        return t
    end
    t.screen,t.pageSize="quotas",8
    t.columns={{label=tr("技能树","Talent")},{label=tr("持有","Owned"),width=56},{label=tr("预留","Minimum"),width=56}}
    t.description=paused and tr("全部技能预留已暂停。下表保留你的设置，当前按原优先级配对。","Reserves are paused. Your settings are saved and normal pairing priorities apply.") or
        (next(quotas) and tr("单线升级的各阶合计持有和预留，双材料技能单独计算。","Linear upgrades share one stock count and minimum. Fusion talents count separately.") or
        tr("所有预留均为 0，当前按原优先级配对。","All reserves are zero. Normal pairing priorities apply."))
    local fusion=M.fusions(index)
    local chains=index and index.lineage or lineage.build(byId,index and index.recipes or {})
    for id,row in pairs(byId) do
        if not byId[chains.after[id]] then
            local chain={row}
            local previous=chains.before[id]
            while byId[previous] do
                table.insert(chain,1,byId[previous])
                previous=chains.before[previous]
            end
            finishRow(row,chain,paused)
            row.facets.missing=row.held==0
            for _,stage in ipairs(chain) do if fusion[stage.id] then row.facets.fusion=true end end
            t.rows[#t.rows+1]=row
        end
    end
    M.sortBySeries(t.rows)
    return t
end

function M.editor(id,name,n,defaultN,paused,coopRare,shared)
    local suggestion=shared and tr("推荐全线预留 %d 份。各阶合并计算，升级不消耗预留。填 0 取消。","Suggested minimum across all tiers: %d. Upgrades keep the same copy. Set 0 to remove the minimum.")
        or tr("推荐预留 %d 份。填 0 取消此技能的预留。","Suggested minimum: %d. Set 0 to remove this minimum.")
    return {screen="quota-"..id,title=name,
        description=(paused and tr("预留已暂停。以下设置会在启用后生效。","Reserves are paused. This setting takes effect when you enable them. ") or "")..
            suggestion:format(defaultN)..(coopRare and "  "..M.buildReserveHelp() or ""),
        fields={{id="copies",label=shared and tr("全线最低份数","Minimum across tiers") or tr("本阶最低份数","Minimum copies"),type="number",value=n,min=0,max=99}},
        actions={{id="applyQuota",label=tr("保存预留","Save minimum")},{id="defaultQuota",label=tr("恢复推荐值","Use suggested")},
            {id="quotas",label=tr("返回技能列表","Back to talents"),back=true,discardEdits=true}}}
end
return M
