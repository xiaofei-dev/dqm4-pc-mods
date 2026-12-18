-- Each fixed cross has the same pedigree, enhancement, and inherited
-- starting values for all 26 post-birth training profiles. Evaluate the
-- envelopes once before applying personality offsets and training size.
local peak=require("build_peak")
local ranks=require("synthesis_priorities")
local limits=require("build_limits")
local birth=require("build_birth")
local forecast=require("build_growth").forecast
local born=require("build_inheritance").born
local shifts,smallest,largest={},{},{}
local function prepare(kind)
    for _,n in ipairs(birth.natures) do
        local off={}
        for i=1,6 do
            off[i]=peak.limit(kind,i,"S",0,0,n)-peak.limit(kind,i,"S",0,0,"普通")
            smallest[i]=math.min(smallest[i] or 0,off[i])
            largest[i]=math.max(largest[i] or 0,off[i])
        end
        shifts[n]=off
    end
end
local function profiles(a,b,output,single)
    local kind=output or a.kind
    local rank,size=limits.rank(kind),birth.size(kind)
    if not shifts["普通"] then prepare(kind) end
    local _,_,plus=ranks.enhancement(a,b,rank)
    local p,g={a.kind,b.kind},{a.parents[1],a.parents[2],b.parents[1],b.parents[2]}
    local raw,lo,hi={S={},L={}},{},{}
    for i=1,6 do
        local score=peak.score(i,p,g)
        raw.S[i]=peak.limit(kind,i,"S",plus,score,"普通")
        raw.L[i]=peak.limit(kind,i,"L",plus,score,"普通")
        local div=raw[size][i]
        local num=plus*(a.caps[i]+b.caps[i])
        if div+smallest[i]<=0 then return {} end
        lo[i]=born(a.low[i],b.low[i],num//(2*(div+largest[i])))
        hi[i]=born(a.high[i],b.high[i],num//(2*(div+smallest[i])))
    end
    local out={}
    for _,s in ipairs(single and {"L"} or {"S","L"}) do
        for _,n in ipairs(single and {single} or birth.natures) do
            local m={kind=kind,level=100,plus=plus,left=a,right=b,size=s,nature=n,parents=p,caps={},low={},high={}}
            local valid=true
            for i=1,6 do
                local cap=raw[s][i]+shifts[n][i]
                if cap<=0 then valid=false;break end
                m.caps[i]=cap
                m.low[i]=forecast(lo[i],cap,i,rank,1)
                m.high[i]=forecast(hi[i],cap,i,rank,1)
            end
            if valid then out[#out+1]=m end
        end
    end
    return out
end
return profiles
