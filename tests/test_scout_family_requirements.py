"""Keep flexible recipe slots as constraints, including across multiple goals."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class FamilyRequirementsTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            require('synth_locale').set('zh-Hans')
            advice=require('route_advice')
            paths=require('scout_path')
            graph=require('species_route_graph')
            D,B='\0fdemon:*','\0fbeast:*'
            DB,BB='\0fdemon:B','\0fbeast:B'
            pair=graph.carrier('d','b')
            g={group={d='demon',a='demon',low='demon',b='beast',weak='beast'},
               rank={d=6,a=7,low=2,b=6,weak=1,dual=6,twice=7,fixed=7,mixed=7,quad=8},
               carriers={[pair]={'d','b'}},outputs={},rules={
                [D]={{'d'},{'a'},{'low'}},[DB]={{'a'},{'d'}},
                [B]={{'b'},{'weak'}},[BB]={{'b'}},
                dual={{DB,B},{D,BB}},twice={{'dual','dual'}},
                mixed={{'d',D}},fixed={{'d','b'}},[pair]={{'d','b'}},quad={{pair,D}}}}
            db={species={}}
            for id in pairs(g.rank) do db.species[id]={name='SPECIES_'..id} end
            for id in pairs(g.rules) do g.outputs[#g.outputs+1]=id end
            table.sort(g.outputs)
            function context(...)
                local c={graph=g,stock={},kindByUid={},db=db,registered={d=true,b=true,a=true,low=true,weak=true},
                    familyName=function(group) return group=='demon' and '恶魔系' or '魔兽系' end}
                local ledger={used={},held={},ids={}}
                for i,id in ipairs({...}) do
                    local uid='u'..i
                    c.stock[id]=(c.stock[id] or 0)+1
                    c.kindByUid[uid]=id
                    ledger.ids[id]=ledger.ids[id] or {}
                    table.insert(ledger.ids[id],uid)
                end
                return c,ledger
            end
            function plan(id,n)
                return {state='manual',manual=true,needs={[id]=n or 1},blockers={missing=true}}
            end
            function get(c,id,n) return assert(advice.next(c,plan(id,n),'goal')) end
            function expected(s,counts)
                assert(s.complete and s.scoutGuide and not s.text:find('%z'),s.text)
                for _,item in ipairs(s.items) do
                    assert(counts[item.kind]==item.count,s.text)
                    counts[item.kind]=nil
                    local family,rank=graph.familySlot(item.kind)
                    if family then
                        assert(item.family==family and item.rank==rank)
                        assert(item.location=='' and item.portraitKind==nil and item.brief==item.text)
                        assert(not item.text:find('SPECIES_',1,true) and not item.text:find('DLC',1,true))
                    else
                        assert(item.portraitKind==item.kind and #item.location>0 and not g.carriers[item.kind])
                    end
                end
                assert(not next(counts),s.text)
            end
        """)

    def test_rank_can_come_from_either_side_or_a_higher_grade(self):
        self.vm.execute(r"""
            local empty=context()
            local out=get(empty,'dual')
            expected(out,{[DB]=1,[B]=1})
            assert(out.text:find('B 级以上 · 恶魔系',1,true))
            assert(out.text:find('捕获 魔兽系 × 1',1,true))
            assert(empty.sources.dual.a.id==DB and empty.sources.dual.a.representative=='d')
            assert(table.concat(paths.members(g,DB),',')=='d,a')
            expected(get(context('b'),'dual'),{[D]=1})
            expected(get(context('d'),'dual'),{[B]=1})
            expected(get(context('a'),'dual'),{[B]=1})
            expected(get(context('low'),'dual'),{[BB]=1})
            expected(get(context('weak'),'dual'),{[DB]=1})
            assert(get(context('low','b'),'dual').stockReady)
            assert(get(context('a','weak'),'dual').stockReady)
            local short=get(context('low','weak'),'dual')
            assert(#short.items==1 and short.items[1].rank=='B')
        """)

    def test_aggregate_repeated_branches_without_spending_a_parent_twice(self):
        self.vm.execute(r"""
            expected(get(context(),'twice',2),{[DB]=4,[B]=4})
            expected(get(context('a','b'),'twice'),{[D]=1,[B]=1})
            assert(get(context('a','b','low','weak'),'twice').stockReady)
            expected(get(context(),'mixed'),{d=1,[D]=1})
            expected(get(context('d'),'mixed'),{[D]=1})
            expected(get(context('low'),'mixed'),{d=1})
            local c=context('d')
            c.pedigree={u1={'d','b'}}
            expected(get(c,'quad'),{[D]=1})
            assert(not c.ledger and c.stock.d==1 and c.pedigree.u1[2]=='b')
        """)

    def test_fixed_claims_precede_ranked_then_any_across_goals(self):
        self.vm.execute(r"""
            local goals={any=plan(D),ranked=plan(DB),fixed=plan('fixed')}
            for _,order in ipairs({{'any','ranked','fixed'},{'ranked','fixed','any'}}) do
                local c,ledger=context('d','a')
                local t=advice.batch(c,order,goals,{},ledger)
                expected(t.fixed,{b=1})
                assert(t.ranked.stockReady and ledger.used.u1 and ledger.used.u2)
                expected(t.any,{[D]=1})
            end
            local c,ledger=context('a','d','low')
            ledger.held.u1,ledger.used.u3=true,true
            local t=advice.batch(c,{'any','ranked','fixed'},goals,{},ledger)
            expected(t.fixed,{b=1})
            expected(t.ranked,{[DB]=1})
            expected(t.any,{[D]=1})
            assert(not ledger.used.u1)
            c,ledger=context('a','d','low')
            ledger.held.u1=true
            goals.ranked.held={u1=DB}
            t=advice.batch(c,{'any','ranked','fixed'},goals,{},ledger)
            assert(t.ranked.stockReady and t.any.stockReady)
        """)

    def test_ranked_goal_uses_its_hold_before_spending_another_goals_only_option(self):
        self.vm.execute(r"""
            for _,order in ipairs({{'ranked','any'},{'any','ranked'}}) do
                local c,ledger=context('d','a')
                ledger.held.u2=true
                local goals={ranked=plan(DB),any=plan(D)}
                goals.ranked.held={u2=DB}
                local t=advice.batch(c,order,goals,{},ledger)
                assert(t.ranked.stockReady and t.any.stockReady)
                assert(ledger.used.u1 and ledger.used.u2)
                -- The held beast can also supply the level for a flexible
                -- pair. Keep the high-rank demon for the other goal.
                c,ledger=context('d','b','low')
                ledger.held.u2=true
                goals.ranked=plan('dual')
                goals.ranked.held={u2=BB}
                goals.any=plan(DB)
                t=advice.batch(c,order,goals,{},ledger)
                assert(t.ranked.stockReady and t.any.stockReady)
                assert(ledger.used.u1 and ledger.used.u2 and ledger.used.u3)
            end
        """)

    def test_complete_sibling_and_missing_family_cannot_spend_the_same_uid(self):
        self.vm.execute(r"""
            local c,ledger=context('d','b','weak')
            ledger.held.u1=true
            local p=plan('d')
            p.held={u1='d'}
            p.branches={{out='fixed',a='d',b='b',leftUid='u1',rightUid='u2'},
                        {out='dual',a='d',b='weak',leftMissing=true,rightUid='u3',leftSlot=DB,rightSlot=B},
                        {out='goal',a='fixed',b='dual',leftStep=1,rightStep=2}}
            expected(advice.batch(c,{'goal'},{goal=p},{},ledger).goal,{[DB]=1})
            assert(ledger.used.u1 and ledger.used.u2 and ledger.used.u3)
        """)

    def test_project_later_conflicts_once_and_drop_bypassed_skill_costs(self):
        self.vm.execute(r"""
            local c=context()
            local p=plan('weak')
            p.branches={{out='fixed',a='a',b='b',leftBudget={x=0,y=0},rightBudget={z=0}},
                        {out='dual',a='fixed',b='d',leftStep=1,rightBudget={w=0}},
                        {out='goal',a='dual',b='weak',leftStep=2,rightMissing=true}}
            expected(advice.next(c,p,'goal'),{weak=1,d=1})
            p.branches[2].rightBudget={x=0}
            expected(advice.next(c,p,'goal'),{weak=1,d=1})
            p.branches[1].leftBudget.x,p.branches[2].rightBudget.x=1,1
            expected(advice.next(c,p,'goal'),{weak=1})
            p.branches[2].rightBudget={w=0,z=0}
            c.registered.fixed=true;g.group.fixed='demon'
            p.branches[1].blockedReason='reserve'
            p.blockers.reserve=true
            expected(advice.next(c,p,'goal'),{weak=1,fixed=1})
        """)

    def test_recruit_the_nested_intermediate_once_before_its_slots_overflow(self):
        self.vm.execute(r"""
            local c=context()
            local p=plan('weak')
            p.branches={{out='a',a='x',b='y',leftBudget={x=0,y=0},rightBudget={z=0}},
                        {out='dual',a='a',b='weak',leftStep=1,rightMissing=true},
                        {out='quad',a='dual',b='b',leftStep=2,rightBudget={w=0}},
                        {out='fixed',a='low',b='d',leftUid='u1',rightUid='u2'},
                        {out='goal',a='quad',b='fixed',leftStep=3,rightStep=4}}
            p.unusableStock={fixed=true}
            c.registered.fixed=true;g.group.fixed='demon';c.stock.fixed=1
            expected(advice.next(c,p,'goal'),{a=1,weak=1,fixed=1})
            -- Catching the direct ancestor displaces both of its children.
            c.registered.dual=true;g.group.dual='beast'
            expected(advice.next(c,p,'goal'),{dual=1,fixed=1})
        """)

    def test_live_missing_alias_is_not_a_named_catch_or_a_second_rank(self):
        self.vm.execute(r"""
            local p=plan('d')
            local root={out='dual',a='d',b='b',leftMissing=true,rightUid='u1',leftSlot=DB,rightSlot=B}
            p.branches={root}
            expected(advice.next(context('b'),p,'goal'),{[D]=1})
            root.b='weak'
            expected(advice.next(context('weak'),p,'goal'),{[DB]=1})
            -- When an earlier synthesis would supply a generic slot, the
            -- advisory must not list the concrete grandparents it selected.
            root.a,root.leftMissing,root.leftStep='intermediate',nil,1
            p.branches={{out='intermediate',a='d',b='a',leftMissing=true},root}
            expected(advice.next(context('weak'),p,'goal'),{[DB]=1})
            -- A sibling in the same family cannot cover the second input.
            p.branches={{out='mixed',a='d',b='d',leftUid='u1',rightMissing=true,rightSlot=D}}
            expected(advice.next(context('d'),p,'goal'),{[D]=1})
            p.needs={d=1,b=1}
            p.branches={{out='dual',a='d',b='b',leftMissing=true,rightMissing=true,leftSlot=DB,rightSlot=B}}
            expected(advice.next(context(),p,'goal'),{[DB]=1,[B]=1})
        """)
