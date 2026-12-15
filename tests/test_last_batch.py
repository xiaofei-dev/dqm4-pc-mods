"""Last batch is a read-only recovery review until a new preview is confirmed."""
from pathlib import Path
import unittest

import test_batch_review_entry
import test_resume_journal


class LastBatchTests(unittest.TestCase):
    def journal(self):
        test_resume_journal.ResumeJournalTests.setUp(self)
        self.vm.execute("""
            view=require('recovery_view')
            db={species={a={name='First'},b={name='Second'},c={name='Third'},d={name='Fourth'}}}
            function review(report,held)
                return view.build(report or see(),raw,db,held)
            end
            function counts(model,completed,ready,skipped,verify)
                local m=model.metrics
                assert(m[1].value==completed and m[2].value==ready and m[3].value==skipped and m[4].value==verify)
            end
            function has(model,id)
                for _,a in ipairs(model.actions) do if a.id==id then return true end end
            end
        """)
        return self.vm

    def test_complete_batch_and_no_batch_are_distinct_and_have_no_destructive_action(self):
        self.journal().execute("""
            local none=review()
            assert(none.description=='No unfinished batch.' and not none.metrics and #none.actions==1)
            local run=assert(start({row(a,b)}))
            run.nextScreen='final_confirm'
            assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
            local child=mon('9','birth'); child.plus=1; raw.monsters={c,d,e,child}
            counts(review(),'1 / 1',0,0,0)
            assert(D.tick(run,api,1,'room','outside',2)=='done')
            local done=review()
            counts(done,'1 / 1',0,0,0)
            assert(done.description=='All pairs in this batch are complete.' and #done.actions==1)
            raw.saveKey='different'
            assert(not review().metrics)
        """)

    def test_changed_but_eligible_parent_is_not_skipped_and_locked_pairs_are_not_promised(self):
        self.journal().execute("""
            assert(start({row(a,b),row(c,d)}))
            a.level=19
            c.favorite,c.protected=true,true
            local report=see()
            assert(report.changed==2 and #report.skippedPairs==1)
            local preview,txt=review(report)
            counts(preview,'0 / 2',1,1,0)
            assert(has(preview,'resume') and txt:find('F6'))
            assert(preview.sections[1].text:find('Third (ID 3)',1,true))
            local locked,notice=review(report,{[a.id]=true})
            counts(locked,'0 / 2',0,2,0)
            assert(not has(locked,'resume') and not notice:find('F6'))
            assert(locked.description:find('filters',1,true))
            assert(#report.pairs==1 and #report.skippedPairs==1)
        """)

    def test_unverified_submission_is_separate_from_an_already_paid_pair_in_every_locale(self):
        self.journal().execute("""
            local run=assert(start({spend(),row(c,d)}))
            assert(D.tick(run,api,1,'room','parents_and_child',1)=='points_allocated')
            assert(run.journal:event(2,'submitting'))
            local l=require('synth_locale')
            for _,code in ipairs(l.option('').values) do
                l.set(code)
                local model,txt,eligible=review()
                counts(model,'0 / 2',1,0,1)
                assert(#eligible==1 and eligible[1].spent and eligible[1].a==a.id)
                assert(model.sections[1].role=='warn' and model.sections[1].text:find('Third'))
                assert(model.sections[2].text:find(l.t('已加点','Points assigned'),1,true))
                assert(model.sections[2].text:find('First') and txt:find('F6') and has(model,'discard'),code)
                assert(utf8.len(txt) and not txt:find(utf8.char(0xfffd),1,true))
            end
            assert(see().held[c.id] and not start({row(c,d)},{resuming=true}))
        """)

    def test_other_save_and_torn_record_never_offer_resume(self):
        vm = self.journal()
        vm.execute("""
            assert(start({row(a,b),row(c,d)}))
            raw.saveKey='other'
            local foreign,txt=review()
            assert(not foreign.metrics and not has(foreign,'resume') and has(foreign,'freshPreview'))
            assert(txt:find('differs',1,true) and txt:find('F6  Preview current paddock',1,true))
            assert(txt:find('Save profile mismatch',1,true) and not txt:find('slot1',1,true))
            raw.saveKey='slot1'
        """)
        with Path(str(self.base) + '.2').open('ab') as stream:
            stream.write(b'T\t1\t1\tsubm')
        vm.execute("""
            local damaged,txt=review()
            counts(damaged,'0 / 2',0,1,1)
            assert(not has(damaged,'resume') and not txt:find('F6') and txt:find('incomplete'))
            assert(has(damaged,'discard') and see().held[a.id])
            assert(not has(damaged,'freshPreview'))
        """)

    def test_foreign_review_reports_anonymous_counts_and_preserves_the_journal(self):
        vm=self.journal()
        vm.execute("""
            e.id='private-uid'; e.kind='private-kind'; raw.registered['private-key']=true
            assert(start({row(a,b),row(c,d)}))
        """)
        slot=Path(str(self.base)+'.2')
        before=slot.read_bytes()
        vm.execute("""
            local logged={}
            print=function(s) logged[#logged+1]=s end
            raw.monsters={a,b,c,d}
            a.plus=3; b.kind='private-new-kind'; b.skills[2].id='private-skill'
            raw.registered={}
            local r=see()
            assert(r.foreign and not next(r.pairs) and not next(r.receipts))
            assert(r.mismatch.changed==2 and r.mismatch.missing==1 and r.mismatch.unregistered==2)
            assert(#logged==1 and logged[1]:find('missing=1 changed=2 species=1 plus=1 talents=1 unregistered=2',1,true))
            assert(not logged[1]:find('private') and not logged[1]:find('slot1'))
            local model,txt,ready=review(r)
            assert(not model.metrics and #ready==0 and not has(model,'resume') and has(model,'freshPreview'))
            assert(#model.sections==1 and model.sections[1].role=='warn')
            assert(txt:find('Original monsters not found  1',1,true) and txt:find('Previously collected species not found  2',1,true))
            assert(not txt:find('private') and not txt:find('ID ') and not txt:find('First'))
            assert(not start({row(c,d)},{resuming=true}))
        """)
        self.assertEqual(slot.read_bytes(),before)
        self.assertFalse(Path(str(self.base)+'.1').exists())

    def test_foreign_review_reports_missing_birth_and_returned_pair_once(self):
        self.journal().execute("""
            local run=assert(start({row(a,b),row(c,d)}))
            run.nextScreen='final_confirm'
            assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
            local child=mon('9','birth'); child.plus=1; raw.monsters={c,d,e,child}
            assert(D.tick(run,api,1,'room','outside',2)=='born')
            assert(start({row(c,d)},{resuming=true}))
            raw.monsters={a,b,c,d,e}
            local report=see()
            assert(report.foreign and report.mismatch.offspring==1 and report.mismatch.missing==0)
            assert(report.mismatch.returned==1 and #report.pairs==0)
            local model,txt=review(report)
            assert(txt:find('Confirmed offspring not found  1',1,true))
            assert(txt:find('Completed pairs with parents still present  1',1,true))
            assert(has(model,'freshPreview') and not has(model,'resume'))
        """)

    def test_torn_birth_receipt_is_counted_only_once_as_needing_verification(self):
        vm = self.journal()
        vm.execute("""
            local run=assert(start({row(a,b)}))
            run.nextScreen='final_confirm'
            assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
            local child=mon('9','birth'); child.plus=1; raw.monsters={c,d,e,child}
        """)
        with Path(str(self.base) + '.2').open('ab') as stream:
            stream.write(b'T\t3\t1\tbor')
        vm.execute("""
            local report=see()
            assert(report.receipts[a.id] and report.held[a.id])
            local model=review(report)
            counts(model,'0 / 1',0,0,1)
            assert(model.sections[1].text:find('First (ID 1) × Second (ID 2)',1,true))
            assert(#report.pairs==0 and report.held[a.id])
        """)

    def test_review_button_reopens_preview_without_starting_or_writing_backup(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            recoveryEnabled=true; keys[5]()
            assert(ui.model.screen=='recovery' and ui.model.title=='上次批次')
            keys[9](); assert(keys[10]==nil); keys[13]()
            assert(not ui.confirm and started==0)
            P.action(ui,action('resume')); retrieve()
            assert(ui.model.screen=='preview' and #action('all').reviewRows==1)
            assert(action('all').reviewRows[1].a=='c' and started==0 and #backupCalls==0)
        """)

    def test_closed_route_offers_fresh_f6_without_reusing_or_discarding_the_old_pair(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            require('resume_journal').open().inspect=function()
                return {enabled=true,total=1,completed=0,pairs={},held={},
                    skippedPairs={{a='c',b='d'}},routeNotice='F6',text='F6'}
            end
            for _,entry in ipairs({'keyboard','mouse'}) do
                keys[5]()
                assert(ui.model.screen=='recovery' and not pcall(action,'resume'))
                if entry=='keyboard' then keys[6]() else P.action(ui,action('freshPreview')) end
                retrieve()
                assert(ui.model.screen=='preview' and #action('all').reviewRows==2)
                assert(not ui.confirm and discarded==0 and started==0 and #backupCalls==0)
            end
        """)

    def test_discard_has_a_separate_confirmation_and_does_not_start_the_batch(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            recoveryEnabled=true; discards=0
            require('resume_journal').open().discard=function()
                discards=discards+1; recoveryEnabled=false; return true
            end
            keys[5](); P.action(ui,action('discard'))
            assert(ui.confirm.action.id=='discard' and discards==0)
            keys[6](); assert(keys[10]==nil); keys[13](); keys[8]()
            assert(not ui.confirm and ui.model.screen=='recovery' and discards==0)
            P.action(ui,action('discard')); P.confirm(ui,true); retrieve()
            assert(ui.model.screen=='preview' and discards==1 and started==0 and #backupCalls==0)
        """)

    def test_unreadable_record_and_fully_reserved_batch_block_keyboard_and_mouse_resume(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local journal=require('resume_journal').open()
            local inspect=journal.inspect
            journal.inspect=function() return nil,'broken receipt' end
            keys[5](); keys[6](); tick()
            assert(ui.model.description=='broken receipt' and not pcall(action,'resume'))
            assert(action('discard').destructive)
            journal.inspect=inspect
            recoveryEnabled=true
            require('goal_reserve').open().inspect=function() return {held={c=true}} end
            keys[5](); keys[6](); tick()
            assert(ui.model.screen=='recovery' and not pcall(action,'resume'))
            assert(ui.model.metrics[3].value==1 and started==0 and #backupCalls==0)
        """)
