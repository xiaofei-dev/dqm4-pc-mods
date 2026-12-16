"""Exercise the actual shortcut dispatch after Mod Hub preference changes."""
import unittest

import test_batch_review_entry


class ShortcutTests(unittest.TestCase):
    def setUp(self):
        self.vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        self.vm.execute("""
            unload()
            keys={}
            Key.F1,Key.NUM_TWO,Key.PAUSE=1,98,19
            RegisterKeyBind=function(k,f) assert(not keys[k]); keys[k]=f end
            local hub=require('modhub.client')
            hub.register=function(s) schema=s end
            hub.onApply=function(callback) apply=callback end
            function configure(search,history,active,code,pad)
                apply({language=code or 'en',search=false,searchKey=search,historyKey=history,gamepad=pad},active~=false)
            end
            dofile(scripts..'/main.lua')
        """)

    def test_remap_and_swap_do_not_activate_stale_or_unrelated_keys(self):
        self.vm.execute("""
            local n=snapshots
            configure('Num 2','F1',false)
            keys[98](); keys[1]()
            assert(snapshots==n and not ui)
            configure('Num 2','F1')
            outside=true
            keys[98](); keys[1]()
            outside=false
            keys[5](); keys[6](); keys[19]()
            assert(snapshots==n and not ui)
            keys[98](); retrieve()
            assert(ui.model.lastBatch.label=='F1  Last batch')
            ui.dispatch('close')
            keys[1](); assert(ui.model.screen=='recovery')
            ui.dispatch('close')
            configure('F5','F6')
            n=snapshots
            keys[98](); keys[1]()
            assert(snapshots==n and not ui)
            keys[5](); retrieve()
            assert(ui.model.lastBatch.label=='F6  Last batch')
            ui.dispatch('close')
            keys[6](); assert(ui.model.screen=='recovery')
            assert(started==0 and backupGates==0)
        """)

    def test_hotkeys_follow_the_guide_hover_and_translated_messages(self):
        self.vm.execute("""
            local locale=require('synth_locale')
            local guide=require('workshop_guide')
            local hover=require('hover_actions')
            for _,code in ipairs(locale.option('').values) do
                configure('F1','Num 2',true,code)
                local rows=guide.model('preview').rows
                local first=rows[1].sections[1]
                assert(first.label:find('F1',1,true) and first.text:find('F1',1,true))
                assert(rows[7].sections[2].label:find('Num 2',1,true))
                assert(rows[6].sections[2].text:find('200',1,true))
                assert(hover.action('applySettings','settings'):find('F1',1,true))
                assert(locale.t('牧场已变化，请按 F6 重新搜索。','The roster changed. Press F6 to search again.'):find('F1',1,true))
                assert(locale.keys('F5 F6 F50 F60')=='Num 2 F1 F50 F60')
                assert(not schema.description:find('F[56]'),code)
            end
        """)

    def test_workshop_hotkeys_cannot_mutate_a_draft_or_confirm_under_the_hub(self):
        self.vm.execute("""
            configure('Num 2','F1')
            keys[98](); retrieve()
            local view,room=require('search_view'),require('room_view')
            local editing,covered=true,false
            view.typing=function() return editing end
            room.hubVisible=function() return covered end
            local draft,n=ui,snapshots
            -- Page keys, Insert, End, Enter, review and remapped search/history
            -- all go through the registered UE4SS keyboard callbacks.
            for _,key in ipairs({33,34,45,35,13,9,98,1}) do keys[key]() end
            assert(ui==draft and not ui.confirm and snapshots==n and started==0)
            editing=false
            keys[9](); assert(ui.confirm and ui.confirm.action.id=='all')
            local review=ui.confirm
            covered=true
            for _,key in ipairs({8,13,9,98,1}) do keys[key]() end
            assert(ui.confirm==review and started==0 and backupGates==0)
            covered=false
            keys[13](); assert(ui.confirm==review and started==0)
            keys[8](); assert(ui==draft and not ui.confirm and backupGates==0)
            keys[1](); assert(ui.model.screen=='recovery')
        """)

    def test_deferred_preview_refreshes_changed_keys_and_opens_once_after_hub_closes(self):
        self.vm.execute("""
            configure(nil,nil,true)
            local room,view=require('room_view'),require('search_view')
            local hub,selected=false,false
            room.hubVisible=function() return hub end
            require('mating_controller').current=function()
                return {ready=true,screen='parents_and_child',parentB=selected or nil}
            end
            local draws=0
            local original=view.background
            view.background=function(...)
                draws=draws+1
                return original(...)
            end
            keys[6]()
            selected='b'
            tick()
            local n=snapshots
            assert(not ui and text:find('F6 / L3',1,true) and not text:find('R3',1,true),text)
            hub=true
            configure('Num 2','F1',true,'en',false)
            local function wait() for _=1,10 do tick() end end
            wait()
            assert(not ui and snapshots==n and text:find('Num 2',1,true),text)
            assert(not text:find('L3',1,true) and not text:find('F6',1,true))
            selected=false
            local prev=draws
            wait()
            assert(draws==prev and not ui and snapshots==n)
            hub=false
            wait()
            assert(ui and ui.model.screen=='preview' and snapshots==n+1)
            assert(ui.model.lastBatch.label=='F1  Last batch')
            wait()
            assert(snapshots==n+1 and not ui.confirm and started==0 and backupGates==0)
        """)

    def test_manual_mode_latches_game_readiness_without_polling_language(self):
        self.vm.execute("""
            local language=require('game_language')
            local locale=require('synth_locale')
            local now,ready,checks,reads=1,false,0,0
            os.time=function() return now end
            language.ready=function() checks=checks+1; return ready end
            language.current=function() reads=reads+1; return 'zh-Hans' end
            configure('F6','F5',true,'de')
            for i=1,60 do tick() end
            assert(checks==1 and reads==0 and locale.current()=='de')
            now,ready=2,true
            tick()
            ready=false
            for i=3,10 do now=i; tick() end
            assert(checks==2 and reads==0 and locale.current()=='de')
            configure('F6','F5',true,'auto')
            assert(checks==2 and reads==1 and locale.current()=='zh-Hans')
        """)

    def test_language_change_invalidates_hidden_review_and_cannot_confirm_it(self):
        self.vm.execute("""
            local language=require('game_language')
            local now,game=1,'zh-Hans'
            os.time=function() return now end
            language.ready=function() return true end
            language.current=function() return game end
            configure('F6','F5',true,'auto')
            keys[6](); retrieve()
            keys[9]()
            assert(ui.confirm and started==0)
            local room=require('room_view')
            room.hubVisible=function() return true end
            configure('F6','F5',true,'ja')
            assert(not ui and schema.tabs[1]=='設定' and require('synth_locale').current()=='ja')
            room.hubVisible=function() return false end
            keys[13](); keys[9](); tick()
            assert(not ui and started==0 and backupGates==0)
            configure('F6','F5',false,'auto')
            game='fr'; now=2; tick()
            assert(not ui and schema.tabs[1]=='Réglages')
            configure('F6','F5',true,'auto')
            keys[6](); retrieve()
            assert(ui.model.lastBatch.label==require('synth_locale').lastBatchLabel())
            assert(not ui.confirm and started==0 and backupGates==0)
        """)

    def test_legacy_disabled_search_does_not_override_active_or_bypass_hub(self):
        self.vm.execute("""
            configure(nil,nil,true)
            local room=require('room_view')
            room.hubVisible=function() return true end
            local n=snapshots
            keys[5](); keys[6]()
            assert(not ui and snapshots==n)
            room.hubVisible=function() return false end
            keys[6](); retrieve()
            assert(ui.model.lastBatch.label=='F5  Last batch')
            assert(started==0 and backupGates==0)
        """)
