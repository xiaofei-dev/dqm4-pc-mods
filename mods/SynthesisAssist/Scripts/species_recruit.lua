-- Advice for paused rare-entry routes. The closure deliberately allows unlimited
-- copies, all levels/ranks and protected parents. A bounded search or a shortage
-- of two copies of a species in stock cannot, by itself, prove a missing source.
local facts=require("species_recipes")
local graph=require("species_route_graph")
local pedigreeSupply=require("pedigree_supply")
local M={}
local catalogue

local function index(map,key,value)
    local list=map[key] or {}
    map[key]=list
    list[#list+1]=value
end

local function carrier(a,b)
    if a>b then a,b=b,a end
    return "@"..a..":"..b
end

local function compile(pulse)
    local c={keys={},users={},pairs={},carriers={},quads={}}
    local function rule(out,a,b)
        -- Duplicates need just one source in the unlimited-count closure.
        local r={out=out,a=a,b=b}
        index(c.users,a,r)
        if b and b~=a then index(c.users,b,r) end
    end
    local function pedigree(a,b)
        local id=carrier(a,b)
        if not c.carriers[id] then
            c.carriers[id]=true
            rule(id,a,b)
        end
        return id
    end
    for i,s in pairs(facts.species) do
        if i%128==0 and pulse then pulse() end
        c.keys[s[1]]=i
        rule(s[2],i)
    end
    for i,r in ipairs(facts.recipes) do
        if i%128==0 and pulse then pulse() end
        local out,a,b,x,y=r[1],r[3],r[4],r[5],r[6]
        if x then
            c.quads[out]=true
            rule(out,pedigree(a,b),pedigree(x,y))
            rule(out,pedigree(a,x),pedigree(b,y))
            rule(out,pedigree(a,y),pedigree(b,x))
        else
            rule(out,a,b)
            -- The shopping lists below expand only ordinary fixed recipes.
            -- Family matches, pedigrees and plus-gated recipes still enter
            -- the proof above but need further checks before promising counts.
            if not r[2] and type(a)=="number" and type(b)=="number" and out~=a and out~=b then
                index(c.pairs,out,{a,b})
            end
        end
    end
    return c
end

local function knownSources(scan,c,parents)
    local seen,queue={},{}
    local function seed(key)
        if key and not seen[key] then
            seen[key]=true
            queue[#queue+1]=key
        end
    end
    local function close()
        local i=1
        while i<=#queue do
            if i%64==0 and scan.input.pulse then scan.input.pulse() end
            for _,r in ipairs(c.users[queue[i]] or {}) do
                if seen[r.a] and (not r.b or seen[r.b]) then seed(r.out) end
            end
            i=i+1
        end
        queue={}
    end
    local ancestry=scan.raw.pedigree or require("species_pedigree").known(scan.raw)
    local unknownPedigree=false
    for i,m in ipairs(scan.raw.monsters) do
        if i%128==0 and scan.input.pulse then scan.input.pulse() end
        local id=parents[m.kind]
        if not id then return end -- unrecognised species may introduce other recipes
        seed(id)
        local p=ancestry[m.id]
        if p then
            local a,b=parents[p[1]],parents[p[2]]
            if not a or not b then return end
            local k=carrier(a,b)
            if c.carriers[k] then seed(k) end
        else
            unknownPedigree=true
        end
    end
    -- A living monster of undocumented ancestry might pair with a future
    -- birth. Current native previews alone cannot disprove that possibility.
    -- Allow every carrier identity here, even across multiple recipes.
    if unknownPedigree then for k in pairs(c.carriers) do seed(k) end end
    close()
    return seen,seed,close,ancestry
end

-- A bundle lists all individuals needed to produce one missing ingredient.
-- Never credit a reachable species as a free copy: its actual individual may
-- be reserved for another branch. An option can replace repeated siblings
-- only by supplying the sum of their counts.
local function packages(c,seen,live,gate,focus,copies)
    local function options(id,depth,anc)
        if not live[id] or seen[id] or anc[id] then return {} end
        local direct={[id]=1}
        if depth==0 or not c.pairs[id] then return {direct} end
        anc[id]=true
        local extra,unique={},{}
        local function combine(a,b)
            local qty={}
            for k,n in pairs(a) do qty[k]=n end
            for k,n in pairs(b) do qty[k]=(qty[k] or 0)+n end
            local keys,total={},0
            for k,n in pairs(qty) do keys[#keys+1]=k;total=total+n end
            if #keys>3 then return end
            table.sort(keys)
            local signature={}
            for _,k in ipairs(keys) do signature[#signature+1]=k..":"..qty[k] end
            local key=table.concat(signature,",")
            if not unique[key] then
                unique[key]=true
                extra[#extra+1]={qty=qty,kinds=#keys,total=total,key=key}
            end
        end
        for _,pair in ipairs(c.pairs[id]) do
            local a,b=pair[1],pair[2]
            if not (a==b and gate[live[id]] and gate[live[id]][1]==live[a]) then
                local left=options(a,depth-1,anc)
                if a==b then
                    for _,p in ipairs(left) do combine(p,p) end
                elseif #left>0 then
                    local right=options(b,depth-1,anc)
                    for _,p in ipairs(left) do for _,q in ipairs(right) do combine(p,q) end end
                end
            end
        end
        anc[id]=nil
        table.sort(extra,function(a,b)
            if a.kinds~=b.kinds then return a.kinds<b.kinds end
            if a.total~=b.total then return a.total<b.total end
            return a.key<b.key
        end)
        local result={direct}
        for i=1,math.min(3,#extra) do result[#result+1]=extra[i].qty end
        return result
    end
    local rows={}
    for _,qty in ipairs(options(focus,4,{})) do
        local items={}
        for id,n in pairs(qty) do items[#items+1]={id=live[id],count=n*copies} end
        table.sort(items,function(a,b) return a.id<b.id end)
        rows[#rows+1]=items
    end
    return rows
end

function M.annotate(scan)
    local goals=scan.wantedRoute and scan.wantedRoute.goals
    if not goals or scan.onlyPairs or scan.resume or not (scan.db and scan.db.species
        and scan.raw and scan.raw.monsters and scan.input) then return end
    local pending={}
    for id,plan in pairs(goals) do
        local f=plan.feasibility
        if plan.manual and (plan.missing or 0)>0 and (not f or not f.impossible or f.sourceMissing) then
            pending[id]=plan
        end
    end
    if not next(pending) then return end
    catalogue=catalogue or compile(scan.input.pulse)
    local c=catalogue
    local parents,live={},{}
    local indexCount=0
    for id,row in pairs(scan.db.species) do
        indexCount=indexCount+1
        if indexCount%128==0 and scan.input.pulse then scan.input.pulse() end
        local key=c.keys[row.catalogId or id]
        if key and not graph.internal(id) then
            parents[id]=key
            if not live[key] or id==facts.species[key][1] or
                (live[key]~=facts.species[key][1] and id<live[key]) then live[key]=id end
        end
    end
    local seen,seed,close,ancestry=knownSources(scan,c,parents)
    if not seen then return end
    local function missing(id) return parents[id] and not seen[parents[id]] end
    local review=false
    for id,plan in pairs(pending) do
        if missing(id) or (plan.unresolved and c.quads[parents[id]]) or
            (plan.feasibility and plan.feasibility.sourceMissing) then review=true end
        for kind in pairs(plan.needs or {}) do
            if missing(kind) or c.quads[parents[kind]] then review=true end
        end
    end
    if not review then return end
    -- Live offers can reveal a four-grandparent birth whose ancestry was not
    -- recorded. Honour all positive evidence before publishing a deficit.
    if scan.species then
        -- pair_search.record indexes each native child here, before pruning
        -- offers for skill and reserve rules. Cost scales with species count.
        for id in pairs(scan.species) do seed(parents[id]) end
    else
        for i,e in ipairs(scan.input.pairs or {}) do
            if i%512==0 and scan.input.pulse then scan.input.pulse() end
            for _,child in ipairs(e.children or {}) do seed(parents[child.species]) end
        end
    end
    close()
    local g=graph.build(scan.db,scan.input.pulse)
    local inventory
    local ordered={}
    for id in pairs(pending) do ordered[#ordered+1]=id end
    -- Price optional purchases only after the other goals have claimed
    -- their verified stock, even when the impossible goal sorts first.
    table.sort(ordered,function(a,b)
        local x,y=pending[a].feasibility,pending[b].feasibility
        local laterX,laterY=x and x.impossible==true or false,y and y.impossible==true or false
        if laterX~=laterY then return laterY end
        return a<b
    end)
    for _,id in ipairs(ordered) do
        local plan=pending[id]
        local materials={}
        local needs=plan.needs or {}
        if plan.feasibility and plan.feasibility.sourceMissing and not next(needs) then
            -- No route was searched. Offer options for absent named parents
            -- of the same direct recipe the goal panel displays.
            needs={}
            for _,slot in ipairs(plan.recipe or (g.rules[id] or {})[1] or {}) do
                if slot~=id and missing(slot) then needs[slot]=(needs[slot] or 0)+1 end
            end
        end
        if plan.unresolved and not next(needs) then needs={[id]=1} end
        local kinds={}
        for kind,count in pairs(needs) do if count>0 then kinds[#kinds+1]=kind end end
        table.sort(kinds)
        for _,kind in ipairs(kinds) do
            local count=needs[kind]
            local options,pedigree={},nil
            if kind~=id and missing(kind) then
                options=packages(c,seen,live,g.gates or {},parents[kind],count)
            end
            if c.quads[parents[kind]] and (not plan.blockers or plan.blockers.missing) then
                local layouts=pedigreeSupply.recipe(g,kind)
                if layouts then
                    if inventory==nil then inventory=pedigreeSupply.context(scan,ancestry) or false end
                    if inventory then
                        pedigree=pedigreeSupply.match(inventory,plan,kind,count,layouts)
                        if pedigree.adviceOnly and #pedigree.missing==0 then pedigree=nil end
                    end
                end
            end
            if #options>0 or pedigree then
                materials[#materials+1]={id=kind,count=count,options=options,pedigree=pedigree}
            end
        end
        table.sort(materials,function(a,b)
            if #a.options~=#b.options then return #a.options>#b.options end
            return a.id<b.id
        end)
        if missing(id) or #materials>0 then
            plan.recruit={targetMissing=missing(id)==true,materials=materials}
        end
    end
end
return M
