import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class PadFocusTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            P=require('pad_focus')
            function row(ui,key,count)
                local r=P.row(ui,key)
                for i=1,count do P.add(ui,{enabled=true,w={}}) end
                return r
            end
            function menu(state)
                local ui={state=state,padActive=true}
                row(ui,'tabs',4)
                row(ui,'query',3)
                row(ui,'facets',3).active=2
                if state.selected then
                    local b=row(ui,'row:'..state.selected,1)[1]
                    b.listItem=true
                    ui.focusRow=b.w
                    row(ui,'details',3)
                end
                return ui
            end
        """)

    def test_return_from_help_precedes_old_focus_and_never_selects_a_neighbor(self):
        self.vm.execute("""
            local state={model={screen='quotas',queryable=true},selected='a'}
            local old=menu(state)
            P.bind(old)
            old.nav.focus=old.nav.keys.query[1]
            state.returnFocus={row='details',col=2,selected='a'}
            local restored=menu(state)
            assert(P.bind(restored,old)==restored.nav.keys.details[2] and not state.returnFocus)
            state.returnFocus={row='details',col=2,selected='a'}
            local disabled=menu(state)
            disabled.nav.keys.details[2].enabled=false
            assert(P.bind(disabled,old)==disabled.nav.keys['row:a'][1] and not state.returnFocus)
            state.returnFocus={row='details',col=2,selected='a'}
            state.selected='b'
            local changed=menu(state)
            assert(P.bind(changed,old)==changed.nav.keys['row:b'][1])
        """)

    def test_filtered_card_does_not_inherit_focus_from_hidden_owner(self):
        self.vm.execute("""
            for _,key in ipairs({'details','completionLock','teamGuideUrl','teamSkills1','skill1','buildSwap','buildSections'}) do
                local state={model={screen='builds',key='builds',teamBrowser=true},selected='old'}
                local first=menu(state)
                local controls=row(first,key,2)
                P.bind(first)
                first.nav.focus=controls[2]
                local same=menu(state)
                row(same,key,2)
                assert(P.bind(same,first)==same.nav.keys[key][2],key)
                state.selected='new'
                local after=menu(state)
                row(after,key,2)
                assert(P.bind(after,same)==after.nav.keys['row:new'][1],key)
            end
        """)

    def test_empty_results_keep_active_filter_and_confirmation_defaults_to_cancel(self):
        self.vm.execute("""
            local state={model={screen='goals',queryable=true},selected='a'}
            local old=menu(state)
            P.bind(old)
            state.selected=nil
            local empty=menu(state)
            assert(P.bind(empty,old)==empty.nav.keys.facets[2])
            state.confirm={}
            local confirm=menu(state)
            row(confirm,'confirm',2)
            assert(P.bind(confirm,empty)==confirm.nav.keys.confirm[1])
            confirm.nav.focus=confirm.nav.keys.confirm[2]
            local resized=menu(state)
            row(resized,'confirm',2)
            assert(P.bind(resized,confirm)==resized.nav.keys.confirm[1])
        """)
