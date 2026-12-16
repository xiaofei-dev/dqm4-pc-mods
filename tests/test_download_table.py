"""A passing release audit must identify the files in the main download table."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from check_release import check_download


class DownloadTable(unittest.TestCase):
    def test_old_release_cannot_be_hidden_by_a_correct_link_in_prose(self):
        row = "| [Game Pace](docs/game-pace.md) | [1.0.5 ZIP](packages/Game-Pace-1.0.5.zip) |"
        check_download(row, "Game-Pace", "1.0.5")
        link = "[1.0.5 ZIP](packages/Game-Pace-1.0.5.zip)"
        for wrong in (row.replace("1.0.5", "1.0.3") + "\n" + link, row + "\n" + link,
                      row.replace("game-pace.md", "party-swap.md"), link):
            with self.assertRaises(ValueError):
                check_download(wrong, "Game-Pace", "1.0.5")
