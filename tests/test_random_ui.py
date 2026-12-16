"""Mix keyboard, controller, single-click and modal transitions on real panels."""
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_mouse_panel
import test_training_ui

SCENARIO = (FIXTURES / "random_ui.lua").read_text(encoding="utf-8")


class RandomUiTests(unittest.TestCase):
    def test_panel_transitions(self):
        run_cases("ui", self.scenario)

    @staticmethod
    def scenario(seed):
        panel = test_mouse_panel.MousePanelTests()
        panel.setUp()
        panel.vm.globals().scenarioSeed = seed
        panel.vm.execute("print=function() end")
        panel._run_widget_case(test_training_ui.WIDGETS + SCENARIO)
        return dict(panel.vm.globals().qaCounts.items())
