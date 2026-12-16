"""Exact real planner search across a local budget, eviction, and fresh scans."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RouteSearchBudgetTests(unittest.TestCase):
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
                error('Missing planner function '..name)
            end
            exact=private(private(require('species_routes').select,'selectRoutes'),'complete')
            function farm(size)
                local rules={X={{'U','V'}}}
                local c={g={rules=rules,outputs={'X'},rank={X=9,U=2,V=2},carriers={}},
                    rules=rules,level=30,live={},owned={},eligible={},token={},
                    full={X={},U={},V={}},direct={},domains={{},{},{}},options={{},{},{}},
                    pulse=function() end,visits=0,visitLimit=10000,population=size}
                for n=1,size do
                    local id=tostring(n)
                    c.live[id]={id=id,kind='P',level=30,plus=1}
                    c.eligible[id]=true
                    c.token[id]=id
                end
                function c.pair(a,b,id) return {a=tostring(a),b=tostring(b),child={species=id}} end
                c.direct.U={c.pair(1,2,'U'),c.pair(3,4,'U')}
                c.direct.V={c.pair(1,2,'V')}
                return c
            end
        """)

    def test_continue_matches_cold_search_without_replaying_visited_prefix(self):
        self.lua.execute("""
            for _,size in ipairs({25,63,64,1000}) do
                local cold=farm(size)
                local plan=assert(exact(cold,{'X'},{},10000))
                local c=farm(size)
                assert(not exact(c,{'X'},{},1,false,'Owner'))
                assert(c.visits==1 and c.cut and c.routeLimits.Owner)
                assert(not exact(c,{'X'},{},1,false,'Owner') and c.visits==1)
                -- A scheduled newborn is not an eligible individual in the exact pass.
                assert(not exact(c,{'X'},{['future-parent']=true},1,false,'Owner') and c.visits==1)
                for n=2,cold.visits-1 do
                    assert(not exact(c,{'X'},{},n,false,'Owner') and c.visits==n)
                end
                local continued=assert(exact(c,{'X'},{},cold.visits,false,'Owner'))
                assert(continued[1].key==plan[1].key and c.visits==cold.visits)
                local previous=next(c.routeLimits.Owner)
                assert(previous.done and not previous.thread)
            end
        """)

    def test_excluded_parent_retry_and_fresh_scans_are_independent(self):
        self.lua.execute("""
            local c=farm(25)
            assert(not exact(c,{'X'},{},1))
            assert(not exact(c,{'X'},{['1']=true},10000))
            assert(not exact(c,{'X'},{},1,true) and c.visits==2)
            assert(exact(c,{'X'},{},10000,false))
            local changed=farm(25)
            changed.direct.U={changed.pair(1,2,'U')}
            assert(not exact(changed,{'X'},{},10000))
            local restored=farm(25)
            assert(exact(restored,{'X'},{},10000))
        """)

    def test_rank_cap_rejection_reopens_the_parents_that_set_the_newborn_plus(self):
        self.lua.execute("""
            for _,size in ipairs({25,1000}) do
                local c=farm(size)
                c.cap=7
                c.rules.Bridge={{'U','V'}}
                c.rules.X={{'O','Bridge'}}
                c.g.outputs={'Bridge','X'}
                c.full.Bridge,c.full.O={},{}
                c.g.rank.U,c.g.rank.Bridge,c.g.rank.O=9,1,1
                c.live['1'].plus=10
                c.live['7'].kind='O'
                c.owned.O={c.live['7']}
                c.direct.V={c.pair(5,6,'V')}
                local plans=assert(exact(c,{'X'},{},10000,true))
                local used=plans[1].used
                assert(used['3'] and used['4'] and used['5'] and used['6'] and used['7'])
                assert(not used['1'] and not used['2'])
                assert(not exact(c,{'X'},{['3']=true},10000,true))
            end
        """)

    def test_evicted_thread_replays_only_with_a_larger_budget(self):
        self.lua.execute("""
            local c=farm(50)
            for n=5,45 do assert(not exact(c,{'X'},{[tostring(n)]=true},1)) end
            assert(c.visits==41)
            local function resident()
                local count=0
                for _,r in pairs(c.exactMemo[1].X) do if r.thread then count=count+1 end end
                return count
            end
            assert(resident()==32)
            assert(not exact(c,{'X'},{['5']=true},1) and c.visits==41)
            c.visitLimit=42
            assert(not exact(c,{'X'},{['5']=true},10000) and c.visits==41)
            c.visitLimit=10000
            local plan=assert(exact(c,{'X'},{['5']=true},10000))
            local fresh=farm(50)
            assert(plan[1].key==exact(fresh,{'X'},{['5']=true},10000)[1].key)
            assert(c.visits==41+fresh.visits and resident()<=32)
        """)

    def test_joint_global_cut_is_attributed_to_only_the_requested_goals(self):
        self.lua.execute("""
            local c=farm(25)
            c.visitLimit=1
            assert(not exact(c,{'U','V'},{},10000) and c.visits==1)
            local _,u=next(c.routeLimits.U)
            local _,v=next(c.routeLimits.V)
            assert(u.scope=='scan' and v.scope=='scan' and not c.routeLimits.X)
        """)

    def test_large_farm_rechecks_scarce_parents_across_schedules_and_resumes(self):
        self.lua.execute("""
            local c=farm(150)
            -- Both direct V parents have to be free. A future copy is not
            -- stock, even when it happens to be in the active schedule.
            c.owned.V={{id='scheduled',future=true}}
            c.direct.U[3]=c.pair(5,6,'U')
            assert(not exact(c,{'X'},{['1']=true},1))
            assert(c.visits==0 and not c.cut)
            -- Suspend the first feasible allocation, switch the inventory,
            -- then resume without accidentally sharing the excluded parents.
            assert(not exact(c,{'X'},{['3']=true},1))
            local second=assert(exact(c,{'X'},{['5']=true},1000))
            assert(second[1].used['3'] and not second[1].used['5'])
            local resumed=assert(exact(c,{'X'},{['3']=true},1000))
            assert(resumed[1].used['5'] and not resumed[1].used['3'])
            assert(exact(c,{'X'},{},1000))
        """)

    def test_large_farm_excluded_live_member_falls_back_to_a_birth(self):
        self.lua.execute("""
            local c=farm(150)
            c.owned.V={c.live['7']}
            local fallback=assert(exact(c,{'X'},{['7']=true},1000))
            assert(fallback[1].used['1'] and not fallback[1].used['7'])
            local direct=assert(exact(c,{'X'},{['1']=true},1000))
            assert(direct[1].used['7'] and not direct[1].used['1'])
        """)

    def test_uid_pruning_matches_exhaustive_native_edge_assignments(self):
        self.lua.execute("""
            local seed=82114
            local function draw(n)
                seed=(seed*48271)%2147483647
                return seed%n+1
            end
            local reached,blocked=0,0
            for sample=1,640 do
                local c=farm(sample<=320 and 10 or 147)
                local rules={Mid={{'U','V'}},X={{'Mid','W'}}}
                c.rules,c.g.rules,c.g.outputs=rules,rules,{'Mid','X'}
                c.g.rank.Mid,c.g.rank.W=3,2
                c.full.Mid,c.full.W={},{}
                local needs={'U','V','W'}
                for _,id in ipairs(needs) do
                    local choices={}
                    for n=1,draw(5) do
                        local a,b=draw(8),draw(7)
                        if b>=a then b=b+1 end
                        choices[#choices+1]=c.pair(a,b,id)
                    end
                    c.direct[id]=choices
                end
                local uid=tostring(draw(10))
                local used={[uid]=true}
                local function brute(slot)
                    if slot>#needs then return true end
                    for _,v in ipairs(c.direct[needs[slot]]) do
                        if not used[v.a] and not used[v.b] then
                            used[v.a],used[v.b]=true,true
                            if brute(slot+1) then return true end
                            used[v.a],used[v.b]=nil,nil
                        end
                    end
                    return false
                end
                local expected=brute(1)
                local found=exact(c,{'X'},{[uid]=true},100000)
                assert((found~=nil)==expected and not c.cut, 'unexpected route at sample '..sample)
                if found then
                    reached=reached+1
                    assert(not found[1].used[uid])
                    local n=0
                    for _ in pairs(found[1].used) do n=n+1 end
                    assert(n==6)
                else blocked=blocked+1 end
            end
            assert(reached>20 and blocked>20)
        """)
