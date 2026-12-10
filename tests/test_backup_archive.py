"""Check the native fixture ZIP with an independent archive reader."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile


def check(executable):
    with TemporaryDirectory() as temp:
        base = Path(temp) / "测试备份"
        base.mkdir()
        subprocess.run([executable, str(base)], check=True)
        root = base / "fixture-appdata" / "Backup"
        with ZipFile(root / "latest.zip") as archive:
            assert archive.testzip() is None
            assert set(archive.namelist()) == {
                "Steam/1234/system.sav",
                "Steam/1234/default_slot.sav",
                "Steam/1234/slot/別のスロット.sav",
                "batch.tsv",
            }
            assert archive.read("Steam/1234/default_slot.sav") == b"save-B"
            assert archive.read("Steam/1234/system.sav") == b"options"
            assert archive.read("Steam/1234/slot/別のスロット.sav") == b"extra"
            manifest = archive.read("batch.tsv").decode("utf8")
            assert "history_file\tHistory/107.tsv" in manifest
            assert all(line.endswith("Z") for line in manifest.splitlines() if line.startswith("save\t"))
        records = root / "History"
        assert {p.name for p in records.iterdir()} == {"101.tsv", "103.tsv", "107.tsv"}
        history_only = (records / "103.tsv").read_text("utf8")
        assert "save_backup\toff" in history_only and "born\tmonster-c" in history_only
        assert "\nsave\t" not in history_only and "end\tdone" in history_only
        assert not list((base / "no-saves" / "Backup").glob("*.zip"))
        assert "born\tmonster-a" in (records / "101.tsv").read_text("utf8")
        latest = (records / "107.tsv").read_text("utf8")
        assert latest.startswith(manifest) and "end\tdone" in latest
        assert len(list(root.glob("*.zip"))) == 1


class NativeBackupTests(unittest.TestCase):
    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"),
                         "requires a Windows Visual Studio Developer Command Prompt")
    def test_rolling_archive_and_history(self):
        fixture = Path(__file__).resolve().parents[1] / "native/SynthesisAssist/backup_fixture.cpp"
        with TemporaryDirectory() as build:
            exe = Path(build) / "backup_fixture.exe"
            subprocess.run(["cl", "/nologo", "/O2", "/W4", "/MD", "/EHsc", "/std:c++latest",
                            "/utf-8", str(fixture), "/Fe:" + str(exe)], cwd=build, check=True)
            check(exe)


if __name__ == "__main__":
    if len(sys.argv) == 2 and Path(sys.argv[1]).is_file():
        check(Path(sys.argv[1]).resolve())
    else:
        unittest.main()
