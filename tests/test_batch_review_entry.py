"""Exercise the real batch entry, modal state, journal boundary and stale-roster checks."""
import unittest

import test_entry


class BatchReviewEntryTests(unittest.TestCase):
    def fixture(self, mouse=False, auto_backup=None):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.globals().mouse = mouse
        vm.globals().initialAutoBackup = auto_backup
        vm.execute(r"""
            keys={}; Key={F2=2,F3=3,F5=5,F6=6,F7=7,F8=8,F9=9,F10=10,INS=45,ENTER=13,HOME=36,END=35,PAGE_UP=33,PAGE_DOWN=34,TAB=109}
            RegisterKeyBind=function(k,f) keys[k]=f end
            ExecuteInGameThread=function(f) f() end
            RegisterLoadMapPreHook=function(f) unload=f end
            LoopInGameThreadWithDelay=function(_,f) tick=f end
            print=function() end
            local valid=function() return true end
            local pc={IsValid=valid,GetWorld=function()
                return {GetFullName=function() return 'Castle' end,GetAddress=function() return 1 end}
            end}
            package.loaded['modhub.client']={register=function(s) hubSchema=s end,onApply=function(f)
                function setBackup(value) f({search=true,language='zh-Hans',autoBackup=value},true) end
                function setFast(value,five,active)
                    f({search=true,language='zh-Hans',fastBatch=value,batchFiveX=five},active~=false,{'fastBatch','batchFiveX'},false)
                end
                function setScouting(mole,overlay)
                    f({language='zh-Hans',moleDlc=mole,scoutOverlay=overlay},true,{'moleDlc','scoutOverlay'},false)
                end
                setBackup(initialAutoBackup) end,tick=function() end}
            package.loaded.UEHelpers={GetPlayerController=function() return pc end}
            local scene={_monster_mating={IsValid=valid}}
            package.loaded.room_view={resolveOpen=function() if not outside then return scene end end,
                resolve=function() return scene end,reset=function() end,
                identity=function() return 'room' end,describe=function() return 'room' end,
                canAct=valid,observe=function() return {stage='parents_and_child',details={}} end}
            package.loaded.mating_controller={current=function() return {ready=true,screen='parents_and_child'} end}
            local names={hp1='HP提升1',hp2='HP提升2',hp3='HP提升3',fire='火焰防护',wind='风之防护'}
            local db={skills={},species={p={name='史莱姆',rank='G'},
                done={name='Completed goal',rank='X',catalogId='ケイローン'}},counts={kinds=2,skills=5,skillPoints=5}}
            for id,name in pairs(names) do db.skills[id]={name=name} end
            package.loaded.catalog={load=function() return db end,skillKey=require("catalog").skillKey}
            package.loaded.upgrade_plan={new=function()
                return {upgradeable={},caps={hp1=100,hp2=150,hp3=200,fire=150,wind=150},terminal={},
                    recipes={nextSkills={hp1={'hp2'},hp2={'hp3'}},special={}}}
            end}
            local function mon(id,tree)
                return {id=id,kind='p',nickname='',level=50,plus=0,unspent=0,protected=false,
                    skills={{id=tree,points=0}}}
            end
            local raw={monsters={mon('a','hp2'),mon('b','hp1'),mon('c','hp3'),mon('d','fire')},
                registered={p=true,done=true}}
            local live=raw
            function identifyPreview()
                raw.nativeRoster,raw.pairSession=true,'session'
                for _,m in ipairs(raw.monsters) do m.pairIdentity='individual-'..m.id end
            end
            function replaceIdentity(change)
                live={registered=raw.registered,monsters={table.unpack(raw.monsters)},pairSession=raw.pairSession}
                if change=='save' then
                    live.pairSession='other active save'
                elseif change=='points' then
                    live.monsters[1]=mon('a','hp2')
                    live.monsters[1].pairIdentity=raw.monsters[1].pairIdentity
                    live.monsters[1].skills[1].points=1
                else
                    local previous=raw.monsters[1]
                    local copy={}
                    for k,v in pairs(previous) do copy[k]=v end
                    copy.pairIdentity='other individual with same stats'
                    live.monsters[1]=copy
                end
            end
            function changeRanch()
                live={registered=raw.registered,monsters={table.unpack(raw.monsters)}}
                live.monsters[1]=mon('a','fire')
            end
            snapshots=0
            package.loaded.roster={matingOptions=function() return '11' end,snapshot=function() snapshots=snapshots+1; return live end}
            local first={a='a',b='b',name='史莱姆',species='p',rank=1,skills={'hp1'},skillPoints={0}}
            local second={a='c',b='d',name='史莱姆',species='p',rank=1,skills={'hp2','fire','wind'},skillPoints={0,0,0}}
            local search=require('pair_search')
            package.loaded.pair_search={prepare=search.prepare,grade=search.grade,
                begin=function(raw,db,index,_,_,_,filtered)
                    return {raw=raw,db=db,index=index,byId=filtered.byId,eligible=filtered.eligible,
                        inherited={},total=6,checked=6,queryCalls=1,rankUpKnown=true}
                end,
                restrict=function(s) s.restricted=true; return true end,
                step=function(s) return true,s.restricted and {second} or {first,second} end,
                subset=function(_,rows) return rows end,
                firstOnly=function() return first end}
            started=0; discarded=0; recoveryEnabled=false
            local journal={inspect=function() if foreignHistory then
                    return {enabled=true,foreign=true,total=71,text='旧名单有变化',mismatch={missing=1},pairs={}}
                end
                return {enabled=recoveryEnabled,text='续做',target=historicalTarget,mode=historicalMode,
                copies=historicalTarget and 2 or nil,
                pairs=recoveryEnabled and {{a='c',b='d'}} or {}} end,
                discard=function() discarded=discarded+1; recoveryEnabled=false; return true end,
                begin=function(_,job,_,opts) started=started+1; consumed=job.rows; resumed=opts.resuming; return true end}
            package.loaded.resume_journal={open=function() return journal end}
            local backup=require('batch_backup')
            backupCalls={}; backupGates=0
            local function backupIO(request)
                backupCalls[#backupCalls+1]=request
                if request:match('^stage\n') then
                    if failBackup then return nil,'busy' end
                    return 'fixture-id'
                elseif request:match('^history\n') then
                    if historyError then return nil,historyError end
                    return 'history-id'
                end
                return 'ok'
            end
            package.loaded.batch_backup={journal=function(original,db)
                backupGates=backupGates+1
                return backup.journal(original,db,backupIO)
            end}
            restoreRanch=function() live=raw end
            local driver=require('batch_driver')
            local actualTick=driver.tick
            driver.tick=function(...)
                if terminal then return terminal,terminal=='stopped' and 'fixture stop' or nil end
                return actualTick(...)
            end
            pageTurns=0
            local pages,page
            local view={close=function() ui=nil; text=''; meter=nil end,
                background=function(_,s,m) assert(not ui); text=s; meter=m; return true end,
                show=function(_,ps) ui=nil; pages,page=ps,1; text=pages[page]; return true end,
                next=function() pageTurns=pageTurns+1; page=page%#pages+1; text=pages[page] end}
            P=require('mouse_panel')
            function action(id)
                for _,a in ipairs(ui.model.actions) do if a.id==id then return a end end
                error('no action '..id)
            end
            if mouse then
                view.requestConfirmation=function(action,id)
                    P.action(ui,action,id)
                    return ui.confirm~=nil
                end
                view.panel=function(_,model,dispatch)
                    ui=P.bind(ui,model,dispatch); return true
                end
                view.reviewBatch=function()
                    if not ui or ui.model.screen~='preview' then return false end
                    P.action(ui,action('all')); return ui.confirm~=nil
                end
                view.confirming=function() return ui and ui.confirm~=nil end
                view.backFromConfirmation=function()
                    if ui.confirm.skill then ui.confirm.skill=nil else P.confirm(ui,false) end
                    return true
                end
            end
            package.loaded.search_view=view
            -- This review fixture intentionally loses its only HP III copy.
            -- Opt out of its default floor so backup and resume paths run.
            assert(require('synthesis_settings').open():quota('hp3',0))
            dofile(scripts..'/main.lua')
            function retrieve()
                tick()
                assert(mouse and ui and ui.model.screen=='preview' or
                    not mouse and not ui and text~='' and not text:find('查看配对',1,true),text)
            end
            keys[6](); retrieve()
        """)
        return vm

    def test_f6_only_reports_the_incompatible_mating_settings_before_reading_the_roster(self):
        self.fixture(mouse=True).execute("""
            keys[8]()
            local before=snapshots
            local roster=require('roster')
            local function blocked(read)
                roster.matingOptions=read
                keys[6](); tick()
                assert(not ui and snapshots==before and started==0 and backupGates==0,text)
            end
            for _,flags in ipairs({'00','10','01'}) do
                blocked(function() return flags end)
                assert((text:find('配种后的命名 → 略过',1,true)~=nil)==(flags:sub(1,1)=='0'),text)
                assert((text:find('配种后送至寄放所 → 自动',1,true)~=nil)==(flags:sub(2,2)=='0'),text)
                assert(not text:find('驯服',1,true) and not text:find('孵化',1,true))
            end
            for _,read in ipairs({function() return nil,'missing' end,
                    function() error('unavailable') end,function() return true end,
                    function() return '11x' end,function() return '12' end,false}) do
                blocked(read or nil)
                assert(text:find('无法读取游戏的配种设置',1,true),text)
            end
            roster.matingOptions=function() return '11' end
            keys[6](); retrieve()
            assert(snapshots>before and not ui.confirm and started==0)
        """)

    def test_deferred_results_and_resumed_search_recheck_live_mating_settings(self):
        self.fixture(mouse=True).execute("""
            keys[8]()
            local roster,view=require('roster'),require('search_view')
            local compatible=roster.matingOptions
            keys[6]()
            local before=snapshots
            roster.matingOptions=function() return '00' end
            tick()
            assert(not ui and snapshots==before and text:find('配种后的命名',1,true)
                and text:find('配种后送至寄放所',1,true),text)
            roster.matingOptions=compatible
            view.canAutoOpen=function() return false end
            keys[6](); tick()
            assert(not ui and text:find('查看配对',1,true),text)
            before=snapshots
            roster.matingOptions=function() return '01' end
            keys[6]()
            assert(not ui and text:find('配种后的命名',1,true) and before==snapshots,text)
            recoveryEnabled=true; keys[5]()
            before=snapshots
            roster.matingOptions=function() return '10' end
            keys[6](); tick()
            assert(not ui and text:find('配种后送至寄放所',1,true) and before==snapshots,text)
            assert(started==0 and backupGates==0)
        """)

    def test_settings_change_during_review_invalidates_mouse_and_keyboard_confirmation(self):
        for mouse in (False,True):
            with self.subTest(mouse=mouse):
                self.fixture(mouse=mouse).execute("""
                    local roster=require('roster')
                    keys[9]()
                    local old=ui
                    local before=snapshots
                    roster.matingOptions=function() return '10' end
                    if mouse then P.confirm(ui,true) else keys[13]() end
                    assert(text:find('配种后送至寄放所',1,true) and not ui,text)
                    assert(started==0 and backupGates==0 and #backupCalls==0 and snapshots==before)
                    roster.matingOptions=function() return '11' end
                    keys[13](); tick()
                    assert(started==0 and backupGates==0)
                    keys[6](); retrieve(); keys[9]()
                    if mouse then assert(ui~=old); P.confirm(ui,true) else keys[13]() end
                    assert(started==1 and #consumed==2 and backupGates==1)
                """)

    def test_shared_reserve_screen_back_after_edit_rescans_without_submitting(self):
        self.fixture(mouse=True).execute("""
            ui.dispatch('skills')
            assert(ui.model.screen=='goals' and #ui.model.rows==5 and ui.model.inlineQuotas)
            ui.dispatch('editQuota','hp1')
            assert(ui.model.screen=='quota-hp3' and ui.model.fields[1].value==0)
            keys[8]()
            assert(ui.model.screen=='goals' and ui.selected=='hp1')
            ui.dispatch('editQuota','hp3')
            ui.dispatch('applyQuota',nil,{copies=1})
            local prefs=assert(require('synthesis_settings').open():read())
            assert(prefs.overrides.hp3==1 and not prefs.overrides.hp1)
            assert(ui.model.screen=='goals' and ui.selected=='hp3' and started==0)
            local before=snapshots
            keys[8]();retrieve()
            assert(snapshots>before and started==0 and not ui.confirm)
        """)

    def test_monster_category_preserves_pending_batch_selection_on_return(self):
        self.fixture(mouse=True).execute("""
            ui.dispatch('toggle','a')
            local reviewed=action('all').reviewRows
            assert(#reviewed==1 and reviewed[1].a=='c')
            local function navigate(id,tabs)
                for _,button in ipairs(tabs) do
                    if button.id==id then P.action(ui,button); return end
                end
                error('missing navigation '..id)
            end
            navigate('monsters',ui.model.tabs)
            assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
            P.confirm(ui,false)
            assert(ui.model.screen=='preview' and action('all').reviewRows[1].a=='c')
            navigate('monsters',ui.model.tabs); P.confirm(ui,true)
            assert(ui.model.screen=='wanted' and #ui.model.subtabs==4 and ui.model.subtabs[2].id=='builds')
            navigate('reserves',ui.model.tabs)
            assert(ui.model.tabs[5].active and ui.model.subtabs[1].id=='routeReserves')
            assert(ui.model.screen=='routeReserves' and not ui.model.rows)
            keys[8]()
            assert(ui.model.screen=='preview' and started==0)
            local selected=action('all').reviewRows
            assert(#selected==1 and selected[1].a=='c')
        """)

    def test_route_reserves_reject_changed_individuals_even_with_same_id_and_species(self):
        self.fixture(mouse=True).execute("""
            identifyPreview()
            local raw=require('roster').snapshot()
            raw.registered.done=nil
            local db=require('catalog').load()
            local store=require('synthesis_settings').open()
            local prefs=assert(store:enableWanted(true,store:read().generation))
            assert(store:setWanted('done','add',prefs.generation,db,raw.registered))
            local search=require('pair_search')
            local step=search.step
            search.step=function(s)
                s.wantedRoute={goals={done={held={a='done'},ready=0,remaining=1,missing=1}},rows={},held={a=true}}
                return step(s)
            end
            keys[6](); retrieve()
            ui.dispatch('routeReserves')
            assert(#ui.model.rows==1 and ui.model.rows[1].id=='a')
            ui.dispatch('wanted')
            replaceIdentity('individual'); ui.dispatch('routeReserves')
            assert(not ui.model.rows and ui.model.description:find('重新搜索',1,true))
            assert(started==0 and backupGates==0)
        """)

    def test_preview_reserve_shortcut_guards_and_selected_rows_on_return(self):
        self.fixture(mouse=True).execute("""
            local initial=snapshots
            keys[Key.TAB]()
            assert(ui.model.screen=='preview' and snapshots==initial)
            local raw=require('roster').snapshot()
            raw.registered.done=nil
            raw.monsters[5]={id='e',kind='p',nickname='',level=50,plus=0,unspent=0,
                protected=false,skills={{id='hp1',points=0}}}
            local db=require('catalog').load()
            local store=require('synthesis_settings').open()
            local prefs=assert(store:enableWanted(true,store:read().generation))
            assert(store:setWanted('done','add',prefs.generation,db,raw.registered))
            local search=require('pair_search')
            local step=search.step
            search.step=function(s)
                s.wanted={'done'}
                s.wantedRoute={goals={done={held={e='done'},ready=0,remaining=1,missing=1}},rows={},held={e=true}}
                return step(s)
            end
            keys[6](); retrieve()
            assert(action('routeReserves').label:find('Tab',1,true))
            ui.dispatch('toggle','a')
            assert(#action('all').reviewRows==1 and ui.model.routeReserveCount==1)
            keys[9](); keys[Key.TAB]()
            assert(ui.confirm and ui.model.screen=='preview')
            keys[8]()
            local v=require('search_view')
            v.typing=function() return true end
            keys[Key.TAB]()
            assert(not ui.confirm and ui.model.screen=='preview')
            v.typing=nil
            keys[Key.TAB]()
            assert(ui.model.screen=='routeReserves' and #ui.model.rows==1 and ui.model.rows[1].id=='e')
            assert(ui.model.reserveCards and ui.model.rows[1].reserveTarget==ui.model.rows[1].cells[1].text)
            assert(ui.model.rows[1].level and ui.model.rows[1].plus)
            keys[8]()
            assert(ui.model.screen=='preview' and #action('all').reviewRows==1 and action('all').reviewRows[1].a=='c')
            P.action(ui,action('routeReserves'))
            assert(ui.model.screen=='routeReserves' and started==0 and backupGates==0)
        """)

    def test_mouse_review_cancel_stale_selection_and_accepted_subset(self):
        self.fixture(mouse=True).execute("""
            assert(ui.model.screen=='preview')
            local old=action('all')
            P.action(ui,old)
            local delta=assert(ui.confirm.action.skillChanges)
            assert(#delta.increases==1 and delta.increases[1].id=='wind' and delta.increases[1].count==1)
            assert(#delta.decreases==1 and delta.decreases[1].id=='hp3' and delta.decreases[1].count==1)
            keys[9](); assert(keys[10]==nil); assert(started==0)
            P.confirm(ui,false); assert(started==0)
            ui.dispatch('toggle','a')
            local revised=action('all')
            assert(revised.reviewRows~=old.reviewRows)
            ui.dispatch('all',nil,{},old.reviewRows); assert(started==0)
            if ui and ui.confirm then P.confirm(ui,false) end
            keys[9](); assert(ui.confirm and started==0)
            local updated=ui.confirm.action.skillChanges
            assert(#updated.increases==2 and #updated.decreases==1)
            P.confirm(ui,true)
            assert(started==1 and #consumed==1 and consumed[1].a=='c' and consumed[1].b=='d')
        """)

    def test_excluding_inside_review_reopens_with_new_totals_and_requires_fresh_confirmation(self):
        self.fixture(mouse=True).execute("""
            keys[9]()
            local old=ui.confirm.action.reviewRows
            ui.dispatch('excludeReviewPair','a',{},old)
            local revised=assert(ui.confirm).action
            assert(revised.reviewRows~=old and #revised.reviewRows==1 and revised.reviewRows[1].a=='c')
            assert(revised.offspring.total==1 and #revised.offspring.kinds==1 and revised.offspring.kinds[1].count==1)
            assert(#revised.skillChanges.increases==2 and #revised.skillChanges.decreases==1)
            ui.dispatch('excludeReviewPair','a',{},old)
            ui.dispatch('all',nil,{},old)
            assert(started==0 and ui.confirm.action==revised)
            P.confirm(ui,true)
            assert(started==1 and #consumed==1 and consumed[1].a=='c')
        """)

    def test_removing_last_pair_returns_to_empty_preview(self):
        self.fixture(mouse=True).execute("""
            keys[9]()
            for _,id in ipairs({'a','c'}) do
                ui.dispatch('excludeReviewPair',id,{},ui.confirm.action.reviewRows)
            end
            assert(not ui.confirm and ui.model.screen=='preview' and started==0)
            keys[9](); keys[13](); assert(started==0)
        """)

    def test_f8_leaves_mouse_review_without_starting_or_closing_the_parent_screen(self):
        self.fixture(mouse=True).execute("""
            keys[9](); assert(ui.confirm)
            ui.confirm.skill=ui.confirm.action.skillChanges.decreases[1]
            keys[8](); assert(ui.confirm and not ui.confirm.skill and started==0)
            keys[8](); assert(ui.model.screen=='preview' and not ui.confirm and started==0)
            keys[9](); P.confirm(ui,true); assert(started==1)
        """)

    def test_field_f6_leaves_existing_ui_and_roster_untouched(self):
        self.fixture(mouse=True).execute("""
            outside=true
            local old,n=ui,snapshots
            keys[6](); assert(rawequal(ui,old) and snapshots==n and started==0)
            unload()
            assert(not ui)
            keys[6](); keys[6](); assert(not ui and snapshots==n and started==0)
        """)

    def test_keyboard_review_cancels_and_uses_separate_confirmation_key(self):
        self.fixture().execute("""
            keys[9]()
            assert(started==0 and text:find('HP提升3',1,true) and not text:find('风之防护',1,true),text)
            assert(not text:find('HP提升2',1,true),text)
            keys[7](); assert(text:find('风之防护',1,true) and not text:find('HP提升2',1,true),text)
            keys[9](); assert(keys[10]==nil); assert(started==0)
            keys[8](); keys[13](); assert(started==0)
            keys[9](); keys[7](); assert(pageTurns==2 and started==0)
            keys[13](); keys[13]()
            assert(started==1 and #consumed==2)
        """)

    def test_unavailable_or_detached_review_cannot_accept_keyboard_confirmation(self):
        self.fixture().execute("""
            local view=require('search_view')
            local show=view.show
            view.show=function() error('overlay text unavailable') end
            keys[9](); keys[13](); assert(keys[10]==nil)
            assert(started==0 and #backupCalls==0)
            view.show=show; keys[6](); retrieve(); keys[9]()
            view.canConfirm=function() return false end
            keys[13](); assert(keys[10]==nil)
            assert(started==0 and #backupCalls==0)
            view.canConfirm=function() return true end
            keys[6](); retrieve(); keys[9](); keys[13]()
            assert(started==1)
        """)

    def test_single_selection_rechecks_the_subset_before_review_after_history_or_failure(self):
        for mouse,retry in ((False,False),(True,False),(False,True),(True,True)):
            with self.subTest(mouse=mouse,retry=retry):
                vm=self.fixture(mouse=mouse)
                vm.globals().retry=retry
                vm.execute("""
                    local failOnce=retry
                    local search=require('pair_search')
                    search.firstOnly=function() error('unexpected solo calculation') end
                    search.subset=function(_,rows)
                        if failOnce then failOnce=false; return nil,'temporary failure' end
                        assert(#rows==1 and rows[1].a=='c')
                        return {{a='c',b='d',name='Solo',species='p',rank=1,skills={'hp2'},skillPoints={0}}}
                    end
                    assert(keys[10]==nil)
                    keys[45]()
                    if retry then
                        assert(not mouse and text:find('temporary failure',1,true) or
                            mouse and ui.model.screen=='status')
                        keys[13](); assert(started==0 and #backupCalls==0)
                        keys[7](); keys[45]()
                    end
                    keys[5](); keys[8](); keys[13]()
                    assert(started==0 and #backupCalls==0)
                    if mouse then
                        assert(ui.model.screen=='preview' and action('all').reviewRows[1].name=='Solo')
                    else assert(text:find('Solo',1,true),text) end
                    keys[9](); assert(started==0 and #backupCalls==0)
                    if mouse then P.confirm(ui,true) else keys[13]() end
                    assert(started==1 and #consumed==1 and consumed[1].a=='c' and consumed[1].skills[1]=='hp2')
                    assert(backupGates==1)
                """)

    def test_roster_changed_while_reading_rejects_confirmation(self):
        self.fixture(mouse=True).execute(r"""
            P.action(ui,action('all')); assert(ui.confirm)
            changeRanch(); P.confirm(ui,true)
            assert(started==0 and ui==nil and text:find('重新搜索',1,true))
            assert(#backupCalls==0)
            restoreRanch(); keys[6](); retrieve()
            P.action(ui,action('all')); P.confirm(ui,true)
            assert(started==1 and backupCalls[2]=='publish\nfixture-id')
        """)

    def test_resumed_batch_reviews_only_its_remaining_pair(self):
        self.fixture().execute(r"""
            recoveryEnabled=true; keys[5](); keys[6](); retrieve()
            keys[9](); keys[7](); assert(started==0 and text:find('HP提升2',1,true),text)
            keys[13]()
            assert(started==1 and resumed and #consumed==1 and consumed[1].a=='c')
            assert(backupCalls[1]:find('pairs\t1',1,true) and backupCalls[2]=='publish\nfixture-id')
        """)

    def test_resumed_scope_survives_refresh_catalogue_completed_goals_and_material_release(self):
        self.fixture(mouse=True).execute("""
            local function remaining()
                retrieve()
                assert(ui.model.screen=='preview' and not ui.confirm)
                local rows=action('all').reviewRows
                assert(#rows==1 and rows[1].a=='c' and rows[1].b=='d')
                assert(started==0 and #backupCalls==0)
            end
            recoveryEnabled=true
            keys[5](); keys[6](); remaining()
            keys[6](); remaining()
            ui.dispatch('wanted'); assert(ui.confirm); P.confirm(ui,true); keys[6](); remaining()
            ui.dispatch('wanted'); ui.dispatch('search'); remaining()

            local prefs=require('synthesis_settings').open()
            assert(prefs:enableWanted(true,prefs:read().generation))
            assert(prefs:setWanted('done','add'))
            ui.dispatch('wanted')
            assert(ui.model.screen=='wanted' and ui.model.defaultFacet=='collected')
            local rows=P.page(ui)
            assert(#rows==1 and rows[1].id=='done' and #rows[1].actions==0)
            keys[6](); remaining()
            local reserve=require('goal_reserve').open()
            local locked=true
            reserve.inspect=function() return {targets=locked and {'hp1'} or {},held={}} end
            reserve.clear=function(_,raw,id) assert(id=='hp1'); locked=false; return true end
            ui.dispatch('locks')
            P.action(ui,ui.model.rows[1].detailActions[1],'hp1')
            assert(ui.confirm and locked)
            P.confirm(ui,true); assert(not locked); remaining()
            local driver=require('batch_driver')
            local start=driver.start
            local running
            driver.start=function(...)
                running=start(...)
                return running
            end
            P.action(ui,action('all')); assert(ui.confirm and started==0)
            P.confirm(ui,true)
            assert(started==1 and resumed and #consumed==1 and consumed[1].a=='c')
            assert(running and not running.trackPedigree and next(running.wantedGoals)==nil)
        """)

    def test_direct_history_keeps_scope_after_browsing_reserves_until_closed(self):
        self.fixture(mouse=True).execute("""
            recoveryEnabled=true
            ui.dispatch('close'); keys[5]()
            assert(ui.model.screen=='recovery')
            ui.dispatch('settings'); keys[8](); retrieve()
            assert(#action('all').reviewRows==1)
            for _,command in ipairs({'cleanup','target','browseCleanup'}) do
                keys[5](); keys[6](); retrieve()
                assert(#action('all').reviewRows==1)
                ui.dispatch('goals')
                local page=ui.model
                assert(page.screen=='goals' and #page.rows==5)
                ui.dispatch(command,'hp2',{copies=1})
                assert(page==ui.model and not ui.confirm)
                keys[6](); retrieve()
                assert(#action('all').reviewRows==1 and started==0 and #backupCalls==0)
            end
            ui.dispatch('close'); keys[6](); retrieve()
            assert(#action('all').reviewRows==2 and started==0 and #backupCalls==0)
        """)

    def test_old_talent_target_history_allows_only_a_fresh_search(self):
        self.fixture(mouse=True).execute("""
            recoveryEnabled=true
            for _,record in ipairs({{target='hp2'},{mode='target'},{mode='target',target='hp3'}}) do
                historicalTarget,historicalMode=record.target,record.mode
                ui.dispatch('close'); keys[5]()
                local history=ui.model
                assert(history.screen=='recovery' and history.metrics[2].value==0)
                for _,a in ipairs(history.actions) do assert(a.id~='resume') end
                ui.dispatch('resume')
                assert(ui.model==history and not ui.confirm)
                if historicalTarget then keys[6]() else P.action(ui,action('freshPreview')) end
                retrieve()
                assert(#action('all').reviewRows==2 and started==0 and #backupCalls==0 and discarded==0)
            end
        """)

    def test_mismatched_history_has_a_non_destructive_fresh_preview(self):
        self.fixture(mouse=True).execute("""
            for _,entry in ipairs({'mouse','keyboard'}) do
                foreignHistory=true
                ui.dispatch('close'); keys[5]()
                assert(ui.model.screen=='recovery')
                if entry=='mouse' then P.action(ui,action('freshPreview')) else keys[6]() end
                retrieve()
                assert(ui.model.screen=='preview' and not ui.confirm and #action('all').reviewRows==2)
                assert(started==0 and #backupCalls==0)
                keys[5](); assert(action('freshPreview'))
            end
            foreignHistory=false; recoveryEnabled=true; keys[5]()
            ui.dispatch('freshPreview')
            assert(ui.model.screen=='recovery' and started==0)
        """)

    def test_history_discard_requires_a_visible_review_and_f8_returns_to_history(self):
        for outcome in ("cancel", "failed", "declined", "detached", "confirm"):
            with self.subTest(outcome=outcome):
                vm = self.fixture()
                vm.globals().outcome = outcome
                vm.execute("""
                    recoveryEnabled=true
                    keys[8](); keys[5]()
                    local history=text
                    local view=require('search_view')
                    local show=view.show
                    view.show=function(owner,lines,page,passThrough)
                        if outcome=='failed' then error('widget unavailable') end
                        if outcome=='declined' then return false end
                        if lines[1]:find('再次按 End',1,true) then
                            blocking=not passThrough
                        end
                        return show(owner,lines,page,passThrough)
                    end
                    keys[35]()
                    assert(discarded==0 and started==0 and #backupCalls==0)
                    if outcome=='failed' or outcome=='declined' then
                        keys[35]()
                        assert(discarded==0)
                    else
                        assert(blocking,'discard prompt must own input')
                        keys[6](); keys[9](); keys[13]()
                        assert(text:find('再次按 End',1,true) and started==0)
                        if outcome=='cancel' then
                            keys[8]()
                            assert(text==history and discarded==0)
                            keys[35]()
                            assert(text:find('再次按 End',1,true) and discarded==0)
                        elseif outcome=='detached' then
                            view.canConfirm=function() return false end
                            keys[35]()
                            assert(discarded==0)
                        else
                            keys[35]()
                            assert(discarded==1 and started==0 and #backupCalls==0)
                        end
                    end
                """)

    def test_history_keyboard_discard_returns_to_the_mouse_history_page(self):
        self.fixture(mouse=True).execute("""
            recoveryEnabled=true
            ui.dispatch('close'); keys[5]()
            assert(ui.model.screen=='recovery')
            keys[35](); keys[8]()
            assert(ui and ui.model.screen=='recovery' and discarded==0 and started==0)
            keys[35](); keys[35]()
            assert(discarded==1 and started==0 and #backupCalls==0)
        """)

    def test_backup_gate_blocks_batch_before_parent_use_and_allows_retry(self):
        self.fixture(mouse=True).execute(r"""
            P.action(ui,action('all')); assert(#backupCalls==0)
            failBackup=true
            P.confirm(ui,true)
            assert(#backupCalls==1 and started==0)
            assert(backupCalls[1]:find('pairs\t2',1,true))
            failBackup=false;keys[6]();retrieve()
            P.action(ui,action('all')); P.confirm(ui,true)
            assert(started==1 and backupCalls[3]=='publish\nfixture-id')
            keys[8]()
            assert(backupCalls[4]=='finish\nfixture-id\nend\tcancelled\t')
        """)

    def test_f4_scouting_choices_refresh_only_guides_after_handoff_and_keep_checked_pairs(self):
        self.fixture(mouse=True).execute(r"""
            local options={}
            for _,field in ipairs(hubSchema.options) do
                assert(not options[field.id])
                options[field.id]=field
            end
            assert(options.moleDlc.default==true and options.moleDlc.label=='有鼹鼠迷宫 DLC')
            assert(options.scoutOverlay.default==false and options.scoutOverlay.label=='常驻抓怪指引')
            local workshop,wanted=require('workshop_ui'),require('wanted_view')
            local preview,model,reserves=workshop.preview,wanted.model,wanted.reserves
            local seen,count,plan={},0
            workshop.preview=function(p,key,hasMole)
                assert(not plan or p==plan)
                plan,seen.preview,count=p,hasMole,count+1
                return preview(p,key,hasMole)
            end
            wanted.model=function(raw,db,settings,...)
                seen.wanted=settings.moleDlc
                return model(raw,db,settings,...)
            end
            wanted.reserves=function(raw,db,settings,...)
                seen.routeReserves=settings.moleDlc
                return reserves(raw,db,settings,...)
            end
            ui.dispatch('toggle','a')
            assert(seen.preview==true and #action('all').reviewRows==1)
            local store=require('synthesis_settings').open()
            local generation=assert(store:read()).generation
            local before=snapshots
            local view,room=require('search_view'),require('room_view')
            local hub,covered=true,false
            room.hubVisible=function() return hub end
            view.hasModal=function() return true end
            view.modalLostFocus=function() return hub end
            view.coverForHub=function(on) covered=on; return true end
            tick()
            assert(covered)
            setScouting(false,false)
            local start=count
            for i=1,8 do tick() end
            assert(covered and count==start and seen.preview==true)
            hub=false
            for i=1,10 do tick() end
            assert(not covered and count==start+1 and seen.preview==false and snapshots==before)
            setScouting(false,true);tick()
            assert(count==start+1)
            ui.dispatch('wanted')
            assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
            P.confirm(ui,true)
            assert(store:read().generation==generation+1)
            generation=store:read().generation
            assert(seen.wanted==false)
            setScouting(true,false);tick()
            assert(seen.wanted==true and ui.model.screen=='wanted')
            ui.dispatch('routeReserves')
            assert(seen.routeReserves==true)
            setScouting(false,false);tick()
            assert(seen.routeReserves==false and ui.model.screen=='routeReserves')
            keys[8]()
            assert(ui.model.screen=='preview' and seen.preview==false)
            assert(#action('all').reviewRows==1 and action('all').reviewRows[1].a=='c')
            local after=assert(store:read())
            assert(after.generation==generation and after.moleDlc==nil and after.scoutOverlay==nil)
            assert(not ui.confirm and started==0 and #backupCalls==0)
        """)

    def test_backup_setting_defaults_on_and_changing_either_way_invalidates_review(self):
        for mouse in (True, False):
            with self.subTest(mouse=mouse):
                self.fixture(mouse=mouse).execute(r"""
                    local option
                    for _,o in ipairs(hubSchema.options) do
                        if o.id=='autoBackup' then assert(not option); option=o end
                    end
                    assert(option and option.kind=='bool' and option.default==true)
                    assert(option.label:find('备份',1,true) and #option.help>0)
                    local function review(on)
                        keys[9]()
                        local msg=mouse and ui.confirm.action.confirmText or text
                        assert((msg:find('自动备份已关闭',1,true)~=nil)==not on,msg)
                        assert((msg:find('替换上次批量备份',1,true)~=nil)==on,msg)
                    end
                    local function confirm()
                        if mouse then P.confirm(ui,true) else keys[13]() end
                    end
                    review(true)
                    setBackup(false)
                    confirm() -- stale click or Enter before the next main-loop tick
                    assert(started==0 and #backupCalls==0 and (not ui or not ui.confirm))
                    review(false)
                    setBackup(true)
                    tick() -- F4 closed without a stale click
                    assert(started==0 and #backupCalls==0 and (not ui or not ui.confirm))
                    review(true)
                    failBackup=true
                    confirm()
                    assert(started==0 and #backupCalls==1 and backupCalls[1]:match('^stage\n'))
                """)

    def test_backup_off_preserves_history_lock_retry_and_remaining_pair_scope(self):
        for mouse in (True, False):
            for resume in (True, False):
                with self.subTest(mouse=mouse, resume=resume):
                    vm = self.fixture(mouse=mouse, auto_backup=False)
                    vm.globals().wantResume = resume
                    vm.execute(r"""
                        failBackup=true
                        local function launch()
                            if wantResume then
                                recoveryEnabled=true
                                keys[5](); keys[6](); retrieve()
                            end
                            keys[9]()
                            local msg=mouse and ui.confirm.action.confirmText or text
                            assert(msg:find('自动备份已关闭',1,true) and msg:find('已有备份会保留',1,true),msg)
                            assert(not msg:find('替换上次批量备份',1,true))
                            if mouse then P.confirm(ui,true) else keys[13]() end
                        end
                        historyError='locked'
                        launch()
                        assert(started==0 and #backupCalls==1 and backupCalls[1]:match('^history\n'))
                        historyError=nil
                        if not wantResume then keys[6](); retrieve() end
                        launch()
                        assert(started==1 and (resumed==true)==wantResume)
                        assert(#consumed==(wantResume and 1 or 2) and consumed[1].a==(wantResume and 'c' or 'a'))
                        assert(backupCalls[2]:find('history\npairs\t'..#consumed..'\n',1,true)==1)
                        assert(backupCalls[3]=='publish\nhistory-id')
                        keys[8]()
                        assert(#backupCalls==4 and backupCalls[4]=='finish\nhistory-id\nend\tcancelled\t')
                    """)

    def test_manual_save_or_parent_replacement_expires_confirmation(self):
        for change in ("save", "individual"):
            with self.subTest(change=change):
                vm=self.fixture(mouse=True)
                vm.globals().change=change
                vm.execute("""
                    keys[9]()
                    replaceIdentity(change)
                    P.confirm(ui,true)
                    assert(started==0 and #backupCalls==0 and text:find('重新搜索',1,true),text)
                """)

    def test_editing_selected_pairs_rechecks_the_live_preview_inputs(self):
        for change in ("points", "save", "individual", "settings", "screen", "unchanged"):
            with self.subTest(change=change):
                vm=self.fixture(mouse=True)
                vm.globals().change=change
                vm.execute("""
                    identifyPreview()
                    if change=='settings' then
                        assert(require('synthesis_settings').open():quota('hp2',2))
                    elseif change=='screen' then
                        require('room_view').observe=function() return {stage='outside'} end
                    elseif change~='unchanged' then replaceIdentity(change) end
                    local before=snapshots
                    ui.dispatch('toggle','a')
                    local needsSnapshot=change~='settings' and change~='screen'
                    assert(snapshots==before+(needsSnapshot and 1 or 0) and started==0)
                    if change=='unchanged' then
                        assert(#action('all').reviewRows==1)
                    else
                        assert(not ui and text:find('重新搜索',1,true),text)
                    end
                """)

    def test_backup_off_still_rechecks_parent_settings_roster_and_recovery_write(self):
        self.fixture(mouse=True, auto_backup=False).execute(r"""
            keys[9]()
            local roster=require('roster')
            roster.matingOptions=function() return '10' end
            P.confirm(ui,true)
            assert(started==0 and #backupCalls==0 and text:find('配种后送至寄放所',1,true),text)
            roster.matingOptions=function() return '11' end
            keys[6](); retrieve(); keys[9]()
            changeRanch(); P.confirm(ui,true)
            assert(started==0 and #backupCalls==0 and text:find('重新搜索',1,true),text)
            restoreRanch(); keys[6](); retrieve(); keys[9]()
            local journal=require('resume_journal').open()
            journal.begin=function() return nil,'journal refused' end
            P.confirm(ui,true)
            assert(started==0 and text:find('journal refused',1,true),text)
            assert(#backupCalls==2 and backupCalls[1]:match('^history\n') and backupCalls[2]=='abort\nhistory-id')
        """)

    def test_removed_shortcut_and_stale_button_cannot_bypass_review_or_backup(self):
        self.fixture().execute(r"""
            assert(keys[10]==nil and not text:find('F10',1,true))
            keys[45](); keys[13]()
            assert(started==0 and backupGates==0)
            keys[9](); assert(started==0 and #backupCalls==0)
            failBackup=true; keys[13]()
            assert(started==0 and backupGates==1 and #backupCalls==1)
            assert(backupCalls[1]:find('pairs\t1\n',1,true))
        """)
        self.fixture(mouse=True).execute(r"""
            assert(keys[10]==nil)
            for _,a in ipairs(ui.model.actions) do assert(a.id~='first') end
            ui.dispatch('first')
            ui.dispatch('toggle','a')
            ui.dispatch('first',nil,{},action('all').reviewRows)
            assert(started==0 and #backupCalls==0 and not ui.confirm)
            P.action(ui,action('all')); assert(ui.confirm and started==0 and #backupCalls==0)
            P.confirm(ui,true)
            assert(started==1 and #consumed==1 and backupGates==1)
            assert(backupCalls[1]:find('pairs\t1\n',1,true) and backupCalls[2]=='publish\nfixture-id')
            unload()
            assert(backupCalls[3]=='finish\nfixture-id\nend\tinterrupted\t')
        """)

    def test_completed_and_stopped_batches_close_their_own_receipt(self):
        for status in ('done','stopped'):
            with self.subTest(status=status):
                vm=self.fixture(mouse=True)
                vm.globals().terminal=status
                vm.execute(r"""
                    P.action(ui,action('all'));P.confirm(ui,true)
                    for i=1,16 do tick() end
                    assert(#backupCalls==3 and backupCalls[3]:find('end\t'..terminal..'\t',1,true))
                """)

    def test_large_text_summary_and_empty_summary(self):
        self.fixture().execute("""
            local review=require('preview_pages').batchReview
            local action={confirmTitle='确认批量合成',confirmText='合成勾选',
                skillChanges={decreases={},increases={}}}
            local empty=review(action)
            assert(#empty==1 and empty[1]:find('无变化',1,true) and empty[1]:find('Enter',1,true))
            for i=1,19 do
                action.skillChanges.decreases[i]={name=('树甲%02d'):format(i),count=2}
                action.skillChanges.increases[i]={name=('树乙%02d'):format(i),count=3}
            end
            local pages=review(action)
            assert(#pages>1)
            local all=table.concat(pages,' ')
            for i,page in ipairs(pages) do
                assert(page:find(i..'/'..#pages,1,true) and page:find('F7',1,true))
            end
            for _,entries in pairs(action.skillChanges) do
                for _,item in ipairs(entries) do
                    local line=item.name..'　×'..item.count
                    local _,pos=all:find(line,1,true)
                    assert(pos and not all:find(line,pos+1,true),line)
                end
            end
        """)
