"""Exercise production mating-option reads without loading a game or a save."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS


class NativeMatingOptions(unittest.TestCase):
    def test_shipped_reader_preserves_roster_exports(self):
        dll = SYNTH_SCRIPTS / "synthesis_roster.dll"
        image = dll.read_bytes()
        for name in (b"roster_snapshot", b"roster_scout_snapshot", b"roster_pairs", b"roster_skills",
                     b"roster_skill_caps", b"synthesis_mating_options"):
            self.assertIn(name + b"\0", image)
        self.assertIn(b"?IsInGameThread@Unreal@", image)
        self.assertIn(b"unsupported mating settings layout\0", image)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_only_mating_flags_apply_and_invalid_reads_fail_closed(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "mating_options.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/EHsc", "/std:c++20", "/UNDEBUG",
                            "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "mating_options.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
