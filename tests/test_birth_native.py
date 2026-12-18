"""Run the production placement policy offline with synthetic party slots."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS


class NativeBirthPlacement(unittest.TestCase):
    def test_shipped_controller_reports_verified_destinations(self):
        dll = (SYNTH_SCRIPTS / "synthesis_controller.dll").read_bytes()
        for status in (b"birth_finished_party", b"birth_finished_reserve", b"unexpected team change during birth"):
            self.assertIn(status + b"\0", dll)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_verified_child_and_team_compaction_after_parent_removal(self):
        with TemporaryDirectory() as stage:
            exe = Path(stage) / "birth_placement.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/EHsc", "/std:c++20", "/UNDEBUG",
                            "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "birth_placement.cpp", "/Fe:" + str(exe)], cwd=stage, check=True)
            subprocess.run([exe], cwd=stage, check=True, timeout=20)
