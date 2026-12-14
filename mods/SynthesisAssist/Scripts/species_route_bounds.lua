-- On a small farm track the individual parents required by every known
-- way to supply a species. A concrete route needs at least this many
-- adults, including every UID in its mandatory mask. Alternative routes
-- lower the cost and intersect the masks; siblings must have disjoint UIDs.
return function(c)
    local costs={{},{},{}}
    local must={{},{},{}}
    local bits={}
    local nextBit=1
    for uid in pairs(c.live) do
        bits[uid]=nextBit
        nextBit=nextBit<<1
    end
    local changed=false
    local function offer(mode,id,cost,mask)
        local old=costs[mode][id]
        if not old then
            costs[mode][id],must[mode][id]=cost,mask
            changed=true
        else
            local common=must[mode][id] & mask
            if cost<old or common~=must[mode][id] then
                costs[mode][id],must[mode][id]=math.min(old,cost),common
                changed=true
            end
        end
    end
    for id in pairs(c.full) do
        for _,m in ipairs(c.owned[id] or {}) do
            if not m.future then offer(c.eligible[m.id] and 3 or 2,id,1,bits[m.id]) end
        end
        for _,v in ipairs(c.direct[id] or {}) do
            offer(2,id,2,bits[v.a] | bits[v.b])
        end
    end
    local function inherit(mode,id,from,kind)
        local cost=costs[from][kind]
        if cost then offer(mode,id,cost,must[from][kind]) end
    end
    local function join(id,a,left,b,right)
        local x,y=costs[left][a],costs[right][b]
        if x and y and x+y<=c.population then
            local u,v=must[left][a],must[right][b]
            if u & v==0 then offer(2,id,x+y,u | v) end
        end
    end
    for id in pairs(c.full) do
        inherit(1,id,2,id)
        inherit(1,id,3,id)
    end
    repeat
        changed=false
        for i,id in ipairs(c.g.outputs) do
            if i%128==0 then c.pulse() end
            if c.full[id] then
                for _,r in ipairs(c.rules[id] or {}) do
                    local a,b=r[1],r[2]
                    if not r.promotion then
                        if b then
                            join(id,a,2,b,1)
                            join(id,a,3,b,2)
                        else
                            inherit(2,id,2,a)
                            inherit(3,id,3,a)
                        end
                    end
                end
                inherit(1,id,2,id)
                inherit(1,id,3,id)
            end
        end
    until not changed
    c.bounds,c.must,c.parentBits=costs,must,bits
end
