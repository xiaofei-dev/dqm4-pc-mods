"""Offline randomized build assignment, graduation, rebuild and training checks."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES
from random_cases import run_cases
import test_build_peak


class RandomBuildTests(unittest.TestCase):
    def scenario(self, seed):
        if not hasattr(self, "simulate"):
            test_build_peak.PeakTests.setUp(self)
            fixture = FIXTURES / "random_builds.lua"
            self.simulate = self.vm.execute(fixture.read_text(encoding="utf-8"), name="@" + fixture.name)
        with TemporaryDirectory() as folder:
            try:
                return dict(self.simulate(seed, (Path(folder) / "build").as_posix()))
            except Exception as error:
                raise AssertionError(f"build seed {seed}, {self.vm.globals().phase}: {error}") from error

    def test_random_builds(self):
        run_cases("builds", self.scenario)
