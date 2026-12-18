-- A scouting example for a replacement partner. Only freeStock is spendable.
-- In particular, neither registration nor the body being rebuilt is stock.
local grammar=require("species_route_graph")
local paths=require("scout_path")
local locale=require("synth_locale")
local M={}
local groups={"slime","dragon","nature","beast","material","demon","undead","unknown"}
local function familyName(group)
    for i,key in ipairs(groups) do
        if key==group then return require("build_peak_text")()[3][i] end
    end
end

-- One context per scan. Most field updates only need a direct scouting
-- location, so defer building the reverse recipe index until a cross is needed.
function M.context(db,raw,moleDlc)
    return {db=db,registered=raw and raw.registered,moleDlc=moleDlc,familyName=familyName}
end

local function sourceView(c,id,row)
    local graph=c.graph
    if not graph then
        graph={rank={[id]=grammar.grade(row.rank)},group={[id]=grammar.entryFamily(c.db,id)}}
    end
    return {db=c.db,graph=graph,registered=c.registered,moleDlc=c.moleDlc,
        familyName=c.familyName or familyName,stock={},pulse=c.pulse}
end

local function index(c,view,direct)
    local key=direct and "parentDirect" or "parentIndex"
    local cache=c[key]
    if cache and cache.stock==c.freeStock and cache.registered==c.registered and cache.dlc==c.moleDlc then
        view.graph=cache.graph
        return cache
    end
    local g=c.graph or grammar.build(c.db,c.pulse)
    if not (g.rules and g.rank and g.outputs and g.group and g.carriers) then return end
    view.graph=g
    if direct then
        -- Price concrete catches and family slots first. A retained donor
        -- and a compatible mate usually need no intermediate recipe search.
        local slots={}
        for _,id in ipairs(g.outputs) do
            if grammar.familySlot(id) then slots[#slots+1]=id end
        end
        view.graph=setmetatable({outputs=slots},{__index=g})
    end
    view.stock=c.freeStock or {}
    local best=paths.routes(view)
    view.graph,view.stock=g,{}
    cache={graph=g,best=best,stock=c.freeStock,registered=c.registered,dlc=c.moleDlc,groups={}}
    if not direct and not next(c.freeStock or {}) then cache.fresh=best end
    for slot,node in pairs(best) do
        local family,rank=grammar.familySlot(slot)
        if family and not rank then cache.groups[family]=node end
    end
    c[key]=cache
    return cache
end

-- A catch has no specified ancestry. It can still supply a new copy to
-- retain in a cross, or the species can come from a matching regular recipe.
local function pedigree(index,id,pairs)
    local best,g=index.best,index.graph
    local choice
    local function retain(group)
        local other=index.groups[group]
        -- A family slot can point back at the only copy of the species
        -- being retained. Use a distinct available family member first.
        if other and other.id==id and other.stock and index.stock[id]==1 then
            local alternate
            for kind,n in next,index.stock do
                if kind~=id and n>0 and g.group[kind]==group and best[kind] and best[kind].stock
                    and (not alternate or kind<alternate.id) then alternate=best[kind] end
            end
            return alternate or other
        end
        return other
    end
    local function consider(a,b)
        if not (a and b) then return end
        local cost=a.cost+b.cost+2
        if not choice or cost<choice.cost then choice={id=id,a=a,b=b,cost=cost} end
    end
    for _,pair in ipairs(pairs) do
        local x,y=groups[pair[1]] or pair[1],groups[pair[2]] or pair[2]
        if x and y then
            if x==g.group[id] then consider(best[id],retain(y))
            elseif y==g.group[id] then consider(best[id],retain(x)) end
            for _,r in ipairs(g.rules[id] or {}) do
                local a,b=best[r[1]],best[r[2]]
                if a and b and not r.promotion then
                    local left,right=g.group[a.id],g.group[b.id]
                    if (left==x and right==y or left==y and right==x)
                        and grammar.permits(g,id,a.id,b.id,0) then consider(a,b) end
                end
            end
        end
    end
    return choice
end

-- Stable identity selection for ordinary leaves and lineage carriers.
function M.prefer(m,old)
    if not old then return true end
    if m.level~=old.level then return m.level>old.level end
    local plus,previous=m.plus or 0,old.plus or 0
    if plus~=previous then return plus>previous end
    return m.id<old.id
end

-- For a four-grandparent output, a pair of virtual carriers has no
-- concrete family. Use the same real retained/intermediate witnesses
-- as the dual-lineage planner. A loose copy cannot replace a carrier.
local function exact(c,index,id,families)
    local g=index.graph
    local special
    for _,r in ipairs(g.rules[id] or {}) do
        if g.carriers[r[1]] and g.carriers[r[2]] then special=true;break end
    end
    if not special then return end
    local peak=require("build_peak")
    local map=peak.families(c.db)
    local kind,f=peak.catalogKey(id,map),peak.family(map,id)
    if not f then return end
    if not c.nativeKeys then
        c.nativeKeys={}
        for k in pairs(g.rank) do
            local key=peak.catalogKey(k,map)
            local old=c.nativeKeys[key]
            if not old or k==key or old~=key and k<old then c.nativeKeys[key]=k end
        end
    end
    local function carrier(out,a,b,except)
        if not (out and a and b) then return end
        local eligible
        for _,m in ipairs(c.freeCopies or {}) do
            local p=m.parents
            if m.id~=except and m.kind==out and p and (p[1]==a and p[2]==b or p[1]==b and p[2]==a)
                and M.prefer(m,eligible) then
                eligible=m
            end
        end
        if eligible then
            return {id=out,stock=true,cost=0,uid=eligible.id}
        end
        local x,y=index.best[a],index.best[b]
        if x and y and (out==a or out==b or grammar.permits(g,out,a,b,0)) then
            return {id=out,a=x,b=y,cost=x.cost+y.cost+2}
        end
    end
    local function number(k)
        if type(k)=="number" and groups[k] then return k end
        for i,key in ipairs(groups) do if key==k then return i end end
    end
    local keys,pick=c.nativeKeys
    for _,pair in ipairs(families) do
        local left,right=number(pair[1]),number(pair[2])
        if left and right then
            local mask=(1<<left)|(1<<right)
            for _,r in ipairs(require("build_limits").partnerRecipes(mask,1<<f)) do
                local t=r.ancestors
                if t and r.output==kind then
                    local a=carrier(keys[r.inputs[1]],keys[t[1]],keys[t[2]])
                    local b=carrier(keys[r.inputs[2]],keys[t[3]],keys[t[4]],a and a.uid)
                    if a and b and (not a.uid or a.uid~=b.uid) and (not pick or a.cost+b.cost<pick.cost) then
                        pick={id=id,a=a,b=b,cost=a.cost+b.cost,
                            ancestors={keys[t[1]],keys[t[2]],keys[t[3]],keys[t[4]]}}
                    end
                end
            end
        end
    end
    return pick
end

local function guide(view,root,cache)
    local species=view.db.species
    local function name(node)
        local row=species[node.representative or node.id]
        if row then return row.name end
        if node.a and node.b then
            local a,b=name(node.a),name(node.b)
            if a and b then return "("..a.." × "..b..")" end
        end
    end
    local result={kind=root.id,name=name(root),cost=0,steps=0,items={},used={},exact={}}
    local used,requests,order=result.used,{},{}
    local first
    local function visit(node,tree)
        if not node then return end
        if node.family then node=tree[node.representative] end
        if not node then return end
        local id=node.id
        if node.stock then
            if (used[id] or 0)<(cache.stock[id] or 0) then
                if node.uid then
                    if result.exact[node.uid] then return end
                    result.exact[node.uid]=id
                end
                used[id]=(used[id] or 0)+1
                return true
            end
            if node.uid then return end
            -- The index prices species, not individuals. A repeated leaf
            -- must acquire a second copy instead of spending the first twice.
            cache.fresh=cache.fresh or paths.routes(view)
            return visit(cache.fresh[id],cache.fresh)
        end
        if node.a then
            if not visit(node.a,tree) or not visit(node.b,tree) then return end
            result.steps=result.steps+1
            if node==root or not first and species[id] then
                local a,b,out=name(node.a),name(node.b),name(node)
                if not (a and b and out) then return end
                local text=a.." × "..b.." → "..out
                if not first and not view.graph.carriers[node.a.id] and not view.graph.carriers[node.b.id] then
                    result.nextParents={node.a.representative or node.a.id,node.b.representative or node.b.id}
                    result.nextKind=id
                    if node.ancestors then result.nextUids={node.a.uid,node.b.uid} end
                end
                first=first or text
                if node==root then
                    result.recipe=text
                    if not view.graph.carriers[node.a.id] and not view.graph.carriers[node.b.id] then
                        result.parents={node.a.representative or node.a.id,node.b.representative or node.b.id}
                        -- Credit only the ancestors actually built by this recipe.
                        -- A captured or stocked leaf conveys no ancestry guarantee.
                        result.grandparents={}
                        for i,part in ipairs({node.a,node.b}) do
                            if part.family then part=tree[part.representative] end
                            if part and part.a then
                                for j,ancestor in ipairs({part.a,part.b}) do
                                    local id=ancestor.representative or ancestor.id
                                    if species[id] then result.grandparents[2*(i-1)+j]=id end
                                end
                            end
                        end
                    end
                end
            end
        else
            if not requests[id] then order[#order+1]=id end
            requests[id]=(requests[id] or 0)+1
            result.cost=result.cost+1
        end
        return true
    end
    if not visit(root,cache and cache.best) then return end
    local lines={}
    if root.ancestors then
        result.grandparents=root.ancestors
        for i,part in ipairs({root.a,root.b}) do
            local a,b=species[root.ancestors[2*i-1]],species[root.ancestors[2*i]]
            local step=a.name.." × "..b.name.." → "..species[part.id].name
            if part.uid then step=step.." #"..part.uid end
            if step~=first then lines[#lines+1]=step end
        end
    end
    if first and first~=result.recipe then table.insert(lines,1,first.." …") end
    if result.recipe then lines[#lines+1]=result.recipe end
    for _,id in ipairs(order) do
        if not paths.source(view,id) then return end
        local preview=require("route_advice").preview(view,id)
        local item=preview and preview.items[1]
        if not item or item.location=="" then return end
        item.count=requests[id]
        item.brief=locale.t("捕获 %s × %d","Scout %s × %d"):format(item.name,item.count)
        item.text=item.brief.." · "..item.location
        result.items[#result.items+1]=item
        if #result.items<=2 then lines[#lines+1]=item.text
        elseif #result.items==3 then lines[#lines+1]="…" end
    end
    local item=result.items[1]
    result.location=item and item.location
    result.brief=item and item.text or first
    result.text=table.concat(lines,"\n")
    return result
end

-- With no prior pairing there is no verified partner to price. Give a
-- real, directly recruitable example for the flexible family ingredient.
-- Rank examples by the requested stats at the same neutral small profile.
-- Never turn this example into an exact species requirement.
function M.family(c,keys,spec,pulse)
    local peak=require("build_peak")
    local allowed={}
    for _,k in ipairs(keys) do allowed[k]=true end
    local choice,score
    local n=0
    for id,row in pairs(c.db.species) do
        local family=grammar.entryFamily(c.db,id)
        if allowed[family] and row.name and row.name~="" then
            local key=row.catalogId or id
            local main=peak.limit(key,spec.focus,"S",0,0,"普通")
            local side=spec.secondary and peak.limit(key,spec.secondary,"S",0,0,"普通")
            local value=main and main+(side or 0)
            if value and (not score or value>score or value==score and id<choice)
                and paths.source(sourceView(c,id,row),id) then
                choice,score=id,value
            end
        end
        n=n+1
        if pulse and n%128==0 then pulse() end
    end
    if choice then return M.lookup(c,choice) end
end

function M.lookup(c,id,families)
    local row=c and c.db and c.db.species and c.db.species[id]
    if not row or not row.name or row.name=="" or grammar.internal(id) then return end
    if families and not families[1] then return end
    local view=sourceView(c,id,row)
    if families then
        local direct=index(c,view,true)
        if not direct then return end
        local pair=pedigree(direct,id,families)
        if pair then
            local result=guide(view,pair,direct)
            if result then return result end
        end
    else
        local direct=paths.source(view,id)
        if direct then return guide(view,direct) end
    end
    local cache=index(c,view)
    if not cache then return end
    local root=cache.best[id]
    if families then
        root=pedigree(cache,id,families) or exact(c,cache,id,families)
    elseif root and root.stock then
        cache.fresh=cache.fresh or paths.routes(view)
        root=cache.fresh[id]
        if root then return guide(view,root,{best=cache.fresh}) end
    end
    if root then return guide(view,root,cache) end
end

return M
