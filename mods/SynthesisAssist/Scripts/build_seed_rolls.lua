-- Tighten a custom reference only after a promising training schedule
-- has been found. Keep the six stats of each birth together. If a vector
-- is dominated in every stat, monotone inheritance makes it irrelevant.
local peak=require("build_peak")
local limits=require("build_limits")
local birth=require("build_birth")
local born=require("build_inheritance").born
local forecast=require("build_growth").forecast

local function keep(front,v,weak)
    for j=#front,1,-1 do
        local less,more=false,false
        for i=1,6 do
            if v[i]<front[j][i] then less=true elseif v[i]>front[j][i] then more=true end
        end
        if weak and not less or not weak and not more then return end
        if weak and not more or not weak and not less then table.remove(front,j) end
    end
    front[#front+1]=v
end

return function(a,b,m,last,pulse)
    local rank,size=limits.rank(m.kind),birth.size(m.kind)
    local low,high=math.huge,0
    local bonuses={}
    for _,nature in ipairs(birth.natures) do
        local add={}
        for i=1,6 do
            local cap=peak.limit(m.kind,i,size,m.plus,m.scores[i],nature)
            add[i]=(m.plus*(a.caps[i]+b.caps[i]))//(2*cap)
        end
        bonuses[#bonuses+1]=add
    end
    for _,weak in ipairs({true,false}) do
        local k,bound=weak and "worst" or "best",weak and "low" or "high"
        local left,right=a[k] or {a[bound]},b[k] or {b[bound]}
        -- Fall back to the conservative outer envelope on very large
        -- frontiers. Never report a tighter band from a partial pass.
        if #left*#right>256 then return end
        local front={}
        for _,x in ipairs(left) do for _,y in ipairs(right) do
            if pulse then pulse() end
            for _,add in ipairs(bonuses) do
                local v,cost={},0
                for i=1,6 do
                    local base=born(x[i],y[i],add[i])
                    v[i]=forecast(base,m.caps[i],i,rank,1)
                    if last then cost=cost+(m.caps[i]-v[i]+2)//3 end
                end
                if not last then
                    keep(front,v,weak)
                    if #front>64 then return end
                elseif weak then high=math.max(high,cost)
                else low=math.min(low,cost) end
            end
        end end
        if not last then m[k]=front end
    end
    if last then return low,high end
end
