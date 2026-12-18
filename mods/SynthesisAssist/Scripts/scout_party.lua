-- Compare every field sample to the same scan, never to the preceding
-- sample. Reordering the party or reading a UID twice cannot create stock.
local tr=require("synth_locale").t
local policy=require("parent_policy")
local M={}

local function team(p,m)
    return p.protectTeam~=false and (m.party or m.reserve)
end

local function excluded(s,m)
    local p=s.route.scoutPolicy
    local builds=s.route.buildPolicy
    local anchor=builds and (builds.buildAnchors and builds.buildAnchors[m.id]
        or builds.buildAdjustments and builds.buildAdjustments[m.id])
    -- A matching build is already assigned to its slot, even while in
    -- the party for training. Never replace it with an unrelated copy.
    -- This affects only the checklist. Breeding still enforces protection.
    if anchor or s.partners and s.partners[m.id] then return false end
    -- The lightweight field read has no completion ledger. Carry forward
    -- the full scan's UID protection until the next replan.
    return m.completed or s.base and s.base[m.id] and s.base[m.id].completed
        or team(p,m) or p.protectFavorite~=false and m.favorite or (s.route.blocked or {})[m.id]
end

function M.pin(s,claims)
    local assigned,used,watch={},{},{}
    local p=policy.copy(s.route.scoutPolicy)
    if p and p.wantedIgnoreLimits then p=policy.routePolicy(p) end
    s.minimum=p and p.minLevel or 10
    local function bind(uid,id,slot)
        if uid and s.original[uid] and id and s.route.goals[id] then
            local prev=assigned[uid]
            if not prev or prev.target==id and slot then assigned[uid]={target=id,slot=slot} end
        end
    end
    local owners=claims and claims.owners or {}
    s.partners={}
    for uid,claim in pairs(owners) do
        bind(uid,claim.target,claim.slot)
        if claim.partner then s.partners[uid]=true end
    end
    for _,r in ipairs(s.route.rows) do
        local id=r.wantedTarget or r.species
        for _,uid in ipairs({r.a,r.b}) do used[uid]=true;bind(uid,id) end
    end
    for _,id in ipairs(s.targets) do
        local v=s.route.goals[id]
        if v then
            -- The actual claims skip branches already replaced by a
            -- catch. Complete routes may have no scouting walk at all.
            local walked=claims and claims.walked and claims.walked[id]
            -- A four-grandparent carrier is identified by its two
            -- ancestors. Another child of the same kind is no substitute.
            local function parent(uid,slot,kind)
                if uid and not slot and type(kind)=="string" and kind:sub(1,2)=="\0p" then slot=kind end
                if not walked or owners[uid] then bind(uid,id,slot) end
            end
            for _,step in ipairs(v.branches or {}) do
                parent(step.leftUid,step.leftSlot,step.a)
                parent(step.rightUid,step.rightSlot,step.b)
            end
            for uid in pairs(v.held or {}) do parent(uid) end
        end
    end
    local trainees={}
    for _,section in ipairs(s.sections) do
        for _,item in ipairs(section.members or {}) do
            if item.uid then bind(item.uid,section.portraitKind); watch[item.uid]=true end
            if s.route.field and item.mode=="training" and item.kind and assigned[item.uid]
                and not section.buildTasks and not section.talentTasks then trainees[item.kind]=0 end
        end
    end
    local original,spares,adults={},{},{}
    for _,m in ipairs(s.monsters) do
        local blocked=excluded(s,m)
        local eligible=not (m.protected and not (m.party or m.reserve or m.favorite))
            and (not m.plus or p and m.plus<=policy.effectiveMax(p))
        -- A younger spare may reach the threshold while the HUD is hidden.
        -- Watch only species with outstanding field training obligations.
        if (blocked or assigned[m.id] or trainees[m.kind] and eligible) and m.level and m.level<s.minimum then watch[m.id]=true end
        original[m.id]={blocked=blocked,eligible=eligible,level=m.level,completed=m.completed,
            free=not (used[m.id] or assigned[m.id] or (s.route.held or {})[m.id])}
        if original[m.id].free and not blocked and eligible and (not m.level or m.level>=s.minimum) then
            spares[m.kind]=(spares[m.kind] or 0)+1
            if trainees[m.kind] then adults[m.id]=m.kind end
        end
    end
    for id in pairs(trainees) do trainees[id]=spares[id] or 0 end
    s.trainingSpare=next(trainees) and trainees or nil
    s.trainingAdults=s.trainingSpare and adults or nil
    s.base,s.assigned,s.watch,s.spares=original,assigned,watch,spares
    s.expanded=claims and claims.expanded or {}
    -- Catching an intermediate can replace an entire subtree. Remember
    -- species and stock counts only, keeping checked workshop routes
    -- on their original ledger. Roots already have a separate payment path.
    s.intermediates=nil
    if s.route.field and claims and claims.recipes then
        local seen,ids={},{}
        local function visit(node)
            if not node or not node.a or seen[node] then return end
            seen[node]=true
            if not s.expanded[node.id] and s.db.species[node.id] then ids[node.id]=0 end
            visit(node.a)
            visit(node.b)
        end
        for _,roots in pairs(claims.recipes) do
            for _,root in ipairs(roots) do visit(root.node) end
        end
        if next(ids) then s.intermediates=ids end
    end
    s.replacements=nil
end

local function inc(t,k)
    t[k]=(t[k] or 0)+1
end

-- Return new usable copies separately from actual acquisitions. Moving a
-- parent back to the paddock must never register a species or finish a goal.
function M.compare(s,live)
    local seen,levels,acquired,gained,party,favorites={},{},{},{},{},{}
    local lost,free,low,blocked,moved,fresh={},{},{},{},{},{}
    local flags,carriers,young,standby=false,{},{},{}
    -- A goal can be registered using a different pair. Check completion
    -- first so a surviving parent is released regardless of roster order.
    for _,m in ipairs(live.monsters) do
        if seen[m.id] then return end
        seen[m.id]=m
        if s.original[m.id]~=m.kind then acquired[m.kind]=true end
        if m.party~=nil or m.reserve~=nil or m.favorite~=nil then
            flags=true
            if excluded(s,m) then blocked[m.id]=true end
        end
    end
    local function active(id) return not (live.registered[id] or acquired[id]) end
    if flags then
        for uid,owner in pairs(s.assigned) do
            if active(owner.target) then
                local m=seen[uid]
                if not m or m.kind~=s.original[uid] then
                    -- A release or manual synthesis has changed the tree itself.
                    -- A field sample has no ancestry for the resulting child.
                    s.recheck=true
                    return
                elseif blocked[uid] and not s.base[uid].blocked then
                    inc(lost,owner.slot or m.kind)
                end
            end
        end
    end
    local carrier=next(lost) and require("species_route_graph").carrier
    local adults=s.trainingSpare and {}
    local arrivals=s.route.trackBuilds and {}
    local function credit(pool,uid,kind,level)
        local parents=s.original[uid]==kind and s.pedigree and s.pedigree[uid]
        if level and level<s.minimum then
            if pool~=free or lost[kind] or carrier and parents then
                young[#young+1]={uid=uid,kind=kind,level=level,parents=parents,spare=pool==free}
            end
            return
        end
        inc(pool,kind)
        if arrivals and pool==gained then
            local list=arrivals[kind] or {}
            list[#list+1],arrivals[kind]=uid,list
        end
        if adults and s.trainingSpare[kind] then adults[uid]=kind end
        if carrier and parents and parents[1] and parents[2] then
            carriers[#carriers+1]={pool=pool,kind=kind,parents=parents,uid=uid}
        end
    end
    for _,m in ipairs(live.monsters) do
        local uid,k=m.id,m.kind
        local known=m.party~=nil or m.reserve~=nil or m.favorite~=nil
        local base=s.original[uid]==k and s.base[uid]
        local assignment=base and s.assigned[uid]
        if base then levels[uid]=m.level end
        if known then
            if team(s.route.scoutPolicy,m) then inc(party,k) end
            if s.route.scoutPolicy.protectFavorite~=false and m.favorite then inc(favorites,k) end
            if not base then
                -- Only request levels for newly acquired copies of a
                -- needed species. Never sample XP for the whole paddock.
                fresh[k]=fresh[k] or {}
                table.insert(fresh[k],uid)
            end
        end
        if blocked[uid] then
            if base and not base.blocked and base.free and base.eligible and (not base.level or base.level>=s.minimum) then inc(moved,k) end
        elseif not base or known and base.eligible and (base.blocked or assignment and not active(assignment.target)) then
            credit(gained,uid,k,m.level or base and base.level)
        elseif known and base.free and base.eligible and not base.blocked then
            credit(free,uid,k,m.level or base.level)
        end
    end
    -- A matching pedigree fills the vacated slot before an ordinary
    -- species claim can spend the very same survivor a second time.
    if carrier then
        for _,m in ipairs(carriers) do
            local slot=carrier(m.parents[1],m.parents[2])
            if (lost[slot] or 0)>0 then
                lost[slot]=lost[slot]-1
                m.pool[m.kind]=m.pool[m.kind]-1
                if arrivals and m.pool==gained then
                    local list=arrivals[m.kind]
                    for i,uid in ipairs(list) do if uid==m.uid then table.remove(list,i);break end end
                end
            end
        end
    end
    -- A spare that was young at scan time can still fill a newly vacant
    -- slot. Only new/returned stock can also pay the original shopping list.
    -- Consume each young pedigree once, after checking all adult carriers.
    local training={}
    if carrier then
        table.sort(young,function(a,b)
            if a.level~=b.level then return a.level<b.level end
            return a.uid>b.uid
        end)
        for i=#young,1,-1 do
            local m=young[i]
            local slot=m.parents and m.parents[1] and m.parents[2] and carrier(m.parents[1],m.parents[2])
            if slot and (lost[slot] or 0)>0 then
                lost[slot]=lost[slot]-1
                training[#training+1]=m
                m.claimed=true
            end
        end
    end
    for _,m in ipairs(young) do
        if not m.claimed and (not m.spare or lost[m.kind]) then
            local pool=m.spare and standby or low
            pool[m.kind]=pool[m.kind] or {}
            table.insert(pool[m.kind],m)
        end
    end
    if arrivals then
        for _,list in pairs(arrivals) do
            if #list>1 then table.sort(list,function(x,y) return x>y end) end
        end
    end
    return {seen=seen,levels=levels,active=active,gained=gained,flags=flags,party=party,fresh=fresh,adults=adults,arrivals=arrivals,
        favorites=favorites,lost=lost,free=free,low=low,blocked=blocked,moved=moved,standby=standby,training=training}
end

-- A suggested spare becomes a real shortage only when the original
-- paddock copy is now protected. Keep the two quantities separate.
function M.promote(s,d,order,add)
    if not next(d.moved) then return end
    local used={}
    for _,row in ipairs(order) do
        local k=row.kind
        if row.mode=="optional" and d.moved[k] and not row.family then
            local before=used[k] or 0
            used[k]=before+row.count
            local n=math.min(used[k],s.spares[k] or 0)-math.max(before,d.free[k] or 0)
            if n>0 then
                row.count=row.count-n
                add({kind=k,name=row.name,mode="required",count=n,location=row.location,
                    mole=row.mole,grade=row.grade,familyName=row.familyName,action=tr("必须抓","Required")},true)
            end
        end
    end
end

-- Resolve only newly vacated slots, using uncommitted paddock spares first.
-- Never run pair search, or reuse another goal's individual, in the field.
function M.replace(s,d,live)
    if not next(d.lost) then return {} end
    local keys,items={},{}
    local function train(m)
        s.watch[m.uid]=true
        items[#items+1]={name=s.db.species[m.kind].name,kind=m.kind,uid=m.uid,count=1,mode="training",
            location="",threshold=s.minimum,action=tr("练到 %d 级","Train to level %d"):format(s.minimum),
            reason="Lv."..m.level}
    end
    for _,m in ipairs(d.training) do train(m) end
    for id,n in pairs(d.lost) do
        local used=math.min(d.free[id] or 0,n)
        d.free[id],d.lost[id]=(d.free[id] or 0)-used,n-used
        -- An incoming copy of the same species can replace an outgoing one
        -- directly, even if there is no place to catch that species.
        local swapped=math.min(d.gained[id] or 0,d.lost[id])
        d.gained[id],d.lost[id]=(d.gained[id] or 0)-swapped,d.lost[id]-swapped
        -- Settle a young replacement before expanding an unscoutable
        -- parent into lower tiers. That UID can fill only one slot.
        for _,pool in ipairs({d.standby,d.low}) do
            local young=pool[id]
            while d.lost[id]>0 and young and #young>0 do
                train(table.remove(young))
                d.lost[id]=d.lost[id]-1
            end
        end
        if d.lost[id]>0 then keys[#keys+1]=id end
    end
    if #keys==0 then return items end
    table.sort(keys)
    local requests,signature={},{}
    for _,id in ipairs(keys) do
        requests[#requests+1]={id=id,n=d.lost[id]}
        signature[#signature+1]=id..":"..d.lost[id]..":"..tostring(live.registered[id])
    end
    local free={}
    for id,n in pairs(d.free) do if n>0 then free[#free+1]=id..":"..n end end
    table.sort(free)
    local key=table.concat(signature,"|").."//"..table.concat(free,"|")
    if not s.replacements or key~=s.replacements.key then
        local items=require("wanted_view").replacements(s.db,live.registered,s.moleDlc,d.free,requests)
        s.replacements={key=key,items=items}
    end
    if #items==0 then return s.replacements.items end
    for _,item in ipairs(s.replacements.items) do items[#items+1]=item end
    return items
end

function M.label(d,row)
    if not d.flags or row.mode=="training" or row.mode=="optional" or row.family then return end
    local team=d.party[row.kind]
    if row.seedInput then
        -- Keep target size and personality actionable. Protection describes
        -- why owned copies cannot pay the request, not how to raise a new one.
        local note=team and tr("队伍保护%d只","Party keeps %d"):format(team)
        if d.favorites[row.kind] then
            note=(note and note.." · " or "")..tr("已收藏","Favorite")
        end
        row.protection=note
    elseif team then
        row.action,row.reason=tr("队伍保护%d只","Party keeps %d"):format(team),tr("另抓","Scout more")
    elseif d.favorites[row.kind] then
        row.action,row.reason=tr("必须抓","Required"),tr("已收藏","Favorite")
    elseif row.partyCount or row.reason==tr("已收藏","Favorite") then
        row.action,row.reason=tr("必须抓","Required"),nil
    end
    row.partyCount=team
end
return M
