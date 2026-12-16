"""Current build paths, exact ingredients, enhancement and Monsterpedia counts."""
import unittest
import test_build_enhancement
import test_build_peak
import test_scout_talents
import test_plan_tree


class BuildTreeTests(unittest.TestCase):
    def setUp(self):
        test_build_enhancement.BuildEnhancementTests.setUp(self)
        self.vm.execute("""
            T=require('build_tree')
            function preview(people,p)
                local rows,s=scan(people,{goalD},p)
                local reports,bound=P.report({goalD},raw,db,s,p)
                local result=T.project(raw,db,index,goalD,1,reports[1],bound)
                local guide=T.guide(raw,db,index,goalD,1,reports[1],bound)
                assert(guide.treeGoal=='D' and guide.description==result.text)
                return result,rows,s
            end
        """)

    def test_first_pair_and_finished_body(self):
        self.vm.execute("""
            local result=preview({a,b},{})
            assert(result.remaining==1 and result.rows[2].id=='pair')
            assert(result.rows[1].routePicture.state=='batch')
            assert(result.rows[1].routePicture.first.kind=='P')
            body.favorite=true
            result=preview({a,b,body},{})
            assert(result.remaining==0 and not result.rows[1].routePicture)
            assert(result.rows[1].sections[2].text:find('Favorite'))
            assert(require('build_view').action({},'buildPlan',1,{}, {goalD},db)=='tree')
            assert(not require('build_view').action({},'buildPlan',2,{}, {goalD},db))
        """)

    def test_enhancement_uses_actual_checked_gain_and_min_level_forecast(self):
        self.vm.execute("""
            local p=policy()
            body.plus=97
            body.level=1
            local t=preview({body,a},p)
            assert(t.remaining==1 and t.note:find('level 20'))
            body.level=40
            function offer() return {'D'} end
            local t,rows=preview({body,a},p)
            assert(rows[1].buildFinal and t.remaining==1 and not t.note)
            body.plus=100
            t=preview({body,a},p)
            assert(t.remaining==0)
        """)

    def test_forecast_cannot_double_count_or_borrow_a_donor_from_another_slot(self):
        self.vm.execute("""
            local p=policy()
            body.plus,body.level=71,1
            a.level,a.plus=100,50
            p.buildAnchors={ready=1}
            local raw={monsters={a,body}}
            local function estimate()
                return T.project(raw,db,index,goalD,1,nil,p).remaining
            end
            -- Only the first step can use the Lv.100 donor for +12.
            assert(estimate()==7,estimate())
            p.buildUnavailable={[a.id]=2}
            assert(estimate()==10,estimate())
            p.buildUnavailable=nil
            p.buildLocks={[a.id]=2}
            assert(estimate()==10)
        """)

    def test_body_recipe_for_already_registered_species_uses_the_scan(self):
        self.vm.execute("""
            db.wantedGraph={rules={D={{'Z','Q'}},Z={{'P','P'}}},rank={P=1,Q=1,D=1,Z=1},
                carriers={},outputs={'Z','D'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                if x=='1' and y=='3' then return {'Z'} end
                return {'P'}
            end
            local t,rows=preview({a,b,mon('3','P','other')},{minLevel=20,maxPlus=99})
            assert(not rows[1].buildFinal and rows[1].species=='Z')
            assert(t.rows[2].routePicture.kind=='Z')
            assert(t.rows[1].routePicture.kind=='D')
            assert(t.rows[1].routePicture.first.kind=='Z')
            assert(t.remaining==2,t.remaining)
        """)


class TreeDisplayTests(unittest.TestCase):
    def test_rejected_cross_keeps_its_reservations_but_never_projects_a_birth(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            local tree=require("build_tree")
            local p=goldPolicy()
            perfect()
            matter.parents={"P","Z"}
            local raw={monsters={body,matter},registered={D=true,P=true,Q=true,Z=true}}
            local held={[body.id]=true,[matter.id]=true}
            local report={body=body.id,held=held,status="Waiting",detail="Find a better parent",
                condition={a=body.id,b=matter.id,blocked=true},training={}}
            p.buildAnchors,p.buildLocks={[body.id]=1},{}
            local function view()
                local reports,bound=bp.report(p.builds,raw,db,{policy=p,buildReport={report}},p)
                local plan=tree.project(raw,db,index,goalD,1,reports[1],bound)
                local row=require("build_view").model({},raw,db,index,p.builds,reports,bound).rows[1]
                assert(row.remaining==plan.remaining and row.lowerBound==plan.lowerBound)
                return plan,row
            end
            -- Already at +70 and 10/10. A different parent is still required.
            for _,plus in ipairs({70,67}) do
                body.plus=plus
                local plan,row=view()
                assert(plan.remaining==1 and plan.lowerBound and not plan.batch,plan.text)
                assert(plan.rows[1].routePicture.state=="history")
                assert(plan.rows[1].sections[2].text==report.detail)
                assert(row.overview.text==report.detail and not row.overview.locked)
                assert(held[body.id] and held[matter.id])
            end
            -- A useful training hold can still draw the verified future pairing.
            report.condition.blocked,report.training[matter.id]=nil,100
            assert(view().rows[1].routePicture.state=="later")
            -- A finished lock takes precedence over a previous blocked scan.
            report.condition.blocked,report.training=true,{}
            body.plus=70
            p.buildAnchors,p.buildLocks={},{[body.id]=1}
            local done,row=view()
            assert(done.remaining==0 and not done.lowerBound and row.overview.locked)
            assert(done.rows[1].routePicture.state=="history")
        """)

    def test_awakening_tree_in_slot_includes_both_branches_then_prunes_owned_path(self):
        test_scout_talents.TalentTasks.setUp(self)
        self.vm.execute("""
            local tree=require('build_tree')
            local item={species=d,skills={final}}
            local body=carry("bird","extra")
            body.level=1
            for _,lang in ipairs(L.option('').values) do
                L.set(lang)
                local t=tree.project(raw,db,nil,item,1,nil,{})
                assert(t.remaining==4 and #t.hints==1)
                local pic=t.rows[2].routePicture
                assert(pic and pic.first.first and pic.second.second)
                local rows=require('build_view').model({},raw,db,{}, {item}).rows
                assert(rows[1].remaining==4 and rows[1].detailActions[3].id=='buildPlan')
                local progress=rows[1].sections[2]
                assert(progress.estimate==t.text and progress.buildSources[1].label==t.hints[1].label)
            end
            carry('trained',first).kind=s
            local t=tree.project(raw,db,nil,item,1,nil,{})
            assert(t.remaining==3)
            assert(not t.rows[2].routePicture.first.first)
        """)

    def test_dex_count_is_visible_on_both_tree_and_goal(self):
        test_plan_tree.PlanTreeTests.setUp(self)
        self.vm.execute("""
            local s,rows=chain()
            local m=view.model(s.raw,s.db,{wantedEnabled=true,wantedSpecies={'T'}},s.wantedRoute,rows)
            local guide=m.planTree(m.rows[1])
            local text=require('synth_locale').t('预计还需合成 %d 次','Estimated syntheses left: %d'):format(3)
            local info=guide.rows[1].sections
            assert(info[#info].text==text,info[#info].text)
            for _,v in ipairs(m.rows[1].sections) do if v.text==text then return end end
            error('missing Monsterpedia estimate')
        """)
