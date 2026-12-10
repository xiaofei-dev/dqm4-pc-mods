"""Keep explicit material reservations across unrelated births and restarts."""

import unittest

import test_goal_reserve


class GoalLockSurvivalTests(unittest.TestCase):
    setUp = test_goal_reserve.GoalReserveTests.setUp

    def test_unrelated_births_do_not_make_the_last_locked_survivor_available(self):
        self.vm.execute("""
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            local first,locked=roster.monsters[1],roster.monsters[2]
            roster.monsters={first,locked,monster('newA','child')}
            locked.experience=350
            locked.skills[1].points=70
            local r=assert(Store.open(path):inspect(roster))
            assert(r.count==1 and r.held[2], 'an unrelated birth dropped the lock')
            roster.monsters={locked,monster('newB','other')}
            store=Store.open(path)
            assert(store:inspect(roster,'elsewhere').held[2])
            local active=assert(store:inspect(roster,'magic'))
            assert(active.saved and active.current[2] and not active.held[2])
            local gen=store:load().gen
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            assert(store:load().gen==gen)
            assert(store:clear(roster,'magic'))
            assert(Store.open(path):inspect(roster).count==0)
        """)

    def test_preserve_shared_locks_when_replacing_one_goal_on_a_smaller_roster(self):
        self.vm.execute("""
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            assert(store:saveMaterials(roster,'healing',{[2]=true}))
            roster.monsters={roster.monsters[2],monster('recruit','child')}
            assert(store:saveMaterials(roster,'magic',{recruit=true}))
            local after=assert(Store.open(path):inspect(roster))
            assert(after.count==2 and after.byTarget.healing[2] and after.byTarget.magic.recruit)
            assert(not after.byTarget.magic[2])
            assert(store:clear(roster,'healing'))
            local final=assert(Store.open(path):inspect(roster))
            assert(final.count==1 and final.held.recruit and not final.held[2])
        """)

    def test_small_overlap_does_not_override_conflicting_profile_or_reused_ids(self):
        self.vm.execute("""
            assert(store:saveMaterials(roster,'magic',{[2]=true}))
            local locked=roster.monsters[2]
            local variants={monster(2,'different'),monster(2,'hp3'),monster(2,'hp3'),monster(2,'hp3')}
            variants[2].plus=5
            variants[3].experience=99
            variants[4].kind='another'
            for _,other in ipairs(variants) do
                assert(store:inspect({monsters={other}}).count==0)
            end
            local foreign={monsters={locked,monster('one','conflicting')}}
            assert(store:inspect(foreign).count==0)
            assert(store:clear(foreign,'magic'))
            local named={saveKey='other',monsters={locked}}
            assert(store:inspect(named).count==0)
            assert(store:saveMaterials(named,'magic',{[2]=true}))
            assert(store:clear(named,'magic'))
            assert(store:inspect(named).count==0)
            assert(store:inspect(roster).held[2])
        """)
