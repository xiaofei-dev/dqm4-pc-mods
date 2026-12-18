-- Clip only the shopping list. The recipe, allocated parents and deficit
-- comparison must always see the entire plan across all selected targets.
local tr=require("synth_locale").t
local M={max=100}

function M.key(row)
    -- The same species may need different training on independent
    -- branches. Merging those rows would discard one set of instructions.
    if row.seedInput then
        return table.concat({"seed",row.seedInput,row.seedSize or "",row.seedNature or ""},"|")
    end
    if row.mode=="build" and not row.uid and row.buildSlot then
        return "build|"..row.kind.."|"..row.buildSlot
    end
    return (row.mode or "required").."|"..(row.uid or row.kind).."|"..
        (row.mode=="optional" and row.reason or "")
end

local function copy(row)
    local result={}
    for k,v in pairs(row) do result[k]=v end
    return result
end

-- Captures can contribute to several slots. Keep per-slot balances on the
-- current projection only. Debiting a catch must not mutate the saved scan.
function M.mergeSlots(row,member)
    if not member.slotCounts then return end
    if not row.slotCounts then row.slotCounts,row.slotNames={},{} end
    for i,n in pairs(member.slotCounts) do
        row.slotCounts[i]=(row.slotCounts[i] or 0)+n
        row.slotNames[i]=member.slotNames and member.slotNames[i]
    end
end

-- Fixed Monsterpedia requests precede builds, then use ascending slot
-- order. When clipping a page, defer the tail instead of paying the head.
function M.reduce(row,n,tail)
    local counts=row.slotCounts
    local first
    if counts then
        local left=n
        if not tail then
            local prior=row.count
            for _,count in pairs(counts) do prior=prior-count end
            left=left-prior
        end
        for j=1,4 do
            if left<=0 then break end
            local i=tail and 5-j or j
            if counts[i] then
                first=first or i
                local paid=math.min(left,counts[i])
                left,counts[i]=left-paid,counts[i]-paid
                if counts[i]==0 then counts[i],row.slotNames[i]=nil,nil end
            end
        end
        if row.seedInput then
            row.seedSlot=nil
            for i=1,4 do if counts[i] then row.seedSlot=i;break end end
        end
    end
    row.count=row.count-n
    return first
end

local function portion(row,n)
    if n==row.count then return row end
    local part=copy(row)
    part.slotCounts,part.slotNames=nil,nil
    M.mergeSlots(part,row)
    if n<row.count then M.reduce(part,row.count-n,true) else part.count=n end
    -- The goal detail uses the localized text, the field HUD uses count.
    -- Only replace the multiplier, never a rank, species number or party count.
    for _,field in ipairs({"brief","text"}) do
        if part[field] then part[field]=part[field]:gsub("×%s*%d+","× "..n,1) end
    end
    return part
end

-- Display one neutral queue, but keep each original goal's allocation
-- available to the field tracker when a goal is finished independently.
function M.combined(sections,claims)
    if not sections[1] then return sections end
    claims.fullSections=claims.fullSections or sections
    local items,byKey={},{}
    for _,group in ipairs(sections) do
        for _,row in ipairs(group.members) do
            local key=M.key(row)
            local index=byKey[key]
            if index then
                items[index]=portion(items[index],items[index].count+row.count)
                M.mergeSlots(items[index],row)
            else
                items[#items+1]=row
                byKey[key]=#items
            end
        end
    end
    local label=#sections==1 and sections[1].talentTasks and sections[1].label or tr("怪物","Monsters")
    return {{label=label,role="gold",scouting=true,members=items}}
end

local function note(n,done)
    if done then return tr("还有 %d 只 · 按 F6 查看下一批","%d left · F6 for next batch"):format(n) end
    return tr("后续 %d 只 · 本批抓完按 F6","%d more · F6 when done"):format(n)
end

-- Use the same order as the field ledger. Otherwise a catch for "any
-- dragon" can pay for an invisible, rank-specific dragon first and make
-- the player catch more than 100 to finish their first batch.
local function priority(r)
    if r.mode=="training" or r.mode=="talent" or r.mode=="build" then return end
    if r.mode=="optional" then return 4 end
    if not r.family then return 1 end
    return r.rank and 2 or 3
end

-- Retain target order within each priority. Remember deferred quantities
-- by merged HUD identity so catching one of 130 shows 99, not 100.
local function window(sections)
    local quotas,total={0,0,0,0},0
    for _,section in ipairs(sections) do
        for _,r in ipairs(section.members) do
            local slot=priority(r)
            if slot then
                total=total+r.count
                quotas[slot]=quotas[slot]+r.count
            end
        end
    end
    if total<=M.max then return sections end
    local available=M.max
    for i,n in ipairs(quotas) do
        quotas[i]=math.min(n,available)
        available=available-quotas[i]
    end
    local displayed,hidden={},{}
    for _,section in ipairs(sections) do
        local members={}
        for _,r in ipairs(section.members) do
            local slot,n=priority(r),r.count
            if slot then
                n=math.min(quotas[slot],n)
                quotas[slot]=quotas[slot]-n
            end
            if n>0 then members[#members+1]=portion(r,n) end
            if n<r.count then
                local key=M.key(r)
                hidden[key]=(hidden[key] or 0)+(r.count-n)
            end
        end
        if members[1] then
            local group=copy(section)
            group.members=members
            displayed[#displayed+1]=group
        end
    end
    return displayed,hidden,total-M.max
end

function M.sections(sections,claims)
    local displayed,hidden,later=window(sections)
    if claims then
        claims.fullSections,claims.deferred=hidden and sections,hidden
        claims.batchNote,claims.guided=hidden and note(later),nil
    end
    return displayed
end

local function summary(advice,items,message,location)
    local result,first,lines=copy(advice),items[1],{}
    for _,r in ipairs(items) do lines[#lines+1]=r.text end
    if message then lines[#lines+1]=message end
    result.items,result.text=items,table.concat(lines,"\n")
    result.kind,result.portraitKind=first and first.kind,first and first.portraitKind
    result.location=first and first.location or ""
    result.brief=first and first.brief or message
    if location and result.location~="" then result.brief=result.brief.." · "..result.location end
    return result
end

function M.guides(guides,adviceById,claims)
    if claims and claims.unlimited then return guides end
    local sections={}
    for i,g in ipairs(guides) do sections[i]={portraitKind=g.id,members=g.advice.items} end
    claims=claims or {}
    local displayed=M.sections(sections,claims)
    if displayed==sections then return guides end
    local groups,out={},{}
    for _,s in ipairs(displayed) do groups[s.portraitKind]=s.members end
    claims.guided={}
    for _,g in ipairs(guides) do
        local items=groups[g.id]
        claims.guided[g.id]=g.advice.complete
        if items then
            out[#out+1]={id=g.id,name=g.name,advice=summary(g.advice,items,nil,true)}
        end
        if adviceById then
            -- Even a fully deferred goal is guided. Do not fall back to an
            -- uncapped, independently calculated one-goal reference recipe.
            adviceById[g.id]=summary(adviceById[g.id] or g.advice,items or {},claims.batchNote)
        end
    end
    return out
end

function M.preview(advice)
    if not (advice and advice.items) then return advice end
    local displayed,hidden,later=window({{members=advice.items}})
    if not hidden then return advice end
    return summary(advice,displayed[1].members,
        tr("另有 %d 只，扫描后分批显示。","%d more, shown in batches after scanning."):format(later))
end

function M.start(sections)
    local _,hidden=window(sections)
    return hidden
end

function M.hud(plan,items,refresh)
    local current,later,done=items,0,false
    if plan.deferred then
        current,done={},true
        for _,row in ipairs(items) do
            local n=math.min(row.count,plan.deferred[M.key(row)] or 0)
            later=later+n
            if n<row.count then
                current[#current+1]=portion(row,row.count-n)
                if priority(row) then done=false end
            end
        end
        if refresh and done then current,later,plan.deferred,done=items,0,nil,false end
    end
    -- Moving a parent to the party may introduce new mandatory rows mid-batch.
    local displayed,extra,n=window({{members=current}})
    if extra then
        plan.deferred=copy(plan.deferred or {})
        for key,count in pairs(extra) do plan.deferred[key]=(plan.deferred[key] or 0)+count end
        current,later=displayed[1].members,later+n
    end
    if not current[1] and later>0 then return {items={},status=note(later,true)} end
    return {items=current,note=later>0 and note(later,done) or nil}
end

return M
