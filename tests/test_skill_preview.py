import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class SkillPreviewTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            preview=require('skill_preview').read
            parents={a={pairIdentity='1'},b={pairIdentity='2'}}
            calls=0
            function newScan()
                return {raw={pairSession='session',saveKey='save'},
                    input={parentContext={originalById=parents}},readSkills=function()
                        calls=calls+1
                        if failing then return nil,'native error' end
                        return {slots=1,skills={{id='T',points=calls}}}
                    end}
            end
            scan=newScan()
        """)

    def test_only_identical_native_inputs_share_an_immutable_answer(self):
        self.lua.execute("""
            local plan={a={unspent=12,skills={{id='A',points=20,add=4},{id='B',points=10,add=0}}},
                        b={unspent=8,skills={{id='C',points=16,add=1}}}}
            local function read(a,b,child,alloc)
                return assert(preview(scan,a,b,child,alloc))
            end
            local function distinct(fn)
                local n=calls
                local r=fn()
                assert(calls==n+1 and r.skills[1].points==calls)
            end
            local original=read('a','b','child')
            original.slots,original.skills[1].points,original.skills[1].upgradeable,original.profile=0,99,true,{}
            local hit=read('a','b','child')
            assert(calls==1 and hit.slots==1 and hit.skills[1].points==1 and not hit.profile and not hit.skills[1].upgradeable)
            hit.skills[1].id='corrupt'
            assert(read('a','b','child').skills[1].id=='T' and calls==1)
            local function allocated() return read('a','b','child',plan) end
            distinct(allocated)
            assert(allocated().skills[1].points==2 and calls==2)
            for _,edit in ipairs({
                function() plan.a.skills[1].add=5 end, function() plan.b.skills[1].points=17 end,
                function() plan.a.unspent=13 end, function() plan.b.skills[1].id='different' end,
                function() local t=plan.a.skills; t[1],t[2]=t[2],t[1] end
            }) do edit(); distinct(allocated) end
            distinct(function() return read('b','a','child',plan) end)
            distinct(function() return read('a','b','other',plan) end)
        """)

    def test_save_manual_recovery_unknown_identity_and_failure_require_native_reads(self):
        self.lua.execute("""
            local function read(child) return preview(scan,'a','b',child or 'child') end
            local function fresh()
                local n=calls
                assert(read() and calls==n+1)
            end
            fresh(); assert(read() and calls==1)
            parents.b.pairIdentity='replacement'; fresh()
            scan.raw.pairSession='new session'; fresh()
            scan.raw.saveKey='another save'; fresh()
            scan=newScan(); fresh()
            scan.resume=true; fresh(); fresh()
            scan.resume,scan.onlyPairs=nil,{{'a','b'}}; fresh(); fresh()
            scan.onlyPairs=nil
            failing=true
            local res,err=read('other')
            assert(res==nil and err=='native error')
            failing=false; fresh()
            parents.a.pairIdentity=nil; fresh(); fresh()
            parents.a.pairIdentity='replacement'
            scan.raw.pairSession=nil; fresh(); fresh()
        """)
