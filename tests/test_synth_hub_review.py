"""Routing and input cleanup when the Hub and workshop share a frame."""
import unittest

import test_synthesis_shortcuts


class HubInputReview(unittest.TestCase):
    def setUp(self):
        test_synthesis_shortcuts.ShortcutTests.setUp(self)
        self.vm.execute("""
            configure('F6','F5')
            menu='F4'
            local realOpen=io.open
            io.open=function(path,...)
                if path=='ue4ss/Mods/ModHub/Scripts/main.lua' then return {close=function() end} end
                return realOpen(path,...)
            end
            package.loaded['mh.store']={loadFile=function(path)
                if path=='ue4ss/Mods/ModHub/settings/ModHub.lua' and not legacy
                    or path=='ue4ss/Mods/ModHub/ModHub.settings.lua' and legacy then
                    return {values={['menu.key']=menu}}
                end
            end}
        """)

    def test_hub_key_wins_before_its_window_is_visible_and_after_it_closes(self):
        self.vm.execute("""
            local n=snapshots
            menu='F6'
            keys[6](); tick()
            assert(not ui and snapshots==n)
            menu='F5'
            keys[5](); assert(not ui)
            menu='F9'
            keys[6](); retrieve()
            keys[9](); assert(not ui.confirm)
            menu='F4'
            keys[9](); assert(ui.confirm)
            assert(started==0 and backupGates==0)
        """)

    def test_numpad_and_legacy_hub_settings_use_physical_keys(self):
        self.vm.execute("""
            local n=snapshots
            legacy=true
            menu='NUM_TWO'
            configure('Num 2','F1')
            keys[98](); tick()
            assert(not ui and snapshots==n)
            menu='F4'
            keys[98](); retrieve()
            assert(started==0)
        """)

    def test_remapped_or_relocalized_key_does_not_reopen_a_workshop(self):
        self.vm.execute("""
            ExecuteInGameThread=function(f) delayed=f end
            local n=snapshots
            keys[6]()
            configure('F5','F6')
            delayed(); assert(not ui and snapshots==n)
            keys[5]()
            configure('F5','F6',true,'ja')
            delayed(); tick()
            assert(not ui and snapshots==n)
            keys[5](); delayed(); retrieve()
            assert(started==0)
        """)

    def test_paused_workshop_retries_only_its_interrupted_input_release(self):
        self.vm.execute("""
            keys[6](); retrieve()
            local actor,widget={enabled=true},{enabled=true}
            local attempts,flushes=0,0
            function actor:IsActorTickEnabled() return self.enabled end
            function actor:SetActorTickEnabled(v)
                if v then
                    attempts=attempts+1
                    if attempts<3 then error('temporarily unavailable') end
                end
                self.enabled=v
            end
            function widget:GetIsEnabled() return self.enabled end
            function widget:SetIsEnabled(v) self.enabled=v end
            local room=require('room_view')
            room.inputTargets=function() return actor,widget,{} end
            package.loaded['mh.ui']={valid=function(o) return o~=nil end,
                obj=function() return {FlushPlayerInput=function() flushes=flushes+1 end} end}
            local guard=require('modal_input')
            local lease=guard.acquire({})
            local view=require('search_view')
            local close=view.close
            view.close=function(immediate)
                close()
                guard.release(lease)
                if immediate then guard.retry() end
            end
            view.retryRelease=dofile(scripts..'/search_view.lua').retryRelease
            view.tick=function() error('paused UI must not run') end
            assert(not actor.enabled and not widget.enabled)
            configure('F6','F5',false)
            assert(guard.pending() and attempts==2 and not ui)
            local lastFlush=flushes
            tick(); tick()
            assert(flushes==lastFlush)
            assert(actor.enabled and widget.enabled and not guard.pending() and attempts==3)
            assert(not ui and started==0)
        """)
