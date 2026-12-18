"""Rebuild a named favourite one confirmed generation at a time."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import test_build_rework


class Progressive(unittest.TestCase):
    def setUp(self):
        test_build_rework.ReworkTests.setUp(self)
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.vm.globals().root = (Path(folder.name) / "slot").as_posix()
        self.vm.execute("""
            p.buildSeedMode,p.buildTrain='strict',true
            body.level,matter.level=100,100
            function stats(value) return {value,value,value,value,value,value} end
            -- Keep the original six birth thresholds after the +70
            -- enhancement grants 94, 44, 46, 41, 38 and 56 points.
            body.baseStats,matter.baseStats=stats(650),{224,314,266,436,418,376}
            cond=require("build_condition")
            strategy=require("build_strategy")
        """)

    def test_comparison_survives_search_review_and_real_stat_recheck(self):
        self.vm.execute("""
            local rows,s=scan({body,matter},p.builds,p)
            local report=s.buildReport[1]
            local step=report.progress
            assert(step.before==595 and step.after==87 and not report.finished)
            assert(rows[1].buildProgress.after==87)
            for _,lang in ipairs(require('synth_locale').option("").values) do
                require('synth_locale').set(lang)
                assert(strategy.step(step):find('595') and strategy.step(step):find('87'))
                for i=1,7 do assert(#strategy.words()[i]>0) end
            end
            local job=plan()
            assert(job.rows[1].reworkProgress.after==87)
            -- The live body now needs 21 seeds and the checked cross 36.
            body.baseStats,matter.baseStats=stats(1300),stats(50)
            assert(not B.recheck(job,raw))
            assert(not B.prepare(rows,raw,"room",s.policy))
            assert(cond.assess(p,1,body,matter,db).condition.blocked)
            assert(not cond.progress(p,1,body,matter))
        """)

    def test_unknowns_estimates_and_other_slots_never_authorize_an_intermediate(self):
        self.vm.execute("""
            body.level=76
            local train=cond.assess(p,1,body,matter,db)
            assert(train.training[body.id]==100 and train.condition.improving)
            assert(not cond.progress(p,1,matter,body))
            body.level=100
            for _,mode in ipairs({'strict','best'}) do
                p.buildSeedMode=mode
                -- With no verified book the intermediate covers all birth rolls.
                assert(cond.progress(p,1,body,matter).after==(mode=='best' and 171 or 87))
                body.completionUnverified=true
                assert(cond.assess(p,1,body,matter,db).condition.blocked)
                body.completionUnverified=nil
                local goal=p.builds[1]
                p.builds[1]=goalD
                assert(cond.assess(p,1,body,matter,db).condition.blocked)
                p.builds[1]=goal
            end
            matter.baseStats=nil
            assert(cond.assess(p,1,body,matter,db).condition.blocked)
        """)

    def test_fresh_request_persists_exclusion_without_consumption_and_can_repeat(self):
        self.vm.execute("""
            local prefs=require('synthesis_settings').open(root)
            local editor=require('build_view')
            local locked=p.builds
            local result,builds=editor.optimize({},'freshBuild',1,locked,{monsters={body,matter}},{{body=body.id,finished=true}})
            assert(result=='save' and builds[1].fresh==body.completionToken and not builds[1].rework)
            assert(prefs:setBuilds(builds,prefs:read().generation,db))
            local restored=prefs:read()
            local b=restored.builds[1]
            assert(b.fresh==body.completionToken and b.redo[b.fresh] and not b.rework)
            assert(not R.match({b},{body})[1])
            local rows,s=scan({body,matter},restored.builds,p)
            assert(not S.anchorEligible(body,s.policy) and not S.flags(body,s.policy))
            for _,r in ipairs(rows) do assert(r.a~=body.id and r.b~=body.id) end
            local result,items=editor.optimize({},'freshBuild',1,{b},{monsters={body}},nil)
            assert(result=='save' and items[1].redo[body.completionToken] and not items[1].rework)
            assert(not R.match(items,{body})[1])
        """)

    def test_raise_another_on_locked_slot_is_keyboard_pad_and_mouse_reachable(self):
        import test_mouse_panel
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            local db={species={gem={name='Gem',rank='A'}},skills={a={name='Talent'}},maxPoints={a=100}}
            local uid='0123456789abcdef'
            local builds={[3]={species='gem',skills={'a'}}}
            local src={id='one',kind='gem',completed=true,completionToken=uid,level=100,plus=70,size='S',skills={{id='a',points=100}}}
            local raw={monsters={src}}
            for _,code in ipairs({'zh-Hans','zh-Hant','en','fr','it','de','es','ja','ko'}) do
                require('synth_locale').set(code)
                local model=editor.model({slot=3},raw,db,{},builds,{[3]={finished=true,body='one',status='Done'}},{buildLocks={one=3}})
                local title=require('build_strategy').another().label
                local slot=model.rows[3]
                assert(slot.canStartFresh and slot.bodyId==src.id and slot.reworkToken==uid)
                assert(V.panel(pc,require('workshop_ui').workspace(model),cb))
                local ui=assert(V.padOwner())
                local alternative=assert(ui.nav.keys.previewFresh[1])
                assert(alternative.padScroll==ui.detailScroll and alternative.padRow.owner==3)
                ui.nav.focus=ui.nav.keys.buildSections[1]
                assert(V.handlePad('down') and ui.nav.focus==alternative,code)
                local count=#events
                assert(V.handlePad('accept') and #events==count+1 and events[#events][1]=='freshBuild')
                V.resetPad()
                click(title)
                assert(#events==count+2 and events[#events][1]=='freshBuild' and events[#events][2]==3,code)
                V.close(true)
            end
        """)

    def test_subsequent_generation_is_bound_only_when_live_projection_still_exceeds_budget(self):
        for born in (310, 650):
            with self.subTest(born=born):
                self.vm.globals().born = born
                self.vm.execute("""
                    local store=assert(require("completed_store").open(root..born))
                    local live={monsters={body,matter},saveKey='replay'}
                    assert(store:bind(live))
                    assert(store:add(body,goalD))
                    assert(store:choose(body,'custom'))
                    local build=p.builds[1]
                    build.rework,build.redo=body.completionToken,{[body.completionToken]=true}
                    local job=plan()
                    job.pairSession,raw.pairSession='live','live'
                    local prefs=require('synthesis_settings').open(root..born..'prefs')
                    prefs.read=prefs.readLegacy  -- receipt recorded before migration
                    local settings=assert(prefs:setBuilds(p.builds,prefs:read().generation,db))
                    local child=known(mon("ab","D","a","b","c"),{"D","Q"},{"D","Q","P","Z"})
                    child.plus,child.level,child.baseStats=70,1,stats(born)
                    local row=job.rows[1]
                    child.skills={}
                    for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
                    assert(B.advance(job,raw,"room",0,function() return true,nil,"ab" end))
                    local result={nativeRoster=true,pairSession='live',saveKey='replay',monsters={child}}
                    assert(B.advance(job,result,"room",1,function() error("unexpected extra submit") end))
                    assert(require("build_rework").transfer(result,job,store,prefs,settings,db))
                    local saved=prefs:read().builds[1]
                    assert(child.completed and store.records[child.id].choice=="custom")
                    if born==310 then
                        assert(saved.rework==child.completionToken and saved.redo[saved.rework])
                        assert(job.policy.buildAnchors[child.id]==1)
                    else
                        assert(not saved.rework and not saved.redo)
                        assert(job.policy.buildLocks[child.id]==1)
                    end
                """)
