"""Cross-check the protected-parent list, pairing gates and release scope."""
import unittest

import test_batch_review_entry
import test_entry
import test_field_planner
import test_mouse_panel


class ProtectedParentsTests(unittest.TestCase):
    entry_vm = test_entry.EntryTest.entry_vm

    def test_switches_match_the_live_pairing_policy_with_overlapping_locks(self):
        self.entry_vm().execute("""
            local W=require('workshop_ui')
            local safety=require('parent_policy')
            local L=require('synth_locale')
            local raw={monsters={},registered={}}
            local db={species={s={name='Slime'}},skills={A={name='A'},B={name='B'}}}
            local locks={targets={'A','B'},byTarget={A={},B={}}}
            local history,blocked={},{}
            for mask=0,127 do
                local uid=tostring(mask)
                local m={id=uid,kind='s',plus=0,level=40,skills={{id='X',points=0}},
                    favorite=mask&1>0,party=mask&2>0,reserve=mask&4>0,completed=mask&8>0}
                m.protected=m.party or m.reserve or m.favorite
                if mask&16>0 then locks.byTarget.A[uid]=true end
                if mask&32>0 then locks.byTarget.B[uid]=true end
                if mask&64>0 then history[uid]=true end
                if mask&112>0 then blocked[uid]=true end
                raw.monsters[#raw.monsters+1]=m
            end
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                for flags=0,3 do
                    local p=assert(safety.copy({minLevel=10,maxPlus=99,protectTeam=flags&1>0,
                        protectFavorite=flags&2>0,blockedParents=blocked}))
                    local model=W.materials(raw,db,locks,{},p,history)
                    local seen={}
                    for _,r in ipairs(model.rows) do
                        assert(not seen[r.id],code..r.id)
                        seen[r.id]=true
                        local mask=tonumber(r.id)
                        local n=(mask&16>0 and 1 or 0)+(mask&32>0 and 1 or 0)
                        assert(#r.detailActions==n)
                        for _,action in ipairs(r.detailActions) do
                            assert(action.destructive and locks.byTarget[action.targetId][r.id])
                        end
                    end
                    for _,m in ipairs(raw.monsters) do
                        assert((not seen[m.id])==safety.eligible(m,p),code..m.id)
                    end
                    local counts=safety.explain(raw.monsters,p)
                    assert(counts.eligible==#raw.monsters-#model.rows and counts.other==0)
                end
            end
        """)

    def test_switches_reread_after_navigation_and_do_not_release_other_sources(self):
        test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True).execute("""
            local store=require('goal_reserve').open()
            local raw=require('roster').snapshot()
            local a,b,c,d=table.unpack(raw.monsters)
            a.favorite,a.protected,b.party,b.protected,c.reserve,c.protected=true,true,true,true,true,true
            local archive=require('completed_view').store
            assert(archive:bind(raw) and archive:add(d))
            assert(store:saveMaterials(raw,'hp3',{a=true}))
            assert(store:saveMaterials(raw,'wind',{a=true}))
            ui.dispatch('settings')
            local function list(team,favourite)
                assert(ui.model.screen=='settings')
                ui.draft.protectTeam,ui.draft.protectFavorite=team,favourite
                assert(P.saveRules(ui,1,true))
                P.action(ui,ui.model.lockedParents)
                assert(ui.model.screen=='locks')
                local map={}
                for _,row in ipairs(ui.model.rows) do map[row.id]=row end
                return map
            end
            local all=list(true,true)
            assert(all.a and all.b and all.c and all.d and #ui.model.rows==4)
            assert(#all.b.detailActions==0 and #all.d.detailActions==0)
            P.action(ui,action('settings'))
            local held=list(false,false)
            assert(held.a and not held.b and held.c and held.d and #held.a.detailActions==2)
            local release=held.a.detailActions[1]
            assert(release.targetId=='hp3' and release.confirmText:find('  (2)',1,true))
            P.action(ui,release,held.a.id)
            assert(ui.confirm and ui.confirm.rowId=='hp3' and store:inspect(raw).held.a)
            P.confirm(ui,true)
            local after=store:inspect(raw)
            assert(after.held.a and not after.held.c and after.byTarget.wind.a and not after.byTarget.hp3)
            assert(a.favorite and b.party and c.reserve and d.completed and started==0)
        """)

    def test_changed_material_group_invalidates_an_open_release_confirmation(self):
        test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True).execute("""
            local raw=require('roster').snapshot()
            local store=require('goal_reserve').open()
            assert(store:saveMaterials(raw,'wind',{a=true}))
            ui.dispatch('locks')
            P.action(ui,ui.model.rows[1].detailActions[1],'a')
            assert(ui.confirm and store:saveMaterials(raw,'wind',{a=true,b=true}))
            P.confirm(ui,true)
            assert(ui.model.screen=='locks' and not ui.confirm and #ui.model.rows==2)
            assert(store:inspect(raw).heldCount==2 and started==0)
        """)

    def test_field_access_without_spoiler_consent_cannot_release_materials(self):
        test_field_planner.FieldPlannerTests.workspace(self).execute("""
            keys[6](); advance()
            local raw=require('roster').snapshot()
            local store=require('goal_reserve').open()
            assert(store:saveMaterials(raw,'wind',{a=true}))
            fire('reserves')
            assert(ui.model.screen=='locks' and not ui.confirm,trace())
            local release=ui.model.rows[1].detailActions[1]
            assert(release.disabled)
            P.action(ui,release,'a')
            fire('unlock','wind')
            assert(not ui.confirm and store:inspect(raw).held.a and started==0 and flagsRead==0)
        """)

    def test_filter_link_and_target_confirmation_through_widgets_in_each_language(self):
        case = test_mouse_panel.MousePanelTests()
        case.setUp()
        case._run_widget_case("""
            local W=require('workshop_ui')
            local L=require('synth_locale')
            local db={species={s={name='Slime'}},skills={hp={name='HP'}}}
            local raw={monsters={{id='one',kind='s',level=50,plus=0,skills={},favorite=true}}}
            local groups={targets={'hp'},byTarget={hp={one=true}}}
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local settings=W.workspace(W.settings({maxPlus=30}))
                assert(V.panel(pc,settings,cb))
                click(settings.lockedParents.label)
                assert(events[#events][1]=='locks',code)
                local locked=W.workspace(W.materials(raw,db,groups))
                assert(V.panel(pc,locked,cb))
                assert(pick('TextBlock',locked.rows[1].sections[1].text),code)
                click(locked.rows[1].detailActions[1].label)
                assert(V.confirming() and V.padOwner().state.confirm.rowId=='hp',code)
                assert(V.backFromConfirmation())
                click(locked.actions[1].label)
                assert(events[#events][1]=='settings',code)
                V.close(true)
            end
        """)
