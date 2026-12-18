-- A checked donor-only cross can fail its reserve review even with both
-- parents ready. Keep the shortfall, never the native preview or an
-- authorization to spend. Recount actual talents after every acquisition.
local policy=require("parent_policy")
local donors=require("build_donors")
local tr=require("synth_locale").t
local M={}

local function count(stock,members)
    local n=0
    for _,id in ipairs(members) do n=n+(stock[id] or 0) end
    return n
end

local function requirements(loss,p,stock)
    local grouped,needs={},{}
    for id,n in pairs(loss) do
        local key=policy.key(p,id)
        local floor=(p.thresholds or {})[key]
        -- The separate last-copy warning protects an exact terminal.
        -- Only a native, reviewed upgrade line may pay a shared floor.
        local members=floor and (p.families or {})[key]
        if not members then key=id end
        local need=grouped[key]
        if not need then
            need={members=members and {table.unpack(members)} or {id},id=key,impact=0}
            need.total=math.max(floor or 0,count(stock,need.members))
            grouped[key]=need
            needs[#needs+1]=need
        end
        -- Loss already excludes usable surplus. Stock below its floor
        -- needs that deficit plus the units consumed by this cross.
        need.total=need.total+n
        need.impact=need.impact+n
    end
    table.sort(needs,function(a,b) return a.id<b.id end)
    return needs
end

local function item(db,raw,moleDlc,receipt,need,n)
    local title=donors.title(db,need.id)
    local reason=tr("技能预留","Talent reserves").." · #"..receipt.step
    local action,place,portrait,eggs,gift
    for _,id in ipairs(need.members) do
        local kind=donors.sources(db,id,raw,moleDlc)[1]
        if kind then
            local paths=require("parent_sources")
            local where=paths.lookup(paths.context(db,raw,moleDlc),kind)
            portrait,place=kind,where and (where.location or where.text)
            action=tr("捕获 %s × %d","Scout %s × %d"):format(db.species[kind].name,n)
            title=donors.title(db,id)
            break
        end
    end
    if not action then
        local tip=require("scout_talents").detail(raw,db,need.id,need.total)
        if tip then action,place,eggs=tip.action,tip.label,tip.eggTalents
        else
            local root=need.members[1]
            local first
            action,place,portrait,first,gift=donors.hint(db,root)
            if action then title=first and first.." → "..title or donors.title(db,root) end
        end
    end
    local alternate=not action or n>need.impact
    action=action or donors.unknown()
    local brief=reason.." · "..title.." × "..n
    return {mode="talent",kind="\0talent:"..need.id,count=n,name=title,portraitKind=portrait,giftSource=gift,
        reason=reason,action=action,location=place or reason,brief=brief,eggTalents=eggs,seedAlternate=alternate,
        text=brief.."\n"..action..(place and "\n"..place or ""),seedRoute=true,seedLoss=receipt}
end

function M.remaining(receipt,db,raw,moleDlc,stock)
    stock=stock or policy.stock(raw.monsters)
    local rows={}
    for _,need in ipairs(receipt.needs) do
        local n=need.total-count(stock,need.members)
        if n>0 then rows[#rows+1]=item(db,raw,moleDlc,receipt,need,n) end
    end
    return rows
end

-- All pending crosses see the same paddock. Pay an existing deficit once,
-- then add each independent loss. Keep every affected slot's original
-- receipt until the shared bill clears, even when its own subtotal is paid.
function M.pending(receipts,db,raw,moleDlc)
    local pools,order,claimed,rows={},{},{},{}
    for i=1,4 do
        local r=receipts[i]
        if r and not claimed[r.a] and not claimed[r.b] then
            claimed[r.a],claimed[r.b]=true,true
            for _,need in ipairs(r.needs) do
                local pool=pools[need.id]
                if not pool then
                    pool={id=need.id,members=need.members,base=0,impact=0,slots={}}
                    pools[need.id]=pool
                    order[#order+1]=pool
                end
                pool.base=math.max(pool.base,need.total-need.impact)
                pool.impact=pool.impact+need.impact
                pool.slots[#pool.slots+1]=i
            end
        end
    end
    if not order[1] then return rows end
    local stock=policy.stock(raw.monsters)
    for _,pool in ipairs(order) do
        pool.total=pool.base+pool.impact
        local n=pool.total-count(stock,pool.members)
        if n>0 then
            for _,slot in ipairs(pool.slots) do rows[slot]=rows[slot] or {} end
            local first=pool.slots[1]
            table.insert(rows[first],item(db,raw,moleDlc,receipts[first],pool,n))
        end
    end
    return rows
end

function M.task(loss,p,db,raw,moleDlc,step,a,b)
    local stock=policy.stock(raw.monsters)
    local receipt={step=step,a=a,b=b,needs=requirements(loss,p,stock)}
    local rows=M.remaining(receipt,db,raw,moleDlc,stock)
    local task=rows[1]
    for i=2,#rows do
        task.seedAlternate=task.seedAlternate or rows[i].seedAlternate
        task.text=task.text.."\n"..rows[i].text
    end
    return task
end

return M
