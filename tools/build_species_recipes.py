"""Build numeric recipe facts from GameWith's public DQM4 calculator.

https://gamewith.ai/dragon-quest-monsters-the-withered-world/ja/synthesis/calculator
https://game8.jp/dqm4/852146 documents the interchangeable four-grandparent order.
Only catalog identities and recipe inputs/outputs are included.
"""
from pathlib import Path
from urllib.request import Request, urlopen
import json
import re

SCRIPTS = Path(__file__).resolve().parents[1] / "mods/SynthesisAssist/Scripts"
URL = "https://gamewith.ai/dragon-quest-monsters-the-withered-world/ja/synthesis/calculator"


def build():
    with urlopen(Request(URL, headers={"User-Agent": "Mozilla/5.0"}), timeout=30) as stream:
        html = stream.read().decode()
    payload = "".join(json.loads(m[1]) for m in re.finditer(
        r'self\.__next_f\.push\(\[1,("(?:\\.|[^"\\])*")\]\)', html))

    def array(key):
        marker = '"' + key + '":'
        return json.JSONDecoder().raw_decode(payload.split(marker, 1)[1])[0]

    monsters, recipes = array("monsters"), array("recipes")
    ids = {m["id"] for m in monsters}
    families = {m["family"] for m in monsters}
    names = (SCRIPTS / "local_names_en.lua").read_text("utf8").split("species = {", 1)[1]
    keys = {int(i): json.loads(s) for s, i in re.findall(r'\[("(?:\\.|[^"\\])*")\] = ".*?", -- (\d+)', names)}
    assert ids == set(keys), "catalog differ; review each changed ID"
    q = lambda v: json.dumps(v, ensure_ascii=False, separators=(",", ":"))
    lines = ["-- Generated recipe facts from GameWith DQM4. See build_species_recipes.py.", "return {species={"]
    for m in sorted(monsters, key=lambda m: m["id"]):
        i = m["id"]
        assert m["rank"] in "GFEDCBASX"
        lines.append(f'    [{i}]={{{q(keys[i])},{q(m["family"])},{q(m["rank"])}}},')
    lines.append("},recipes={")
    for r in recipes:
        result, kind, parents = r["r"], r["k"], r["p"]
        assert result in ids and all(p in ids or p in families for p in parents)
        assert (kind, len(parents)) in {("special", 2), ("family", 2), ("fourParent", 4)}
        assert (kind == "family") == bool(r["rank"])
        fields = [result, r["rank"] or False, *parents]
        lines.append("    {" + ",".join(q(v) for v in fields) + "},")
    lines += ["}}", ""]
    (SCRIPTS / "species_recipes.lua").write_text("\n".join(lines), encoding="utf8", newline="\n")
    print(len(monsters), "species,", len(recipes), "recipes.")


if __name__ == "__main__":
    build()
