"""Validate the reviewed records, patch workflow and actual generated Lua."""
from contextlib import redirect_stdout
from copy import deepcopy
from io import StringIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from lupa.lua54 import LuaRuntime

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import synthesis_teams as tool
sys.path.pop(0)


class TeamCatalogTests(unittest.TestCase):
    def setUp(self):
        self.doc = tool.read(tool.DEFAULT_CONFIG)
        self.one = next(t for t in self.doc["teams"] if t["id"] == "twincast")

    def test_generated_file_matches_and_new_presets_keep_the_original(self):
        lua = tool.render(self.doc)
        self.assertEqual(tool.OUTPUT.read_text("utf8"), lua)
        self.assertEqual(tool.DEFAULT_CONFIG.read_text("utf8"), tool.document(self.doc))
        teams = LuaRuntime().execute(lua)
        for slot in [3, 4]:
            self.assertEqual(teams.daily.members[slot].skills[1], "インテリ")
            self.assertEqual(teams.twincast.members[slot].skills[1], "ソーサラー")
            self.assertEqual(teams.twincast.members[slot].focus, 2)
            self.assertEqual(teams.twincast.members[slot].traits[2], 225)
        self.assertEqual(teams.buon.members[1].size, "L")
        self.assertEqual(teams.estark.members[1].skills[1], "爆発の極意")
        self.assertEqual(teams.insight.members[1].skills[1], "剣闘士")

    def test_partial_review_and_explicit_publish_are_idempotent(self):
        with tempfile.TemporaryDirectory() as folder, redirect_stdout(StringIO()) as log:
            config, target, changes = [Path(folder) / k for k in ("db.json", "team_catalog.lua", "update.json")]
            config.write_bytes(tool.DEFAULT_CONFIG.read_bytes())
            before = config.read_bytes()
            new = deepcopy(self.one)
            new["id"] = "testteam"
            new["title"]["en"] = 'Quote " and slash \\ test'
            self.one["adapted"] = True
            changes.write_text(tool.document(dict(version=1, teams=[self.one, new])), "utf8")
            with patch.object(tool, "DEFAULT_CONFIG", config), patch.object(tool, "OUTPUT", target):
                args = ["import-json", str(changes)]
                self.assertEqual(tool.main(args), 0)
                self.assertIn("testteam", log.getvalue())
                self.assertFalse(target.exists())
                self.assertEqual(config.read_bytes(), before)
                self.assertEqual(tool.main(args + ["--write"]), 0)
                after = config.read_bytes()
                self.assertEqual(tool.main(args + ["--write"]), 0)
                self.assertEqual(config.read_bytes(), after)
                self.assertEqual(tool.main(["check"]), 0)
                result = LuaRuntime().execute(target.read_text("utf8"))
                self.assertEqual(result.testteam.title.en, new["title"]["en"])
                self.assertTrue(result.twincast.adapted)
                self.assertEqual(len(result), len(self.doc["teams"]) + 1)
                self.assertEqual([t for t in tool.read(config)["teams"] if t["id"] != "testteam"], self.doc["teams"])

    def test_bad_patch_never_replaces_live_data(self):
        for change in [
            lambda t: t.update(id="team?"),
            lambda t: t.update(guide="https://gamewith.jp.evil/monsters4/563309"),
            lambda t: t.update(checked="2025-02-31"),
            lambda t: t["title"].pop("ja"),
            lambda t: t["tip"].update(en="{a99999}"),
            lambda t: t["tip"].update(en="{5}"),
            lambda t: t["members"][0].update(size="L"),
            lambda t: t["members"][0].update(species="fake"),
            lambda t: t["members"][0].update(skills=["戦鬼"] * 3),
            lambda t: t["members"][0].update(focus="luck"),
            lambda t: t["members"][0].update(traits=[225, 225]),
            lambda t: t["members"][0].update(unknown=1),
        ]:
            entry = deepcopy(self.one)
            change(entry)
            with self.subTest(change=change), self.assertRaises(ValueError):
                tool.merge(self.doc, {"version": 1, "teams": [entry]})
        with self.assertRaisesRegex(ValueError, "duplicate id"):
            tool.validate({"version": 1, "teams": [self.one, self.one]})
        with self.assertRaisesRegex(ValueError, "duplicate JSON"):
            tool.unique([("id", "a"), ("id", "b")])

    def test_import_rejects_copied_descriptions_but_accepts_shared_names(self):
        entry = deepcopy(self.one)
        entry["title"]["fr"] = entry["title"]["en"]
        tool.validate(dict(version=1, teams=[entry]))
        entry["tip"]["fr"] = entry["tip"]["en"]
        with self.assertRaisesRegex(ValueError, "copied description"):
            tool.merge(self.doc, dict(version=1, teams=[entry]))
        entry["tip"]["fr"] = "首轮先加强队友，之后用魔法攻击敌方全体。"
        with self.assertRaisesRegex(ValueError, "wrong language"):
            tool.validate(dict(version=1, teams=[entry]))
        entry["tip"]["fr"] = self.one["tip"]["fr"]
        role = next(dict(m["role"]) for t in self.doc["teams"] for m in t["members"] if isinstance(m["role"], dict))
        role.update(en="Defend your allies and restore their health.", de="Defend your allies and restore their health!")
        entry["members"][0]["role"] = role
        with self.assertRaisesRegex(ValueError, "copied description"):
            tool.validate(dict(version=1, teams=[entry]))
