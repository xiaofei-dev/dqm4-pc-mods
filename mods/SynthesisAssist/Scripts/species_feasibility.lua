-- Necessary conditions, independent of the route search and its budget.
-- All ranch members are available, including protected and underlevel ones.
-- Relax family ranks, promotion thresholds, SP differences and route conflicts.
-- A successful relaxation is NOT a recipe or permission to spend a parent.
local facts=require("species_recipes")
local graph=require("species_route_graph")
local M={}
local catalogue

local function carrier(a,b)
    if a>b then a,b=b,a end
    return "@"..a..":"..b
end

local function compile(pulse)
    local t={keys={},rules={},pairs={},caps={}}
    local ranks={rank={}}
    local halves={}
    local function rule(out,a,b)
        t.rules[#t.rules+1]={out,a,b}
    end
    for i,s in pairs(facts.species) do
        t.keys[s[1]]=i
        ranks.rank[i]=graph.grade(s[3])
        t.caps[i]=graph.birth(ranks,i,100)
        rule(s[2],i) -- any member of a family
    end
    local function half(a,b)
        local key=carrier(a,b)
        if not t.pairs[key] then
            t.pairs[key]={a,b,can={[a]=true,[b]=true}}
            rule(key,a,b)
        end
        return key
    end
    local function split(out,a,b,c,d)
        local u,v=half(a,b),half(c,d)
        rule(out,u,v)
        halves[#halves+1]={out,t.pairs[u].can,t.pairs[v].can}
    end
    for i,r in ipairs(facts.recipes) do
        local out,a,b,c,d=r[1],r[3],r[4],r[5],r[6]
        if c then
            split(out,a,b,c,d)
            split(out,a,c,b,d)
            split(out,a,d,b,c)
        else
            rule(out,a,b)
        end
        if i%128==0 then pulse() end
    end
    -- The intermediate in a four-grandparent recipe may inherit either
    -- species, be a normal recipe output or itself be a pedigree birth.
    -- Use the lowest rank ceiling among *all* those possibilities.
    local function fits(slot,i) return slot==i or slot==facts.species[i][2] end
    for _,p in pairs(t.pairs) do
        local a,b=p[1],p[2]
        -- As in graph.permits, family recipes use the parents' tiers (B
        -- for B and above), or a promotion above BOTH. Allow all possible
        -- promotions since the future bonus is unknown. A lower tier here
        -- would invent a way to cut the carrier's plus at a low grade cap.
        local u,v=math.min(6,ranks.rank[a]),math.min(6,ranks.rank[b])
        for _,r in ipairs(facts.recipes) do
            if not r[5] and ((fits(r[3],a) and fits(r[4],b)) or (fits(r[3],b) and fits(r[4],a))) then
                local tier=r[2] and graph.grade(r[2])
                if not tier or tier==u or tier==v or (tier>u and tier>v) then p.can[r[1]]=true end
            end
        end
        pulse()
    end
    local changed=true
    while changed do
        changed=false
        for key,p in pairs(t.pairs) do
            local a,b=p[1],p[2]
            for _,r in ipairs(halves) do
                if not p.can[r[1]] and ((r[2][a] and r[3][b]) or (r[2][b] and r[3][a])) then
                    p.can[r[1]],changed=true,true
                end
            end
            local cap=100
            for i in pairs(p.can) do cap=math.min(cap,t.caps[i]) end
            t.caps[key]=cap
        end
        pulse()
    end
    return t
end

-- Each column is an independent optimistic minimum. A binary rule adds
-- individual costs even when both slots ask for the same species. Alternative
-- recipes take minima; a kind is mandatory only if EVERY derivation uses it.
local function relax(states,k,n,level,plus,cap,a,b)
    local s=states[k]
    if not s then
        local need={}
        for i,q in pairs(a) do need[i]=q end
        if b then for i,q in pairs(b) do need[i]=(need[i] or 0)+q end end
        states[k]={n=n,level=level,plus=plus,cap=cap,need=need}
        return true
    end
    local changed=false
    if n<s.n then s.n,changed=n,true end
    if level<s.level then s.level,changed=level,true end
    if plus<s.plus then s.plus,changed=plus,true end
    if cap<s.cap then s.cap,changed=cap,true end
    for i,q in pairs(s.need) do
        local v=(a[i] or 0)+(b and b[i] or 0)
        if v<q then s.need[i],changed=v>0 and v or nil,true end
    end
    return changed
end

local function close(t,seeds,blocked,level,training,pulse)
    local states={}
    for k,s in pairs(seeds) do relax(states,k,s.n,s.level,s.plus,s.cap,s.need) end
    local changed=true
    while changed do
        changed=false
        for i,r in ipairs(t.rules) do
            local k,x,y=r[1],states[r[2]],states[r[3]]
            if x and not blocked[k] then
                if not r[3] then
                    if relax(states,k,x.n,x.level,x.plus,x.cap,x.need) then changed=true end
                elseif y then
                    local plus=math.min(t.caps[k],graph.plus(x,y,level))
                    local cap=math.max(x.cap,y.cap,x.plus,y.plus)
                    if relax(states,k,x.n+y.n,training,plus,cap,x.need,y.need) then changed=true end
                end
            end
            if i%128==0 then pulse() end
        end
    end
    return states
end

local function shortage(s,stock)
    local chosen
    for i,q in pairs(s.need) do
        if q>stock[i] and (not chosen or i<chosen) then chosen=i end
    end
    return chosen
end

-- A single fixed pair may still have a useful, well-defined half to hold
-- while its missing counterpart is acquired. Avoid extending that exception
-- to an arbitrary choice of family member or four-grandparent split.
local function partial(c,name,ids,states,stock,count)
    local rules=c.g.rules[name]
    local r=rules and #rules==1 and rules[1]
    if not r then return end
    local a,b=ids[r[1]],ids[r[2]]
    if not a or not b or (not states[a])==(not states[b]) then return end
    local side=states[a] or states[b]
    if side.n<=count and not shortage(side,stock) then return true end
end

function M.analyze(c,targets,proof)
    local db=c.scan and c.scan.db
    if not db or db.wantedGraph or not db.species or not c.g or not c.g.rank or not targets[1] then return {} end
    local pulse=c.pulse or function() end
    if c.g~=graph.build(db,pulse) then return {} end
    catalogue=catalogue or compile(pulse)
    local t=catalogue
    local ids,names,bound={},{},0
    for name in pairs(c.g.rank) do
        local row=db.species[name]
        local i=row and t.keys[row.catalogId or name]
        if not i or names[i] then return {} end
        ids[name],names[i]=i,name
        bound=bound+1
    end
    -- Negative evidence is safe only for the full catalogue verified against
    -- the game's tables. A partially loaded database or a future table
    -- revision must fall back to normal search, never veto a target.
    if bound~=580 or #facts.recipes~=850 then return {} end
    local seeds,stock,levels={},{},{}
    local unknown,low=nil,{level=100,plus=100}
    local level=c.level or 10
    for uid,m in pairs(c.live) do
        local i=ids[m.kind]
        if not i then return {} end -- unknown species may introduce new recipes
        local lv,plus=math.max(m.level or level,level),m.plus or 0
        levels[#levels+1]=lv
        low.level,low.plus=math.min(low.level,lv),math.min(low.plus,plus)
        stock[i]=(stock[i] or 0)+1
        relax(seeds,i,1,lv,plus,0,{[i]=1})
        local p=c.ancestry and c.ancestry[uid]
        if p then
            local a,b=ids[p[1]],ids[p[2]]
            if not a or not b then return {} end
            local key=carrier(a,b)
            if t.pairs[key] then relax(seeds,key,1,lv,plus,0,{[i]=1}) end
        elseif m.plus~=0 then
            -- Every birth from two legal parents (level >=10) gains at
            -- least +1. Only a confirmed +0 excludes an undocumented birth.
            unknown=unknown or {level=lv,plus=plus}
            unknown.level,unknown.plus=math.min(unknown.level,lv),math.min(unknown.plus,plus)
        end
        if #levels%128==0 then pulse() end
    end
    local count=#levels
    if count==0 then return {} end
    if unknown then
        for key in pairs(t.pairs) do relax(seeds,key,1,unknown.level,unknown.plus,0,{}) end
    end
    table.sort(levels)
    local training=levels[(count+1)//2]
    -- Credit observed non-inherited births even when the static catalogue
    -- has no matching rule. The aggregate may include inherited species.
    local offered={}
    local function native(i)
        offered[i]=true
        relax(seeds,i,2,training,math.min(t.caps[i],graph.plus(low,low,level)),low.plus,{})
    end
    for name in pairs(c.scan.species or {}) do
        local i=ids[name]
        if not i then return {} end
        if not stock[i] then native(i) end
    end
    for name in pairs(c.direct or {}) do
        if ids[name] then native(ids[name])
        elseif not (c.g.carriers and c.g.carriers[name]) then return {} end
    end
    if not c.scan.species and not c.direct then
        for j,e in ipairs(c.scan.input and c.scan.input.pairs or {}) do
            local a,b=c.live[e.a],c.live[e.b]
            for _,child in ipairs(e.children or {}) do
                local name=child.species
                if not ids[name] then return {} end
                if not (a and name==a.kind or b and name==b.kind) then native(ids[name]) end
            end
            if j%256==0 then pulse() end
        end
    end
    local result,blocked={},{}
    if proof then proof.minimumStock={} end
    -- A proved shortage can remove a fictitious alternative to another
    -- stock item. Re-run once to expose that dependence. Stopping early
    -- can miss a proof but never creates a false one.
    for pass=1,2 do
        local states=close(t,seeds,blocked,level,training,pulse)
        for _,name in ipairs(targets) do
            local s=states[ids[name]]
            if not s and graph.canPlan(db,name) and not (result[name] and result[name].impossible) then
                -- Even after relaxing rank and parent restrictions there
                -- is no chain from stock or existing pedigree carriers.
                result[name]={impossible=true,sourceMissing=true,availableParents=count,
                    partial=partial(c,name,ids,states,stock,count)}
            elseif s and not (result[name] and result[name].impossible) then
                local info={minimumParents=s.n,availableParents=count,forecastLevel=training,
                    configuredCap=c.cap,minimumCap=s.cap}
                local key=shortage(s,stock)
                if s.n>count then info.impossible=true end
                if key then
                    info.shortageKind,info.shortageNeed,info.shortageHave=names[key],s.need[key],stock[key]
                    info.impossible=true
                end
                if proof then
                    local required={}
                    for i,q in pairs(s.need) do required[names[i]]=q end
                    proof.minimumStock[name]=not info.impossible and required or nil
                end
                result[name]=info
            end
        end
        if pass==1 then
            for k,s in pairs(states) do
                if not seeds[k] and (s.n>count or shortage(s,stock)) then blocked[k]=true end
            end
            if not next(blocked) then break end
        end
    end
    local cap=c.cap
    if proof and cap and cap<100 and training>level then
        proof.trainingWindow=function(plans)
            require("species_training_window")(t,ids,seeds,blocked,offered,level,cap,pulse,plans)
        end
    end
    return result
end

-- A stalled route can change between batches, letting an old ingredient
-- go back to cleanup. Keep only the stock required by *every* derivation
-- from today's ranch. A successful or partial route owns its exact parents
-- already. A proved shortage uses anchors instead.
function M.protectStock(c,info,wanted,minimum,hold)
    if not minimum then return end
    local allocated,kept={},{}
    for uid in pairs(info.held) do
        local m=c.live[uid]
        if m then kept[m.kind]=(kept[m.kind] or 0)+1 end
    end
    for _,r in ipairs(info.rows) do
        allocated[r.a],allocated[r.b]=r.wantedTarget or true,r.wantedTarget or true
    end
    for _,id in ipairs(wanted) do
        local d=info.goals[id]
        if d and d.manual and (d.missing or 0)>0 and d.feasibility and not d.feasibility.impossible and minimum[id] then
            for kind,q in pairs(minimum[id]) do
                local n=q-(kept[kind] or 0)
                local pool=c.owned[kind] or {}
                -- Count each existing hold once, even across multiple goals.
                -- Never undo a confirmed assignment to make up a shortfall.
                for _,m in ipairs(pool) do
                    if allocated[m.id]==id then n=n-1 end
                end
                for _,m in ipairs(pool) do
                    if n<=0 then break end
                    if c.live[m.id] and not info.held[m.id] and not allocated[m.id] then
                        hold(info,id,m.id,id)
                        kept[kind]=(kept[kind] or 0)+1
                        n=n-1
                    end
                end
            end
        end
    end
end
return M
