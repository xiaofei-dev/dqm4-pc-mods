"""Exercise the navigation against the same entry point as a real batch."""
import unittest

import test_batch_review_entry as entry


class WorkspaceNavigationTests(unittest.TestCase):
    def setUp(self):
        self.vm = entry.BatchReviewEntryTests.fixture(self, mouse=True)
        self.vm.execute("""
            require('goal_planner').targets=function() return {{id='hp2',name='HP提升2'},{id='hp3',name='HP提升3'}} end
            function clickTab(id)
                for _,list in ipairs({ui.model.tabs,ui.model.subtabs or {}}) do
                    for _,item in ipairs(list) do
                        if item.id==id then return P.action(ui,item) end
                    end
                end
                error('No such tab: '..id)
            end
        """)

    def test_visit_reports_and_return_to_the_reviewed_pair(self):
        self.vm.execute("""
            ui.dispatch('toggle','a')
            P.page(ui); P.select(ui,ui.model.rows[2])
            assert(ui.selected=='c')
            clickTab('settings')
            assert(ui.model.screen=='settings' and #ui.model.rulePages==2)
            P.action(ui,ui.model.lastBatch)
            assert(ui.model.screen=='recovery' and ui.model.lastBatch.disabled)
            keys[8]()
            assert(ui.model.screen=='preview' and ui.selected=='c')
            clickTab('skills')
            assert(ui.model.screen=='goals' and not ui.model.subtabs and ui.model.inlineQuotas)
            assert(#ui.model.rows==2 and ui.model.rows[1].id=='hp2' and ui.model.rows[1].quota==0)
            clickTab('reserves')
            assert(ui.model.screen=='locks' and ui.model.tabs[5].active and #ui.model.subtabs==2)
            assert(ui.model.subtabs[2].active and ui.model.subtabs[2].id=='locks')
            assert(ui.model.screen=='locks' and #ui.model.rows==0 and #ui.model.sections==3)
            keys[5](); assert(ui.model.screen=='recovery')
            keys[8](); assert(ui.model.screen=='preview' and ui.selected=='c')
            assert(#action('all').reviewRows==1 and action('all').reviewRows[1].a=='c')
            keys[9](); assert(ui.confirm and not ui.confirm.skill and started==0 and backupGates==0)
            keys[5](); assert(ui.confirm and started==0)
        """)

    def test_locked_materials_show_actual_parents_and_do_not_release_on_browse(self):
        self.vm.execute("""
            local store=require('goal_reserve').open()
            local raw=require('roster').snapshot()
            assert(store:saveMaterials(raw,'hp3',{a=true}))
            clickTab('reserves'); clickTab('locks')
            local row=assert(ui.model.rows[1])
            assert(row.id=='a' and row.sections[1].text:find('HP提升3') and row.heading:find('史莱姆'))
            assert(row.heading:find('Lv.'..raw.monsters[1].level,1,true))
            clickTab('monsters'); clickTab('tabPreview')
            assert(store:inspect(raw).held.a and started==0)
        """)

    def test_release_names_the_goal_and_requires_a_separate_confirmation(self):
        self.vm.execute("""
            local store=require('goal_reserve').open()
            local raw=require('roster').snapshot()
            assert(store:saveMaterials(raw,'hp3',{a=true}))
            clickTab('reserves'); clickTab('locks')
            local row=ui.model.rows[1]
            P.action(ui,row.detailActions[1],row.id)
            assert(ui.confirm.action.confirmText:find('HP提升3') and store:inspect(raw).held.a)
            keys[6](); keys[9](); keys[8]()
            assert(not ui.confirm and store:inspect(raw).held.a and started==0)
            P.action(ui,row.detailActions[1],row.id); P.confirm(ui,true)
            assert(not store:inspect(raw).held.a and started==0)
        """)

    def test_direct_last_batch_is_scoped_to_parent_selection(self):
        self.vm.execute("""
            ui.dispatch('close'); assert(not ui)
            local calls=snapshots
            outside=true; keys[5](); assert(not ui and snapshots==calls)
            outside=false; keys[5](); assert(ui.model.screen=='recovery' and snapshots==calls+1)
            clickTab('skills'); assert(ui.model.screen=='goals' and started==0)
            keys[8](); assert(not ui)
        """)

    def test_retired_commands_cannot_change_a_legacy_lock_or_start_a_plan(self):
        self.vm.execute("""
            local store=require('goal_reserve').open()
            local raw=require('roster').snapshot()
            assert(store:saveMaterials(raw,'hp3',{a=true}))
            assert(not require('workshop_ui').steps)
            keys[36]()
            assert(ui.model.screen=='goals' and ui.model.inlineQuotas and not ui.model.subtabs)
            local function stale()
                local page=ui.model
                for _,id in ipairs({'target','cleanup','browseCleanup','reserve','unreserve','route','steps'}) do
                    ui.dispatch(id,'hp2',{copies=2})
                    assert(ui.model==page and not ui.confirm and store:inspect(raw).held.a,id)
                    assert(started==0 and discarded==0 and backupGates==0,id)
                end
            end
            stale()
            keys[8](); assert(ui.model.screen=='preview')
            keys[2](); assert(ui.model.screen=='locks' and #ui.model.rows==2)
            -- The explicit material and the owned HP3 carrier share this lock.
            assert(ui.model.rows[1].id=='a' and ui.model.rows[2].id=='c')
            for _,row in ipairs(ui.model.rows) do
                assert(#row.detailActions==1 and row.detailActions[1].id=='unlock')
            end
            stale()
        """)
