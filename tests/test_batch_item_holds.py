"""Two selected births share a real inventory scan and the production training callback."""
import unittest

from mod_paths import FIXTURES, SYNTH_SCRIPTS
import test_rebuild_lifecycle


class BatchItemHolds(unittest.TestCase):
    def setUp(self):
        test_rebuild_lifecycle.Lifecycle.setUp(self)
        main = (SYNTH_SCRIPTS / "main.lua").read_text(encoding="utf-8")
        helpers = main[main.index("local function heldParents("):main.index("local function showTalentReserves(")]
        callback = main[main.index("function completed.train("):main.index("local function search(")]
        self.vm.execute("completed={store=store}\n" + helpers + callback)
        self.replay = self.vm.execute((FIXTURES / "batch_item_holds.lua").read_text(encoding="utf-8"))

    def test_last_book_goes_to_reviewed_rebuild(self):
        self.replay("冷静", 1)

    def test_last_size_item_goes_to_reviewed_rebuild(self):
        self.replay("S", 1)

    def test_last_of_each_kind_is_verified_across_both_identity_changes(self):
        self.replay("both", 1)

    def test_surplus_book_can_train_both_children(self):
        self.replay("冷静", 2)

    def test_surplus_size_item_can_train_both_children(self):
        self.replay("S", 2)

    def test_first_child_already_has_required_nature(self):
        self.replay("冷静", 1, "already")

    def test_deselected_rebuild_does_not_hold_stock(self):
        self.replay("冷静", 1, "deselected")

    def test_two_rebuilds_cannot_review_the_same_last_book(self):
        self.replay("冷静", 2, "two_rebuilds")

    def test_lost_book_blocks_second_submission(self):
        self.replay("冷静", 1, "lost")

    def test_lost_size_item_blocks_second_submission(self):
        self.replay("S", 1, "lost")

    def test_intermediate_keeps_book_and_protection(self):
        self.replay("冷静", 1, "intermediate")

    def test_intermediate_keeps_size_item_and_protection(self):
        self.replay("S", 1, "intermediate")
