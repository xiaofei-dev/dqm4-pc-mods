"""Exercise spoiler opt-in, Monsterpedia filtering and completion through the room controller."""
import unittest

import test_entry


class WantedEntryTests(unittest.TestCase):
    entry_vm = test_entry.EntryTest.entry_vm

    def setUp(self):
        self.vm = self.entry_vm()
        self.vm.execute("""
            Key={F3=3,F6=6,F7=7,F8=8,F9=9,F10=10,INS=45,PAGE_UP=33,PAGE_DOWN=34}
            keys={}
            RegisterKeyBind=function(k,f) keys[k]=f end
            ExecuteInGameThread=function(f) f() end
            RegisterLoadMapPreHook=function(f) leaveRoom=f end
            LoopInGameThreadWithDelay=function() end
            local messages={}
            print=function(s) messages[#messages+1]=s end
            package.loaded['modhub.client']={register=function() end,
                onApply=function(f) f({search=true,language='en'},true) end,tick=function() end}
            local pc={IsValid=function() return true end}
            package.loaded.UEHelpers={GetPlayerController=function() return pc end}
            package.loaded.room_view=readOnlyRoom()
            local db={species={known={name='Already collected',rank='S'},a={name='A monster',rank='A'}},
                skills={},maxPoints={},counts={kinds=12,skills=0,skillPoints=0}}
            local targets={35,380,36,384,37,395,38,432,39,486}
            for i,n in ipairs(targets) do
                db.species['t'..i]={rank=i%2==0 and 'X' or 'Ｓ',name='Target '..i,
                    catalogId=require('species_recipes').species[n][1]}
            end
            raw={registered={known=true},monsters={}}
            package.loaded.catalog={load=function() return db end}
            package.loaded.upgrade_plan={new=function() return {upgradeable={},terminal={},caps={}} end}
            package.loaded.roster={matingOptions=function() return '11' end,snapshot=function() return raw end}
            P=require('mouse_panel')
            -- The engine supplies the room and the roster. All actions and settings go
            -- through the shipped planner UI, controller, and on-disk preferences.
            package.loaded.search_view={
                close=function() ui=nil end, show=function(_,p) error(p[1]) end,
                panel=function(_,model,dispatch) ui=P.bind(ui,model,dispatch); return true end,
                requestConfirmation=function(action,id) P.action(ui,action,id); return ui.confirm~=nil end,
                selectedId=function() return ui.selected end,
                typing=function() return typing==true end,
                navigate=function(direction)
                    local r=P.navigate(ui,direction); if r then P.select(ui,r) end; return true
                end,
            }
            store=require('synthesis_settings').open()
            function field(id)
                for _,f in ipairs(ui.model.fields) do if f.id==id then return f end end
                error('Missing field '..id)
            end
            function modelAction(id)
                for _,a in ipairs(ui.model.actions or {}) do if a.id==id then return a end end
                error('Missing action '..id..' on '..ui.model.screen)
            end
            function tab(id)
                for _,list in ipairs({ui.model.tabs,ui.model.subtabs or {}}) do
                    for _,a in ipairs(list) do if a.id==id then return a end end
                end
                error('Missing tab '..id)
            end
            function planning(screen)
                assert(ui.model.screen==screen and tab('monsters').active)
                assert(#ui.model.subtabs==4 and tab(screen).active and tab('monsterSettings'))
                assert(ui.model.subtabs[3].id=='completed' and ui.model.subtabs[2].id=='builds')
            end
            function row(id)
                for _,r in ipairs(ui.model.rows or {}) do if r.id==id then return r end end
            end
            function openWanted()
                keys[6](); keys[3](); assert(ui and ui.model.screen=='settings',table.concat(messages))
                for _,a in ipairs(ui.model.actions) do assert(a.id~='wanted' and a.id~='kept') end
                for _,a in ipairs(ui.model.tabs) do assert(a.id~='wanted' and a.id~='kept') end
                P.action(ui,tab('monsters'))
                assert(ui.model.screen=='settings' and ui.confirm and ui.confirm.action.id=='allowMonsters')
                assert(not store:read().monsterConsent and not store:read().wantedEnabled)
            end
            function toggle(on)
                if ui.confirm then
                    assert(on and ui.confirm.action.id=='allowMonsters')
                    P.confirm(ui,true); planning('wanted')
                    assert(store:read().monsterConsent and store:read().wantedEnabled)
                    return
                end
                if ui.model.screen~='monsterSettings' then P.action(ui,tab('monsterSettings')) end
                planning('monsterSettings')
                assert(ui.model.fields[1].value~=on)
                P.action(ui,ui.model.fields[1].onToggle)
                assert(not ui.confirm)
                assert(ui.model.fields[1].value==on)
                P.action(ui,tab('wanted'))
                assert(not ui.model.fields)
            end
            function clickGoal(id) local r=assert(row(id),id); P.action(ui,r.actions[1],id) end
            dofile(scripts..'/main.lua')
            openWanted()
        """)

    def test_cancel_keeps_page_and_gates_every_entry_including_shortcuts(self):
        self.vm.execute("""
            local before=store:read().generation
            for _,screen in ipairs({'builds','wanted','monsterSettings','routeReserves','monsters'}) do
                P.confirm(ui,false)
                assert(not ui.confirm and ui.model.screen=='settings')
                assert(not store:read().monsterConsent and store:read().generation==before)
                ui.dispatch(screen)
                assert(ui.confirm and ui.confirm.rowId.screen==screen and ui.model.screen=='settings')
                assert(not row('t1') and not ui.model.planTree)
            end
            toggle(true)
            planning('wanted')
        """)

    def test_consent_persists_and_cannot_restore_removed_keep_actions(self):
        self.vm.execute("""
            toggle(true)
            local before=store:read().generation
            ui.dispatch('keepSpecies','known'); ui.dispatch('unkeepSpecies','known')
            assert(store:read().generation==before and store:read().wantedEnabled)
            P.filter(ui,'Target 9'); assert(#P.page(ui)==1 and ui.selected=='t9')
            clickGoal('t9')
            local selected=store:read()
            assert(selected.wantedSpecies[1]=='t9' and selected.keptSpecies==nil)
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            assert(row('t9').actions[1].id=='removeWanted' and not row('known'))
            P.facet(ui,'selected'); local _,_,count=P.page(ui)
            assert(count==1 and ui.selected=='t9')
            keys[8](); assert(ui and ui.model.screen=='status')
        """)

    def test_hide_monsters_restores_gate_and_pauses_selected_routes(self):
        self.vm.execute("""
            toggle(true); clickGoal('t2')
            P.action(ui,tab('monsterSettings'))
            P.action(ui,field('monsterConsent').onToggle)
            assert(ui.confirm and ui.confirm.action.id=='hideMonsters')
            P.confirm(ui,true)
            local paused=store:read()
            assert(not paused.monsterConsent and not paused.wantedEnabled and not next(paused.wantedSpecies))
            assert(ui.model.screen=='status')
            P.action(ui,tab('monsters'))
            assert(ui.confirm and not row('t2'))
            P.confirm(ui,true)
            assert(row('t2').treeLocked)
        """)

    def test_x_tree_auto_locks_without_saving_a_manual_preference(self):
        self.vm.execute("""
            toggle(true)
            assert(not row('t2').treeLocked)
            clickGoal('t2')
            local function check()
                local item=row('t2')
                assert(item.treeLocked and not store:read().treeLocks.t2)
                local tree=ui.model.planTree(item)
                assert(not tree.actions[2] and tree.description:find('lock automatically',1,true))
            end
            check()
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            check()
            clickGoal('t2')
            assert(not row('t2').treeLocked and not ui.model.planTree(row('t2')).actions[2])
            clickGoal('t2')
            raw.registered.t2=true
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            assert(not row('t2').treeLocked and not ui.model.planTree(row('t2')))
        """)

    def test_tree_lock_reopens_the_right_goal_and_updates_after_restart(self):
        self.vm.execute("""
            toggle(true); clickGoal('t3'); clickGoal('t1')
            ui.dispatch('treeLock','t3')
            planning('wanted')
            P.page(ui)
            assert(ui.selected=='t3' and store:read().treeLocks.t3 and not store:read().treeLocks.t1)
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            local report=ui.model.planTree(row('t3'))
            assert(report.actions[2].label=='Unlock tree' and report.treeGoal=='t3')
            ui.dispatch('treeLock','t3')
            assert(not store:read().treeLocks.t3)
        """)

    def test_opt_in_and_catalog_are_enforced_for_clicks_and_stale_rows(self):
        self.vm.execute("""
            assert(not store:read().wantedEnabled and not ui.model.queryable)
            P.action(ui,tab('skills')); assert(ui.model.screen=='settings' and ui.confirm)
            P.confirm(ui,false)
            assert(not store:read().wantedEnabled and not ui.confirm and not row('t1'))
            P.action(ui,tab('monsters'))
            toggle(true)
            assert(store:read().wantedEnabled and #ui.model.rows==10 and not row('known') and not row('a'))
            local seenS=false
            for _,r in ipairs(ui.model.rows) do
                if r.cells[1].text=='S' then seenS=true else assert(not seenS and r.cells[1].text=='X') end
            end
            local first=P.page(ui)[1].id
            keys[34](); assert(ui.selected~=first)
            local before=store:read().generation
            ui.dispatch('addWanted','known'); ui.dispatch('addWanted','a')
            raw.registered.t10=true
            clickGoal('t10') -- The target was discovered since the list was rendered.
            assert(row('t10').facets.collected and #row('t10').actions==0 and store:read().generation==before)
            for i=1,4 do clickGoal('t'..i) end
            assert(#store:read().wantedSpecies==4 and row('t9').actions[1].disabled)
            clickGoal('t9'); assert(#store:read().wantedSpecies==4)
            P.facet(ui,'selected'); local _,_,count=P.page(ui); assert(count==4)
            clickGoal('t4'); clickGoal('t9'); assert(#store:read().wantedSpecies==4)
            toggle(false); assert(not ui.model.queryable and not ui.model.rows and not store:read().wantedEnabled)
            assert(store:read().monsterConsent and #store:read().wantedSpecies==0)
            P.action(ui,modelAction('enableWanted'))
            assert(#store:read().wantedSpecies==4 and row('t9').actions[1].id=='removeWanted')
        """)

    def test_completed_entry_moves_to_read_only_and_frees_a_slot(self):
        self.vm.execute("""
            toggle(true)
            for i=1,4 do clickGoal('t'..i) end
            leaveRoom(); raw.registered.t1=true; keys[6]()
            assert(ui.model.screen~='wantedDone')
            P.action(ui,tab('monsters')); planning('wanted')
            P.facet(ui,'collected')
            local rows,_,count=P.page(ui)
            assert(count==1 and rows[1].id=='t1' and #rows[1].actions==0)
            ui.dispatch('addWanted','t1'); ui.dispatch('removeWanted','t1')
            P.facet(ui,'selected'); assert(select(3,P.page(ui))==3)
            P.facet(ui,'unselected'); assert(select(3,P.page(ui))==6)
            clickGoal('t9'); assert(select(3,P.page(ui))==5)
            P.facet(ui,'selected'); assert(select(3,P.page(ui))==4)
            for i=1,10 do raw.registered['t'..i]=true end
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); planning('wanted')
            assert(ui.facet=='collected' and select(3,P.page(ui))==10)
            assert(ui.model.description:find('unlocked',1,true) and #ui.model.actions==0)
            for _,r in ipairs(ui.model.rows) do assert(#r.actions==0) end
        """)

    def test_selected_facet_recovers_after_registered_x_with_or_without_pending_s(self):
        self.vm.execute("""
            toggle(true)
            clickGoal('t2'); clickGoal('t1')
            P.facet(ui,'selected'); ui.rank=9; assert(#P.page(ui)==1 and ui.selected=='t2')
            raw.registered.t2=true
            ui.dispatch('addWanted','t2') -- a stale click refreshes the existing panel
            assert(ui.facet=='selected' and ui.rank=='all' and #P.page(ui)==1 and ui.selected=='t1')
            assert(not row('t2').treeLocked and not row('t2').actions[1])
            raw.registered.t1=true
            ui.dispatch('addWanted','t1')
            assert(ui.facet=='unselected' and #P.page(ui)>0)
            clickGoal('t3')
            assert(#store:read().wantedSpecies==1 and row('t3').facets.selected)
        """)

    def test_enhancement_toggle_is_independent_of_dex_and_ids(self):
        self.vm.execute("""
            toggle(true); toggle(false)
            P.action(ui,tab('monsterSettings'))
            assert(ui.model.fields[3].id=='buildsEnabled')
            local toggle=ui.model.fields[4]
            assert(toggle.id=='buildMaxPlus' and toggle.value and not toggle.disabled)
            local train=field('buildTrain')
            assert(train.value and train.label and train.caption)
            P.action(ui,train.onToggle)
            assert(not store:read().buildTrain and not field('buildTrain').value and field('buildMaxPlus').value)
            P.action(ui,toggle.onToggle)
            assert(not store:read().buildMaxPlus and not ui.model.fields[4].value)
            P.action(ui,tab('wanted'))
            ui.dispatch('toggleBuildMaxPlus')
            ui.dispatch('toggleBuildTrain')
            assert(not store:read().buildTrain)
            assert(not store:read().buildMaxPlus and not store:read().wantedEnabled)
        """)

    def test_seed_mode_updates_only_from_monster_settings_and_survives_reopening(self):
        self.vm.execute("""
            toggle(true); toggle(false)
            P.action(ui,tab('monsterSettings'))
            local function check(mode,train)
                local f=field('buildSeedMode')
                assert(f.value==mode and f.type=='choice' and not f.disabled and f.onChoose.id=='setSeedMode')
                assert(table.concat(f.options,',')=='ignore,strict,light')
                local s=assert(store:read())
                assert(s.buildSeedMode==mode and s.buildTrain==train and field('buildTrain').value==train)
                assert(s.buildMaxPlus and not s.wantedEnabled)
            end
            check('light',true)
            P.action(ui,field('buildTrain').onToggle)
            check('light',false)
            for _,mode in ipairs({'ignore','light','strict'}) do
                P.action(ui,field('buildSeedMode').onChoose,mode)
                check(mode,false)
            end
            P.action(ui,field('buildTrain').onToggle)
            check('strict',true)
            P.action(ui,tab('wanted'))
            ui.dispatch('setSeedMode','ignore') -- stale input from the previous tab
            assert(store:read().buildSeedMode=='strict')
            leaveRoom(); keys[6](); P.action(ui,tab('monsters')); P.action(ui,tab('monsterSettings'))
            check('strict',true)
        """)

    def test_toggle_limits_through_monster_settings(self):
        self.vm.execute("""
            toggle(true); toggle(false)
            local function limits()
                for _,field in ipairs(ui.model.fields) do
                    if field.id=='wantedIgnoreLimits' then return field end
                end
            end
            P.action(ui,tab('monsterSettings'))
            assert(limits().disabled)
            toggle(true)
            clickGoal('t2')
            P.action(ui,tab('monsterSettings'))
            P.action(ui,field('monsterConsent').onToggle)
            assert(ui.confirm and ui.confirm.action.id=='hideMonsters'); P.confirm(ui,false)
            assert(store:read().wantedSpecies[1]=='t2')
            assert(not limits().value)
            P.action(ui,limits().onToggle)
            local s=store:read()
            assert(limits().value and s.wantedIgnoreLimits and s.wantedSpecies[1]=='t2')
            assert(s.maxPlus==50 and s.maxPointGap==100 and s.protectMaxPlus)
            P.action(ui,limits().onToggle); assert(not limits().value and not store:read().wantedIgnoreLimits)
            toggle(false)
            local gen=store:read().generation
            P.action(ui,tab('monsterSettings'))
            ui.dispatch('toggleWantedLimits')
            assert(limits().disabled and store:read().generation==gen)
        """)

    def test_route_reserves_show_only_current_goals_and_do_not_edit_them(self):
        self.vm.execute("""
            toggle(true); toggle(false)
            local function empty(fragment)
                P.action(ui,tab('reserves'))
                assert(ui.model.screen=='routeReserves' and tab('reserves').active)
                assert(#ui.model.subtabs==3 and tab('routeReserves').active)
                assert(not ui.model.rows and not ui.model.fields)
                if store:read().wantedEnabled then
                    assert(#ui.model.actions==1 and ui.model.actions[1].id=='search')
                else
                    assert(not ui.model.actions)
                end
                assert(ui.model.description:find(fragment,1,true),ui.model.description)
                P.action(ui,tab('monsters')); planning('wanted')
            end
            empty('turned off'); toggle(true)
            empty('No selected goals'); clickGoal('t2')
            empty('Search again'); clickGoal('t2')
            empty('No selected goals'); clickGoal('t3')
            raw.registered.t3=true
            empty('No selected goals'); clickGoal('t4')
            toggle(false); empty('turned off')
            assert(#store:read().wantedSpecies==0)
        """)
