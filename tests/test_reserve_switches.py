"""Real preference round trips and planning with each reserve independently paused."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import test_build_rework
import test_monster_builds
import test_scout_builds


class ReserveSwitches(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.vm.globals().path = (Path(temp.name) / 'prefs').as_posix()
        self.vm.execute("""
            prefs=require('synthesis_settings')
            store=prefs.open(path)
            safety=require('parent_policy')
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer() return {'X','D'} end
            function configured()
                local s=assert(store:setMonsterConsent(true,0))
                s=assert(store:setWanted('X','add',s.generation,db,{}))
                s=assert(store:setTreeLock('X',true,s.generation,db,{}))
                s=assert(store:setBuilds({[3]=goalD},s.generation,db))
                s=assert(store:quota('extra',2,nil,s.generation))
                s.priorities={'rank','diversity','discovery','enhancement','talents'}
                return assert(store:filters(s))
            end
        """)

    def test_three_switches_preserve_edits_order_and_each_other_after_reopen(self):
        self.vm.execute("""
            local s=configured()
            local order=table.concat(s.priorities,'/')
            for mask=0,7 do
                local dex,build,talent=mask&1~=0,mask&2~=0,mask&4~=0
                s=assert(store:enableWanted(dex,s.generation))
                s=assert(store:setBuildsEnabled(build,s.generation))
                s=assert(store:pauseQuotas(not talent,s.generation))
                s=assert(prefs.open(path):read())
                assert(s.monsterConsent and s.buildsEnabled==build and s.wantedEnabled==dex)
                assert((s.quotasPaused==true)~=talent and s.builds[3].skills[1]=='a')
                assert(table.concat(s.priorities,'/')==order)
                local p=prefs.policy(s,db,index,{})
                assert((p.wantedSpecies[1]=='X')==dex and (p.treeLocks.X==true)==dex)
                assert((p.builds[3]~=nil)==build and (p.buildCaps~=nil)==build)
                assert((p.thresholds.extra==2)==talent and p.configuredThresholds.extra==2)
                assert(table.concat(p.priorities,'/')==order)
            end
        """)

    def test_missing_flag_defaults_on_and_invalid_writes_are_rejected(self):
        self.vm.execute(r"""
            assert(not next(prefs.activeBuilds(nil)))
            local body='DQMSET1 1 50 150 1 1\n1\t@settings.build.4.0.D\n1\t@settings.build.4.1.a\n'
            function install(text)
                local n=2166136261
                for i=1,#text do n=((n~text:byte(i))*16777619)&0xffffffff end
                local file=assert(io.open(path..'.1','wb'))
                assert(file:write(text..('%08x\n'):format(n))); file:close()
            end
            install(body)
            local s=assert(store:read())
            assert(s.buildsEnabled and prefs.activeBuilds(s)[4].species=='D')
            assert(store:setBuildsEnabled(true,s.generation).generation==1)
            assert(not store:setBuildsEnabled(1,1) and not store:setBuildsEnabled(false,nil))
            assert(not store:setBuildsEnabled(false,0))
            assert(not store:quota('@settings.buildsEnabled',0))
            assert(not safety.copy({buildsEnabled='false'}))
            assert(store:read().generation==1)
            install(body..'2\t@settings.buildsEnabled\n')
            assert(not store:read())
            install(body..'1\t@settings.onlyTwoSkills\n4\t@settings.resumeRoutes\n')
            assert(not store:read())
            -- Old two-tree settings never wrote an explicit resume mask.
            install(body..'1\t@settings.onlyTwoSkills\n')
            local legacy=assert(store:read())
            assert(legacy.onlyTwoSkills and not legacy.buildsEnabled and legacy.builds[4])
            legacy.onlyTwoSkills=false
            s=assert(store:filters(legacy))
            assert(s.buildsEnabled and prefs.activeBuilds(s)[4].species=='D' and not s.wantedEnabled)
        """)

    def test_build_consent_is_atomic_and_does_not_activate_hidden_entries(self):
        self.vm.execute("""
            local s=configured()
            s=assert(store:setBuildsEnabled(false,s.generation))
            s=assert(store:setMonsterConsent(false,s.generation))
            local old=s.generation
            assert(not store:setMonsterConsent(true,old-1,'builds'))
            assert(not store:setMonsterConsent(true,old,'unknown'))
            s=assert(store:setMonsterConsent(true,old,'builds'))
            s=assert(store:read())
            assert(s.generation==old+1 and s.monsterConsent and s.buildsEnabled)
            assert(s.builds[3].species=='D' and not s.wantedEnabled and not next(s.wantedSpecies))
            assert(s.pausedWanted[1]=='X' and s.pausedLocks.X and s.overrides.extra==2)
            s=assert(store:enableWanted(true,s.generation))
            assert(s.treeLocks.X and s.wantedSpecies[1]=='X')
        """)

    def test_dex_consent_preserves_builds_as_editable_inactive_plans(self):
        self.vm.execute("""
            local s=configured()
            s=assert(store:setMonsterConsent(false,s.generation))
            local old=s.generation
            s=assert(store:setMonsterConsent(true,old,'dex'))
            s=assert(store:read())
            assert(s.generation==old+1 and s.monsterConsent and s.wantedEnabled)
            assert(s.wantedSpecies[1]=='X' and s.treeLocks.X and s.overrides.extra==2)
            local p=prefs.policy(s,db,index,{})
            assert(p.xGoals.X and not next(p.builds) and not s.buildsEnabled)
            assert(s.builds[3].species=='D' and not s.pausedBuilds)
            s=assert(store:setBuildsEnabled(true,s.generation))
            assert(prefs.activeBuilds(s)[3].skills[1]=='a' and s.wantedEnabled)
            s=assert(store:setMonsterConsent(false,s.generation))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.wantedEnabled and s.buildsEnabled and prefs.activeBuilds(s)[3])
        """)

    def test_hidden_plans_and_two_tree_filter_never_reactivate_dex(self):
        self.vm.execute("""
            local s=configured()
            s=assert(store:enableWanted(false,s.generation))
            s=assert(store:setBuildsEnabled(false,s.generation))
            s=assert(store:setBuilds({[2]=goal('D','a','c')},s.generation,db))
            s.onlyTwoSkills=true
            s=assert(store:filters(s))
            s=assert(store:setMonsterConsent(false,s.generation))
            assert(not store:setMonsterConsent(true,s.generation,'dex'))
            assert(not store:setMonsterConsent(true,s.generation,'builds'))
            assert(not store:setBuildsEnabled(true,s.generation))
            s=assert(store:read())
            assert(not s.monsterConsent and not next(prefs.activeBuilds(s)) and s.pausedBuilds[2])
            assert(not s.wantedEnabled and not store:enableWanted(true,s.generation))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.builds[2].skills[2]=='c' and not s.builds[3])
            assert(not s.buildsEnabled and not next(prefs.policy(s,db,index,{}).builds))
            s.onlyTwoSkills=false
            s=assert(store:filters(s))
            assert(not s.buildsEnabled and not s.wantedEnabled)
            s=assert(store:setBuildsEnabled(true,s.generation))
            local p=prefs.policy(s,db,index,{})
            assert(p.builds[2].species=='D' and not p.onlyTwoSkills and not next(p.wantedSpecies))
        """)

    def test_two_trees_round_trips_all_switches_without_releasing_personal_protection(self):
        self.vm.execute("""
            local s=configured()
            s=assert(store:setWantedIgnoreLimits(true,s.generation))
            assert(not store:quota('@settings.resumeRoutes',3))
            for mask=0,7 do
                local dex,build,talent=mask&1~=0,mask&2~=0,mask&4~=0
                s=assert(store:enableWanted(dex,s.generation))
                s=assert(store:setBuildsEnabled(build,s.generation))
                s=assert(store:pauseQuotas(not talent,s.generation))
                local live=prefs.policy(s,db,index,{})
                live.onlyTwoSkills,live.blockedParents=true,{protected=true}
                local copy=assert(safety.copy(live))
                assert(not next(copy.builds) and not next(copy.wantedSpecies) and copy.blockedParents.protected)
                s.onlyTwoSkills=true
                s=assert(store:filters(s))
                assert(s.onlyTwoSkills and not s.wantedEnabled and not s.buildsEnabled and s.monsterConsent)
                assert(not store:setTreeLock('X',false,s.generation,db,{}))
                assert(not store:setWanted('X','remove',s.generation,db,{}))
                assert(not store:setBuildMaxPlus(false,s.generation))
                assert(not store:setBuildTrain(false,s.generation))
                assert(not store:setSeedMode('ignore',s.generation))
                assert(not store:setBuildsEnabled(true,s.generation))
                assert(not store:setBuilds({},s.generation,db))
                s=assert(store:setTraining('buildAutoNature',false,s.generation))
                s=assert(store:quota('extra',mask+1,nil,s.generation))
                s=assert(prefs.open(path):read())
                local p=prefs.policy(s,db,index,{})
                assert(not next(p.builds) and not p.buildCaps and not p.wantedIgnoreLimits)
                assert(not next(p.wantedSpecies) and not next(p.treeLocks))
                assert(s.pausedWanted[1]=='X' and s.pausedLocks.X and s.builds[3].species=='D')
                assert((p.thresholds.extra==mask+1)==talent and p.protectFavorite and p.protectTeam)
                s.onlyTwoSkills=false
                s=assert(store:filters(s))
                s=assert(prefs.open(path):read())
                assert(not s.onlyTwoSkills and s.wantedEnabled==dex and s.buildsEnabled==build)
                assert((s.quotasPaused==true)~=talent and not s.buildAutoNature)
                assert(s.wantedIgnoreLimits and s.builds[3].skills[1]=='a')
                if dex then assert(s.treeLocks.X and s.wantedSpecies[1]=='X') end
            end
        """)

    def test_two_tree_controls_and_cleanup_copy_agree(self):
        self.vm.execute("""
            local ui,controls=require('workshop_ui'),require('reserve_controls')
            local s=configured()
            s.onlyTwoSkills=true
            s=assert(store:filters(s))
            local fixed=ui.settings(s).prioritySwitches
            assert(fixed[1].disabled and fixed[2].disabled and not fixed[3].disabled)
            assert(not fixed[1].on and not fixed[2].on and fixed[3].on)
            local model=ui.workspace(require('wanted_view').controls(s))
            controls.disableRoutes(model)
            for _,tab in ipairs(model.subtabs) do
                if tab.id=='completed' then assert(not tab.disabled) else assert(tab.disabled) end
            end
            for _,field in ipairs(model.fields) do
                local action=field.onChoose or field.onToggle
                local locked=not (field.id:match('^buildAuto') or field.id=='monsterConsent')
                assert((field.disabled==true)==locked and (action.disabled==true)==locked,field.id)
            end
            local p=prefs.policy(s,db,index,{})
            local items=require('goal_planner').targets(index,db)
            local goals=require('goal_view').reserves(items,{monsters={}},db,index,p)
            assert(goals.inlineQuotas and not goals.subtabs and #goals.rows>0)
            for _,row in ipairs(goals.rows) do
                assert(row.id and row.quota~=nil and not row.detailActions)
                assert(#row.actions==3 and not row.actions[3].disabled)
            end
            local _,blocked=scan({a,b},s.builds,p)
            assert(not blocked.buildReport and not next(blocked.policy.builds))
        """)

    def test_consent_still_prevents_exposure_when_the_filter_is_removed(self):
        self.vm.execute("""
            local s=configured()
            s.onlyTwoSkills=true
            s=assert(store:filters(s))
            s=assert(store:setMonsterConsent(false,s.generation))
            s=assert(prefs.open(path):read())
            s.onlyTwoSkills=false
            s=assert(store:filters(s))
            assert(not s.monsterConsent and not s.wantedEnabled)
            assert(not next(s.wantedSpecies) and not next(s.treeLocks) and not next(s.builds))
            assert(s.pausedWanted[1]=='X' and s.pausedLocks.X and s.pausedBuilds[3].species=='D')
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.wantedEnabled and s.treeLocks.X and prefs.activeBuilds(s)[3].species=='D')
        """)

    def test_skill_floors_return_after_pause_even_when_scan_cache_is_warm(self):
        self.vm.execute("""
            cache={}
            local s=configured()
            s=assert(store:enableWanted(false,s.generation))
            s=assert(store:setBuildsEnabled(false,s.generation))
            for _,id in ipairs({'a','b','other'}) do
                s=assert(store:quota(id,1,nil,s.generation))
            end
            -- Four protected trees cannot all fit in three native child slots.
            for i,paused in ipairs({false,true,false}) do
                s=assert(store:pauseQuotas(paused,s.generation))
                s=assert(prefs.open(path):read())
                local p=prefs.policy(s,db,index,{})
                local rows=scan({a,b},p.builds,p)
                assert(p.configuredThresholds.extra==2 and s.overrides.extra==2)
                if paused then
                    assert(not hit and #rows==1 and not rows[1].wantedTarget and not rows[1].buildSlot)
                else
                    assert(#rows==0 and p.thresholds.extra==2)
                    if i==3 then assert(hit) end
                end
            end
        """)

    def test_route_precedence_cache_and_stale_f9_review(self):
        self.vm.execute("""
            cache={}
            local s=configured()
            -- The synthetic parent fixture has skills but no growth data.
            s=assert(store:setSeedMode('ignore',s.generation))
            local function check()
                local p=prefs.policy(s,db,index,{})
                return scan({a,b},p.builds,p)
            end
            local dex=check()
            assert(#dex==1 and dex[1].wantedTarget=='X' and not dex[1].buildSlot)
            s=assert(store:setBuildsEnabled(false,s.generation))
            local stillDex,active=check()
            assert(#stillDex==1 and stillDex[1].wantedTarget=='X' and not active.buildReport)
            assert(active.policy.treeLocks.X and active.policy.xGoals.X and active.policy.thresholds.extra==2)
            s=assert(store:setBuildsEnabled(true,s.generation))
            s=assert(store:enableWanted(false,s.generation))
            local builds=check()
            assert(count(builds)==1 and builds[1].buildSlot==3)
            s=assert(store:setBuildsEnabled(false,s.generation))
            local rows,workshop=check()
            assert(count(rows)==0 and not workshop.buildReport and not next(workshop.policy.builds))
            assert(not B.prepare(builds,raw,'room',s))
            assert(not B.prepare(builds,raw,'room',workshop.policy))
            s=assert(store:setBuildsEnabled(true,s.generation))
            assert(count(check())==1)
        """)


class PausedReservations(unittest.TestCase):
    def test_disabled_build_releases_parents_but_never_consumes_archived_rework_body(self):
        test_build_rework.ReworkTests.setUp(self)
        self.vm.execute("""
            local job=plan()
            local active=job.policy
            active.buildsEnabled=false
            active.protectFavorite=false
            local filtered=assert(Search.prepare(raw,active))
            local off=filtered.policy
            assert(not next(off.builds) and not next(off.buildLocks))
            assert(not off.buildAnchors and not off.buildCaps and not off.buildBodies)
            assert(not S.flags(body,off) and not S.flags(body,S.routePolicy(off)))
            assert(not S.reworkParent(off,job.rows[1],body,matter))
            assert(not B.prepare(job.rows,raw,'room',active))
            assert(#filtered.eligible==1 and filtered.eligible[1].id==matter.id)
            assert(not next(S.bindBuilds(active,raw.monsters,raw)))
            assert(not active.buildAnchors and not next(active.buildLocks))
            assert(active.builds[1].rework==body.completionToken)
            active.buildsEnabled=true
            assert(assert(Search.prepare(raw,active)).policy.buildAnchors[body.id]==1)
        """)

    def test_field_forecast_drops_build_holds_and_tasks_while_retaining_dex(self):
        test_scout_builds.BuildScouting.setUp(self)
        self.vm.execute("""
            attackBuild(1,'t')
            attackBody(add('done',d,1))
            local _,state=refresh()
            assert(next(state.search.policy.buildLocks))
            settings.buildsEnabled=false
            local before=snapshots
            assert(not tasks.read(prefs,locks,locks,db,true) and snapshots==before)
            settings.wantedEnabled=true
            local _,active,model=refresh()
            local p=active.search.policy
            assert(not next(p.builds) and not next(p.buildLocks))
            assert(active.search.wanted[1]==goal and not active.search.wantedRoute.blocked.done)
            for _,section in ipairs(model.routeNotice.sections) do assert(not section.buildTasks) end
            settings.buildsEnabled=true
            assert(next(tasks.forecast(raw,db,settings,{}).policy.buildLocks))
        """)


if __name__ == '__main__':
    unittest.main()
