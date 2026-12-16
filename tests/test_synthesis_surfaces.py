"""Exercise real Hub widget construction and transition state without a running save."""
from pathlib import Path
import unittest

import test_mouse_panel
import test_training_ui


class SynthesisSurfaces(unittest.TestCase):
    def test_return_from_items_keeps_only_the_matching_source_bookmark(self):
        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel.vm.execute("""
            local function cb() end
            for _,screen in ipairs({'completed','builds'}) do
                local id=screen=='completed' and '32cc9' or 2
                local src={screen=screen,teamBrowser=screen=='builds',pageSize=1,
                    facets={{id='group'}},rows={{id=1,label='Gold',facets={group=true}},
                    {id=id,label='Gold second',facets={group=true}}}}
                local s=P.bind(nil,src,cb)
                local query=screen=='completed' and 'Gold' or ''
                s.query,s.facet,s.selected,s.buildSection=query,'group',id,2
                P.page(s,id)
                s.listPosition={offset=45}
                local sheet={screen='trainingItems',key='trainingItems:32cc9',
                    itemOrigin=screen,itemTarget=id,rows={}}
                s=P.bind(s,sheet,cb)
                s.query='seed'
                s=P.bind(s,sheet,cb)  -- after one successful use
                src.selectedId=id
                local back=P.bind(s,src,cb)
                assert(back.query==query and back.facet=='group' and back.page==2,screen)
                assert(back.selected==id and back.listPosition.offset==45)
                if screen=='builds' then assert(back.buildSection==2) end
                src.selectedId=1
                assert(P.bind(s,src,cb).query=='')
                src.selectedId=id
                src.rows[2].label='Changed'
                src.rows[2].facets={}
                local changed=P.bind(s,src,cb)
                assert(changed.selected==id and changed.query=='')
            end
        """)

    def test_workshop_click_focus_and_contextual_help_roundtrips(self):
        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        fixture = Path(__file__).with_name('fixtures') / 'synthesis_surfaces.lua'
        panel._run_widget_case(test_training_ui.WIDGETS + fixture.read_text(encoding='utf-8'))
