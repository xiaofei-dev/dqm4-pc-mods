"""Keep the two generations of a dual build on one feasible route."""
import unittest

import test_build_peak


class DualSourceTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            goalD.secondary=5
            p=goldPolicy()
            p.buildSeedMode='ignore'
            function holds(list)
                return P.sources(goalD,body,p.buildFamilies,list,p,1,db)
            end
        """)

    def test_founder_keeps_the_complement_even_if_it_cannot_start(self):
        self.vm.execute("""
            for _,list in ipairs({{nature,matter,mystery},{matter,mystery,nature}}) do
                local picked=holds(list)
                assert(#picked==3 and picked[1]~=nature)
                assert(P.gain(p,1,body,picked[1],70))
                local child={kind=body.kind,parents={body.kind,picked[1].kind},plus=70}
                assert(P.partner(p,1,child,picked[2],picked[3],nature.kind))
            end
        """)

    def test_terminal_cross_with_different_families_must_reach_cap(self):
        self.vm.execute("""
            body.parents={'D','Q'}
            body.plus,nature.plus,mystery.plus=5,1,1
            nature.level,mystery.level=100,100
            assert(not P.partner(p,1,body,nature,mystery,nature.kind,1))
            assert(not P.partner(p,1,body,nature,mystery,nature.kind))
            body.plus=50
            assert(P.partner(p,1,body,nature,mystery,nature.kind,1))
        """)

    def test_prepared_sibling_uses_the_donor_that_keeps_the_cap_reachable(self):
        self.vm.execute("""
            local stronger=known(mon('06','キラーマシン2','a'))
            stronger.plus,stronger.level=50,10
            matter.plus,matter.level=1,100
            body.plus,nature.plus=1,1
            nature.parents={'P','Z'}
            for _,list in ipairs({{nature,matter,stronger},{stronger,matter,nature}}) do
                local picked,_,_,_,_,sibling=holds(list)
                assert(sibling==nature and picked[1]==stronger and picked[2]==nature)
            end
        """)

    def test_perfect_rebuild_without_a_viable_branch_does_not_claim_founder(self):
        self.vm.execute("""
            goalD.rework='0123456789abcdef'
            goalD.redo={[goalD.rework]=true}
            p=goldPolicy()
            body.completed,body.completionToken=true,goalD.rework
            perfect()
            body.parents={'D','P'}
            local c=P.check(p,1,body)
            assert(c.reworking and c.secondaryMet and c.score==10 and not c.direct)
            assert(not P.gain(p,1,body,matter,70))
        """)

    def test_rare_cross_requires_exact_inputs_and_preserves_native_ids(self):
        self.vm.execute("""
            db=setmetatable({species=db.species},{__index=db})
            db.species.D.catalogId,db.species.D.rank='ゾーマ','X'
            db.species.P.catalogId='いっかくうさぎ'
            db.species.Q.catalogId='おおめだま'
            db.species.Z.catalogId='スキッパー'
            goalD.focus,goalD.secondary=2,1
            body.parents,body.plus={'ドラゴン','がいこつ'},100
            p=goldPolicy()
            local x,y=known(mon('05','ももんじゃ','a')),known(mon('06','ベビーサタン','a'))
            x.level,y.level=100,100
            local picked,missing,ready,_,_,_,recipe=holds({x,y,nature,matter})
            assert(#picked==2 and picked[1]==nature and picked[2]==matter)
            assert(not ready and #missing==0 and recipe.output=='スキッパー')
            picked,missing,ready,_,_,_,recipe=holds({x,y,nature})
            assert(#picked==1 and picked[1]==nature and #missing==0 and recipe.inputs[2]=='おおめだま')
            local rows,s=scan({body,nature},p.builds,p)
            raw.pairSession=true
            local claims,sections={},{}
            require('scout_builds').append(raw,db,s.policy,{},rows,claims,sections,true,s.buildReport,index)
            local valid=false
            for _,task in ipairs(sections[1].members) do
                if task.uid==body.id and task.mode=='build' then
                    assert(task.text:find(db.species.Q.name,1,true))
                    valid=true
                end
                assert(not task.family)
            end
            assert(valid)
        """)
