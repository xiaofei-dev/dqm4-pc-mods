"""Exercise single-click routing on the F6 widget tree during focus changes."""

import unittest

import test_mouse_panel


class ClickRecoveryTests(unittest.TestCase):
    def run_view(self, scenario, *, native=True, pad=False, field=False):
        harness = test_mouse_panel.MousePanelTests()
        harness.setUp()
        harness.vm.globals().native = native
        harness.vm.globals().pad = pad
        harness.vm.globals().field = field
        harness._run_widget_case("""
            props.AddChildToOverlay=props.AddChild
            function props:SetHorizontalAlignment(n) self.align=n end
            function props:SetClickMethod(n) self.method=n end
            function props:SetRenderOpacity(n) self.opacity=n end
            local physical=0
            require('pad_input').pointer=function() if native then return physical end end
            function pc:IsInputKeyDown(key)
                return key.KeyName=='LeftMouseButton' and physical==1
            end
            if field then V.beginPlanSession() end
            if pad then V.startPad() end
            assert(V.panel(pc,model,cb))
            V.tick()
            local owner=assert(V.padOwner())
            local hit=assert(owner.visibleRows.pairB.latch)
            assert(V.selectedId()=='pairA' and #events==0)
            local function frame()
                -- main.checkHub runs before view.tick, including on the very
                -- tick that Slate hands a checkbox click back to Lua.
                if V.modalLostFocus() then V.recoverFocus() end
                V.tick()
            end
            local function drift()
                focus=nativeParent
                assert(V.modalLostFocus() and pc.bShowMouseCursor)
            end
            local function selectedOnce()
                frame(); frame()
                assert(#events==1 and events[1][1]=='select' and events[1][2]=='pairB',
                    'first click must select pairB exactly once, callbacks='..#events)
                assert(V.selectedId()=='pairB' and not hit.checked)
                assert(not V.modalLostFocus() and V.padOwner() and not V.padOwner().padActive)
            end
            local function target(label)
                local overlay=assert(pick('Button',label),label).parent.parent
                local checkbox=assert(overlay.children[2])
                assert(overlay.kind=='Overlay' and checkbox.kind=='CheckBox')
                return checkbox
            end
            local function review()
                target('确认操作').checked=true
                frame()
                assert(V.confirming() and #events==0)
                return target('确认并开始合成')
            end
            local function confirmAfterReturn(button)
                frame(); frame()
                assert(V.confirming() and #events==0 and not button.checked,
                    'stale click confirmed synthesis on focus return')
                assert(not V.modalLostFocus() and V.padOwner())
                button.checked=true
                frame(); frame()
                assert(not V.confirming() and #events==1 and events[1][1]=='sampleConfirm',
                    'fresh confirmation must work on the first click')
            end
        """ + scenario)

    def run_inputs(self, scenario, **kwargs):
        for native in (True, False):
            for field in (True, False):
                with self.subTest(native=native, field=field):
                    self.run_view(scenario, native=native, field=field, **kwargs)

    def test_complete_click_between_ticks_with_focus_drift(self):
        self.run_inputs("""
            hit.hover,hit.checked=true,true
            drift()
            frame()
            selectedOnce()
        """)

    def test_focus_drift_during_press_preserves_the_first_release(self):
        self.run_inputs("""
            physical,hit.hover,hit.pressed=1,true,true
            drift()
            frame()
            assert(#events==0 and V.selectedId()=='pairA')
            physical,hit.pressed,hit.checked=0,false,true
            frame()
            selectedOnce()
        """)

    def test_late_slate_completion_after_physical_release(self):
        self.run_inputs("""
            physical,hit.hover,hit.pressed=1,true,true
            frame()
            physical,hit.pressed=0,false
            drift()
            frame()
            assert(#events==0,'action fired before the completion')
            hit.checked=true
            frame()
            selectedOnce()
        """)

    def test_fast_click_switches_from_controller_without_second_click(self):
        self.run_inputs("""
            assert(owner.padActive)
            hit.hover,hit.checked=true,true
            drift()
            frame()
            selectedOnce()
        """, pad=True)

    def test_native_repair_of_lost_navigation_click_deduplicates_late_slate_event(self):
        self.run_view("""
            physical,hit.hover,hit.pressed=1,true,true
            drift()
            frame()
            physical,hit.pressed=0,false
            frame()
            selectedOnce()
            hit.checked=true
            frame()
            assert(#events==1 and not hit.checked,'replayed the repaired navigation click')
        """)

    def test_no_synthetic_confirmation_on_missing_slate_completion(self):
        self.run_view("""
            local accept=review()
            physical,accept.hover,accept.pressed=1,true,true
            drift()
            frame()
            physical,accept.pressed=0,false
            frame()
            confirmAfterReturn(accept)
        """)

    def test_lost_focus_and_hidden_cursor_discard_held_confirmation(self):
        for native in (True, False):
            with self.subTest(native=native):
                self.run_view("""
                    local accept=review()
                    physical,accept.hover,accept.pressed=1,true,true
                    frame()
                    focus,inputMode,pc.bShowMouseCursor=nativeParent,'game',false
                    frame()
                    physical,accept.pressed,accept.checked=0,false,true
                    confirmAfterReturn(accept)
                """, native=native)

    def test_hidden_cursor_does_not_suppress_safe_navigation(self):
        self.run_inputs("""
            physical,hit.hover,hit.pressed=1,true,true
            frame()
            focus,inputMode,pc.bShowMouseCursor=nativeParent,'game',false
            frame()
            physical,hit.pressed,hit.checked=0,false,true
            frame()
            selectedOnce()
        """)

    def test_hub_handoff_discards_queued_confirmation(self):
        for native in (True, False):
            with self.subTest(native=native):
                self.run_view("""
                    local accept=review()
                    assert(V.coverForHub(true))
                    focus=nativeParent
                    accept.checked=true
                    assert(not V.recoverFocus() and focus==nativeParent)
                    assert(V.coverForHub(false))
                    confirmAfterReturn(accept)
                """, native=native)

    def test_returning_to_window_with_held_button_does_not_confirm(self):
        self.run_view("""
            local accept=review()
            physical,accept.hover,accept.pressed=1,true,true
            frame()
            physical,focus,pc.bShowMouseCursor=-1,nativeParent,false
            frame()
            assert(focus==nativeParent and #events==0)
            physical=1
            frame()
            physical,accept.pressed,accept.checked=0,false,true
            confirmAfterReturn(accept)
        """)

    def test_outside_sample_without_keyboard_focus_loss_suppresses_late_confirmation(self):
        self.run_view("""
            local accept=review()
            physical=-1
            frame()
            physical,accept.checked=0,true
            confirmAfterReturn(accept)
        """)

    def test_return_to_client_before_slate_has_released_the_confirmation(self):
        self.run_view("""
            local accept=review()
            physical,accept.hover,accept.pressed=1,true,true
            frame()
            physical=-1
            frame()
            physical=0
            frame()
            -- Slate held capture past the first neutral native sample.
            accept.pressed,accept.checked=false,true
            confirmAfterReturn(accept)
        """)


if __name__ == "__main__":
    unittest.main()
