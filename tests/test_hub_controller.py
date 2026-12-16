"""Drive the installed Hub's actual Lua menu, pad reader and settings model offline."""
import os
from pathlib import Path
import sys
import unittest

from mod_paths import FIXTURES, MODS

sys.path.insert(0, str(MODS.parent / "tools"))
from check_hub_languages import boot, LANGUAGES, LABELS

HUB = os.environ.get("DQM4_HUB_SCRIPTS")


@unittest.skipUnless(HUB, "Set DQM4_HUB_SCRIPTS to Mod Hub's Scripts folder")
class HubController(unittest.TestCase):
    def open_menu(self, name, code, shared=False):
        scripts = Path(HUB).resolve()
        modules = ("menu", "ui", "model", "pad", "format")
        if (scripts / "mh/display_language.lua").is_file():
            modules += ("display_language", "display_text", "game_language")
        vm = boot(MODS / name)
        # Lua's Windows fopen may not handle a non-ASCII installation path.
        preload = vm.eval("function(k,src) package.preload[k]=assert(load(src,'@'..k)) end")
        for part in modules:
            preload("mh." + part, (scripts / "mh" / (part + ".lua")).read_text("utf-8-sig"))
        # Make language changes exercise a real mix of saved values, including
        # switches and sliders on different pages. Keep the dependent rows on.
        if not shared:
            custom = ({"zoom": 1.8, "mapChests": False} if name == "MinimapExplorer" else
                      {"movement.runSpeed": 2.2, "moveWhileScouting": True})
            for key, value in custom.items():
                vm.globals()["values"][key] = value
        vm.globals().selectLanguage(code)
        vm.globals().roomSource = (MODS / "SynthesisAssist/Scripts/room_view.lua").read_text("utf-8")
        vm.globals().actionSource = (MODS / "SynthesisAssist/Scripts/mating_actions.lua").read_text("utf-8")
        vm.globals().testSharedPad = shared
        vm.globals().hasTabAliases = "localizedTabs" in (scripts / "mh/model.lua").read_text("utf-8-sig")
        return vm.execute((FIXTURES / "hub_controller.lua").read_text(encoding="utf-8"))

    def exercise(self, name):
        for code in LANGUAGES:
            with self.subTest(mod=name, language=code):
                self.open_menu(name, code)

    def test_field_mods_restore_localized_help_and_switches_after_cold_restart(self):
        model_source = (Path(HUB) / "mh/model.lua").read_text("utf-8-sig")
        format_source = (Path(HUB) / "mh/format.lua").read_text("utf-8-sig")

        def fresh(name):
            vm = boot(MODS / name)
            vm.globals().source = model_source
            vm.globals().formatter = format_source
            vm.execute("package.preload['mh.format']=assert(load(formatter,'@mh.format'))")
            vm.execute("Model=assert(load(source,'@mh.model'))()")
            self.assertEqual(vm.globals().schema.options[1].label, "Language")
            return vm

        for name, custom in (
            ("GamePace", {"rulaEnabled": False, "scoutEnabled": False, "moveWhileScouting": True,
                          "movement.runSpeed": 2.2}),
            ("MinimapExplorer", {"medals": True, "chests": False, "mapMedals": False,
                                 "mapChests": True, "zoom": 1.8, "mapIconSize": 2.75}),
        ):
            for code in LANGUAGES:
                with self.subTest(mod=name, language=code):
                    first = fresh(name)
                    first.globals().selectLanguage(code)
                    first.globals().valuesToSet = first.table_from(dict(custom, language=code))
                    saved = first.execute("""
                        local m=Model.new(assert(Model.check(schema)))
                        for id,v in pairs(valuesToSet) do m:set(id,v) end
                        return m:dump().values
                    """)
                    expected = {d.id: d.help for d in first.globals().schema.options.values()}
                    second = fresh(name)
                    second.globals().stored = second.table_from(dict(saved.items()))
                    loaded = second.execute("""
                        local m=Model.new(assert(Model.check(schema)),{active=false,values=stored})
                        local p=m:payload()
                        assert(not p.active)
                        apply(p.values,p.active)
                        m=Model.new(assert(Model.check(schema)),m:dump())
                        assert(not m.state.active)
                        local values=m:payload().values
                        m:resetToGame()
                        assert(m:get('language')==stored.language)
                        return values
                    """)
                    self.assertEqual(second.globals().schema.options[1].label, LABELS[code])
                    self.assertEqual({d.id: d.help for d in second.globals().schema.options.values()}, expected)
                    self.assertEqual(loaded.language, code)
                    for key, value in custom.items():
                        self.assertEqual(loaded[key], value)

    def shared_pad(self, *, hub_first=True, submitted=None):
        import test_pad_entry

        synth = test_pad_entry.PadEntryTests()
        self.addCleanup(synth.doCleanups)
        synth.setUp()
        if submitted is not None:
            synth.vm.globals().submitted = submitted
            synth.vm.execute("""
                openPreview()
                keys[9](); P.confirm(ui,true); frame(0,16)
                assert(started==1 and observed and #backupCalls==2 and not observed.stopAfter)
                assert((observed.job.state=='waiting')==submitted)
            """)
        hub = self.open_menu("GamePace", "zh-Hans", shared=True)
        synth.vm.globals().checkHub = lambda discover: hub.visible(discover)
        synth.vm.execute("require('room_view').hubVisible=function(_,d) return checkHub(d) end")
        readers = (hub.frame, synth.vm.globals().frame)
        if not hub_first:
            readers = readers[::-1]

        def sample(mask, frames=5):
            for _ in range(frames):
                for reader in readers:
                    reader(mask)

        def tap(mask, frames=5):
            sample(mask, frames)
            sample(0, 12)

        sample(0, 12)
        self.assertTrue(hub.open() and hub.active())
        return synth, hub, tap

    def test_shared_pad_only_drives_the_front_menu(self):
        synth, hub, tap = self.shared_pad()
        tap(0x40, 64)  # Even a full L3 hold belongs to the Hub.
        tap(0x1000)  # A opens Game Pace
        tap(0x1000)  # A toggles Game Pace in the temporary store
        self.assertFalse(hub.active())
        self.assertTrue(synth.vm.eval("starts==0 and #events==0 and backupGates==0"))
        tap(0x2000)  # B returns to the list
        tap(0x2000)  # B closes the Hub
        self.assertFalse(hub.open())
        tap(0x40)
        self.assertTrue(synth.vm.eval("starts==0 and not ui"))
        tap(0x40, 64)
        self.assertTrue(synth.vm.eval("starts==2 and ui.model.screen=='preview' and #events==0 and backupGates==0"))

    def test_hub_back_release_does_not_stop_an_underlying_batch(self):
        # Both VMs see the same B release. The Hub can already be closed
        # by the time the batch polls it, depending on the game tick order.
        for hub_first in (True, False):
            for submitted in (False, True):
                with self.subTest(hub_first=hub_first, submitted=submitted):
                    synth, hub, tap = self.shared_pad(hub_first=hub_first, submitted=submitted)
                    tap(0x2000)
                    self.assertFalse(hub.open())
                    self.assertTrue(synth.vm.eval("#backupCalls==2 and not observed.stopAfter"))
                    tap(0x2000)  # A new B gesture after returning to neutral must still work.
                    if submitted:
                        self.assertTrue(synth.vm.eval("#backupCalls==2 and observed.stopAfter"))
                    else:
                        self.assertTrue(synth.vm.eval(
                            r"#backupCalls==3 and backupCalls[3]:find('end\tcancelled\t',1,true)~=nil"))

    def test_game_pace_dpad(self):
        self.exercise("GamePace")

    def test_map_dpad(self):
        self.exercise("MinimapExplorer")
