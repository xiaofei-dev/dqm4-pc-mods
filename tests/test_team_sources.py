"""Offline regression tests for the read-only team guide checker."""
import contextlib
from email.message import Message
from io import BytesIO, StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import check_team_sources as tool
sys.path.pop(0)

GW = "https://gamewith.jp/monsters4/594675"
G8 = "https://game8.jp/dqm4/851704"
BLOG = "https://ggene.site/dqm4/dqm4-rankma-bannou/"
STAMP = '<meta property="article:modified_time" content="2026-12-15T22:00:00+09:00">'
BODY = '<div id="article-body"><div>One</div>Two<img alt="Slime"></div>'


def team(key="daily", url=GW, checked="2026-12-15"):
    return {"id": key, "guide": url, "checked": checked}


class FetchTests(unittest.TestCase):
    @patch.object(tool, "build_opener")
    def test_allowlist(self, opener):
        for url in (GW, G8, BLOG, "https://ggene.site/dqm4/dqm4-online-renshou/"):
            self.assertIsNotNone(tool.GUIDE.fullmatch(url))
        for url in (GW + "#foo", GW + "?q=1", GW + "/", GW + "\n", G8 + "０",
                    GW.replace("https", "http"), GW.replace("jp", "jp.evil"),
                    GW.replace("jp", "jp@evil"), G8.replace("jp", "jp:8080"),
                    BLOG + "../", BLOG[:-1], BLOG.replace("rankma-bannou", "other")):
            with self.subTest(url=url), self.assertRaises(ValueError):
                tool.fetch(url)
        opener.assert_not_called()

    @patch.object(tool, "build_opener")
    def test_no_redirect(self, opener):
        self.assertIsNone(tool.NoRedirect().redirect_request(None, None, 302, "", {}, G8))
        stream = BytesIO()
        opener.return_value.open.side_effect = HTTPError(GW, 302, "Found", {}, stream)
        with self.assertRaisesRegex(ValueError, "302"):
            tool.fetch(GW)
        self.assertTrue(stream.closed)
        opener.assert_called_once_with(tool.NoRedirect)

    @patch.object(tool, "build_opener")
    def test_size_type_timeout_and_destination(self, opener):
        op = opener.return_value.open
        response = op.return_value.__enter__.return_value
        response.geturl.return_value = GW
        response.status = 200
        response.headers = Message()
        response.headers["Content-Type"] = "text/html; charset=UTF-8"
        response.read.return_value = "日".encode()
        self.assertEqual(tool.fetch(GW), "日")
        response.read.assert_called_once_with(tool.MAX_BYTES + 1)
        self.assertEqual(op.call_args.kwargs["timeout"], 8)
        with patch.object(tool, "MAX_BYTES", 2), self.assertRaisesRegex(ValueError, "size"):
            tool.fetch(GW)
        response.geturl.return_value = G8
        with self.assertRaisesRegex(ValueError, "response"):
            tool.fetch(GW)
        response.geturl.return_value = GW
        response.headers.replace_header("Content-Type", "image/png")
        with self.assertRaisesRegex(ValueError, "HTML"):
            tool.fetch(GW)


class GuideTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name) / "config.json"
        self.write(team())
        mock = patch.object(tool, "fetch", return_value=STAMP + BODY)
        self.fetch = mock.start()
        self.addCleanup(mock.stop)

    def write(self, *teams):
        self.config.write_text(json.dumps({"version": 1, "teams": teams}), encoding="utf-8")

    def run_tool(self, *options):
        original = self.config.read_bytes()
        with contextlib.redirect_stdout(StringIO()) as log:
            code = tool.main(["--config", str(self.config), "--json", *options])
        self.assertEqual(original, self.config.read_bytes())
        return code, json.loads(log.getvalue())

    def test_filter_duplicate_guide_and_site_dates(self):
        self.write(team(), team("two", checked="2026-12-14"), team("skip", G8))
        code, report = self.run_tool("--team", "daily", "--team", "two")
        self.fetch.assert_called_once_with(GW)
        self.assertEqual(code, 1)
        self.assertEqual([r["status"] for r in report["results"]], ["no_newer_date", "newer"])
        self.assertEqual(report["results"][0]["modified"], "2026-12-15")

    def test_invalid_config_or_filter_does_not_fetch(self):
        self.assertEqual(self.run_tool("--team", "missing")[0], 2)
        for teams in ([], [team(), team()], [team(url=GW + "?q")],
                      [team(checked="2026-11-31")], [team(checked="20261215")]):
            self.write(*teams)
            self.assertEqual(self.run_tool()[0], 2)
        self.fetch.assert_not_called()

    def test_site_markup(self):
        self.write(team("game8", G8), team("blog", BLOG))
        pages = {
            G8: '<time itemprop="dateModified" datetime="2026-12-10T09:19:10+09:00">'
                '</time><div class="archive-style-wrapper">one</div>',
            BLOG: '<script type="application/ld+json">not-json</script>'
                  '<script type="application/ld+json">{"@graph":[{"@type":"Article",'
                  '"dateModified":"2026-12-14T23:45:01+0900"}]}</script>'
                  '<section class="entry-content">two</section>',
        }
        self.fetch.side_effect = pages.__getitem__
        code, report = self.run_tool()
        self.assertEqual(code, 0)
        self.assertEqual([r["modified"] for r in report["results"]], ["2026-12-10", "2026-12-14"])
        self.assertTrue(all(r["sha256"] for r in report["results"]))

    def test_publication_only_invalid_date_and_network_error(self):
        self.write(team(), team("blog", BLOG), team("ok", G8))

        def pages(url):
            if url == GW:
                raise URLError("offline")
            if url == BLOG:
                return ('<time itemprop="datePublished" datetime="2026-12-10"></time>'
                        '<meta property="article:modified_time" content="2026-13-31">')
            return STAMP + BODY

        self.fetch.side_effect = pages
        code, report = self.run_tool()
        self.assertEqual(code, 2)
        self.assertEqual([r["status"] for r in report["results"]],
                         ["error", "unknown_date", "no_newer_date"])
        self.assertIn("offline", report["results"][0]["error"])

    def test_baseline_body_text_and_alt_ignore_surroundings(self):
        code, before = self.run_tool()
        self.assertEqual(code, 0)
        self.assertIsNone(before["results"][0]["changed"])
        baseline = self.config.with_name("previous.json")
        baseline.write_text(json.dumps(before), encoding="utf-8")
        for body, status, code in (
            ("menu" + BODY.replace("Two", " Two  <script>random()</script>") + "comments",
             "no_newer_date", 0),
            (BODY.replace("One", "Other"), "changed", 1),
            (BODY.replace("Slime", "Other"), "changed", 1),
            ("", "unknown_content", 2),
        ):
            self.fetch.return_value = STAMP + body
            actual, report = self.run_tool("--baseline", str(baseline))
            self.assertEqual(report["results"][0]["status"], status)
            self.assertEqual(actual, code)


if __name__ == "__main__":
    unittest.main()
