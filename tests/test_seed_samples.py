"""Offline theoretical profiles. The 1,160 baseline draws are followed by
170 fresh draws and 64 cross-species probes. A null ceiling means that the
baseline had no certificate. Replay every new result using independent joint
birth vectors and recipe checks, even when the new ceiling is zero.
"""
import json
from pathlib import Path
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


# Previously missing profiles, indexed by the one-based seed_samples draw.
# These are observed route ceilings from independent offline replay, never
# global lower bounds. The runtime receives none of these values.
RECOVERED_CEILINGS = {
    52: 8, 75: 1, 166: 21, 175: 0, 194: 3, 200: 6, 202: 8, 224: 10,
    328: 6, 410: 11, 483: 11, 486: 4, 513: 13, 514: 5, 564: 7, 639: 8,
    646: 0, 673: 37, 678: 10, 699: 3, 726: 9, 771: 5, 772: 4, 827: 1,
    843: 64, 877: 1, 890: 3, 938: 78, 1060: 6, 1138: 3, 1171: 8,
    1175: 5, 1176: 30, 1184: 10, 1275: 6, 1294: 4, 1303: 2, 1306: 8,
    1331: 28, 1351: 78, 1352: 31, 1372: 5, 1381: 62, 1383: 42, 1386: 44,
}


def audit():
    root = Path(__file__).resolve().parent
    fixtures = json.loads((root / "seed_samples.json").read_text(encoding="utf8"))
    vm = LuaRuntime(unpack_returned_tuples=True)
    vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
    vm.globals().tools = (root.parent / "tools").as_posix()
    vm.execute('package.path=scripts.."/?.lua;"..tools.."/?.lua;"..package.path')
    check = vm.eval("""
        function(k,size,focus,second)
            local band=require("build_seed_band")
            k=require("build_peak").catalogKey(k)
            local spec={species=k,size=size,focus=focus,secondary=second}
            local rank=assert(require("build_limits").rank(k))
            local p={buildMaxPlus=true,buildSeedMode="best",builds={spec},
                buildCaps={{key=k,rank=rank,cap=require("synthesis_priorities").cap(rank)}}}
            local s={input={parentContext={policy=p}},raw={nativeRoster=true,pairSession="qa"}}
            assert(band.prepare(s,math.huge))
            local r,id=band.reference(p,1)
            if not r then
                assert(not band.ceiling(p,1) and not band.accepts(p,1,1,1,1))
                return "unresolved",nil,nil
            end
            local lo,hi=require("build_seed_replay").range(id,r)
            assert(lo==r.low and hi==r.high and hi>=lo and lo>=0)
            assert((r.conditional==true)==(lo==0 and hi>0))
            if lo>0 then
                local floor=require("build_seed_floor").minimum(p,1)
                assert(floor<=lo and (r.provisional==true)==(floor==0))
            else
                assert(not r.provisional)
            end
            assert(band.accepts(p,1,hi) and not band.accepts(p,1,hi+1))
            require("seed_routes").check(spec,r)
            p.buildSeedMode="strict"
            assert(not band.accepts(p,1,1,1,1) and (band.reference(p,1)~=nil)==(hi==0))
            return hi==0 and "zero" or lo==0 and "conditional" or r.provisional and "provisional" or "positive",lo,hi
        end
    """)
    for i, (k, size, focus, secondary, ceiling) in enumerate(fixtures):
        result, low, high = check(k, size, focus, secondary or None)
        yield [i + 1, k, size, focus, secondary, ceiling, result, low, high]


class SeedSamples(unittest.TestCase):
    def test_preserve_supported_ranges_and_replay_all_routes(self):
        rows = list(audit())
        self.assertEqual(len(rows), 1394)
        self.assertEqual(sum(r[5] is not None for r in rows[:1160]), 862)
        self.assertEqual(len(RECOVERED_CEILINGS), 45)
        for number, ceiling in RECOVERED_CEILINGS.items():
            row = rows[number - 1]
            self.assertIsNotNone(row[8], row)
            self.assertLessEqual(row[8], ceiling, row)
        for r in rows:
            self.assertIsNotNone(r[8], r)
            if r[5] is not None:
                self.assertLessEqual(r[8], r[5], r)
        self.assertGreaterEqual(sum(r[6] == "zero" for r in rows), 1185)
        self.assertGreaterEqual(sum(r[7] == 0 for r in rows), 1199)
