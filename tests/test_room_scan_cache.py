"""A rebuilt parent page may reuse checked values, never an input or consent."""
import unittest

import test_room_view
import test_scan_reuse


class RoomScanCacheTests(unittest.TestCase):
    def setUp(self):
        fixture = test_scan_reuse.RepeatScanTests()
        fixture.setUp()
        self.vm = fixture.vm
        test_room_view.RoomViewTests.install_room(self.vm)
        self.vm.execute("""
            things.LevelMonsterMating={level}
            -- Reserve 'queries' for the planner fixture's native counters.
            function FindAllOf(name) return things[name] end
            queries=0
            raw.nativeRoster,raw.pairSession=true,'session'
            for _,m in ipairs(raw.monsters) do m.pairIdentity='proof-'..m.id end
            function openRoom()
                scene=assert(R.resolveOpen(pc,true))
                room,continuity=assert(R.identity(scene,true,raw.pairSession))
                return R.identity(scene,true),R.identity(scene)
            end
            function reopen()
                R.reset()
                root,owner,w=obj(),obj(),widget(w.name)
                owner._widget={obj=w}
                root._select_parent_and_child=owner
                level._monster_mating=root
                return openRoom()
            end
            function travel()
                cache=require('scan_reuse').afterTravel(cache)
                R.reset()
                pc,localWorld,subWorld=obj(),obj(),obj()
                localWorld.instance,subWorld.instance,pc.world=gm,gm,localWorld
                level.world=subWorld
                return reopen()
            end
        """)

    def test_fresh_page_and_selection_with_same_verified_roster(self):
        self.vm.execute("""
            local button,execution=openRoom()
            local cold=run(false)
            assert(cold.reuseReason=='cold' and cold.nativePairReads==6)
            cold.preparedScope.cursor=2
            local newButton,newRoot=reopen()
            assert(button~=newButton and execution~=newRoot)
            local repeatScan=run(true)
            assert(repeatScan.reuseReason=='hit' and repeatScan.preparedScope.cursor==1)
            assert(repeatScan.preparedScope~=cold.preparedScope)
            raw.monsters[1].level=34
            reopen()
            local partial=run(false)
            assert(partial.reuseReason=='roster' and partial.nativePairReads==3 and partial.pairCacheHits==3)
            raw.monsters[2].pairIdentity='new'
            reopen()
            local changed=run(false)
            assert(changed.nativePairReads==3 and changed.pairCacheHits==3)
            policy.minLevel=28
            local rules=run(false)
            assert(rules.reuseReason=='rules' and rules.pairCacheHits==6)
        """)

    def test_new_owner_world_save_or_incomplete_proof(self):
        self.vm.execute("""
            openRoom()
            run(false)
            raw.pairSession='other'
            reopen()
            local fresh=run(false)
            assert(fresh.reuseReason=='session' and fresh.nativePairReads==6)
            pc.world=obj()
            pc.world.instance=gm
            assert(not R.identity(scene,true,raw.pairSession))
            reopen()
            assert(run(false).nativePairReads==6)
            pc=obj()
            pc.world=localWorld
            reopen()
            assert(run(false).nativePairReads==6)
            localWorld.instance=obj()
            assert(not R.identity(scene,true,raw.pairSession))
            localWorld.instance=gm
            raw.monsters[1].pairIdentity=nil
            reopen()
            local partial=run(false)
            assert(partial.reuseReason=='partial-identity' and partial.nativePairReads==3 and not cache.last)
            owner._widget.obj=nil
            room=R.identity(scene,true,raw.pairSession)
            assert(not room and run(false).reuseReason=='unverified' and not cache.edges)
        """)

    def test_map_transition_rebinds_only_verified_values(self):
        self.vm.execute("""
            local button,execution=openRoom()
            local original=run(false)
            assert(original.nativePairReads==6 and continuity)
            original.preparedScope.cursor=2
            local before=room
            travel()
            local b,e=travel()
            assert(not cache.last and cache.travel and button~=b and execution~=e and before~=room)
            local again=run(true)
            assert(again.reuseReason=='travel-hit' and again.preparedScope.cursor==1)
            assert(run(true).reuseReason=='hit')
            travel()
            policy.minLevel=28
            local other=run(false)
            assert(other.reuseReason=='rules' and other.pairCacheHits==6)
            policy.minLevel=30
            assert(run(true).reuseReason=='hit')
        """)

    def test_travel_discards_incomplete_or_changed_evidence(self):
        self.vm.execute("""
            openRoom()
            local pending=start()
            travel()
            local done
            repeat done=search.step(pending,64,1) until done
            assert(not cache.last and run(false).nativePairReads==6)
            for _,change in ipairs({
                function() gm=obj() end,
                function() raw.pairSession='reloaded' end,
                function() raw.saveKey='another-save' end,
                function() raw.monsters[1].pairIdentity='replacement' end,
                function() raw.monsters[2].level=31 end,
                function() raw.registered.q=true end,
                function() raw.monsters[5].pairIdentity=nil end,
            }) do
                change()
                travel()
                local miss=run(false)
                assert(miss.nativePairReads==6 and (miss.reuseReason=='travel-session'
                    or miss.reuseReason=='travel-roster'),miss.reuseReason)
            end
            travel()
            assert(not cache.variants and run(false).nativePairReads==6)
        """)

    def test_medium_scan_can_expand_only_after_sustained_work(self):
        self.vm.execute("""
            local s={scanTicks=0}
            for i=0,4 do
                s.scanTicks=i
                assert(search.frameBudget(s,i/40)==0.003)
            end
            s.scanTicks=5
            assert(search.frameBudget(s,5/40)==0.006)
            assert(search.frameBudget(s,3)==0.006)
            s.scanTicks=121
            assert(math.abs(search.frameBudget(s,3.025)-0.009)<0.000001)
            assert(search.frameBudget(s,4)==0.006)
            for i=1,80 do search.frameBudget(s,3+i/150) end
            assert(search.frameBudget(s,4)==0.003)
            for _,k in ipairs({'resume','onlyPairs','reused'}) do
                s[k]=true
                s.tickInterval=0.030
                assert(search.frameBudget(s,8)==0.003)
                s[k]=nil
            end
        """)
