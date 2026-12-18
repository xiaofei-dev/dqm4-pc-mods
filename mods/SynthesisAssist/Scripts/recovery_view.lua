-- A review of the last confirmation, never an execution plan. The search
-- re-reads both the journal and the paddock before building a fresh preview.
local locale=require("synth_locale")
local tr=locale.t
local M={}

local function portraitKind(kind)
    return locale.readableName(kind) and kind~="None" and kind or nil
end

local function names(raw,db)
    local by={}
    for _,m in ipairs(raw.monsters) do by[m.id]=m end
    local function parent(id,originalKind)
        local m=by[id]
        local kind=m and m.kind or originalKind
        local species=db.species[kind]
        local name=species and species.name or tr("种族未知","Unknown species")
        if m then name=locale.monsterName(m,name) end
        return tr("%s（个体编号 %s）","%s (ID %s)"):format(name,id),portraitKind(kind)
    end
    return function(pair,assigned)
        local first,kindA=parent(pair.a,pair.kindA)
        local second,kindB=parent(pair.b,pair.kindB)
        -- The journal only records a known offspring kind for some pairs.
        -- The final goal can be several generations away.
        return {text=first.." × "..second..assigned,parentKinds={kindA,kindB},portraitKind=portraitKind(pair.species)}
    end
end

function M.legacyTarget(report)
    return report.mode=="target" or (report.target~=nil and report.target~="")
end

function M.legacyNotice()
    return tr("旧版技能目标仅供查看，请按当前牧场重新预览。","Legacy talent goals are read-only. Preview the current paddock.")
end

function M.build(report,raw,db,held)
    local legacy=M.legacyTarget(report)
    local title=tr("上次批次","Last batch")
    local model={screen="recovery",title=title,actions={{id="back",label=tr("返回","Back")}}}
    local summary={title}
    local ready,skipped={},{}
    held=held or {}
    local check=report.heldPairs or {}
    for _,pair in ipairs(report.skippedPairs or {}) do skipped[#skipped+1]=pair end
    if report.enabled and not report.foreign and not report.damaged then
        for _,pair in ipairs(report.pairs or {}) do
            if legacy or held[pair.a] or held[pair.b] then
                skipped[#skipped+1]=pair
            else
                ready[#ready+1]=pair
            end
        end
    end
    local done=report.completed or 0
    -- A torn "born" event can leave both a matching provisional receipt and
    -- a hold on the same pair. Present it once, as needing verification.
    for _,pair in ipairs(check) do
        if report.receipts and report.receipts[pair.a] then done=done-1 end
    end
    local total=report.total or (done+#ready+#check+#skipped)
    local can=tr("可续做","Can resume")
    local skip=tr("已跳过","Skipped")
    local verify=tr("待核实","Needs verification")
    if total>0 and not report.foreign then
        model.metrics={{label=tr("已完成","Completed"),value=("%d / %d"):format(done,total)},
            {label=can,value=#ready},{label=skip,value=total-done-#ready-#check},{label=verify,value=#check}}
        local stats={}
        for i,item in ipairs(model.metrics) do stats[i]=item.label.." "..item.value end
        summary[#summary+1]=table.concat(stats,"   ")
    end
    local blocked=legacy and M.legacyNotice() or report.routeNotice or tr("亲本不符合当前筛选或保护规则，已跳过。","These parents no longer meet the current filters or protection rules.")
    local uncertain=tr("上次加点或合成的结果未确认，请先核对牧场。","Check the paddock first. The previous point allocation or synthesis could not be verified.")
    if #ready>0 then
        model.description=tr("只重算上次未完成的原配对。预览后需再次确认才会开始合成。","Only unfinished pairs from the last batch are recalculated. Review the preview and confirm before synthesis starts.")
    elseif report.foreign then
        model.description=report.text.."\n"..tr("预览会保留上次名单。只有确认新批次后才会替换。","Previewing keeps the previous list. Only confirming a new batch replaces it.")
    elseif report.damaged then
        model.description=report.text
    elseif #check>0 then
        model.description=uncertain
    elseif #skipped>0 then
        model.description=blocked
    else
        model.description=report.text and report.text~="" and report.text or tr("没有未完成的批次","No unfinished batch.")
    end
    summary[#summary+1]=model.description
    if report.foreign and report.mismatch then
        local lines={}
        local function reason(key,label)
            local count=report.mismatch[key] or 0
            if count>0 then lines[#lines+1]=key=="save" and label or (label.."  "..count) end
        end
        reason("save",tr("存档标识不一致","Save profile mismatch"))
        reason("missing",tr("未匹配到的原有怪物","Original monsters not found"))
        reason("changed",tr("种族、强化或技能树不同","Different species, plus value or talents"))
        reason("unregistered",tr("图鉴中未匹配到的已获种类","Previously collected species not found"))
        reason("offspring",tr("未匹配到的已确认子代","Confirmed offspring not found"))
        reason("returned",tr("已完成但亲本仍在的配对","Completed pairs with parents still present"))
        if #lines>0 then
            local text=table.concat(lines,"\n")
            model.sections={{label=verify,text=text,role="warn"}}
            summary[#summary+1]=text
        end
    end
    local showPair=names(raw,db)
    local function group(label,rows,role,reason)
        if #rows==0 then return end
        local lines,members={},{}
        if reason and reason~=model.description then
            lines[1]=reason
            summary[#summary+1]=reason
        end
        for i,pair in ipairs(rows) do
            local assigned=pair.spent and ("  ·  "..tr("已加点","Points assigned")) or ""
            members[i]=showPair(pair,assigned)
            lines[#lines+1]=members[i].text
        end
        model.sections=model.sections or {}
        model.sections[#model.sections+1]={label=label.."  "..#rows,text=table.concat(lines,"\n"),role=role,members=members,reason=reason~=model.description and reason or nil}
    end
    group(verify,check,"warn",uncertain)
    group(skip,skipped,"warn",blocked)
    group(can,ready,"ok")
    if report.mixed and #ready>0 then
        local note=tr("配对预览","Pairs")..tr("。包含不同目标，续做时按原亲本对以清牧场模式重算。",". Multiple targets were found. On resume, the original pairs will be recalculated in paddock cleanup mode.")
        model.description=model.description.."\n"..note
        summary[#summary+1]=note
    end
    if report.enabled then
        model.actions[#model.actions+1]={id="discard",label=tr("放弃旧名单","Discard previous list"),destructive=true,
            confirmTitle=tr("放弃续做名单","Discard recovery list"),confirmLabel=tr("确认放弃名单","Confirm discard"),
            confirmText=tr("放弃这份旧名单？已完成的合成会保留。","Discard the previous list? Completed syntheses will be kept.")}
    end
    local keys=""
    if report.foreign or ((report.routeNotice or (legacy and #check==0)) and #ready==0 and not report.damaged) then
        model.freshPreview=true
        local label=tr("按当前牧场预览","Preview current paddock")
        model.actions[#model.actions+1]={id="freshPreview",label=label}
        keys="\n"..locale.keys("F6").."  "..label
    elseif #ready>0 then
        model.actions[#model.actions+1]={id="resume",label=tr("核对剩余配对","Review remaining pairs")}
        keys=tr("\nF6 按当前牧场重算这些配对","\nF6  Recalculate these pairs using the current paddock")
    end
    if report.enabled then keys=keys..tr("\nEnd 放弃旧名单","\nEnd  Discard previous list") end
    return model,table.concat(summary,"\n")..keys..tr("　F8 返回","   F8  Back"),ready
end
return M
