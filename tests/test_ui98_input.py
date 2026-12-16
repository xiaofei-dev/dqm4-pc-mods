"""Cross-device input regressions for the Synthesis Assist menu."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class InputRegressionTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            package.loaded['mh.ui']={}
            package.loaded.window_geometry={open=function() return {} end}
            P=require('mouse_panel')
        """)

    def test_foreground_return_drains_late_release_without_blocking_pad(self):
        self.vm.execute("""
            local w={}
            function w:IsHovered() return true end
            function w:IsPressed() return false end
            function w:IsChecked() return self.checked end
            function w:SetIsChecked(on) self.checked=on end
            local b={enabled=true,latch=w,onClick=function() end}
            local g={buttons={b}}
            local function yes(f) return f()==true end
            local function tick(physical)
                return P.release(g,yes,1,nil,physical)
            end
            assert(not tick(-1) and not P.hasPress(g,yes))
            local redraw={buttons={b}}
            P.transferPress(g,redraw,yes)
            g=redraw
            assert(not tick(1))
            w.checked=true
            assert(not tick(0) and not w.checked,'stale click after focus return')
            assert(not tick(1))
            w.checked=true
            assert(tick(0)==b.onClick,'next deliberate click must work')
            assert(not tick(-1))
            w.checked=true
            assert(not tick(0) and not w.checked,'late release with no new press')
        """)

    def test_keyboard_skips_disabled_items_across_page_boundaries(self):
        self.vm.execute("""
            local rows={{id=1},{id=2,disabled=true},{id=3,disabled=true},{id=4}}
            local state={model={rows=rows,pageSize=2},query='',page=1,selected=1}
            assert(P.navigate(state,'down')==rows[4] and state.page==2)
            state.selected=4
            assert(P.navigate(state,'up')==rows[1] and state.page==1)
            state.selected=1
            assert(P.navigate(state,'page')==rows[4] and state.page==2)
            rows[1].disabled,rows[4].disabled=true,true
            assert(not P.navigate(state,'down') and state.page==2)
        """)

    def test_moving_from_an_inline_action_selects_the_next_card_only(self):
        import test_mouse_panel

        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel._run_widget_case("""
            model.rows[2].actions={{id='toggle',label='Exclude'}}
            assert(V.panel(pc,model,cb))
            local ui=assert(V.padOwner())
            local a,b=ui.nav.keys['row:pairA'],ui.nav.keys['row:pairB']
            assert(a[2] and b[2])
            ui.nav.focus=a[1]
            assert(V.handlePad('right') and ui.nav.focus==a[2])
            assert(V.handlePad('down'))
            assert(V.selectedId()=='pairB' and V.padOwner().nav.focus.listItem)
            assert(#events==1 and events[1][1]=='select')
            V.resetPad()
            assert(V.handlePad('toggle') and #events==1,'first X should reveal focus')
            local mouse=40
            function props:GetMousePositionOnViewport() return {X=mouse,Y=10} end
            V.tick()
            assert(V.padOwner().padActive,'first pointer sample stole focus')
            mouse=60
            V.tick()
            assert(not V.padOwner().padActive,'motion after a missed sample was ignored')
            V.close()
        """)
