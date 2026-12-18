-- A maximal family score can have several witnesses. In particular,
-- two low-grade parents cannot be promoted to every higher grade with
-- the same enhancement. Keep other legal grades in the final recipe.
local rules=require("species_route_graph")
local peak=require("build_peak")
local ranks=require("synthesis_priorities")
local forecast=require("build_growth").forecast
local family={}
for _,s in pairs(require("species_recipes").species) do
    family[s[1]]=peak.family(nil,s[1])
    family[s[2]]=family[s[1]]
end

local function candidates(g,lists,slot,fits,pulse)
    local buckets,results={},{}
    local function add(k,a,b)
        local code=family[k]*100+math.min(a,b)*10+math.max(a,b)
        local group=buckets[code]
        if not group then group={};buckets[code]=group end
        if #group<2 and group[1]~=k then
            group[#group+1]=k
            results[#results+1]={kind=k,pair={a,b},family=family[k]}
        end
    end
    local function parent(s) return family[s] or family[rules.familySlot(s)] end
    for i,k in ipairs(lists[0]) do
        if i%64==0 then pulse() end
        if fits(g,slot,k) then
            for f=1,8 do add(k,family[k],f) end
            for _,r in ipairs(g.rules[k] or {}) do
                local a,b=parent(r[1]),parent(r[2])
                if a and b then add(k,a,b) end
            end
        end
    end
    return results
end

return function(g,lists,goal,t,focus,secondary,fits,pulse)
    local slots,choices,seen,stats={},{},{},{}
    local function list(slot)
        if not slots[slot] then slots[slot]=candidates(g,lists,slot,fits,pulse) end
        return slots[slot]
    end
    local function values(k)
        if stats[k] then return stats[k] end
        local out={}
        for i=1,6 do out[i]=peak.limit(k,i,"L",ranks.cap(g.rank[k]),6,"普通") end
        stats[k]=out
        return out
    end
    local function consider(x,y)
        local a,b=x.kind,y.kind
        if math.max(ranks.cap(g.rank[a]),ranks.cap(g.rank[b]))+20<goal.cap then return end
        local u,v,l,r=x.pair[1],x.pair[2],y.pair[1],y.pair[2]
        local bonus=u~=v and u~=l and u~=r and v~=l and v~=r and l~=r and 2 or 0
        local function score(i)
            local function point(f) return peak.included(i,f) and 1 or 0 end
            return 2*(point(x.family)+point(y.family))+point(u)+point(v)+point(l)+point(r)+bonus
        end
        if score(focus)~=t.score or secondary and score(secondary)~=t.secondary then return end
        local key=table.concat({a,b,u,v,l,r},"/")
        if seen[key] then return end
        seen[key]=true
        local left,right=values(a),values(b)
        local gap=0
        for i=1,6 do
            local c=peak.limit(goal.kind,i,goal.size,goal.cap,score(i),goal.nature)
            local need=4*(c-forecast(0,c,i,goal.rank,1))
            gap=gap+math.max(0,need-left[i]-right[i])
        end
        choices[#choices+1]={a=a,b=b,left=x.pair,right=y.pair,gap=gap,key=key}
    end
    for _,r in ipairs(g.rules[goal.kind] or {}) do
        if not g.carriers[r[1]] then
            local left,right=list(r[1]),list(r[2])
            for _,x in ipairs(left) do
                pulse()
                for _,y in ipairs(right) do consider(x,y) end
            end
        end
    end
    table.sort(choices,function(a,b)
        if a.gap~=b.gap then return a.gap<b.gap end
        return a.key<b.key
    end)
    return choices
end
