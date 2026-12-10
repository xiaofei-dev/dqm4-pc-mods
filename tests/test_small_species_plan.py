"""Check exact joint parent/offspring choices against an independent small-graph oracle."""
import itertools
import random
import unittest

import test_entry


def make_child(species, rank=1, **score):
    return dict(species=species, rank=rank, score=score)


def make_edge(a, b, children, **score):
    return dict(a=a, b=b, children=children, **score)


DEFAULT = ("discovery", "diversity", "talents", "rank")


def score_plan(plan, known, prior, stock, target, order):
    tally = {}
    totals = dict.fromkeys(("graduates", "coverage", "combos", "upgrades", "route", "progress"), 0)
    ranks = []
    for edge, child in plan:
        species = child["species"]
        tally[species] = tally.get(species, 0) + 1
        ranks.append(child["rank"])
        for key in totals:
            totals[key] += child["score"].get(key, edge.get(key, 0))
    new = sum(id not in known and not prior.get(id, 0) for id in tally)
    variety = sum(not prior.get(id, 0) for id in tally)
    collisions = sum(n * prior.get(id, 0) + n * (n - 1) // 2 for id, n in tally.items())
    owned = sum(n * stock.get(id, 0) for id, n in tally.items())
    skills = tuple(totals[k] for k in ("graduates", "coverage", "combos", "upgrades"))
    groups = {
        "discovery": (new,),
        "diversity": (variety, len(plan), -collisions),
        "talents": (((len(plan),) + skills if target else skills + (len(plan),))
                    + (totals["route"], totals["progress"])),
        "rank": (tuple(sorted(ranks, reverse=True)), len(plan)),
    }
    return ((len(plan),) if target else ()) + tuple(item for group in order for item in groups[group]) + (-owned,)


class SmallSpeciesPlanTests(unittest.TestCase):
    def setUp(self):
        self.vm = test_entry.EntryTest.entry_vm(self)
        self.choose = self.vm.eval("require('small_species_plan').choose")

    def run_plan(self, edges, known=(), prior=None, stock=None, target=False, order=DEFAULT):
        prior = prior or {}
        stock = stock or {}
        table = lambda obj: self.vm.table_from(obj, recursive=True)
        result = self.choose(table(edges), table(dict.fromkeys(known, True)), table(prior), table(stock), None, target, table(order))
        if result is None:
            return None
        by_pair = {(e["a"], e["b"]): e for e in edges}
        out = []
        for i in range(1, len(result) + 1):
            item = result[i]
            edge = by_pair[item.edge.a, item.edge.b]
            child = next(c for c in edge["children"] if c["species"] == item.child.species)
            out.append((edge, child))
        self.assertEqual(len(out) * 2, len({e[k] for e, _ in out for k in ("a", "b")}))
        return out

    def test_odd_parent_may_replace_a_combo_parent_for_a_real_discovery(self):
        edges = [
            make_edge(1, 2, [make_child("known", combos=2)]),
            make_edge(3, 4, [make_child("A")]),
            make_edge(1, 5, [make_child("A"), make_child("B")]),
        ]
        known = {"known"}
        plan = self.run_plan(edges, known)
        self.assertEqual({"A", "B"}, {child["species"] for _, child in plan})
        plan = self.run_plan(edges, known, prior={"B": 1})
        self.assertEqual({"known", "A"}, {child["species"] for _, child in plan})

    def test_counts_and_child_specific_talent_values(self):
        edges = [
            make_edge(1, 2, [make_child("known", combos=0), make_child("alsoKnown", combos=2)], combos=7),
            make_edge(3, 4, [make_child("known", graduates=-1)]),
        ]
        for target, length in [(False, 1), (True, 2)]:
            plan = self.run_plan(edges, {"known", "alsoKnown"}, target=target, order=("talents", "discovery", "diversity", "rank"))
            self.assertEqual(length, len(plan))
            self.assertIn("alsoKnown", {child["species"] for _, child in plan})

    def test_oracle_with_odd_cycles_disconnected_pairs_and_previous_births(self):
        rng = random.Random(4212)
        permutations=list(itertools.permutations(DEFAULT))
        for iteration in range(120):
            parents = rng.randint(3, 7)
            possible = list(itertools.combinations(range(1, parents + 1), 2))
            rng.shuffle(possible)
            edges = []
            for a, b in possible[:rng.randint(1, min(9, len(possible)))]:
                children = [
                    make_child(id, id % 3 + 1, upgrades=rng.randrange(3), coverage=rng.randrange(-1, 2))
                    for id in rng.sample(range(5), rng.randint(1, 2))
                ]
                edges.append(make_edge(a, b, children, graduates=rng.randrange(2), combos=rng.randrange(2)))
            known = set(rng.sample(range(5), rng.randrange(6)))
            prior = {rng.randrange(5): rng.randrange(3)}
            stock = {i: rng.randrange(4) for i in range(5)}
            target = rng.choice((False, True))
            args = known, prior, stock, target, permutations[iteration % len(permutations)]
            best = score_plan([], *args)
            for size in range(1, parents // 2 + 1):
                for subset in itertools.combinations(edges, size):
                    if len({e[k] for e in subset for k in ("a", "b")}) != size * 2:
                        continue
                    for children in itertools.product(*(e["children"] for e in subset)):
                        best = max(best, score_plan(list(zip(subset, children)), *args))
            plan = self.run_plan(edges, *args)
            self.assertEqual(best, score_plan(plan, *args))

    def test_fixed_pair_optimizer_uses_the_same_order_for_all_24_permutations(self):
        assign=self.vm.eval("""function(edges, known, stock, previous, order)
            local mix=require('species_mix')
            local lookup={}
            for _,edge in ipairs(edges) do
                lookup[edge.a]={[edge.b]=edge}; lookup[edge.b]={}
            end
            local chosen=mix.choose(edges,lookup,known,stock,previous,nil,order)
            local ids={}
            for i,edge in ipairs(edges) do ids[i]=chosen[edge].species end
            return ids
        end""")
        rng=random.Random(8932)
        orders=list(itertools.permutations(DEFAULT))
        for case in range(96):
            choices=range(5)
            ranks=[rng.randint(1,9) for _ in choices]
            known=set(rng.sample(list(choices),rng.randint(1,4)))
            prior={s:rng.randint(0,2) for s in choices if rng.random()<.3}
            stock={s:rng.randint(0,4) for s in choices}
            edges=[make_edge(2*i-1,2*i,[
                make_child(s,ranks[s],combos=rng.randrange(3),progress=rng.randrange(8))
                for s in rng.sample(list(choices),rng.randint(1,3))]) for i in range(1,6)]
            order=orders[case%len(orders)]
            args=known,prior,stock,False,order
            best=max(score_plan(list(zip(edges,opts)),*args) for opts in
                     itertools.product(*(edge["children"] for edge in edges)))
            table=lambda obj:self.vm.table_from(obj,recursive=True)
            ids=assign(table(edges),table(dict.fromkeys(known,True)),table(stock),table(prior),table(order))
            actual=[(edge,next(c for c in edge["children"] if c["species"]==ids[i]))
                    for i,edge in enumerate(edges,1)]
            self.assertEqual(score_plan(actual,*args),best,(case,order))

    def test_budget_skips_dense_eight_parent_and_large_graphs(self):
        for size, alternatives in [(8, 8), (100, 1)]:
            edges = [make_edge(a,b,[make_child(s) for s in range(alternatives)])
                     for a,b in itertools.combinations(range(size), 2)]
            self.assertIsNone(self.run_plan(edges))

    def test_planner_uses_spare_parent_and_selected_species_talent_yield(self):
        self.vm.execute("""
            local planner=require('planner')
            local roster={}
            for i=1,5 do
                roster[i]={id=i,species='parent'..i,name='Parent',level=10,plus=0,
                    protected=false,skills={'tree'}}
            end
            local function child(id,rank,combos)
                return {species=id,name=id,rank=rank,slots=1,skills={{id='tree',upgradeable=false}},
                    score={graduates=0,coverage=0,combos=combos,upgrades=0,route=0,progress=0}}
            end
            local edges={
                {a=1,b=2,children={child('known',9,2)},combos=2},
                {a=3,b=4,children={child('A',4,0)}},
                {a=1,b=5,children={child('A',4,0),child('B',1,0)}}
            }
            local plan={roster=roster,pairs=edges,ownedSpecies={known=true}}
            local quantities={}
            for _,row in ipairs(assert(planner.plan(plan))) do
                quantities[row.species]=row
            end
            assert(quantities.A and quantities.B and not quantities.known)
            local discovered=quantities.B
            assert(discovered.a==1 and discovered.b==5)
            plan.previousBirths={B=1}
            quantities={}
            for _,row in ipairs(assert(planner.plan(plan))) do quantities[row.species]=row end
            assert(quantities.A and quantities.known and not quantities.B)
            plan.pairs={{a=1,b=2,combos=3,children={
                child('high rank',9,0), child('has combo',1,3)}}}
            plan.ownedSpecies={['high rank']=true,['has combo']=true}
            local result=assert(planner.plan(plan))
            assert(#result==1 and result[1].species=='has combo')
        """)

    def test_small_component_can_use_unmatched_parents_next_to_a_large_component(self):
        self.vm.execute("""
            local solver=require('small_species_plan')
            local edges,baseline={},{}
            local function edge(a,b,ids,combo,selected)
                local e={a=a,b=b,children={},combos=combo}
                for _,id in ipairs(ids) do e.children[#e.children+1]={species=id,rank=1} end
                edges[#edges+1]=e
                if selected then baseline[#baseline+1]={edge=e,child=e.children[1]} end
                return e
            end
            edge(1,2,{'known'},2,true)
            edge(3,4,{'A'},0,true)
            local spare=edge(1,5,{'B','C'},0,false)
            local big={}
            for i=6,15 do
                local e=edge(i,i==15 and 6 or i+1,{'B'},0,i%2==0)
                if i%2==0 then big[e]=true end
            end
            local known={known=true}
            assert(solver.choose(edges,known)==nil)
            local improved=assert(solver.refineComponents(edges,baseline,known))
            local found=false
            for _,r in ipairs(improved) do
                if r.edge==spare then
                    assert(r.child.species=='C','B already comes from the large component')
                    found=true
                elseif r.edge.a>=6 then
                    assert(big[r.edge]); big[r.edge]=nil
                end
            end
            assert(found and not next(big) and #improved==#baseline)
            assert(not solver.refineComponents(edges,baseline,known,{C=1}))
            assert(not solver.refineComponents(edges,improved,known))
        """)
