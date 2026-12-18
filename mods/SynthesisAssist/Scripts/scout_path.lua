-- A read-only source for a missing species. The planner still owns actual
-- individuals, eligibility, native offers and reservations.
local grammar=require("species_route_graph")
local places=require("scout_places").species
local M={}

-- No confirmed field site or dungeon reappearance for the seven event gifts.
-- Distribution partners: https://gamewith.jp/monsters4/589364, 588255,
-- 594309, 589533, 589110, 589111, 589109. Availability is account-specific.
local gifts={["Vジャンキーマ"]="V Jump",["ファミリナイト"]="FamilyMart",["コロコロゴン"]="CoroCoro",
    ["てれびあん"]="Televi-Kun",["ギルティバブル"]="NOPE",["やみつきサタン"]="NOPE",["よくぼうキャット"]="NOPE"}
local redeem={
    ["zh-Hans"]="核对联动兑换码和追加内容，或使用已有个体",
    ["zh-Hant"]="確認合作兌換碼與追加內容，或使用現有個體",
    en="Check the promo code and add-ons or use an existing copy",
    ja="特典コードと追加コンテンツを確認、または手持ちの個体を使用",
    ko="특전 코드와 추가 콘텐츠 확인 또는 보유 개체 사용",
    fr="Vérifiez le code et les extensions ou utilisez un monstre déjà acquis",
    de="Aktionscode und Zusatzinhalte prüfen oder vorhandenes Monster nutzen",
    es="Revisa el código y los complementos o usa un ejemplar que ya tengas",
    it="Verifica il codice e i contenuti aggiuntivi o usa un esemplare già ottenuto",
}
function M.gift(c,id)
    local row=c.db.species[id]
    if row and gifts[row.catalogId or id] then return true end
end

function M.giftHint(db,id)
    local row=db.species[id]
    local partner=row and gifts[row.catalogId or id]
    if partner then
        local language=require("synth_locale").current()
        return (row.name or id).." · "..partner,redeem[language] or redeem.en
    end
end

function M.source(c,id)
    local row=c.db.species[id]
    if not (row and row.name) or grammar.internal(id) then return end
    local key=row.catalogId or id
    -- Registration belongs to the live monster ID. A sighting, translated
    -- name, or an offspring in a plan never counts as a prior recruitment.
    local field=places[key]~=nil
    local g=c.graph
    local mole=c.moleDlc~=false and not gifts[key] and c.registered and c.registered[id]==true
        and g.rank and g.rank[id] and g.group and g.group[id] and c.familyName and c.familyName(g.group[id])~=nil
    if mole then return {id=id,mole=true} end
    if field then return {id=id,field=true} end
end

-- Preserve the actual slot, not just the species of the individual filling
-- it. A four-parent carrier needs the same lineage, while a family slot can
-- accept other species of the required rank.
local function claim(ledger,uid,slot,target)
    ledger.used[uid]=true
    if slot and ledger.claims and ledger.claims.owners then
        ledger.claims.owners[uid]={target=target or ledger.target,slot=slot}
    end
end

-- Read the actual F6 tree, never a reference recipe. A failed live join
-- can be an unnamed pedigree slot. Walk to its first scoutable ancestor
-- starting at the goal, so a single catch replaces the whole subtree.
-- Keep a separate count for each occurrence, even for repeated species.
function M.shortcuts(c,plan,xRoute)
    local flags,steps=plan.blockers or {},plan.branches or {}
    local missing=flags.missing and not (plan.feasibility or {}).impossible and
        (plan.state=="manual" or plan.state=="missing" or xRoute and plan.manual)
    if not (flags.reserve or flags.native or missing) then return end
    local stopped,deficit,direct,skip,extra={},{},{},{},{}
    local hit=plan.blockedStep
    if not (flags.native or flags.reserve and not xRoute) or (hit and hit.reviewed) then hit=nil end
    local function absent(id)
        return missing and (plan.needs or {})[id] and not (plan.unavailable or {})[id]
    end
    local function matches(s)
        return hit and not hit.stalled and s.out==hit.out and
            ((s.a==hit.a and s.b==hit.b) or (s.a==hit.b and s.b==hit.a))
    end
    local function canReplace(id)
        return id and ((c.stock[id] or 0)==0 or (plan.unusableStock or {})[id]) and M.source(c,id)
    end
    -- Even granting the whole paddock's surplus to this one branch,
    -- one descendant cannot carry four trees or two copies of one tree.
    local costs,quota,capacity={},{},{}
    local function load(step,budget)
        -- A future X-route birth may also spend talent reserves. A high
        -- combined load is never a reason to scout its parents again.
        if xRoute then return end
        if step then return costs[step] end
        if not budget then return end
        local counts={}
        for id,n in pairs(budget) do
            if type(n)=="table" then quota[id],counts[id],capacity[id]=n.quota,n.copies,n.tiers
            else quota[id],counts[id]=n,1 end
        end
        return counts
    end
    local function slots(counts)
        local n=0
        for id,count in pairs(counts or {}) do
            if count>quota[id]+(capacity[id] or 1) then return 4 end
            n=n+math.max(0,count-quota[id])
        end
        return n
    end
    local matched,future,relief=false,{},{}
    -- A live lineage or an already scheduled branch belongs to this X
    -- recipe. A missing sibling must not replace that whole subtree with
    -- a DLC catch, or release the inputs the workshop is about to use.
    local scheduled,progress={},{}
    if xRoute then
        for _,row in ipairs(c.rows or {}) do
            if row.wantedTarget and row.a then scheduled[row.a]=true end
        end
    end
    for i,s in ipairs(steps) do
        if xRoute then
            local carriers=c.graph.carriers or {}
            progress[i]=scheduled[s.leftParent] or scheduled[s.rightParent] or
                (s.leftUid and carriers[s.a]) or (s.rightUid and carriers[s.b]) or
                progress[s.leftStep] or progress[s.rightStep]
        end
        local blocked=s.blockedReason=="native" or (not xRoute and s.blockedReason=="reserve")
        local rejected=not xRoute and (s.leftRejected or s.rightRejected)
        if not matched and matches(s) then matched,blocked=true,true end
        direct[i]=blocked
        -- While shopping, include independent branches whose only existing
        -- copy is locked. A scheduled birth alone is not a free copy.
        local locked=(plan.unusableStock or {})[s.out] and M.source(c,s.out)
        stopped[i]=blocked or rejected or locked or stopped[s.leftStep] or stopped[s.rightStep]
        deficit[i]=(s.leftMissing and absent(s.a)) or (s.rightMissing and absent(s.b))
            or deficit[s.leftStep] or deficit[s.rightStep]
        local a,b=load(s.leftStep,s.leftBudget),load(s.rightStep,s.rightBudget)
        local counts={}
        for id,n in pairs(a or {}) do counts[id]=n end
        for id,n in pairs(b or {}) do counts[id]=(counts[id] or 0)+n end
        local cut=blocked or rejected or ((stopped[i] or deficit[i]) and canReplace(s.out))
        if not cut and (s.leftStep or s.rightStep) and slots(counts)>3 then
            -- A descendant already covered by a shopping request must not
            -- trigger a duplicate. A different, overloaded sibling still
            -- needs relief, even when the first subtree has a shortcut.
            local left=not stopped[s.leftStep] and not deficit[s.leftStep] and
                (s.leftSlot or M.source(c,s.a))
            local right=not stopped[s.rightStep] and not deficit[s.rightStep] and
                (s.rightSlot or M.source(c,s.b))
            local x,y=relief[s.leftStep],relief[s.rightStep]
            local best=x and (not y or x.slots>=y.slots) and x or y
            if best and best.slots>math.max(left and slots(a) or 0,right and slots(b) or 0) then
                -- An unregistered intermediate can itself be made from
                -- a registered one. Recruit the subtree that frees the
                -- most slots instead of repeating the same blocked join.
                future[i],stopped[i]=best,true
            elseif left or right then
                future[i]=left and (not right or slots(a)>=slots(b)) and "left" or "right"
                stopped[i]=true
            elseif not stopped[i] and not deficit[i] then
                future[i],stopped[i]="unknown",true
            end
        elseif not cut then
            costs[i]=counts
            if canReplace(s.out) and slots(counts)>0 then
                relief[i]={id=s.out,slots=slots(counts),step=i}
            else
                local x,y=relief[s.leftStep],relief[s.rightStep]
                relief[i]=x and (not y or x.slots>=y.slots) and x or y
            end
        end
    end
    local function replace(id)
        if not canReplace(id) then return false end
        extra[#extra+1]={id=id,n=1}
        return true
    end
    local function covered(i)
        local s=steps[i]
        -- Acquiring this ancestor covers every missing slot below it,
        -- including protected, trainable and quota-limited copies.
        if s.leftMissing and s.a then skip[s.a]=(skip[s.a] or 0)+1 end
        if s.rightMissing and s.b then skip[s.b]=(skip[s.b] or 0)+1 end
        if s.leftStep then covered(s.leftStep) end
        if s.rightStep then covered(s.rightStep) end
    end
    -- A spare relieves the inherited talent load. It is not proof that
    -- this grandparent is missing. Keep it separate from real deficits
    -- even when both requests resolve to the same catch.
    local function alternative(id)
        extra[#extra+1]={id=id,n=1,optional=(c.stock[id] or 0)>0 and not (plan.unusableStock or {})[id]}
    end
    local function spare(ids)
        if not ids then return false end
        -- A replacement is an additional copy. With the DLC off, prefer
        -- a direct field source. Otherwise let collect expand the recipe.
        if ids.both then
            for _,id in ipairs(ids) do alternative(id) end
        else
            local id=ids[1]
            if not M.source(c,id) and M.source(c,ids[2]) then id=ids[2] end
            if ids.directOnly and not M.source(c,id) then return false end
            alternative(id)
        end
        return true
    end
    local bypass,committed={},{}
    -- Remember exactly which occurrences the scouting guide replaced.
    -- Repeated species on other branches still need their own parents.
    local function shortcut(i)
        local ledger=c.ledger
        local claims=ledger and ledger.claims
        if not (claims and ledger.target) then return end
        claims.shortcuts=claims.shortcuts or {}
        local cuts=claims.shortcuts[ledger.target] or {}
        cuts[i]=true
        claims.shortcuts[ledger.target]=cuts
    end
    local function commit(uid,slot,kind)
        local ledger=c.ledger
        if ledger and uid and not ledger.used[uid] then
            claim(ledger,uid,slot or c.graph.carriers and c.graph.carriers[kind] and kind)
            committed[uid]=true
        end
    end
    local function visit(i)
        local s=steps[i]
        if not s then return true end
        if bypass[i] then shortcut(i);covered(i);return true end
        if not progress[i] and (stopped[i] or deficit[i]) and replace(s.out) then shortcut(i);covered(i);return true end
        if type(future[i])=="table" then
            bypass[future[i].step]=true
            extra[#extra+1]={id=future[i].id,n=1}
        end
        -- The other branch may be complete and absent from the shopping
        -- list. Its exact inputs are still committed to this recipe and
        -- cannot also fill one of the remaining interchangeable slots.
        if future[i]~="left" then commit(s.leftUid,s.leftSlot,s.a) end
        if future[i]~="right" then commit(s.rightUid,s.rightSlot,s.b) end
        if not (stopped[i] or deficit[i]) then
            if c.ledger then visit(s.leftStep);visit(s.rightStep) end
            return true
        end
        local function generic(slot,id,missingLeaf,step)
            return slot and ((missingLeaf and absent(id)) or deficit[step]) and not stopped[step]
        end
        local l=generic(s.leftSlot,s.a,s.leftMissing,s.leftStep) or (s.leftSlot and future[i]=="left")
        local r=generic(s.rightSlot,s.b,s.rightMissing,s.rightStep) or (s.rightSlot and future[i]=="right")
        local family=(l or r) and M.familyGap(c,s,l,r)
        if family then
            family.optional=not deficit[i] and (future[i]=="left" or future[i]=="right")
            extra[#extra+1]=family
        end
        local function descend(isFamily,step,id,side)
            if future[i]==side then return true end
            if not (isFamily and family) then return visit(step) end
            if step then covered(step) elseif absent(id) then skip[id]=(skip[id] or 0)+1 end
            return true
        end
        local left,right=descend(l,s.leftStep,s.a,"left"),descend(r,s.rightStep,s.b,"right")
        if future[i]=="unknown" then return false end
        if type(future[i])=="string" and not family then
            alternative(future[i]=="left" and s.a or s.b)
        end
        if not xRoute and s.leftRejected then left=replace(s.a) or spare(s.leftSpares) end
        if not xRoute and s.rightRejected then right=replace(s.b) or spare(s.rightSpares) end
        local own=not direct[i] or spare(s.spares)
        return left and right and own
    end
    local complete=visit(#steps)
    -- A failed final check or a deferred ingredient may have no exported
    -- tree. Never resolve an unnamed carrier to an arbitrary offspring.
    if hit and hit.out and not hit.stalled and not matched then
        if replace(hit.out) then skip[hit.out]=(skip[hit.out] or 0)+1
        else complete=false end
    end
    if #extra>0 then return extra,skip,complete,committed end
    if steps[1] then return nil,nil,nil,committed end
end

-- Family aliases are the graph's authority, including B accepting A/S/X.
-- Keep a stable order for equal-cost assignments and offline replay.
function M.members(g,slot)
    local ids,seen={},{}
    if grammar.familySlot(slot) then
        for _,r in ipairs(g.rules[slot] or {}) do
            local id=r[1]
            if not r[2] and g.rank[id] and not seen[id] then
                ids[#ids+1],seen[id]=id,true
            end
        end
    end
    table.sort(ids,function(a,b)
        if g.rank[a]~=g.rank[b] then return g.rank[a]<g.rank[b] end
        return a<b
    end)
    return ids
end

local function familyLeaf(id,witness)
    local family,rank=grammar.familySlot(id)
    if not family then return witness end
    return {id=id,family=family,rank=rank,cost=witness and witness.cost,
        representative=witness and witness.id}
end

-- Swap the rank condition only when the same output has that alternate
-- recipe. A special fixed cross must never turn into two wildcard parents.
local function otherRule(g,out,a,b)
    local x,u=grammar.familySlot(a)
    local y,v=grammar.familySlot(b)
    if not x or not y or (not u and not v) or (u and v) then return end
    for _,r in ipairs(g.rules[out] or {}) do
        local first,left=grammar.familySlot(r[1])
        local second,right=grammar.familySlot(r[2])
        if not r.promotion and first==x and second==y and left==v and right==u then return r end
    end
end

function M.familyGap(c,s,left,right)
    left,right=left and s.leftSlot,right and s.rightSlot
    if not (left or right) then return end
    if left and right then return {id=left,otherSlot=right,out=s.out,n=1} end
    local slot,kind,uid
    if left then slot,kind,uid=left,s.b,s.rightUid else slot,kind,uid=right,s.a,s.leftUid end
    local other=otherRule(c.graph,s.out,s.leftSlot,s.rightSlot)
    if other then
        for _,id in ipairs(M.members(c.graph,other[left and 2 or 1])) do
            if id==kind then
                local alternative=other[left and 1 or 2]
                local _,rank=grammar.familySlot(alternative)
                if not rank then slot=alternative end
                break
            end
        end
    end
    -- The surviving sibling already occupies one input, even when it is
    -- the same species that could otherwise fill this open family slot.
    if uid and c.ledger then c.ledger.used[uid]=true end
    return {id=slot,out=s.out,n=1}
end

-- A family slot is normally a shopping-list leaf. An X field forecast
-- can also fill it by making a matching monster from stock. Preserve
-- that recipe so the shared ledger charges its actual ingredients.
local function routes(c,spent,preferReady)
    local g=c.graph
    local best={}
    local function ingredient(slot,witness)
        if preferReady and witness.a and witness.cost<100 then return witness end
        return familyLeaf(slot,witness)
    end
    for id in pairs(g.rank) do
        if (c.stock[id] or 0)>0 and not (spent and spent[id]) then
            best[id]={id=id,cost=0,stock=true}
        else
            local node=M.source(c,id)
            if node then
                node.cost=node.field and 100 or 101
                best[id]=node
            end
        end
    end
    for uid,p in pairs(c.pedigree or {}) do
        if c.kindByUid[uid] and p[1] and p[2] and not (preferReady and c.ledger.used[uid]) then
            local slot=grammar.carrier(p[1],p[2])
            if g.carriers[slot] and not (spent and (spent[slot] or spent[c.kindByUid[uid]])) then best[slot]={id=slot,stock=true,cost=0} end
        end
    end
    local changed=true
    while changed do
        changed=false
        for i,out in ipairs(g.outputs) do
            if c.pulse and i%128==1 then c.pulse() end
            local prev=best[out]
            if not prev or prev.a or grammar.familySlot(out) or (preferReady and not prev.stock) then
                for _,r in ipairs(g.rules[out]) do
                    local a,b=best[r[1]],best[r[2]]
                    if a and not r[2] then
                        -- Prefer lower ranks on equal-cost family matches.
                        if not prev or a.cost<prev.cost or a.cost==prev.cost and
                            (g.rank[a.id]<g.rank[prev.id] or g.rank[a.id]==g.rank[prev.id] and a.id<prev.id) then
                            best[out],prev,changed=a,a,true
                        end
                    elseif a and b and not r.promotion and a.id~=out and b.id~=out then
                        -- Do not promise a promotion or a plus-gated recipe
                        -- without seeing the actual parents' levels.
                        local gate=g.gates and g.gates[out]
                        local cost=a.cost+b.cost+2
                        -- A registered intermediate can already be craftable.
                        -- Keep a live lineage too if its missing side costs
                        -- just one catch, as much as the DLC shortcut itself.
                        if preferReady and g.carriers[r[1]] and g.carriers[r[2]]
                            and (a.stock or b.stock) and cost>=100 and cost<200 then cost=100 end
                        if (not prev or cost<prev.cost) and not (gate and a.id==gate[1] and b.id==a.id)
                            and grammar.permits(g,out,a.id,b.id,0) then
                            prev={id=out,a=ingredient(r[1],a),b=ingredient(r[2],b),cost=cost}
                            best[out],changed=prev,true
                        end
                    end
                end
            end
        end
    end
    return best
end
M.routes=routes

local function sourceIndex(c,target)
    if c.sourceDlc~=(c.moleDlc~=false) then
        c.sources,c.xSources,c.sourceDlc=nil,nil,c.moleDlc~=false
    end
    if c.ledger and c.ledger.preferReady and c.graph.rank[target]==9 then
        c.xSources=c.xSources or routes(c,nil,true)
        return c.xSources,true
    end
    c.sources=c.sources or routes(c)
    return c.sources
end

-- Among goals of the same grade process the outer recipe first. Only the
-- subsequent inventory walk can confirm which registrations it covers.
function M.fieldOrder(c,targets)
    if #targets<2 then return targets end
    local result,used={},{}
    local function depends(node,id,seen)
        if not node or seen[node] then return false end
        if node.id==id then return true end
        seen[node]=true
        return depends(node.a,id,seen) or depends(node.b,id,seen)
    end
    local function emit(id)
        if used[id] then return end
        used[id]=true
        for _,other in ipairs(targets) do
            if not used[other] and c.graph.rank[id]==c.graph.rank[other] and
                depends(sourceIndex(c,other)[other],id,{}) then emit(other) end
        end
        result[#result+1]=id
    end
    for _,id in ipairs(targets) do emit(id) end
    return result
end

-- Count all missing leaves of ONE selected recipe per ingredient. Share a
-- stock ledger across sibling branches. Aliases point at the same node, so
-- accumulate their demand before spending any real copies.
local function leaves(roots,families,produced)
    local order,seen,counts={},{},{}
    local function visit(node)
        if seen[node] then return end
        seen[node]=true
        if node.a then
            if not node.b.family then visit(node.b) end
            if not node.a.family then visit(node.a) end
        end
        order[#order+1]=node
    end
    local function add(node,n) counts[node]=(counts[node] or 0)+n end
    for i=#roots,1,-1 do
        local r=roots[i]
        visit(r.node)
        add(r.node,r.n)
    end
    local result={}
    for i=#order,1,-1 do
        local node=order[i]
        if node.a then
            if produced then produced[node.id]=true end
            local a,b=node.a,node.b
            if a.family or b.family then
                families(a.family and a.id or b.id,a.family and b.family and b.id or nil,node.id,counts[node])
            end
            if not a.family then add(a,counts[node]) end
            if not b.family then add(b,counts[node]) end
        else
            result[#result+1]={id=node.id,n=counts[node],stock=node.stock}
        end
    end
    return result
end

-- Price the same field recipes before spending any named ingredients.
-- A newborn needed as an X pedigree must survive another goal that needs
-- only its species. Preserve just the actual number of needed carriers.
function M.pinLineages(c,targets)
    if not next(c.pedigree or {}) or c.graph.rank[targets[1]]~=9 then return end
    local ledger,bySlot,spare,needs=c.ledger,{},{},{}
    for _,m in ipairs(c.monsters) do
        local p=c.pedigree[m.id]
        if not ledger.used[m.id] then spare[m.kind]=(spare[m.kind] or 0)+1 end
        if p and p[1] and p[2] and not ledger.used[m.id] then
            local slot=grammar.carrier(p[1],p[2])
            if c.graph.carriers[slot] then
                bySlot[slot]=bySlot[slot] or {}
                table.insert(bySlot[slot],m)
            end
        end
    end
    if not next(bySlot) then return end
    ledger.lineage={}
    for _,id in ipairs(targets) do
        local root=c.graph.rank[id]==9 and sourceIndex(c,id)[id]
        if root then
            for _,r in ipairs(leaves({{node=root,n=1}},function() end)) do
                if bySlot[r.id] and r.stock then
                    needs[#needs+1]={target=id,pool=bySlot[r.id],count=r.n}
                elseif spare[r.id] then
                    spare[r.id]=spare[r.id]-r.n
                end
            end
        end
    end
    -- Two children with identical ancestors may be different species.
    -- Prefer the one that leaves enough copies for every named input.
    for _,r in ipairs(needs) do
        for _=1,math.min(r.count,#r.pool) do
            local best=1
            for i,m in ipairs(r.pool) do
                if spare[m.kind]>0 then best=i;break end
            end
            local m=table.remove(r.pool,best)
            ledger.lineage[m.id]=r.target
            spare[m.kind]=spare[m.kind]-1
        end
    end
end

-- Settle flexible requirements only after *all* concrete ingredients and
-- pedigree carriers have been charged. A matching can move an earlier
-- flexible request to a spare, but never borrow a different goal's hold.
function M.assignFamilies(c,queue,available)
    if #queue==0 then return end
    local g,ledger=c.graph,c.ledger
    local byKind,pools={},{}
    local function pool(slot)
        if pools[slot] then return pools[slot] end
        local list={}
        for _,kind in ipairs(M.members(g,slot)) do
            if not byKind[kind] then
                local members={}
                local ids=ledger and ledger.ids[kind] or {}
                local n=available and available[kind] or c.stock[kind] or 0
                for i=1,n do
                    local uid=ids[i]
                    if not uid or not ledger.used[uid] then members[#members+1]={uid=uid} end
                end
                byKind[kind]=members
            end
            for _,m in ipairs(byKind[kind]) do list[#list+1]=m end
        end
        pools[slot]=list
        return list
    end
    local ranked,anywhere={},{}
    local function add(r,id,n,alternative,mate,alternateMate)
        local _,rank=grammar.familySlot(id)
        local jobs=rank and ranked or anywhere
        jobs[#jobs+1]={req=r,n=n,id=id,other=alternative,mate=mate,alternateMate=alternateMate}
    end
    for _,r in ipairs(queue) do
        local a,b=r.id,r.otherSlot
        local alt=b and otherRule(g,r.out,a,b)
        if alt then
            local _,rank=grammar.familySlot(a)
            if rank then add(r,a,r.n,alt[2],b,alt[1])
            else add(r,b,r.n,alt[1],a,alt[2]) end
        else
            add(r,a,r.n)
            if b then add(r,b,r.n) end
        end
    end
    local function append(r,slot,n)
        if n>0 then r.append(familyLeaf(slot),n) end
    end
    local catchable={}
    local function canScout(slot)
        if catchable[slot]==nil then
            catchable[slot]=false
            for _,id in ipairs(M.members(g,slot)) do
                if M.source(c,id) then catchable[slot]=true;break end
            end
        end
        return catchable[slot]
    end
    local function assign(jobs,rankedPass)
        local owner={}
        local function place(job,seen)
            if seen[job] then return false end
            seen[job]=true
            -- An own hold cannot help any other goal. Use it before a
            -- shared copy, including when the hold supplies the rank on
            -- the other side. Ranked matches are frozen for the next pass.
            for pass=1,3 do
                for side=1,job.other and 2 or 1 do
                    for _,m in ipairs(pool(side==1 and job.id or job.other)) do
                        local old=owner[m]
                        local held=m.uid and ledger.held[m.uid]
                        if not m.taken and (not held or job.req.own[m.uid])
                            and ((not old and (pass==1 and held or pass==2 and not held))
                                or (pass==3 and old and place(old.job,seen))) then
                            owner[m]={job=job,side=side}
                            return true
                        end
                    end
                end
            end
            return false
        end
        for _,job in ipairs(jobs) do
            while job.n>0 and place(job,{}) do job.n=job.n-1 end
        end
        for m,match in pairs(owner) do
            m.taken=true
            local job=match.job
            if m.uid then claim(ledger,m.uid,match.side==1 and job.id or job.other,job.req.target) end
            job[match.side]=(job[match.side] or 0)+1
        end
        for _,job in ipairs(jobs) do
            local r=job.req
            if not job.other then append(r,job.id,job.n)
            elseif rankedPass then
                if job[1] then add(r,job.mate,job[1]) end
                if job[2] then add(r,job.alternateMate,job[2]) end
                -- Neither side could supply the specified rank. Use an
                -- existing lower-rank parent on either side before asking.
                if job.n>0 then
                    -- A depleted rank may have no recruitable species in
                    -- this save. Use the reciprocal rule when only one
                    -- side can actually supply the missing rank.
                    local a,b=canScout(job.id),canScout(job.other)
                    if a~=b then
                        append(r,a and job.id or job.other,job.n)
                        add(r,a and job.mate or job.alternateMate,job.n)
                    else add(r,job.mate,job.n,job.alternateMate,job.id,job.other) end
                end
            else
                append(r,job.mate,(job[1] or 0)+job.n)
                append(r,job.alternateMate,job[2] or 0)
                append(r,job.id,job.n)
            end
        end
    end
    assign(ranked,true)
    assign(anywhere,false)
end

function M.collect(c,requests,previewOnly)
    local g=c.graph
    local items,byId={},{}
    local function append(source,n)
        local item=byId[source.id]
        if not item then
            item={source=source,n=0}
            items[#items+1],byId[source.id]=item,item
        end
        item.n=item.n+n
    end
    local available,spent,usedCarrier={},{},{}
    -- Selected goals share a ledger. Catalogue previews use independent
    -- copies and must not spend anything from the goal list.
    local ledger=c.ledger
    local queue=c.familyQueue or {}
    local function families(id,other,out,n)
        queue[#queue+1]={id=id,otherSlot=other,out=out,n=n,append=append,own=ledger and ledger.own or {},
            target=ledger and ledger.target}
    end
    local function free(uid)
        return not ledger or (not ledger.used[uid] and
            (not ledger.lineage or not ledger.lineage[uid] or ledger.lineage[uid]==ledger.target) and
            (not ledger.held[uid] or ledger.own[uid]))
    end
    if ledger then
        for uid,kind in pairs(c.kindByUid) do
            if not free(uid) then available[kind]=math.max(0,(available[kind] or c.stock[kind] or 0)-1) end
        end
    end
    local function stock(id)
        if available[id]==nil then available[id]=c.stock[id] or 0 end
        return available[id]
    end
    local unresolved=false
    local produced=ledger and ledger.field and {}
    local pending={}
    if ledger and ledger.planned then
        local remaining={}
        for _,r in ipairs(requests) do
            local birth=ledger.planned[r.id]
            if birth and not ledger.used[birth] and r.n>0 then
                ledger.used[birth]=true
                available[r.id]=math.max(0,stock(r.id)-1)
                if r.n>1 then remaining[#remaining+1]={id=r.id,n=r.n-1} end
            else remaining[#remaining+1]=r end
        end
        requests=remaining
    end
    for _,r in ipairs(requests) do
        local source=M.source(c,r.id)
        if grammar.familySlot(r.id) then
            families(r.id,r.otherSlot,r.out,r.n)
        elseif source then
            append(source,r.n)
        elseif g.outputs and g.rank then
            -- A protected, non-scoutable parent can return to the paddock.
            -- Pay for that parent before expanding it into lower tiers.
            local n=r.n
            local claims=ledger and ledger.claims
            if claims then
                claims.expanded=claims.expanded or {}
                claims.expanded[r.id]=(claims.expanded[r.id] or 0)+n
                local paid=claims.paid
                if paid and paid[r.id] then
                    local use=math.min(n,paid[r.id])
                    n,paid[r.id]=n-use,paid[r.id]-use
                end
            end
            if n>0 then pending[#pending+1]={id=r.id,n=n} end
        else unresolved=true end
    end
    local best,preferReady
    if #pending>0 then best,preferReady=sourceIndex(c,ledger and ledger.target) end
    while #pending>0 do
        local roots,retry={},{}
        local function reprice(id,n)
            if previewOnly or spent[id] then unresolved=true; return end
            spent[id]=true
            retry[#retry+1]={id=id,n=n}
        end
        for _,r in ipairs(pending) do
            local node=best[r.id]
            if not node then unresolved=true
            elseif node.stock and node.id==r.id then
                -- Root quantities already have the paddock copies deducted.
                reprice(r.id,r.n)
            else
                local root={node=node,n=r.n}
                roots[#roots+1]=root
                -- The recipe DAG is immutable. Keep only the roots used
                -- here so the detail view needn't guess a cheaper recipe.
                local claims=ledger and ledger.claims
                if claims and ledger.target then
                    claims.recipes=claims.recipes or {}
                    local list=claims.recipes[ledger.target] or {}
                    list[#list+1]=root
                    claims.recipes[ledger.target]=list
                end
            end
        end
        local batch=leaves(roots,families,produced)
        -- A monster used as a four-grandparent carrier cannot simultaneously
        -- supply an ordinary species slot. Debit carriers before other leaves.
        for _,r in ipairs(batch) do
            if g.carriers[r.id] then
                local ids={}
                for uid,p in pairs(c.pedigree or {}) do
                    if not usedCarrier[uid] and free(uid) and c.kindByUid[uid] and p[1] and p[2]
                        and grammar.carrier(p[1],p[2])==r.id then ids[#ids+1]=uid end
                end
                -- Respect lineage pins first, then the field inventory's
                -- adult-first order even for goals without automatic pins.
                local pinned=ledger and ledger.lineage
                if #ids>1 and ledger and ledger.field and not ledger.carrierOrder then
                    ledger.carrierOrder={}
                    for i,m in ipairs(c.monsters) do ledger.carrierOrder[m.id]=i end
                end
                table.sort(ids,function(a,b)
                    if pinned and pinned[a]~=pinned[b] then return pinned[a]~=nil end
                    if ledger and ledger.carrierOrder then return ledger.carrierOrder[a]<ledger.carrierOrder[b] end
                    return a<b
                end)
                for _,uid in ipairs(ids) do
                    local kind=c.kindByUid[uid]
                    if r.n==0 then break end
                    if stock(kind)>0 then
                        usedCarrier[uid],available[kind],r.n=true,available[kind]-1,r.n-1
                        if ledger then claim(ledger,uid,r.id) end
                    end
                end
                if r.n>0 then reprice(r.id,r.n) end
            end
        end
        for _,r in ipairs(batch) do
            if not g.carriers[r.id] then
                local n=r.n
                if r.stock then
                    local use=math.min(n,stock(r.id))
                    available[r.id],n=available[r.id]-use,n-use
                    if ledger and use>0 then
                        for _,uid in ipairs(ledger.ids[r.id] or {}) do
                            if free(uid) then
                                ledger.used[uid],use=true,use-1
                                if use==0 then break end
                            end
                        end
                    end
                end
                if n>0 then
                    local source=M.source(c,r.id)
                    if source then append(source,n) else reprice(r.id,n) end
                end
            end
        end
        -- Only reprice a depleted, non-scoutable intermediary. Each pass
        -- permanently removes at least one credit. Never mutate the graph.
        pending=retry
        if #pending>0 then best=routes(c,spent,preferReady) end
    end
    if not c.familyQueue then M.assignFamilies(c,queue,not ledger and available or nil) end
    if unresolved and ledger and ledger.claims then ledger.claims.incomplete=true end
    if produced and not unresolved then
        -- Registration is shared, physical copies are not. A goal that
        -- this exact walk will unlock never needs its own second recipe.
        for id in pairs(produced) do ledger.unlocks[id]=true end
        for _,item in ipairs(items) do ledger.unlocks[item.source.id]=true end
    end
    return items,not unresolved
end
return M
