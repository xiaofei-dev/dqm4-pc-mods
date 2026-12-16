"""Run the shipped main loop and pad state machine against the offline batch fixture."""
import unittest
from unittest.mock import patch

import test_batch_review_entry
import test_entry


class PadEntryTests(unittest.TestCase):
    def setUp(self):
        # Reuse the real preview, selection, preflight, backup and journal stubs.
        # Never load a game DLL in the standalone Lua runtime, even at startup.
        vm = self.vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("package.loadlib=function() return nil end")
        with patch.object(test_entry.EntryTest, "entry_vm", return_value=vm):
            test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute(r"""
            -- End the fixture's initial F6 session. Register a fresh main loop
            -- so the Mod Hub preference and controller are present on first use.
            unload()
            keys={}; snapshots=0; starts=0; resets=0; events={}; polls=0
            ms=0; mask=0; slot=0; foreground=true
            L3,A,B,Menu=0x40,0x1000,0x2000,0x10
            package.loadlib=function(path,symbol)
                if symbol~='luaopen_synthesis_pad' then return nil end
                return function() return {poll=function()
                    polls=polls+1
                    return {foreground=foreground,connected=true,slot=slot,ms=ms,
                        mask=mask,lt=0,rt=0,lx=0,ly=0,rx=0,ry=0}
                end} end
            end
            local hub=require('modhub.client')
            hub.register=function(m)
                for _,v in ipairs(m.options) do
                    if v.label==require('pad_copy').setting() then padOption=v end
                end
            end
            function configure(on,search,active)
                local settings={search=search~=false,language='zh-Hans'}
                settings[assert(padOption,'missing gamepad option').id]=on
                apply(settings,active~=false)
            end
            hub.onApply=function(f) apply=f; configure(true) end
            local room=require('room_view')
            local resolve=room.resolveOpen
            room.resolveOpen=function(...)
                local result=resolve(...)
                if result and noRoot then return {} end
                return result
            end
            room.observe=function() return {stage=stage or 'parents_and_child',details={}} end
            room.canAct=function() return not readOnly end
            state={ready=true,screen='parents_and_child'}
            require('mating_controller').current=function()
                if broken then error('unavailable snapshot') end
                return state
            end
            local view=require('search_view')
            view.beginParentSession=function(root) assert(root and root:IsValid()) end
            view.startPad=function() starts=starts+1 end
            view.resetPad=function() resets=resets+1 end
            view.padOwner=function()
                if not obscured and ui then return replacement or ui end
            end
            view.handlePad=function(event,pad)
                events[#events+1]=event
                if event=='review' and not ui.confirm then view.reviewBatch() end
                if event=='back' then
                    if ui.confirm then return view.backFromConfirmation() end
                    return false
                end
                return true
            end
            -- No native action can be sent. Leave the real batch in progress
            -- until the main loop handles a stop or a simulated birth check.
            require('batch_driver').tick=function(run)
                observed=run
                if submitted then run.job.state='waiting' end
                return 'wait_final'
            end
            function frame(value,n)
                mask=value or 0
                for i=1,n or 1 do ms=ms+16; tick() end
            end
            function gesture(key)
                frame(0,8); frame(key,key==L3 and 64 or 6); frame(0,8)
            end
            function startAndRetrieve()
                gesture(L3)
                assert(ui and ui.model.screen=='preview' and not ui.confirm)
            end
            function openPreview()
                startAndRetrieve()
                assert(starts==2 and ui and ui.model.screen=='preview','pad did not open preview')
                assert(started==0 and backupGates==0)
            end
            dofile(scripts..'/main.lua')
        """)

    def test_l3_and_review_accept_use_the_same_live_mating_check_as_f6(self):
        self.vm.execute("""
            local roster,view=require('roster'),require('search_view')
            local flags='01'
            roster.matingOptions=function() return flags end
            gesture(L3)
            assert(not ui and snapshots==0 and text:find('配种后的命名',1,true),text)
            flags='11'
            startAndRetrieve()
            gesture(Menu)
            assert(ui.confirm and started==0)
            local previous=view.handlePad
            view.handlePad=function(event,pad)
                if event=='accept' and ui.confirm then P.confirm(ui,true); return true end
                return previous(event,pad)
            end
            flags=nil
            gesture(A)
            assert(not ui and text:find('无法读取游戏的配种设置',1,true),text)
            assert(started==0 and backupGates==0 and #backupCalls==0)
        """)

    def test_switch_and_hub_disable_cancel_held_gestures_without_disabling_keyboard(self):
        self.vm.execute("""
            assert(padOption.id=='gamepad' and padOption.kind=='bool' and padOption.default==true)
            configure(false); gesture(L3)
            assert(not ui and snapshots==0 and starts==0)
            keys[6](); frame()
            assert(ui and ui.model.screen=='preview')
            gesture(Menu); assert(not ui.confirm and #events==0)
            keys[8](); assert(not ui)
            local baseline=snapshots
            configure(true,true,false); gesture(L3)
            assert(not ui and snapshots==baseline and starts==0)
            configure(true); frame(0,6); frame(L3,6)
            configure(false); frame(L3,6); configure(true); frame(0,6)
            assert(not ui and snapshots==baseline)
            openPreview()
            frame(A,6); configure(false); configure(true); frame(0,6)
            assert(#events==0 and started==0 and resets>0)
        """)

    def test_open_only_with_empty_ready_standard_selection_and_verified_native_root(self):
        self.vm.execute("""
            local function blocked()
                gesture(L3)
                assert(not ui and snapshots==0 and starts==0 and started==0)
            end
            outside=true; blocked(); outside=nil
            for _,s in ipairs({'outside','unconfirmed','skills','search_parents','final_confirm'}) do
                stage=s; blocked()
            end
            stage=nil
            noRoot=true; blocked(); noRoot=nil
            readOnly=true; blocked(); readOnly=nil
            broken=true; blocked(); broken=nil
            state.ready=false; blocked(); state.ready=true
            state.screen='skills'; blocked(); state.screen='parents_and_child'
            for _,key in ipairs({'parentA','parentB','child'}) do
                state[key]='a'; blocked(); state[key]=nil
            end
            openPreview()
        """)

    def test_one_frame_interruption_anywhere_in_the_open_gesture(self):
        self.vm.execute("""
            local room=require('room_view')
            room.hubVisible=function() return hubOpen end
            local faults={
                function(v) hubOpen=v end,
                function(v) outside=v end,
                function(v) stage=v and 'skills' or nil end,
                function(v) state.parentA=v and 'a' or nil end,
                function(v) state.ready=not v end,
                function(v) broken=v end,
            }
            for _,dt in ipairs({8,17,37,109}) do
                for _,fault in ipairs(faults) do
                    local threshold=math.ceil(1000/dt)+1
                    for _,gap in ipairs({1,math.floor(threshold/2),threshold-1,threshold}) do
                        frame(0,4)
                        for i=1,threshold do
                            fault(i==gap)
                            ms=ms+dt-16
                            frame(L3)
                        end
                        fault(false)
                        frame(0,3)
                        assert(not ui and starts==0 and snapshots==0 and backupGates==0)
                    end
                end
            end
            openPreview()
        """)

    def test_rebuilt_parent_widget_cancels_open_and_held_accept(self):
        self.vm.execute("""
            local room=require('room_view')
            local generation=1
            room.identity=function(_,page) return page and 'page'..generation or 'room' end
            frame(0,8); frame(L3,62); generation=2; frame(L3,8); frame(0,8)
            assert(starts==0 and snapshots==0)
            openPreview()
            gesture(Menu)
            assert(ui.confirm and #events==1)
            frame(A,2); generation=3; frame(0,8)
            assert(ui.confirm and #events==1 and backupGates==0 and started==0)
            frame(A,2); stage='skills'; frame(A); stage=nil; frame(0,8)
            assert(#events==1 and backupGates==0 and started==0)
            gesture(B); assert(ui and not ui.confirm and #events==2)
        """)

    def test_hub_blocks_keyboard_and_pad_without_leaking_a_held_confirmation(self):
        self.vm.execute("""
            local room,view=require('room_view'),require('search_view')
            local visible,covered,scans=true,false,0
            local pc=require('UEHelpers').GetPlayerController()
            pc.IsMoveInputIgnored=function() return true end
            pc.bShowMouseCursor=true
            room.hubVisible=function(owner,discover)
                assert(owner==pc)
                if discover then scans=scans+1 end
                return visible
            end
            view.hasModal=function() return ui~=nil end
            view.modalLostFocus=function() return visible end
            view.coverForHub=function(value) covered=value; view.resetPad(); return true end
            frame(0,200)
            assert(scans==0)
            keys[5](); keys[6](); gesture(L3)
            assert(not ui and snapshots==0 and starts==0)
            visible=false
            openPreview()
            gesture(Menu)
            assert(ui.confirm)
            local before=scans
            frame(0,180)
            assert(scans==before,'idle preview rescanned the viewport')
            frame(A,4); visible=true; frame(A,12)
            assert(covered and started==0 and #events==1)
            keys[6](); keys[9](); keys[13](); gesture(A); gesture(B)
            assert(covered and ui.confirm and started==0 and #events==1)
            frame(A,4); visible=false; frame(A,18); frame(0,8)
            assert(not covered and ui.confirm and #events==1 and backupGates==0)
            gesture(B); assert(ui and not ui.confirm and #events==2)
            gesture(B); assert(not ui and started==0 and #backupCalls==0)
        """)

    def test_nonmodal_report_expires_without_swallowing_back_or_closing_a_new_preview(self):
        self.vm.execute("""
            local now=100
            os.time=function() return now end
            local function report()
                startAndRetrieve()
                failBackup=true
                keys[9](); P.confirm(ui,true); frame(0,16)
                assert(text:find('F8') and started==0)
            end
            report()
            local before=#events
            gesture(B); assert(text:find('F8') and #events==before)
            now=111; frame(); assert(text:find('F8'))
            now=112; frame(); assert(text=='' and started==0)
            report()
            keys[8](); assert(text=='')
            report()
            startAndRetrieve()
            now=170; frame()
            assert(ui and ui.model.screen=='preview' and started==0)
        """)

    def test_menu_requests_review_only_and_unconsumed_back_dismisses_the_panel(self):
        self.vm.execute("""
            openPreview()
            frame(Menu,10); assert(not ui.confirm)
            frame(0,8); assert(ui.confirm and started==0 and backupGates==0)
            gesture(Menu); assert(ui.confirm and started==0 and backupGates==0)
            gesture(B); assert(ui and not ui.confirm and started==0)
            gesture(B); assert(not ui and started==0 and #backupCalls==0)
        """)

    def test_focus_device_and_panel_replacement_cancel_pending_release_events(self):
        self.vm.execute("""
            openPreview()
            local before=resets
            frame(A,4); obscured=true; frame(A,3); obscured=false; frame(0,8)
            assert(resets>before and #events==0)
            frame(Menu,5); replacement={}; frame(0,6)
            assert(not ui.confirm and #events==0)
            frame(B,5); slot=1; frame(0,6)
            assert(ui and #events==0)
            frame(A,5); foreground=false; frame(0,4)
            foreground=true; frame(0,30)
            assert(#events==0 and started==0)
            gesture(Menu)
            assert(ui.confirm and #events==1 and events[1]=='review' and backupGates==0)
        """)

    def test_held_direction_survives_its_own_list_redraw_only(self):
        self.vm.execute("""
            openPreview()
            local screenState,widget={},{}
            local function rendered(screen,index,state)
                return {state=state or screenState,widget=widget,padActive=true,
                    nav={screen=screen,focus={listItem=true,padCol=1,padRow={key='row:'..index}}}}
            end
            replacement=rendered('preview',1)
            local moves,accepts=0,0
            require('search_view').handlePad=function(event)
                if event=='down' then
                    moves=moves+1
                    local dest=rendered('preview',moves+1)
                    replacement.nav.focus=dest.nav.focus
                    replacement=dest
                elseif event=='accept' then accepts=accepts+1 end
                return true
            end
            frame(0,8); frame(2,35)
            assert(moves>=3,'held D-pad stopped after selecting and redrawing the first row')
            local before=moves
            replacement=rendered('review',1,{})
            frame(2,35); frame(0,8)
            assert(moves==before and accepts==0 and started==0,'hold crossed into review')
            frame(A,4); replacement=rendered('review',1,replacement.state)
            frame(0,8); assert(accepts==0,'A release crossed a redraw')
            gesture(A); assert(accepts==1 and started==0)
            frame(2,1); before=moves
            slot=2; frame(2,35); frame(0,8); assert(moves==before,'hold crossed a slot change')
            frame(2,1); assert(moves==before+1)
        """)

    def test_pad_handler_failure_does_not_close_keyboard_or_start_a_batch(self):
        self.vm.execute("""
            openPreview()
            require('search_view').handlePad=function() error('fixture input failure') end
            gesture(Menu)
            assert(ui and not ui.confirm and started==0 and backupGates==0)
            keys[9](); assert(ui.confirm and started==0)
            keys[8](); assert(ui and not ui.confirm and #backupCalls==0)
        """)

    def test_run_ignores_navigation_and_only_back_release_stops_remaining_pairs(self):
        self.vm.execute(r"""
            openPreview()
            keys[9](); P.confirm(ui,true)
            assert(started==1 and #backupCalls==2)
            local previous=#events
            for _,key in ipairs({A,Menu,1,L3,0x100,0x4000,B|A}) do gesture(key) end
            assert(observed and #events==previous and started==1 and #backupCalls==2)
            frame(B,8); assert(#backupCalls==2)
            frame(0,8)
            assert(#backupCalls==3 and backupCalls[3]:find('end\tcancelled\t',1,true))
        """)

    def test_stop_after_submission_defers_cleanup_until_birth_is_verified(self):
        self.vm.execute("""
            openPreview()
            submitted=true
            keys[9](); P.confirm(ui,true); frame(0,16)
            assert(observed and observed.job.state=='waiting' and not observed.stopAfter)
            gesture(B)
            assert(observed.stopAfter and started==1 and #backupCalls==2)
        """)


    def test_native_b_and_held_l3_cannot_act_on_an_automatic_preview(self):
        self.vm.execute("""
            local search=require('pair_search')
            local step=search.step
            search.step=function() return false end
            frame(0,8); frame(L3,62); frame(0,8)
            assert(not ui and not meter and starts==0)
            frame(L3,64)
            assert(not ui and meter)
            frame(L3,90); frame(0,8)
            assert(not ui and meter)
            gesture(B); gesture(A); gesture(Menu)
            assert(not ui and meter and #events==0)
            frame(L3,4); frame(0,8)
            assert(not ui and not meter and text=='')
            gesture(L3)
            frame(L3,4)
            search.step=step
            frame(L3); frame(0,8)
            assert(ui and ui.model.screen=='preview' and #events==0 and not ui.confirm)
            gesture(B)
            assert(not ui and #events==1)
            search.step=function() return false end
            gesture(L3)
            state.parentA='a'; search.step=step; frame()
            assert(not ui and text:find('查看配对',1,true))
            gesture(B); gesture(A); gesture(Menu)
            assert(not ui and #events==1)
            state.parentA=nil; frame(0,10)
            assert(ui and ui.model.screen=='preview' and backupGates==0 and #events==1)
        """)


if __name__ == "__main__":
    unittest.main()
