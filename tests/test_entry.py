"""Exercise the F6 entry point with visible synthesis screens and native controller stubs."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class EntryTest(unittest.TestCase):
    def test_missing_mod_hub_stops_before_registering_input_or_loading_game_helpers(self):
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.preload['modhub.client']=function() error('hub unavailable') end
            local warnings={}
            print=function(message) warnings[#warnings+1]=message end
            dofile(scripts..'/main.lua')
            assert(#warnings==1 and warnings[1]:find('Mod Hub is required',1,true))
            assert(not package.loaded['UEHelpers'] and not package.loaded['search_view'])
        """)

    def entry_vm(self):
        temp=TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        vm=LuaRuntime()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.globals().journalPath=(Path(temp.name)/"synthesis").as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        function readOnlyRoom()
            local scene={}
            return {reset=function() end,resolveOpen=function() return scene end,
                identity=function() return 'visible-widget' end,describe=function() return 'visible-widget' end,
                canAct=function() return false end,observe=function() return {stage='parents_and_child',details={}} end}
        end
        local j=require('resume_journal').open(journalPath)
        package.loaded.resume_journal={open=function() return j end}
        local r=require('goal_reserve').open(journalPath..'-locks')
        package.loaded.goal_reserve={open=function() return r end}
        local prefs=require('synthesis_settings')
        local store=prefs.open(journalPath..'-prefs')
        package.loaded.synthesis_settings={open=function() return store end,policy=prefs.policy}
        """)
        return vm

    def test_mating_option_binding_reuses_the_export_but_reads_live_values(self):
        self.entry_vm().execute(r"""
            local loads,reads=0,0
            local options={'11','10','01','00'}
            package.loadlib=function(path,entry)
                assert(path:match('synthesis_roster%.dll$') and entry=='synthesis_mating_options')
                loads=loads+1
                return function(...)
                    assert(select('#',...)==0)
                    reads=reads+1
                    if not options[reads] then return nil,'settings unavailable' end
                    return options[reads]
                end
            end
            local roster=require('roster')
            for _,value in ipairs(options) do assert(roster.matingOptions()==value) end
            local flags,why=roster.matingOptions()
            assert(not flags and why and loads==1 and reads==5)
        """)

    def hotkey_vm(self):
        from unittest.mock import patch

        import test_batch_review_entry
        import test_room_view

        # Reuse the offline paddock and preview, but let the shipped room
        # resolver handle both the native scene and the Hub's top-level widget.
        vm = self.entry_vm()
        vm.execute("package.loadlib=function() return nil end")
        with patch.object(EntryTest, "entry_vm", return_value=vm):
            test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("unload(); package.loaded.room_view=nil")
        test_room_view.RoomViewTests.install_room(vm)
        vm.execute("""
            keys={}; snapshots=0; journalReads=0; flagsRead=0; hubScans=0
            local journal=require('resume_journal').open()
            local inspect=journal.inspect
            function journal:inspect(...)
                journalReads=journalReads+1
                return inspect(self,...)
            end
            require('roster').matingOptions=function() flagsRead=flagsRead+1; return '11' end
            require('UEHelpers').GetPlayerController=function() return pc end
            localWorld.GetFullName=function() return 'Castle' end
            local lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
            local visit=lib.GetAllWidgetsOfClass
            local hub=widget('UserWidget')
            hub.IsVisible=function() return hubOpen==true end
            hub.WidgetTree={RootWidget=widget('CanvasPanel')}
            local node=hub.WidgetTree.RootWidget
            for _,name in ipairs({'SizeBox','Overlay','Border','VerticalBox','SizeBox','HorizontalBox','TextBlock'}) do
                local child=widget(name)
                node.GetChildAt=function() return child end
                node=child
            end
            node.GetText=function() return 'Mod Hub 1.1.0' end
            function lib:GetAllWidgetsOfClass(player,out,cl,top)
                if not top then return visit(self,player,out,cl,top) end
                hubScans=hubScans+1
                if hubOpen then out[1]=hub end
            end
            function pressWithoutAccess(key)
                local history,reads,flags,probes=journalReads,snapshots,flagsRead,hubScans
                local oldMeter,oldPanel=meter,ui
                keys[key]()
                assert(scans==0 and hubScans==probes,'unexpected widget scan on key '..key)
                assert(journalReads==history and snapshots==reads and flags==flagsRead,'unexpected data read on key '..key)
                assert((not meter or meter==oldMeter) and (not ui or (ui==oldPanel and ui.model.screen~='recovery')))
                assert(started==0 and backupGates==0)
            end
            dofile(scripts..'/main.lua')
        """)
        return vm

    def test_f6_reentry_reuses_only_verified_plan_after_map_transition(self):
        self.hotkey_vm().execute("""
            unload()
            -- Replace the fixed review rows with the actual search and index.
            package.loaded.pair_search=nil
            package.loaded.upgrade_plan=nil
            local db=require('catalog').load()
            db.maxPoints,db.evolutions,db.recipeGroups={},{},{}
            for id in pairs(db.skills) do db.maxPoints[id]=100 end
            local r=require('roster')
            local calls,offers,messages=0,0,{}
            function r.children(a,b) calls=calls+1; return {'p'} end
            function r.skills()
                offers=offers+1
                return {slots=1,skills={{id='hp1',points=0}}}
            end
            print=function(msg) messages[#messages+1]=msg end
            things.LevelMonsterMating={level}
            identifyPreview()
            dofile(scripts..'/main.lua')
            local function search(reason)
                local before=snapshots
                messages={}
                keys[6]()
                for i=1,24 do
                    tick()
                    if ui then break end
                end
                local log=table.concat(messages,' / ')
                assert(log:find('index='..reason,1,true),log..' '..tostring(text))
                assert(ui and ui.model.screen=='preview' and snapshots>before,log)
                assert(not ui.confirm and started==0 and backupGates==0)
            end
            search('cold')
            assert(calls==6 and offers>0)
            local firstOffers=offers
            keys[8]()
            search('hit')
            unload()
            assert(not ui)
            localWorld,pc=obj(),obj()
            pc.world,localWorld.instance=localWorld,gm
            localWorld.GetFullName=function() return 'New room' end
            search('travel-hit')
            assert(calls==6 and offers==firstOffers)
            unload()
            r.snapshot().monsters[1].level=51
            search('travel-roster')
            assert(calls==12 and offers>firstOffers)
        """)

    def test_cold_shortcuts_leave_field_hidden_room_and_invalid_controller_untouched(self):
        self.hotkey_vm().execute("""
            local function blocked()
                for _,key in ipairs({2,5,6}) do pressWithoutAccess(key) end
                assert(not ui)
            end
            blocked()
            things.LevelMonsterMating={level}
            w.hidden=true; blocked()
            w.hidden=false; w.open=false; blocked()
            w.open=true; pc.dead=true; blocked()
            pc=nil; blocked()
        """)

    def test_stale_preview_shortcuts_do_not_visit_history_materials_or_start_a_new_search(self):
        for change in ("w.hidden=true", "pc.world=obj(); pc.world.instance=obj()",
                       "pc.dead=true", "things.LevelMonsterMating={}; level._monster_mating=nil",
                       "level.dead=true; local new=obj(); new._monster_mating=obj(); "
                       "new._monster_mating._select_parent_and_child=owner; things.LevelMonsterMating={new}"):
            for key in (2, 5, 6):
                with self.subTest(change=change, key=key):
                    vm = self.hotkey_vm()
                    vm.execute("things.LevelMonsterMating={level}; keys[6](); retrieve()")
                    vm.execute(change)
                    vm.globals().pressWithoutAccess(key)

    def test_queued_shortcuts_revalidate_the_page_on_the_game_thread(self):
        self.hotkey_vm().execute("""
            things.LevelMonsterMating={level}
            keys[6](); retrieve()
            local queue={}
            ExecuteInGameThread=function(fn) queue[#queue+1]=fn end
            local n,history,flags,probes=snapshots,journalReads,flagsRead,hubScans
            keys[2](); keys[5](); keys[6]()
            assert(#queue==3)
            w.open=false
            for _,fn in ipairs(queue) do fn() end
            assert(scans==0 and hubScans==probes)
            assert(snapshots==n and journalReads==history and flagsRead==flags)
            assert((not ui or ui.model.screen=='preview') and started==0 and backupGates==0)
        """)

    def test_parent_shortcuts_respect_the_hub_and_reopen_after_it_closes(self):
        self.hotkey_vm().execute("""
            things.LevelMonsterMating={level}
            pressWithoutAccess(2)
            hubOpen=true
            keys[5](); keys[6]()
            assert(hubScans>0 and scans==0 and not ui and snapshots==0 and journalReads==0 and flagsRead==0)
            -- Simulate the Hub closing while keeping its widget in the viewport.
            hubOpen=false
            keys[5]()
            assert(ui and ui.model.screen=='recovery' and journalReads==1 and snapshots==1)
            keys[8](); keys[6](); retrieve()
            assert(ui.model.screen=='preview' and flagsRead>0 and scans==0)
            local n=snapshots
            keys[2]()
            assert(snapshots==n+1 and ui and ui.model.screen~='recovery' and started==0)
        """)

    def test_f8_cancels_background_search_after_parent_screen_detaches(self):
        self.hotkey_vm().execute("""
            things.LevelMonsterMating={level}
            local steps=0
            require('pair_search').step=function() steps=steps+1; return false end
            keys[6](); tick()
            assert(meter and steps==1)
            w.open=false
            keys[8]()
            assert(not meter and not ui)
            w.open=true
            tick(); tick()
            assert(steps==1 and scans==0 and started==0 and backupGates==0)
        """)

    def test_hub_probe_unwraps_temporary_widget_references_before_inspection(self):
        self.hotkey_vm().execute("""
            things.LevelMonsterMating={level}
            hubOpen=true
            local lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
            local original=lib.GetAllWidgetsOfClass
            local expired,late,read=false,false,0
            function lib:GetAllWidgetsOfClass(player,out,cl,top)
                local widgets={}
                original(self,player,widgets,cl,top)
                -- A later UFunction can invalidate the preceding out-array.
                local hud=widget('W_FieldHUD_C')
                hud.IsInViewport=function() expired=true; return true end
                out[1]={get=function() return hud end}
                out[2]={get=function()
                    read=read+1
                    if expired then late=true; error('expired out-parameter') end
                    return widgets[1]
                end}
            end
            keys[6]()
            assert(expired and not late and read==1 and scans==0)
            assert(not ui and not meter and snapshots==0 and flagsRead==0)
        """)

    def test_stick_gesture_requires_a_visible_root_and_yields_to_the_hub(self):
        self.hotkey_vm().execute("""
            local view=require('search_view')
            local starts,ms,mask=0,0,0
            view.startPad=function() starts=starts+1 end
            view.beginParentSession=function(r) assert(r==root) end
            package.loadlib=function(_,symbol)
                if symbol~='luaopen_synthesis_pad' then return nil end
                return function() return {poll=function()
                    return {foreground=true,connected=true,slot=0,ms=ms,mask=mask,
                        lt=0,rt=0,lx=0,ly=0,rx=0,ry=0}
                end} end
            end
            local function gesture()
                for _,value in ipairs({0,0x40,0}) do
                    mask=value
                    for _=1,(value==0x40 and 64 or 8) do ms=ms+16; tick() end
                end
            end
            things[w.name]={w}; gesture()
            things.LevelMonsterMating={level}; w.hidden=true; gesture()
            assert(scans==0 and hubScans==0 and starts==0 and snapshots==0)
            w.hidden=false; hubOpen=true; gesture()
            assert(hubScans>0 and starts==0 and snapshots==0)
            hubOpen=false; gesture()
            assert(starts>0 and ui and ui.model.screen=='preview' and scans==0)
            assert(started==0 and backupGates==0)
        """)

    def test_one_eligible_parent_can_read_talent_reserves_without_starting_a_target(self):
        vm=self.entry_vm()
        vm.execute("""
        Key={F2=2,F5=5,F6=6,F7=7,F8=8,F9=9,F10=10,F11=11,HOME=36,END=35,INS=45,PAGE_UP=33,PAGE_DOWN=34}
        local keys={}
        RegisterKeyBind=function(k,fn) keys[k]=fn end
        ExecuteInGameThread=function(fn) fn() end
        RegisterLoadMapPreHook=function() end
        LoopInGameThreadWithDelay=function(_,fn) tick=fn end
        print=function() end
        local world={GetFullName=function() return 'Castle' end}
        local pc={IsValid=function() return true end,GetWorld=function() return world end}
        package.loaded['modhub.client']={register=function() end,onApply=function(f) f({search=true,language=language or 'zh-Hans'},true) end,tick=function() end}
        package.loaded.UEHelpers={GetPlayerController=function() return pc end}
        package.loaded.search_view={close=function() end,show=function(_,p) screen=p[1] end,next=function() end}
        package.loaded.room_view=readOnlyRoom()
        local raw={registered={},monsters={{id='a',kind='dragon',level=50,plus=0,protected=false,unspent=12,nickname='A',
            skills={{id='hp3',points=30},{id='fixed',points=0}}}}}
        local db={skills={hp3={name='HP3'},hp4={name='HP4'}},species={dragon={name='龙'}},
            counts={kinds=1,skills=2,skillPoints=2}}
        package.loaded.catalog={load=function() return db end}
        local idx={terminal={hp4=true},caps={hp3=100,hp4=200},upgradeable={hp3=true},
            recipes={nextSkills={hp3={'hp4'}},special={}},allocation=function() end,plan=function() end}
        package.loaded.upgrade_plan={new=function() return idx end}
        package.loaded.roster={matingOptions=function() return '11' end,snapshot=function() return raw end,
            skills=function() error('unexpected pairing') end,children=function() error('unexpected pairing') end}
        dofile(scripts..'/main.lua')
        keys[6](); assert(screen:find('符合条件 1',1,true),screen)
        keys[5](); assert(screen:find('没有未完成',1,true),screen)
        keys[8](); keys[6](); keys[36]()
        local summary=screen
        assert(summary:find('技能预留',1,true) and summary:find('HP4   0 /',1,true),summary)
        assert(summary:find('HP3   1 /',1,true) and not summary:find('目标持有',1,true),summary)
        keys[34](); keys[45](); keys[35](); keys[9]()
        assert(screen==summary,screen)
        keys[6](); tick()
        assert(screen:find('符合条件 1',1,true),screen)
        assert(keys[11]==nil and keys[10]==nil)
        keys[2](); assert(screen:find('已锁亲本',1,true),screen)
        keys[8]()
        """)

    def test_one_pair_requires_clear_room_and_review_before_committing_the_preview(self):
        vm=self.entry_vm()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local binds={}
        Key={F6=6,F7=7,F8=8,F9=9,F10=10}
        RegisterKeyBind=function(k,fn) binds[k]=fn end
        ExecuteInGameThread=function(fn) fn() end
        RegisterLoadMapPreHook=function() end
        LoopInGameThreadWithDelay=function(_,fn) tick=fn end
        print=function() end
        local root={IsValid=function() return true end}
        local scene={_monster_mating=root}
        local world={GetFullName=function() return 'room' end,GetAddress=function() return 101 end}
        local pc={IsValid=root.IsValid,GetWorld=function() return world end}
        local selected=true
        package.loaded['modhub.client']={register=function() end,onApply=function(f) f({search=true,language=language or 'zh-Hans'},true) end,tick=function() end}
        package.loaded.UEHelpers={GetPlayerController=function() return pc end}
        package.loaded.room_view={resolveOpen=function() return scene end,resolve=function() return scene end,reset=function() end,describe=function() return 'room' end,
            identity=function() return 'room' end,canAct=function() return true end,
            observe=function() return {stage='parents_and_child',details={}} end}
        package.loaded.mating_controller={current=function()
            return {screen='parents_and_child',ready=true,parentA=selected and 'a' or nil}
        end}
        package.loaded.search_view={close=function() end,show=function(_,pages) text=pages[1] end,next=function() end}
        local db={species={m={name='怪物'}},skills={g={name='毕业'},a={name='路线甲'},b={name='路线乙'}},
            ranks={},counts={kinds=1,skills=3,skillPoints=3},maxPoints={}}
        package.loaded.catalog={load=function() return db end}
        package.loaded.upgrade_plan={new=function() return {upgradeable={}} end}
        local function mon(id) return {kind='m',nickname='',plus=0,level=10,id=id,skills={{id='a'},{id='b'}}} end
        local a,b=mon('a'),mon('b')
        local raw={monsters={a,b},registered={}}
        package.loaded.roster={matingOptions=function() return '11' end,snapshot=function() return raw end}
        local common={a='a',b='b',name='怪物',rank=1,species='m',skillPoints={0}}
        local row=setmetatable({skills={'a'}},{__index=common})
        local state={rankUpKnown=true,total=1,checked=1,queryCalls=1,eligible={a,b},db=db,raw=raw,byId={a=a,b=b},inherited={}}
        local scans,started=0,0
        package.loaded.pair_search={prepare=function(_,policy) return {eligible={a,b},protectedTwoPlusZero=0,policy=policy} end,
            begin=function() scans=scans+1; return state end,step=function() return true,{row} end,firstOnly=function() error('unexpected solo calculation') end}
        package.loaded.batch={fingerprint=require("batch").fingerprint,prepare=function(rows) assert(#rows==1 and rows[1]==row); return {rows=rows} end}
        package.loaded.batch_driver={start=function() started=started+1; return {} end}
        dofile(scripts..'/main.lua')
        binds[6](); tick()
        assert(text:find('查看配对',1,true))
        binds[6](); binds[9](); assert(text:find('空白选亲页',1,true) and selected and started==0)
        selected=false
        binds[6](); assert(text:find('路线甲',1,true))
        selected=true
        binds[9](); assert(text:find('取消选择，再按 F6 搜索',1,true) and selected and started==0)
        binds[8](); assert(selected and started==0)
        selected=false
        binds[6](); tick()
        assert(binds[10]==nil and not text:find('F10',1,true))
        binds[13](); assert(started==0)
        binds[9](); assert(text:find('Enter',1,true) and started==0,text)
        binds[8](); binds[13]()
        assert(text:find('路线甲',1,true) and started==0)
        binds[9](); binds[13]()
        assert(started==1 and scans==2)
        """)

    def test_f9_commits_only_the_checked_pair_through_normal_screens(self):
        self._finish_f9('text')

    def test_finished_batch_returns_to_f6_only_after_the_new_parent_page_is_ready(self):
        for action in ('menu', 'expired'):
            with self.subTest(action=action):
                self._finish_f9(action)

    def test_dismissing_or_leaving_the_birth_notice_cancels_the_return(self):
        for action in ('dismiss','world'):
            with self.subTest(action=action):
                self._finish_f9(action)

    def _finish_f9(self, case):
        vm=self.entry_vm()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.globals().completion=case
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local binds={}
        Key={F6=6,F7=7,F8=8,F9=9,F10=10}
        RegisterKeyBind=function(k,f) binds[k]=f end
        ExecuteInGameThread=function(f) f() end
        RegisterLoadMapPreHook=function(f) end
        LoopInGameThreadWithDelay=function(delay,f) tick=f end
        local logs={}
        Key.INS=45; Key.PAGE_DOWN=34
        local backup=require('batch_backup')
        local records={}
        package.loaded.batch_backup={journal=function(journal,db)
            return backup.journal(journal,db,function(request)
                records[#records+1]=request
                return 'mock-id'
            end)
        end}
        print=function(line) logs[#logs+1]=line end
        local root={IsValid=function() return true end}
        local scene={_monster_mating=root}
        local stage='parents_and_child'
        local gameCode='zh-Hans'
        local seconds=os.time()
        os.time=function() return seconds end
        package.loaded.game_language={current=function() return gameCode end,ready=function() return true end}
        local saved,apply,dirty='auto',nil,false
        local function sendLanguage()
            dirty=false
            apply({language=saved},true)
        end
        package.loaded['modhub.client']={
            register=function(schema)
                local option=schema.options[1]
                if not option.names[saved] then saved=option.default; dirty=true end
            end,
            onApply=function(f) apply=f; sendLanguage() end,
            tick=function() if dirty then sendLanguage() end end,
            connected=function() return true end,
            get=function(id) if id=='language' then return saved end end}
        package.loaded['UEHelpers']={GetPlayerController=function() return {IsValid=root.IsValid,
            GetWorld=function() return {GetFullName=function() return 'Castle' end,GetAddress=function() return 100 end} end} end}
        package.loaded['room_view']={resolveOpen=function() return scene end,resolve=function() return scene end,reset=function() end,describe=function() return 'local' end,
            identity=function() return 'local' end,canAct=function() return true end,observe=function() return {stage=stage,details={}} end}
        package.loaded['search_view']={close=function() end,show=function(pc,pages) text=pages[1] end,next=function() end}
        local db={species={p={name='P',rank='G'},s={name='S',rank='X'}},
            skills={a={name='A'},b={name='B'}},ranks={G=true,X=true},counts={kinds=2,skills=2,skillPoints=2}}
        package.loaded['catalog']={load=function() return db end}
        package.loaded['upgrade_plan']={new=function() return {upgradeable={a=true}} end}
        local function m(id,k)
            return {id=id,kind=k,nickname='',skills={{id='a',points=12},{id='b',points=10}},
                    level=50,plus=0,protected=false,unspent=0}
        end
        local trained=m('9','p')
        trained.plus=51
        local raw={monsters={m('1','p'),m('2','p'),m('3','p'),m('4','p'),trained},registered={p=true}}
        local snap=function() return raw end
        local count,birthTicks,queries,checked=0,0,0,{}
        package.loaded['roster']={matingOptions=function() return '11' end,snapshot=snap,children=function() error('queried a single pair') end,
            childrenBatch=function(pairs)
                queries=queries+1
                local results={}
                for i,ids in ipairs(pairs) do
                    assert(ids[1]~='9' and ids[2]~='9' and ids[1]~=ids[2])
                    local key=ids[1]..','..ids[2]
                    assert(not checked[key])
                    checked[key]=true
                    results[i]={'p','s'}
                end
                return results
            end,
            skills=function() return {slots=3,skills={{id='a',points=12},{id='b',points=10}}} end}
        package.loaded['mating_controller']={snapshot=snap,current=function() return {ready=true,screen=stage} end,
            parents=function(_,r) stage='skills'; return 'child_submitted' end,
            skills=function(_,r) stage='final_confirm'; return 'skills_selected' end,
            confirm=function(_,r)
                count=count+1
                for i=#raw.monsters,1,-1 do
                    local id=raw.monsters[i].id
                    if id==r.a or id==r.b then table.remove(raw.monsters,i) end
                end
                raw.monsters[#raw.monsters+1]=m('5',r.species)
                raw.registered.s=true
                stage='no_screen'
                return true,nil,'5'
            end,
            postBirth=function(_,r,id,more)
                assert(id=='5' and more==(completion~='text') and r.species=='s')
                assert(require('synth_locale').current()=='zh-Hans','Language changed in a running batch')
                birthTicks=birthTicks+1
                if birthTicks==1 then return 'wait' end
                if birthTicks==2 then return 'cinematic_skipped' end
                if birthTicks==3 then return 'named_ranch' end
                stage=more and 'parents_and_child' or 'outside'
                return 'birth_finished'
            end}
        dofile(scripts..'/main.lua')
        binds[6]()
        assert(queries==0 and text:find('符合条件 4 只',1,true),text)
        binds[6]()
        for i=1,30 do tick() end
        assert(not text:find('查看配对',1,true) and count==0,text)
        local seen=0
        for _ in pairs(checked) do seen=seen+1 end
        assert(seen==6 and queries<6)
        assert(text:find('2 对',1,true) and text:find('F9',1,true) and count==0,text)
        assert(not binds[10] and not text:find('F10',1,true))
        binds[34](); binds[45]()
        assert(text:find('1 / 2 对',1,true) and count==0,text)
        binds[9]()
        assert(text:find('Enter',1,true) and #records==0 and count==0,text)
        local panel,dispatch,opened,foreground,covered=nil,nil,0,false,false
        local ui=package.loaded.search_view
        if completion~='text' then
            ui.canAutoOpen=function() return foreground end
            ui.panel=function(owner,model,callback)
                assert(stage=='parents_and_child' and foreground and not covered)
                panel,dispatch,opened=model,callback,opened+1
                return true
            end
            package.loaded.room_view.hubVisible=function() return covered end
        end
        binds[13]()
        assert(records[1]:find('pairs\\t1\\n',1,true) and records[2]=='publish\\nmock-id')
        gameCode='de'
        if completion=='text' then
            -- Manual wins over the pending game change, even though a batch
            -- must finish in the old language and must never be replayed.
            saved='fr'; sendLanguage()
        elseif completion=='menu' then
            saved='ja'; sendLanguage()
            saved='auto'; sendLanguage()
        end
        for i=1,180 do
            if i%30==1 then seconds=seconds+1 end
            tick()
        end
        assert(count==1 and birthTicks==4 and #raw.monsters==4 and trained.plus==51,text)
        local expected=completion=='text' and 'fr' or 'de'
        local summary=expected=='fr' and 'Paires terminées : 1' or '1 Paarungen abgeschlossen'
        assert(text:find(summary,1,true),text)
        assert(require('synth_locale').current()==expected,'Language was not applied after verified completion')
        local report=table.concat(logs)
        assert(report:find('cinematic_skipped',1,true))
        assert(report:find('birth verified 1/1 child=S skills=A(12) / B(10) destination=ranch',1,true))
        if completion=='text' then return end
        assert(opened==0)
        if completion=='dismiss' then binds[8]()
        elseif completion=='expired' then seconds=seconds+15
        elseif completion=='world' then
            package.loaded.UEHelpers.GetPlayerController=function()
                return {IsValid=root.IsValid,GetWorld=function() return {GetAddress=function() return 200 end} end}
            end
        end
        local checkedQueries=queries
        local function frames() for i=1,24 do tick() end end
        foreground,covered=true,true
        frames()
        assert(opened==0)
        covered,stage=false,'no_screen'
        frames()
        assert(opened==0)
        local held=true
        stage='parents_and_child'
        package.loaded.mating_controller.current=function()
            return {ready=true,screen=stage,parentA=held}
        end
        frames()
        assert(opened==0 and queries==checkedQueries)
        -- Queries are unique within a scan. After birth the two unselected
        -- parents must be reconsidered alongside the new eligible child.
        checked={}
        held=false
        frames()
        if completion=='dismiss' or completion=='world' then assert(opened==0 and queries==checkedQueries);return end
        assert(opened==1 and panel.screen=='preview',table.concat(logs))
        local lastBatch=panel.metrics[1].report.sections[1]
        assert(lastBatch.text:find(summary,1,true))
        assert(#panel.tabs==5 and panel.tabs[2].id=='settings')
        local available={}
        for _,m in ipairs(raw.monsters) do if m~=trained then available[m.id]=true end end
        local pairsChecked=0
        for key in pairs(checked) do
            local a,b=key:match('^(%d+),(%d+)$')
            assert(available[a] and available[b] and not checked[b..','..a])
            pairsChecked=pairsChecked+1
        end
        assert(available['5'] and pairsChecked==3 and queries>checkedQueries)
        local afterRefresh=queries
        binds[13]();frames()
        assert(count==1 and queries==afterRefresh and opened==1)
        dispatch('settings')
        assert(panel.screen=='settings' and panel.saveRules)
        """)

    def test_visible_synthesis_widget_without_actor_keeps_distinct_ids_and_only_previews(self):
        vm = self.entry_vm()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local keys={}
        Key={F6=6,F7=7,F8=8,F9=9,F10=10}
        RegisterKeyBind=function(k,f) keys[k]=f end
        ExecuteInGameThread=function(f) f() end
        RegisterLoadMapPreHook=function(f) mapChange=f end
        LoopInGameThreadWithDelay=function(delay,f) tick=f end
        print=function(s) logs=(logs or '')..s end
        package.loaded['modhub.client']={register=function() end,onApply=function(f) f({search=true,language=language or 'zh-Hans'},true) end,tick=function() end}
        package.loaded['UEHelpers']={GetPlayerController=function() return {
            IsValid=function() return true end,GetWorld=function() return {GetFullName=function() return 'Castle' end} end
        } end}
        package.loaded['room_view']=readOnlyRoom()
        package.loaded['mating_controller']={confirm=function() error("unauthorized transaction") end}
        package.loaded['search_view']={close=function() content=nil end,show=function(pc,pages) content=pages end,next=function() end}
        local tree={name='剑术',evolution='',a={},b={}}
        package.loaded['catalog']={load=function() return {
            species={p={name='史莱姆',rank='G'},s={name='新子代',rank='Ｓ'},x={name='已收集',rank='S'}},
            skills={a=tree,b=tree,c=tree},ranks={G=true,S=true},counts={kinds=3,skills=3,skillPoints=3}
        } end}
        package.loaded['upgrade_plan']={new=function() return {upgradeable={a=true}} end}
        local function m(id,level,protected)
            return {id=id,kind='p',nickname='同名',skills={{id='a',points=3},{id='b',points=8}},
                    level=level,plus=0,protected=protected,unspent=0}
        end
        local ranch={monsters={m('1',30,false),m('2',67,false),m('3',29,false),m('4',30,true)},registered={x=true}}
        ranch.monsters[1].skills={{id='a',points=6}}
        ranch.monsters[2].skills={{id='a',points=0},{id='b',points=16},{id='c',points=0}}
        package.loaded['roster']={matingOptions=function() return '11' end,snapshot=function() return ranch end,
            children=function(a,b) assert(a=='1' and b=='2'); return {'p','x','s'} end,
            skills=function(a,b,kind) assert(kind=='s'); return {slots=3,skills={{id='b',points=8},{id='a',points=3}}} end}
        dofile(scripts..'/main.lua')
        -- Advance the scan clock deterministically so the planner may yield across frames.
        local scanTime=0
        os.clock=function() scanTime=scanTime+0.001; return scanTime end
        local function searchAndOpen()
            keys[6]()
            for frame=1,100 do
                tick()
                if content and content[1]:find('查看配对',1,true) then
                    keys[6]()
                    return
                end
            end
            error('Search did not reach its result prompt')
        end
        -- The last copy of c (Swordplay) is missing from the first preview.
        searchAndOpen()
        assert(content[1]:find('0 / 0 对',1,true) and content[1]:find('暂缓 1 对',1,true),content[1])
        keys[8](); assert(content==nil)
        package.loaded.roster.skills=function(a,b,kind)
            assert(kind=='s')
            return {slots=3,skills={{id='b',points=8},{id='a',points=3},{id='c',points=0}}}
        end
        searchAndOpen()
        assert(content[1]:find('新子代',1,true) and content[1]:find('新图鉴',1,true),content[1])
        assert(content[1]:find('30级',1,true) and content[1]:find('67级',1,true))
        assert(content[1]:find('个体编号 1',1,true) and content[1]:find('个体编号 2',1,true))
        assert(logs:find('one/two/three=1/0/1',1,true))
        keys[9](); assert(keys[10]==nil); assert(#ranch.monsters==4)
        keys[8](); assert(content==nil)
        local shown,act
        package.loaded.search_view.panel=function(_,model,fn) shown,act=model,fn; return true end
        searchAndOpen(); assert(shown.screen=='preview' and shown.filters[1].active)
        local initial=shown.metrics[2].value
        act('filter_graduates')
        assert(shown.filters[3].active and shown.metrics[2].value=='0 / 1')
        act('settings'); assert(shown.tabs[2].active)
        keys[7](); assert(shown.screen=='settings')
        act('tabPreview'); assert(shown.filters[3].active)
        act('filter_all'); assert(shown.filters[1].active and shown.metrics[2].value==initial)
        act('filter_upgrades'); assert(shown.filters[2].active)
        assert(#ranch.monsters==4)
        """)

    def test_fewer_than_two_eligible_parents_skips_all_recipe_setup(self):
        self.check_small_roster("zh-Hans", "已筛选 3 只，符合条件 1 只", "设置")

    def test_english_setting_uses_english_hub_options_and_f6_empty_state(self):
        self.check_small_roster("en", "Screened 3 monsters. 1 eligible.", "Settings")

    def check_small_roster(self, language, expected, expected_tab):
        vm=self.entry_vm()
        vm.globals().scripts=SYNTH_SCRIPTS.as_posix()
        vm.globals().language=language
        vm.execute("""
        package.path=scripts..'/?.lua;'..package.path
        local keys={}
        Key={F6=6,F7=7,F8=8,F9=9,F10=10}
        RegisterKeyBind=function(k,f) keys[k]=f end
        ExecuteInGameThread=function(f) f() end
        RegisterLoadMapPreHook=function() end
        LoopInGameThreadWithDelay=function() end
        print=function() end
        package.loaded['modhub.client']={register=function(s) hubTab=s.options[1].tab end,
            onApply=function(f) f({search=true,language=language or 'zh-Hans'},true) end,tick=function() end}
        package.loaded['UEHelpers']={GetPlayerController=function() return {IsValid=function() return true end} end}
        package.loaded['room_view']=readOnlyRoom()
        package.loaded['search_view']={close=function() end,show=function(_,p) text=p[1] end,next=function() end}
        package.loaded['catalog']={load=function() error('unexpected catalog load') end}
        local function m(id,level,plus)
            return {id=id,level=level,plus=plus,kind='p',nickname='',protected=false,
                skills={{id='a',points=0},{id='b',points=0}}}
        end
        package.loaded['roster']={matingOptions=function() return '11' end,
            snapshot=function() return {monsters={m('1',30,50),m('2',99,51),m('3',29,0)},registered={}} end,
            childrenBatch=function() error('unexpected recipe query') end}
        package.loaded['mating_controller']={}
        dofile(scripts..'/main.lua')
        keys[6]()
        """)
        self.assertIn(expected, vm.globals().text)
        self.assertIn("30", vm.globals().text)
        self.assertIn("+50", vm.globals().text)
        self.assertEqual(expected_tab, vm.globals().hubTab)


if __name__ == "__main__":
    unittest.main()
