"""Distinguish local SP serialization failures from an unconfirmed native write."""
import unittest

import test_resume_journal


class BeforeWriteTests(unittest.TestCase):
    def setUp(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            function tick(run)
                return D.tick(run,api,1,'room','parents_and_child',1)
            end
            function begin()
                return assert(start({spend(),row(c,d)}))
            end
            function untouched()
                assert(a.unspent==10 and b.unspent==10)
                assert(a.skills[1].points==20 and b.skills[1].points==20)
            end
        """)

    def test_only_explicit_rejection_returns_to_pending(self):
        self.vm.execute("""
            local run,calls=begin(),0
            local apply=api.allocate
            api.allocate=function()
                calls=calls+1
                assert(run.journal.state.rows[1].phase=='allocating')
                return nil,'blocked locally','not_sent'
            end
            local status,why=tick(run)
            assert(status=='stopped' and why=='blocked locally' and not run.spendIndex,why)
            assert(tick(run)=='stopped' and calls==1)
            untouched()
            local r=see()
            assert(r.uncertain==0 and r.spent==0 and r.pending==2 and #r.pairs==2)
            assert(not r.pairs[1].spent and not next(r.held))
            api.allocate=apply
            local reviewed=assert(start({spend()},{resuming=true}))
            assert(tick(reviewed)=='points_allocated')
            assert(a.unspent==8 and b.unspent==8)
            local verified=see()
            assert(verified.spent==1 and verified.pending==1 and verified.uncertain==0)
        """)

    def test_real_controller_reports_plan_and_wire_rejections_without_native_calls(self):
        self.vm.execute("""
            package.loadlib=function() error('unexpected native call') end
            local ctrl=require('mating_controller')
            local malformed=spend()
            malformed.a=malformed.b
            local ok,why,state=ctrl.allocate(nil,malformed)
            assert(not ok and why and state=='not_sent')
            malformed=spend()
            malformed.allocation[a.id].skills[1].add=99
            ok,why,state=ctrl.allocate(nil,malformed)
            assert(not ok and why and state=='not_sent')
            untouched()
        """)

    def test_unknown_rejection_without_readback_remains_locked(self):
        self.vm.execute("""
            local run=begin()
            api.allocate=function() return nil,'blocked locally' end
            local status,why=tick(run)
            assert(status=='stopped' and run.spendIndex==1 and why~='blocked locally')
            untouched()
            local r=see()
            assert(r.uncertain==1 and r.held[a.id] and r.held[b.id])
            assert(r.spent==0 and #r.pairs==1 and r.pairs[1].a==c.id)
        """)

    def test_partial_native_write_is_not_a_rejection_before_dispatch(self):
        self.vm.execute("""
            local run=begin()
            local ctrl=require('mating_controller')
            require('room_view').stageForRoot=function() return 'parents_and_child' end
            local calls=0
            package.loadlib=function(_,symbol)
                assert(symbol=='mating_allocate')
                return function()
                    calls=calls+1
                    a.unspent,a.skills[1].points=8,22
                    return nil,'native verification failed','not_sent'
                end
            end
            local root={GetFullName=function() return 'fixture' end}
            api.allocate=function(_,entry) return ctrl.allocate(root,entry) end
            assert(tick(run)=='stopped' and calls==1 and run.spendIndex==1)
            local r=see()
            assert(r.uncertain==1 and r.held[a.id] and r.held[b.id])
            assert(a.unspent==8 and b.unspent==10 and #r.pairs==1)
        """)

    def test_unverified_success_cannot_silently_reset_the_journal(self):
        self.vm.execute("""
            local run=begin()
            api.allocate=function() return true end
            assert(tick(run)=='stopped' and run.spendIndex==1)
            local r=see()
            assert(r.uncertain==1 and r.held[a.id] and not r.spentIds[a.id])
            untouched()
        """)

    def test_failed_reply_after_exact_spend_is_recovered_as_paid(self):
        self.vm.execute("""
            local run,apply=begin(),api.allocate
            api.allocate=function(...)
                assert(apply(...))
                return nil,'reply lost'
            end
            assert(tick(run)=='stopped' and run.spendIndex==1)
            local r=see()
            assert(r.uncertain==0 and r.spent==1 and r.pending==1)
            assert(r.spentIds[a.id] and r.spentIds[b.id] and #r.pairs==2)
            assert(not start({spend()},{resuming=true}))
            assert(a.unspent==8 and b.unspent==8)
        """)

    def test_rejection_with_failed_checkpoint_does_not_release_uncertain_rows(self):
        self.vm.execute("""
            local run=begin()
            local append=run.journal.event
            run.journal.event=function(self,index,phase,...)
                if phase=='pending' then return nil,'journal unavailable' end
                return append(self,index,phase,...)
            end
            api.allocate=function() return nil,'blocked locally','not_sent' end
            local status,why=tick(run)
            assert(status=='stopped' and why:find('journal unavailable',1,true),why)
            untouched()
            local r=see()
            assert(r.uncertain==1 and r.held[a.id] and r.held[b.id])
        """)
