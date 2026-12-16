"""A missing source takes precedence over body work in every build view."""
import unittest

import test_scout_talents


class MissingTasks(unittest.TestCase):
    def setUp(self):
        test_scout_talents.TalentTasks.setUp(self)
        self.vm.execute("""
            donors=require("build_donors")
            tree=require("build_tree")
            view=require("build_view")
            db.skills.donor={name="Recruit"}
            db.skills.unknown={name="Mystery"}
            db.skills.t={name="Base"}
            db.skills.high={name="Upgrade"}
            db.skills.body={name="Innate"}
            idx={recipes={nextSkills={t={"high"}},groups={
                [final]={{first},{second}},[first]={{novice},{fighter}},[second]={{fighter},{dragon}}
            }}}
            function notice(index,report,rows)
                local s=tasks.forecast(raw,db,settings,{})
                s.eligible,s.wantedRoute={},nil
                s.index,s.buildReport=index,report
                local p={search=s,rows=rows or {},scope={base={},mode="all",rows={},excluded={}}}
                local model=require("workshop_ui").preview(p,nil,true)
                tracker.remember(p,model,true)
                return tracker.remaining(raw,true),model
            end
        """)

    def test_registered_recruit_and_unverified_source_are_distinct(self):
        self.vm.execute("""
            attackBuild(1,"high","donor","unknown")
            carry("bird","body").level=3
            local list,model=notice(idx)
            assert(#list.items==2)
            expect(list,k,1)
            local unknown
            for _,item in ipairs(list.items) do
                if item.kind==k then assert(item.reason=="Recruit")
                else unknown=item end
            end
            assert(unknown.mode=="talent" and unknown.name=="Mystery")
            assert(unknown.action==donors.unknown() and not unknown.location:find("共斗"))
            assert(model.scoutClaims.buildNeeds.donor and model.scoutClaims.buildNeeds.unknown)
            assert(not model.scoutClaims.buildNeeds.high)
            local check=model.scoutClaims.checkedBuilds[1]
            assert(#check.missingSkills==2 and #check.missingSources==2)
            local m=carry("recruit","donor")
            m.kind=k
            local list=notice(idx)
            assert(#list.items==1 and list.items[1].name=="Mystery")
            carry("last","unknown").kind=g
            expect(notice(idx),d,1,"bird")
        """)

    def test_waiting_survives_a_checked_independent_skill_pair_and_field_refresh(self):
        self.vm.execute("""
            attackBuild(1,"high",final,"body")
            carry("bird","body").level=3
            local report={missingSkills={final},missingSources={novice,fighter,dragon}}
            local p=tasks.forecast(raw,db,settings,{})
            p.index,p.buildReport=idx,{report}
            local rows={{a="1",b="2",species=g,buildSlot=1}}
            tracker.remember({search=p,rows=rows},{},true)
            local function verify()
                local list=tracker.remaining(raw,true)
                assert(#list.items==1 and list.items[1].mode=="talent")
                assert(list.items[1].action==guide.detail(raw,db,final,1).action)
                assert(list.items[1].location==guide.detail(raw,db,final,1).label)
            end
            verify()
            L.set("fr")
            verify()
            assert(tracker.remaining(raw,false).items[1].mode=="talent")
            L.set("zh-Hans")
            installHUD()
            update()
            assert(display.items[1].location:find("共斗"))
            carry("gift",final).kind=s
            update()
            expect(display,d,1,"bird")
        """)

    def test_tree_overview_and_hud_agree_in_each_language(self):
        self.vm.execute("""
            attackBuild(1,final,"high","body")
            local item=settings.builds[1]
            carry("bird","body").level=3
            carry("used",first).kind=g
            local policy=tasks.forecast(raw,db,settings,{}).policy
            local seen={}
            for _,code in ipairs(L.option("").values) do
                L.set(code)
                local tip=guide.detail(raw,db,final,1)
                local status,text=donors.blocked({final},db,{fighter,dragon},raw,true,policy)
                assert((not seen[status] or code=="zh-Hant") and #status>0,code)
                seen[status]=true
                assert(text:find(tip.label,1,true) and text:find(tip.action,1,true),code)
                assert(not text:find(guide.detail(raw,db,novice,1).action,1,true))
                local row=view.model({},raw,db,idx,settings.builds,nil,policy).rows[1]
                assert(row.cells[1].text==status and row.overview.label==status)
                assert(row.overview.text==text)
                local tree=tree.project(raw,db,idx,item,1,nil,policy)
                local root=tree.rows[1]
                assert(root.sections[1].countSummary and root.sections[2].label==status)
                assert(root.sections[2].text==text)
                assert(root.routePicture.first.state=="owned" and root.routePicture.second.state=="later")
                local list=notice(idx)
                assert(#list.items==1 and list.items[1].location==tip.label)
            end
        """)

    def test_no_body_while_waiting_and_no_stale_gate_after_native_offer(self):
        self.vm.execute("""
            attackBuild(1,"body","donor","high")
            local list=notice(idx)
            assert(#list.items==1)
            expect(list,k,1)
            local checked={status="Preparing",detail="Native offer"}
            local row=view.model({},raw,db,idx,settings.builds,{checked}).rows[1]
            assert(row.cells[1].text=="Preparing")
            assert(not donors.missing(settings.builds[1],db,idx,raw,checked))
            local fresh=notice(idx,{checked})
            expect(fresh,d,1)
        """)
