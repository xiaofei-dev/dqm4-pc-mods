-- Advisory only. Young materials never enter the adult pool used for
-- synthesis. The next F6 after training prices their actual six stats.
local peak=require("build_peak")
local inherit=require("build_inheritance")
local replay=require("build_seed_replay")
local M={}

function M.profile(m,map,step)
    local base=inherit.base(m,map)
    if not base then return end
    local rank=require("build_limits").rank(m.kind,map)
    local parents={peak.catalogKey(m.parents[1],map),peak.catalogKey(m.parents[2],map)}
    local caps,values={},{}
    for i=1,6 do
        local score=peak.score(i,m.parents,m.grandparents,map)
        local cap=peak.limit(step.kind,i,step.size,m.plus,score,step.nature)
        if not cap then return end
        caps[i]=cap
        -- At birth we know the remaining growth. Mid-level curves are
        -- unknown: reject only if even the capped result would not fit.
        values[i]=m.level==1 and require("build_growth").forecast(math.min(base[i],cap),cap,i,rank,1) or cap
    end
    return {id=m.id,kind=step.kind,level=100,parents=parents,plus=m.plus,caps=caps,low=values,high=values}
end

-- A new child can replace a whole subtree. In particular the birth of
-- step 12 consumes 10 and 11, so the first missing step may now be 9.
-- Look back down that branch before asking for any of its ingredients.
function M.find(p,slot,route,pool,body,free,pulse)
    local r,key=require("build_seed_band").reference(p,slot)
    local path,choices={},{}
    local row={buildSlot=slot,buildTarget=p.builds[slot].species,buildFinal=false}
    for i=route.first,#r.steps-1 do
        local step=r.steps[i]
        if i==route.first or path[step.left] or path[step.right] then
            path[i]=true
            for _,m in ipairs(pool) do
                if m.level and m.level<100 and m.parents and m.parents[1] and m.parents[2]
                    and free(m) and (route.spine[i]==true)==(m==body)
                    and peak.catalogKey(m.kind,p.buildFamilies)==step.kind then
                    row.species,row.seedStep=m.kind,i
                    if require("build_seed_step").placed(p,row,m) then
                        choices[#choices+1]={m=m,index=i}
                    end
                end
            end
        end
    end
    table.sort(choices,function(a,b)
        if a.index~=b.index then return a.index>b.index end
        if a.m.level~=b.m.level then return a.m.level>b.m.level end
        return a.m.id<b.m.id
    end)
    for n=1,#choices do
        if pulse then pulse() end
        local m,i=choices[n].m,choices[n].index
        local v=M.profile(m,p.buildFamilies,r.steps[i])
        if v then
            local _,high=replay.range(key,r,setmetatable({[i]=v},{__index=route.picked}),route.cache)
            if high and high<=r.high then return m,i end
        end
    end
end

return M
