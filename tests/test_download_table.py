"""A passing release audit must identify the files in the main download table."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from check_release import check_document_revision, check_download, check_links


class DownloadTable(unittest.TestCase):
    def test_document_revisions_keep_published_downloads_distinct(self):
        row = "| [Party Swap](docs/party-swap.md) | [1.1.12 ZIP](packages/Party-Swap-1.1.12-docs.1.zip) |"
        check_download(row, "Party-Swap", "1.1.12")
        with self.assertRaises(ValueError):
            check_download(row.replace("-docs.1", ""), "Party-Swap", "1.1.12")
        check_download(row.replace("1.1.12-docs.1", "1.1.13").replace("1.1.12", "1.1.13"),
                       "Party-Swap", "1.1.13")

    def test_only_the_manual_may_differ_in_a_document_revision(self):
        with TemporaryDirectory() as temp:
            base = Path(temp) / "Example-1.0.0.zip"
            revised = base.with_name("Example-1.0.0-docs.1.zip")

            def write(path, manual, payload):
                with ZipFile(path, "w") as archive:
                    archive.writestr("guide.md", manual)
                    for entry, data in payload.items():
                        archive.writestr(entry, data)

            write(base, "Old", {"main.lua": "return true"})
            write(revised, "Updated", {"main.lua": "return true"})
            check_document_revision(revised, "Example", "1.0.0", "guide.md")
            for changed in ({}, {"main.lua": "return false"}, {"main.lua": "return true", "extra": ""}):
                with self.subTest(changed=changed), self.assertRaises(ValueError):
                    write(revised, "Updated", changed)
                    check_document_revision(revised, "Example", "1.0.0", "guide.md")

    def test_nested_engineering_pages_are_checked_but_locale_data_is_separate(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            folder = root / "docs" / "acceptance"
            folder.mkdir(parents=True)
            (root / "mods").mkdir()
            (root / "mods" / "locale.lua").write_text("return '\u4e2d\u6587'", encoding="utf-8")
            guide = folder / "review.md"
            guide.write_text("# Review\n\nLanguage codes include zh-Hans and ja.", encoding="utf-8")
            check_links(root)
            guide.write_text("# Review\n\n\u4e2d\u6587", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "review.md:3: use English"):
                check_links(root)

    def test_old_release_cannot_be_hidden_by_a_correct_link_in_prose(self):
        row = "| [Game Pace](docs/game-pace.md) | [1.0.5 ZIP](packages/Game-Pace-1.0.5.zip) |"
        check_download(row, "Game-Pace", "1.0.5")
        link = "[1.0.5 ZIP](packages/Game-Pace-1.0.5.zip)"
        for wrong in (row.replace("1.0.5", "1.0.3") + "\n" + link, row + "\n" + link,
                      row.replace("game-pace.md", "party-swap.md"), link):
            with self.assertRaises(ValueError):
                check_download(wrong, "Game-Pace", "1.0.5")
