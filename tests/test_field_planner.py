import unittest

import test_entry


class FieldPlannerTests(unittest.TestCase):
    entry_vm = test_entry.EntryTest.entry_vm

    def test_ui_only_focus_click_and_release_in_planning_mode(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local planner=require('field_planner')
            local locale=require('synth_locale')
            local skin=require('glass_workshop')
            for _,lang in ipairs({'zh-Hans','zh-Hant','en','fr','it','de','es','ja','ko'}) do
                locale.set(lang)
                for _,dark in ipairs({true,false}) do
                    skin.dark=dark
                    V.beginPlanSession()
                    local clicked=nil
                    local window=planner.status({items={{name='Alpha',action='Lv.100',count=2}}})
                    require('workshop_ui').workspace(window)
                    planner.decorate(window)
                    assert(V.panel(pc,window,function(id) clicked=id end))
                    assert(inputMode=='ui' and not paused and pc.bShowMouseCursor,lang)
                    assert(not pick('Button','F5') and not pick('Button','F9'))
                    assert(pick('TextBlock',planner.task({}).header..' · Alpha × 2'),lang)
                    click(window.lastBatch.label)
                    assert(clicked=='planTasks',tostring(clicked))
                    click(window.actions[1].label)
                    assert(clicked=='builds')
                    V.close(true)
                    assert(not paused and not pc.bShowMouseCursor and focus==nativeParent,lang)
                end
            end
        """)

    def test_recover_plan_input_keeps_edit_focus_and_cancels_stale_gestures(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local device=require('pad_input')
            local physical=0
            device.pointer=function() return physical end
            V.beginPlanSession()
            assert(V.panel(pc,model,cb))
            local owner=assert(V.padOwner())
            local writes=modeWrites
            local edit=assert(pick('EditableTextBox'))
            edit:SetUserFocus(pc)
            assert(not V.recoverFocus() and focus==edit and modeWrites==writes)
            pc.bShowMouseCursor=false
            V.tick()
            assert(pc.bShowMouseCursor and focus==edit and modeWrites==writes)
            owner.memberDrag,owner.memberDown,owner.memberDrop={},{},{}
            focus,inputMode,pc.bShowMouseCursor=nativeParent,'game',false
            assert(V.modalLostFocus() and not V.padOwner())
            physical=1
            assert(not V.recoverFocus() and focus==nativeParent and not owner.memberDrag)
            assert(not owner.memberDown and not owner.memberDrop)
            physical=-1
            assert(not V.recoverFocus() and modeWrites==writes)
            physical=0
            assert(V.recoverFocus())
            V.tick()
            function pc:IsInputKeyDown(key) return key.KeyName=='LeftMouseButton' end
            assert(V.padOwner()==owner and inputMode=='ui' and pc.bShowMouseCursor and #events==0)
            physical=1
            assert(not V.padOwner())
            physical=0
            assert(not V.recoverFocus() and modeWrites==writes+1)
            assert(V.coverForHub(true))
            focus=nativeParent
            assert(not V.recoverFocus() and focus==nativeParent)
            assert(V.coverForHub(false))
            V.tick()
            assert(V.padOwner()==owner and #events==0)
            V.close(true)
            assert(focus==nativeParent and not pc.bShowMouseCursor and not V.recoverFocus())
        """)

    def test_task_report_late_update_waits_for_release_and_keeps_report_scroll(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            local planner=require('field_planner')
            local pad=require('pad_input')
            local physical=1
            pad.pointer=function() return physical end
            V.beginPlanSession()
            local model=planner.status(nil,'Before')
            require('workshop_ui').workspace(model)
            planner.decorate(model)
            assert(V.panel(pc,model,cb))
            local old=assert(V.padOwner())
            local writes,shield=modeWrites,focus
            old.reportScroll:SetScrollOffset(51)
            local u={model=model,sections={{label='After',text='Lv.72'}}}
            assert(not V.refreshPlanTasks(pc,u))
            physical=0
            assert(not V.refreshPlanTasks(pc,{model=planner.status(),sections=u.sections}))
            assert(pick('TextBlock','Before') and not pick('TextBlock','After'))
            assert(V.refreshPlanTasks(pc,u))
            local latest=assert(V.padOwner())
            assert(latest.widget==old.widget and latest.state==old.state)
            assert(latest.reportScroll:GetScrollOffset()==51)
            assert(focus==shield and modeWrites==writes and #events==0)
            assert(pick('TextBlock','After') and pick('TextBlock','Lv.72'))
            V.close(true)
        """)

    def test_plan_slots_refresh_waits_for_idle_and_preserves_browser_state(self):
        import test_mouse_panel

        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness._run_widget_case("""
            V.beginPlanSession()
            local device=require('pad_input')
            local physical=0
            device.pointer=function() return physical end
            model.key,model.screen='builds','builds'
            model.rows[3]={id=3,label='Third'}
            model.rows[4]={id=4,label='Fourth'}
            local extra={id='team',label='Keep team'}
            model.rows[5]=extra
            assert(V.panel(pc,model,cb))
            local old=assert(V.padOwner())
            local writes,shield=modeWrites,focus
            local projections=0
            local function project(rows)
                projections=projections+1
                assert(rows[5]==extra)
                return {{id=rows[1].id,label='Checked'},rows[2],rows[3],rows[4]}
            end
            old.state.selected='pairB'
            local entry=assert(pick('EditableTextBox'))
            entry:SetUserFocus(pc)
            assert(not V.refreshPlanSlots(pc,project) and focus==entry)
            focus=shield
            old.memberDrag={}
            assert(not V.refreshPlanSlots(pc,project))
            old.memberDrag=nil
            old.memberDown=1
            assert(not V.refreshPlanSlots(pc,project))
            old.memberDown=0
            physical=1
            assert(not V.refreshPlanSlots(pc,project))
            physical=0
            old.state.confirm={}
            assert(not V.refreshPlanSlots(pc,project))
            old.state.confirm=nil
            assert(projections==0)
            assert(V.refreshPlanSlots(pc,project))
            local latest=assert(V.padOwner())
            assert(projections==1 and latest.widget==old.widget and latest.state==old.state)
            assert(focus==shield and modeWrites==writes and latest.state.selected=='pairB')
            assert(pick('TextBlock','Checked') and latest.state.model.rows[5]==extra)
            assert(#events==0)
            V.close(true)
        """)

    def workspace(self, consent=False):
        vm = test_entry.EntryTest.hotkey_vm(self)
        vm.globals().consent = consent
        vm.execute("""
            unload()
            package.loaded.pair_search=nil
            package.loaded.upgrade_plan=nil
            local db=require('catalog').load()
            db.maxPoints,db.evolutions,db.recipeGroups={},{},{}
            for id in pairs(db.skills) do db.maxPoints[id]=100 end
            r=require('roster')
            calls,offers,messages,reads=0,0,{},0
            function r.children(a,b) calls=calls+1; return {'p'} end
            function r.skills()
                offers=offers+1
                return {slots=1,skills={{id='hp1',points=0}}}
            end
            print=function(msg) messages[#messages+1]=msg end
            function trace() return table.concat(messages,' / ')..' '..tostring(text) end
            identifyPreview()
            things.LevelMonsterMating={}
            local v=require('search_view')
            function v.beginPlanSession() planning=true end
            local panel=v.panel
            v.panel=function(pc,model,dispatch)
                fire=dispatch
                return panel(pc,model,dispatch)
            end
            function r.taskSnapshot()
                reads=reads+1
                local raw=require('field_planner').inventory(r.snapshot())
                raw.nativeRoster=nil
                return raw
            end
            if consent then
                local store=require('synthesis_settings').open()
                assert(store:setMonsterConsent(true,store:read().generation))
            end
            dofile(scripts..'/main.lua')
            function advance() for i=1,32 do tick() end end
        """)
        return vm

    def test_f6_recovers_only_current_page_outside_hub(self):
        self.workspace(True).execute("""
            local v=require('search_view')
            local lost,covered,restores=false,false,0
            v.hasModal=function() return ui~=nil end
            v.modalLostFocus=function() return lost end
            v.coverForHub=function(value) covered=value;lost=false;return true end
            v.recoverFocus=function()
                assert(not hubOpen and not covered)
                restores=restores+1;lost=false;return true
            end
            keys[6]();advance()
            assert(ui and ui.model.screen=='builds',trace())
            lost=true;advance()
            assert(restores==1,trace())
            lost,hubOpen=true,true;advance()
            assert(covered and restores==1,trace())
            hubOpen=false;advance()
            assert(not covered and restores==1,trace())
            pc.world=obj();pc.world.instance=obj()
            lost=true;tick()
            assert(not ui and restores==1 and started==0,trace())
        """)

    def test_left_build_draft_cannot_suppress_the_next_task_refresh(self):
        self.workspace(True).execute("""
            keys[6]();advance()
            fire('buildEdit',1)
            assert(ui.model.key=='buildSpecies')
            keys[6]();advance()
            assert(ui.model.key=='buildSpecies','lost an active draft')
            fire('settings')
            keys[6]();advance()
            assert(ui.model.screen=='status',trace())
            assert(started==0 and flagsRead==0 and backupGates==0)
        """)

    def test_plan_keys_belong_to_the_visible_page_and_never_enter_a_batch(self):
        self.workspace(True).execute("""
            local view=require('search_view')
            local seen,typing,dialog={},false,false
            view.typing=function() return typing end
            view.confirming=function() return dialog end
            view.navigate=function(a) seen[#seen+1]=a; return true end
            view.adjustGoalCopies=function(n) seen[#seen+1]=n; return true end
            view.editPriorities=function(a) seen[#seen+1]=a;return true end
            keys[6]();advance()
            keys[33]();keys[34]();keys[7]();keys[35]();keys[45]()
            assert(table.concat(seen,',')=='up,down,page',trace())
            fire('settings')
            keys[34]();keys[45]();keys[35]();keys[36]()
            assert(table.concat(seen,',')=='up,down,page,down,raise,lower,reset')
            fire('goals')
            local l=ui.model.rows
            local old=ui.model
            assert(ui.model.inlineQuotas and not ui.model.fields and #l>0)
            for _,row in ipairs(l) do
                assert(row.id and row.quota~=nil and #row.actions==3 and not row.detailActions)
            end
            local picked=0
            view.acceptTarget=function()
                picked=picked+1
                fire('target',l[2].id,{copies=2})
                return true
            end
            seen={}
            for i=1,3 do
                typing,dialog,hubOpen=i==1,i==2,i==3
                keys[45]();keys[33]();keys[6]();keys[9]()
                assert(ui.model==old and #seen==0 and picked==0)
            end
            typing,dialog,hubOpen=false,false,false
            keys[45]();keys[35]();keys[33]()
            assert(table.concat(seen,',')=='up')
            keys[6]();advance()
            assert(picked==0 and ui.model.screen=='status',trace())
            keys[5]();keys[9]();keys[13]()
            assert(started==0 and flagsRead==0 and backupGates==0)
        """)

    def test_field_scan_repaints_open_task_report_after_checked_estimate(self):
        self.workspace(True).execute("""
            local tracker=require('scout_tracker')
            local v=require('search_view')
            local ready,updates,attempts=false,0,0
            tracker.command=function() return true end
            tracker.seedTasks=function() ready=true; return true end
            tracker.remaining=function(raw,dlc,all)
                assert(raw and dlc and all)
                if ready then return {items={{name='Mate',uid='008',mode='training',action='≈ Lv.72',reason='Lv.45'}}} end
            end
            require('pair_search').step=function(s)
                s.buildReport={{condition={a='a',b='b'},training={a=72}}}
                return true,{}
            end
            function v.refreshPlanTasks(owner,u)
                attempts=attempts+1
                if attempts<3 then return false end
                assert(ui.model==u.model and ui.model.screen=='status')
                ui.model.sections=u.sections
                updates=updates+1
                return true
            end
            keys[6]();fire('planTasks')
            assert(ui.model.screen=='status' and not ui.model.sections[1].label:find('Mate'))
            advance();advance()
            assert(attempts==3 and updates==1,trace())
            assert(ui.model.sections[1].label:find('Mate · ID 008',1,true) and ui.model.sections[1].text=='≈ Lv.72 · Lv.45')
            assert(started==0 and flagsRead==0 and backupGates==0)
        """)

    def test_field_scan_repaints_training_once_even_when_initially_busy(self):
        self.workspace(True).execute("""
            local store=require('synthesis_settings').open()
            local db=require('catalog').load()
            assert(store:setBuilds({{species='p',skills={'hp1'}}},store:read().generation,db))
            local attempts,updates=0,0
            require('pair_search').step=function(s)
                s.buildReport={[1]={status='Training',detail='Lv.72',training={a=72}}}
                return true,{}
            end
            require('search_view').refreshPlanSlots=function(owner,project)
                attempts=attempts+1
                if attempts<3 then return false end
                local old=ui.model.rows[1]
                local profile={label='Gear'}
                table.insert(old.sections,profile)
                local rows=project(ui.model.rows)
                assert(rows[1].cells[1].text=='Training' and rows[1].sections[2].text=='Lv.72')
                assert(rows[1].sections[#rows[1].sections]==profile)
                updates=updates+1
                return true
            end
            keys[6]();advance();advance()
            assert(attempts==3 and updates==1 and ui.model.screen=='builds',trace())
            assert(started==0 and flagsRead==0 and backupGates==0)
        """)

    def test_same_level_seed_invalidates_only_the_field_forecast_for_all_six_stats(self):
        self.workspace(True).execute("""
            local planner=require('field_planner')
            local start,read=planner.start,r.taskSnapshot
            local starts=0
            planner.start=function(...) starts=starts+1;return start(...) end
            local stats={101,102,103,104,105,106}
            r.taskSnapshot=function()
                local data=read()
                local clone={}
                for k,v in pairs(data.monsters[1]) do clone[k]=v end
                clone.baseStats={table.unpack(stats)}
                data.monsters[1]=clone
                return data
            end
            keys[6]();advance();keys[6]();advance()
            assert(starts==1,trace())
            for i=1,6 do
                stats[i]=stats[i]+3
                keys[6]();advance()
                assert(starts==i+1,trace())
                keys[6]();advance()
                assert(starts==i+1,trace())
            end
            assert(started==0 and flagsRead==0)
        """)

    def test_f6_away_prepares_values_and_never_authorizes_batch(self):
        self.workspace().execute("""
            keys[6](); advance()
            assert(planning and ui and ui.model.screen=='status',trace())
            assert(ui.model.tabs[1].label~='配对预览' and ui.model.lastBatch.id=='planTasks')
            assert(calls==6 and offers>0 and trace():find('field index ready',1,true),trace())
            local total=offers
            keys[5](); keys[9](); fire('all'); fire('resume'); fire('recovery')
            assert(not ui.confirm and started==0 and backupGates==0 and flagsRead==0)
            local n=reads
            keys[6]();advance()
            assert(reads>n and calls==6 and offers==total,trace())
            keys[8]();things.LevelMonsterMating={level};keys[6]();advance()
            assert(ui and ui.model.screen=='preview' and trace():find('index=travel-hit',1,true),trace())
            assert(flagsRead>0 and calls==6 and offers==total and started==0)
        """)

    def test_builds_available_after_consent_and_no_reuse_after_save_change(self):
        self.workspace(True).execute("""
            keys[6]();advance()
            assert(ui and ui.model.screen=='builds',trace())
            assert(started==0 and flagsRead==0)
            fire('planTasks')
            assert(ui.model.screen=='status')
            keys[8]();replaceIdentity('save')
            things.LevelMonsterMating={level};keys[6]();advance()
            assert(ui and ui.model.screen=='preview' and calls>6,trace())
            assert(not trace():find('index=travel-hit',1,true))
        """)

    def test_f6_open_task_refresh_return_and_travel_preserve_hidden_guide(self):
        self.workspace(True).execute("""
            require('game_language').inField=function() return true end
            local tracker=require('scout_tracker')
            local samples=0
            tracker.tick=function(show) if show then samples=samples+1 end end
            setScouting(true,true); advance()
            assert(samples>0)
            keys[2](); samples=0; advance()
            assert(samples==0)
            keys[6](); advance()
            assert(ui and ui.model.screen=='builds',trace())
            fire('planTasks'); advance()
            assert(ui.model.screen=='status',trace())
            keys[6](); advance()
            keys[8](); advance()
            assert(not ui and reads>1 and samples==0)
            unload(); advance()
            assert(samples==0)
            setScouting(false,false); advance()
            assert(samples==0)
            setScouting(false,true); advance()
            assert(samples>0)
        """)

    def test_search_key_works_from_nested_guide_but_execution_keys_are_consumed(self):
        self.workspace(True).execute("""
            local view=require('search_view')
            local guide=true
            function view.guideKey(key,back)
                if not guide then return false end
                if back then guide=false end
                return true
            end
            keys[6]();advance()
            assert(ui.model.screen=='builds',trace())
            local was=reads
            keys[9]();assert(guide and reads==was and started==0)
            keys[6]();advance()
            assert(not guide and reads>was and ui.model.screen=='status',trace())
        """)

    def test_existing_parent_and_hub_do_not_receive_actions(self):
        self.workspace(True).execute("""
            local parent={uid=71}
            things.LevelMonsterMating={level}
            require("mating_controller").current=function()
                return {ready=true,screen='parents_and_child',parentA=parent}
            end
            hubOpen=true
            keys[6]();assert(not ui and reads==0)
            hubOpen=false
            keys[6]();advance()
            assert(ui and ui.model.screen=='builds' and planning,trace())
            fire('all');fire('resume');keys[9]()
            assert(parent.uid==71 and flagsRead==0 and started==0 and backupGates==0)
            fire('monsterSettings')
            assert(ui.model.screen=='monsterSettings',trace())
            fire('toggleBuildTrain')
            assert(require('synthesis_settings').open():read().buildTrain==false,trace())
            fire('planTasks');advance()
            assert(ui.model.screen=='status' and flagsRead==0 and started==0)
        """)

    def test_index_failure_stops_work_without_disabling_configuration(self):
        self.workspace(True).execute("""
            local search=require('pair_search')
            local attempts=0
            search.step=function() attempts=attempts+1; return nil,'unavailable' end
            keys[6]();advance()
            assert(attempts==1 and trace():find('field index unavailable',1,true),trace())
            assert(ui.model.screen=='builds' and flagsRead==0 and started==0)
            fire('planTasks');advance()
            assert(attempts==2 and ui.model.screen=='status')
        """)

    def test_world_loss_and_unavailable_save(self):
        self.workspace().execute("""
            local read=r.taskSnapshot
            r.taskSnapshot=function() return nil end
            keys[6]();assert(not planning and not ui)
            r.taskSnapshot=read
            keys[6]();assert(ui,trace())
            pc.world=obj(); pc.world.instance=obj()
            tick();assert(not ui and started==0)
        """)
