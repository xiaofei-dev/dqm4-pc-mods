"""Monster builds use separate slot identities, even for identical requests."""
import unittest

from lupa.lua54 import LuaRuntime

import test_batch_review
import test_batch_review_entry
import test_scouting_guide
from mod_paths import SYNTH_SCRIPTS


class BuildViewTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            require('synth_locale').set('zh-Hans')
            BV=require('build_view')
            UI=require('workshop_ui')
            P=require('mouse_panel')
            db={species={a={name='Slime',rank='G',innate='a'},b={name='Dragon',rank='Ｘ'},
                c={name='Slime',rank='G'},['ボス_ドラゴン']={name='Boss',rank='X'},e={name='Non-player'}},
                skills={a={name='HP Booster I'},b={name='Fire'},c={name='Wind'},d={name='Water'},x={name='Invalid'}},
                maxPoints={a=100,b=150,c=200,d=20,x=0}}
            raw={registered={a=true},monsters={{kind='a',id='s',skills={{id='b',points=10}}}}}
            state,builds,index={},{},{caps=db.maxPoints}
            function show(report)
                return UI.workspace(BV.model(state,raw,db,index,builds,report))
            end
            function press(action,id)
                local result,updated=BV.action(state,action,id,{},builds,db,index)
                if result=='save' then builds=assert(updated) else assert(updated==nil) end
                return result
            end
        """)

    def test_cancelling_species_change_goes_back_one_step_without_losing_edits(self):
        self.vm.execute("""
            builds[2]={species='a',skills={'b'}}
            assert(press('buildEdit',2) and press('buildAdd','c'))
            assert(press('buildChange') and show().key=='buildSpecies')
            assert(press('buildBack')=='refresh' and show().key=='buildSkills')
            assert(state.slot==2 and state.draft.species=='a' and state.draft.skills[2]=='c')
            assert(press('buildBack')=='refresh' and not state.draft and #builds[2].skills==1)
            assert(press('buildEdit',3) and show().key=='buildSpecies')
            assert(press('buildBack')=='refresh' and not state.draft and not builds[3])
        """)

    def test_all_playable_species_distinct_ids_and_exact_skill_tiers(self):
        self.vm.execute("""
            local model=show()
            assert(model.tabs[4].active and model.subtabs[2].active and #model.rows==4)
            assert(model.actions[2].disabled and not press('buildSearch'))
            assert(not press('buildEdit',5) and press('buildEdit',4)=='refresh')
            local s=P.bind(nil,show(),press)
            assert(#s.model.rows==3 and s.model.key=='buildSpecies' and s.model.rows[1].id=='b')
            assert(not press('buildPick','ボス_ドラゴン') and not press('buildPick','e'))
            P.filter(s,'slime')
            assert(#P.page(s)==2 and P.page(s)[1].cells[2].text==1)
            assert(press('buildPick','a')=='refresh')
            s=P.bind(s,show(),press)
            assert(s.query=='' and s.model.key=='buildSkills' and #s.model.rows==4)
            P.filter(s,'HP1')
            assert(#P.page(s)==1 and P.page(s)[1].id=='a')
            assert(not press('buildSave') and not press('buildAdd','x'))
            assert(press('buildAdd','a') and not press('buildAdd','a'))
            assert(press('buildAdd','b') and press('buildAdd','c') and not press('buildAdd','d'))
            local full=P.bind(s,show(),press)
            assert(full.query=='HP1' and full.model.buildHeader.choices[3].id=='c')
            for _,row in ipairs(full.model.rows) do
                local add=row.actions[1]
                if row.id=='d' then assert(add.disabled) else assert(not add.disabled and add.id=='buildRemove') end
                if row.id=='b' then assert(row.held==1 and row.cap==150) end
            end
            assert(press('buildRemove','b') and press('buildAdd','d'))
            assert(press('buildChange') and press('buildPick','b'))
            assert(press('buildSave')=='save' and builds[4].species=='b' and not builds[1])
            assert(table.concat(builds[4].skills,'')=='acd')
            assert(press('buildSearch')=='search' and press('buildBack')=='back')
        """)

    def test_swap_preserves_ordered_talents_and_moves_to_empty_slot(self):
        self.vm.execute("""
            builds[1]={species='a',skills={'d','a','b'}}
            builds[3]={species='c',skills={'a'}}
            builds[4]={species='a',skills={'c','d'}}
            state.browseTeam,state.notice='team-one','old'
            local old=builds
            assert(press('buildSwap',{from=1,slot=4})=='save')
            assert(old~=builds and table.concat(old[1].skills)=='dab' and table.concat(old[4].skills)=='cd')
            assert(table.concat(builds[1].skills)=='cd' and table.concat(builds[4].skills)=='dab')
            assert(not builds[2] and builds[3].species=='c' and builds[3].skills~=old[3].skills)
            assert(state.slot==4 and not state.browseTeam and not state.notice and show().selectedId==4)
            assert(press('buildSwap',{from=4,slot=2})=='save')
            assert(not builds[4] and table.concat(builds[2].skills)=='dab' and state.slot==2)
        """)

    def test_swap_ignores_invalid_or_empty_sources_and_open_edits(self):
        self.vm.execute("""
            builds[1]={species='a',skills={'c'}}
            local old=builds
            state.slot=3
            for _,bad in ipairs({false,1,{}, {from=1}, {slot=2}, {from=1,slot=1}, {from=2,slot=1},
                {from='1',slot=2}, {from=0,slot=2}, {from=1,slot=5}, {from=1,slot=1.5}}) do
                assert(not press('buildSwap',bad) and state.slot==3 and builds==old)
            end
            assert(press('buildEdit',1) and press('buildAdd','b'))
            assert(not press('buildSwap',{from=1,slot=3}) and builds==old and not builds[3])
            assert(state.slot==1 and state.draft.skills[2]=='b' and #builds[1].skills==1)
        """)

    def test_sparse_duplicate_cancel_copy_and_delete(self):
        self.vm.execute("""
            builds[4]={species='a',skills={'a'}}
            for n=1,3 do
                local old=builds
                assert(press('buildCopy',4)=='save' and not old[n])
                assert(builds[n].species=='a' and builds[n].skills~=builds[4].skills)
            end
            assert(not press('buildCopy',4) and show().rows[4].detailActions[1].disabled)
            assert(press('buildEdit',1) and press('buildAdd','b'))
            assert(not press('buildCopy',4) and not press('buildSearch') and not press('buildDelete',4))
            assert(press('buildBack')=='refresh' and #builds[1].skills==1)
            local s=P.bind(nil,show({[4]={status='ready',detail='test'}}),press)
            assert(s.model.rows[4].sections[2].text=='test' and s.model.rows[4].cells[1].text=='ready')
            P.action(s,s.model.rows[2].detailActions[2],2)
            assert(s.confirm and builds[2])
            P.confirm(s,false)
            assert(not s.confirm and builds[2])
            P.action(s,s.model.rows[2].detailActions[2],2)
            P.confirm(s,true)
            assert(builds[1] and not builds[2] and builds[3] and builds[4])
            assert(press('buildCopy',3)=='save' and builds[2])
        """)


class BuildEntryTests(unittest.TestCase):
    def test_menus_read_holds_once_per_visit_and_never_persist_them(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local store=require("synthesis_settings").open()
            ui.dispatch("builds")
            P.confirm(ui,true)
            ui.dispatch("buildEdit",1)
            ui.dispatch("buildPick","done")
            ui.dispatch("buildAdd","hp3")
            P.action(ui,action("buildSave"))
            local before=store:read().generation
            local locks,journal=require("goal_reserve").open(),require("resume_journal").open()
            local reads,history=0,0
            function locks:inspect()
                reads=reads+1
                return {held={a=true}}
            end
            function journal:inspect()
                history=history+1
                return {held={c=true}}
            end
            local function verify(p)
                assert(p.blockedParents.a and p.blockedParents.c and not p.blockedParents.b)
            end
            local planner,view,dex=require("build_planner"),require("goal_view"),require("wanted_view")
            local report,build,reserves=planner.report,view.build,dex.reserves
            function planner.report(...)
                local entries,p=report(...)
                verify(p)
                return entries,p
            end
            function view.build(...)
                verify(select(9,...))
                return build(...)
            end
            function dex.reserves(...)
                verify(select(3,...))
                return reserves(...)
            end
            local open=io.open
            function io.open(path,mode)
                assert(not mode or not mode:find("[wa+]"),path)
                return open(path,mode)
            end
            ui.dispatch("goals")
            assert(ui.model.screen=="goals" and reads==1 and history==1)
            ui.dispatch("select","hp3")
            assert(reads==1 and history==1)
            ui.dispatch("builds")
            ui.dispatch("buildEdit",1)
            ui.dispatch("buildBack")
            assert(ui.model.screen=="builds" and reads==2 and history==2)
            ui.dispatch("routeReserves")
            assert(ui.model.screen=="routeReserves" and reads==3 and history==3)
            local saved=store:read()
            assert(saved.generation==before and not saved.blockedParents)
            assert(started==0 and backupGates==0 and discarded==0)
        """)

    def test_swap_saves_both_slots_once_without_starting_synthesis(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local store=require('synthesis_settings').open()
            ui.dispatch('builds')
            P.confirm(ui,true)
            for i,skill in ipairs({'hp1','hp3'}) do
                ui.dispatch('buildEdit',i)
                ui.dispatch('buildPick','done')
                ui.dispatch('buildAdd',skill)
                P.action(ui,action('buildSave'))
            end
            local before=store:read().generation
            ui.dispatch('buildSwap',{from=1,slot=2})
            local s=store:read()
            assert(s.generation==before+1 and s.builds[1].skills[1]=='hp3' and s.builds[2].skills[1]=='hp1')
            ui.dispatch('buildSwap',{from=2,slot=4})
            ui.dispatch('buildSwap',{from=2,slot=1})
            s=store:read()
            assert(s.generation==before+2 and not s.builds[2] and s.builds[4].skills[1]=='hp1')
            assert(ui.model.screen=='builds' and ui.model.selectedId==4 and not ui.confirm)
            assert(started==0 and backupGates==0)
        """)

    def test_dedicated_preview_checks_only_builds_but_f6_checks_both_routes(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local engine=require('pair_search')
            local original=engine.step
            engine.step=function(scan)
                local ok,rows=original(scan)
                rows[1].buildSlot,rows[1].buildTarget,rows[1].buildFinal=4,'done',true
                rows[1].species='done'
                rows[2].wantedTarget,rows[2].wantedFinal='missing',false
                return ok,rows
            end
            ui.dispatch('builds')
            assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
            P.confirm(ui,true)
            ui.dispatch('buildEdit',4)
            ui.dispatch('buildPick','done')
            ui.dispatch('buildAdd','hp1')
            P.action(ui,action('buildSave'))
            P.action(ui,action('buildSearch')); retrieve()
            local note='仅勾选毕业制作。按 F6 可同时安排图鉴路线。'
            assert(ui.model.description:find(note,1,true))
            assert(ui.model.rows[1].selected and not ui.model.rows[2].selected)
            assert(#action('all').reviewRows==1 and action('all').reviewRows[1].buildSlot==4)
            ui.dispatch('toggle','c')
            assert(not ui.model.description:find(note,1,true) and #action('all').reviewRows==2)
            ui.dispatch('toggle','c')
            assert(not ui.model.description:find(note,1,true) and #action('all').reviewRows==1)
            ui.dispatch('builds')
            keys[6](); retrieve()
            assert(not ui.model.description:find(note,1,true))
            assert(ui.model.rows[1].selected and ui.model.rows[2].selected and #action('all').reviewRows==2)
            assert(started==0 and not ui.confirm and backupGates==0)
        """)

    def test_main_menu_save_search_and_cancel_never_start_a_batch(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local store=require('synthesis_settings').open()
            local function saved() return assert(store:read()).builds end
            ui.dispatch('monsters')
            assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
            P.confirm(ui,true)
            P.action(ui,ui.model.subtabs[2])
            assert(ui.model.screen=='builds' and ui.model.tabs[4].active and #ui.model.rows==4)
            P.action(ui,ui.model.rows[4].actions[1],4)
            assert(ui.model.key=='buildSpecies')
            ui.dispatch('buildPick','done')
            assert(ui.model.buildSkills and #ui.model.rows==5)
            ui.dispatch('buildAdd','hp3')
            keys[6]()
            assert(ui.model.buildSkills and not saved()[4])
            P.action(ui,action('buildSave'))
            assert(saved()[4].species=='done' and saved()[4].skills[1]=='hp3')
            P.action(ui,ui.model.rows[4].detailActions[1],4)
            assert(saved()[1].species=='done' and saved()[4])
            ui.dispatch('buildEdit',1)
            ui.dispatch('buildAdd','fire')
            keys[8]()
            assert(ui.model.key=='builds' and #saved()[1].skills==1)
            P.action(ui,ui.model.rows[1].detailActions[2],1)
            assert(ui.confirm and saved()[1])
            keys[8]()
            assert(not ui.confirm and saved()[1] and ui.model.screen=='builds')
            P.action(ui,ui.model.rows[1].detailActions[2],1)
            P.confirm(ui,true)
            assert(not saved()[1] and saved()[4])
            local n=snapshots
            P.action(ui,action('buildSearch')); retrieve()
            assert(snapshots>n and not ui.confirm and started==0 and backupGates==0)
            ui.dispatch('builds')
            assert(ui.model.rows[4].portraitKind=='done')
            keys[8]()
            assert(ui.model.screen=='preview' and not ui.confirm and started==0)
        """)

    def test_preview_filter_and_review_separate_repeated_species_by_slot(self):
        test_batch_review.BatchReviewTests.setUp(self)
        self.vm.execute("""
            first.buildSlot,first.buildTarget,first.buildFinal,first.species=1,'p',true,'p'
            second.buildSlot,second.buildTarget,second.buildFinal,second.species=4,'p',false,'p'
            search.buildReport={[1]={status='Ready',detail='One'},[4]={status='In progress',detail='Four'}}
            local rows={first,second}
            local p={search=search,scope={mode='all',base=rows,byParent={a=first,c=second}},rows=rows,actionable=true}
            local m=ui.preview(p)
            assert(m.routeNotice.title=='毕业制作' and m.routeNotice.sections[2].label:find('In progress'))
            assert(m.facets[2].id=='builds' and m.rows[1].facets.builds and m.rows[2].facets.builds)
            assert(m.rows[1].routeFor=='制作 #1' and m.rows[1].routeBadge=='成品')
            assert(m.rows[2].routeFor=='制作 #4' and m.rows[2].routeBadge=='中间材料')
            local review=m.actions[#m.actions]
            local child=review.offspring.kinds[1]
            assert(child.count==2 and #child.builds==2 and child.builds[1]:find('制作 #1',1,true))
            assert(review.reviewSummary.highlights:find('制作 #4',1,true))
            p.scope.byParent.c=nil; p.rows={first}
            m=ui.preview(p)
            assert(m.routeNotice.sections[2].label:find('已排除',1,true))
            review=m.actions[#m.actions]
            assert(#review.offspring.kinds[1].builds==1 and not review.confirmText:find('制作 #4',1,true))
        """)

    def test_no_build_pairs_show_the_reason_without_changing_other_offers(self):
        test_batch_review.BatchReviewTests.setUp(self)
        self.vm.execute("""
            search.buildReport={[3]={status='Waiting',detail='Missing fire'}}
            search.input={parentContext={policy={builds={[3]={species='p',skills={'New'}}}}}}
            local p={search=search,scope={mode='all',base={first},byParent={a=first}},rows={first},actionable=true}
            local m=ui.preview(p)
            assert(m.routeNotice.brief:find('制作 #3 · 亲本 · Waiting · Missing fire',1,true))
            assert(m.rows[1].selected and not m.rows[1].facets.builds)
            p.scope.base,p.scope.byParent,p.rows={},{},{}
            m=ui.preview(p)
            assert(m.emptyReport[#m.emptyReport].text=='Missing fire')
            search.buildReport={}
            assert(not ui.preview(p).routeNotice)
        """)

    def test_build_only_notice_requires_unmodified_selection_and_live_route(self):
        test_batch_review.BatchReviewTests.setUp(self)
        self.vm.execute("""
            local locale=require('synth_locale')
            local message='仅勾选毕业制作。按 F6 可同时安排图鉴路线。'
            first.buildSlot,first.buildTarget,first.buildFinal,first.species=1,'p',true,'p'
            second.wantedTarget,second.wantedFinal,second.species='X',false,'p'
            search.raw={monsters=search.eligible,registered={p=true}}
            search.buildReport={[1]={status='Ready',detail='One'}}
            local p={search=search,scope={mode='manual',base={first,second},byParent={a=first}},
                rows={first},actionable=true}
            local original=ui.preview(p)
            search.buildOnly=true
            assert(ui.preview(p).description==original.description)
            p.scope.buildOnly=true
            local m=ui.preview(p)
            assert(m.previewNotice and m.description:find(message,1,true)==1)
            assert(not m.description:find('手动选择',1,true))
            assert(m.routeNotice.brief==message..'  ·  '..original.routeNotice.brief)
            assert(m.rows[1].selected and not m.rows[2].selected and m.rows[2].facets.monsterRoute)
            assert(m.actions[#m.actions].reviewRows==p.rows and #p.rows==1)
            assert(m.actions[#m.actions].confirmText==original.actions[#original.actions].confirmText)
            p.scope.buildOnly=nil
            assert(ui.preview(p).routeNotice.brief==original.routeNotice.brief)
            p.scope.buildOnly,search.buildOnly=true,nil
            assert(ui.preview(p).description==original.description)
            search.buildOnly=true
            search.raw.registered.X=true
            assert(not ui.preview(p).description:find(message,1,true))
            search.raw.registered.X=nil
            second.wantedTarget=nil
            m=ui.preview(p)
            assert(m.description:find('本批仅勾选毕业制作。',1,true)==1)
            assert(not m.description:find(message,1,true) and not m.description:find('手动选择',1,true))
            assert(m.rows[1].selected and not m.rows[2].selected and #p.rows==1)
            second.wantedTarget='X'
            search.buildReport=nil
            locale.set('en')
            locale.setKeys('Num 4','F5')
            m=ui.preview(p)
            assert(m.previewNotice and not m.routeNotice)
            assert(m.description:find('Only build pairs are checked. Press Num 4 to include Monsterpedia routes.',1,true)==1)
        """)

    def test_empty_build_selection_explains_both_cleanup_only_and_empty_batch(self):
        test_batch_review.BatchReviewTests.setUp(self)
        self.vm.execute("""
            local message='仅预览毕业制作，本批没有可勾选的毕业配对。'
            search.buildOnly=true
            search.buildReport={[1]={status='需要练级',detail='Lv 25'}}
            local p={search=search,scope={mode='manual',buildOnly=true,base={first},byParent={}},
                rows={},actionable=true}
            local m=ui.preview(p)
            assert(m.description:find(message,1,true)==1 and m.routeNotice.brief:find(message,1,true)==1)
            assert(#p.rows==0 and #m.rows==1 and not m.rows[1].selected)
            p.scope.base={}
            m=ui.preview(p)
            assert(m.emptyReport[1].label==message and m.emptyReport[#m.emptyReport].text=='Lv 25')
        """)

    def test_scouting_keeps_its_original_targets_when_a_build_is_waiting(self):
        test_scouting_guide.ScoutingGuideTests.setUp(self)
        self.vm.execute("""
            raw.registered['キラーマシン']=true
            raw.monsters={{kind='ヘルクラッシャー',id='held',level=38,plus=0,skills={},unspent=72}}
            plan.held.held='キラーマシン2'
            route.held.held=true
            plan.recruit={materials={{id=half,count=1,options={},
                pedigree={groups={},stock={},missing={{id='キラーマシン2',count=1}}}}}}
            route.rows={{species='スライム',wantedTarget=goal}}
            local search={raw=raw,db=db,eligible={},byId={},wanted=opts.wantedSpecies,
                wantedRoute=route,policy=opts}
            local p={search=search,rows={},scope={mode='all',base={},byParent={}}}
            local w=require('workshop_ui')
            local before=w.preview(p).routeNotice
            search.buildReport={[2]={status='Waiting',detail='Need water'}}
            local m=w.preview(p)
            local after=m.routeNotice
            assert(after.scouting and after.brief:find(before.brief,1,true)==1)
            assert(#after.sections==1 and after.sections[1].members[1].text==before.sections[1].members[1].text)
            assert(after.details.title=='毕业制作' and after.details.sections[1].text=='Need water')
            assert(m.emptyReport[#m.emptyReport].text=='Need water')
        """)
