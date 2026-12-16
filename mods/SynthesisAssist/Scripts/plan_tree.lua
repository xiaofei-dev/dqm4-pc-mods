-- Reconstruct one selected goal from the checked F6 branches, not from
-- species alone. Two occurrences of the same species may have different
-- owners, pedigrees, recipes, levels and even different acquisition methods.
local graph=require("species_route_graph")
local M={}

local function slotFor(m,slot)
    if graph.familySlot(slot) or type(slot)=="string" and slot:sub(1,2)=="\0p" then return slot end
    -- plan.held sometimes names the offspring for the reserve inspector.
    -- An actual inventory slot must name its parent, not the offspring.
    return m.kind
end

local function branch(route,goal)
    local plans=route.goals or {}
    local plan=plans[goal] or {}
    local steps=plan.branches or {}
    if steps[#steps] and steps[#steps].out==goal then return plan,#steps,goal end
    -- The scan can count one embedded registration toward two goals. Only
    -- the embedded subtree belongs on the second page, not its owner's root.
    for owner in pairs(plan.shared or {}) do
        local other=plans[owner] or {}
        local shared=other.branches or {}
        for i=#shared,1,-1 do
            if shared[i].out==goal then return other,i,owner end
        end
    end
    return plan,nil,goal
end

M.branch=branch

-- A species can also be its own descendant. Only the living individual's
-- recorded parents establish a four-grandparent slot.
function M.lineageSlot(c,uid)
    local parents=uid and c.pedigree and c.pedigree[uid]
    if parents and parents[1] and parents[2] and c.kindByUid[uid] then
        return graph.carrier(parents[1],parents[2])
    end
end

-- Before F6, prefer the legal grouping with the most known offspring.
-- This is display-only. It cannot reserve a parent or change a scanned plan.
function M.reference(c,goal)
    local g=c.graph
    local best,ids,score=nil,nil,0
    for _,rule in ipairs(g.rules[goal] or {}) do
        local left,right=rule[1],rule[2]
        if g.carriers[left] and g.carriers[right] then
            if not c.lineages then
                c.lineages={}
                for uid in pairs(c.pedigree or {}) do
                    local key=M.lineageSlot(c,uid)
                    if key then
                        local list=c.lineages[key] or {}
                        list[#list+1]=uid
                        c.lineages[key]=list
                    end
                end
                for _,list in pairs(c.lineages) do
                    table.sort(list,function(a,b) return tostring(a)<tostring(b) end)
                end
            end
            local a=(c.lineages[left] or {})[1]
            local b=(c.lineages[right] or {})[left==right and 2 or 1]
            local n=(a and 1 or 0)+(b and 1 or 0)
            if n>score then best,ids,score=rule,{a,b},n end
            if n==2 then break end
        end
    end
    return best,ids
end

local function forGoal(row,goal,plan)
    return row.species==goal or row.wantedTarget==goal or (row.alsoTargets and row.alsoTargets[goal])
        or (plan.shared and plan.shared[row.species])
end

-- Kept independent of both the renderer and the recipe forecast: the scan
-- uses this function before assigning ordinary pairs. No inferred recipe
-- may reserve an arbitrary extra copy of a species.
local function inventory(raw,goal,route,selected,claims)
    local byId,materials,others,offers={},{},{},{}
    local suppliers={}
    local original=(route.goals or {})[goal] or {}
    local plan,root,owner=branch(route,goal)
    local policy=route.scoutPolicy or {}
    local owners=claims.owners or {}
    local walked=claims.walked and claims.walked[owner]
    local cuts=claims.shortcuts and claims.shortcuts[owner] or {}
    for _,m in ipairs(raw.monsters or {}) do
        if m.id and m.kind then byId[m.id]=m end
    end
    for id,p in pairs(route.goals or {}) do
        if id~=goal and id~=owner then
            for uid in pairs(p.held or {}) do others[uid]=true end
        end
    end
    local final
    for _,r in ipairs(selected or route.rows or {}) do
        if r.a and r.b and r.species then
            if forGoal(r,goal,original) then
                offers[#offers+1]=r
                if r.species==goal then final=r end
            elseif r.wantedTarget then
                others[r.a],others[r.b]=true,true
            end
        end
    end
    local function bind(uid,slot,scheduled)
        local m=byId[uid]
        if not m or m.completed or others[uid] or (route.blocked or {})[uid] then return end
        if (policy.protectTeam~=false and (m.party or m.reserve))
            or (policy.protectFavorite~=false and m.favorite) then return end
        local claim=owners[uid]
        if claim and claim.target~=goal and claim.target~=owner then return end
        if not scheduled and walked and not claim then return end
        materials[uid]=slotFor(m,(claim and claim.slot) or slot or materials[uid])
    end
    local function pair(r)
        local a,b=byId[r.a],byId[r.b]
        local x,y
        if a and b then
            local p,q=(raw.pedigree or {})[r.a],(raw.pedigree or {})[r.b]
            if p and q and p[1] and p[2] and q[1] and q[2] then
                local l,rslot=graph.carrier(p[1],p[2]),graph.carrier(q[1],q[2])
                local rec=plan.recipe or {}
                if (l==rec[1] and rslot==rec[2]) or (l==rec[2] and rslot==rec[1]) then x,y=l,rslot end
            end
        end
        bind(r.a,x,true)
        bind(r.b,y,true)
    end
    if final then
        pair(final)
    else
        for _,r in ipairs(offers) do pair(r) end
        if owner==goal then
            for uid,claim in pairs(owners) do
                if claim.target==goal then bind(uid,claim.slot) end
            end
        end
        local seen={}
        local function descend(i)
            local s=i and plan.branches[i]
            if not s or seen[i] or cuts[i] then return end
            seen[i]=true
            if s.leftForecast then suppliers[s.leftForecast]=true end
            if s.rightForecast then suppliers[s.rightForecast]=true end
            bind(s.leftUid,s.leftSlot or s.a)
            bind(s.rightUid,s.rightSlot or s.b)
            descend(s.leftStep)
            descend(s.rightStep)
        end
        descend(root)
        if owner==goal then
            for uid,slot in pairs(plan.held or {}) do
                if not materials[uid] then bind(uid,slot,plan.failedInputs and plan.failedInputs[uid]) end
            end
        end
    end
    return {goal=goal,materials=materials,byId=byId,offers=offers,plan=plan,root=root,owner=owner,
        suppliers=suppliers}
end

-- A shared future child has no living UID. Its own checked tree supplies
-- the parents, not a second walk through the catalogue. Keep the local
-- inventories separate so a sibling can't borrow one of those parents.
local function checkedTrees(raw,goal,route,selected,claims,charged)
    local seen,all={},{}
    local function visit(id)
        if seen[id] then return end
        seen[id]=true
        local view=inventory(raw,id,route,selected,claims)
        for uid,slot in pairs(view.materials) do
            all[uid]=slot
            if charged then charged[uid]=id end
        end
        for supplier in pairs(view.suppliers) do
            local plan=(route.goals or {})[supplier]
            if plan and not (raw.registered or {})[supplier] then
                view.suppliers[supplier]=visit(supplier)
            else view.suppliers[supplier]=nil end
        end
        return view
    end
    return visit(goal),all
end

function M.materials(raw,db,goal,route,selected,claims,charged)
    if not (raw and db and goal and route) or (raw.registered or {})[goal] then return {} end
    local _,slots=checkedTrees(raw,goal,route,selected,claims or route.scoutClaims or {},charged)
    return slots
end

local families={
    slime={"史莱姆系","Slime family"},dragon={"龙系","Dragon family"},
    nature={"自然系","Nature family"},beast={"魔兽系","Beast family"},
    material={"物质系","Material family"},demon={"恶魔系","Demon family"},
    undead={"僵尸系","Undead family"},unknown={"？？？系","??? family"},
}
local ranks="GFEDCBASX"
local function familyLabel(tr,family,rank)
    local pair=families[family]
    if not pair then return end
    local name=tr(pair[1],pair[2])
    if not rank then return name end
    local upper=tonumber(rank:match("^<(%d+)$"))
    local code=upper and "< "..ranks:sub(upper,upper) or (rank=="B" and "B–X" or rank)
    return name.." ("..code..")"
end

-- Build an acyclic, shareable projection. Equivalent unfilled branches
-- may repeat hundreds of times in a new save. Never merge two distinct
-- living individuals or re-use a single UID in two recipe slots.
local function reconstruct(c,raw,goal,route,plan,root,owner,claims,options)
    local g,tr,paths=c.graph,c.tr,require("scout_path")
    local assigned,used,byParent={}, {}, {}
    -- Keep an explicit UID for its exact side of the cross. In particular
    -- a missing left slot mustn't borrow the right sibling's only copy.
    local fixed={}
    for _,step in ipairs(plan.branches or {}) do
        if step.leftUid then fixed[step.leftUid]=true end
        if step.rightUid then fixed[step.rightUid]=true end
    end
    for _,r in ipairs(c.offers) do fixed[r.a],fixed[r.b]=true,true end
    local available,previewSpent=0,0
    for _,m in ipairs(raw.monsters or {}) do
        local slot=c.materials[m.id]
        if slot and not fixed[m.id] then
            assigned[slot]=assigned[slot] or {}
            assigned[slot][#assigned[slot]+1]=m.id
            available=available+1
        end
    end
    local function entry(slot,state,kind)
        kind=kind or slot
        local species=c.db.species[kind]
        local name,portrait
        if species and species.name and type(kind)=="string" and not kind:find("%z") then
            name,portrait=species.name,kind
        elseif g.carriers[slot] then name=tr("子代","Offspring")
        else name=familyLabel(tr,graph.familySlot(slot)) end
        return {name=name or tr("待核对","To verify"),slot=slot,kind=portrait,state=state}
    end
    local function live(uid,slot)
        local m=c.byId[uid]
        local carrier=g.carriers[slot]
        if not m or used[uid] then return end
        local met=carrier and M.lineageSlot(c,uid)==slot
        if not (c.materials[uid] or c.preview and (met or m.kind==slot)) then return end
        used[uid]=true
        if c.preview then previewSpent=previewSpent+1 end
        if c.materials[uid] and not fixed[uid] then available=available-1 end
        local locked=options.locked and options.locked[uid] or route.treeLocksByUid and route.treeLocksByUid[uid]
        local held=locked or (route.held or {})[uid] or (route.taskSlots or {})[uid]
        local item=entry(slot,held and "held" or "owned",m.kind)
        item.uid,item.level,item.locked=uid,m.level,locked and true or nil
        item.owned=c.stock[m.kind]
        local level=(plan.gateTrainingById or {})[uid] or plan.minLevel or (route.scoutPolicy or {}).minLevel or 10
        if m.level and m.level<level then item.threshold=level end
        if carrier then
            item.lineageMet=met or nil
            local parents=c.pedigree[uid] or carrier
            if parents[1] and parents[2] then
                item.first=entry(parents[1],"history")
                item.second=entry(parents[2],"history")
            end
        end
        return item
    end
    local function take(slot)
        for _,uid in ipairs(assigned[slot] or {}) do
            if not used[uid] then return live(uid,slot) end
        end
        -- A reference recipe still consumes physical copies. One owned
        -- intermediate cannot close two branches or serve twice as a
        -- grandparent carrier. These credits never create actual locks.
        if c.preview then
            for _,uid in ipairs(c.reference.slots[slot] or {}) do
                if not used[uid] then return live(uid,slot) end
            end
        end
    end
    local function selected(r,slot)
        if not r then return end
        local a,b=c.byId[r.a],c.byId[r.b]
        if not a or not b or used[r.a] or used[r.b] or not (c.materials[r.a] and c.materials[r.b]) then return end
        if r.species~=slot and graph.carrier(a.kind,b.kind)~=slot then return end
        local x,y=a.kind,b.kind
        local left,right=c.pedigree[r.a],c.pedigree[r.b]
        if left and right and left[1] and left[2] and right[1] and right[2] then
            local l,v=graph.carrier(left[1],left[2]),graph.carrier(right[1],right[2])
            for _,rule in ipairs(g.rules[r.species] or {}) do
                if (rule[1]==l and rule[2]==v) or (rule[1]==v and rule[2]==l) then x,y=l,v;break end
            end
        end
        local result=entry(slot,"batch",r.species)
        result.first,result.second=live(r.a,x),live(r.b,y)
        return result
    end
    for _,r in ipairs(c.offers) do
        if r.species==goal then
            local final=selected(r,goal)
            if final then return final end
        end
        byParent[r.a],byParent[r.b]=r,r
    end
    -- Prefer the exact compact DAG charged by the task ledger. A depleted
    -- stock intermediary can have another charged recipe on a later pass.
    local recipes={}
    for _,r in ipairs((claims.recipes or {})[owner] or {}) do
        recipes[r.node.id]=r.node
    end
    local defaults,seen,memo=c.preview and c.reference.defaults,{},{}
    local function default(slot)
        if not defaults then
            defaults=(g.outputs and g.rank and paths.routes(c)) or {}
            if c.preview then c.reference.defaults=defaults end
        end
        return defaults[slot]
    end
    local function fallback(slot)
        for _,rule in ipairs(g.rules[slot] or {}) do
            if rule[2] and not rule.promotion and not seen[rule[1]] and not seen[rule[2]] then return rule end
        end
    end
    local work=0
    local function project(slot,n,source)
        if not slot or seen[slot] then return entry(slot,"unknown") end
        local key=source or slot
        local unassigned,before=available==0,previewSpent
        if unassigned and memo[key] then return memo[key] end
        if n>64 or work>8192 then c.truncated=true;return entry(slot,"unknown") end
        work=work+1
        if (slot~=goal or options.build) and not (source and source.a) then
            local item=take(slot)
            if item then return item end
        end
        local family=graph.familySlot(slot)
        if family then return entry(slot,c.preview and "reference" or "scout") end
        local preferred=recipes[slot] or source
        local rule=slot==goal and plan.recipe
        local result
        if not rule and not (preferred and preferred.a) and paths.source(c,slot) then
            result=entry(slot,c.preview and "reference" or "scout")
        else
            local node=preferred or not rule and default(slot)
            if node and node.a and node.b then rule={node.a.id,node.b.id} end
            seen[slot]=true
            local recipe=rule or g.carriers[slot] or fallback(slot)
            if recipe and recipe[1] and recipe[2] then
                local state=(c.preview or not rule and not g.carriers[slot]) and "reference" or "later"
                result=entry(slot,state)
                result.first=project(recipe[1],n+1,node and node.a)
                result.second=project(recipe[2],n+1,node and node.b)
            else result=entry(slot,"unknown") end
            seen[slot]=nil
        end
        if unassigned and before==previewSpent then memo[key]=result end
        return result
    end
    local steps=plan.branches or {}
    local cuts=(claims.shortcuts or {})[owner] or {}
    local visited={}
    local function walk(i,slot,n)
        local s=i and steps[i]
        if i and (visited[i] or n>64) then return entry(slot,"unknown") end
        if i and cuts[i] then return entry(slot,"scout") end
        if not s then return project(slot,n) end
        visited[i]=true
        local function child(side,kind)
            local slot=s[side.."Slot"] or kind
            local supplier=s[side.."Forecast"]
            if supplier then
                local view=c.suppliers[supplier]
                if not view then return entry(slot,"unknown") end
                c.suppliers[supplier]=nil
                return c.render(view)
            end
            local row=byParent[s[side.."Parent"]]
            if row then
                local node=selected(row,kind)
                if node then return node end
            end
            local uid=s[side.."Uid"]
            local actual=live(uid,slot)
            if actual then return actual end
            local index=s[side.."Step"]
            if index then return walk(index,kind,n+1) end
            if not uid or not c.byId[uid] then
                for _,r in ipairs(c.offers) do
                    local node=selected(r,kind)
                    if node then return node end
                end
            end
            return project(slot,n+1)
        end
        local result=entry(slot,"later")
        result.first=child("left",s.a)
        result.second=child("right",s.b)
        return result
    end
    if c.preview then
        local recipe,ids=M.reference(c,goal)
        -- Match the recipe shown in the catalogue, including for species
        -- also found in the field. A build may instead recruit that species.
        if not recipe and not options.build then recipe=(g.rules[goal] or {})[1] end
        if recipe and recipe[1] and recipe[2] then
            local item=entry(goal,"reference")
            -- Preassign both sides before a missing sibling can use the
            -- other carrier as an ordinary species in its own recipe.
            local first,second=live(ids and ids[1],recipe[1]),live(ids and ids[2],recipe[2])
            seen[goal]=true
            item.first=first or project(recipe[1],2)
            item.second=second or project(recipe[2],2)
            return item
        end
    end
    return walk(root,goal,1)
end

-- Number the tree breadth-first; the same number appears on the card and
-- in the branch list. Multiplicities are accumulated over the DAG in
-- dependency order so a repeated grandparent is never counted just once.
local function enumerate(root)
    local normalized,byKey,order={},{},{}
    local function visit(node)
        if normalized[node] then return normalized[node] end
        if node.first then node.first,node.second=visit(node.first),visit(node.second) end
        local key=table.concat({node.slot or "",node.state,node.kind or "",node.uid or "",
            node.first and node.first.index or 0,node.second and node.second.index or 0},"\1")
        if not byKey[key] then
            node.index,node.amount=#order+1,0
            order[node.index],byKey[key]=node,node
        end
        normalized[node]=byKey[key]
        return byKey[key]
    end
    root=visit(root)
    local steps,incomplete=0,false
    root.amount=1
    for i=#order,1,-1 do
        local node=order[i]
        if node.state=="unknown" then incomplete=true end
        if node.first then
            node.first.amount=node.first.amount+node.amount
            node.second.amount=node.second.amount+node.amount
            if not node.uid then steps=steps+node.amount end
        end
    end
    local list={root}
    root.number=1
    for _,node in ipairs(list) do
        for _,child in ipairs({node.first,node.second}) do
            if child.first and not child.number then
                child.number=#list+1
                list[#list+1]=child
            end
        end
    end
    return list,steps,incomplete
end

local function pages(c,root)
    local tr=c.tr
    local labels={
        batch=tr("本批产出","This batch"),held=tr("已预留","Reserved"),owned=tr("持有","Owned"),
        later=tr("待合成","To synthesize"),scout=tr("待捕获","To scout"),
        history=tr("已用亲本","Past parent"),unknown=tr("待核对","To verify"),
        reference=tr("参考配方","Example recipe"),
    }
    local function status(node)
        if node.lineageMet then return tr("血统已满足","Lineage met") end
        if node.threshold then return "Lv."..node.level.." → "..node.threshold end
        if node.locked then return tr("已锁定","Locked") end
        if node.state=="owned" then return labels.owned.." "..node.owned end
        return labels[node.state]
    end
    local function marker(node)
        return node.number and ("#%d  "):format(node.number) or ""
    end
    local function quantity(node)
        return node.amount>1 and ("  ×%d"):format(node.amount) or ""
    end
    local function picture(node,depth)
        local item={name=node.name,state=node.state,uid=node.uid,kind=node.kind,owned=node.owned,
            lineageMet=node.lineageMet,
            amount=node.amount,branch=node.number,locked=node.locked,level=node.level,threshold=node.threshold,
            caption=(depth==1 and "" or marker(node))..status(node)..quantity(node)}
        if node.first and depth<3 then
            item.first=picture(node.first,depth+1)
            item.second=picture(node.second,depth+1)
        end
        return item
    end
    local function details(node)
        local text=marker(node)..node.name.."  ·  "..status(node)
        if node.uid then
            if node.lineageMet and node.threshold then text=text.."  ·  Lv."..node.level.." → "..node.threshold end
            if (node.threshold or node.lineageMet) and node.locked then text=text.."  ·  "..tr("已锁定","Locked") end
            if node.level and not node.threshold then text=text.."  ·  Lv."..node.level end
            text=tr("%s（个体编号 %s）","%s (ID %s)"):format(text,node.uid)
        elseif node.state=="scout" and node.kind and require("scout_path").source(c,node.kind) then
            local guide=require("route_advice").preview(c,node.kind)
            if guide and guide.location then text=text.."  ·  "..guide.location end
        end
        return text
    end
    local branches,steps,incomplete=enumerate(root)
    local result={rows={},materials=c.materials,count=0,steps=steps,truncated=c.truncated,incomplete=incomplete}
    if c.countOnly then return result end
    for _ in pairs(result.materials) do result.count=result.count+1 end
    for _,node in ipairs(branches) do
        local grade=(c.graph.rank or {})[node.kind]
        local rank=grade and ranks:sub(grade,grade)
        local label=marker(node)..node.name..quantity(node)
        local brief,sections=status(node),{}
        if node.first then
            local a,b=node.first,node.second
            brief=a.name.." × "..b.name
            local title=node.uid and labels.history or tr("直接所需的亲本","Direct parents")
            sections[1]={label=title,text=details(a).."\n"..details(b)}
        else
            sections[1]={label=brief,text=details(node)}
        end
        if c.preview then
            sections[2]={label=labels.reference,text=tr("扫描牧场后显示实际配对和材料。",
                "Scan the paddock to see the planned pairs and their ingredients.")}
        elseif node.uid or (node.first and (node.first.uid and node.first.first or node.second.uid and node.second.first)) then
            sections[2]={label=tr("四体合成配方","Four-grandparent recipe"),
                text=tr("同一编号指向同一分支。已用亲本只显示血统，无需再抓。",
                    "Matching numbers refer to the same branch. Past parents show ancestry only. No need to scout them again.")}
        end
        local row={id="branch-"..node.number,number=node.number,heading=label,label=label,brief=brief,
            amount=node.amount,portraitKind=node.kind,grade=grade,rank=rank,cells={{text=rank or ""}},
            routePicture=node.first and picture(node,1) or nil,sections=sections,actions={}}
        result.rows[#result.rows+1]=row
    end
    return result
end

function M.build(raw,db,goal,route,selected,claims,options)
    options,route=options or {},route or {}
    if not (raw and db and db.species and db.species[goal]) or (not options.build and (raw.registered or {})[goal]) then
        return {rows={},materials={},steps=0,count=0}
    end
    claims=claims or route.scoutClaims or {}
    local tree,materials=checkedTrees(raw,goal,route,selected,claims)
    tree.countOnly=options.countOnly
    local tr=require("synth_locale").t
    local g=graph.build(db)
    if not (g.carriers and g.rules) then
        -- Incomplete catalogue snapshots can still display the known pairs.
        g=setmetatable({carriers=g.carriers or {},rules=g.rules or {}},{__index=g})
    end
    local function render(c)
        c.db,c.graph,c.tr,c.render=db,g,tr,render
        c.registered,c.moleDlc=raw.registered or {},options.moleDlc
        c.kindByUid,c.stock,c.pedigree={},{},options.pedigree or raw.pedigree or {}
        c.preview=not (route.goals and route.goals[c.goal])
        c.familyName=function(group,rank) return familyLabel(tr,group,rank) end
        for uid,m in pairs(c.byId) do
            if c.materials[uid] or c.preview then
                c.kindByUid[uid]=m.kind
                c.stock[m.kind]=(c.stock[m.kind] or 0)+1
            end
        end
        if c.preview then
            -- The optional cache lives on a single roster snapshot. Reuse
            -- only the index and grammar, never the credits of another row.
            c.reference=options.reference or {}
            if not c.reference.slots then
                local slots={}
                local function index(slot,uid)
                    local ids=slots[slot] or {}
                    ids[#ids+1]=uid
                    slots[slot]=ids
                end
                for uid,kind in pairs(c.kindByUid) do
                    index(kind,uid)
                    local carrier=M.lineageSlot(c,uid)
                    if carrier then index(carrier,uid) end
                end
                for _,ids in pairs(slots) do
                    table.sort(ids,function(a,b) return tostring(a)<tostring(b) end)
                end
                c.reference.slots=slots
            end
            c.lineages=c.reference.slots
        end
        local node=reconstruct(c,raw,c.goal,route,c.plan,c.root,c.owner,claims,options)
        if c.truncated then tree.truncated=true end
        return node
    end
    local node=render(tree)
    tree.materials=materials
    return pages(tree,node)
end

return M
