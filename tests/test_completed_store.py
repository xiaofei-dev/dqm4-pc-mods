"""Completed individuals remain protected across training, edits and restarts."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import test_build_peak


class CompletedStoreTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.settings = Path(directory.name) / "settings"
        self.vm.globals().path = self.settings.as_posix()
        self.vm.execute("""
            Store=require("completed_store")
            F=require("build_favorites")
            ledger=assert(Store.open(path))
            raw={nativeRoster=true,pairSession='11',monsters={body,nature},pedigree={}}
            p=goldPolicy()
            stars={}
            function log() end
            require('roster').favoriteBuild=function(snapshot,m)
                assert(snapshot==raw and raw.nativeRoster and raw.pairSession)
                stars[#stars+1]=m.id
                return not fail
            end
            function restart()
                ledger=assert(Store.open(path))
                return assert(ledger:bind(raw))
            end
        """)

    def test_archives_after_checks_before_book_at_level_one_and_before_favorite(self):
        self.vm.execute("""
            assert(F.refresh(raw,p,db,log,ledger))
            assert(not body.completed and #stars==0)
            perfect()
            body.level,body.personality,body.size=1,"気まぐれ","L"
            body.plus=69
            assert(F.refresh(raw,p,db,log,ledger))
            assert(not body.completed and #stars==0)
            body.plus=70
            body.skills[3].id='extra'
            assert(F.refresh(raw,p,db,log,ledger))
            assert(not body.completed and #stars==0)
            body.skills[3].id='c'
            fail=true
            assert(F.refresh(raw,p,db,log,ledger))
            assert(body.completed and not body.favorite and #stars==1)
            p.builds[1].skills[1]='other'
            local record=restart()[body.id]
            assert(record.kind=='D' and record.build.focus==6 and record.build.size=='S')
            assert(record.build.skills[1]=='a' and not nature.completed)
            fail=false
            assert(F.refresh(raw,{builds={}},db,log,ledger))
            assert(body.favorite and body.protected and #stars==2)
            assert(F.refresh(raw,nil,db,log,ledger))
            assert(#stars==2)
        """)

    def test_existing_favorite_preserved_even_after_removal_and_refresh(self):
        self.vm.execute("""
            perfect()
            body.favorite=true
            assert(F.refresh(raw,p,db,log,ledger))
            assert(body.completed and #stars==0)
            assert(ledger:remove(body))
            assert(not body.completed and body.favorite)
            body.favorite=false
            restart()
            assert(F.refresh(raw,p,db,log,ledger))
            assert(not body.completed and not body.favorite and #stars==0)
            assert(F.manual(raw,body,log,ledger))
            assert(body.completed and body.favorite and #stars==1)
            assert(restart()[body.id])
        """)

    def test_manual_field_lock_and_comparison_persist_without_changing_preferences(self):
        self.settings.write_bytes(b"untouched settings")
        self.vm.execute("""
            raw.nativeRoster=nil
            assert(F.manual(raw,nature,log,ledger))
            assert(nature.completed and not nature.favorite and #stars==0)
            assert(ledger:choose(nature,"team-id/4"))
            assert(restart()[nature.id].choice=="team-id/4")
            assert(ledger:choose(nature,"build-6S/智慧/知識/わざ"))
            assert(restart()[nature.id].choice=="build-6S/智慧/知識/わざ")
            assert(ledger:choose(nature,nil))
            assert(not restart()[nature.id].choice)
            raw.nativeRoster=true
            assert(F.refresh(raw,{builds={}},db,log,ledger))
            assert(stars[1]==nature.id and nature.favorite and not body.completed)
        """)
        self.assertEqual(self.settings.read_bytes(), b"untouched settings")
        self.assertFalse(Path(str(self.settings) + ".0").exists())
        self.assertFalse(Path(str(self.settings) + ".1").exists())

    def test_binding_ignores_training_but_rejects_reused_id_and_cross_save(self):
        self.vm.execute("""
            perfect()
            raw.saveKey="slot-1"
            assert(F.manual(raw,body,log,ledger))
            local other=known(mon(body.id,'D','b','c','a'),{'D','Q'},{'D','P','Q','Z'})
            other.plus,other.level,other.experience,other.unspent=70,100,99999,33
            other.personality,other.size,other.nickname='普通','L','new'
            other.skills[3].points=33
            raw.monsters,raw.pairSession={other},'22'
            assert(restart()[body.id] and other.completed)
            assert(not ledger:remove(body) and not ledger:choose(body,"stale"))
            assert(not F.manual(raw,body,log,ledger))
            local function different()
                assert(F.refresh(raw,{},db,log,ledger))
                assert(not other.completed and not other.favorite and #stars==1)
            end
            raw.saveKey='slot-2'
            different()
            raw.saveKey='slot-1'
            other.kind='Q'
            different()
            other.kind='D'
            other.plus=69
            different()
            other.plus=70
            other.skills[1].id='extra'
            different()
            other.skills[1].id='b'
            other.grandparents[1]='Z'
            different()
            other.grandparents=nil
            assert(F.refresh(raw,{},db,log,ledger))
            assert(other.completed and not other.favorite and #stars==1)
            other.grandparents={'D','P','Q','Z'}
            assert(F.refresh(raw,{},db,log,ledger))
            assert(other.completed and other.favorite and #stars==2)
            raw.monsters={other,body}
            assert(not ledger:bind(raw))
            assert(not ledger:remove(other))
        """)

    def test_newborn_updates_only_the_verified_individual(self):
        self.vm.execute("""
            perfect()
            body.personality='気まぐれ'
            S.bindBuilds(p,raw.monsters,raw)
            local job={lastBornId=body.id,pairSession='bad',policy=p,expected={
                [body.id]=B.fingerprint(body),[nature.id]='unchanged'}}
            assert(F.newborn(raw,job,db,log,ledger))
            assert(not body.completed and #stars==0)
            job.pairSession=raw.pairSession
            body.unspent=23
            assert(F.newborn(raw,job,db,log,ledger))
            assert(not body.completed and #stars==0)
            body.unspent=0
            assert(F.newborn(raw,job,db,log,ledger))
            assert(body.completed and body.favorite and #stars==1)
            assert(job.expected[body.id]==B.fingerprint(body) and job.expected[nature.id]=='unchanged')
            assert(restart()[body.id] and not nature.completed)
        """)

    def test_identical_siblings_and_separate_save_keys_keep_independent_choices(self):
        self.vm.execute("""
            perfect()
            local twin=known(mon('05','D','a','b','c'),body.parents,body.grandparents)
            twin.plus=70
            raw.saveKey,raw.monsters='one',{body,twin}
            assert(F.refresh(raw,p,db,log,ledger))
            assert(body.completed and not twin.completed and #stars==1)
            assert(ledger:choose(body,'coop/2'))
            assert(F.manual(raw,twin,log,ledger))
            assert(ledger:choose(twin,'scout/1'))
            raw.saveKey='two'
            assert(not next(restart()))
            assert(F.manual(raw,body,log,ledger))
            assert(ledger:choose(body,'coop/3'))
            raw.saveKey='one'
            local first=restart()
            assert(first[body.id].choice=='coop/2' and first[twin.id].choice=='scout/1')
            assert(ledger:remove(body))
            raw.monsters={twin}
            assert(restart()[twin.id].choice=='scout/1')
            raw.saveKey,raw.monsters='two',{body}
            assert(restart()[body.id].choice=='coop/3')
        """)

    def test_no_disk_reads_during_bind_and_no_false_unlock_on_failed_publish(self):
        self.vm.execute("""
            assert(F.manual(raw,body,log,ledger))
            local stale=assert(Store.open(path))
            assert(stale:bind(raw))
            local original=io.open
            io.open=function() error('disk access during roster refresh') end
            assert(ledger:bind(raw)[body.id])
            assert(F.refresh(raw,{},db,log,ledger))
            io.open=original
            assert(ledger:choose(body,"pve/1"))
            assert(not stale:remove(body))
            local rename=os.rename
            os.rename=function() return nil,'failed' end
            assert(not ledger:remove(body))
            assert(not F.manual(raw,nature,log,ledger))
            os.rename=rename
            assert(body.completed and body.favorite and #stars==1)
            assert(restart()[body.id].choice=="pve/1" and not nature.completed)
        """)

    def test_corrupt_archive_fails_closed(self):
        self.vm.execute("assert(F.manual(raw,body,log,ledger))")
        archive = Path(str(self.settings) + ".completed.1")
        contents = archive.read_bytes()
        archive.write_bytes(contents[:-1])
        self.vm.execute("""
            assert(not Store.open(path))
            assert(not ledger:remove(body))
            assert(body.completed)
        """)
