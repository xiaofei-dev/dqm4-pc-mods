"""Finished builds should leave eligible parents for bestiary routes."""
import unittest

import test_monster_builds


class BuildPriorityTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            policy=require('parent_policy')
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                return (x=='1' and y=='2' or x=='2' and y=='1') and {'X','D'} or {}
            end
            request={goal('P','a')}
            baby=mon('baby','P','a','extra')
            baby.level=1
            function perfectHP(m)
                m.size,m.personality,m.plus='S','頑張り屋',5
                m.parents={'ドラゴン','スライム'}
                m.grandparents={'ドラゴン','スライム','くさった死体','ゾーマ'}
            end
        """)

    def test_duplicate_unlocks_x_regardless_of_order_and_relaxed_cap(self):
        self.vm.execute("""
            perfectHP(baby)
            for _,relax in ipairs({false,true}) do
                a.plus=relax and 100 or 0
                for _,monsters in ipairs({{a,b,baby},{baby,b,a}}) do
                    local rows,s=scan(monsters,request,
                        {wantedSpecies={'X'},maxPlus=50,wantedIgnoreLimits=relax})
                    assert(#rows==1 and rows[1].wantedTarget=='X' and rows[1].species=='X')
                    assert(s.policy.buildLocks.baby==1 and not s.policy.buildLocks['1'])
                    local field=require('scout_tasks').forecast(raw,db,s.policy,{})
                    assert(field.wantedRoute.blocked.baby and not field.wantedRoute.blocked['1'])
                end
            end
        """)

    def test_completed_twins_leave_the_x_lineage_for_f6_f9_and_field_advice(self):
        self.vm.execute("""
            local graph=require('species_route_graph')
            perfectHP(a)
            perfectHP(baby)
            db.species.Z.catalogId='ドラゴン'
            db.species.P.catalogId='スライム'
            a.parents={'Z','P'}
            request[1].focus,request[1].size=1,'S'
            local left,right=graph.carrier('P','Z'),graph.carrier('D','Q')
            db.wantedGraph.carriers={[left]={'P','Z'},[right]={'D','Q'}}
            db.wantedGraph.rules={X={{left,right}},[left]={{'P','Z'}},[right]={{'D','Q'}}}
            local family={['1']={'Z','P'},['2']={'Q','D'}}
            -- F rank caps at +5. Let both completed twins pass the same
            -- parent filter while preserving the ordinary route safeguards.
            local settings={wantedEnabled=true,wantedSpecies={'X'},builds=request,maxPlus=5,overrides={}}
            local p=require('synthesis_settings').policy(settings,db,index,{})
            local peak=require('build_peak')
            assert(peak.check(p,1,a).met and peak.check(p,1,baby).met)
            baby.level=30
            local rows,s=scan({baby,a,b},request,p,nil,family)
            assert(#rows==1 and rows[1].wantedTarget=='X' and rows[1].species=='X')
            assert(s.policy.buildLocks.baby and not s.policy.buildLocks['1'])
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            local field=require('scout_tasks').forecast(raw,db,settings,{})
            assert(field.wantedRoute.blocked.baby and not field.wantedRoute.blocked['1'])
            raw.registered.X=true
            local done=require('scout_tasks').forecast(raw,db,settings,{})
            assert(not done.policy.buildCarriers and done.policy.buildLocks['1'])
        """)

    def test_unique_completion_stays_locked_even_for_an_x_unlock(self):
        self.vm.execute("""
            local rows,s=scan({a,b},request,{wantedSpecies={'X'},wantedIgnoreLimits=true})
            assert(#rows==0 and s.policy.buildLocks['1']==1)
        """)

    def test_exact_build_waiting_for_plus_cannot_be_spent_on_named_x_even_on_replay(self):
        self.vm.execute("""
            db.species.P.rank='S'
            a.plus=60
            local settings={wantedEnabled=true,wantedSpecies={'X'},wantedIgnoreLimits=true,
                builds=request,overrides={},buildMaxPlus=true,maxPlus=50}
            local cfg=require('synthesis_settings')
            local p=cfg.policy(settings,db,index,{})
            cache={}
            for i=1,2 do
                local rows,s=scan({a,b},request,p)
                assert(#rows==0 and s.policy.buildAnchors['1']==1)
                assert(not not hit==(i==2))
                assert(not policy.validBuildGain(s.policy,
                    {a=a.id,b=b.id,wantedTarget='X',wantedFinal=true,species='X'},a,b))
            end
            local field=require('scout_tasks').forecast(raw,db,settings,{})
            assert(field.wantedRoute.blocked[a.id])
            function offer() return {'P'} end
            local rows,s=scan({a,b},request,cfg.policy(settings,db,index,{X=true}),{X=true,P=true,Q=true})
            assert(not hit and #rows==1 and rows[1].buildSlot==1)
        """)

    def test_only_a_spare_can_fund_an_intermediate_x_step(self):
        self.vm.execute("""
            db.species.P.rank='S'
            a.plus=24
            local settings={wantedEnabled=true,wantedSpecies={'X'},builds=request,
                overrides={},buildMaxPlus=true,maxPlus=50}
            db.wantedGraph.rules={X={{'Z','D'}},Z={{'P','Q'}}}
            function offer(x,y)
                if x=='2' and lookup[y].kind=='P' or y=='2' and lookup[x].kind=='P' then return {'Z'} end
                if x=='extra' and y=='1' or y=='extra' and x=='1' then return {'P'} end
                if x=='partner' and y=='done' or y=='partner' and x=='done' then return {'X'} end
                return {}
            end
            local p=require('synthesis_settings').policy(settings,db,index,{})
            db.species.W={name='W',rank='G',innate='plain'}
            local donor=mon('extra','W','c')
            local partner=mon('partner','D','c')
            local rows,s=scan({a,b,donor,partner},request,p)
            assert(count(rows)==1 and s.policy.buildAnchors['1']==1)
            local spare=mon('spare','P','other')
            rows,s=scan({a,b,spare,donor,partner},request,p)
            assert(#rows==2 and count(rows)==1 and s.policy.buildAnchors['1']==1)
            rows,s=scan({a,donor,partner},request,p)
            assert(count(rows)==1)
            local existing=mon('done','Z','plain')
            rows,s=scan({a,b,donor,existing,partner},request,p)
            assert(count(rows)==1 and s.policy.buildAnchors['1']==1)
        """)

    def test_usable_substitute_must_satisfy_sp_gap_and_level(self):
        self.vm.execute("""
            db.species.P.rank='S'
            local spare=mon('spare','P','other')
            local p=require('synthesis_settings').policy({wantedEnabled=true,wantedSpecies={'X'},
                builds=request,overrides={},buildMaxPlus=true,maxPlus=50,maxPointGap=20},db,index,{})
            spare.unspent=21
            local rows,s=scan({a,b,spare},request,p)
            assert(s.policy.buildAnchors['1']==1)
            for _,r in ipairs(rows) do assert(r.a~='1' and r.b~='1') end
            spare.unspent,spare.level=0,1
            rows,s=scan({a,b,spare},request,p)
            assert(s.policy.buildAnchors['1']==1)
            for _,r in ipairs(rows) do assert(r.a~='1' and r.b~='1') end
            b.unspent=21
            rows,s=scan({a,b,spare},request,p)
            assert(s.policy.buildAnchors['1']==1)
        """)

    def test_protection_and_level_rebinding_ignores_stale_locks(self):
        self.vm.execute("""
            local p=assert(policy.copy({builds=request,minLevel=30,maxPlus=50}))
            local pool={a,baby}
            local function expected(uid)
                assert(policy.bindBuilds(p,pool)[1]==uid and p.buildLocks[uid]==1)
            end
            baby.level=29
            expected('baby')
            baby.level=30
            expected('1')
            baby.favorite,baby.protected=true,true
            expected('baby')
            p.protectFavorite=false
            expected('baby')
            baby.favorite,baby.protected=false,false
            expected('1')
            baby.party=true
            expected('baby')
            p.protectTeam=false
            expected('1')
            baby.plus=100
            expected('baby')
            baby.plus=0
            pool={baby,a}
            expected('1')
        """)

    def test_overlapping_builds_can_move_a_lock_to_avoid_usable_parents(self):
        self.vm.execute("""
            local both=mon('A','P','a','b')
            local onlyA=mon('B','P','a')
            local onlyB=mon('C','P','b')
            both.level,onlyA.level=1,1
            local p=assert(policy.copy({builds={goal('P','a'),goal('P','b')}}))
            local done=policy.bindBuilds(p,{both,onlyA,onlyB})
            assert(done[1]=='B' and done[2]=='A' and not p.buildLocks.C)
            p.builds[4]=goal('P','a','b')
            done=policy.bindBuilds(p,{onlyB,onlyA,both})
            assert(done[4]=='A' and done[1]=='B' and done[2]=='C')
            done=policy.bindBuilds(p,{both,onlyA})
            assert(done[4]=='A' and done[1]=='B' and not done[2])
        """)


if __name__ == '__main__':
    unittest.main()
