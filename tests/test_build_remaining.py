"""The graduation count is a forecast of births, not leveling or book use."""
import unittest
import test_build_peak
import test_build_enhancement
import test_scout_talents


class BuildRemainingTests(unittest.TestCase):
    def test_view_uses_current_dlc_preference_without_editing_scan(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local p=goldPolicy()
            local raw={monsters={body}}
            local bp=require('build_planner')
            local scan={moleDlc=true,policy=p}
            local _,off=bp.report(p.builds,raw,db,scan,p,false)
            assert(off.moleDlc==false and scan.moleDlc==true)
            scan.moleDlc=false
            local _,saved=bp.report(p.builds,raw,db,scan,p)
            assert(saved.moleDlc==false)
            local _,on=bp.report(p.builds,raw,db,scan,p,true)
            assert(on.moleDlc==true and scan.moleDlc==false)
        """)

    def test_unscanned_unknown_held_and_complete_use_one_consistent_heading(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local T=require("build_tree")
            local C=require("synthesis_count")
            local L=require("synth_locale")
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local raw={monsters={body}}
                local function review(p,report,remaining,lower,scanned)
                    local plan=T.project(raw,db,index,goalD,1,report,p)
                    local tree=T.guide(raw,db,index,goalD,1,report,p)
                    local root=tree.rows[1]
                    local label=C.label(remaining,lower,scanned)
                    assert(plan.scanned==scanned and plan.remaining==remaining and plan.lowerBound==lower,plan.text)
                    assert(plan.text==label and tree.description==label and tree.routeEstimate==label)
                    assert(root.estimate==label and root.sections[1].countSummary and root.sections[1].text==label)
                end
                local p=goldPolicy()
                review(p,nil,nil,false,false)
                review(p,{needsScan=true,status='Status from a previous language'},nil,false,false)
                review(p,{gift=true},nil,false,true)
                review(p,{pendingDex=true},1,true,true)
                review(p,{pair={a='missing',b=body.id,species='D'}},nil,false,true)
                body.parents,body.grandparents={},{}
                p.buildAnchors={[body.id]=1}
                review(p,{body=body.id},3,true,true)
                body.grandparents=nil
                review(p,{body=body.id},nil,false,true)
                perfect()
                body.personality='普通'
                p.buildAnchors,p.buildLocks=nil,{[body.id]=1}
                review(p,{finished=true,body=body.id},0,false,true)
            end
        """)

    def test_held_complement_and_fallback_enhancement_are_estimates(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local tree=require('build_tree')
            local function calculate(people)
                local p=goldPolicy()
                local _,s=scan(people,p.builds,p)
                local r,bound=bp.report(p.builds,raw,db,s,p)
                return tree.project(raw,db,index,goalD,1,r[1],bound)
            end
            body.plus=30
            local result=calculate({body,nature,matter,mystery})
            assert(result.remaining>3 and not result.lowerBound and result.note,result.text)
            body.parents={'D','P'}
            body.plus=70
            matter.parents={'Q','Z'}
            matter.level=1
            result=calculate({body,matter})
            assert(result.remaining==1 and not result.lowerBound and not result.note,result.text)
            body.skills={{id='a'}}
            body.parents={}
            body.level=1
            -- The selected Q × Z → Z skill carrier also supplies two
            -- grandparents. Only one more branch and the final cross remain.
            offer=function() return {'Z'} end
            result=calculate({body,nature,known(mon('06','Q','b','other')),mystery})
            assert(result.remaining==3 and result.lowerBound,result.text)
        """)

    def test_transfers_apply_real_enhancement_and_never_use_the_body_twice(self):
        test_build_enhancement.BuildEnhancementTests.setUp(self)
        self.vm.execute("""
            local tree=require('build_tree')
            local p=policy()
            body.skills={{id='c'}}
            local both=mon('combined','P','a','b')
            local function cost(monsters)
                local r=tree.project({monsters=monsters},db,index,goalD,1,{body=body.id},p)
                return r.remaining
            end
            body.level,body.plus=1,96
            assert(cost({body,a,b,both})==1)
            assert(cost({both,a,b,body})==1)
            p.buildUnavailable={combined=2}
            assert(cost({body,both,a,b})==2)
            p.buildUnavailable=nil
            body.level,body.plus=100,70
            -- First birth reaches +82. Subsequent Lv.20 pairs grant +3.
            assert(cost({body,both})==7)
        """)

    def test_batch_output_prunes_the_online_skill_branch_but_not_its_transfer(self):
        test_scout_talents.TalentTasks.setUp(self)
        self.vm.execute("""
            local T=require('build_tree')
            local item={species=d,skills={final}}
            local before=#raw.monsters
            carry('bird','extra')
            carry('one',novice).kind=s
            carry('two',fighter).kind=s
            local r={body='bird',pair={a='one',b='two',species=s,required={[first]=true}}}
            -- Birth of the first branch, second branch, fusion, transfer.
            local plan=T.project(raw,db,nil,item,1,r,{})
            assert(plan.remaining==4,plan.text)
            assert(not plan.rows[3].routePicture.first.first)
            carry('other',second).kind=s
            plan=T.project(raw,db,nil,item,1,r,{})
            assert(plan.remaining==3,plan.text)
            local p={buildUnavailable={other=2}}
            assert(T.project(raw,db,nil,item,1,r,p).remaining==4)
            r.pair.required={[final]=true}
            assert(T.project(raw,db,nil,item,1,r,p).remaining==2)
            assert(#raw.monsters==before+4)
        """)
