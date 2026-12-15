"""Exercise modal release and F8 through the shipped Lua driver and birth adapter."""
import unittest

import test_batch_review_entry


class SynthesisHandoffTests(unittest.TestCase):
    def fixture(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute(r"""
            setFast(false)
            now,steps,retries=0,0,0
            os.clock=function() return now end
            local view=require('search_view')
            view.inputRestored=function() return not held end
            view.hasModal=function() return held end
            view.tick=function() if held then retries=retries+1 end end
            local driver=require('batch_driver')
            local tickDriver=driver.tick
            driver.tick=function(...) steps=steps+1; return tickDriver(...) end
            function advance(t)
                now=t
                for i=1,12 do tick() end
            end
            function begin()
                keys[9](); P.confirm(ui,true)
                assert(started>0 and backupCalls[#backupCalls]=='publish\nfixture-id')
            end
        """)
        return vm

    def test_stalled_input_stops_without_mutation_and_late_recovery_needs_fresh_confirmation(self):
        self.fixture().execute(r"""
            held=true; begin(); advance(0); advance(4)
            assert(#backupCalls==2 and steps==0)
            advance(5)
            assert(#backupCalls==3 and backupCalls[3]:find('end\tstopped\t',1,true))
            assert(text:find('0 / 2',1,true) and text:find('输入仍在恢复',1,true),text)
            local before=retries
            advance(6); assert(retries>before)
            held=false; advance(180); keys[13](); advance(181)
            assert(steps==0 and #backupCalls==3)
            keys[6](); retrieve(); begin()
            terminal='done'; advance(182)
            assert(started==2 and steps==1 and #backupCalls==6)
        """)

    def test_restore_before_deadline_or_cancel_during_handoff(self):
        for outcome in ('restore', 'cancel', 'late'):
            with self.subTest(outcome=outcome):
                vm = self.fixture()
                vm.globals().outcome = outcome
                vm.execute(r"""
                    held=true; begin(); advance(0)
                    if outcome=='cancel' then keys[8]() end
                    terminal='done'; held=false
                    advance(outcome=='late' and 6 or 1); advance(10)
                    local expected=({restore='done',cancel='cancelled',late='stopped'})[outcome]
                    assert(steps==(outcome=='restore' and 1 or 0))
                    assert(#backupCalls==3 and backupCalls[3]:find('end\t'..expected..'\t',1,true))
                """)

    def birth_fixture(self, fast=False, clock=None, workshop=False):
        vm = self.fixture()
        vm.globals().fastFixture = fast
        vm.globals().clockFixture = clock is not None
        vm.globals().workshopFixture = workshop
        if clock is not None:
            vm.execute(clock)
        vm.execute(r"""
            if fastFixture then setFast(true,clockFixture) end
            local stage='parents_and_child'
            require('room_view').observe=function() return {stage=stage,details={}} end
            local api=require('mating_controller')
            api.snapshot=require('roster').snapshot
            api.parents=function() stage='skills'; return 'child_submitted' end
            api.skills=function() stage='final_confirm'; return 'skills_selected' end
            commits,wires,births=0,{},0
            require('resume_journal').open().event=function(_,index,phase,id)
                if phase=='born' then
                    assert(index==commits and id==tostring(8+index))
                    births=births+1
                end
                return true
            end
            api.confirm=function(_,row)
                commits=commits+1
                local live=api.snapshot().monsters
                local child={id=tostring(8+commits),kind=row.species,level=1,plus=1,
                    unspent=0,protected=false,skills={}}
                for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
                for i=#live,1,-1 do
                    if live[i].id==row.a or live[i].id==row.b then table.remove(live,i) end
                end
                live[#live+1]=child
                stage='no_screen'
                return true,nil,child.id
            end
            -- Preserve the real Lua wire encoder. Only the DLL boundary is simulated.
            boundController=api
            package.loaded.mating_controller=nil
            package.loadlib=function(_,symbol)
                assert(symbol=='mating_post_birth')
                return function(wire)
                    wires[#wires+1]=wire
                    local first=(commits-1)*3+1
                    if #wires==first then return 'choice_sent' end
                    if wire~=wires[first] then return nil,'different continuation choice' end
                    if #wires==first+1 then return 'wait' end
                    if reject then return nil,'native post-birth check failed' end
                    -- The native No choice exits synthesis. A passive result
                    -- overlay cannot reopen that screen after the fact.
                    stage=wire:sub(1,1)=='1' and 'parents_and_child' or 'outside'
                    return placements and placements[commits] or 'birth_finished'
                end
            end
            local postBirth=require('mating_controller').postBirth
            api.postBirth=function(root,...)
                assert(root==nil,'post-birth call still holds a selection controller')
                return postBirth(root,...)
            end
            if workshopFixture then require('search_view').canAutoOpen=function() return true end end
            begin()
            if fastFixture then
                now=1
                for i=1,6 do tick() end
            else
                advance(1)
            end
            assert(commits==1 and #wires==0 and births==0,text)
        """)
        return vm

    def test_fast_skip_and_return_still_verify_every_pair_once(self):
        self.birth_fixture(True).execute(r"""
            assert(steps==3)
            setFast(false) -- latched until next confirmation
            local pace=require('birth_pace')
            local active=false
            pace.begin=function(pc,world,t)
                assert(pc and world and t==now)
                active=true
                return true
            end
            pace.reset=function() active=false end
            local api=boundController
            local post=api.postBirth
            api.postBirth=function(...)
                api.postBirth=post
                return 'cinematic_skipped'
            end
            for i=1,3 do tick() end
            assert(not active and steps==3)
            tick()
            assert(active and steps==4)
            for i=1,5 do tick() end
            assert(active and #wires==0)
            tick()
            assert(not active and #wires==1)
            for i=1,6 do tick() end
            assert(#wires==3 and births==1 and commits==1)
            for t=2,10 do advance(t) end
            assert(commits==2 and births==2 and #wires==6,text)
        """)

    def test_fast_stop_releases_fade_and_finishes_only_submitted_pair(self):
        self.birth_fixture(True).execute(r"""
            local pace=require('birth_pace')
            local active=false
            pace.begin=function() active=true; return true end
            pace.reset=function() active=false end
            local api=boundController
            local post=api.postBirth
            api.postBirth=function(...)
                api.postBirth=post
                return 'cinematic_skipped'
            end
            for i=1,4 do tick() end
            assert(active)
            keys[8]()
            assert(not active)
            for t=2,10 do advance(t) end
            assert(commits==1 and births==1 and #wires==3,text)
        """)

    def test_birth_never_reads_retired_level_even_on_idle_diagnostic_ticks(self):
        self.birth_fixture().execute(r"""
            local room=require('room_view')
            local old=room.resolve()
            local touches,lookups=0,0
            local function stale()
                touches=touches+1
                error('the old LevelMonsterMating no longer exists')
            end
            old._monster_mating=nil
            setmetatable(old,{__index=stale})
            local observe=room.observe
            local fresh={_monster_mating={IsValid=function() return true end}}
            room.observe=function(scene,...)
                if scene~=fresh or births~=commits then return stale() end
                return observe(scene,...)
            end
            room.identity=function(scene)
                if scene~=fresh or births~=commits then return stale() end
                return 'new-room'
            end
            room.resolve=function(_,requireRoot,narrow)
                if births~=commits or not requireRoot or not narrow then return stale() end
                lookups=lookups+1
                if lookups>1 then return fresh end
            end
            for t=2,16 do advance(t) end
            assert(touches==0 and lookups==2,'unexpected stale access or discovery during birth')
            assert(commits==2 and births==2 and #wires==6,text)
            assert(backupCalls[#backupCalls]:find('end\tdone\t',1,true))
        """)

    def test_return_menu_discovers_the_rebuilt_room_after_the_final_birth(self):
        self.birth_fixture(workshop=True).execute(r"""
            local room,view=require('room_view'),require('search_view')
            local old=room.resolve()
            local newRoot={IsValid=function() return true end}
            local fresh={_monster_mating=newRoot}
            local reads,opens,retired=0,0,0
            local roster=require('roster')
            local snapshot=roster.snapshot
            local refreshed=false
            roster.snapshot=function()
                local raw=snapshot()
                if reads>=3 then
                    assert(#raw.monsters==2 and raw.monsters[1].id=='9' and raw.monsters[2].id=='10')
                    refreshed=true
                end
                return raw
            end
            old._monster_mating=nil
            setmetatable(old,{__index=function() retired=retired+1;error('retired actor') end})
            room.resolve=function() return fresh end
            room.resolveOpen=function()
                assert(births==2 and commits==2)
                reads=reads+1
                if reads>1 then return fresh end
            end
            view.beginParentSession=function(root)
                assert(root==newRoot and births==2)
                opens=opens+1
            end
            for t=2,20 do advance(t) end
            assert(retired==0 and reads==3 and opens==1 and refreshed)
            assert(ui.model.screen=='status' and ui.model.tabs[2].id=='settings')
            assert(not ui.confirm and commits==2 and births==2)
        """)

    def test_return_menu_retries_transient_roster_failure_without_submitting_another_pair(self):
        for fast in (False, True):
            with self.subTest(fast=fast):
                self.birth_fixture(fast, workshop=True).execute(r"""
                    local roster,view=require('roster'),require('search_view')
                    local snapshot=roster.snapshot
                    local opens,retries=0,0
                    roster.snapshot=function()
                        if births==2 and retries<1 then
                            retries=retries+1
                            return nil,'paddock loading'
                        end
                        return snapshot()
                    end
                    view.beginParentSession=function() opens=opens+1 end
                    for t=2,24 do advance(t) end
                    assert(retries==1 and opens==1 and ui.model.screen=='status')
                    assert(ui.model.tabs[2].id=='settings' and not ui.confirm)
                    assert(commits==2 and births==2 and #wires==6)
                """)

    def test_missing_parent_screen_after_birth_times_out_without_replaying_commit(self):
        self.birth_fixture().execute(r"""
            local room=require('room_view')
            local lookups=0
            room.resolve=function() lookups=lookups+1 end
            for t=2,5 do advance(t) end
            advance(5.1); advance(5.2)
            assert(lookups==1 and commits==1 and births==1)
            advance(70)
            assert(commits==1 and births==1 and #wires==3)
            assert(backupCalls[#backupCalls]:find('end\tstopped\t',1,true))
        """)

    def test_setting_changes_after_confirmation_stop_before_selection_or_submission(self):
        for when in ('beforeParents','beforeCommit'):
            with self.subTest(when=when):
                vm=self.fixture()
                vm.globals().when=when
                vm.execute(r"""
                    local api,roster=require('mating_controller'),require('roster')
                    local stage='parents_and_child'
                    local selections,commits,allocations=0,0,0
                    require('room_view').observe=function() return {stage=stage,details={}} end
                    api.snapshot=roster.snapshot
                    api.allocate=function() allocations=allocations+1 end
                    if when=='beforeParents' then
                        -- Ensure this case would really spend a point without the guard.
                        keys[8]()
                        local search=require('pair_search')
                        local step=search.step
                        roster.snapshot().monsters[1].unspent=1
                        search.step=function(...)
                            local done,rows=step(...)
                            rows[1].cost=1
                            rows[1].allocation={a={unspent=1,skills={{id='hp2',points=0,add=1}}},
                                b={unspent=0,skills={{id='hp1',points=0,add=0}}}}
                            return done,rows
                        end
                        api.previewSkills=function() return {slots=1,skills={{id='hp1',points=0}}} end
                        keys[6](); retrieve()
                    end
                    api.parents=function()
                        selections=selections+1
                        stage='skills'; return 'child_submitted'
                    end
                    api.skills=function()
                        roster.matingOptions=function() return '10' end
                        stage='final_confirm'; return 'skills_selected'
                    end
                    api.confirm=function() commits=commits+1 end
                    begin()
                    if when=='beforeParents' then
                        assert(consumed[1].allocation and consumed[1].cost==1)
                        roster.matingOptions=function() return '01' end
                    end
                    advance(1); advance(2)
                    assert(selections==(when=='beforeParents' and 0 or 1) and commits==0 and allocations==0)
                    assert(text:find('0 / 2',1,true) and
                        text:find(when=='beforeParents' and '配种后的命名' or '配种后送至寄放所',1,true),text)
                    assert(backupCalls[#backupCalls]:find('end\tstopped\t',1,true))
                """)

    def test_setting_read_failure_after_commit_verifies_the_birth_before_stopping(self):
        self.birth_fixture().execute(r"""
            local checks=0
            require('roster').matingOptions=function()
                checks=checks+1
                return nil,'settings unavailable'
            end
            advance(2); advance(3)
            assert(checks==0 and #wires==2 and births==0)
            for t=4,12 do advance(t) end
            assert(checks==1 and #wires==3 and commits==1 and births==1,text)
            assert(text:find('1 / 2',1,true) and text:find('无法读取游戏的配种设置',1,true),text)
            assert(backupCalls[#backupCalls]:find('end\tstopped\t',1,true))
        """)

    def test_automatic_party_and_reserve_placements_continue_once_per_pair(self):
        for slot in ("party", "reserve"):
            with self.subTest(slot=slot):
                vm = self.birth_fixture()
                vm.globals().slot = slot
                vm.execute(r"""
                    local live=require('roster').snapshot().monsters
                    local first=live[#live]
                    assert(first.id=='9')
                    first[slot],first.protected=true,true
                    placements={'birth_finished_'..slot,'birth_finished'}
                    for t=2,12 do advance(t) end
                    assert(commits==2 and births==2 and #wires==6,text)
                    assert(first[slot] and first.protected)
                    assert(backupCalls[#backupCalls]:find('end\tdone\t',1,true))
                """)

    def test_unverified_or_inconsistent_party_changes_stop_the_next_submission(self):
        for variant in ("noProof", "wrongGroup", "bothGroups", "differentMember", "notOnTeam"):
            with self.subTest(variant=variant):
                vm = self.birth_fixture()
                vm.globals().variant = variant
                vm.execute(r"""
                    local live=require('roster').snapshot().monsters
                    local child=live[#live]
                    child.party=variant~='notOnTeam'
                    child.reserve=variant=='bothGroups'
                    if variant=='differentMember' then live[1].reserve=true end
                    placements={variant=='noProof' and 'birth_finished' or
                        variant=='wrongGroup' and 'birth_finished_reserve' or 'birth_finished_party'}
                    for t=2,12 do advance(t) end
                    assert(commits==1 and births==0,text)
                    assert(backupCalls[#backupCalls]:find('end\tstopped\t',1,true))
                """)

    def test_final_pair_does_not_reuse_first_pairs_continuation(self):
        self.birth_fixture().execute(r"""
            for t=2,12 do advance(t) end
            assert(commits==2 and births==2 and #wires==6,text)
            assert(wires[1]:sub(1,4)=='1,9\n' and wires[4]:sub(1,5)=='0,10\n')
            assert(backupCalls[#backupCalls]:find('end\tdone\t',1,true))
        """)

    def test_workshop_accepts_final_continuation_without_starting_another_batch(self):
        for fast in (False, True):
            with self.subTest(fast=fast):
                self.birth_fixture(fast, workshop=True).execute(r"""
                    for t=2,16 do advance(t) end
                    assert(wires[4]:sub(1,5)=='1,10\n')
                    assert(ui and ui.model.screen=='status')
                    assert(backupCalls[#backupCalls]:find('end\tdone\t',1,true))
                    keys[9](); keys[13](); advance(17)
                    assert(commits==2 and births==2 and #wires==6 and started==1)
                """)

    def test_f8_on_final_birth_does_not_reopen_the_workshop_or_reverse_a_sent_choice(self):
        for sent in (False, True):
            with self.subTest(sent=sent):
                vm = self.birth_fixture(workshop=True)
                vm.globals().sent = sent
                vm.execute(r"""
                    for i=1,180 do
                        tick()
                        if commits==2 and #wires==(sent and 4 or 3) then break end
                    end
                    assert(commits==2 and #wires==(sent and 4 or 3))
                    keys[8]()
                    for t=2,16 do advance(t) end
                    assert(wires[4]:sub(1,5)==(sent and '1,10\n' or '0,10\n'))
                    assert(wires[5]==wires[4] and wires[6]==wires[4])
                    assert(commits==2 and births==2 and not ui)
                    assert(backupCalls[#backupCalls]:find('end\tcancelled\t',1,true))
                """)

    def test_f8_does_not_turn_timed_out_placement_into_verified_birth(self):
        self.birth_fixture().execute(r"""
            advance(2); keys[8](); advance(3); advance(70)
            assert(#wires==2 and commits==1 and births==0)
            assert(text:find('0 / 2',1,true),text)
            assert(backupCalls[#backupCalls]:find('end\tstopped\t',1,true))
        """)

    def test_f8_respects_only_an_already_sent_choice_and_awaits_verification(self):
        for timing in ('before', 'after', 'error'):
            with self.subTest(timing=timing):
                vm = self.birth_fixture()
                vm.globals().timing = timing
                vm.execute(r"""
                    if timing=='before' then keys[8]() end
                    advance(2)
                    assert(wires[1]:sub(1,4)==(timing=='before' and '0,9\n' or '1,9\n'))
                    keys[8](); advance(3)
                    assert(wires[2]==wires[1] and births==0,text)
                    reject=timing=='error'
                    advance(4); advance(5)
                    assert(#wires==3 and wires[3]==wires[1] and commits==1)
                    assert(births==(reject and 0 or 1))
                    assert(text:find(reject and '0 / 2' or '1 / 2',1,true),text)
                    local status=reject and 'stopped' or 'cancelled'
                    assert(backupCalls[#backupCalls]:find('end\t'..status..'\t',1,true))
                """)
