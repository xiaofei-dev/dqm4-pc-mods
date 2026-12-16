-- Preserve the real room resolver and planner across the whole session.
unload()
package.loaded.pair_search=nil
package.loaded.upgrade_plan=nil
local db=require('catalog').load()
db.maxPoints,db.evolutions,db.recipeGroups={},{},{}
for id in pairs(db.skills) do db.maxPoints[id]=100 end
local r=require('roster')
counts={}
local function hit(key) counts[key]=(counts[key] or 0)+1 end
function r.children(a,b) hit('offers');return {'p'} end
local trees={a='hp2',b='hp1',c='hp3',d='fire'}
function r.skills(x,y)
    hit('skills')
    return {slots=2,skills={{id=trees[x],points=0},{id=trees[y],points=0}}}
end
local reason
print=function(msg)
    lastMessage=msg
    reason=msg:match("index=([%a-]+)") or reason
    if msg:find("frame error",1,true) then error(msg) end
end
things.LevelMonsterMating={level}
identifyPreview()
dofile(scripts..'/main.lua')
local function ready()
    assert(ui and ui.model.screen=='preview' and not ui.confirm and started==0 and backupGates==0)
end
local function search()
    local before=snapshots
    reason=nil
    keys[6]()
    for i=1,24 do
        tick()
        if ui then break end
    end
    ready()
    assert(snapshots>before and reason)
    hit(reason)
    return reason
end
local view=require('search_view')
local covered=false
view.hasModal=function() return ui~=nil end
view.modalLostFocus=function() return hubOpen end
view.coverForHub=function(on) covered=on;return true end
function cycle(i)
    -- Do not retain the room fixture's own query log across cycles.
    queries={}
    local mode=i%8
    if mode==3 then
        w.hidden=true
        local before=snapshots
        keys[6]()
        assert(not ui and snapshots==before)
        w.hidden=false
        hit("hidden")
    elseif mode==5 then
        keys[5]()
        assert(ui and ui.model.screen=='recovery')
        keys[8]()
        hit("history")
    elseif mode==6 then
        local raw=r.snapshot()
        raw.monsters[1].level=raw.monsters[1].level==50 and 51 or 50
    elseif mode==7 then
        hubOpen=true
        local before=snapshots
        keys[6]()
        assert(not ui and snapshots==before)
        hubOpen=false
        hit("blocked")
    end
    local status=search()
    local expected=i==1 and "cold" or mode==6 and "travel-roster" or mode==7 and "travel-hit" or "hit"
    assert(status==expected,status)
    watch(ui)
    watch(ui.model)
    assert(#action("all").reviewRows==2,"F6 did not restore both rows")
    if mode==2 then
        keys[45]()
        assert(#action("all").reviewRows==1)
        hit("excluded")
    end
    keys[9]()
    assert(ui.confirm and started==0)
    watch(ui.confirm)
    if mode==4 then
        hubOpen=true
        tick()
        assert(covered)
        hubOpen=false
        for _=1,10 do tick() end
        assert(not covered)
        hit("hub")
    end
    keys[8]()
    ready()
    hit("reviews")
    if mode==5 or mode==6 then unload() else keys[8]() end
    assert(not ui and started==0 and #backupCalls==0 and discarded==0)
end
