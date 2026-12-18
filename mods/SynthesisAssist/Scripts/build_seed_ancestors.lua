-- Optimistic, finite closure for nested four-ancestor recipes. A legal
-- tree starts with retention or ordinary children. Each further ancestor
-- recipe can add a child only after both intermediate outputs are known.
-- Do not constrain earlier ranks, training levels or individual ownership.
local catalog=require("species_recipes")
local outputs
local function key(x,y) return math.min(x,y)*1024+math.max(x,y) end
local function build(pulse)
    local rows,partitions={},{}
    local function pair(x,y)
        local k=key(x,y)
        if rows[k] then return rows[k] end
        local set={list={},x=x,y=y}
        local function matches(id,s) return id==s or catalog.species[id][2]==s end
        for _,r in ipairs(catalog.recipes) do
            if not r[5] and ((matches(x,r[3]) and matches(y,r[4])) or
                (matches(y,r[3]) and matches(x,r[4]))) then set[r[1]]=true end
        end
        set[x],set[y]=true,true
        rows[k]=set
        if pulse then pulse() end
        return set
    end
    for _,r in ipairs(catalog.recipes) do
        if r[5] then
            local a,b,c,d=r[3],r[4],r[5],r[6]
            partitions[#partitions+1]={r[1],pair(a,b),pair(c,d)}
            partitions[#partitions+1]={r[1],pair(a,c),pair(b,d)}
            partitions[#partitions+1]={r[1],pair(a,d),pair(b,c)}
        end
    end
    local changed
    repeat
        changed=false
        for _,s in pairs(rows) do
            for _,rule in ipairs(partitions) do
                local id,l,r=rule[1],rule[2],rule[3]
                if not s[id] and (l[s.x] and r[s.y] or l[s.y] and r[s.x]) then
                    s[id],changed=true,true
                end
            end
        end
    until not changed
    for _,s in pairs(rows) do
        for id in pairs(s) do if type(id)=="number" then s.list[#s.list+1]=id end end
        table.sort(s.list)
    end
    return rows
end
return function(x,y,pulse)
    if not outputs then outputs=build(pulse) end
    return outputs[key(x,y)].list
end
