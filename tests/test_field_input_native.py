"""Native field input should not hide the recruit and name confirmation buttons."""
from pathlib import Path
import os
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES, MODS


class ScoutInput(unittest.TestCase):
    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_repeat_throw_and_result_input(self):
        with TemporaryDirectory() as stage:
            exe = Path(stage) / "field_input.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/std:c++17", "/UNDEBUG",
                            "/I" + str(MODS.parent / "native/GamePace"),
                            FIXTURES / "throw_gate.cpp", "/Fe:" + str(exe)], cwd=stage, check=True)
            subprocess.run([exe], cwd=stage, check=True)
