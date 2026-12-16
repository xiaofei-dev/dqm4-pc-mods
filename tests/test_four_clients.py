"""Four isolated mod VMs, one Mod Hub registry. Only the engine and DLLs are mocked."""
import os
from pathlib import Path
import sys
import tempfile
import unittest

from mod_paths import MODS

sys.path.insert(0, str(MODS.parent / "tools"))
from check_hub_languages import ENGINE
from check_synthesis_hub import Session, copy_scripts, runtime

HUB = os.environ.get("DQM4_HUB_SCRIPTS")
PINS = {"SynthesisAssist": "it", "GamePace": "zh-Hant",
        "MinimapExplorer": "ko", "PartySwap": "fr"}


@unittest.skipUnless(HUB, "Set DQM4_HUB_SCRIPTS to the Mod Hub scripts directory")
class FourClients(unittest.TestCase):
    def setUp(self):
        source = Path(HUB).resolve()
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(folder.name)
        copy_scripts(source, Path("Mods/ModHub/Scripts"))
        Path("Mods/ModHub/settings").mkdir()
        for mod in PINS:
            copy_scripts(MODS / mod / "Scripts", Path("Mods") / mod / "Scripts")
        self.boot("zh-Hans")

    def boot(self, language):
        bus = {}
        self.session = Session(game=language, shared=bus)
        self.registry = self.session.hub.globals().registry
        self.vms = {"SynthesisAssist": self.session.mod}
        for name in list(PINS)[1:]:
            vm = self.vms[name] = runtime(bus, self.session.logs)
            vm.globals().gameLanguage = language
            vm.globals().gameReady = True
            vm.execute(ENGINE)
            vm.execute("""
                package.loadlib=function() return nil, 'offline' end
                package.searchpath=nil
                os.getenv=function() return nil end
                package.loaded.UEHelpers.GetPlayerController=function() return nil end
                LoopInGameThreadWithDelay=function(_,fn) update=fn end
            """)
            vm.globals().dofile("Mods/"+name+"/Scripts/main.lua")
        self.advance(125)
        self.assertEqual(set(self.registry.entries.keys()), set(PINS))

    def advance(self, frames=12):
        for i in range(frames):
            for name, vm in self.vms.items():
                if name == "SynthesisAssist":
                    continue
                if i % 60 == 0:
                    vm.globals().seconds += 1
                vm.globals().frame()
            self.session.tick(1)
        for line in self.session.logs:
            self.assertNotIn("applying the settings failed", line)
        for name in PINS:
            self.assertFalse(self.registry.entries[name].error, name)

    def check(self, token, active, online=False):
        for name, vm in self.vms.items():
            locale = "synth_locale" if name == "SynthesisAssist" else "ui_locale"
            code = PINS[name] if token == "fixed" else token
            choice = code if token == "fixed" else "auto"
            self.assertEqual(vm.eval(f"require('{locale}').current()"), code, name)
            self.assertEqual(vm.eval("require('modhub.client').get('language')"), choice, name)
            self.assertEqual(self.registry.loadData(name)["values"]["language"], choice, name)
            self.assertEqual(vm.eval("require('modhub.client').isActive()"), name in active, name)
            if self.registry.setOnline:
                self.assertEqual(vm.eval("require('modhub.client').online()"), online, name)

    def test_independent_language_and_master_switch_survive_a_restart(self):
        self.check("zh-Hans", PINS)
        for name, code in PINS.items():
            entry = self.registry.entries[name]
            self.assertTrue(entry.model.set(entry.model, "language", code))
            if name == "MinimapExplorer":
                entry.model.setActive(entry.model, False)
            self.registry.changed(entry, False)
        self.advance(130)
        active = set(PINS) - {"MinimapExplorer"}
        self.check("fixed", active)
        self.boot("ja")
        self.check("fixed", active)
        for name in PINS:
            entry = self.registry.entries[name]
            self.assertTrue(entry.model.set(entry.model, "language", "auto"))
            self.registry.changed(entry, False)
        self.advance(130)
        self.check("ja", active)

    def test_online_resume_preserves_disabled_client_and_visual_policy(self):
        r = self.registry
        if not r.setOnline:
            self.skipTest("This older Hub has no online guard")
        off = r.entries.GamePace
        off.model.setActive(off.model, False)
        r.changed(off, False)
        for screen, language in (("W_OnlineShop_ItemMenu_List_C", "fr"), ("W_NetworkMenu_C", "en")):
            for vm in self.vms.values():
                vm.globals().gameLanguage = language
            r.setOnline(screen)
            self.advance(130)
            self.check(language, set(), True)
            r.setPauseAll(False)
            self.advance()
            self.check(language, {"MinimapExplorer"}, True)
            r.setPauseAll(True)
            self.advance()
            self.check(language, set(), True)
            r.setOnline(None)
            self.advance()
            self.check(language, set(PINS) - {"GamePace"})
            self.assertFalse(r.loadData("GamePace").active)
