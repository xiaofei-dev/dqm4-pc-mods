"""Interleave native input ticks and frame callbacks on the real build browser."""
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_mouse_panel


SCENARIO = (FIXTURES / "random_drags.lua").read_text(encoding="utf-8")


class RandomDragTests(unittest.TestCase):
    def test_drag_release(self):
        run_cases("drags", self.scenario)

    @staticmethod
    def scenario(seed):
        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel.vm.globals().scenarioSeed = seed
        panel.vm.execute("print=function() end")
        try:
            panel._run_widget_case(SCENARIO)
        except unittest.SkipTest:
            raise
        except Exception as error:
            raise AssertionError(f"drag seed {seed}, {panel.vm.globals().step}: {error}") from error
        return dict(panel.vm.globals().qaCounts.items())
