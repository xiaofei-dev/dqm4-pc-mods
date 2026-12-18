"""An existing custom graduate must be locked on the first workshop F6."""
import unittest

import test_batch_review_entry


class ColdWorkshop(unittest.TestCase):
    def workshop(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("""
            keys[8]()
            local db=require("catalog").load()
            local kind="イエティ"
            db.species[kind]={name=kind,rank="F",catalogId=kind}
            local target={species=kind,size="L",focus=3,secondary=1,skills={"hp1","hp2","hp3"}}
            store=require("synthesis_settings").open()
            saved=assert(store:setBuilds({target},store:read().generation,db))
            assert(saved.buildSeedMode=="best" and saved.buildMaxPlus)
            local raw=require("roster").snapshot()
            keeper={id="keeper",kind=kind,level=100,plus=5,size="L",personality="勇敢",
                unspent=0,protected=false,skills={{id="hp1",points=0},{id="hp2",points=0},{id="hp3",points=0}},
                parents={kind,"竜神王"},grandparents={"モーモン","スノーム","竜神王","ダークドレアム"},
                baseStats={1543,350,725,504,477,271}}
            raw.monsters[#raw.monsters+1]=keeper
            raw.registered[kind]=true
            identifyPreview()
            local rules=require("synthesis_settings").policy(saved,db,require("upgrade_plan").new(),raw.registered)
            band=require("build_seed_band")
            assert(not band.reference(rules,1))
            function checkBand()
                local ref=assert(band.reference(rules,1))
                assert(ref.low==0 and ref.high==2)
            end
            assert(require("build_growth").trainingCost(keeper,rules,1)==2)
            archive=require("completed_view").store
            writes,training=0,0
            local add=archive.add
            function archive:add(...)
                writes=writes+1
                return add(self,...)
            end
            require("training_items").train=function(raw)
                assert(keeper.completed and archive:verified(keeper))
                training=training+1
                return raw
            end
            -- Force the first solver slice to yield even on a fast machine.
            local prepare=band.prepare
            function band.prepare(work,deadline)
                band.prepare=prepare
                return false
            end
            function finish()
                for i=1,2000 do
                    tick()
                    if ui then break end
                end
            end
        """)
        return vm

    def test_first_f6_archives_before_training_and_never_reopens(self):
        self.workshop().execute("""
            keys[6]()
            assert(not keeper.completed and writes==0 and training==0)
            finish()
            assert(ui and ui.model.screen=="preview",text)
            checkBand()
            assert(writes==1 and training==1 and keeper.completed and archive:verified(keeper))
            assert(started==0)
            keys[6]()
            finish()
            assert(ui and ui.model.screen=="preview" and keeper.completed)
            assert(writes==1 and training==2 and started==0)
        """)

    def test_cancel_or_stale_input_never_performs_the_deferred_writes(self):
        for action in ("keys[8]()", 'replaceIdentity("points")',
                       "assert(store:setMonsterConsent(false,saved.generation))",
                       "assert(store:setBuildTrain(false,saved.generation))"):
            with self.subTest(action=action):
                vm = self.workshop()
                vm.execute("keys[6]()")
                vm.execute(action)
                vm.execute("""
                    finish()
                    assert(not keeper.completed and writes==0 and training==0 and started==0)
                """)

    def test_only_interactive_workshop_requests_can_defer_archive(self):
        self.workshop().execute("""
            local search=require("workshop_search")
            local raw=require("roster").snapshot()
            local rules=require("synthesis_settings").policy(saved,require("catalog").load(),
                require("upgrade_plan").new(),raw.registered)
            local function can(name,data)
                return search.preflight(search.mode(name,data),raw,rules,saved)
            end
            assert(can("manual") and can("build") and can("plan"))
            assert(not can("resume") and not can("passive",{raw=raw,report="ok"}))
            assert(not can("lineage",{id="p",raw=raw}))
            keeper.completionRemoved=true
            assert(not can("manual"))
        """)
