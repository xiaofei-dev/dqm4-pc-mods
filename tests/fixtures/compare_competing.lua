-- Replan four goals on one immutable recipe graph. Two different targets
-- share an offer. A cyclic branch loses and later regains its only supplier.
local search=require("pair_search")
local data=require("species_recipes")
local graph={rules={},carriers={},rank={},outputs={}}
local db={species={},skills={},wantedGraph=graph}
local ordered,stock,offers={},{},{}
local function species(id,rank)
    db.species[id]={name=id,rank=rank or "F"}
    graph.rank[id]=rank=="X" and 9 or rank=="S" and 8 or 2
end
local function monster(id,kind)
    if not db.species[kind] then species(kind) end
    local m={id=id,kind=kind,level=20,plus=0,unspent=0,protected=false,nickname="",
        skills={{id="a",points=0},{id="b",points=0}}}
    stock[#stock+1]=m
    return m
end
local function rule(id,parents)
    graph.rules[id]=parents
    graph.outputs[#graph.outputs+1]=id
end
for i=1,4 do
    local target="T"..i
    ordered[i]=target
    species(target,i%2==1 and "X" or "S")
    db.species[target].catalogId=data.species[34+i][1]
    monster("a"..i,"A"..i)
    monster("b"..i,"B"..i)
    monster("c"..i,"C"..i)
    species("M"..i)
    rule(target,{{"M"..i,"C"..i}})
    offers["a"..i.."b"..i]={"M"..i}
end
offers.a1b1={"M1","M2"}
offers.a2b2={"M1"}
-- Alternate between the individual-mask limit and the large roster solver.
-- The extra species has no recipes. The new catch can cross the boundary.
for i=13,seed%2==0 and 63 or 68 do monster("spare"..i,"Spare") end
species("Other")
rule("M4",{{"Other","A4"}})
rule("Other",{{"M4","B4"}})
for i=4,2,-1 do
    local j=roll(1,i)
    ordered[i],ordered[j]=ordered[j],ordered[i]
end
local function offer(a,b) return offers[a..b] or offers[b..a] or {} end
local function inherit() return {slots=2,skills={{id="a",points=0},{id="b",points=0}}} end
local function scan(registered)
    local raw={monsters=stock,registered=registered or {},pedigree={}}
    for _,m in ipairs(stock) do raw.registered[m.kind]=true end
    local prefs={minLevel=10,maxPlus=3,protectTeam=true,protectFavorite=true,wantedSpecies=ordered}
    local filter=assert(search.prepare(raw,prefs))
    local s=assert(search.begin(raw,db,nil,offer,inherit,nil,filter))
    s.policy=filter.policy
    for tick=1,10000 do
        local done,rows=search.step(s,roll(32,192),0.1)
        assert(done~=nil,rows)
        if done then
            local route=assert(s.wantedRoute)
            local used={}
            for _,row in ipairs(rows) do
                for _,id in ipairs({row.a,row.b}) do
                    assert(not route.held[id] and not used[id])
                    used[id]=true
                end
            end
            for id in pairs(route.goals) do assert(not raw.registered[id]) end
            return #route.rows
        end
    end
    error("competing goals did not finish")
end

local chosen=stock[roll(1,3)]
assert(scan()==4)
chosen.favorite,chosen.protected=true,true
scan()
chosen.favorite,chosen.protected=false,false
offers.a4b4=nil
scan()
local fresh=monster("young","M4")
fresh.level=9
scan()
fresh.level=10
scan()
scan({T1=true})
table.remove(stock)
offers.a4b4={"M4"}
ordered[1],ordered[4]=ordered[4],ordered[1]
assert(scan()==4)
