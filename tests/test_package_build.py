"""Verify version metadata without replacing any release downloads."""
from contextlib import redirect_stdout
from hashlib import sha256
from importlib.util import module_from_spec, spec_from_file_location
from io import StringIO
import json
from pathlib import Path
from shutil import copytree, ignore_patterns
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
spec = spec_from_file_location("mod_packager", ROOT / "tools/package.py")
packager = module_from_spec(spec)
spec.loader.exec_module(packager)


class PackageBuildTests(unittest.TestCase):
    def setUp(self):
        workspace = TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.addCleanup(setattr, packager, "ROOT", packager.ROOT)
        packager.ROOT = self.root
        copytree(ROOT / "docs", self.root / "docs")

    def test_independent_archives_and_local_manifests(self):
        with redirect_stdout(StringIO()):
            for mod, (stem, _) in packager.MODS.items():
                copytree(ROOT / "mods" / mod, self.root / "mods" / mod, ignore=ignore_patterns("GUIDE.md"))
                packager.package(mod, False)
                packager.package(mod, True)
                archive, = (self.root / "packages").glob(f"{stem}-*.zip")
                manifest, = (self.root / "build/manifests").glob(f"{archive.stem}-build-*.json")
                data = json.loads(manifest.read_text("utf-8"))
                self.assertEqual(data["mod"], mod)
                self.assertEqual(data["archive"], archive.name)
                self.assertEqual(archive.name, packager.archive_name(stem, data["version"]))
                self.assertRegex(data["build"], r"^[0-9]{3}$")
                self.assertEqual(data["sha256"], sha256(archive.read_bytes()).hexdigest())
                with ZipFile(archive) as package:
                    self.assertEqual(data["files"], len(package.namelist()))
                    self.assertEqual(package.namelist()[0], f"{packager.INSTALL}/{mod}/enabled.txt")
                    entry = package.read(f"{packager.INSTALL}/{mod}/Scripts/main.lua").decode()
                    self.assertIn(f"{data['version']} build {data['build']} ", entry)
                    guide = package.read(f"{packager.INSTALL}/{mod}/GUIDE.md")
                    self.assertEqual(guide, (self.root / "docs" / (stem.lower() + ".md")).read_bytes())

                # ZIP comments alter the digest while keeping every file intact.
                with ZipFile(archive, "a") as package:
                    package.comment = b"changed"
                with self.assertRaisesRegex(ValueError, "local build manifest"):
                    packager.package(mod, True)
                manifest.unlink()
                packager.package(mod, True)
                self.assertFalse(manifest.exists())

    def test_launcher_requires_explicit_input_and_stays_separate(self):
        folder = self.root / "mods/PartySwap"
        copytree(ROOT / "mods/PartySwap", folder)
        with redirect_stdout(StringIO()):
            main, version, _ = packager.package("PartySwap", False)
            with ZipFile(main) as z:
                self.assertTrue(all(n.startswith(packager.INSTALL + "/PartySwap/") for n in z.namelist()))
                self.assertFalse(any(n.lower().endswith(".exe") for n in z.namelist()))
            before = main.read_bytes()
            binary = self.root / "fake.exe"
            binary.write_bytes(b"MZ" + "DQM4_LAUNCHER_ACTIVE".encode("utf-16-le"))
            optional = packager.picker(version, binary)
            with ZipFile(optional, "a") as z:
                z.writestr("settings.lua", "return {}")
            with self.assertRaises(ValueError):
                packager.picker(version)
            binary.write_bytes(b"wrong build")
            with self.assertRaises(ValueError):
                packager.picker(version, binary)
            (folder / "DQM4Launcher.exe").write_bytes(binary.read_bytes())
            with self.assertRaises(ValueError):
                packager.package("PartySwap", False)
            self.assertEqual(before, main.read_bytes())

    def test_localized_text_cannot_be_reintroduced_into_either_manual(self):
        folder = self.root / "mods/PartySwap"
        copytree(ROOT / "mods/PartySwap", folder)
        with redirect_stdout(StringIO()):
            path, version, _ = packager.package("PartySwap", False)
            original = path.read_bytes()
            for name in ("party-swap.md", "launcher.md"):
                with (self.root / "docs" / name).open("a", encoding="utf-8") as stream:
                    stream.write("\n\u4e2d\u6587\n")
            with self.assertRaisesRegex(ValueError, "use English"):
                packager.package("PartySwap", False)
            self.assertEqual(original, path.read_bytes())
            exe = self.root / "fake.exe"
            exe.write_bytes(b"MZ" + "DQM4_LAUNCHER_ACTIVE".encode("utf-16-le"))
            with self.assertRaisesRegex(ValueError, "use English"):
                packager.picker(version, exe)

    def test_stale_guide_and_unexpected_player_files_block_publication(self):
        with redirect_stdout(StringIO()):
            folder = self.root / "mods/GamePace"
            copytree(ROOT / "mods/GamePace", folder, ignore=ignore_patterns("GUIDE.md"))
            archive, _, build = packager.package("GamePace", False)
            original = archive.read_bytes()
            guide = self.root / "docs/game-pace.md"
            text = guide.read_text("utf-8")
            guide.write_text(text.replace("build " + build, "build 999"), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "guide"):
                packager.package("GamePace", False)
            for broken in (text.replace(packager.HUB_PAGE, "https://example.org"),
                           text + "\n[Install](https://github.com/xiaofei-dev/dqm4-mods#installation)",
                           text.replace("GamePace/Scripts/main.lua", "ModHub/Scripts/main.lua")):
                with self.subTest(guide=broken[-80:]):
                    guide.write_text(broken, encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, "public Mod Hub"):
                        packager.package("GamePace", False)
                    self.assertEqual(original, archive.read_bytes())
            guide.write_text(text, encoding="utf-8")
            (folder / "settings").mkdir()
            (folder / "settings/local.lua").write_text("return {}", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Unexpected runtime file"):
                packager.package("GamePace", False)
            self.assertEqual(original, archive.read_bytes())

    def test_inconsistent_or_ambiguous_startup_version_is_rejected(self):
        prefix = f"{packager.INSTALL}/GamePace/"
        files = {prefix + "enabled.txt": b"", prefix + "Scripts/pace_settings.lua": b'version="1.0.0"'}
        tag = b'print("[GamePace] 1.0.0 build 003 loaded.")\n'
        for entry in (tag.replace(b"1.0.0", b"1.0.1"), tag + tag, tag.replace(b"003", b"3")):
            with self.subTest(entry=entry), self.assertRaisesRegex(ValueError, "startup build"):
                files[prefix + "Scripts/main.lua"] = entry
                packager.release_identity("GamePace", files)
