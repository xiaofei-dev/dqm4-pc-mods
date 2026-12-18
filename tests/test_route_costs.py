"""Compare incremental recipe costs to the full fixed-point rule from build 118."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RouteCostTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local function private(fn,name)
                for i=1,100 do
                    local key,value=debug.getupvalue(fn,i)
                    if key==name then return value end
                    if not key then break end
                end
                error("Missing route function "..name)
            end
            local selectNew=private(require("species_routes").select,"selectRoutes")
            prepare=private(selectNew,"prepare")
            solve=require("route_costs").solve

            -- Independent full recomputation. Keep all three modes isolated,
            -- apply the population limit on every offer and repeat every rule
            -- until no available ingredient becomes cheaper.
            local function oracle(c,blocked)
                local any,later,live={},{},{}
                local changed
                local function offer(mode,id,n)
                    if n and n<=c.population and n<(mode[id] or math.huge) then
                        changed=true
                        mode[id]=n
                        any[id]=math.min(n,any[id] or math.huge)
                    end
                end
                for id in pairs(c.full) do
                    for _,m in ipairs(c.owned[id] or {}) do
                        if not m.future and not blocked[m.id] then
                            offer(c.eligible[m.id] and live or later,id,1)
                        end
                    end
                    for _,pair in ipairs(c.direct[id] or {}) do
                        if not blocked[pair.a] and not blocked[pair.b] then offer(later,id,2) end
                    end
                end
                repeat
                    changed=false
                    for _,out in ipairs(c.g.outputs) do
                        if c.full[out] then
                            for _,rule in ipairs(c.rules[out] or {}) do
                                local a,b=rule[1],rule[2]
                                if not rule.promotion and not b then
                                    offer(live,out,live[a])
                                    offer(later,out,later[a])
                                elseif not rule.promotion then
                                    -- Two adults need an actual direct offer.
                                    if later[a] and any[b] then offer(later,out,later[a]+any[b]) end
                                    if any[a] and later[b] then offer(later,out,any[a]+later[b]) end
                                end
                            end
                        end
                    end
                until not changed
                return {any,later,live}
            end

            function graph(rules)
                local g={outputs={},rules=rules}
                for id in pairs(rules) do table.insert(g.outputs,id) end
                table.sort(g.outputs)
                return g
            end
            function context(g,n)
                local c={g=g,population=n,rules={},live={},eligible={},direct={},owned={},
                         full={},pulse=function() end}
                for id,list in pairs(g.rules) do
                    c.rules[id]=list
                    c.full[id]={}
                    for _,r in ipairs(list) do
                        for _,input in ipairs(r) do c.full[input]={} end
                    end
                end
                return c
            end
            function compare(c,excluded)
                local expected=oracle(c,excluded or {})
                local actual,dirty=solve(c,excluded)
                for mode=1,3 do
                    for id,v in pairs(expected[mode]) do
                        assert(actual[mode][id]==v,("mode %d, %s expected %d, got %s")
                            :format(mode,id,v,tostring(actual[mode][id])))
                    end
                    for id in pairs(actual[mode]) do
                        assert(expected[mode][id],"Unexpected route "..mode.."/"..id)
                    end
                end
                return dirty,actual
            end
        """)

    def test_reuse_and_isolated_exclusions_with_production_dependency_index(self):
        self.lua.execute("""
            local g=graph({X={{'A','B'}},Y={{'X'}},V={{'U'}}})
            local c=context(g,100)
            prepare(c,{'Y','V'})
            c.owned={A={{id=1}},B={{id=2}},U={{id=3}}}
            c.eligible[1],c.eligible[3]=true,true
            local touched,costs=compare(c)
            assert(touched==6 and costs[1].Y==2 and costs[3].V==1)
            assert(compare(c)==0)
            local sub,restricted=compare(c,{[1]=true})
            assert(sub==3 and not restricted[1].Y and restricted[3].V==1)
            assert(compare(c)==0 and costs[1].Y==2)
            -- Once B becomes eligible a real A/B offer is required.
            c.eligible[2]=true
            local affected,blocked=compare(c)
            assert(affected==3 and not blocked[1].Y)
            c.direct.X={{a=1,b=2},{a=4,b=5}}
            assert(compare(c)==2)
            assert(compare(c,{[1]=true})==3)
            assert(compare(c,{[1]=true,[4]=true})==3)
            assert(compare(c)==0)
        """)

    def test_cycles_rules_and_goals_across_fresh_scans(self):
        self.lua.execute("""
            local g=graph({X={{'Y'},{'A'}},Y={{'X'}},Z={{'X','B',promotion=true}}})
            local c=context(g,140)
            c.owned={A={{id=1}},B={{id=2}}}
            local _,base=compare(c)
            assert(base[1].X==1 and base[1].Y==1 and not base[1].Z)
            local nextScan=context(g,140)
            nextScan.owned=c.owned
            assert(compare(nextScan)==0)
            nextScan.owned.A[1].future=true
            local _,empty=compare(nextScan)
            assert(not empty[1].X and not empty[1].Y)
            local replacement=context(g,140)
            replacement.owned=nextScan.owned
            replacement.rules.X={{'B'}}
            local changed,other=compare(replacement)
            assert(changed==3 and other[2].Y==1)
            local fewer=context(g,140)
            fewer.owned=nextScan.owned
            prepare(fewer,{'B'})
            assert(compare(fewer)==0)
            assert(compare(context(g,140))==5)
        """)

    def test_population_clipping_after_growth_and_shrinkage(self):
        self.lua.execute("""
            local rules={}
            for i=1,10 do rules[i]={{i-1,i-1}} end
            local c=context(graph(rules),64)
            c.owned[0]={{id=1}}
            for _,n in ipairs({64,127,128,512,64,1000,1024,1000,128}) do
                c.population=n
                local _,costs=compare(c)
                for i=0,10 do
                    local size=1<<i
                    assert(costs[1][i]==(size<=n and size or nil))
                end
            end
        """)

    def test_suspended_scan_cannot_publish_a_partial_cost_map(self):
        self.lua.execute("""
            local rules={}
            for id=1,180 do rules[id]={{id-1}} end
            local g=graph(rules)
            local first=context(g,120)
            first.owned[0]={{id=1}}
            assert(compare(first)==181)
            local pending=context(g,120)
            pending.pulse=coroutine.yield
            local thread=coroutine.create(function() return solve(pending) end)
            assert(coroutine.resume(thread))
            assert(coroutine.status(thread)=='suspended' and not pending.costBase)
            local foreground=context(g,120)
            foreground.owned=first.owned
            assert(compare(foreground)==0)
            while coroutine.status(thread)=='suspended' do assert(coroutine.resume(thread)) end
            pending.pulse=function() end
            assert(compare(pending)==0 and compare(foreground)==0)
            local restored=context(g,120)
            restored.owned=first.owned
            local _,costs=compare(restored)
            assert(costs[2][180]==1)
        """)

    def test_random_recipes_and_stock_changes_preserve_all_three_bounds(self):
        self.lua.execute("""
            math.randomseed(119,314)
            for sample=1,48 do
                local rules={}
                for id=6,24 do
                    local list={}
                    for i=1,math.random(1,4) do
                        local a,b=math.random(24),math.random(24)
                        if math.random(4)==1 then b=nil end
                        list[i]={a,b,promotion=b and math.random(8)==1}
                    end
                    rules[id]=list
                end
                local g=graph(rules)
                local owned,direct,eligible={},{},{}
                for id=1,24 do owned[id],direct[id]={},{} end
                -- Some rosters have only a few individuals in this graph.
                -- Others contain several copies of almost every species.
                local supply=({5,16,32,64})[1+sample%4]
                for uid=1,supply do
                    local id=math.random(24)
                    local m={id=uid,future=math.random(4)==1}
                    table.insert(owned[id],m)
                    eligible[uid]=math.random(2)==1
                end
                for step=1,12 do
                    local c=context(g,math.random(64,1000))
                    c.owned,c.direct,c.eligible=owned,direct,eligible
                    local uid,id=math.random(supply),math.random(24)
                    eligible[uid]=not eligible[uid]
                    if owned[id][1] then owned[id][1].future=not owned[id][1].future end
                    direct[id]={{a=uid,b=uid%supply+1}}
                    if step%3==0 then c.rules[math.random(6,24)]={} end
                    compare(c)
                    compare(c,{[uid]=true,[math.random(supply)]=true})
                    assert(compare(c)==0)
                end
            end
        """)
