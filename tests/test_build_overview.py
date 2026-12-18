"""The user can compare six-stat gaps before spending the selected pair."""
import unittest

import test_build_peak


class BuildOverviewTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            p=goldPolicy()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            tip=require('build_seed_tip')
            function forecast()
                return tip(p,1,'D',body,matter,db)
            end
        """)

    def test_saved_slot_optimization_mouse_and_pad_in_all_languages(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            local db={species={gem={name='Gem',rank='A'}},skills={a={name='Talent'}},maxPoints={a=100}}
            local builds={[3]={species='gem',skills={'a'}}}
            local locale=require('synth_locale')
            for _,code in ipairs({'zh-Hans','zh-Hant','en','fr','it','de','es','ja','ko'}) do
                locale.set(code)
                local tabs=require('build_browser').words()
                for _,mode in ipairs({'inactive','freshBuild'}) do
                    local window=editor.model({slot=3},{monsters={}},db,{},builds)
                    local slot=window.rows[3]
                    assert(slot.canStartFresh and not slot.card.uid)
                    if mode=='inactive' then slot.canStartFresh=false end
                    local count=#events
                    assert(V.panel(pc,require('workshop_ui').workspace(window),cb))
                    local ui=assert(V.padOwner())
                    assert(V.selectedId()==3 and ui.nav.keys.buildSections,code)
                    local row=ui.nav.keys.previewFresh
                    if mode=='inactive' then
                        assert(not row and #events==count,code)
                    else
                        local control=assert(row and row[1],code)
                        local title=control.label.w.text
                        assert(control.padHint==mode and control.padScroll==ui.detailScroll,code)
                        if code=='zh-Hans' then
                            assert(title=='新做一只' and not pick('Button','取消重做') and not pick('Button','重做'))
                        end
                        assert(title~='' and (code=='en' or title~='Optimize stats' and title~='Cancel rebuild'),title)
                        click(title)
                        assert(#events==count+1 and events[#events][1]==mode and events[#events][2]==3,code)
                        click(tabs[2])
                        ui=assert(V.padOwner())
                        assert(pick('Button',title) and ui.state.buildSection==2,code)
                        ui.nav.focus=ui.nav.keys.buildSections[2]
                        assert(V.handlePad('down') and ui.nav.focus.padHint==mode,code)
                        assert(V.handlePad('accept'))
                        assert(#events==count+2 and events[#events][1]==mode and events[#events][2]==3,code)
                        V.resetPad()
                        click(tabs[3])
                        assert(not pick('Button',title) and not V.confirming(),code)
                    end
                    V.close(true)
                end
            end
        """)

    def test_rebuilding_same_slot_keeps_growth_tab_without_focusing_inverse_action(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local editor=require('build_view')
            require('synth_locale').set('zh-Hans')
            local db={species={gem={name='Gem',rank='A'}},skills={a={name='Talent'}},maxPoints={a=100}}
            local builds={[3]={species='gem',skills={'a'}}}
            local original={id='one',kind='gem',completed=true,completionToken='0123456789abcdef',
                level=100,plus=70,size='S',skills={{id='a',points=100}}}
            local raw={monsters={original}}
            local state={slot=3}
            local function show()
                local done=not builds[3].redo
                local report=done and {[3]={finished=true,body='one',status='Done'}} or {}
                local policy=done and {buildLocks={one=3}} or {}
                local model=editor.model(state,raw,db,{},builds,report,policy)
                local function dispatch(action,id)
                    local result,updated=editor.optimize(state,action,id,builds,raw,report)
                    assert(result=='save' and id==3)
                    builds=assert(updated)
                    show()
                end
                assert(V.panel(pc,require('workshop_ui').workspace(model),dispatch))
            end
            show()
            click(require('build_browser').words()[2])
            local ui=assert(V.padOwner())
            ui.nav.focus=ui.nav.keys.buildSections[2]
            assert(V.handlePad('down') and ui.nav.focus.padHint=='freshBuild')
            assert(V.handlePad('accept') and builds[3].redo[original.completionToken])
            ui=assert(V.padOwner())
            assert(ui.state.buildSection==2 and ui.nav.focus==ui.nav.keys.buildSections[2])
            assert(not pick('Button','取消重做') and not pick('Button','重做'))
            V.resetPad()
            click('新做一只')
            assert(builds[3].redo[original.completionToken] and original.completed and V.selectedId()==3)
            assert(V.padOwner().state.buildSection==2 and pick('Button','新做一只'))
            V.close(true)
        """)

    def test_birth_forecast_same_in_f6_slot_and_tree(self):
        self.vm.execute("""
            body.level,matter.level=100,12
            local hint,projection=forecast()
            assert(projection.score==10 and projection.plus==70 and projection.seedTotal>0)
            assert(hint:find('Lv.12',1,true) and hint:find('ID '..matter.id,1,true))
            assert(not hint:find('ID '..body.id,1,true))
            local rows,s=scan({body,matter},p.builds,p)
            local scope=s.preparedScope
            local model=require('workshop_ui').preview({search=s,rows=scope.rows,scope=scope,actionable=true})
            assert(#model.rows==1 and model.rows[1].seedHint==hint)
            local report,bound=bp.report(p.builds,raw,db,s,p)
            local view=require('build_view').model({slot=1},raw,db,index,p.builds,report,bound)
            assert(view.rows[1].overview.seedHint==hint)
            local tree=require('build_tree').project(raw,db,index,goalD,1,report[1],bound)
            assert(tree.seedHint==hint)
            local shown=0
            for _,page in ipairs(tree.rows) do
                for _,part in ipairs(page.sections) do
                    if part.growth and part.growth.title==projection.title then
                        assert(part.headers[3]=='Lv.1' and #part.growth.rows==6)
                        assert(part.growth.rows[6].cap==1362)
                        assert(part.growth.seedTotal==projection.seedTotal)
                        shown=shown+1
                    end
                end
            end
            assert(shown==2)
        """)

    def test_no_guess_for_missing_inputs_or_intermediate_crosses(self):
        self.vm.execute("""
            assert(forecast())
            assert(not tip(p,1,'Q',body,matter,db))
            assert(not tip(nil,1,'D',body,matter,db))
            matter.parents={'P','Z'}
            assert(not forecast())
            matter.parents={'Q','Z'}
            body.plus=0
            assert(not forecast())
            body.plus=70
            matter.baseStats[3]=nil
            assert(not forecast())
        """)

    def test_keep_weak_level_100_birth_and_recheck_after_book(self):
        self.vm.execute("""
            perfect()
            body.personality,body.level='普通',100
            local function review()
                local rows,s=scan({body,matter},p.builds,p)
                assert(count(rows)==0 and s.policy.buildLocks[body.id]==1)
                local report,bound=bp.report(p.builds,raw,db,s,p)
                local slot=require('build_view').model({slot=1},raw,db,index,p.builds,report,bound).rows[1]
                assert(slot.overview.locked and not slot.overview.seedHint and slot.remaining==0)
                assert(slot.overview.target:find('1362',1,true))
                return slot
            end
            local before=review()
            assert(before.overview.text:find(P.book(6),1,true) and not before.card.trained)
            body.personality='冷静'
            local after=review()
            local seeds=after.card.growth.growth.seedTotal
            assert(seeds>0 and after.overview.text:find(tostring(seeds),1,true))
            for i,r in ipairs(after.card.growth.growth.rows) do body.baseStats[i]=r.cap end
            assert(review().card.trained)
        """)

    def test_new_slot_prefers_strong_equal_match_without_displacing_a_lock(self):
        self.vm.execute("""
            perfect()
            local twin=known(mon('08','D','a','b','c'),body.parents,body.grandparents)
            twin.level,body.level,twin.plus=100,100,70
            twin.baseStats={900,600,500,800,600,1200}
            local function match()
                return S.bindBuilds(p,{body,twin})[1]
            end
            assert(match()==twin.id)
            body.baseStats={9999,9999,9999,9999,9999,9999}
            assert(match()==twin.id)
            p.buildLocks=nil
            assert(match()==body.id)
            twin.favorite=true
            assert(match()==twin.id)
        """)

    def test_do_not_recommend_training_maxed_parents(self):
        self.vm.execute("""
            body.level,matter.level=100,100
            local text,child=forecast()
            assert(child and child.seedTotal>0 and text==child.title..'\\n'..require('build_growth_text')().seedTotal:format(child.seedTotal))
            matter.level=10
            for i=1,6 do matter.baseStats[i]=9999 end
            local _,full=forecast()
            assert(full and not full.caption:find('Lv.10',1,true))
        """)
