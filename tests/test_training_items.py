import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import FIXTURES, MODS, SYNTH_SCRIPTS


class TrainingItemTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute(r"""
            package.path=scripts..'/?.lua;'..package.path
            R=require('roster')
            local row='M\ta1\t41\t0\t100\t25\t0\t0\t0\t\t1\t61:20\n'
            local header='1\t2\t'..row
            local data={'1'}
            for i=41,70 do if i~=48 then data[#data+1]=i end end
            wire=table.concat(data,'\t')
            outcome='ok'
            calls=0
            package.loadlib=function(path,entry)
                if entry=='roster_snapshot' then return function()
                    return 'ROSTER2\n'..row..'S\t1\nI\ta1\t2\nB\ta1\tS\t6\t0\nV\ta1\t11\t12\t13\t14\t15\t16\n'
                end end
                if entry=='roster_scout_snapshot' then return function()
                    return 'SCOUT3\nM\ta1\t41\t-\t0\t0\t0\nS\t1\n'
                end end
                if entry=='roster_training_items' then return function(request)
                    assert(request==header)
                    if readFailure then error('simulated bag lookup failure') end
                    return wire
                end end
                assert(entry=='roster_use_training_item')
                return function(request)
                    assert(request:sub(1,#header)==header)
                    called=request:sub(#header+1)
                    calls=calls+1
                    if writeFailure then error('simulated interrupted call') end
                    return outcome
                end
            end
            raw=assert(R.snapshot())
            m=raw.monsters[1]
        """)

    def test_mapping_and_individual_proof(self):
        self.vm.execute(r"""
            local c=assert(R.items(raw,m))
            assert(c.postgame and c.S==69 and c.L==70 and c.skill==47 and c.superSkill==55)
            assert(c['普通']==56 and c['冷静']==62 and c['高飛車']==68)
            for i=1,6 do
                for _,k in ipairs({'seed'..i,'super'..i}) do
                    assert(c[k]==i+(k:sub(1,4)=='seed' and 40 or 48))
                    assert(R.useItem(raw,m,k) and called==c[k]..'\t'..(10+i))
                end
            end
            assert(R.useItem(raw,m,'skill') and called=='47\t25')
            assert(R.useItem(raw,m,'superSkill') and called=='55\t25')
            assert(R.useItem(raw,m,'情熱家') and called=='58\t6')
            assert(R.useItem(raw,m,'L') and called=='70\t0')
            for _,code in ipairs({'unsafe','stale','empty','noeffect','uncertain'}) do
                outcome=code
                local ok,why=R.useItem(raw,m,'L')
                assert(not ok and why==code)
            end
        """)

    def test_failed_inventory_read_and_interrupted_calls_are_distinct(self):
        self.vm.execute("""
            readFailure=true
            local counts,reason=R.items(raw,m)
            assert(not counts and reason=='unavailable' and calls==0)
            readFailure=false
            assert(R.items(raw,m).super2==50)
            writeFailure=true
            local used,why=R.useItem(raw,m,'super2')
            assert(not used and why=='uncertain' and calls==1)
            writeFailure=false
            outcome='malformed'
            used,why=R.useItem(raw,m,'super2')
            assert(not used and why=='uncertain' and calls==2)
        """)

    def test_preflight_explains_refusals_without_retrying_or_claiming_success(self):
        self.vm.execute("""
            local L=require('synth_locale')
            local text=require('training_text')
            for _,code in ipairs(L.option('').values) do
                L.set(code)
                local seen={[text.message('uncertain')]=true,[text.message('unavailable')]=true}
                for _,result in ipairs({'registry','service','catalog','signature','allocation'}) do
                    outcome=result
                    local previous=calls
                    local used,why=R.useItem(raw,m,'super2')
                    assert(not used and why==result and calls==previous+1)
                    local msg=text.message(why)
                    assert(msg and not seen[msg] and not msg:find('F6'),code..' '..result)
                    seen[msg]=true
                end
            end
        """)

    def test_field_and_invalid_input(self):
        self.vm.execute(r"""
            local field=assert(R.taskSnapshot())
            local mon=field.monsters[1]
            assert(not field.nativeRoster and not R.memberProof(field,mon))
            assert(R.items(field,mon) and R.useItem(field,mon,'L') and calls==1)
            assert(not R.items(R.scoutSnapshot(),mon))
            assert(not R.useItem(field,mon,48))
            assert(not R.useItem(field,mon,'seed1\n'))
            assert(not R.useItem(field,{},'L') and calls==1)
            local original=wire
            for _,bad in ipairs({original..'\t',original..'\t1',original:sub(1,-4),'1','stale','1\t-1'}) do
                wire=bad
                assert(not R.items(field,mon))
            end
            wire='0'..original:sub(2)
            assert(R.items(field,mon).postgame==false)
        """)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_native_stock_eligibility_and_debit(self):
        with TemporaryDirectory() as temp:
            exe = Path(temp) / "training_items.exe"
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(MODS.parent / "native/SynthesisAssist"),
                            FIXTURES / "training_items.cpp", "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
