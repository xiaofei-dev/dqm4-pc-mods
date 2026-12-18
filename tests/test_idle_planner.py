"""Field background scans must never authorize synthesis or training."""
import unittest

import test_field_planner


class IdlePlannerTests(unittest.TestCase):
    def setup_field(self, changed=True):
        vm = test_field_planner.FieldPlannerTests().workspace()
        vm.globals().changeLevel = changed
        vm.execute("""
            local clock=10000
            os.time=function() return clock end
            require("game_language").inField=function() return not away end
            local function clone(v)
                if type(v)~='table' then return v end
                local t={}
                for k,a in pairs(v) do t[k]=clone(a) end
                return t
            end
            local source=r.snapshot
            farm=clone(source())
            r.snapshot=function() return clone(farm) end
            r.scoutSnapshot=function() return clone(farm) end
            keys[6]();advance();keys[8]()
            assert(calls==6 and flagsRead==0 and not ui,trace())
            function wait(t,frames)
                clock=clock+t
                for i=1,frames or 32 do tick() end
            end
            -- Change the first parent while in the field.
            if changeLevel then farm.monsters[1].level=51 end
            wait(1);wait(3)
            function workshop()
                things.LevelMonsterMating={level}
                keys[6]();advance()
                assert(ui and ui.model.screen=="preview",trace())
                assert(not ui.confirm and started==0 and backupGates==0,trace())
            end
        """)
        return vm

    def idle_probe(self, warm=False):
        vm = self.setup_field(warm)
        vm.execute("""
            -- Step one frame at a time, independent of the test runner's speed.
            os.clock=function() return 1 end
            -- The native scout reader supplies levels only for requested IDs.
            local poll=r.scoutSnapshot
            function r.scoutSnapshot(tracked)
                local sample=poll()
                for _,m in ipairs(sample.monsters) do
                    if not tracked or not tracked[m.id] then m.level=nil end
                end
                return sample
            end
            local idle=require('idle_planner')
            local tickIdle=idle.tick
            function idle.tick(cache,...)
                observedCache=cache
                return tickIdle(cache,...)
            end
            tick()
            assert(observedCache and observedCache.variants,trace())
            function startChangedRoster()
                local before=reads
                farm.monsters[1].level=56
                wait(3,1)
                assert(reads==before+1 and observedCache.idle.job,trace())
            end
        """)
        return vm

    def test_idle_new_session_drops_both_banks_even_when_full_read_is_unavailable(self):
        self.idle_probe(warm=True).execute("""
            local cache=observedCache
            assert(cache.warm and cache.variants and cache.edges,trace())
            away=true; wait(4)
            -- The previous job's session is gone. The banks still carry it.
            farm.pairSession='other'
            local poll=r.scoutSnapshot
            local seen=false
            r.scoutSnapshot=function(...)
                seen=true
                return poll(...)
            end
            r.taskSnapshot=function() return nil end
            away=false; wait(4)
            assert(seen and not cache.variants and not cache.warm,trace())
            assert(not cache.edges and not cache.matches and not cache.last and not cache.travel,trace())
            assert(not cache.idleError and not ui and started==0 and flagsRead==0,trace())
        """)

    def test_idle_snapshot_exception_does_not_permanently_disable_precomputation(self):
        self.idle_probe().execute("""
            local snapshot=r.taskSnapshot
            local attempted=false
            function r.taskSnapshot()
                attempted=true
                error('fixture read failure')
            end
            farm.monsters[1].level=56
            wait(3)
            assert(attempted and not observedCache.warm,trace())
            r.taskSnapshot=snapshot
            wait(3)
            assert(observedCache.warm and not observedCache.idleError,trace())
            assert(not ui and started==0 and flagsRead==0 and backupGates==0,trace())
        """)

    def test_idle_interrupt_after_first_snapshot_stops_before_dispatch(self):
        for change in ("hubOpen=true", "farm.pairSession='other'"):
            with self.subTest(change=change):
                self.idle_probe().execute(f"""
                    local before=calls
                    startChangedRoster()
                    {change}
                    wait(0)
                    assert(calls==before and not observedCache.warm,trace())
                    assert(not observedCache.idleError and started==0 and flagsRead==0,trace())
                """)

    def test_idle_checks_hub_between_last_step_and_publication(self):
        self.idle_probe().execute("""
            local search=require('pair_search')
            local step=search.step
            -- Leave the final check between two periodic Hub probes.
            local delayed=false
            function search.step(s,...)
                if s.idleIndex and not delayed then delayed=true; return false end
                local done,rows=step(s,...)
                if done and s.idleIndex then hubOpen=true end
                return done,rows
            end
            startChangedRoster()
            wait(0)
            assert(hubOpen and not observedCache.warm and not observedCache.idleError,trace())
            assert(not trace():find('field precomputation ready',1,true),trace())
        """)

    def test_idle_long_job_rechecks_session_and_tracked_levels_within_sixty_slices(self):
        for change in ("farm.pairSession='new'", "farm.monsters[3].level=58"):
            with self.subTest(change=change):
                self.idle_probe().execute(f"""
                    local search=require('pair_search')
                    local steps=0
                    function search.step(s)
                        assert(s.idleIndex)
                        steps=steps+1
                        return false
                    end
                    startChangedRoster()
                    wait(0,9)
                    local interrupted=observedCache.idle.job
                    assert(steps>0 and interrupted,trace())
                    {change}
                    wait(0,60)
                    assert(not observedCache.idle or observedCache.idle.job~=interrupted,trace())
                    assert(not observedCache.warm and not observedCache.idleError,trace())
                """)

    def test_idle_repeated_provider_failure_backs_off_until_roster_changes(self):
        self.idle_probe().execute("""
            local search=require('pair_search')
            local step,attempts=search.step,0
            function search.step(s)
                assert(s.idleIndex)
                attempts=attempts+1
                return nil,'fixture provider unavailable'
            end
            startChangedRoster()
            wait(0)
            assert(attempts==1,trace())
            for retry=1,7 do
                local elapsed=0
                repeat
                    elapsed=elapsed+1
                    wait(1,10)
                until attempts>retry or elapsed>=60
                assert(attempts==retry+1 and elapsed>=math.min(60,3*2^(retry-1)),
                    'retry '..retry..' after '..elapsed..' seconds: '..trace())
            end
            assert(not observedCache.warm and not observedCache.idleError,trace())
            search.step=step
            farm.monsters[2].level=59
            wait(3)
            assert(observedCache.warm and not ui and flagsRead==0 and started==0,trace())
            workshop()
            assert(trace():find('index=field-ready',1,true),trace())
        """)

    def test_closing_f6_without_changes_does_not_rescan_even_in_another_order(self):
        self.setup_field(False).execute("""
            farm.monsters[1],farm.monsters[2]=farm.monsters[2],farm.monsters[1]
            wait(4);wait(4)
            assert(calls==6 and not trace():find("field precomputation ready",1,true),trace())
            farm.monsters[1],farm.monsters[2]=farm.monsters[2],farm.monsters[1]
            farm.monsters[3].level=52
            wait(4)
            assert(calls==9 and trace():find("field precomputation ready",1,true),trace())
        """)

    def test_checked_idle_preview_carries_to_workshop_and_never_trains(self):
        self.setup_field().execute("""
            assert(trace():find("field precomputation ready",1,true),trace())
            local n=calls
            wait(5)
            assert(n==9 and calls==n and flagsRead==0 and started==0 and backupGates==0,trace())
            workshop()
            assert(calls==n and trace():find("index=field-ready",1,true),trace())
        """)

    def test_roster_changes_and_new_lock_invalidate_background_result(self):
        for change in ("farm.monsters[1].level=53",
                       """local store=require("completed_view").store
                          local bind=store.bind
                          function store:bind(raw,...)
                              local records=bind(self,raw,...)
                              raw.monsters[2].completionToken="new"
                              return records
                          end""",
                       "farm.monsters[2].pairIdentity='changed'", "farm.pairSession='other'",
                       "farm.registered.done=nil", "farm.monsters[3].skills[1].points=19"):
            with self.subTest(change=change):
                vm = self.setup_field()
                vm.execute("assert(trace():find('field precomputation ready',1,true),trace())")
                vm.execute(change)
                vm.execute("""
                    workshop()
                    assert(not trace():find('index=field-ready',1,true),trace())
                """)

    def test_favorite_that_makes_plan_impossible_blocks_replay(self):
        self.setup_field().execute("""
            farm.monsters[2].favorite=true
            things.LevelMonsterMating={level}
            keys[6]();advance()
            assert(trace():find('search stopped',1,true),trace())
            assert(not trace():find('index=field-ready',1,true) and started==0,trace())
        """)

    def test_idle_incremental_reads_only_changed_parent_edges(self):
        self.setup_field().execute("""
            local n=calls
            farm.monsters[3].level=52
            wait(4)
            assert(calls-n==3,trace()..' queries='..(calls-n))
            farm.monsters[5]={
                id='e',kind='p',level=55,plus=0,pairIdentity='new',unspent=0,
                nickname='',protected=false,skills={{id='hp1',points=0}}}
            wait(4)
            assert(calls-n==7,trace()..' queries='..(calls-n))
            table.remove(farm.monsters,5)
            wait(4)
            assert(calls-n==7,trace())
            workshop()
            assert(trace():find('index=field-ready',1,true),trace())
        """)

    def test_idle_rebind_does_not_erase_last_foreground_tie_breaker(self):
        self.setup_field().execute("""
            local routes=require("species_routes")
            local db,preview={}, {plans={x=true}}
            routes.rememberHint({db=db},preview)
            local revision=routes.idleHint(db)
            local idle={idleIndex=true,routeHint={plans={x=true}}}
            routes.forgetPlan(db,"x",idle)
            assert(preview.plans.x and revision==routes.idleHint(db))
            assert(not idle.routeHint.plans.x)
            routes.forgetPlan(db,"x")
            assert(not preview.plans.x and revision~=routes.idleHint(db))
        """)

    def test_hub_or_field_loss_stops_unfinished_job(self):
        for key in ("hubOpen", "away"):
            with self.subTest(key=key):
                vm = self.setup_field()
                vm.execute(f"""
                    local n=calls
                    farm.monsters[1].level=60
                    wait(0)
                    {key}=true
                    wait(4)
                    assert(calls==n and not ui and started==0,trace())
                    {key}=false
                    workshop()
                    assert(not trace():find("index=field-ready",1,true),trace())
                """)
