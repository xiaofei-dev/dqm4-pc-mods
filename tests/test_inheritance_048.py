"""Competing copies, mandatory trees and optional evolutions on the same child."""
import unittest

import test_batch_combinations


class InheritanceRefitTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            db.skills.Mid={name='Mid'}
            db.maxPoints.Mid=100
            db.evolutions.P='Mid'
            db.evolutions.Mid='F1'
            policy={thresholds={P=1,F1=1}}
            function parents(sp)
                return {mon('a',0,{{'P',sp},{'F2',0}}),mon('b',0,{{'F3',0}})}
            end
        """)

    def test_mastery_does_not_force_out_a_graduate_or_remove_a_legal_pair(self):
        self.vm.execute("""
            local batch=require('batch')
            for _,sp in ipairs({99,100}) do
                for _,reverse in ipairs({false,true}) do
                    local mons=parents(sp)
                    if reverse then mons[1],mons[2]=mons[2],mons[1] end
                    local scan,rows=search(mons,nil,policy)
                    assert(scan.claims.a.items[1].id=='P')
                    assert(#rows==1,'An optional Mid must not displace F2 or F3')
                    local reviewed=assert(Search.subset(scan,rows))
                    assert(#reviewed==1)
                    for _,r in ipairs({rows[1],reviewed[1]}) do
                        assert(#r.skills==3 and inherits(r,'P')==sp//2)
                        assert(inherits(r,'F2') and inherits(r,'F3'))
                        assert(#r.graduates==2 and #r.upgrades==0 and r.spend==0)
                    end
                    local job=assert(batch.prepare(reviewed,scan.raw,'room',scan.input.parentContext.policy))
                    assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
                end
            end
        """)

    def test_never_relax_a_real_floor_or_steal_a_requested_goal(self):
        self.vm.execute("""
            local _,goal=search(parents(100),nil,policy,{target='Mid',copies=1})
            assert(#goal==0,'An explicit Mid goal may not be replaced by its ingredient')
            local strict={thresholds={P=1,F1=1,F2=1,F3=1,Left=1}}
            local mons=parents(100)
            mons[2].skills[2]={id='Left',points=0}
            local scan,rows=search(mons,nil,strict)
            assert(#rows==0 and scan.filterCounts.pairStats.reserve==1)
            -- A material still advances if its upgrade can share the child.
            local free=parents(100)
            free[2].skills[1]={id='Plain',points=0}
            local _,room=search(free,nil,policy)
            assert(#room==1 and inherits(room[1],'P') and inherits(room[1],'Mid') and inherits(room[1],'F2'))
            local _,target=search(free,nil,policy,{target='Mid',copies=1})
            assert(#target==1 and inherits(target[1],'Mid'))
        """)

    def test_distinct_units_and_native_slot_count_are_still_mandatory(self):
        self.vm.execute("""
            local mons=parents(100)
            mons[2].skills[2]={id='P',points=100}
            local _,split=search(mons,nil,{thresholds={P=1,F1=2}})
            assert(#split==0,'Two independent ingredient copies must not collapse')
            local scan,rows=search(parents(100),nil,policy)
            local native=scan.readSkills
            scan.readSkills=function(...)
                local v=native(...)
                v.slots=2
                return v
            end
            local reviewed=Search.subset(scan,rows)
            assert(not reviewed or #reviewed==0,'The game offered only two slots')
        """)
