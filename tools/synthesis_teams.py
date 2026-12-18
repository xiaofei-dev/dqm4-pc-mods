"""Validate reviewed team data and compile it to an offline Lua module."""
import argparse
from datetime import date
from difflib import unified_diff
import json
from pathlib import Path
import re
from tempfile import NamedTemporaryFile

from check_team_sources import DEFAULT_CONFIG, GUIDE

SCRIPTS = DEFAULT_CONFIG.parents[1] / "mods/SynthesisAssist/Scripts"
OUTPUT = SCRIPTS / "team_catalog.lua"
LANGS = set("zh-Hans zh-Hant en ja ko fr de it es".split())
MODES = ("coop", "pve", "pvp")
FOCUS = ("hp", "mp", "atk", "def", "agi", "wis")
# Opposing stats draw points from disjoint families. With four different
# grandparent families their scores always add up to twelve.
OPPOSITE = {"hp": "def", "mp": "wis", "atk": "agi", "def": "hp", "agi": "atk", "wis": "mp"}
CROWNS = set("life magic strength wisdom agility impulse fortitude".split())
# Only traits already verified craftable and translated in team_accessories.
TRAITS = {8, 10, 16, 17, 22, 29, 37, 40, 78, 91, 95, 96, 97, 98, 116, 121, 122, 202,
          203, 225, 226, 227, 228, 230, 231, 232, 233, 245, 249, 257, 265, 266}
# Original localized tactics refer to specific member positions.
TEMPLATES = {2: "kandar rider break debuff echo rebirth stun",
             3: "argon cover counter reflect", 4: "daily sustain rush scout arena fast duo"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate JSON field {key}")
        result[key] = value
    return result


def read(path):
    return json.loads(path.read_text("utf-8-sig"), object_pairs_hook=unique)


def fields(obj, required, optional=""):
    require(isinstance(obj, dict), "object expected")
    missing = set(required.split()) - obj.keys()
    extra = obj.keys() - set((required + " " + optional).split())
    require(not missing and not extra, f"missing {missing}, unknown fields {extra}")


def catalog():
    def script(name):
        return (SCRIPTS / (name + ".lua")).read_text("utf-8")

    species = set(re.findall(r'^        \["([^"]+)"\] = ', script("local_names").split("    species = {")[1], re.M))
    talents = dict(re.findall(r'^        \["([^"]+)"\] = (\{\{.*)', script("talent_unlocks"), re.M))
    roles = set(re.findall(r"local function (\w+)\(\)", script("team_roles")))
    traits = script("monster_traits_data")
    innate = {key: list(map(int, ids.split(",")[6:12]))
              for key, ids in re.findall(r'^    \["([^"]+)"\]=\{([\d,]+)', traits, re.M)}
    for a, b in re.findall(r'^    \["([^"]+)"\]="([^"]+)"', traits, re.M):
        if b in innate:
            innate[a] = innate[b]
    return species, talents, roles, innate


def check_prose(lang, line, seen):
    # Names and move references are shared. Check only the surrounding prose.
    words = re.findall(r"[^\W\d_]+", re.sub(r"\{\w+\}", " ", line).casefold())
    body = " ".join(words)
    latin = re.findall(r"[a-zÀ-ÿ]{3,}", body)
    kana = re.search(r"[\u3040-\u30ff]", body)
    hangul = re.search(r"[\uac00-\ud7af]", body)
    han = re.search(r"[\u4e00-\u9fff]", body)
    if lang in {"en", "fr", "it", "de", "es"}:
        native = latin
    elif lang == "ko":
        native = hangul
    elif lang == "ja":
        native = kana or han
    else:
        native = han
    # A lone loanword, acronym or quoted move is not evidence of a bad translation.
    if len(latin) >= 5 or len(re.findall(r"[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]", body)) >= 12:
        require(native, f"wrong language in description for {lang}")
        other = seen.get(body)
        require(not other or {lang, other} == {"zh-Hans", "zh-Hant"},
                f"copied description in {lang} and {other}")
        seen[body] = lang


def translated(text, allowed=(), *, prose=False):
    require(isinstance(text, dict) and text.keys() == LANGS, "expected all nine languages")
    seen = {}
    for lang, line in text.items():
        require(isinstance(line, str) and line.strip() and not re.search(r"[\x00-\x1f\x7f]", line),
                f"invalid text for {lang}")
        require(not re.search("[{}]", re.sub(r"\{\w+\}", "", line)), f"bad placeholder in {lang}")
        for key in re.findall(r"\{(\w+)\}", line):
            require(key in allowed, f"unavailable member or move {key} in {lang}")
        if prose:
            check_prose(lang, line, seen)


def check_team(team, species, talents, roles, innate):
    fields(team, "id mode guide checked members", "magic adapted title tip boss")
    require(team["mode"] in MODES, "unknown mode")
    require(isinstance(team["guide"], str) and GUIDE.fullmatch(team["guide"]), "unapproved guide URL")
    day = team["checked"]
    require(isinstance(day, str) and date.fromisoformat(day).isoformat() == day, "expected YYYY-MM-DD")
    for key in ("magic", "adapted"):
        require(type(team.get(key, False)) is bool, f"{key} must be boolean")
    if "boss" in team:
        require(team["boss"] in species, "unknown boss")
    members = team["members"]
    require(isinstance(members, list) and 2 <= len(members) <= 4, "expected 2 to 4 members")
    seats = 0
    markers = set()
    for index, item in enumerate(members, 1):
        fields(item, "size species skills focus secondary role crown traits", "bossTrait")
        key, size = item["species"], item["size"]
        require(key in species and key in innate, f"unknown species {key}")
        require(size in ("L", "S"), f"bad size for {key}")
        seats += 2 if size == "L" else 1
        require(item["focus"] in FOCUS, f"bad focus for {key}")
        secondary = item["secondary"]
        require(secondary in FOCUS and secondary not in (item["focus"], OPPOSITE[item["focus"]]),
                f"bad secondary for {key}")
        skills = item["skills"]
        require(isinstance(skills, list) and len(skills) == len(set(skills)) == 3, "need three distinct talents")
        markers.add(str(index))
        for skill in skills:
            require(skill in talents, f"unknown talent {skill}")
            markers.update(re.findall(r'"(a\d+)"', talents[skill]))
        role = item["role"]
        if isinstance(role, str):
            require(role in roles, f"unknown role {role}")
        else:
            translated(role, prose=True)
        require(item["crown"] in CROWNS and type(item.get("bossTrait", False)) is bool, "invalid accessory")
        ids = item["traits"]
        require(isinstance(ids, list) and len(ids) == len(set(ids)) == 2 and
                all(type(n) is int and n in TRAITS for n in ids), "invalid traits")
        require(not set(ids).intersection(innate[key][:3 if size == "S" else 6]), f"duplicate innate trait for {key}")
    require(seats == 4, "expected four seats")
    if "title" in team or "tip" in team:
        translated(team.get("title"))
        translated(team.get("tip"), markers, prose=True)
    else:
        require(team["id"] in TEMPLATES[len(members)].split(), "supply title and tip for this lineup")
        require(("boss" in team) == (team["id"] in ("kandar", "rider")), "wrong boss template")


def validate(doc):
    fields(doc, "version teams")
    require(type(doc["version"]) is int and doc["version"] == 1, "unsupported version")
    require(isinstance(doc["teams"], list) and doc["teams"], "expected teams")
    db = catalog()
    ids = set()
    for team in doc["teams"]:
        key = team.get("id") if isinstance(team, dict) else None
        require(isinstance(key, str) and re.fullmatch("[a-z]+", key) and key not in ids, f"invalid or duplicate id {key}")
        ids.add(key)
        try:
            check_team(team, *db)
        except (ValueError, TypeError) as exc:
            raise ValueError(f"{key} - {exc}") from exc


def dump(value):
    return json.dumps(value, ensure_ascii=False)


def document(doc):
    blocks = []
    for team in doc["teams"]:
        props = [dump(k) + ": " + dump(v) for k, v in team.items() if k != "members"]
        members = ",\n        ".join(map(dump, team["members"]))
        props.append('"members": [\n        ' + members + "\n      ]")
        blocks.append("    {\n      " + ",\n      ".join(props) + "\n    }")
    return '{\n  "version": 1,\n  "teams": [\n' + ",\n".join(blocks) + "\n  ]\n}\n"


def lua(value):
    if isinstance(value, dict):
        return "{" + ",".join("[" + dump(k) + "]=" + lua(v) for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(lua, value)) + "}"
    return dump(value)


def render(doc):
    validate(doc)
    lines = ["-- Generated by tools/synthesis_teams.py from data/synthesis_teams.json.", "local teams={"]
    for team in doc["teams"]:
        lines.append("    {")
        for k, v in team.items():
            if k != "members":
                lines.append(f"        {k}={lua(v)},")
        lines.append("        members={")
        for member in team["members"]:
            item = dict(member, focus=FOCUS.index(member["focus"]) + 1,
                        secondary=FOCUS.index(member["secondary"]) + 1)
            lines.append("            " + lua(item) + ",")
        lines.extend(["        },", "    },"])
    lines += ["}", "for _,team in ipairs(teams) do teams[team.id]=team end", "return teams", ""]
    return "\n".join(lines)


def merge(base, patch):
    validate(base)
    validate(patch)
    by_id = {t["id"]: t for t in base["teams"] + patch["teams"]}
    return {"version": 1, "teams": sorted(by_id.values(), key=lambda t: MODES.index(t["mode"]))}


def write(path, text):
    temp = NamedTemporaryFile(delete=False, dir=path.parent)
    try:
        with temp:
            temp.write(text.encode("utf-8"))
        Path(temp.name).replace(path)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def main(args=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check")
    sub.add_parser("build")
    update = sub.add_parser("import-json", help="review full records by ID, leaving unlisted teams intact")
    update.add_argument("patch", type=Path)
    update.add_argument("--write", action="store_true")
    opts = parser.parse_args(args)
    try:
        base = read(DEFAULT_CONFIG)
        changes = opts.command == "import-json"
        doc = merge(base, read(opts.patch)) if changes else base
        result = render(doc)
        if changes:
            diff = unified_diff(document(base).splitlines(True), document(doc).splitlines(True), "current", "proposed")
            print("".join(diff) or "No changes")
            if not opts.write:
                return 0
            write(DEFAULT_CONFIG, document(doc))
        if opts.command == "check":
            require(OUTPUT.read_text("utf-8") == result, "team_catalog.lua is stale. Run build.")
        else:
            write(OUTPUT, result)
        print(f'{len(doc["teams"])} teams, {sum(len(t["members"]) for t in doc["teams"])} members')
        return 0
    except (OSError, ValueError, TypeError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    raise SystemExit(main())
