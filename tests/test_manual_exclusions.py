"""Exercise exclusions with the packaged review dispatch and filter hotkeys."""
import unittest

import test_batch_review_entry as review


class ManualExclusionTests(unittest.TestCase):
    def test_review_exclusion_survives_all_keyboard_filters_and_reconfirmation(self):
        review.BatchReviewEntryTests.fixture(self,mouse=True).execute("""
            keys[9]()
            ui.dispatch('excludeReviewPair','a',{},ui.confirm.action.reviewRows)
            keys[8]()
            assert(ui.model.filters[1].label=='重新全选')
            for i=1,4 do
                keys[35]()
                assert(not ui.model.rows[1].selected and started==0)
            end
            keys[9]()
            local rows=ui.confirm.action.reviewRows
            assert(#rows==1 and rows[1].a=='c')
            P.confirm(ui,true)
            assert(started==1 and #consumed==1 and consumed[1].a=='c')
        """)

    def test_manual_include_and_explicit_select_all(self):
        review.BatchReviewEntryTests.fixture(self,mouse=True).execute("""
            local original=action('all').reviewRows
            original[1].upgrades={'hp2'}
            original[2].upgrades={'wind'}
            ui.dispatch('toggle','a')
            ui.dispatch('filter_upgrades')
            assert(not ui.model.rows[1].selected and ui.model.rows[2].selected)
            ui.dispatch('toggle','a')
            assert(ui.model.filters[1].label=='全选' and #action('all').reviewRows==2)
            ui.dispatch('toggle','a')
            ui.dispatch('filter_graduates')
            ui.dispatch('filter_all')
            assert(ui.model.filters[1].active and #action('all').reviewRows==2)
            assert(started==0)
        """)

    def test_failed_edit_does_not_commit_or_drop_manual_exclusions(self):
        review.BatchReviewEntryTests.fixture(self,mouse=True).execute("""
            local scope=require('selection_scope')
            local rows=action('all').reviewRows
            local s=assert(scope.new({},rows))
            local search=require('pair_search')
            local old=search.subset
            search.subset=function() return nil,'unavailable' end
            assert(not scope.change(s,'toggle') and not next(s.excluded) and #s.rows==2)
            search.subset=old
            assert(scope.change(s,'toggle') and s.excluded.a)
            search.subset=function() return nil,'unavailable' end
            assert(not scope.change(s,'all') and s.excluded.a and #s.rows==1)
        """)
