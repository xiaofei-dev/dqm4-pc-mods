"""Mixed automatic and manual training through the shipped Lua roster adapter."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_build_peak


class RandomAftercareTests(unittest.TestCase):
    def scenario(self, seed):
        if not hasattr(self, "simulate"):
            test_build_peak.PeakTests.setUp(self)
            fixture = FIXTURES / "random_aftercare.lua"
            self.simulate = self.vm.execute(fixture.read_text(encoding="utf-8"), name="@" + fixture.name)
        with TemporaryDirectory() as folder:
            try:
                return dict(self.simulate(seed, (Path(folder) / "prefs").as_posix()))
            except Exception as error:
                raise AssertionError(f"aftercare seed {seed}, {self.vm.globals().phase}: {error}") from error

    def test_mixed_training(self):
        run_cases("aftercare", self.scenario)
