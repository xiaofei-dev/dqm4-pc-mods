-- Per-slot drafts stay local until Save. Neither browsing nor previewing can
-- consume a parent. A slot number is an identity even for identical builds.
local tr=require("synth_locale").t
local roster=require("build_roster")
local graph=require("species_route_graph")
local reserves=require("reserve_view")
local parents=require("parent_policy")
local M={}
local grades={"G","F","E","D","C","B","A","S","X"}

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

function M.action(state,action,id,values,builds,db,index)
    if action=="builds" then
        state.slot,state.draft,state.pickSpecies=nil,nil,nil
        state.browseTeam,state.notice=nil,nil
        return "refresh"
    end
    local draft=state.draft
    if action=="buildBack" then
        if not draft then return "back" end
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
        if action=="buildEdit" then
            state.slot,state.pickSpecies=id,not existing
            state.draft=existing and roster.copy({existing})[1] or {skills={}}
            return "refresh"
        elseif action=="buildCopy" and existing and freeSlot(builds) then
            state.slot=freeSlot(builds)
            return replace(builds,state.slot,existing)
        elseif action=="buildDelete" and existing then
            state.slot=id
            return replace(builds,id)
        end
        return
    end
    if action=="buildPick" and state.pickSpecies and roster.playable(db,id) then
        draft.species,state.pickSpecies=id,false
        return "refresh"
    elseif action=="buildChange" and not state.pickSpecies then
        state.pickSpecies=true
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
            state.draft,state.pickSpecies=nil,nil
            return replace(builds,state.slot,draft)
        end
    end
end

local function slots(model,state,db,builds,report,inventory,raw,index,policy)
    local available=freeSlot(builds)
    local empty=tr("空槽位","Empty slot")
    local help=tr("每个槽位制作一只怪物，可重复选择同一种。先安排未解锁的 X 级图鉴，再制作毕业怪物。",
        "Each slot is one monster. You can repeat a species. Missing X-rank entries take priority over builds.")
    model.description=help
    model.selectedId=state.slot or state.browseTeam
    model.columns={{label=tr("制作槽位","Build slot")},{label=tr("当前进度","Progress"),width=168}}
    local any=false
    for n=1,4 do
        local item=builds[n]
        local title="#"..n.."   "..(item and name(db.species,item.species) or empty)
        local row={id=n,label=title,heading=title,cells={{text="—"}},
            detail=tr("怪物列表会显示未解锁的种类。","The list includes undiscovered monsters."),
            actions={{id="buildEdit",label=item and tr("编辑方案","Edit build") or tr("新建方案","New build")}}}
        if item then
            any=true
            local result=report and report[n]
            local missing=require("build_availability").missing(inventory,db,item.species)
            local status=result and result.status or missing and missing.status or tr("待扫描","Scan needed")
            row.cells[1]={text=status,short=result and result.short,role=not result and missing and "gold" or "accent"}
            if missing and result and result.status~=missing.status then
                row.heading=title.." · "..missing.status
            end
            row.portraitKind=item.species
            local talents={}
            for i,id in ipairs(item.skills) do talents[i]={skill=id,text=name(db.skills,id)} end
            row.sections={
                {label=tr("目标技能","Target talents"),talents=talents,mark="book"},
                {label=status,text=result and result.detail or missing and missing.detail or tr("预览制作可查看配对和缺少的材料。","Preview builds to check pairings and missing ingredients."),mark="target"}}
            local remove=tr("移除方案","Remove build")
            row.detailActions={{id="buildCopy",label=tr("复制方案","Duplicate"),disabled=not available},
                {id="buildDelete",label=remove,destructive=true,confirmLabel=remove,confirmTitle=remove,
                 confirmText=title.."\n"..tr("移除后不再为此方案保留材料。","Removing this build releases its ingredients.")},
                {id="buildPlan",label=tr("方案树","Plan tree")}}
            local plan=require("build_tree").project(raw,db,index,item,n,result or missing,policy)
            row.remaining=plan.remaining
            local progress=row.sections[2]
            progress.estimate=plan.remaining and plan.text or nil
            progress.estimateNote=plan.remaining and plan.note or nil
            progress.buildSources=plan.hints
        end
        model.rows[n]=row
    end
    require("build_teams").append(model,db,any,state,builds,inventory,raw.monsters)
    model.actions={{id="buildBack",label=tr("返回预览","Back to preview")},{id="buildSearch",label=tr("预览制作","Preview builds"),disabled=not any}}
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

local function skills(model,state,raw,db,index)
    local draft=state.draft
    model.key="buildSkills"
    model.buildSkills=true
    local held=parents.stock(raw.monsters)
    model.hintData.stock=held
    model.searchHint=tr("选择 1 至 3 条技能","Choose 1–3 talents")
    model.columns={{label=tr("技能","Talents")},{label="SP",width=50},{label=tr("持有","Owned"),width=50}}
    model.buildHeader={slot=slotTitle(state.slot),name=name(db.species,draft.species),portraitKind=draft.species,choices={}}
    for i,id in ipairs(draft.skills) do
        model.buildHeader.choices[i]={id=id,label=name(db.skills,id)}
    end
    model.actions={{id="buildBack",label=tr("取消","Cancel")},{id="buildChange",label=tr("更换怪物","Change monster")},
        {id="buildSave",label=tr("保存方案","Save build"),disabled=not valid(draft,db)}}
    for id in pairs(db.skills) do
        if roster.talent(db,id) then
            local chosen=position(draft.skills,id)
            local title=name(db.skills,id)
            local cap=(index and index.caps and index.caps[id]) or (db.maxPoints and db.maxPoints[id])
            local n=held[id] or 0
            model.rows[#model.rows+1]={id=id,name=title,label=title,keywords=reserves.boosterAlias(title),
                cap=cap,held=n,facets={selected=chosen~=nil},cells={{text=cap or "—"},{text=n,role=n>0 and "accent" or "hint"}},
                actions={chosen and {id="buildRemove",label=tr("移除技能","Remove talent")} or
                    {id="buildAdd",label=tr("添加技能","Add talent"),disabled=#draft.skills>=3}}}
        end
    end
    reserves.sortBySeries(model.rows)
end

function M.model(state,raw,db,index,builds,report,policy)
    local model={screen="builds",key="builds",title=tr("毕业制作","Monster builds"),rows={},queryable=state.draft~=nil,
        hintData={db=db,index=index}}
    if not state.draft then slots(model,state,db,builds,report,require("build_availability").snapshot(raw),raw,index,policy)
    elseif state.pickSpecies then species(model,state,raw,db)
    else skills(model,state,raw,db,index) end
    return model
end
return M
