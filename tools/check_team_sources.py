"""Check team guide dates, optionally comparing article text with an earlier --json report.

Read-only. Exit 0 for no updates detected, 1 for review needed, 2 for incomplete checks.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import date
import hashlib
from html.parser import HTMLParser
from http.client import HTTPException
import json
from pathlib import Path
import re
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener

DEFAULT_CONFIG = Path(__file__).resolve().parents[1] / "data" / "synthesis_teams.json"
MAX_BYTES = 4 * 1024 * 1024
TIMEOUT = 8
GUIDE = re.compile(
    r"https://(?:gamewith\.jp/monsters4/[0-9]+|game8\.jp/dqm4/[0-9]+|"
    r"ggene\.site/dqm4/dqm4-(?:online-renshou|rankma-bannou)/)"
)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(url):
    if not GUIDE.fullmatch(url):
        raise ValueError("guide URL not allowed")
    request = Request(url, headers={
        "User-Agent": "DQM4-SynthesisAssist/1 (team guide check)",
        "Accept-Encoding": "identity",
    })
    try:
        with build_opener(NoRedirect).open(request, timeout=TIMEOUT) as response:
            if response.geturl() != url or response.status != 200:
                raise ValueError("unexpected response URL or status")
            if response.headers.get_content_type() != "text/html":
                raise ValueError("expected HTML")
            data = response.read(MAX_BYTES + 1)
            if len(data) > MAX_BYTES:
                raise ValueError("guide exceeds size limit")
            return data.decode(response.headers.get_content_charset() or "utf-8")
    except HTTPError as exc:
        exc.close()
        raise ValueError(f"HTTP {exc.code} (redirects disabled)") from exc


class Article(HTMLParser):
    """Only use modification metadata. Never substitute a publication or comment date."""

    def __init__(self):
        super().__init__()
        self.modified = None
        self.body = None
        self.depth = 0
        self.text = []
        self.skip = None
        self.json_ld = False

    def record_date(self, value):
        if self.modified or not isinstance(value, str):
            return
        match = re.match(r"^([0-9]{4}-[0-9]{2}-[0-9]{2})(?:T| |$)", value)
        if match:
            try:
                self.modified = date.fromisoformat(match[1]).isoformat()
            except ValueError:
                pass

    def handle_starttag(self, tag, attrs):
        if self.skip:
            return
        a = {k: v or "" for k, v in attrs}
        if tag in ("style", "script", "noscript", "template", "iframe", "svg"):
            self.skip = tag
            self.json_ld = tag == "script" and a.get("type") == "application/ld+json"
            return
        if tag == "meta" and a.get("property") == "article:modified_time":
            self.record_date(a.get("content"))
        if tag in ("time", "meta") and a.get("itemprop") == "dateModified":
            self.record_date(a.get("datetime") or a.get("content"))

        # Exclude menus, comments and sidebars from the fingerprint.
        classes = a.get("class", "").split()
        if not self.body and (a.get("id") == "article-body" or
                              "archive-style-wrapper" in classes or "entry-content" in classes):
            self.body = tag
        if tag == self.body:
            self.depth += 1
        if self.depth and tag == "img":
            self.text.append(a.get("alt", ""))

    def handle_endtag(self, tag):
        if self.skip:
            if tag == self.skip:
                self.skip = None
                self.json_ld = False
        elif tag == self.body:
            self.depth -= 1
            if self.depth == 0:
                self.body = None

    def handle_data(self, data):
        if self.json_ld and not self.modified:
            try:
                obj = json.loads(data)
            except (ValueError, RecursionError):
                return
            if isinstance(obj, dict):
                obj = obj.get("@graph", [obj])
            if isinstance(obj, list):
                for item in obj:
                    if isinstance(item, dict) and item.get("@type") in (
                            "Article", "NewsArticle", "BlogPosting", "WebPage"):
                        self.record_date(item.get("dateModified"))
        elif self.depth and not self.skip:
            self.text.append(data)

    def digest(self):
        normalized = " ".join(" ".join(self.text).split())
        return hashlib.sha256(normalized.encode()).hexdigest() if normalized else None


def load_teams(config, selected):
    data = json.loads(config.read_text(encoding="utf-8-sig"))
    if not isinstance(data, dict) or data.get("version") != 1 or not isinstance(data.get("teams"), list):
        raise ValueError("expected a version 1 teams list")
    teams = {}
    for team in data["teams"]:
        if not isinstance(team, dict):
            raise ValueError("invalid team")
        key = team.get("id")
        if not isinstance(key, str) or not key.strip() or key in teams:
            raise ValueError("missing or duplicate team id")
        url = team.get("guide")
        if not isinstance(url, str) or not GUIDE.fullmatch(url):
            raise ValueError(f"{key}: guide URL not allowed")
        checked = team.get("checked")
        if not isinstance(checked, str) or date.fromisoformat(checked).isoformat() != checked:
            raise ValueError(f"{key}: expected checked date YYYY-MM-DD")
        teams[key] = dict(id=key, guide=url, checked=checked)
    if not teams:
        raise ValueError("empty team list")
    missing = set(selected) - teams.keys()
    if missing:
        raise ValueError("unknown team: " + ", ".join(sorted(missing)))
    return [team for key, team in teams.items() if not selected or key in selected]


def load_baseline(path):
    report = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(report, dict) or not isinstance(report.get("results"), list):
        raise ValueError("expected a previous --json report")
    return {r["guide"]: r["sha256"] for r in report["results"] if r.get("sha256")}


def inspect_guide(url):
    article = Article()
    try:
        article.feed(fetch(url))
        article.close()
        return dict(modified=article.modified, sha256=article.digest())
    except (OSError, HTTPException, ValueError, LookupError, AssertionError) as exc:
        return dict(modified=None, sha256=None, error=str(exc))


def check(teams, previous):
    urls = list(dict.fromkeys(t["guide"] for t in teams))
    with ThreadPoolExecutor(max_workers=3) as pool:
        pages = dict(zip(urls, pool.map(inspect_guide, urls)))
    results = []
    for team in teams:
        url = team["guide"]
        page = pages[url]
        old, new = previous.get(url), page["sha256"]
        changed = old != new if old and new else None
        if "error" in page:
            status = "error"
        elif not page["modified"]:
            status = "unknown_date"
        elif old and not new:
            status = "unknown_content"
        elif page["modified"] > team["checked"]:
            status = "newer"
        elif changed:
            status = "changed"
        else:
            status = "no_newer_date"
        results.append(dict(**team, **page, changed=changed, status=status))
    return results


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--team", action="append", default=[], metavar="ID",
                        help="limit to this team (repeatable)")
    parser.add_argument("--baseline", type=Path, help="earlier JSON report for text comparisons")
    parser.add_argument("--json", action="store_true", help="print a machine-readable report")
    args = parser.parse_args(argv)
    try:
        teams = load_teams(args.config, args.team)
        baseline = load_baseline(args.baseline) if args.baseline else {}
    except (OSError, ValueError, KeyError, AttributeError, TypeError) as exc:
        if args.json:
            print(json.dumps({"error": str(exc)}))
        else:
            print(f"Cannot check guides: {exc}")
        return 2

    results = check(teams, baseline)
    if args.json:
        print(json.dumps({"results": results}, indent=2))
    else:
        for r in results:
            change = {None: "uncompared", True: "changed", False: "same"}[r["changed"]]
            print(f"{r['id']}: {r['status']} | checked {r['checked']} | "
                  f"updated {r['modified'] or '?'} | text {change} | {r['guide']}",
                  r.get("error", ""))
    if any(r["status"] in ("error", "unknown_date", "unknown_content") for r in results):
        return 2
    return int(any(r["status"] in ("newer", "changed") for r in results))


if __name__ == "__main__":
    raise SystemExit(main())
