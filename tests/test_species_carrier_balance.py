"""Rebalance a four-grandparent branch without changing its allocation."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class CarrierBalanceTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            balance=require('species_carrier_balance')
            function mon(uid,kind,plus)
                c.live[uid]={id=uid,kind=kind,plus=plus or 0,level=50}
                return {id=kind,uid=uid}
            end
            function offer(id,a,b,child)
                local o={a=a,b=b,child={species=child}}
                c.direct[id]=c.direct[id] or {}
                table.insert(c.direct[id],o)
                return o
            end
            function fresh()
                local carriers={AB={'A','B'},CD={'C','D'},AC={'A','C'},BD={'B','D'},
                                AD={'A','D'},BC={'B','C'}}
                local rules={Q={{'AB','CD'},{'AC','BD'},{'AD','BC'}},T={{'Q','X'}}}
                for id,pair in pairs(carriers) do rules[id]={pair} end
                c={level=30,cap=50,pulse=function() end,live={},direct={},rules=rules,
                   g={rank={A=8,B=8,C=1,D=1,Q=9,T=9,X=9},carriers=carriers,rules=rules}}
                mon('a','A',45);mon('b','B',45);mon('c','C');mon('d','D')
                mon('spare','A')
                -- AB would produce +55. AC and BD may both inherit a G
                -- species and hit the grade ceiling instead, if offered.
                original={id='Q',first={id='AB',offer=offer('AB','a','b','A')},
                          second={id='CD',offer=offer('CD','c','d','C')},rule=rules.Q[1]}
                p={node=original,used={a=true,b=true,c=true,d=true},key='Q',steps=3,
                   ready=2,cost=17,missing=0}
                offer('AC','spare','c','C')
                offer('AC','a','c','A')
                ac=offer('AC','c','a','C')
                bd=offer('BD','b','d','D')
            end
            function approve(ctx,n) assert(ctx==c);return true end
            function check(plan)
                local seen,ready={},0
                local function use(uid)
                    assert(p.used[uid] and not seen[uid],uid)
                    seen[uid]=true
                end
                local function walk(n)
                    if n.uid then use(n.uid)
                    elseif n.offer then
                        local found=false
                        for _,o in ipairs(c.direct[n.id]) do if o==n.offer then found=true end end
                        assert(found,'no native offer for '..n.id)
                        use(n.offer.a);use(n.offer.b)
                        ready=ready+1
                    else
                        assert(n.first.id==n.rule[1] and n.second.id==n.rule[2])
                        walk(n.first);walk(n.second)
                    end
                end
                walk(plan.node)
                for uid in pairs(p.used) do assert(seen[uid],uid) end
                assert(plan.used==p.used and plan.ready==ready and ready>0)
                assert(plan.cost==p.cost and plan.steps==p.steps and plan.key==p.key and plan.missing==0)
            end
            fresh()
        """)

    def test_selects_exact_live_offers_even_in_reverse_order(self):
        self.vm.execute("""
            local q=balance(c,p,50,{},approve)
            assert(q~=p and q.node.first.offer==ac and q.node.second.offer==bd)
            assert(q.ready==2 and p.node==original and original.first.id=='AB' and original.second.id=='CD')
            check(q)
        """)

    def test_missing_second_offer_never_fabricates_a_live_pair(self):
        self.vm.execute("""
            c.direct.BD=nil
            assert(balance(c,p,50,{},approve)==p)
            local ad=offer('AD','a','d','D')
            local bc=offer('BC','b','c','C')
            local q=balance(c,p,50,{},approve)
            assert(q.node.first.offer==ad and q.node.second.offer==bc)
            check(q)
        """)

    def test_safeguards_and_rejected_prediction_keep_the_original_plan(self):
        self.vm.execute("""
            assert(balance(c,p,50,{A=true},approve)==p)
            assert(balance(c,p,50,{C=true},approve)==p)
            assert(balance(c,p,nil,{},approve)==p)
            assert(balance(c,p,50,{},function() return false end)==p)
            c.cap=100
            assert(balance(c,p,50,{},approve)==p)
            c.cap=50
            original.trainPair=true
            assert(balance(c,p,50,{},approve)==p)
            original.trainPair=nil
            original.stalled=true
            assert(balance(c,p,50,{},approve)==p)
            original.stalled=nil
            mon('born','C')
            original.second={id='CD',uid='born'}
            p.used={a=true,b=true,born=true}
            p.ready,p.steps=1,2
            assert(balance(c,p,50,{},approve)==p)
            check(p)
        """)

    def test_current_eligibility_and_pulses_when_offers_share_a_species(self):
        self.vm.execute("""
            c.eligible={a=true,b=true,c=true}
            assert(balance(c,p,50,{},approve)==p,'D is no longer eligible')
            c.eligible.d=true
            local pulses=0
            c.pulse=function() pulses=pulses+1 end
            for i=1,256 do offer('AC','spare','c','C') end
            local q=balance(c,p,50,{},approve)
            assert(q~=p and pulses>0)
            check(q)
        """)

    def test_born_carrier_stays_fixed_when_only_its_sibling_changes(self):
        self.vm.execute("""
            mon('born','C',3)
            local fixed={id='CD',uid='born'}
            original.second=fixed
            p.used={a=true,b=true,born=true}
            p.ready,p.steps=1,2
            c.g.rank.L=1
            local low=offer('AB','b','a','L')
            assert(balance(c,p,50,{A=true},approve)==p)
            local q=balance(c,p,50,{},approve)
            assert(q.ready==1 and q.node.first.offer==low and q.node.second==fixed)
            check(q)
            original.first,original.second=fixed,original.first
            original.rule={'CD','AB'}
            q=balance(c,p,50,{},approve)
            assert(q.node.first==fixed and q.node.second.offer==low)
            check(q)
        """)

    def test_terminal_birth_can_exceed_cap_but_a_future_parent_cannot(self):
        self.vm.execute("""
            c.live.a.plus,c.live.b.plus=35,35
            -- A +45 carrier is legal. Q at +55 is fine as a final result.
            assert(balance(c,p,50,{},approve)==p)
            p.node={id='T',first=original,second=mon('x','X'),rule=c.rules.T[1]}
            p.used.x=true
            p.steps=4
            local q=balance(c,p,50,{},approve)
            assert(q.node.first.first.offer==ac and q.node.first.second.offer==bd)
            assert(q.node.second.uid=='x' and q.ready==2)
            check(q)
        """)

    def test_two_projected_grandparents_reduce_ready_count_only_by_one(self):
        self.vm.execute("""
            -- Only A and B exist now. C and D have their own live offers.
            c.live.c,c.live.d=nil,nil
            c.direct.CD,c.direct.AC,c.direct.BD=nil,nil,nil
            mon('e','C');mon('f','C');mon('g','D');mon('h','D')
            original.second={id='CD',rule=c.rules.CD[1],
                first={id='C',offer=offer('C','e','f','C')},
                second={id='D',offer=offer('D','g','h','D')}}
            p.used={a=true,b=true,e=true,f=true,g=true,h=true}
            p.ready,p.steps=3,5
            local q=balance(c,p,50,{},approve)
            assert(q.ready==2 and p.ready==3)
            assert(not q.node.first.offer and not q.node.second.offer)
            check(q)
        """)
