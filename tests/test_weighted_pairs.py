from functools import lru_cache
from itertools import permutations
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class WeightedPairTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        vm = LuaRuntime(unpack_returned_tuples=True)
        cls.vm = vm
        vm.globals().folder = SYNTH_SCRIPTS.as_posix()
        cls.run_solver = vm.execute("""
            package.path=folder..'/?.lua;'..package.path
            local weighted=require('weighted_pairs')
            return function(n,rows,countFirst,order,cache)
                local vs,g,lookup,mates={},{},{},{}
                for i=1,n do vs[i],g[i],lookup[i],mates[i]=i,{},{},0 end
                for _,r in ipairs(rows) do
                    local a,b=r[1],r[2]
                    g[a][#g[a]+1]=b; g[b][#g[b]+1]=a
                    lookup[a][b]={a=a,b=b,graduates=r[3],combos=r[4],upgrades=r[5],
                        children={{rank=r[6],species=r[7]==1 and 'new' or 'known'}},progress=r[8],route=r[9],coverage=r[10],
                        retainedPlus=r[11],usablePlus=r[12]}
                end
                local pulses=0
                assert(weighted.solve(vs,g,lookup,{known=true},mates,function() pulses=pulses+1 end,countFirst,nil,order,cache))
                return mates,pulses
            end
        """)
        cls.run_planner = vm.execute("""
            local planner=require('planner')
            return function(n,rows,countFirst,order)
                local roster,edges,known={},{},{}
                for i=1,n do
                    roster[i]={id=i,species='parent',level=10,plus=0,protected=false,skills={'a','b'}}
                end
                for i,r in ipairs(rows) do
                    local name=(r[7]==1 and 'new' or 'known')..i
                    known[name]=true
                    local child={species=name,name=name,rank=r[6],slots=1,skills={{id='a',upgradeable=false}}}
                    edges[i]={a=r[1],b=r[2],graduates=r[3],combos=r[4],upgrades=r[5],progress=r[8],
                              route=r[9],coverage=r[10],children={child}}
                end
                return assert(planner.plan({roster=roster,pairs=edges,ownedSpecies=known,
                                            prioritizeCopies=countFirst,priorities=order}))
            end
        """)

    def matched(self,n,edges,count_first=False,order=("talents","discovery","rank","diversity")):
        raw=self.vm.table_from([self.vm.table_from(e) for e in edges])
        mate,pulses=type(self).run_solver(n,raw,count_first,self.vm.table_from(order))
        self.assertGreater(pulses,0)
        return {(i,mate[i]) for i in range(1,n+1) if mate[i]>i}

    def test_random_odd_cycles_and_wide_signed_scores_against_exhaustive_oracle(self):
        rng=random.Random(42013)
        orders=list(permutations(("discovery","diversity","talents","rank")))
        for attempt in range(144):
            order=orders[attempt % len(orders)]
            n=rng.randint(3,12)
            edges=[(a,b,rng.randint(-4,3),rng.randrange(4),rng.randrange(4),rng.randrange(1,10),
                    rng.randrange(2),rng.randint(-120000,120000),rng.randrange(10001),rng.randint(-6,3))
                   for a in range(1,n+1) for b in range(a+1,n+1)
                   if rng.random()<.18+(attempt%7)*.13]
            count_first=attempt//len(orders)%2==0
            def score(e):
                skills=(e[2],e[9],e[3],e[4])
                groups={
                    "discovery":(e[6],),
                    "talents": ((1,*skills) if count_first else (*skills,1))+(e[8],e[7]),
                    "diversity":(1,),
                    "rank":(*(int(e[5]==rank) for rank in range(9,0,-1)),1),
                }
                return ((1,) if count_first else ()) + tuple(value for group in order for value in groups[group])
            def allowed(e):
                return count_first or e[6] or e[2]>0 or (e[2]==0 and e[9]>=0)
            weights={(e[0],e[1]):score(e) for e in edges if allowed(e)}
            zero=(0,)*(20 if count_first else 19)
            def plus(a,b): return tuple(x+y for x,y in zip(a,b))
            @lru_cache(None)
            def best(mask):
                if not mask: return zero
                a=(mask & -mask).bit_length()
                rest=mask ^ (1<<(a-1))
                value=best(rest)
                for b in range(a+1,n+1):
                    bit=1<<(b-1)
                    if rest&bit and (a,b) in weights:
                        value=max(value,plus(weights[a,b],best(rest^bit)))
                return value
            achieved=zero
            for edge in self.matched(n,edges,count_first,order):
                achieved=plus(achieved,weights[edge])
            self.assertEqual(achieved,best((1<<n)-1),f'seed iteration {attempt}: {edges}')
            raw=self.vm.table_from([self.vm.table_from(e) for e in edges])
            rows=type(self).run_planner(n,raw,count_first,self.vm.table_from(order))
            # The first oracle checks the additive discovery hint in the blossom
            # seed. Here every species is already registered, so production must
            # exactly match the talent, cardinality and ranked-species optimum.
            weights={(e[0],e[1]):score((*e[:6],0,*e[7:])) for e in edges if allowed((*e[:6],0,*e[7:]))}
            best.cache_clear()
            achieved=zero
            for i in range(1,len(rows)+1):
                achieved=plus(achieved,weights[rows[i].a,rows[i].b])
            self.assertEqual(achieved,best((1<<n)-1),f'production planner iteration {attempt}')

    def test_all_five_priority_orders_with_signed_enhancement_costs(self):
        # Large progress fields exercise multiword matching in addition to
        # small integer weights. Enumeration can leave vertices unmatched.
        rng=random.Random(40812)
        for order in permutations(("discovery","enhancement","diversity","talents","rank")):
            edges=[(a,b,rng.randrange(3),rng.randrange(3),rng.randrange(3),rng.randint(1,9),
                    rng.randrange(2),rng.randint(-1000000,1000000),rng.randrange(256),rng.randrange(4),
                    -rng.randrange(80),-rng.randrange(21))
                   for a in range(1,10) for b in range(a+1,10) if rng.random()<.64]
            def score(e):
                groups={"discovery":(e[6],),"enhancement":(1,e[10],e[11]),
                        "diversity":(1,),"talents":(e[2],e[9],e[3],e[4],1,e[8],e[7]),
                        "rank":(*(int(e[5]==k) for k in range(9,0,-1)),1)}
                return tuple(x for group in order for x in groups[group])
            weights={(e[0],e[1]):score(e) for e in edges}
            zero=(0,)*len(score(edges[0]))
            def add(a,b): return tuple(x+y for x,y in zip(a,b))
            @lru_cache(None)
            def best(mask):
                if not mask: return zero
                a=(mask & -mask).bit_length()
                rest=mask ^ (1<<(a-1))
                value=best(rest)
                for b in range(a+1,10):
                    bit=1<<(b-1)
                    if rest&bit and (a,b) in weights:
                        value=max(value,add(weights[a,b],best(rest^bit)))
                return value
            actual=zero
            for edge in self.matched(9,edges,False,order):
                actual=add(actual,weights[edge])
            self.assertEqual(actual,best(511),order)

    def test_numeric_index_rechecks_weights_order_and_topology(self):
        cache=self.vm.eval('{bank={entries={},order={},bytes=0},hits=0}')

        def verify(edges,hit):
            before=cache.hits
            raw=self.vm.table_from(edges,recursive=True)
            run=type(self).run_solver
            fresh,_=run(14,raw,False,None)
            got,_=run(14,raw,False,None,cache)
            self.assertEqual(list(got.values()),list(fresh.values()))
            self.assertEqual(cache.hits,before+int(hit))
            self.assertLessEqual(len(cache.bank.order),12)
            self.assertLessEqual(cache.bank.bytes,4*1024*1024)
            got[1]=999

        narrow=[(a,b,0,(a+b)%3,0,3,0,0) for a in range(1,15) for b in range(a+1,15)]
        verify(narrow,False)
        verify(narrow,True)
        verify(narrow[::-1],False)
        verify(narrow[1:],False)
        for score in range(15):
            wide=[(a,b,(a+b)%2,a*b*1000,b*9999,a%8,0,a*10000,b,b-a,-b,a)
                  for a,b,*_ in narrow]
            wide[0]=(1,2,score+2,*wide[0][3:])
            verify(wide,False)
            verify(wide,True)
        verify(narrow,False)

    def test_hundred_contested_parents_keep_fifty_combos(self):
        n=100
        edges=[(a,b,0,int(b==a+1 and a%2==1),1,9 if (a+b)%3==0 else 7,0,0)
               for a in range(1,n+1) for b in range(a+1,n+1)]
        self.assertEqual(self.matched(n,edges),{(a,a+1) for a in range(1,n,2)})

    def test_solver_yields_and_never_partially_publishes_a_failed_result(self):
        self.vm.execute("""
            local solver=require('weighted_pairs')
            local vs,g,lookup,mate={3,1},{{3},{},{1}},{{},{},{}},{0,0,0}
            local edge={children={{rank=2,species='k'}},combos=1}
            lookup[1][3]=edge
            local held=coroutine.create(function()
                return solver.solve(vs,g,lookup,{},mate,coroutine.yield)
            end)
            assert(coroutine.resume(held) and coroutine.status(held)=='suspended')
            assert(mate[1]==0 and mate[3]==0)
            while coroutine.status(held)=='suspended' do
                local ok,result,reason=coroutine.resume(held)
                assert(ok and result~=false,reason)
            end
            assert(mate[1]==3 and mate[3]==1)
            edge.combos='bad'
            local ok,why=solver.solve(vs,g,lookup,{},mate)
            assert(not ok and why:find('invalid matching score'))
            assert(mate[1]==3 and mate[3]==1)
        """)
