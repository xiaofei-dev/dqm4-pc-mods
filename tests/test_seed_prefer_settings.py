"""Verify best-range selection, legacy seed preferences and the final decision."""
import unittest

import test_entry
import test_new_copy


class BestRangeSettings(unittest.TestCase):
    def test_saved_modes_remain_stable_and_migrate_without_overwriting_other_settings(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute(r"""
            local prefs=require('synthesis_settings')
            local store=prefs.open()
            local seed=require('build_seed_mode')
            assert(table.concat(seed.modes,',')=='ignore,best')
            assert(seed.code.ignore==0 and seed.code.best==2 and not seed.code.strict)
            assert(store:read().buildSeedMode=='best')
            local function legacy(ordinal)
                local body='DQMSET1 3 10 100 1 1\n5\tother\n0\t@settings.buildTrain\n'
                    ..ordinal..'\t@settings.buildSeedMode\n'
                local n=2166136261
                for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(store.path..'.1','wb'))
                assert(f:write(body..('%08x\n'):format(n))); f:close()
            end
            local function control(s)
                local field=require('wanted_view').controls(s).fields[6]
                assert(field.id=='buildSeedMode' and field.onChoose.id=='setSeedMode')
                assert(table.concat(field.options,',')=='ignore,best' and #field.names==2)
                assert(field.value==s.buildSeedMode)
                for i,mode in ipairs(field.options) do
                    assert(#field.names[i]>0 and seed.title(mode):find(field.names[i],1,true))
                end
                return field
            end
            legacy(3)
            assert(not store:read())
            for _,code in ipairs({0,2,1}) do
                legacy(code)
                local s=assert(store:read())
                assert(s.buildSeedMode==(code==0 and 'ignore' or 'best'))
                assert(store:readLegacy().buildSeedMode==s.buildSeedMode)
                assert(s.generation==3 and not s.buildTrain and s.overrides.other==5)
                assert(not s.overrides['@settings.buildSeedMode'])
                control(s)
            end
            local s=assert(store:read())
            assert(s.buildSeedMode=='best')
            assert(not store:setSeedMode('ignore',s.generation-1))
            assert(not store:setSeedMode('strict',s.generation))
            assert(not store:setSeedMode('invalid',s.generation))
            -- A normal unrelated save rewrites code 1 to 2, even with
            -- parent training off. Merely opening the menu does not publish.
            assert(store:read().generation==3)
            s=assert(store:setBuildMaxPlus(false,s.generation))
            assert(s.generation==4 and s.buildSeedMode=='best')
            local file=assert(io.open(store.path..'.0','rb'))
            local bytes=file:read('*a')
            file:close()
            assert(bytes:find('\n2\t@settings.buildSeedMode\n',1,true))
            assert(not bytes:find('\n1\t@settings.buildSeedMode\n',1,true))
            s=assert(store:setSeedMode(control(s).options[1],s.generation))
            assert(s.buildSeedMode=='ignore' and store:read().buildSeedMode=='ignore')
            s=assert(store:setSeedMode(control(s).options[2],s.generation))
            assert(s.buildSeedMode=='best' and store:read().buildSeedMode=='best')
            assert(s.overrides.other==5 and not s.buildTrain and not s.buildMaxPlus)
            assert(require('wanted_view').controls(s).fields[6].value=='best')
        """)

    def test_total_at_the_top_of_the_verified_range_finishes(self):
        vm = test_entry.EntryTest.entry_vm(self)
        vm.execute("""
            local seed=require('build_seed_mode')
            local function check(doses,limit)
                local rows={}
                for i=1,6 do rows[i]={seeds=doses[i] or 0} end
                local count,largest,total=seed.count(rows)
                return seed.accepts('best',count,largest,total,limit)
            end
            assert(check({}) and check({},0))
            for i=13,16 do assert(check({0,5,0,0,i-5,0},16)) end
            assert(check({0,6,1,1,8,0},16))
            assert(not check({0,8,0,0,9,0},16))
            assert(not check({0,1}) and not check({0,1},0))
            assert(not seed.accepts('best',seed.count({})))
            assert(not seed.accepts('strict',2,8,16,16))
            assert(not seed.accepts('best',2,9,16) and not seed.accepts('invalid',0,0,0))
            assert(seed.accepts('ignore',nil,nil,nil))
        """)

    def test_zero_exclusion_is_evidence_for_best_but_never_a_terminal(self):
        test_new_copy.NewCopyTests.loose(self, True)
        self.vm.execute("""
            release()
            local seed=require('build_seed_mode')
            local bound=assert(seed.bound(p,1))
            p.buildSeedMode='best'
            assert(seed.evidence(p,1)==bound and not seed.bound(p,1))
            assert(seed.stages({buildMaxPlus=true,reworkItems={},buildSeedMode='best'},{focus=2}))
            p.builds[1].secondary=3
            assert(not seed.evidence(p,1))
        """)
