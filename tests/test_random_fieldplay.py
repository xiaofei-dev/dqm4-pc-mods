"""Play continuous field sessions against both the incremental and cold planners."""
from random import Random
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import FIXTURES, SYNTH_SCRIPTS
from random_cases import run_cases


class RandomFieldPlay(unittest.TestCase):
    def scenario(self, seed):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.globals().roll = Random(seed).randint
        trace = []
        vm.globals().step = trace.append
        source = (FIXTURES / "random_fieldplay.lua").read_text(encoding="ascii")
        try:
            counts = vm.execute(source, name="@random_fieldplay.lua")
        except Exception as error:
            raise AssertionError(f"{' > '.join(trace)}\n{error}") from error
        return dict(counts.items())

    def test_random_fieldplay(self):
        run_cases("fieldplay", self.scenario)
