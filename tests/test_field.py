"""Exercise map rendering and offline travel against simulated engine state."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import FIXTURES, MAP_SCRIPTS, PACE_SCRIPTS


class FieldTests(unittest.TestCase):
    def test_missing_or_incomplete_hub_stops_before_game_callbacks(self):
        for scripts in (PACE_SCRIPTS, MAP_SCRIPTS):
            required = ("register", "onApply", "tick", "connected" if scripts == PACE_SCRIPTS else "status")
            incomplete = ["return {" + ",".join(f"{key}=function() end" for key in required if key != missing)
                          + "}" for missing in required]
            for client in ("error('missing')", "return {}", "return true", *incomplete):
                with self.subTest(mod=scripts.parent.name, client=client):
                    vm = LuaRuntime()
                    vm.execute("package.preload['modhub.client'] = function() " + client + " end")
                    vm.execute("print = function(text) log = text end")
                    vm.execute((scripts / "main.lua").read_text(encoding="utf-8"))
                    self.assertIn("Mod Hub is required", vm.globals().log)

    def test_optional_legacy_store_never_blocks_game_pace_registration(self):
        for source in ("error('missing')", "return true", "return {readFile=function() end}"):
            with self.subTest(store=source):
                vm = LuaRuntime()
                vm.globals().scripts = PACE_SCRIPTS.as_posix()
                vm.execute("package.path=scripts..'/?.lua;'..package.path")
                vm.execute("package.preload['mh.store']=function() " + source + " end")
                vm.execute("""
                    local settings=require('pace_settings')
                    assert(settings.schema.id=='GamePace' and not settings.inheritedSchema('unused/'))
                """)

    def run_fixture(self, scripts, name):
        vm = LuaRuntime()
        vm.globals().scripts = scripts.as_posix()
        vm.execute("package.path = scripts .. '/?.lua;' .. package.path")
        vm.execute("print = function() end")
        fixture = FIXTURES / name
        vm.execute(fixture.read_text(encoding="utf-8"), name=name)

    def test_full_map_zoom_pan_and_clipping(self):
        self.run_fixture(MAP_SCRIPTS, "full_map.lua")

    def test_forest_floor_filter_and_stacked_paths(self):
        self.run_fixture(MAP_SCRIPTS, "forest_layers.lua")

    def test_mimic_visibility_after_combat_and_streaming(self):
        self.run_fixture(MAP_SCRIPTS, "mimic.lua")

    def test_zoom_travel_acceleration_and_clock_restoration(self):
        self.run_fixture(PACE_SCRIPTS, "zoom_travel.lua")

    def test_battle_clock_on_reentry_and_world_changes(self):
        self.run_fixture(PACE_SCRIPTS, "battle_clock.lua")

    def test_local_fast_results_and_online_master_roulette(self):
        self.run_fixture(PACE_SCRIPTS, "battle_results.lua")

    def test_encounter_travel_with_expired_and_reused_players(self):
        self.run_fixture(PACE_SCRIPTS, "encounter_recovery.lua")

    def test_scout_retry_and_running_after_travel(self):
        self.run_fixture(PACE_SCRIPTS, "pace_recovery.lua")

    def test_minimap_canvas_replacement_and_zoom_fallback(self):
        self.run_fixture(MAP_SCRIPTS, "map_view.lua")

    def test_marker_clipping_and_visibility_after_rotation(self):
        self.run_fixture(MAP_SCRIPTS, "map_pins.lua")

    def test_actor_discovery_across_proxy_and_physical_worlds(self):
        self.run_fixture(MAP_SCRIPTS, "map_items.lua")
