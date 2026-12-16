"""Replayable batch confirmation, interrupted execution and F5 recovery."""
from pathlib import Path
from random import Random
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import FIXTURES, SYNTH_SCRIPTS
from random_cases import run_cases
import test_batch_review_entry


class RandomBatchTests(unittest.TestCase):
    def scenario(self, seed):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.globals().seed = seed
        vm.globals().trace = vm.table()
        with TemporaryDirectory() as tmp:
            vm.globals().file = (Path(tmp) / "resume").as_posix()
            fixture = FIXTURES / "random_batches.lua"
            try:
                counts = dict(vm.execute(fixture.read_text("utf8"), name="@random_batches.lua"))
            except Exception as error:
                steps = " > ".join(vm.globals().trace.values())
                raise AssertionError(f"seed={seed}, {steps}\n{error}") from error

        # The full main.lua fixture loads every menu. Sample it independently
        # of the driver's injection point to keep large campaigns practical.
        if seed % 5 == 0:
            counts.update(self.exercise_menu(seed))
        return counts

    def exercise_menu(self, seed):
        rng = Random(seed)
        mouse = bool(rng.getrandbits(1))
        backup = bool(rng.getrandbits(1))
        change = rng.choice(["save", "individual", "points", "options", "none"])
        resume = bool(rng.getrandbits(1))
        cancel = rng.randrange(4)
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        try:
            vm = fixture.fixture(mouse=mouse, auto_backup=backup)
            vm.globals().change = change
            vm.globals().resume = resume
            vm.globals().cancel = cancel
            vm.execute("""
                identifyPreview()
                if resume then
                    recoveryEnabled=true
                    keys[5]()
                    assert(started==0 and #backupCalls==0)
                    keys[6]()
                    retrieve()
                end
                for i=1,cancel do
                    keys[9]()
                    keys[8]()
                    assert(started==0 and #backupCalls==0)
                end
                keys[9]()
                assert(started==0 and #backupCalls==0)
                if change=='options' then
                    require('roster').matingOptions=function() return '01' end
                elseif change~='none' then replaceIdentity(change) end
                if mouse then P.confirm(ui,true) else keys[13]() end
                if change=='none' then
                    assert(started==1 and #consumed==(resume and 1 or 2))
                    assert(consumed[1].a==(resume and 'c' or 'a'))
                    assert(#backupCalls==2 and backupCalls[1]:match(initialAutoBackup and '^stage' or '^history'))
                    keys[8]()
                else
                    keys[13]()
                    assert(started==0 and #backupCalls==0)
                end
            """)
        except Exception as error:
            raise AssertionError(
                f"seed={seed}, F6, F5 resume={resume}, F9/F8 x{cancel}, "
                f"F9 change={change}, mouse={mouse}, backup={backup}\n{error}"
            ) from error
        finally:
            fixture.doCleanups()
        return {"ui_mouse" if mouse else "ui_keyboard": 1, "ui_resume": int(resume),
                "ui_cancel": cancel, "ui_" + change: 1}

    def test_random_batches(self):
        run_cases("batches", self.scenario)
