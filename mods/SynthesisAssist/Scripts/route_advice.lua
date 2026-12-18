-- Read-only hints for one selected route. A source never establishes story
-- progress, DLC ownership, eligibility or permission to consume a monster.
local locale=require("synth_locale")
local paths=require("scout_path")
local tr=locale.t
local M={}

local function place(site)
    local labels={site.region,site.area}
    if site.period=="day" then labels[#labels+1]=tr("白天","Daytime")
    elseif site.period=="night" then labels[#labels+1]=tr("夜晚","Nighttime") end
    if site.how then labels[#labels+1]=site.how end
    return table.concat(labels," · ")
end

local function reason(c,id,plan)
    local why=(plan.reasons or {})[id] or {}
    local policy=c.settings or {}
    local team,favorite,locked=0,false,false
    for _,m in ipairs(c.monsters or {}) do
        if m.kind==id then
            if policy.protectTeam~=false and (m.party or m.reserve) then team=team+1 end
            if policy.protectFavorite~=false and m.favorite then favorite=true end
            if m.completed or (c.blocked or {})[m.id] then locked=true end
        end
    end
    -- This is stock at the last scan, independent of the number still to
    -- catch. A single party member can appear in several targets' reports.
    if team>0 then return tr("队伍保护%d只","Party keeps %d"):format(team),team end
    if favorite then return tr("已收藏","Favorite") end
    if locked or why.locked then return tr("已锁定","Locked") end
    if why.protected then return tr("已保护","Protected parent") end
    if why.allocated then return tr("其他目标预留","Reserved for another goal") end
end

local function entry(c,source,n,plan,optional)
    local id=source.id
    local item={kind=id,count=n,location=""}
    if source.family then
        local name=c.familyName and c.familyName(source.family) or source.family
        local rank=source.rank
        if rank then
            local upper=tonumber(rank:match("^<(%d+)$"))
            local value=upper and "< "..("GFEDCBASX"):sub(upper,upper) or rank
            local label=rank=="B" and tr("B 级以上","Rank B or higher") or tr("%s 级","Rank %s"):format(value)
            name=label.." · "..name
        end
        item.name,item.family,item.rank=name,source.family,rank
    else
        local row=c.db.species[id]
        item.name,item.portraitKind=row.name,id
        if source.mole then
            local grade=c.graph.rank[id]
            item.mole,item.grade,item.familyName=true,("GFEDCBASX"):sub(grade,grade),c.familyName(c.graph.group[id])
            item.location=tr("真回忆的鼹鼠迷宫（DLC）· 选 %s 级 · %s","The Mega Mole Hole (DLC) · Select rank %s · %s"):format(item.grade,item.familyName)
        else
            local sites=require("scout_locations").lookup(row.catalogId or id,locale.current())
            item.location=place(sites[1])
        end
    end
    local what=tr("捕获 %s × %d","Scout %s × %d")
    if plan then
        if optional then
            item.mode,item.action="optional",tr("建议再抓","Suggested")
            item.reason=optional=="allocated" and tr("其他目标预留","Reserved for another goal") or tr("技能预留","Talent reserves")
            what=tr("建议再抓 %s × %d","Optional · Scout %s × %d")
        else
            item.mode,item.action="required",tr("必须抓","Required")
            item.reason,item.partyCount=reason(c,id,plan)
            what=tr("必须捕获 %s × %d","Required · Scout %s × %d")
            if item.partyCount then
                item.action,item.reason=item.reason,tr("另抓","Scout more")
                item.brief=item.name.." · "..item.action.." · "..item.reason.." × "..n
            end
        end
    end
    item.brief=item.brief or what:format(item.name,n)..(item.reason and " · "..item.reason or "")
    item.text=item.brief..(item.location~="" and "  ·  "..item.location or "")
    return item
end

-- The guide, goal and reserve views use the very same list. Each monster
-- appears once with a quantity and a single way to get it.
local function checklist(c,leaves,complete,plan,training,alternatives)
    local items,lines={},{}
    local function push(item)
        items[#items+1],lines[#lines+1]=item,item.text
    end
    for _,r in ipairs(leaves) do push(entry(c,r.source,r.n,plan)) end
    for _,m in ipairs(training or {}) do
        local name=c.db.species[m.kind].name
        local action=tr("练到 %d 级","Train to level %d"):format(m.threshold)
        local level="Lv."..m.level
        local what=name.." · "..level.." → "..action
        push({mode="training",name=name,uid=m.uid,kind=m.kind,portraitKind=m.kind,threshold=m.threshold,
            count=1,action=action,reason=level,brief=what,location="",text=what})
    end
    for _,group in ipairs(alternatives or {}) do
        for _,r in ipairs(group.items) do push(entry(c,r.source,r.n,plan,group.why)) end
    end
    local first=items[1]
    if not first then return nil,complete end
    return {items=items,kind=first.kind,portraitKind=first.portraitKind,brief=first.brief,
        location=first.location,text=table.concat(lines,"\n"),scoutGuide=true,complete=complete}
end

function M.replacements(c,requests)
    local leaves,complete=paths.collect(c,requests)
    local result=checklist(c,leaves,complete,{})
    return result and result.items or {}
end

function M.preview(c,id)
    local owned=(c.stock[id] or 0)>0
    if owned and not paths.source(c,id) and not (c.registered and c.registered[id]) then return end
    return checklist(c,paths.collect(c,{{id=id,n=1}},not owned))
end

local function protectedCopy(c,m)
    local policy=c.settings or {}
    return m.completed or (policy.protectTeam~=false and (m.party or m.reserve))
        or (policy.protectFavorite~=false and m.favorite) or (c.blocked or {})[m.id]
end

local function prepare(c,plan,target)
    if not plan then return end
    local f=plan.feasibility or {}
    if not (plan.manual or f.impossible or (plan.blockers or {}).missing or
        next(plan.training or {}) or next(plan.gateTrainingById or {})) then return end
    local materials=plan.recruit and plan.recruit.materials or {}
    local requests,counts,seen,exact={},{},{},{}
    local practice=require("scout_training")
    local training,optional={},{}
    -- Only the workshop's checked goal policy authorizes spending reserves.
    -- A registered X used by a different route has no preference of its own.
    local policy=(c.route and c.route.scoutPolicy) or c.settings
    local xRoute=policy and policy.xGoals and policy.xGoals[target] and c.registered and not c.registered[target]
    local shortcuts,skip,covered,committed=paths.shortcuts(c,plan,xRoute)
    if committed and c.ledger and c.ledger.claims then
        c.ledger.claims.walked[target]=true
    end
    local function remaining(id,n)
        local ledger=c.ledger
        if not ledger or not ledger.ids[id] then return n-(c.stock[id] or 0) end
        for _,uid in ipairs(ledger.ids[id]) do
            if n<=0 then break end
            if not ledger.used[uid] and (not ledger.held[uid] or ledger.own[uid]) then
                ledger.used[uid],n=true,n-1
            end
        end
        return n
    end
    for _,m in ipairs(materials) do
        if m.pedigree and m.pedigree.missing then exact[m.id]=m.pedigree end
    end
    local function request(id,n)
        if not id or not n or n<=0 then return end
        if not counts[id] then
            counts[id]={id=id,n=0}
            requests[#requests+1]=counts[id]
        end
        counts[id].n=counts[id].n+n
    end
    local function add(id,n,net)
        if not id or not n or n<=0 or seen[id] then return end
        if not (c.db.species[id] or c.graph.rules[id]) then return end
        seen[id]=true
        if not net then
            if (plan.unavailable or {})[id] then return end
            n=remaining(id,n)
            if n<=0 then return end
        end
        n=n-(skip and skip[id] or 0)
        if n<=0 then return end
        local pedigree=exact[id]
        -- A registered parent replaces its entire subtree. Otherwise use
        -- the scan's actual four-grandparent deficits, never all four again.
        if not pedigree or paths.source(c,id) then request(id,n); return end
        for _,part in ipairs(pedigree.missing) do
            -- The matched layout has already counted its assigned copies.
            local assigned=next(pedigree.groups or {}) or next(pedigree.stock or {})
            request(part.id,assigned and part.count or remaining(part.id,part.count))
        end
    end
    -- A feasibility bound can name just one shortage even when several
    -- generations are missing. If the scan never built a branch, obtain
    -- the complete recipe from the target, not just that lower bound.
    if f.impossible and plan.unresolved and not next(plan.needs or {}) and not next(exact)
        and c.graph.rules[target] and c.graph.rank[target] then
        add(target,1,false)
    elseif f.impossible and f.shortageKind and f.shortageNeed and f.shortageHave then
        add(f.shortageKind,f.shortageNeed-f.shortageHave,true)
    end
    if not f.impossible or (f.sourceMissing and #requests==0) then
        if (plan.blockers or {}).missing or next(plan.unavailable or {}) then
            local ids={}
            for id in pairs(plan.needs or {}) do ids[#ids+1]=id end
            table.sort(ids)
            for _,id in ipairs(ids) do
                local blocked=(plan.unavailable or {})[id]
                local why=(plan.reasons or {})[id] or {}
                if blocked and type(blocked)=="number" then
                    -- Remove the covered subtree before choosing which
                    -- otherwise unavailable copies could fill the rest.
                    local left=math.min(math.max(0,plan.needs[id]-(skip and skip[id] or 0)),blocked)
                    if why.training then
                        for _,m in ipairs(practice.eligible(c,plan,id,left)) do
                            training[#training+1]=m
                            left=left-1
                        end
                    end
                    -- Exclusions belong to individuals. A different copy
                    -- in the party cannot turn a suggestion into a deficit.
                    local counts=why.counts
                    for _,tag in ipairs({"reserve","allocated"}) do
                        if left>0 and why[tag] then
                            local n=math.min(left,counts and counts[tag] or left)
                            if tag=="reserve" and xRoute then
                                -- Charge available copies once, retaining any
                                -- real shortfall shared with another goal.
                                request(id,remaining(id,n))
                            else
                                optional[#optional+1]={id=id,n=n,optional=tag}
                            end
                            left=left-n
                        end
                    end
                    if left>0 and (why.protected or why.locked) then
                        request(id,counts and math.min(left,(counts.protected or 0)+(counts.locked or 0)) or left)
                    elseif left>0 and not next(why) then
                        -- A partial proof can mark both siblings missing when
                        -- only one is absent. Charge the living copy exactly
                        -- once, just like other ingredients. Without this its
                        -- UID disappears from both the checklist and the lock.
                        if c.ledger and c.ledger.ids and c.ledger.ids[id] then
                            request(id,remaining(id,left))
                        else
                            -- Older snapshots lack per-copy exclusions.
                            local protected=0
                            for _,m in ipairs(c.monsters or {}) do
                                if m.kind==id and protectedCopy(c,m) then protected=protected+1 end
                            end
                            request(id,math.min(left,protected))
                        end
                    end
                end
                local net=plan.state=="manual" or plan.state=="missing" or type(blocked)=="number"
                if type(blocked)=="number" or (not blocked and (plan.blockers or {}).missing) then
                    add(id,plan.needs[id]-(blocked or 0),net)
                end
            end
        end
        for _,m in ipairs(materials) do add(m.id,m.count,false) end
        if #requests==0 and #materials==0 and not next(plan.needs or {}) and
            (f.sourceMissing or plan.recruit and plan.recruit.targetMissing) then add(target,1,false) end
    end
    for _,r in ipairs(shortcuts or {}) do
        if r.optional then optional[#optional+1]=r
        elseif r.otherSlot then requests[#requests+1]=r else request(r.id,r.n) end
    end
    for _,m in ipairs(practice.pending(c,plan,committed)) do training[#training+1]=m end
    if #requests==0 and #training==0 and #optional==0 then return end
    local leaves,complete=paths.collect(c,requests)
    return {requests=requests,leaves=leaves,complete=complete,shortcuts=shortcuts,covered=covered,
        training=training,optional=optional,plan=plan}
end

-- Suggestions can use only what remains after every goal has paid its
-- real deficits. Do not merge them into the same species' required count.
local function suggestions(c,pending)
    if not pending or not pending.optional[1] then return end
    pending.alternatives={}
    for _,why in ipairs({true,"reserve","allocated"}) do
        local requests={}
        for _,r in ipairs(pending.optional) do
            if r.optional==why then requests[#requests+1]=r end
        end
        if requests[1] then
            local items,complete=paths.collect(c,requests)
            pending.complete=pending.complete and complete
            pending.alternatives[#pending.alternatives+1]={items=items,why=why}
        end
    end
end

local function hint(c,pending)
    local result,complete=checklist(c,pending.leaves,pending.complete,pending.plan,pending.training,pending.alternatives)
    if result and pending.shortcuts then
        result.shortcut=true
        result.complete=result.complete and pending.covered
    end
    if result then return result end
    if complete then
        return {stockReady=true,brief=tr("核对亲本","Check parents"),
            text=tr("牧场已有这一步所需的亲本，先核对配对条件。","The parents for this step are in the paddock. Check the pairing rules.")}
    end
    for _,item in ipairs(pending.requests) do
        local row=c.db.species[item.id]
        if row and paths.gift(c,item.id) then
            return {text=row.name.." · "..tr("联动特典，查看对应活动的领取条件。","Event gift. Check the promotion's redemption requirements."),brief=row.name}
        end
    end
end

local function finish(context,plan,pending)
    if not pending then return end
    local suggestion=hint(context,pending)
    if suggestion and not plan.manual and not suggestion.scoutGuide then return end
    if suggestion then
        suggestion.label=suggestion.scoutGuide and tr("抓怪指引","Scouting guide")
            or tr("下一步","Next step")
        suggestion.nextStep,suggestion.role=true,"warn"
        return suggestion
    end
end

function M.next(context,plan,target)
    local ledger=context.ledger
    if not ledger and next(context.kindByUid or {}) then
        -- A standalone goal view needs the same ownership exclusions as
        -- the batch view, even when expanding an intermediate ingredient.
        local ids,used={},{}
        for _,m in ipairs(context.monsters or {}) do
            if m.id and protectedCopy(context,m) then used[m.id]=true end
        end
        for uid,kind in pairs(context.kindByUid) do
            ids[kind]=ids[kind] or {}
            table.insert(ids[kind],uid)
        end
        for _,members in pairs(ids) do table.sort(members) end
        context.ledger={ids=ids,used=used,held=context.held or {},own=plan and plan.held or {}}
    end
    local pending=prepare(context,plan,target)
    suggestions(context,pending)
    context.ledger=ledger
    return finish(context,plan,pending)
end

-- Defer family choices so even a later goal's fixed species is counted
-- before an earlier goal can spend it as an interchangeable parent.
local function evaluate(c,targets,goals,final,ledger)
    local pulse=c.pulse
    local pending,results={},{}
    c.ledger,c.familyQueue=ledger,{}
    if ledger.field then
        ledger.unlocks={}
        targets=paths.fieldOrder(c,targets)
        if pulse then pulse() end
        paths.pinLineages(c,targets)
        if pulse then pulse() end
    end
    -- Record only the individuals actually charged by this walk. A shortcut
    -- can discard entire branches of the original recipe.
    local seen={}
    if ledger.claims then
        ledger.claims.walked,ledger.claims.owners={},{}
        ledger.claims.recipes,ledger.claims.shortcuts=nil,nil
        for uid in pairs(ledger.used) do seen[uid]=true end
    end
    local function record(id)
        if not ledger.claims then return end
        for uid in pairs(ledger.used) do
            if not seen[uid] then
                seen[uid]=true
                local owners=ledger.claims.owners
                owners[uid]=owners[uid] or {target=id}
            end
        end
    end
    for _,id in ipairs(targets) do
        local plan=goals[id]
        if plan and not final[id] and not (ledger.unlocks and ledger.unlocks[id]) then
            ledger.target=id
            ledger.own=plan.held or {}
            pending[id]=prepare(c,plan,id)
            if pulse then pulse() end
            record(id)
        end
    end
    paths.assignFamilies(c,c.familyQueue)
    if pulse then pulse() end
    c.familyQueue=nil
    for _,id in ipairs(targets) do
        ledger.target=id
        if goals[id] then ledger.own=goals[id].held or {} end
        suggestions(c,pending[id])
        record(id)
        results[id]=finish(c,goals[id],pending[id]) or false
    end
    return results
end

-- A cheap family recipe can quote the same monster for several leaves.
-- Settle the whole inventory before accepting it over direct scouting.
-- Keep both walks isolated, including paid catches from the live tracker.
function M.batch(c,targets,goals,final,ledger)
    if not (ledger.field and c.graph.rank[targets[1]]==9 and #c.monsters>0) then
        return evaluate(c,targets,goals,final,ledger)
    end
    local function copy(t)
        local result={}
        for k,v in pairs(t) do result[k]=v end
        return result
    end
    local function forecast(preferReady)
        local trial=copy(ledger)
        trial.preferReady,trial.used,trial.claims=preferReady,copy(ledger.used),{}
        if ledger.claims and ledger.claims.paid then trial.claims.paid=copy(ledger.claims.paid) end
        local result=evaluate(c,targets,goals,final,trial)
        local catches=trial.claims.incomplete and math.huge or 0
        for _,advice in pairs(result) do
            for _,item in ipairs(advice and advice.items or {}) do
                if item.mode~="training" then catches=catches+item.count end
            end
        end
        return {ledger=trial,result=result,catches=catches}
    end
    local best=forecast(true)
    if best.catches>0 then
        if c.pulse then c.pulse() end
        local direct=forecast(false)
        if direct.catches<best.catches then best=direct end
    end
    c.ledger=best.ledger
    if ledger.claims then
        for k,v in pairs(best.ledger.claims) do ledger.claims[k]=v end
    end
    return best.result
end
return M
