"""Real Hub and Synthesis Assist VMs, with a simulated room and a disposable settings store."""
import os
from pathlib import Path
import tempfile
import unittest

from lupa.lua54 import LuaRuntime
import test_batch_clock
import test_batch_review_entry


HUB = os.environ.get("DQM4_HUB_SCRIPTS")


@unittest.skipUnless(HUB, "Set DQM4_HUB_SCRIPTS to Mod Hub's Scripts directory")
class SynthesisHub(unittest.TestCase):
    def setUp(self):
        # Reuse the actual review and journal paths with test-only game bindings.
        self.mod = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        self.mod.execute("unload(); keys={}; package.loaded['modhub.client']=nil")
        self.hub = LuaRuntime()
        self.logs = []
        channel = {}
        root = Path(HUB).resolve()
        for vm in (self.mod, self.hub):
            vm.globals().shared_read = channel.get
            vm.globals().shared_write = channel.__setitem__
            vm.globals().print = self.logs.append
            vm.execute("""
                ModRef={
                    GetSharedVariable=function(_,k) return shared_read(k) end,
                    SetSharedVariable=function(_,k,v) shared_write(k,v) end
                }
            """)
            preload = vm.eval("function(k,s) package.preload[k]=assert(load(s,'@'..k)) end")
            for folder in ("mh", "modhub"):
                for f in (root / folder).glob("*.lua"):
                    preload(folder + "." + f.stem, f.read_text("utf-8-sig"))
        store = tempfile.TemporaryDirectory()
        self.addCleanup(store.cleanup)
        (Path(store.name) / "settings").mkdir()
        self.hub.globals().folder = Path(store.name).as_posix() + "/"
        self.hub.execute("""
            registry=require("mh.registry")
            registry.dir=folder
            function entry() return assert(registry.entries.SynthesisAssist) end
            function change(key,value)
                local e=entry()
                assert(e.model:set(key,value))
                registry.changed(e,false)
            end
            function active(on)
                local e=entry()
                assert(e.model:setActive(on))
                registry.changed(e,false)
            end
        """)
        self.mod.execute("""
            package.loaded.game_language={ready=function() return true end, current=function() return "en" end}
            Key.NUM_ONE=97
            dofile(scripts.."/main.lua")
            client=require("modhub.client")
        """)
        self.tick()
        self.mod.execute("assert(client.connected() and client.isActive())")
        self.online = self.hub.eval("type(registry.setOnline)=='function'")

    def tick(self, frames=8):
        for _ in range(frames):
            self.mod.globals().tick()
            self.hub.globals().registry.tick()
        for msg in self.logs:
            self.assertNotIn("applying the settings failed", msg)
            self.assertNotIn("frame error", msg)

    def guard(self, pause):
        if self.online:
            self.hub.globals().registry.setOnline("ShopFixture" if pause else None)
        else:  # The pre-guard Hub has only its manual master switch.
            self.hub.globals().active(not pause)

    def test_dependent_controls_keep_values_and_localize_status(self):
        self.hub.execute("""
            local m=entry().model
            assert(not m:isDisabled("batchFiveX") and m:isDisabled("scoutPosition"))
            assert(not m:isDisabled("moleDlc"))
            change("scoutOverlay",true)
            change("scoutPosition","left")
            change("fastBatch",false)
            change("autoBackup",false)
            change("language","zh-Hans")
        """)
        self.tick()
        self.hub.execute("""
            local e=entry()
            local disabled,reason=e.model:isDisabled("batchFiveX")
            assert(disabled and reason:find("加速批量合成",1,true))
            assert(e.model:get("batchFiveX") and not e.model:isDisabled("scoutPosition"))
            assert(e.status.level=="warn" and e.status.text:find("自动备份",1,true))
            change("scoutOverlay",false)
            change("fastBatch",true)
        """)
        self.tick()
        self.hub.execute("""
            local e=entry()
            local disabled,reason=e.model:isDisabled("scoutPosition")
            assert(disabled and reason:find("抓怪指引",1,true))
            assert(not e.model:isDisabled("batchFiveX") and e.model:get("batchFiveX"))
            assert(registry.loadData(e.id).values.scoutPosition=="left")
        """)

    def test_queued_shortcut_cannot_cross_disable_or_scene_change(self):
        self.mod.execute("""
            before=snapshots
            ExecuteInGameThread=function(fn) queued=fn end
            keys[6](); delayed=assert(queued)
        """)
        self.guard(True)
        self.tick()
        self.mod.execute("assert(not client.isActive()); queued=nil; keys[6](); assert(queued==nil)")
        self.guard(False)
        self.tick()
        self.mod.execute("""
            delayed()
            keys[6](); unload(); queued()
            assert(not ui and snapshots==before)
            keys[6](); queued(); retrieve()
            assert(ui and not ui.confirm and started==0)
        """)

    def test_queued_emergency_stop_survives_a_same_frame_history_remap(self):
        self.mod.execute("""
            keys[6](); retrieve(); keys[9](); P.confirm(ui,true)
            assert(started==1 and #backupCalls==2)
            ExecuteInGameThread=function(fn) delayed=fn end
            keys[8]()
        """)
        self.hub.execute('change("historyKey","Num 1")')
        self.mod.execute("delayed()")
        self.tick()
        self.mod.execute(r"""
            assert(started==1 and #backupCalls==3)
            assert(backupCalls[3]=='finish\nfixture-id\nend\tcancelled\t')
        """)

    def test_queued_stop_cannot_cross_pause_and_cancel_a_new_batch(self):
        self.mod.execute("""
            local direct=ExecuteInGameThread
            ExecuteInGameThread=function(fn) delayed=fn end
            keys[8]()
            ExecuteInGameThread=direct
        """)
        self.guard(True)
        self.tick()
        self.guard(False)
        self.tick()
        self.mod.execute("""
            keys[6](); retrieve(); keys[9](); P.confirm(ui,true)
            delayed()
            assert(started==1 and #backupCalls==2)
            keys[8](); assert(#backupCalls==3)
        """)

    def test_guard_blocks_key_before_next_frame_and_clears_modal(self):
        self.mod.execute("""
            keys[6](); retrieve()
            covered=true
            require('room_view').hubVisible=function() return covered end
            keys[9](); assert(not ui.confirm)
            covered=false
            keys[9](); assert(ui.confirm)
            before=snapshots
        """)
        if self.online:
            self.hub.execute("registry.setPauseAll(false)")
        self.guard(True)
        if self.online:
            # UI visibility can change before the frame callback gets a turn.
            self.mod.execute("keys[6](); assert(client.online() and not ui and snapshots==before)")
            self.hub.execute("assert(entry().model.state.active and registry.loadData(entry().id).active)")
        self.tick()
        self.mod.execute("assert(not client.isActive() and not ui and started==0)")
        self.guard(False)
        self.tick()
        self.mod.execute("keys[13](); assert(not ui and started==0 and backupGates==0)")

    def test_pause_and_language_update_in_one_hub_frame(self):
        self.hub.execute('change("language","de")')
        self.mod.execute("before=snapshots; tick()")
        # Hub's online detector runs immediately after it reads schema updates.
        self.hub.execute("registry.tick()")
        self.guard(True)
        self.mod.execute("tick(); keys[6](); assert(not ui and snapshots==before and not client.isActive())")
        self.tick()
        self.guard(False)
        self.tick()
        self.mod.execute('assert(require("synth_locale").current()=="de"); keys[6](); retrieve()')

    def test_batch_interruption_releases_speed_and_never_restarts_the_driver(self):
        self.mod.execute(test_batch_clock.CLOCK)
        self.mod.execute("""
            world.GetFullName=function() return "Castle" end
            keys[6](); retrieve(); keys[9](); P.confirm(ui,true)
            assert(started==1 and #backupCalls==2)
            assert(require("batch_clock").begin(pc,1) and speed==5)
            local pace,driver=require("birth_pace"),require("batch_driver")
            laterActions,released=0,0
            pace.tick=function() laterActions=laterActions+1 end
            pace.reset=function() released=released+1 end
            driver.tick=pace.tick
        """)
        self.guard(True)
        self.tick()
        self.mod.execute(r"""
            assert(laterActions==0 and released>0 and not ui)
            restored()
            assert(writes==2)
            assert(#backupCalls==3 and backupCalls[3]=='finish\nfixture-id\nend\tinterrupted\t')
        """)
        self.hub.execute('change("historyKey","Num 1")')
        self.guard(False)
        self.tick(32)
        self.hub.execute("""
            local s=entry().status
            assert(s.level=="warn" and s.text:find("Num 1",1,true))
        """)
        self.mod.execute("""
            assert(not ui and laterActions==0 and started==1)
            keys[97](); assert(ui.model.screen=="recovery" and started==1)
        """)
        self.tick()
        self.hub.execute('assert(entry().status.level=="info")')

    def test_field_toggle_survives_a_guard_cycle_and_restores_the_checkbox(self):
        self.mod.execute("""
            outside=true
            require("game_language").inField=function() return true end
            require("scout_tracker").command=function(action) assert(action=="toggle") end
            keys[2]()
        """)
        self.tick()
        self.hub.execute("""
            local e=entry()
            assert(e.model.byId.scoutOverlay.kind=="bool")
            assert(e.model:get("scoutOverlay") and not e.model:isDisabled("scoutPosition"))
        """)
        self.guard(True)
        self.tick()
        self.mod.execute("keys[2]()")
        self.guard(False)
        self.tick()
        self.hub.execute("assert(registry.loadData(entry().id).values.scoutOverlay)")
        self.mod.execute("keys[2]()")
        self.tick()
        self.hub.execute("""
            local e=entry()
            assert(e.model.byId.scoutOverlay.kind=="bool" and e.model:isDisabled("scoutPosition"))
            assert(registry.loadData(e.id).values.scoutOverlay==false)
        """)

    def test_in_flight_field_toggle_survives_a_pause_and_schema_change(self):
        self.mod.execute("""
            outside=true
            require("game_language").inField=function() return true end
            require("scout_tracker").command=function(action) assert(action=="toggle") end
        """)
        for language, visible in (("de", True), ("fr", False)):
            # The accepted F2 press is waiting for its temporary schema to
            # be sent. An intervening Hub payload still carries the old value.
            self.mod.execute("keys[2]()")
            self.hub.globals().change("language", language)
            self.guard(True)
            self.tick()
            self.mod.execute("assert(not client.isActive())")
            self.guard(False)
            self.tick()
            self.assertEqual(self.hub.eval("registry.loadData(entry().id).values.scoutOverlay"), visible)
            self.assertEqual(self.hub.eval("entry().model.byId.scoutOverlay.kind"), "bool")
            self.assertEqual(self.mod.eval('require("synth_locale").current()'), language)
