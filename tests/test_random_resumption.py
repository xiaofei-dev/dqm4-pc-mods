"""Play one interrupted synthesis campaign across two isolated Lua states."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime, lua_type

from mod_paths import FIXTURES, SYNTH_SCRIPTS
from random_cases import run_cases

SOURCE = (FIXTURES / "random_resumption.lua").read_text("utf8")


def plain(value):
    """Carry only game data and independent expectations across the restart."""
    if lua_type(value) == "table":
        return {k: plain(v) for k, v in value.items()}
    return value


class RandomResumptionTests(unittest.TestCase):
    def scenario(self, seed):
        steps = []
        save = None
        with TemporaryDirectory() as folder:
            for phase in ("initial", "restart"):
                vm = LuaRuntime()
                vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
                vm.globals().seed = seed
                vm.globals().path = (Path(folder) / "campaign").as_posix()
                vm.globals().step = steps.append
                if save is not None:
                    vm.globals().save = vm.table_from(save, recursive=True)
                try:
                    save = plain(vm.execute(SOURCE, name="@random_resumption.lua"))
                except Exception as error:
                    raise AssertionError(
                        f"seed={seed}, {phase}, {' > '.join(steps)}\n{error}"
                    ) from error
        return save

    def test_mixed_resumption(self):
        run_cases("resumption", self.scenario)
