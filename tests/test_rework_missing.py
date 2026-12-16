"""A saved rework can pause without substituting another monster."""
import unittest

import test_build_rework


class ReworkMissingTests(unittest.TestCase):
    setUp = test_build_rework.ReworkTests.setUp

    def test_absent_parent_or_unverified_pedigree_never_shows_a_spare(self):
        self.vm.execute("""
            local locale=require('synth_locale')
            local view=require('build_view')
            local tree=require('build_tree')
            local spare=known(mon('06','D','a','b','c'),{'D','Q'})
            spare.plus=70
            local previous,policy=bp.report(p.builds,{monsters={body,matter}},db,nil,p)
            assert(previous[1].body==body.id)
            local snapshot={policy=policy,buildReport=previous}
            local text={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                for i=1,3 do
                    local roster={monsters={spare,matter},registered={}}
                    if i==3 then
                        body.completionUnverified=true
                        table.insert(roster.monsters,body)
                    end
                    local report,bound=bp.report(p.builds,roster,db,i==2 and snapshot or nil,p)
                    local r=report[1]
                    assert(r.reworkPaused and not r.body and not r.finished and not r.pair and not r.needsScan)
                    assert(not bound.buildBodies or not bound.buildBodies[1])
                    local rows=view.projectSlots(roster,db,{},p.builds,report,bound)
                    local row=rows[1]
                    assert(row.optimizing and not row.canOptimize and not row.card.uid)
                    assert(row.cells[1].short==r.status)
                    assert(row.remaining==nil and row.estimate==r.status and row.overview.text==r.detail)
                    local plan=tree.project(roster,db,{},p.builds[1],1,r,bound)
                    assert(not plan.currentId and not plan.remaining and plan.rows[1].sections[1].text==r.detail)
                    local action,restored=view.optimize({},'cancelOptimizeBuild',1,p.builds,roster,report)
                    assert(action=='save' and not restored[1].rework and not restored[1].redo)
                    assert(p.builds[1].rework==body.completionToken)
                    assert(not spare.completed and body.completed and body.favorite)
                    assert(not text[r.detail] or text[r.detail]==code)
                    text[r.detail]=code
                    body.completionUnverified=nil
                end
            end
            assert(previous[1].body==body.id and policy.buildBodies[1]==body)
        """)

    def test_special_recipe_preserves_the_live_body_and_allows_valid_eight_point_branches(self):
        self.vm.execute("""
            local limits=require('build_limits')
            local view=require('build_view')
            local family,byName={},{}
            for _,s in pairs(require('species_recipes').species) do
                local f=P.family(nil,s[1])
                if f then family[f]=s[1] end
                byName[s[1]]={rank=s[3],name=s[1]}
            end
            local model={species=byName,skills=db.skills}
            local function verify(kind,focus,goal)
                local b={species=kind,focus=focus,skills={'a','b','c'},size='S'}
                local t=limits.target(b)
                assert(t.score==goal and not P.included(focus,P.family(nil,kind)))
                local g={family[t.left[1]],family[t.left[2]],family[t.right[1]],family[t.right[2]]}
                local m=known(mon('08',kind,'a','b','c'),{t.a,t.b},g)
                local policy={buildMaxPlus=true,builds={b},maxPlus=50,minLevel=10}
                R.setCaps(policy,model)
                m.personality,m.plus=P.targetNature(focus),policy.buildCaps[1].cap
                local raw={monsters={m},registered={}}
                m.completed,m.completionToken=true,'0000111122223333'
                assert(P.check(policy,1,m).met)
                local original=policy.builds[1]
                original.rework,original.redo=m.completionToken,{[m.completionToken]=true}
                local report,bound=bp.report(policy.builds,raw,model,nil,policy)
                local r=report[1]
                assert(r.reworkPaused and r.body==m.id and r.detail:find(r.note,1,true))
                assert(not P.check(bound,1,m).direct and not S.anchorEligible(m,bound))
                local rows=view.projectSlots(raw,model,{},policy.builds,report,bound)
                assert(rows[1].overview.text==r.note and not rows[1].remaining)
                assert(rows[1].card.uid==m.id and rows[1].optimizing)
                assert(view.optimize({},'cancelOptimizeBuild',1,policy.builds,raw,report)=='save')
                local scoring={}
                for f=1,8 do
                    if P.included(focus,f) then scoring[#scoring+1]=family[f] end
                end
                m.parents={scoring[1],scoring[2]}
                local mate=known(mon('09',scoring[3],'a','b'),{scoring[3],scoring[4]})
                local nextReport,nextPolicy=bp.report(policy.builds,raw,model,nil,policy)
                assert(P.predict(b,m,mate)==8)
                assert(P.check(nextPolicy,1,m).direct==(goal==8))
                assert(P.gain(nextPolicy,1,m,mate,m.plus)==(goal==8))
                assert((nextReport[1].reworkPaused==true)==(goal>8))
            end
            verify('ギュメイ将軍',5,8)
            verify('スカルドン',3,8)
            verify('アイアンタートル',4,8)
            verify('オーシャンクロー',5,9)
            verify('さまようよろい',6,10)
        """)
