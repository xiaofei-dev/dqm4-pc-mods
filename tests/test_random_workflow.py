"""Mix real F6/F9 input, selection, settings, confirmation and navigation in one VM."""
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_batch_review_entry


SCENARIO = (FIXTURES / "random_workflow.lua").read_text(encoding="utf-8")


class RandomWorkflowTests(unittest.TestCase):
    def test_multiple_detours_before_confirmation(self):
        run_cases("workflow", self.scenario)

    @staticmethod
    def scenario(seed):
        base = test_batch_review_entry.BatchReviewEntryTests()
        try:
            vm = base.fixture(mouse=True)
            vm.globals().scenarioSeed = seed
            return dict(vm.execute(SCENARIO, name="@random_workflow.lua").items())
        finally:
            base.doCleanups()
