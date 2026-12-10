"""Drive the actual confirmation path through the native exit and its report."""
import unittest

import test_batch_review_entry


class NativeExitTests(unittest.TestCase):
    def test_full_mouse_menu_requires_a_ready_room_and_matching_f6_session(self):
        vm = test_batch_review_entry.test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local pc,world,widget,root={},{},{enabled=true},{}
            local actor={enabled=true}
            local roomActor,visible,controller=actor,widget,root
            local ready,standalone,paused,writes=true,true,false,0
            function pc:GetWorld() return world end
            function root:GetAddress() return 1 end
            function widget:GetIsEnabled() return self.enabled end
            function widget:SetIsEnabled(v) self.enabled=v end
            function actor:IsActorTickEnabled() return self.enabled end
            function actor:SetActorTickEnabled(v) self.enabled=v end
            local api={}
            function api:IsStandalone() return standalone end
            function api:IsGamePaused() return paused end
            function api:SetGamePaused(_,v) paused=v; writes=writes+1 end
            function api:FlushPlayerInput() end
            package.loaded['mh.ui']={valid=function(o) return o~=nil end,obj=function() return api end}
            package.loaded.room_view={inputTargets=function() return roomActor,visible,controller end}
            package.loaded.mating_controller={current=function() return {screen='parents_and_child',ready=ready} end}
            local guard=require('modal_input')
            local held=guard.acquire(pc)
            assert(not actor.enabled and not widget.enabled and writes==0)
            guard.release(held)
            assert(actor.enabled and widget.enabled and writes==0)
            roomActor=nil
            assert(not pcall(guard.acquire,pc))
            assert(not pcall(guard.acquire,pc,{GetAddress=function() return 2 end}))
            ready=false
            assert(not pcall(guard.acquire,pc,root))
            ready=true; standalone=false
            assert(not pcall(guard.acquire,pc,root))
            standalone=true; controller=nil
            assert(not pcall(guard.acquire,pc,root))
            controller=root; visible=nil
            assert(not pcall(guard.acquire,pc,root) and writes==0)
            visible=widget
            held=guard.acquire(pc,root)
            assert(paused and not widget.enabled and writes==1)
            guard.release(held)
            assert(not paused and widget.enabled and writes==2)
        """)

    def test_report_never_takes_input_during_native_exit(self):
        for outcome in ("done", "stopped", "exception"):
            with self.subTest(outcome=outcome):
                vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
                vm.globals().outcome = outcome
                vm.execute("""
                    P.action(ui,action('all'))
                    P.confirm(ui,true)
                    assert(started==1)
                    local room=require('room_view')
                    local native=require('mating_controller')
                    local view=require('search_view')
                    local stage='no_screen'
                    local ready=false
                    room.observe=function() return {stage=stage,details={}} end
                    native.current=function() return {screen=stage,ready=ready} end
                    local modalCalls,passes,steps=0,0,0
                    local show,interactive=view.show,view.panel
                    view.panel=function(...) modalCalls=modalCalls+1; return interactive(...) end
                    view.show=function(owner,pages,first,pass)
                        assert(pass,'the native exit must retain input and keep ticking')
                        passes=passes+1
                        return show(owner,pages,first,pass)
                    end
                    local driver=require('batch_driver')
                    driver.tick=function(run)
                        steps=steps+1
                        if outcome=='exception' then error('transition interrupted') end
                        return outcome,'native exit still fading'
                    end
                    for _=1,30 do tick() end
                    assert(steps==1 and passes>=1 and modalCalls==0 and ui==nil)
                    assert(text:find('F8',1,true))
                    local count=snapshots
                    keys[6]()
                    assert(snapshots==count)
                    stage='parents_and_child'
                    keys[6]()
                    assert(snapshots==count,'F6 ran before the parent dialog was ready')
                    keys[8]()
                    assert(text=='' and started==1 and steps==1)
                    ready=true
                    keys[6]()
                    assert(snapshots>count and started==1 and modalCalls==0 and ui==nil)
                    retrieve()
                    assert(snapshots>count and started==1 and modalCalls>0 and ui.model.screen=='preview')
                """)
