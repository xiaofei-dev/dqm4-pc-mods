-- Run from the Synthesis Assist Scripts directory with Lua 5.4 or use
-- tests/test_seed_band_replay.py. This module is never loaded by the game.
-- A replay establishes the range for a specific stat route. It does not
-- establish a bound across different training schedules or prove that the
-- player has these founders, their desired talents or the adjustment items.
local peak=require("build_peak")
local limits=require("build_limits")
local growth=require("build_growth")
local ranks=require("synthesis_priorities")
local inherit=require("build_inheritance")
local natures={"普通","頑張り屋","情熱家","勇敢","負けず嫌い","積極的","冷静",
    "命知らず","猪突猛進","楽天家","人情家","気まぐれ","高飛車"}
-- GameWith reports the species' initial size, independent of parent sizes.
-- https://gamewith.jp/monsters4/590812 (メルトア) and /590797 (メタルスライム).
local birthSize={
    ["メルトア"]="L",["メタルスライム"]="S",["ゴールデンスライム"]="S",
    ["ワンワンダック"]="S",["ドラキー"]="S",["ミリエラ"]="S",["キャット・リベリオ"]="S",
}

local function caps(m,size,nature)
    local out={}
    for i=1,6 do out[i]=assert(peak.limit(m.kind,i,size,m.plus,m.scores[i],nature)) end
    return out
end
local function node(kind,plus,parents,grandparents,size,nature)
    local m={kind=kind,rank=assert(limits.rank(kind)),plus=plus,parents=parents,
        level=100,scores={},states={}}
    for i=1,6 do m.scores[i]=assert(peak.score(i,parents,grandparents)) end
    m.caps=caps(m,size,nature)
    return m
end
local function train(m,raw)
    local v={}
    for i=1,6 do
        v[i]=assert(growth.forecast(math.min(raw[i],m.caps[i]),m.caps[i],i,m.rank,1))
    end
    return v
end
local function founder(kind,size,initial,nature)
    local m=node(kind,0,{},{},size,nature or "積極的")
    m.states[1]=train(m,{initial,initial,initial,initial,initial,initial})
    return m
end
local function cross(a,b,step,clip,permit)
    if permit then
        assert(permit(a,b,step.kind),"unavailable cross")
    else
        assert(step.kind==a.kind,"this reference requires species retention")
    end
    local _,_,plus=ranks.enhancement(a,b,limits.rank(step.kind))
    local m=node(step.kind,plus,{a.kind,b.kind},
        {a.parents[1],a.parents[2],b.parents[1],b.parents[2]},step.size,step.nature)
    local seen={}
    -- All rolls are considered even if unlikely. Preserve the joint vector:
    -- the most favorable birth personality may differ between attributes.
    for _,nature in ipairs(natures) do
        local birth=caps(m,assert(birthSize[m.kind] or require("build_birth").size(m.kind)),nature)
        local bonus={}
        for i=1,6 do bonus[i]=(plus*(a.caps[i]+b.caps[i]))//(2*birth[i]) end
        for _,left in ipairs(a.states) do for _,right in ipairs(b.states) do
            local raw={}
            for i=1,6 do
                raw[i]=inherit.born(left[i],right[i],bonus[i])
                if clip then raw[i]=math.min(raw[i],birth[i]) end
            end
            local v=train(m,raw)
            local key=table.concat(v,",")
            if not seen[key] then
                seen[key]=true
                m.states[#m.states+1]=v
            end
        end end
    end
    return m
end

local function replay(row,initial,clip,permit)
    local ready,leaves={},0
    local function take(source,size,nature)
        if type(source)=="string" then
            leaves=leaves+1
            return founder(source,size,initial,nature)
        end
        local m=assert(ready[source],"missing or reused parent")
        ready[source]=nil
        return m
    end
    for index,step in ipairs(row.steps) do
        local a=take(step.left,step.leftSize,step.leftNature)
        local b=take(step.right,step.rightSize,step.rightNature)
        ready[index]=cross(a,b,step,clip,permit)
    end
    local result=take(#row.steps)
    assert(not next(ready),"unused parent")
    local costs,low,high={},math.huge,0
    for _,v in ipairs(result.states) do
        local total=0
        for i=1,6 do total=total+(result.caps[i]-v[i]+2)//3 end
        costs[total]=true
        low,high=math.min(low,total),math.max(high,total)
    end
    result.costs,result.low,result.high,result.founders=costs,low,high,leaves
    return result
end

local function check(key,row)
    local kind,size,x,y=key:match("^([^/]+)/([SL])/([1-6])/([1-6])$")
    local goal={species=kind,size=size,focus=tonumber(x),secondary=tonumber(y)}
    local step=row.steps[#row.steps]
    assert(step.kind==kind and step.size==size and step.nature==peak.targetNature(goal.focus))
    assert(row.primary==limits.score(goal) and row.secondary==require("build_dual").target(goal))
    assert(row.rank==limits.rank(kind) and row.cap==ranks.cap(row.rank))
    -- Fixed cap profiles make the inheritance and growth functions monotone
    -- in founder stats. Recheck the zero and saturated inputs under either
    -- interpretation of clipping before the first book or size change.
    for _,initial in ipairs({0,9999}) do for _,clip in ipairs({false,true}) do
        local r=replay(row,initial,clip)
        assert(r.plus==row.cap and r.scores[goal.focus]==row.primary and r.scores[goal.secondary]==row.secondary)
        assert(r.low==row.low and r.high==row.high,"reference range changed")
    end end
end
local function checkAll()
    -- Keep the independent roll set in sync with the planner's catalog.
    local birth=require("build_birth")
    for kind,size in pairs(birthSize) do assert(birth.size(kind)==size,kind) end
    assert(table.concat(natures,",")==table.concat(birth.natures,","))
    for key,row in pairs(require("seed_band_data")) do check(key,row) end
end
if ...==nil then checkAll() end
return {replay=replay,check=check}
