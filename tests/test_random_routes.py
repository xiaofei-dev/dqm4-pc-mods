"""Replayable pedigree, Monsterpedia and field checklist scenarios."""
from random import Random
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import FIXTURES, SYNTH_SCRIPTS
from random_cases import run_cases


class RandomRoutes(unittest.TestCase):
    def scenario(self, seed):
        lua = LuaRuntime()
        lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        lua.globals().roll = Random(seed).randint
        steps = []
        lua.globals().trace = steps.append
        try:
            result = lua.execute((FIXTURES / "random_routes.lua").read_text(encoding="ascii"))
        except Exception as error:
            raise AssertionError(f"{' -> '.join(steps)}\n{error}") from error
        return dict(result.items())

    def test_random_routes(self):
        run_cases("routes", self.scenario)
