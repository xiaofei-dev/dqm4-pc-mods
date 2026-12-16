"""Top-to-bottom SP assignment requires a proven birth and verified readback."""
import unittest

from mod_paths import SYNTH_SCRIPTS
import test_completed_store


class CompletedPointsTests(unittest.TestCase):
    def setUp(self):
        test_completed_store.CompletedStoreTests.setUp(self)
        self.vm.execute("""
            points=require("completed_points")
            bridge=require("roster")
            requests,logs={},{}
            function log(msg) logs[#logs+1]=msg end
            bridge.invoke=function(name,request)
                assert(name=="roster_completed_points")
                requests[#requests+1]=request
                if throw then error("native load failed") end
                if reject then return nil,"readback failed" end
                return true
            end
            body.experience,body.nickname,body.pairIdentity=150,"Gold","12"
            body.personality,body.size="気まぐれ","L"
            body.skills[1].points=30
            body.unspent=130
            perfect()
            function archive()
                assert(F.refresh(raw,p,db,log,ledger))
                assert(body.completed and body.favorite)
            end
            function run(id) return points.apply(raw,ledger,db,log,id) end
            function spent(n,id)
                local ok,actual=run(id)
                assert(ok and actual==n,tostring(actual))
            end
        """)

    def test_uses_saved_order_not_current_comparison_or_birth_slots(self):
        self.vm.execute(r"""
            p.builds[1].skills={'c','a','b'}
            archive()
            p.builds[1].skills={'a','b','c'}
            restart()
            local before=B.fingerprint(body)
            spent(0,nature.id)
            assert(#requests==0)
            spent(130,body.id)
            assert(#requests==1 and B.fingerprint(body)~=before)
            assert(requests[1]=="11\t12\tM\t01\t44\t150\t70\t130\t1\t0\t0\t476f6c64\t30\t61:30\t62:0\t63:0\n"..
                "01,130,63,0,100,61,30,30,62,0,0")
            assert(body.skills[1].points==60 and body.skills[2].points==0 and body.skills[3].points==100)
            assert(body.unspent==0 and body.favorite and body.completed)
            spent(0)
            body.unspent=160
            spent(140)
            assert(body.unspent==20 and body.skills[1].points==100 and body.skills[2].points==100)
            spent(0)
            assert(#requests==2)
        """)

    def test_only_target_trees_receive_points(self):
        self.vm.execute(r"""
            p.builds[1].skills={'a'}
            archive()
            spent(70)
            assert(body.unspent==60 and body.skills[1].points==100)
            assert(body.skills[2].points==0 and body.skills[3].points==0)
            assert(requests[1]:match("\n01,130,61,30,70,62,0,0,63,0,0$"))
            spent(0)
        """)

    def test_newborn_points_change_only_its_batch_fingerprint(self):
        self.vm.execute("""
            local a,b=mon("11","P","a","c"),mon("12","Q","b","other")
            local c,d=mon("13","P","a","extra"),mon("14","Q","b","other")
            raw.monsters,raw.registered={a,b,c,d},{P=true,Q=true}
            a.pairIdentity,b.pairIdentity,c.pairIdentity,d.pairIdentity="13","14","15","16"
            local first={a=a.id,b=b.id,species="D",skills={"a","b","c"},skillPoints={30,0,0}}
            local nextPair={a=c.id,b=d.id,species="Z",skills={"a","b"},skillPoints={0,0}}
            local job=assert(B.prepare({first,nextPair},raw,"room",p))
            assert(B.confirm(job,raw,"room"))
            assert(B.advance(job,raw,"room",0,function() return true,nil,body.id end))
            body.level=1
            raw.monsters={body,c,d}
            assert(B.advance(job,raw,"room",1,nil,false,"ranch"))
            assert(job.index==2 and job.lastBornId==body.id)
            assert(F.newborn(raw,job,db,log,ledger))
            assert(body.completed and body.favorite and B.recheck(job,raw))
            local prior=job.expected[body.id]
            spent(130,job.lastBornId)
            assert(body.pairIdentity=="12" and raw.pairSession=="11")
            assert(B.fingerprint(body)~=prior and not B.recheck(job,raw))
            job.expected[body.id]=B.fingerprint(body)
            assert(B.recheck(job,raw))
            c.unspent=c.unspent+1
            assert(not B.recheck(job,raw))
        """)

    def test_no_mutation_without_full_identity_or_for_manual_comparison(self):
        self.vm.execute("""
            archive()
            raw.nativeRoster=nil
            spent(0)
            raw.nativeRoster=true
            body.pairIdentity=nil
            spent(0)
            body.pairIdentity="12"
            body.favorite=false
            spent(0)
            body.favorite=true
            body.plus=69
            spent(0)
            body.plus=70
            body.parents=nil
            spent(0)
            perfect()
            assert(ledger:remove(body))
            spent(0)
            assert(F.manual(raw,body,log,ledger))
            assert(ledger.records[body.id] and not ledger.records[body.id].build)
            spent(0)
            assert(body.unspent==130 and #requests==0)
        """)

    def test_cross_checked_field_member_can_train_without_authorizing_favorites(self):
        self.vm.execute("""
            archive()
            raw.nativeRoster=nil
            spent(0)
            raw.itemRoster=true
            assert(not bridge.memberProof(raw,body))
            body.favorite=false
            assert(not bridge.completedPointProof(raw,body))
            package.loaded.roster=nil
            package.loadlib=function() error("field favorite call must not reach the bridge") end
            assert(not require("roster").favoriteBuild(raw,body))
            spent(0)
            body.favorite=true
            body.party,body.reserve=true,true
            assert(not run() and #requests==0)
            body.reserve=false
            spent(130)
            assert(#requests==1 and requests[1]:find("\\t130\\t1\\t1\\t0\\t",1,true))
            body.party,body.reserve=false,true
            body.unspent=20
            spent(20)
            assert(#requests==2 and requests[2]:find("\\t20\\t1\\t0\\t1\\t",1,true))
            assert(not raw.nativeRoster and not bridge.memberProof(raw,body))
        """)

    def test_invalid_caps_or_native_failure_leave_local_snapshot_intact(self):
        self.vm.execute("""
            archive()
            local before=B.fingerprint(body)
            db.maxPoints.a=nil
            assert(not run() and #requests==0)
            db.maxPoints.a=100
            reject=true
            local ok,why=run()
            assert(not ok and why=="readback failed" and logs[#logs]:find(why,1,true))
            throw=true
            assert(not run() and #requests==2)
            assert(B.fingerprint(body)==before and body.completed and body.favorite)
        """)

    def test_shipped_bridge(self):
        self.assertIn(b"roster_completed_points\0", (SYNTH_SCRIPTS / "synthesis_roster.dll").read_bytes())
