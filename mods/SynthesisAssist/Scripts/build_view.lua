-- Per-slot drafts stay local until Save. Neither browsing nor previewing can
-- consume a parent. A slot number is an identity even for identical builds.
local tr=require("synth_locale").t
local roster=require("build_roster")
local intent=require("build_intent")
local peak=require("build_peak")
local secondary=require("build_secondary")
local graph=require("species_route_graph")
local reserves=require("reserve_view")
local parents=require("parent_policy")
local M={}
local grades={"G","F","E","D","C","B","A","S","X"}
local removeLabels={["zh-Hans"]="移除",["zh-Hant"]="移除",en="Remove",ja="解除",
    ko="해제",de="Entfernen",fr="Retirer",it="Rimuovi",es="Quitar"}

local function name(rows,id)
    local item=rows[id]
    return item and item.name and item.name~="" and item.name or id
end
local function slotTitle(n) return tr("制作 #%d","Build #%d"):format(n) end
local function validSlot(n) return type(n)=="number" and n%1==0 and n>=1 and n<=4 end
local function freeSlot(builds)
    for n=1,4 do if not builds[n] then return n end end
end
local function replace(builds,n,item)
    local result={}
    for i=1,4 do result[i]=builds[i] end
    result[n]=item
    return "save",roster.copy(result)
end
local function position(skills,id)
    for i,v in ipairs(skills) do if v==id then return i end end
end
local function valid(item,db)
    return roster.copy({item},db)~=nil
end
-- A second copy is an exclusion, never permission to use the archive.
-- Keep previously excluded copies across repeated requests and edits.
local function keepOthers(item)
    local old=item.rework or item.fresh
    if item.redo and old then item.redo[old]=nil end
    local kept=item.redo
    intent.clear(item)
    if kept then intent.assign(item,kept) end
end

-- Both views restart the same goal. Never write to the active roster,
-- the archive, or a slot with an outstanding birth receipt.
local function restart(state,slot,builds,source,old,raw,db,reported)
    if not validSlot(slot) or not source or state.draft or not raw or not raw.monsters
        or state.rebuilds and state.rebuilds[slot] then return end
    local copy=roster.copy({source},db)
    if not copy then return end
    local item=copy[1]
    if not item.focus and db then item.focus,item.size=peak.default(item,db) end
    if not require("build_rework").restart(item,old,raw,db,reported) or not valid(item,db) then return end
    state.slot,state.browseTeam,state.notice=slot,nil,nil
    return replace(builds,slot,item)
end

function M.another(state,slot,builds,source,m,raw,db)
    if not (source and m and m.completed and m.completionToken and not m.completionUnverified
        and (m.kind==source.species or require("build_rework").slot(builds,m)==slot)) then return end
    if builds[slot] and builds[slot]~=source then return end
    return restart(state,slot,builds,source,m,raw,db)
end

function M.optimize(state,action,id,builds,raw,report,values,db)
    if action~="freshBuild" or not validSlot(id) or not builds or not builds[id] or not raw or not raw.monsters then return end
    local result=report and report[id]
    local body=values and values.bodyId or result and result.body
    local old
    if body then
        for _,m in ipairs(raw.monsters) do
            if m.id==body then old=m break end
        end
    end
    if values and (values.bodyId or values.reworkToken) then
        if not old or old.completionUnverified or old.completed and not old.completionToken
            or values.reworkToken and old.completionToken~=values.reworkToken then return end
        return restart(state,id,builds,builds[id],old,raw,db)
    end
    return restart(state,id,builds,builds[id],nil,raw,db,old)
end

function M.action(state,action,id,values,builds,db,index)
    if action=="builds" then
        state.slot,state.draft,state.pickSpecies,state.pickPeak=nil,nil,nil,nil
        state.browseTeam,state.notice=nil,nil
        return "refresh"
    end
    local draft=state.draft
    if action=="buildBack" then
        if not draft then return "back" end
        if state.pickPeak then
            state.pickPeak=nil
            return "refresh"
        end
        -- Cancelling Change monster returns to the in-progress talent edit.
        -- A completely new slot has no previous monster to go back to.
        if state.pickSpecies and draft.species then
            state.pickSpecies=false
            return "refresh"
        end
        state.draft,state.pickSpecies=nil,nil
        return "refresh"
    end
    if not draft then
        -- A recovery receipt belongs to one precise slot until it has
        -- been linked to the verified child.
        local pending=state.rebuilds
        if pending and next(pending) and (action=="buildApplyTeam" or
            action=="buildSwap" and type(id)=="table" and (pending[id.from] or pending[id.slot])
            or action=="buildApplyMember" and type(id)=="table" and pending[id.slot]
            or (action=="buildEdit" or action=="buildLineage" or action=="buildDelete") and pending[id]) then return end
        if action=="buildApplyMember" then return require("build_teams").member(state,id,builds,db) end
        if action=="buildSwap" then
            if type(id)~="table" or not validSlot(id.from) or not validSlot(id.slot) or id.from==id.slot then return end
            local items=roster.copy(builds,db)
            if not items or not items[id.from] then return end
            -- Empty destinations move the build. Both slots change in one save.
            items[id.from],items[id.slot]=items[id.slot],items[id.from]
            state.slot,state.browseTeam,state.notice=id.slot,nil,nil
            return "save",items
        end
        if action=="buildPlan" and validSlot(id) and builds[id] then return "tree" end
        if action=="buildTeamFavorite" or action=="buildTeamGuide" then
            return require("build_teams").browse(state,action,id)
        end
        if action=="buildApplyTeam" or validSlot(id) then state.browseTeam,state.notice=nil,nil end
        if action=="buildApplyTeam" then
            local items=require("build_teams").apply(id,db)
            if not items then return end
            state.slot=1
            return "save",items
        end
        if action=="buildSearch" then
            for n=1,4 do if builds[n] then return "search" end end
            return
        end
        if not validSlot(id) then return end
        local existing=builds[id]
        if action=="buildEdit" or (action=="buildLineage" and existing) then
            state.slot,state.pickSpecies=id,not existing
            state.pickPeak=action=="buildLineage" or nil
            state.draft=existing and roster.copy({existing})[1] or {skills={}}
            -- Changing the target invalidates any comparison with an earlier generation.
            state.draft.copySource,state.draft.copyCost=nil,nil
            if state.draft.rework then keepOthers(state.draft) end
            return "refresh"
        elseif action=="buildCopy" and existing and freeSlot(builds) then
            state.slot=freeSlot(builds)
            local copy=roster.copy({existing})[1]
            intent.clear(copy)
            return replace(builds,state.slot,copy)
        elseif action=="buildDelete" and existing then
            state.slot=id
            return replace(builds,id)
        end
        return
    end
    if action=="buildSecondary" and not state.pickSpecies and state.pickPeak~="secondary" then
        state.pickPeak="secondary"
        return "refresh"
    end
    if state.pickPeak=="secondary" then
        if action~="buildSetSecondary" or math.type(id)~="integer" or id<1 or id>7 then return end
        local focus,size=peak.default(draft,db)
        if id==focus then return end
        -- An explicit pairing must keep its primary even if talents are edited later.
        if id<=6 then
            local spec={species=draft.species,focus=focus,secondary=id}
            if not require("build_dual").target(spec,peak.families(db)) then return end
            draft.focus,draft.size=focus,size
        end
        draft.secondary=id<=6 and id or nil
        state.pickPeak=nil
        return "refresh"
    end
    if state.pickPeak then
        if action=="buildSetPeak" and math.type(id)=="integer" and id>=1 and id<=12 then
            draft.focus,draft.size=(id-1)%6+1,id>6 and "L" or "S"
            if draft.secondary==draft.focus then draft.secondary=nil end
            state.pickPeak=nil
            return "refresh"
        end
        return
    end
    if action=="buildPick" and state.pickSpecies and roster.playable(db,id) then
        if id~=draft.species then intent.clear(draft) end
        draft.species,state.pickSpecies=id,false
        return "refresh"
    elseif action=="buildChange" and not state.pickSpecies then
        state.pickSpecies=true
        return "refresh"
    elseif action=="buildPeak" and not state.pickSpecies then
        state.pickPeak=true
        return "refresh"
    elseif not state.pickSpecies then
        local pos=position(draft.skills,id)
        if action=="buildAdd" and not pos and #draft.skills<3 and roster.talent(db,id) then
            draft.skills[#draft.skills+1]=id
            return "refresh"
        elseif action=="buildRemove" and pos then
            table.remove(draft.skills,pos)
            return "refresh"
        elseif action=="buildSave" and validSlot(state.slot) and valid(draft,db) then
            -- Keep an inferred role responsive to talent edits until save.
            -- Never silently replace an explicit player or preset choice.
            if not draft.focus then draft.focus,draft.size=peak.default(draft,db) end
            state.draft,state.pickSpecies=nil,nil
            return replace(builds,state.slot,draft)
        end
    end
end

-- The field index can finish while the original browser remains open.
-- Reproject the four saved slots without rematching the entire team catalog.
function M.projectSlots(raw,db,index,builds,report,policy,previous,inventory)
    local rows={}
    inventory=inventory or require("build_availability").snapshot(raw)
    local available=freeSlot(builds)
    local byId={}
    for _,monster in ipairs(raw.monsters) do if monster.id then byId[monster.id]=monster end end
    local empty=tr("空槽位","Empty slot")
    local any,cache=false,{}
    for n=1,4 do
        local item=builds[n]
        local title="#"..n.."   "..(item and name(db.species,item.species) or empty)
        local row={id=n,label=title,heading=title,cells={{text="—"}},
            detail=tr("怪物列表会显示未解锁的种类。","The list includes undiscovered monsters."),
            actions={{id="buildEdit",label=item and tr("编辑方案","Edit build") or tr("新建方案","New build")}}}
        if item then
            any=true
            local result=report and report[n]
            local plan=require("build_tree").project(raw,db,index,item,n,result,policy,cache)
            row.recoverId,row.recoverLabel=plan.recoverId,plan.recoverLabel
            row.canStartFresh=not row.recoverId and (not policy or policy.buildsEnabled~=false and not policy.onlyTwoSkills)
            result=plan.waiting or result
            local missing=not (result and result.seedLimit) and require("build_availability").missing(inventory,db,item.species)
            local status=result and result.status or missing and missing.status or tr("待扫描","Scan needed")
            row.cells[1]={text=status,short=result and result.short,role=(plan.waiting or not result and missing) and "gold" or "accent"}
            if missing and result and result.status~=missing.status then
                row.heading=title.." · "..missing.status
            end
            if result and result.condition and result.condition.blocked and result.condition.cost then
                status=result.status or require("build_strategy").actions()[1]
                row.cells[1]={text=status,short=result.short or status,role="gold"}
            end
            row.portraitKind=item.species
            local body=byId[plan.currentId]
            if not body and not plan.batch and not (result and result.reworkPaused and not result.body) then
                body=result and result.body and byId[result.body] or policy and policy.buildBodies and policy.buildBodies[n]
            end
            row.bodyId=body and body.id
            row.reworkToken=body and not body.completionUnverified and body.completionToken or nil
            row.card=require("build_card").make(item,db,body,policy and policy.buildSeedMode)
            if row.card and (not (result and result.finished) or result.secondaryPending or row.card.secondaryPending) then
                row.card.trainingNotice=nil
            elseif row.card and body and body.completed then
                row.card.trainingNotice=require("training_items").hint(raw,body,item)
            end
            if row.card then
                local progress=require("build_progress")
                if result and result.finished and (plan.secondaryPending or row.card.secondaryPending) and not result.secondaryPending then
                    result=setmetatable({secondaryPending=true},{__index=result})
                end
                row.card.status=progress.status(row.card,result and result.finished and not result.secondaryPending)
                if result and result.secondaryPending then
                    status=secondary.words()[5]
                    row.cells[1]={text=status,short=status,role="gold"}
                elseif item.focus and result and result.finished and not result.adjust and row.card.growth then
                    row.cells[1].short=progress.copy()[row.card.trained and 2 or 1]
                end
            end
            local talents={}
            for i,id in ipairs(item.skills) do talents[i]={skill=id,text=name(db.skills,id)} end
            row.sections={
                {label=tr("目标技能","Target talents"),talents=talents,mark="book"},
                {label=status,text=result and result.detail or missing and missing.detail or tr("预览制作可查看配对和缺少的材料。","Preview builds to check pairings and missing ingredients."),mark="target"}}
            local remove=tr("移除方案","Remove build")
            row.detailActions={{id="buildCopy",label=tr("复制方案","Duplicate"),disabled=not available},
                {id="buildDelete",label=remove,destructive=true,confirmLabel=remove,confirmTitle=remove,
                 confirmText=title.."\n"..tr("移除后不再为此方案保留材料。","Removing this build releases its ingredients.")},
                {id="buildPlan",label=tr("方案树","Plan tree")},
                {id="buildLineage",label=peak.hint().." · "..require("build_peak_text")()[6]}}
            -- A row-level shortcut, with the same slot-specific confirmation
            -- as the management action. Only the saved plan is released.
            row.actions[2]=row.detailActions[2]
            row.actions[2].shortLabel=removeLabels[require("synth_locale").current()] or removeLabels.en
            row.remaining,row.lowerBound,row.scanned=plan.remaining,plan.lowerBound,plan.scanned
            row.estimate=plan.text
            local progress=row.sections[2]
            progress.estimate=plan.text
            progress.estimateNote=plan.remaining and plan.note or nil
            progress.buildSources={table.unpack(plan.hints or {})}
            table.insert(progress.buildSources,{label=peak.hint(),text=row.card and row.card.goal or peak.detail(item,db)})
            if row.card and row.card.growth then row.sections[#row.sections+1]=row.card.growth end
            if row.card then
                row.overview=require("build_overview").summary(row,item,db,result,policy,plan,byId)
                require("build_seed_band_text").summary(policy,n,row.overview,row.card,result,db)
            end
            -- build_teams appends the static profile after the forecast.
            row.profileStart=#row.sections+1
            local old=previous and previous[n]
            if old and old.profileStart and old.portraitKind==item.species then
                for i=old.profileStart,#old.sections do row.sections[#row.sections+1]=old.sections[i] end
            end
        end
        rows[n]=row
    end
    return rows,any,byId
end

local function slots(model,state,db,builds,report,inventory,raw,index,policy)
    model.description=tr("每个槽位制作一只怪物，可重复选择同一种。先安排未解锁的 X 级图鉴，再制作毕业怪物。",
        "Each slot is one monster. You can repeat a species. Missing X-rank entries take priority over builds.")
    model.selectedId=state.slot or state.browseTeam
    model.columns={{label=tr("制作槽位","Build slot")},{label=tr("当前进度","Progress"),width=168}}
    local any
    model.rows,any=M.projectSlots(raw,db,index,builds,report,policy,nil,inventory)
    require("build_teams").append(model,db,any,state,builds,inventory,raw.monsters)
    if model.teamBrowser and raw.registered then
        -- One forecast on demand for the selected recommendation. It gets
        -- its own bindings, never the four saved slots' locks or settings.
        model.teamForecast=function(row)
            if not row or not row.team or row.forecast then return end
            local items=require("build_teams").apply(row.id,db)
            if not items then return end
            local report,bound=require("build_planner").report(items,raw,db,nil,policy or {},policy and policy.moleDlc)
            local values,cache={},{}
            for slot,member in ipairs(items) do
                local plan=require("build_tree").project(raw,db,index,member,slot,report[slot],bound,cache)
                local part=row.sections[slot+1]
                part.estimate=plan.text
                -- Reuse this forecast for the read-only tree. The planner
                -- can prefer a protected copy or a different parent, so it
                -- must not replace the portrait's own stats and gear.
                part.plan=plan
                local result=plan.waiting or report[slot] or {}
                part.report={status=result.status,detail=result.detail}
                values[slot]="#"..slot.."  "..require("synthesis_count").short(plan)
            end
            row.forecast=values
        end
    end
    model.actions={{id="buildBack",label=tr("返回预览","Back to preview")},{id="buildSearch",label=tr("预览制作","Preview builds"),disabled=not any}}
    if state.buildsEnabled==false then
        local t=require("reserve_controls").words()
        model.actions[2]={id="reserveBuild",label=t[10]}
        model.description=t[9].." · "..t[8]
        model.memberHint=model.description
    end
end

local function species(model,state,raw,db)
    local availability=require("build_availability")
    local inventory=availability.snapshot(raw)
    model.key="buildSpecies"
    model.speciesSections=function(row)
        local sections={table.unpack(row.sections)}
        local missing=availability.missing(inventory,db,row.id)
        if missing then table.insert(sections,2,{label=missing.status,text=missing.detail,mark="target"}) end
        require("monster_profile").species(sections,db,row.id)
        return sections
    end
    model.selectedId=state.draft.species
    model.searchHint=slotTitle(state.slot).."  ·  "..tr("选择怪物","Choose monster")
    model.columns={{label=tr("怪物","Monsters")},{label=tr("评级","Rank"),width=40},{label=tr("持有","Owned"),width=50}}
    model.actions={{id="buildBack",label=tr("取消","Cancel")}}
    local stock=inventory.stock
    for id,item in pairs(db.species) do
        if roster.playable(db,id) then
            local grade=graph.grade(item.rank)
            local rank=grades[grade]
            local count=stock[id] or 0
            local innate=item.innate and name(db.skills,item.innate)
            local row={id=id,label=name(db.species,id),portraitKind=id,grade=grade,keywords=innate,
                cells={{text=rank},{text=count,role=count>0 and "accent" or "hint"}},
                sections={{label=tr("持有","Owned"),text=tr("%d 只","%d"):format(count)}},
                actions={{id="buildPick",label=tr("选择","Select")}}}
            if innate then row.sections[2]={label=tr("固有技能","Innate talent"),talents={{skill=item.innate,text=innate}}} end
            model.rows[#model.rows+1]=row
        end
    end
    table.sort(model.rows,function(a,b)
        if a.grade~=b.grade then return a.grade>b.grade end
        if a.label~=b.label then return a.label<b.label end
        return a.id<b.id
    end)
end

local function requirements(model,state,db)
    local draft=state.draft
    local focus,size=peak.default(draft,db)
    local labels=require("build_peak_text")()
    model.key,model.queryable,model.pageSize="buildPeak",false,12
    model.selectedId=focus and focus+(size=="L" and 6 or 0)
    model.columns={{label=peak.hint().." · "..labels[6]}}
    model.actions={{id="buildBack",label=tr("取消","Cancel")}}
    local title=slotTitle(state.slot).."  ·  "..name(db.species,draft.species)
    local w=secondary.words()
    if state.pickPeak=="secondary" then
        model.pageSize=6
        model.selectedId=draft.secondary or 7
        local map=peak.families(db)
        local goal=peak.goalScore({species=draft.species,focus=focus},map)
        model.columns={{label=w[1].."  ·  "..labels[1][focus].." "..goal.."/"..goal}}
        -- ID 7 is a UI-only sentinel. The draft and save use nil for no target.
        for _,id in ipairs({7,1,2,3,4,5,6}) do
            if id~=focus then
                local b={species=draft.species,skills=draft.skills,focus=focus,size=size,secondary=id<=6 and id or nil}
                local info=secondary.describe(b,map)
                local label=info and info.name.."  ·  "..(info.target or "–") or w[2]
                local hint=w[3]
                if info and goal==10 and info.target==2 then hint=hint.."\n"..w[4] end
                local sections={{label=w[1].." · "..label,text=hint,mark="target"},
                    {label=peak.hint(),text=peak.detail(b,db)}}
                if info then
                    local progress=require("build_progress")
                    local example=progress.example(b,db)
                    if example then sections[3]={label=progress.copy()[5],text=example} end
                end
                model.rows[#model.rows+1]={id=id,label=label,heading=title,portraitKind=draft.species,
                    cells={},facets={selected=id==model.selectedId},
                    sections=sections,
                    actions={{id="buildSetSecondary",label=tr("选择","Select"),disabled=info and not info.target or false}}}
            end
        end
        return
    end
    model.actions[2]={id="buildSecondary",label=w[1]}
    for id=1,12 do
        local target={species=draft.species,skills=draft.skills,focus=(id-1)%6+1,size=id>6 and "L" or "S"}
        if draft.secondary~=target.focus then target.secondary=draft.secondary end
        local short=target.size.."  "..labels[1][target.focus].." · "..labels[2][target.focus]
        local card=require("build_card").make(target,db)
        if card then short=short.."  ·  "..labels[6].." "..card.goalScore.."/"..card.goalScore end
        if card and card.warning then short=short.."  !" end
        model.rows[id]={id=id,label=short,heading=title,portraitKind=draft.species,
            card=card,
            cells={},facets={selected=id==model.selectedId},
            sections={{label=peak.hint().." · "..labels[6],text=peak.detail(target,db),mark="target"}},
            actions={{id="buildSetPeak",label=tr("选择","Select")}}}
    end
end

local function skills(model,state,raw,db,index)
    local draft=state.draft
    model.key="buildSkills"
    model.buildSkills=true
    local focus,size=peak.default(draft,db)
    local l=require("build_peak_text")()
    local goal=peak.goalScore({species=draft.species,focus=focus},peak.families(db))
    local lineage=l[6].."  "..l[1][focus].." "..goal.."/"..goal.." · "..size
    model.memberHint=peak.hint().." · "..peak.title(draft,db)
    model.description=peak.detail(draft,db)
    local held=parents.stock(raw.monsters)
    model.hintData.stock=held
    model.searchHint=tr("选择 1 至 3 条技能","Choose 1–3 talents")
    model.columns={{label=tr("技能","Talents")},{label="SP",width=50},{label=tr("持有","Owned"),width=50}}
    model.buildHeader={slot=slotTitle(state.slot),name=name(db.species,draft.species),portraitKind=draft.species,choices={}}
    model.buildHeader.lineage=lineage
    local w=secondary.words()
    model.buildHeader.secondary=secondary.line(draft,peak.families(db)) or w[1].." · "..w[2]
    for i,id in ipairs(draft.skills) do
        model.buildHeader.choices[i]={id=id,label=name(db.skills,id)}
    end
    model.actions={{id="buildBack",label=tr("取消","Cancel")},{id="buildChange",label=tr("更换怪物","Change monster")},
        {id="buildPeak",label=peak.hint().." · "..l[6]},
        {id="buildSecondary",label=w[1]},
        {id="buildSave",label=tr("保存方案","Save build"),disabled=not valid(draft,db)}}
    for id in pairs(db.skills) do
        if roster.talent(db,id) then
            local chosen=position(draft.skills,id)
            local title=name(db.skills,id)
            local cap=(index and index.caps and index.caps[id]) or (db.maxPoints and db.maxPoints[id])
            local n=held[id] or 0
            model.rows[#model.rows+1]={id=id,name=title,label=title,keywords=reserves.boosterAlias(title,id),
                cap=cap,held=n,facets={selected=chosen~=nil},cells={{text=cap or "—"},{text=n,role=n>0 and "accent" or "hint"}},
                actions={chosen and {id="buildRemove",label=tr("移除技能","Remove talent")} or
                    {id="buildAdd",label=tr("添加技能","Add talent"),disabled=#draft.skills>=3}}}
        end
    end
    reserves.sortBySeries(model.rows)
end

function M.model(state,raw,db,index,builds,report,policy)
    local model={screen="builds",key="builds",title=tr("毕业制作","Monster builds"),rows={},queryable=state.draft~=nil,
        monsterCatalog=db,hintData={db=db,index=index}}
    if not state.draft then slots(model,state,db,builds,report,require("build_availability").snapshot(raw),raw,index,policy)
    elseif state.pickSpecies then species(model,state,raw,db)
    elseif state.pickPeak then requirements(model,state,db)
    else skills(model,state,raw,db,index) end
    return model
end
return M
