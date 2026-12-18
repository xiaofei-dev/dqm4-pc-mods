"""Simultaneous material crosses share stock but must not spend one parent twice."""
import unittest

import test_seed_reserve


class PendingReserveHud(unittest.TestCase):
    def setUp(self):
        test_seed_reserve.SeedReserveTests.setUp(self)
        self.vm.execute("""
            build(2,d,"t")
            left=add("new3",k,100)
            right=add("new4",k,100)
            left.skills,right.skills={{id="donor"}},{{id="donor"}}
            settings.thresholds={donor=6}
            refresh()
            function check(a,b,n)
                local first,search=demand("donor",1)
                assert(first.brief:find("× 3",1,true) and first.count==3)
                local second=supply.task({donor=1},settings,db,raw,true,2,a,b)
                search.buildReport[2]={seedTask=second}
                assert(tracker.seedTasks(search))
                local row=assert(due())
                assert(row.count==n and row.action:find("× "..n,1,true))
                return first.seedLoss,second.seedLoss
            end
        """)

    def test_shared_floor_paid_once_then_one_copy_for_each_loss(self):
        self.vm.execute("""
            -- 4 held, 6 minimum, two different pairs each spend 1.
            local first,second=check(left.id,right.id,4)
            for n=3,0,-1 do
                add("extra"..n,s,1).skills={{id="donor"}}
                rescan()
                local row=due()
                if n>0 then assert(row.count==n and row.action:find("× "..n,1,true))
                else assert(not row) end
            end
            -- Recounting the shared bill must not mutate the individual receipts.
            assert(first.needs[1].total==7 and second.needs[1].total==7)
            assert(settings.thresholds.donor==6)
        """)

    def test_shared_parent_or_new_lock_suppresses_second_debit(self):
        self.vm.execute("""
            check("2","1",3)
            check("2",right.id,3)
            check(left.id,right.id,4)
            locks.inspect=function() return {held={[left.id]=true}} end
            rescan()
            assert(due().count==3)
        """)

    def test_related_tiers_pay_one_shared_floor(self):
        self.vm.execute("""
            local one,two,last="すばやさアップ１","すばやさアップ２","すばやさアップ４"
            settings.family={[one]=last,[two]=last,[last]=last}
            settings.families={[last]={one,two,last}}
            settings.thresholds={[last]=6}
            for _,m in ipairs({raw.monsters[1],raw.monsters[2]}) do m.skills={{id=two}} end
            left.skills,right.skills={{id=last}},{{id=last}}
            local first=supply.task({[two]=1},settings,db,raw,true,3,"1","2")
            local second=supply.task({[last]=1},settings,db,raw,true,2,left.id,right.id)
            local function bill()
                local pending=supply.pending({[2]=first.seedLoss,[4]=second.seedLoss},db,raw,true)
                assert(pending[4] and not pending[4][1])
                return pending[2][1].count
            end
            assert(bill()==4)
            add("extra",s,1).skills={{id=one},{id=two}}
            assert(bill()==2)
            add("other",s,1).skills={{id="different"}}
            assert(bill()==2)
        """)


if __name__ == "__main__":
    unittest.main()
