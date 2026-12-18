"""Prove that shortcuts preserve search order, visit budgets and gate checks."""
import unittest

import test_route_search_budget


class RoutePruningTests(unittest.TestCase):
    def setUp(self):
        test_route_search_budget.RouteSearchBudgetTests.setUp(self)
        self.lua.execute("""
            function repeated()
                local c=farm(100)
                c.rules.X={}
                for i=1,12 do c.rules.X[i]={'U','V'} end
                c.rules.X[13]={'U','W'}
                c.g.rank.W=2
                c.full.W={}
                c.direct.W={c.pair(3,4,'W')}
                c.direct.U={c.pair(1,2,'U')}
                c.direct.V={}
                c.lookups=0
                local meta={__index=function(_,k)
                    if k=='uid' then c.lookups=c.lookups+1 end
                end}
                for i=1,17 do c.direct.V[i]=setmetatable(c.pair(1,i+4,'V'),meta) end
                return c
            end
        """)

    def test_duplicate_dead_branches_reuse_the_proof_but_keep_their_visit_cost(self):
        self.lua.execute("""
            for _,retry in ipairs({false,true}) do
                local c=repeated()
                local plan=assert(exact(c,{'X'},{},10000,retry))
                assert(plan[1].node.second.id=='W' and plan[1].key=='1,2,3,4')
                -- One root, 12 failed branches (6 recipe + 18 binding visits)
                -- and one successful branch (6 recipe + 2 binding visits).
                assert(c.visits==1+12*24+8,c.visits)
                assert(c.lookups==17,c.lookups)
            end
        """)

    def test_suspend_in_cached_failure_and_resume_after_other_search(self):
        self.lua.execute("""
            local c=repeated()
            assert(not exact(c,{'X'},{},41) and c.visits==41)
            assert(exact(c,{'U'},{},10000))
            local spent=c.visits-41
            for n=42,296 do
                assert(not exact(c,{'X'},{},n) and c.visits==n+spent)
            end
            local plan=assert(exact(c,{'X'},{},297))
            assert(c.visits==297+spent and plan[1].key=='1,2,3,4')
            assert(c.lookups==17,c.lookups)
        """)

    def test_newborn_gate_failure_is_not_a_structural_parent_conflict(self):
        self.lua.execute("""
            local c=farm(100)
            c.rules.X={{'Blocked','O'},{'Allowed','O'}}
            c.g.outputs={'Blocked','Allowed','X'}
            c.g.gates={Blocked={'U',999}}
            c.direct.U={c.pair(1,2,'U'),c.pair(3,4,'U')}
            c.live['5'].kind='O'
            c.owned.O={c.live['5']}
            c.full.O={}
            c.g.rank.O=1
            for _,kind in ipairs({'Blocked','Allowed'}) do
                c.rules[kind]={{'U','U'}}
                c.full[kind]={}
                c.g.rank[kind]=3
            end
            local plan=assert(exact(c,{'X'},{},10000))
            assert(plan[1].node.first.id=='Allowed')
        """)

    def test_full_list_ties_preserve_first_choices_pulses_and_gate_training(self):
        self.lua.execute("""
            local function get(fn,name)
                for i=1,100 do
                    local key,value=debug.getupvalue(fn,i)
                    if key==name then return value end
                    if not key then break end
                end
                error('Missing planner function '..name)
            end
            local prepare=get(get(require('species_routes').select,'selectRoutes'),'prepare')
            local function ready()
                local c=farm(100)
                c.lean,c.groups=true,{}
                return c
            end

            -- The first left offer fills all 12 slots. Each remaining left
            -- offer ties the worst retained choice with every right offer.
            local c=ready()
            c.direct.U,c.direct.V={},{}
            for i=1,12 do
                c.direct.U[i]=c.pair(i,12+i,'U')
                c.direct.V[i]=c.pair(24+i,36+i,'V')
            end
            local pulses={}
            c.pulse=function() pulses[#pulses+1]=c.work end
            prepare(c,{'X'})
            assert(c.work==144 and #pulses==1 and pulses[1]==128)
            assert(#c.full.X==12)
            for i,p in ipairs(c.full.X) do
                assert(p.node.first.offer==c.direct.U[1])
                assert(p.node.second.offer==c.direct.V[i])
            end

            -- Although a living cross ties the full list, the planner
            -- still has to discover the required training level.
            c=ready()
            c.g.gates={X={'U',15}}
            c.rules.X={{'U','U'}}
            c.live['1'].kind,c.live['2'].kind='U','U'
            c.owned.U={c.live['1'],c.live['2']}
            c.direct.X={}
            for i=1,12 do c.direct.X[i]=c.pair(12+i,24+i,'X') end
            prepare(c,{'X'})
            assert(c.trainingPossible and #c.full.X==12)
        """)
