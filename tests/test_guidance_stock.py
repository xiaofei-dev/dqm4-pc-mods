"""Replacement recipes must claim eligible individuals once, never just a registration."""
import unittest

import test_build_guidance
import test_parent_sources


class ReplacementStock(unittest.TestCase):
    def setUp(self):
        test_build_guidance.ParentGuidance.setUp(self)
        self.vm.execute("""
            dualExample()
            locale.set("zh-Hans")
            king="ワイトキング"
            raw.registered[king]=true
            body.level=100
            body.baseStats={140,709,774,1087,1047,687}
            failed=assert(cond.assess(policy,3,body,mate,db))
            assert(failed.condition.blocked and failed.condition.original==169)
            function lookup(pool)
                return assert(guide.replacement(policy,3,db,raw,true,body,mate,failed.condition,pool))
            end
        """)

    def test_caught_king_advances_to_family_ingredient_then_a_concrete_pair(self):
        self.vm.execute("""
            local missing=lookup({})
            assert(missing.kind==king and missing.donorKind==king and not next(missing.held))
            local x=add("caught",king,74)
            local g=lookup({x,x,body})
            assert(g.stage==1 and g.kind and g.kind~=king and g.donorKind==king)
            assert(g.held.caught and not g.held[body.id] and g.used[king]==1)
            assert(not g.text:find("捕获 鬼王",1,true))
            local y=add("other",g.kind,16)
            local done=lookup({body,x,y,x})
            assert(not done.kind and done.nextKind==king and done.nextUids)
            assert(done.used[king]==1 and done.used[y.kind]==1)
            for i,id in ipairs(done.nextParents) do
                local uid=done.nextUids[i]
                assert(uid==(id==king and x.id or y.id) and done.held[uid])
            end
        """)

    def test_prefer_high_level_then_plus_then_stable_uid_and_respect_locks(self):
        self.vm.execute("""
            local a,b,c,d=add("aa",king,70),add("bb",king,90),add("cc",king,90),add("dd",king,90)
            a.plus,b.plus,c.plus,d.plus=48,10,12,12
            local got=lookup({d,c,b,a})
            assert(got.held.cc and not got.held.dd and not got.held.aa and not got.held.bb)
            assert(lookup({a,b,c,d}).held.cc)
            c.completed=true
            policy.blockedParents={dd=true}
            assert(lookup({c,d,a,b}).held.bb)
            policy.buildUnavailable={bb=true}
            assert(lookup({a,b,c,d}).held.aa)
            a.protected=true
            local missing=lookup({a,b,c,d})
            assert(not next(missing.held) and missing.kind==king)
        """)

    def test_only_usable_routes_reserve_stock(self):
        self.vm.execute("""
            local x=add("caught",king,74)
            goal.reworkMiss=1
            local failed=lookup({x})
            assert(failed.stage==2 and not next(failed.held) and not failed.nextUids)
            goal.reworkMiss=nil
            policy.buildSeedMode="ignore"
            local direct=lookup({x})
            assert(direct.stage==0 and direct.held[x.id])
        """)

    def test_preparation_skips_an_incompatible_copy_at_the_point_gap(self):
        self.vm.execute("""
            local higher=add("high",king,100)
            local other=add("other",lookup({higher}).kind,66)
            local fit=add("fit",king,71)
            for _,m in ipairs({higher,other,fit}) do
                m.skills,m.unspent={{id="a",points=2}},m==higher and 80 or 2
            end
            policy.maxPointGap=0
            local stuck=lookup({higher,other})
            assert(stuck.incompatible and not next(stuck.held) and not stuck.nextUids)
            local g=lookup({higher,other,fit})
            assert(g.nextUids and not g.held.high and g.held.fit and g.held.other)
        """)

    def test_rejected_mate_is_available_only_when_released_by_caller(self):
        self.vm.execute("""
            mate.kind=king
            local function attach(excluded,allow)
                return assert(guide.attach(policy,3,db,raw,true,failed,excluded,nil,allow))
            end
            local g=attach({},true)
            assert(g==failed.guide and g.held[mate.id] and g.kind~=king)
            assert(not g.held[body.id] and not failed.pair)
            assert(attach({[mate.id]=true},true).kind==king)
            assert(attach({}).kind==king)
            failed.finished=true
            assert(not guide.attach(policy,3,db,raw,true,failed,{},nil,true) and not failed.guide)
        """)


class SourceStock(unittest.TestCase):
    def setUp(self):
        test_parent_sources.ParentSourceTests.setUp(self)

    def test_family_slot_never_reuses_the_retained_copy(self):
        self.vm.execute("""
            local c=M.context(db,raw,false)
            c.freeStock={[body]=1}
            local q=check(M.lookup(c,body,{{1,1}}))
            assert(q.cost==1 and q.items[1].kind==body and q.used[body]==1)
            c.freeStock={[body]=1,["スライム"]=1}
            q=check(M.lookup(c,body,{{1,1}}))
            assert(q.cost==0 and q.used[body]==1 and q.used["スライム"]==1)
            c.freeStock={[body]=2}
            q=check(M.lookup(c,body,{{1,1}}))
            assert(q.cost==0 and q.used[body]==2)
        """)

    def test_four_grandparent_recipe_claims_only_matching_carriers(self):
        self.vm.execute("""
            local id="オルゴ・デミーラ"
            local c=M.context(db,raw,false)
            local q=check(M.lookup(c,id,{{5,6}}))
            local a,b=q.parents[1],q.parents[2]
            local g=q.grandparents
            c.freeStock={[a]=4,[b]=1}
            c.freeCopies={
                {id="wrong",kind=a,level=100,parents={body,mate}},
                {id="low",kind=a,level=1,parents={g[1],g[2]}},
                {id="best",kind=a,level=42,plus=12,parents={g[2],g[1]}},
                {id="other",kind=a,level=42,plus=4,parents={g[1],g[2]}},
                {id="second",kind=b,level=36,parents={g[3],g[4]}}}
            local done=check(M.lookup(c,id,{{5,6}}))
            assert(done.cost==0 and done.steps==1 and done.used[a]==1 and done.used[b]==1)
            assert(done.exact.best==a and done.exact.second==b)
            for i,kind in ipairs(done.nextParents) do
                assert(done.nextUids[i]==(kind==a and "best" or "second"))
            end
        """)
