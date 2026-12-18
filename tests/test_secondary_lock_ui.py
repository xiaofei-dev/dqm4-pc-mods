"""A locked archive can fail today's secondary without permitting a new birth."""
import unittest

import test_build_peak
import test_completed_view
import test_mouse_panel


class LockedSecondaryTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            perfect()
            body.level,body.completed,body.favorite,body.protected=100,true,true,true
            body.completionToken='0123456789abcdef'
            body.archivedBuild=R.copy({goalD})[1]
            for i=1,6 do body.baseStats[i]=9999 end
            goalD.secondary=5
            local roster={monsters={body},registered={}}
            p=goldPolicy()
            editor=require('build_view')
            completed=require('completed_view')
            function inspect()
                local report,bound=bp.report(p.builds,roster,db,nil,p)
                local slot=editor.projectSlots(roster,db,index,p.builds,report,bound)[1]
                local page=completed.model(roster,{[body.id]={build=body.archivedBuild}},db,p.builds,body.id,p)
                local row=page.rows[1]
                page.ensureDetails(row)
                return slot,row,bound,report,roster
            end
        """)

    def test_legacy_and_same_goal_locks_are_not_green_and_never_authorize_another_id(self):
        self.vm.execute("""
            local lang=require('synth_locale')
            local names=require('build_secondary')
            for _,code in ipairs(lang.option('').values) do
                lang.set(code)
                for _,archive in ipairs({false,5}) do
                    body.archivedBuild.secondary=archive or nil
                    local s,row,bound,report,raw=inspect()
                    assert(report[1].finished and report[1].secondaryPending and not report[1].strict)
                    assert(bound.buildLocks[body.id]==1 and not S.flags(body,bound))
                    assert(s.canStartFresh and not s.optimizing and s.reworkToken==body.completionToken)
                    assert(not s.card.trained and not s.card.secondaryMet and s.card.secondaryScore==6)
                    assert(s.cells[1].role=='gold' and s.overview.secondaryPending and s.overview.locked)
                    assert(s.remaining==nil and s.estimate==names.words()[5] and s.card.growth.role~='ok')
                    assert(row.secondaryPending and row.remaining==nil and row.teamStatus.kind=='training')
                    assert(row.rebuildLink.slot==1 and row.rebuildLink.id=='viewReserveBuild')
                    assert(row.sections[#row.sections].role~='ok' and not goalD.rework)
                    local function start(token)
                        return editor.optimize({},'freshBuild',1,p.builds,raw,report,{reworkToken=token})
                    end
                    assert(not start('ffffffffffffffff'))
                    local ok,items=start(s.reworkToken)
                    assert(ok=='save' and items[1].fresh==body.completionToken and not items[1].rework and not items[1].reworkChild)
                    assert(not goalD.rework and body.completed and body.favorite)
                    items[1].reworkChild=true
                    local _,repeated=editor.optimize({},'freshBuild',1,items,raw,{})
                    assert(not repeated[1].reworkChild and not repeated[1].rework)
                end
            end
        """)

    def test_missing_or_changed_evidence_cannot_repaint_as_finished_or_enable_rebuild(self):
        self.vm.execute("""
            local s,row,bound,report,raw=inspect()
            report[1].secondaryPending=nil
            local stale=editor.projectSlots(raw,db,index,p.builds,report,bound)[1]
            assert(stale.remaining==nil and stale.overview.secondaryPending)
            body.parents={'D','P'}
            s,row=inspect()
            assert(row.teamStatus.kind=='full' and not row.secondaryPending)
            assert(s.remaining==0 and s.card.trained and not s.overview.secondaryPending)
            body.completionUnverified=true
            s,row=inspect()
            assert(s.canStartFresh and not s.reworkToken and not row.rebuildLink and not s.card.trained and s.remaining~=0)
            assert(row.teamStatus.kind~='full' and row.secondaryPending)
            body.parents,body.grandparents=nil,nil
            s,row=inspect()
            assert(s.canStartFresh and not s.reworkToken and not row.rebuildLink and not s.card.trained and s.remaining~=0)
            assert(row.teamStatus.kind~='full' and row.secondaryPending)
        """)

    def test_another_secondary_is_a_different_build_even_for_identical_talents(self):
        self.vm.execute("""
            body.archivedBuild.secondary=3
            local s,row,bound=inspect()
            assert(not bound.buildLocks[body.id] and s.canStartFresh and not s.reworkToken and not row.rebuildLink)
            assert(body.completed and not S.flags(body,bound))
        """)

    def test_a_perfect_forecast_for_another_uid_does_not_turn_the_portrait_green(self):
        self.vm.execute("""
            local s,row=inspect()
            local part={card=s.card,spec=goalD,label='Gold',plan={remaining=0},estimate='0',
                teamStatus=row.teamStatus,matchText='6/8',teamTalents={}}
            local team={id='team-demo',label='Demo',sections={{},part},teamReady={'other'}}
            local member=require('build_browser').member(team,1,db)
            assert(member.overview.secondaryPending and not member.overview.locked)
            assert(member.remaining==nil and member.estimate==require('build_secondary').words()[5])
            assert(part.plan.remaining==0 and not member.card.trained)
        """)

    def test_manual_compare_keeps_the_warning_when_talents_are_also_missing(self):
        self.vm.execute("""
            local choice=require('completed_compare').options(body,db,p.builds)[1].id
            body.skills={}
            local page=completed.model({monsters={body}},{[body.id]={choice=choice}},db,p.builds,body.id,p)
            local row=page.rows[1]
            page.ensureDetails(row)
            assert(row.teamStatus.kind=='owned' and row.secondaryPending and not row.remaining)
            assert(not row.rebuildLink and body.completed)
        """)


class LockedSecondaryDispatchTests(unittest.TestCase):
    def test_completed_link_visits_same_slot_and_only_rebuild_enables_consent(self):
        test_completed_view.CompletedViewTests.room(self).execute("""
            local db=require('catalog').load()
            db.species.p.catalogId='ゴールデンスライム'
            db.species.p.rank='A'
            db.species.n={catalogId='ピッキー',rank='G',name='N'}
            db.species.q={catalogId='おどるほうせき',rank='G',name='Q'}
            db.species.z={catalogId='ダークドレアム',rank='S',name='Z'}
            first.level,first.plus,first.size,first.personality=100,70,'S','冷静'
            first.parents,first.grandparents={'p','q'},{'p','n','q','z'}
            first.baseStats={9999,9999,9999,9999,9999,9999}
            local prefs=require('synthesis_settings').open()
            local build={species='p',skills={'hp2'},focus=6,size='S'}
            local s=assert(prefs:setBuilds({[3]=build},prefs:read().generation,db))
            ui.dispatch('builds')
            assert(first.completed and first.favorite and first.completionToken)
            build.secondary=5
            assert(prefs:setBuilds({[3]=build},s.generation,db))
            ui.dispatch('completed')
            assert(#P.page(ui)==1)
            local row=assert(P.selected(ui))
            assert(row.secondaryPending and row.rebuildLink and row.rebuildLink.slot==3)
            P.action(ui,row.rebuildLink,row.rebuildLink.slot)
            assert(ui.model.screen=='builds' and ui.selected==3)
            local slot=ui.model.rows[3]
            assert(slot.canStartFresh and slot.overview.secondaryPending and not prefs:read().builds[3].rework)
            P.action(ui,{id='freshBuild',reworkToken=slot.reworkToken},3)
            retrieve()
            assert(started==0)
            ui.dispatch('builds')
            assert(prefs:read().builds[3].fresh==first.completionToken and ui.model.rows[3].canStartFresh)
            ui.dispatch('cancelOptimizeBuild',3)
            assert(not prefs:read().builds[3].rework and first.completed and first.favorite and started==0)
        """)

    def test_real_widget_shortcut_and_manual_rebuild_across_languages(self):
        test_mouse_panel.MousePanelTests.setUp(self)
        test_mouse_panel.MousePanelTests._run_widget_case(self, """
            local lang=require('synth_locale')
            local editor=require('build_view')
            local view=require('completed_view')
            local ws=require('workshop_ui')
            local labels=require('build_secondary')
            local db={species={gold={name='Gold',rank='A',catalogId='ゴールデンスライム'}},
                skills={a={name='A'}},maxPoints={a=100}}
            local saved={species='gold',focus=6,size='S',skills={'a'}}
            local m={id='one',kind='gold',completed=true,favorite=true,completionToken='0123456789abcdef',
                level=100,plus=70,size='S',personality='冷静',skills={'a'},archivedBuild=saved,
                parents={'スライム','おどるほうせき'},grandparents={'スライム','ピッキー','おどるほうせき','ダークドレアム'},
                baseStats={9999,9999,9999,9999,9999,9999}}
            local raw={monsters={m}}
            local builds={[2]={species='gold',focus=6,secondary=5,size='S',skills={'a'}}}
            local policy={builds=builds,buildMaxPlus=true}
            local window=P.window
            for _,code in ipairs(lang.option('').values) do
                lang.set(code)
                for _,width in ipairs({760,1152}) do
                    P.window=function(s,pref,...) return window(s,{width=width,height=480},...) end
                    local clicked
                    local function dispatch(action,id,v)
                        if action=='select' then return end
                        assert(id==2)
                        if action=='viewReserveBuild' then
                            local report,bound=require('build_planner').report(builds,raw,db,nil,policy)
                            local model=editor.model({slot=id},raw,db,{},builds,report,bound)
                            assert(V.panel(pc,ws.workspace(model),dispatch))
                        else
                            assert(action=='freshBuild' and v.reworkToken==m.completionToken)
                            clicked=true
                        end
                    end
                    local archive=view.model(raw,{one={build=saved}},db,builds,'one',policy)
                    assert(V.panel(pc,ws.workspace(archive),dispatch))
                    local row=P.selected(V.padOwner().state)
                    assert(row.rebuildLink and not clicked,code)
                    click(row.rebuildLink.label)
                    assert(V.selectedId()==2 and not clicked)
                    click(require('build_strategy').another().label)
                    assert(clicked and not builds[2].rework and m.completed)
                    V.close()
                end
            end
        """)
