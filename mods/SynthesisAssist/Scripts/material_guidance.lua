-- A route keeps its training requirement while the checklist shows just the
-- next action. Never replace a solver task or read inventory in the solver.
local M={}
local locale=require("synth_locale")
local formats={
    ["zh-Hans"]="当前 Lv.%d → 目标 %sLv.%d",["zh-Hant"]="目前 Lv.%d → 目標 %sLv.%d",
    en="Now Lv.%d → Goal %sLv.%d",ja="現在 Lv.%d → 目標 %sLv.%d",ko="현재 Lv.%d → 목표 %sLv.%d",
    de="Jetzt Lv.%d → Ziel %sLv.%d",fr="Niv.%d → Objectif %sNiv.%d",
    it="Liv.%d → Obiettivo %sLiv.%d",es="Nv.%d → Meta %sNv.%d"
}
function M.progress(level,target,estimate)
    return (formats[locale.current()] or formats.en):format(level,estimate and "≈" or "",target)
end

function M.display(row)
    local target=row.trainingTarget or row.mode=="training" and row.threshold
    local level=target and tonumber((row.reason or ""):match("Lv%.(%d+)"))
    if level then return M.progress(level,target,row.estimated),"" end
    return row.action,row.reason
end

-- Attach the verified physical subject and its goal at the point where
-- both are known. The renderer must never guess a slot from a species.
function M.identify(items,p,db,byId)
    local function name(m) return m and ((db.species[m.kind] or {}).name or m.kind) end
    for _,t in ipairs(items) do
        local subject=byId[t.uid]
        local slot=t.buildSlot or t.seedSlot or (p.buildLocks or {})[t.uid]
            or (p.buildAdjustments or {})[t.uid] or (p.buildAnchors or {})[t.uid]
        if subject and subject.kind==t.kind then
            t.subjectName=name(subject)
            if subject.completed and not slot then t.archived=true end
        end
        t.mateName=name(byId[t.mateUid])
        if slot and p.builds[slot] then t.slotCounts={[slot]=t.count} end
        if t.slotCounts then
            t.slotNames={}
            for i in pairs(t.slotCounts) do
                local goal=p.builds[i]
                if goal then t.slotNames[i]=(db.species[goal.species] or {}).name or goal.species end
            end
        end
        if t.inherited then
            local names={}
            for i,id in ipairs(t.inherited) do names[i]=((db.skills or {})[id] or {}).name or id end
            t.inherited=names
        end
    end
end

function M.decorate(raw,rows,claims,p)
    local by
    for i,t in ipairs(rows) do
        if t.mode=="training" and t.uid and t.seedSize and t.seedNature then
            if not by then
                by={}
                for _,m in ipairs(raw.monsters) do by[m.id]=m end
            end
            local m=by[t.uid]
            if m and m.kind==t.kind then
                local row={}
                for k,v in pairs(t) do row[k]=v end
                rows[i]=row
                local note=claims.savedParentAdvice and claims.savedParentAdvice[t.uid]
                if not note then
                    local brief,detail=require("training_items").parentAdvice(raw,m,t,p)
                    if brief then note={task=t,brief=brief,detail=detail or brief} end
                end
                if note then
                    claims.parentAdvice=claims.parentAdvice or {}
                    claims.parentAdvice[t.uid]=note
                    row.mode,row.adjustment,row.reason="build",true,nil
                    row.action,row.location,row.itemDetail=note.brief,"",note.detail
                    row.recipe=nil
                    row.brief=row.name.." · "..note.brief
                    row.text=row.name.." · "..note.detail.."\nID "..t.uid
                elseif m.level then
                    row.action,row.reason=M.progress(m.level,t.threshold),"Lv."..m.level
                    row.brief=row.name.." · "..row.action
                    row.text=row.brief.."\nID "..t.uid
                end
            end
        end
    end
end

return M
