"""Exact pair scoring across limb boundaries and cache replays."""
from functools import lru_cache
from itertools import combinations
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


LIMIT = (1 << 30) - 1


def fixture(offset):
    # A 12-vertex clique has a six-pair limit. Each lower field with
    # maximum 2**(width - 3) therefore uses exactly 'width' score bits.
    progress = 1 << (offset // 2 - 3)
    route = 1 << (offset - offset // 2 - 3)
    rng = random.Random(11900 + offset)
    edges = {}
    for a, b in combinations(range(1, 13), 2):
        edges[a, b] = (rng.randint(-LIMIT, LIMIT), rng.randint(0, route), rng.randint(0, progress))
    # Force an odd cycle of equally good first choices, full-width
    # signed extrema, and a low-order tiebreak on its external edges.
    for a in (1, 2, 3):
        edges[a, 4] = (LIMIT - 1, route, progress - a)
    for edge in ((1, 2), (2, 3), (1, 3)):
        edges[edge] = (LIMIT, route, progress)
    edges[11, 12] = (-LIMIT, 0, 0)
    return edges


def optimum(edges):
    # Independent integer oracle for cardinality, upgrades, route and progress.
    # Full cardinality is always available in this complete graph.
    @lru_cache(None)
    def best(pool):
        if not pool:
            return (0, 0, 0)
        return max(tuple(x + y for x, y in zip(edges[pool[0], pool[i]],
                                              best(pool[1:i] + pool[i+1:])))
                   for i in range(1, len(pool)))
    return best(tuple(range(1, 13)))


class WideMatchingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().folder = SYNTH_SCRIPTS.as_posix()
        self.solve = self.lua.execute("""
            package.path=folder..'/?.lua;'..package.path
            local weighted=require('weighted_pairs')
            local bank={order={},entries={},bytes=0}
            return function(rows)
                local cache={bank=bank,hits=0}
                local vertices,g,lookup,mate={},{},{},{}
                for i=1,12 do vertices[i],g[i],lookup[i]=i,{},{} end
                for _,r in ipairs(rows) do
                    local a,b=r[1],r[2]
                    g[a][#g[a]+1],g[b][#g[b]+1]=b,a
                    lookup[a][b]={children={{species='same',rank=6}},
                                  upgrades=r[3],route=r[4],progress=r[5]}
                end
                local ok,why=weighted.solve(vertices,g,lookup,{same=true},mate,nil,true,nil,nil,cache)
                if not ok then return false,why end
                return mate,cache.hits,#bank.order[#bank.order]
            end
        """)

    def run_graph(self, edges, hits):
        rows = [[a, b, *score] for (a, b), score in edges.items()]
        mate, actual_hits, size = self.solve(self.lua.table_from(rows, recursive=True))
        self.assertEqual(actual_hits, hits)
        pairs = []
        for i in range(1, 13):
            self.assertNotEqual(i, mate[i])
            self.assertEqual(mate[mate[i]], i)
            if i < mate[i]:
                pairs.append((i, mate[i]))
        actual = tuple(map(sum, zip(*(edges[p] for p in pairs))))
        self.assertEqual(actual, optimum(edges))
        return pairs, size

    def test_integer_scores_cross_native_and_wide_boundaries(self):
        # Required bits = low fields + 34 upgrade bits + 3 pair bits +
        # 8 guard bits. Exercise the scalar cutoff, a 52-bit spill and
        # the transition from two limbs to three.
        for offset in (17, 18, 21, 22, 32, 33, 34, 42, 48, 49, 50, 51, 52, 53, 58, 59, 60):
            with self.subTest(offset=offset):
                edges = fixture(offset)
                first, size = self.run_graph(edges, 0)
                self.assertEqual(self.run_graph(edges, 1), (first, size))
                # At most the size of the same numeric key in build 118.
                required = offset + 45
                previous = 12 if required <= 62 else 12 + 4 * (required // 26)
                self.assertLessEqual(size, 3 + len(edges) * previous)

    def test_cache_distinguishes_spill_above_native_shift_range(self):
        edges = fixture(51)
        self.run_graph(edges, 0)
        # Leave both extrema intact. The changed bit sits at position
        # 79 in the score, beyond a single Lua integer's shift range.
        a, b, c = edges[1, 4]
        edges[1, 4] = (a - (1 << 28), b, c)
        updated = self.run_graph(edges, 0)
        self.assertEqual(self.run_graph(edges, 1), updated)

    def test_most_negative_lua_integer_cannot_overflow_validation(self):
        rows = [[1, 2, -(1 << 63), 0, 0]]
        ok, reason = self.solve(self.lua.table_from(rows, recursive=True))
        self.assertFalse(ok)
        self.assertIn("invalid matching score", reason)
