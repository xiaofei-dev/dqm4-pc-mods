"""Verify local DQM4 TSV exports against the shipped Synthesis Assist Lua modules.

Run with Python 3.10+ and Lupa 2.8, as for the offline tests:
    python tools/verify_species_tables.py path/to/export-directory

The directory must contain MonsterKind, MonsterRank, Kind, KindLineage,
Lineage, FourKind and PlusValueCorrection as UTF-8 .tsv files. Reads only.
"""

import argparse
from collections import Counter, defaultdict
import csv
from itertools import permutations, product
from pathlib import Path
import re
import sys


SCRIPTS = Path(__file__).resolve().parents[1] / "mods/SynthesisAssist/Scripts"
RANKS = "GFEDCBASX"


def check(condition, message):
    if not condition:
        raise ValueError(message)


def read(directory, table, columns, size=None):
    with (directory / f"{table}.tsv").open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, delimiter="\t", strict=True)
        fields = ["key", *columns.split()]
        missing = set(fields) - set(reader.fieldnames or ())
        check(not missing, f"{table} missing columns {sorted(missing)}")
        rows = list(reader)
    check(size is None or len(rows) == size, f"{table} expected {size} rows, found {len(rows)}")
    for line, row in enumerate(rows, 2):
        check(None not in row and all(row[k] for k in fields), f"{table} malformed row {line}")
    rows.sort(key=lambda r: int(r["key"]))
    check([int(r["key"]) for r in rows] == list(range(len(rows))), f"{table} invalid or duplicate keys")
    return rows


def reference():
    from lupa.lua54 import LuaRuntime

    lua = LuaRuntime()
    lua.globals().scripts = SCRIPTS.as_posix()
    data, graph, built = lua.execute("""
        package.path = scripts .. "/?.lua"
        local data = require("species_recipes")
        local G = require("species_route_graph")
        local db = {species={}}
        for _,s in pairs(data.species) do db.species[s[1]] = {rank=s[3]} end
        return data, G, G.build(db)
    """)
    species = {i: (r[1], r[2], r[3]) for i, r in data.species.items()}
    recipes = [tuple(row[k] for k in range(1, len(row) + 1)) for row in data.recipes.values()]
    check(len(species) == 580 and len(recipes) == 850, "Expected 580 species and 850 reference recipes")
    return lua, graph, built, species, recipes


def index_species(directory, species):
    code = (SCRIPTS / "catalog.lua").read_text(encoding="utf-8")
    block = re.search(r"local\s+speciesKeys\s*=\s*\{([^}]*)\}", code)
    check(block, "Cannot locate catalog.lua speciesKeys")
    aliases = dict(re.findall(r'\["([^"]+)"\]\s*=\s*"([^"]+)"', block[1]))
    by_name = {v[0]: i for i, v in species.items()}
    kinds = read(directory, "MonsterKind", "id rank lineage_id")
    index, families = {}, {}
    for row in kinds:
        ident, family = row["id"], row["lineage_id"]
        # Match catalog.lua labelKey. In particular, don't strip numeric or form suffixes.
        name = "".join(chr(ord(c) - 0xfee0) if 0xff01 <= ord(c) <= 0xff5e else c for c in ident)
        i = by_name.get(aliases.get(name, name))
        if i is None:
            continue  # Encounter and character profiles are outside the playable catalogue.
        _, group, rank = species[i]
        check(rank == row["rank"], f"MonsterKind rank mismatch for {ident}, expected {rank}")
        check(families.setdefault(family, group) == group, f"Conflicting lineage for {ident}")
        check(ident not in index, f"Duplicate MonsterKind id {ident}")
        index[ident] = i
    missing = set(species) - set(index.values())
    check(not missing and len(index) == len(species), f"Missing species {sorted(missing)} or duplicate mapping")
    check(len(families) == len(set(families.values())) == 8, "Expected eight distinct families")
    print(f"Species    {len(index)}/{len(species)} matched by ID, rank and family. "
          f"{len(kinds)-len(index)} non-catalogue entries excluded.")
    return index, families


def canonical(row):
    out, rank, *slots = row
    # A lineage pair is directional. Exact species pairs and ancestor multisets are not.
    if all(isinstance(s, int) for s in slots):
        slots.sort()
    return out, rank, *slots


def check_recipes(directory, index, families, recipes):
    inputs = " ".join(f"parent_kind_id_{c}" for c in "abcd")
    fixed = read(directory, "Kind", "parent_kind_id_a parent_kind_id_b child_kind_id required_plus_value", 527)
    mixed = read(directory, "KindLineage", "parent_kind_id parent_lineage_id child_kind_id required_plus_value", 49)
    quads = read(directory, "FourKind", f"{inputs} child_kind_id", 22)
    cols = [f"child_{g.lower()}_rank_kind_id" for g in RANKS[:6]]
    lineages = read(directory, "Lineage", "parent_lineage_a parent_lineage_b " + " ".join(cols), 42)
    actual, gates, families_by_pair, ancestors = [], {}, {}, {}
    for row in fixed:
        a, b = (index[row["parent_kind_id_" + s]] for s in "ab")
        out, need = index[row["child_kind_id"]], int(row["required_plus_value"])
        actual.append((out, False, a, b))
        if need:
            check(a == b and need > 0, f"Unexpected gate on {a} x {b}")
            gates[out] = (a, need)
    for row in mixed:
        check(int(row["required_plus_value"]) == 0, f"Unexpected KindLineage gate at {row['key']}")
        actual.append((index[row["child_kind_id"]], False,
                       index[row["parent_kind_id"]], families[row["parent_lineage_id"]]))
    for row in lineages:
        a, b = (families[row["parent_lineage_" + s]] for s in "ab")
        families_by_pair[a, b] = [index[row[col]] for col in cols]
        for rank, out in zip(RANKS, families_by_pair[a, b]):
            actual.append((out, rank, a, b))
    ordinary = set(families.values()) - {"unknown"}
    check(set(families_by_pair) == set(permutations(ordinary, 2)), "Missing or duplicate directed family pair")
    for row in quads:
        gp = tuple(index[row["parent_kind_id_" + s]] for s in "abcd")
        out = index[row["child_kind_id"]]
        ancestors[tuple(sorted(gp))] = out
        actual.append((out, False, *gp))
    check(len(ancestors) == 22, "Duplicate four-grandparent multiset")
    left, right = (Counter(map(canonical, items)) for items in (recipes, actual))
    check(left == right, f"Recipe mismatch. Missing {list((left-right).items())[:4]}, "
          f"unexpected {list((right-left).items())[:4]}")
    check(len(gates) == 5, f"Expected five nonzero Kind gates, found {len(gates)}")
    print("Recipes    850/850 matched. 527 exact, 49 species/family, 42 directed families x 6 ranks, 22 four-grandparent.")
    return gates, ancestors, families_by_pair


def check_enhancement(directory, lua, graph, built, species, gates):
    ranks = read(directory, "MonsterRank", "id max_plus add_rank_plus", 9)
    check("".join(r["id"] for r in ranks) == RANKS, "Unexpected rank order")
    caps = [int(r["max_plus"]) for r in ranks]
    steps = [int(r["add_rank_plus"]) for r in ranks]
    check(steps[0] == 1 and steps[6:] == [100]*3, "Unexpected G/A/S/X threshold")
    reps = {grade: name for name, _, grade in species.values()}
    for p in range(101):
        promoted = max([1] + [i+1 for i in range(1, 6) if steps[i] <= p])
        check(graph.promoted(p) == promoted, f"Wrong promoted rank at +{p}")
        for grade, cap in zip(RANKS, caps):
            check(graph.birth(built, reps[grade], p) == min(p, cap), f"Wrong {grade} cap at +{p}")
    expected = {species[o][0]: (species[a][0], n) for o, (a, n) in gates.items()}
    check({o: (r[1], r[2]) for o, r in built.gates.items()} == expected, "Lua and native Kind gates differ")
    for out, (parent, need) in expected.items():
        for p in (need-1, need):
            check(graph.permits(built, out, parent, parent, p) == (p >= need), f"Wrong gate for {out} at +{p}")
    levels = read(directory, "PlusValueCorrection", "parents_level_total addition_plus_value", 14)
    corrections = [(int(r["parents_level_total"]), int(r["addition_plus_value"])) for r in reversed(levels)]
    a, b = lua.table(), lua.table()
    for total in range(20, 201):
        a.level, b.level = total//2, (total+1)//2
        bonus = next((add for minimum, add in corrections if total >= minimum), 0)
        for a.plus, b.plus in ((0, 0), (13, 7), (7, 99)):
            check(graph.plus(a, b, 10) == min(100, max(a.plus, b.plus)+bonus),
                  f"Wrong preview correction for level sum {total} and +{a.plus}, +{b.plus}")
    print(f"Plus       5/5 gates passed below and at threshold. Caps {RANKS} {caps}.")
    print(f"           Promotion thresholds G through B {steps[:6]}. All 14 correction rows and level sums 20-200 checked.")


def check_ancestry(graph, built, species, ancestors):
    # Search the actual Lua graph for both immediate carriers. Set membership of
    # the four species alone would accept duplicated ancestors incorrectly.
    routes = defaultdict(set)
    for out, rules in built.rules.items():
        for row in rules.values():
            if built.carriers[row[1]] and row[2] and built.carriers[row[2]]:
                routes[out].add(tuple(sorted((row[1], row[2]))))

    def matches(out, order):
        a, b, c, d = (species[i][0] for i in order)
        return tuple(sorted((graph.carrier(a, b), graph.carrier(c, d)))) in routes[species[out][0]]

    valid = repeated = 0
    for gp, out in ancestors.items():
        check(len(routes[species[out][0]]) == 3, f"Expected three splits for {out}")
        for order in permutations(gp):
            check(matches(out, order), f"Missing four-grandparent route for {out} from {order}")
            valid += 1
        # The verified table has four distinct ancestors per recipe. Exercise
        # all repeated tuples over those species as negative controls.
        for order in product(gp, repeat=4):
            if len(set(order)) < 4:
                check(not matches(out, order), f"Spurious ancestor match for {out} from {order}")
                repeated += 1
    print(f"Ancestry   {valid} permutations accepted. {repeated} repeated-ancestor controls rejected.")


def verify(directory):
    lua, graph, built, species, recipes = reference()
    index, families = index_species(directory, species)
    gates, ancestors, lineages = check_recipes(directory, index, families, recipes)
    for (a, b), outputs in lineages.items():
        for tier, out in enumerate(outputs, 1):
            row = built.lineage[species[out][0]]
            check(row and (row[1], row[2], row[3]) == (a, b, tier), f"Wrong Lua family rule for {out}")
    check_enhancement(directory, lua, graph, built, species, gates)
    check_ancestry(graph, built, species, ancestors)
    print("PASS  Offline table and route checks only. No game instance or save was used.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("directory", type=Path, help="Directory containing the seven exported TSV files")
    args = parser.parse_args()
    try:
        verify(args.directory)
    except ImportError as exc:
        sys.exit(f"Cannot load Lupa for Lua 5.4. See docs/building.md. {exc}")
    except (ValueError, KeyError, OSError, csv.Error) as exc:
        sys.exit(f"FAIL  {exc}")
