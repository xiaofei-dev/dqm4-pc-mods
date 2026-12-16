"""Favorite approval applies only to the two checked parents of this request."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES, MODS


@unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
class FavoriteParentTests(unittest.TestCase):
    def test_parent_selection_and_recheck(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "favorite_parent.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "favorite_parent.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
