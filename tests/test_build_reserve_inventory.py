"""Monster reserves use the solver's IDs, including completed builds."""
import unittest

import test_batch_review_entry
import test_monster_builds


class BuildReserveInventoryTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            view=require('wanted_view')
            ui=require('workshop_ui')
            function inventory(s,p,n)
                local m=view.reserves(s.raw,db,p,s.wantedRoute,nil,nil,s)
                local preview=ui.preview({search=s,scope=s.preparedScope,rows=s.preparedScope.rows},'Tab')
                assert(#m.rows==n and (preview.routeReserveCount or 0)==n)
                local rows={}
                for _,r in ipairs(m.rows) do
                    assert(not rows[r.id] and r.reserveOrigin and r.keywords:find(r.reserveOrigin,1,true))
                    rows[r.id]=r
                end
                return rows,preview
            end
        """)

    def test_completed_individual_before_scan_matches_the_live_protection_policy(self):
        self.vm.execute("""
            local p={builds={[3]=goalD},wantedEnabled=false,minLevel=47,maxPlus=50}
            local adult=mon('1','D','b','c','a')
            adult.level=60
            local baby=mon('7','D','a','b','c')
            baby.level=1
            local stock={adult,baby}
            local raw={monsters=stock,registered={}}
            local m=view.reserves(raw,db,p)
            assert(m.queryable and #m.rows==1 and not p.buildLocks)
            local r=m.rows[1]
            assert(r.id=='7' and r.reserveBuildSlot==3 and r.reserveOrigin=='Build')
            assert(r.reserveAction=='viewReserveBuild' and not r.reserveGoalId)
            assert(r.sections[3].text:find('Completed and protected',1,true) and not r.sections[4])
            local _,s=scan(stock,p.builds,p)
            assert(s.policy.buildLocks[r.id]==3)
            local rows=inventory(s,p,1)
            assert(rows['7'].reserveTarget==r.reserveTarget)
            p.builds={}
            assert(not view.reserves(raw,db,p).rows)
        """)

    def test_both_origins_and_shared_donor_are_counted_once(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer() return {} end
            a.level=1
            local p={wantedSpecies={'X'},wantedEnabled=true,maxPlus=50,minLevel=27}
            local done=mon('ready','D','a','b','c')
            local donor=mon('e','Z','other')
            local builds={[2]=goalD,[4]=goal('Q','other','rare')}
            local _,s=scan({a,b,done,donor},builds,p)
            local rows,preview=inventory(s,p,4)
            assert(preview.eligibleReserves==2 and preview.actions[1].id=='routeReserves')
            assert(rows['1'].reserveOrigin=='Dex' and rows['1'].reserveGoalId=='X')
            assert(rows['2'].reserveAction=='viewReserveGoal' and not rows['2'].reserveBuildSlot)
            assert(rows.ready.reserveOrigin=='Build' and rows.ready.reserveBuildSlot==2)
            assert(rows.e.reserveBuildSlot==4 and rows.e.reserveTarget:find('Name Q',1,true))
            -- If two protection lists refer to one parent, show both owners.
            s.buildReport[4].held['1']=true
            rows=inventory(s,p,4)
            assert(rows['1'].reserveOrigin=='Dex + Build' and rows['1'].reserveBuildSlot==4)
            assert(rows['1'].reserveGoalId=='X' and rows['1'].keywords:find('Name Q',1,true))
            s.raw.registered.X=true
            rows=inventory(s,p,3)
            assert(rows['1'].reserveOrigin=='Build' and not rows['2'])
        """)

    def test_waiting_same_donor_in_two_slots_and_cache_replay(self):
        self.vm.execute("""
            cache={}
            a.level=2
            local p={minLevel=38}
            local builds={goal('D','a','b','rare'),goal('Q','a','rare')}
            for i=1,2 do
                local _,s=scan({a},builds,p)
                assert(hit==(i==2))
                local rows=inventory(s,p,1)
                local r=rows['1']
                assert(r.reserveBuildSlot==1 and r.sections[4].label:find('Build #2',1,true))
                assert(r.keywords:find('Name D',1,true) and r.keywords:find('Name Q',1,true))
                assert(r.sections[5].text=='2 / 38')
            end
        """)

    def test_intermediate_steps_exclude_the_scheduled_pair_from_reserves(self):
        self.vm.execute("""
            db.wantedGraph={rules={D={{'Z','Q'}},Z={{'P','P'}}},rank={P=1,Q=1,D=1,Z=1},
                carriers={},outputs={'Z','D'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                if x=='1' and y=='3' then return {'Z'} end
                return {'P'}
            end
            local p={maxPlus=99}
            local plan,s=scan({a,b,mon('3','P','other')},{goal('D','a')},p)
            assert(plan[1].buildSlot==1 and plan[1].species=='Z')
            local rows=inventory(s,p,1)
            assert(rows['2'].reserveBuildSlot==1)
            assert(not rows[plan[1].a] and not rows[plan[1].b])
            local unchecked=view.reserves(s.raw,db,p,s.wantedRoute,{},nil,s)
            assert(#unchecked.rows==1 and unchecked.rows[1].id=='2')
        """)


class BuildReserveEntryTests(unittest.TestCase):
    def test_open_completed_slot_without_dex_then_recheck_current_monster(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local db=require('catalog').load()
            local store=require('synthesis_settings').open()
            local goals={[4]={species='p',skills={'hp2'}}}
            assert(store:setBuilds(goals,store:read().generation,db))
            ui.dispatch('routeReserves')
            local r=ui.model.rows[1]
            assert(#ui.model.rows==1 and r.id=='a' and r.reserveOrigin=='毕业' and ui.model.queryable)
            ui.dispatch(r.reserveAction,r.reserveBuildSlot)
            assert(ui.model.screen=='builds' and ui.selected==4)
            changeRanch()
            ui.dispatch('routeReserves')
            assert(#ui.model.rows==0 and ui.model.emptyText and started==0 and backupGates==0)
        """)

    def test_pending_donors_removed_on_either_preferences_or_individual_change(self):
        vm=test_batch_review_entry.BatchReviewEntryTests.fixture(self,mouse=True)
        vm.execute("""
            local db=require('catalog').load()
            local store=require('synthesis_settings').open()
            local function save(id)
                assert(store:setBuilds({[4]={species='done',skills={id}}},store:read().generation,db))
            end
            local raw=require('roster').snapshot()
            raw.monsters[5]={id='e',kind='p',nickname='',level=1,plus=0,unspent=0,
                protected=false,skills={{id='hp1',points=0}}}
            local engine=require('pair_search')
            local original=engine.step
            engine.step=function(s)
                s.buildReport={[4]={held={e=true},status='waiting',detail='to train'}}
                return original(s)
            end
            for _,change in ipairs({'settings','individual'}) do
                save('hp1')
                keys[6]();retrieve()
                ui.dispatch('routeReserves')
                assert(#ui.model.rows==1 and ui.model.rows[1].id=='e')
                if change=='settings' then save('wind') else replaceIdentity(change) end
                ui.dispatch('routeReserves')
                assert(#ui.model.rows==0 and ui.model.emptyText and started==0 and backupGates==0)
            end
        """)
