"""Exercise route locks against temporary, restartable reserve files."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class GoalReserveTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        folder = temporary.name
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().path = (Path(folder) / "locks").as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            Store=require('goal_reserve')
            store=Store.open(path)
            function monster(id,tree)
                return {id=id,kind='kind'..id,plus=0,experience=100,skills={{id=tree,points=25}}}
            end
            roster={monsters={monster('one','hp4'),monster(2,'hp3'),monster('three','fire'),monster('four','ice')}}
        """)

    def test_repeat_or_empty_save_preserves_existing_locks_without_writing(self):
        self.vm.execute("""
            local first=assert(store:saveMaterials(roster,'hp4',{[2]=true}))
            store=Store.open(path)
            local gen=store:load().gen
            roster.monsters[2].experience=300
            roster.monsters[2].skills[1].points=90
            assert(store:saveMaterials(roster,'hp4',{[2]=true})==first)
            assert(store:saveMaterials(roster,'hp4',{}))
            assert(store:saveMaterials(roster,'hp4',nil))
            assert(store:saveMaterials(roster,'hp4',{absent=true,[2]=false}))
            assert(store:load().gen==gen)
            local report=assert(Store.open(path):inspect(roster))
            assert(report.heldCount==2 and report.byTarget.hp4.one and report.byTarget.hp4[2])
            assert(not report.byTarget.hp4['2'])
        """)

    def test_replace_then_release_one_goal_with_shared_holders(self):
        self.vm.execute("""
            assert(store:saveMaterials(roster,'hp4',{[2]=true}))
            assert(store:saveMaterials(roster,'magic',{[2]=true,three=true}))
            local both=assert(store:inspect(roster,'hp4'))
            assert(both.saved and both.currentCount==2 and both.heldCount==2 and both.count==3)
            assert(both.byTarget.magic[2] and both.byTarget.hp4[2])
            assert(store:saveMaterials(roster,'hp4',{four=true}))
            local changed=assert(store:inspect(roster,'hp4'))
            assert(not changed.byTarget.hp4[2] and changed.byTarget.hp4.four and changed.byTarget.hp4.one)
            assert(changed.byTarget.magic[2] and changed.byTarget.magic.three)
            assert(store:clear(roster,'hp4'))
            local after=assert(Store.open(path):inspect(roster,'hp4'))
            assert(not after.saved and not after.byTarget.hp4 and after.count==2)
            assert(after.byTarget.magic[2] and after.byTarget.magic.three)
        """)

    def test_reused_ids_and_other_saves_never_appear_as_current_holders(self):
        self.vm.execute("""
            roster.saveKey='a'
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            roster.saveKey='b'
            assert(not store:inspect(roster).byTarget.magic)
            assert(store:saveMaterials(roster,'magic',{three=true}))
            roster.saveKey='a'
            roster.monsters[2].kind='different'
            local r=assert(store:inspect(roster))
            assert(r.count==0 and r.byTarget.magic and not next(r.byTarget.magic))
            assert(store:clear(roster,'magic'))
            roster.saveKey='b'
            assert(store:inspect(roster).byTarget.magic.three)
        """)

    def test_legacy_toggle_and_recovery_of_previous_complete_generation(self):
        self.vm.execute("""
            assert(store:toggle(roster,'hp4',{[2]=true}))
            assert(store:inspect(roster).count==2)
            assert(store:toggle(roster,'hp4',{[2]=true}))
            assert(store:inspect(roster).count==0)
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            assert(store:saveMaterials(roster,'magic',{three=true}))
            local f=assert(io.open(path..'.0','wb'))
            f:write('interrupted')
            f:close()
            local r=assert(Store.open(path):inspect(roster))
            assert(r.count==1 and r.byTarget.magic[2] and not r.byTarget.magic.three)
        """)
