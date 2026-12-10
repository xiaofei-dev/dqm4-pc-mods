"""Exercise the party, favourites and +100 flags on the same native roster wire."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class IndividualProtectionTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            local wire={'ROSTER2','K\t58'}
            for i=1,16 do
                local fields={'M',('%02x'):format(i),'58',0,
                    (i==12 or i==13 or i==14) and 100 or 99,0,
                    ((i>=9 and i<=11) or i==14) and 1 or 0,
                    i<=4 and 1 or 0,(i>=5 and i<=8) and 1 or 0,'',50,'54:0'}
                wire[#wire+1]=table.concat(fields,'\t')
            end
            package.loadlib=function(_,symbol)
                assert(symbol=='roster_snapshot')
                return function() return table.concat(wire,'\n')..'\n' end
            end
            raw=assert(require('roster').snapshot())
            search=require('pair_search')
            batch=require('batch')
            settings={maxPlus=100,protectTeam=true,protectFavorite=true,protectMaxPlus=true,
                keptSpecies={X=true},protectX=true}
            function row(id)
                return {a=id,b='10',species='Y',rank=8,skills={'T'},skillPoints={0}}
            end
        """)

    def test_all_eight_slots_all_favourites_and_plus_100_at_each_gate(self):
        self.vm.execute("""
            local f=assert(search.prepare(raw,settings))
            assert(#f.eligible==2 and f.eligible[1].id=='0f' and f.eligible[2].id=='10')
            for i=1,14 do
                assert(not batch.prepare({row(('%02x'):format(i))},raw,'room',settings))
            end
            local job=assert(batch.prepare({row('0f')},raw,'room',settings))
            assert(batch.confirm(job,raw,'room') and batch.recheck(job,raw))
            for k,v in pairs({favorite=true,party=true,reserve=true,plus=100}) do
                local m=f.byId['0f']
                local previous=m[k]
                m[k]=v
                assert(not batch.recheck(job,raw))
                m[k]=previous
            end
        """)

    def test_switches_are_independent_even_for_overlapping_flags(self):
        self.vm.execute("""
            for flag,count in pairs({protectTeam=10,protectFavorite=5,protectMaxPlus=4}) do
                settings[flag]=false
                local f=assert(search.prepare(raw,settings))
                assert(#f.eligible==count, flag)
                for _,m in ipairs(f.eligible) do assert(m.id~='0e') end
                settings[flag]=true
            end
        """)
