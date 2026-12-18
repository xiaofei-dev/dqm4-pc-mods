-- Reference routes checked by tools/seed_band_replay.lua. These are stat
-- forecasts. A reference grants no ownership, talent or item permissions.
-- Each string input is a separate +0 founder trained as 積極的. Each number
-- refers to a previous result used once. Adjust at Lv.1, train to Lv.100.
local metal,gold,dracky="メタルスライム","ゴールデンスライム","ドラキー"
local donor,duck="メルトア","ワンワンダック"
local function step(kind,left,right,size,leftSize,rightSize,nature)
    return {kind=kind,left=left,right=right,size=size,nature=nature or "積極的",
        leftSize=type(left)=="string" and (leftSize or "S") or nil,
        rightSize=type(right)=="string" and (rightSize or "S") or nil}
end
local routes={
    ["メタルスライム/S/2/5"]={
        rank=3,cap=10,primary=7,secondary=9,
        steps={
            step(metal,metal,metal,"L","L","L"),
            step(metal,1,"ミリエラ","L"),
            step(gold,gold,"キャット・リベリオ","L","L"),
            step(metal,2,3,"L"),
            step(dracky,dracky,dracky,"S"),
            step(gold,gold,gold,"S"),
            step(dracky,5,6,"S"),
            step(metal,4,7,"L"),
            step(donor,donor,donor,"S"),
            step(donor,9,gold,"S"),
            step(duck,duck,dracky,"S"),
            step(donor,10,11,"S"),
            step(metal,8,12,"S",nil,nil,"情熱家"),
        },
    },
}
-- Delay the replay until a verified goal first asks for its endpoints.
-- Cache only catalog-derived values. This does not retain live parents.
for key,band in pairs(routes) do
    setmetatable(band,{__index=function(row,field)
        if field~="low" and field~="high" then return end
        setmetatable(row,nil)
        row.low,row.high=require("build_seed_replay").range(key,row)
        return row[field]
    end})
end
return routes
