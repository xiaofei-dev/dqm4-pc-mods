"""Graduation builds must improve their exact target without losing talents."""
import unittest

import test_monster_builds


class BuildEnhancementTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            R=require('build_roster')
            P=require('build_planner')
            V=require('wanted_view')
            safety=require('parent_policy')
            db.species.D.rank='X'
            db.species.P.rank='A'
            db.species.Q.rank='A'
            body=mon('ready','D','a','b','c')
            body.plus=71
            function policy(builds)
                local p={builds=builds or {goalD},buildMaxPlus=true,minLevel=20,maxPlus=50}
                R.setCaps(p,db)
                return p
            end
            function check(r,uid,slot)
                assert((r.a==uid or r.b==uid) and r.species=='D')
                assert(r.buildFinal and r.buildSlot==slot and #r.skills==3)
                for _,id in ipairs(r.skills) do assert(r.buildRequired[id]) end
            end
        """)

    def test_rank_caps_finish_and_stop_at_real_limit(self):
        self.vm.execute("""
            local caps={3,5,10,20,35,50,70,85,100}
            for rank,name in ipairs({'G','F','E','D','C','B','A','S','X'}) do
                db.species.D.rank=name
                local p=policy()
                assert(p.buildCaps[1].cap==caps[rank])
                body.plus=caps[rank]-1
                local rows,s=scan({a,body},p.builds,p)
                check(rows[1],body.id,1)
                assert(not rows[1].buildNeedsEnhancement and s.buildReport[1].status=='Ready this batch')
                body.plus=caps[rank]
                local rows,s=scan({a,body},p.builds,p)
                assert(#rows==0 and s.policy.buildLocks[body.id]==1)
                assert(P.report(p.builds,raw,db,s,p)[1].status=='Completed and protected')
            end
        """)

    def test_filter_exemption_is_body_only_and_survives_selection_cache_and_resume(self):
        self.vm.execute("""
            cache={}
            local p=policy()
            b.plus=60
            for i=1,2 do
                local rows,s=scan({body,a,b},p.builds,p)
                assert(not not hit==(i==2))
                assert(#rows==1 and rows[1].buildNeedsEnhancement)
                check(rows[1],body.id,1)
                assert(rows[1].a~='2' and rows[1].b~='2')
                assert(s.buildReport[1].detail:find('+76 / +100',1,true))
                local selected=assert(Search.subset(s,rows))
                assert(selected[1].buildNeedsEnhancement)
                if i==2 then resume=selected end
            end
            local rows,s=scan({b,body,a},p.builds,p)
            assert(#rows==1 and rows[1].buildNeedsEnhancement)
            check(rows[1],body.id,1)
            assert(s.buildReport[1].status=='Enhancing this batch')
        """)

    def test_wait_for_training_and_show_exact_body_before_and_after_search(self):
        self.vm.execute("""
            local p=policy()
            p.minLevel=47
            body.level=1
            a.level,b.level=60,60
            local rows,s=scan({a,b,body},p.builds,p)
            assert(count(rows)==0 and s.policy.buildAnchors.ready==1 and not p.buildAnchors)
            for _,r in ipairs(rows) do assert(r.a~=body.id and r.b~=body.id) end
            for _,scan in ipairs({false,s}) do
                local report=P.report(p.builds,raw,db,scan,p)
                assert(report[1].status=='Build ready for enhancement')
                assert(report[1].detail:find('Train to level 47',1,true))
                local view=V.reserves(raw,db,p,nil,nil,nil,scan)
                assert(#view.rows==1 and view.rows[1].id==body.id)
                assert(view.rows[1].sections[3].text:find('+71 / +100',1,true))
                assert(view.rows[1].sections[4].text=='1 / 47')
            end
            body.level=47
            local rows,s=scan({a,b,body},p.builds,p)
            check(rows[1],body.id,1)
            local groups,n=V.reserveGroups(raw,db,{},nil,s,p)
            assert((n or 0)==0)
        """)

    def test_disabled_keeps_completed_body_and_complete_cap_wins_over_lower_copy(self):
        self.vm.execute("""
            local p=policy()
            p.buildMaxPlus=false
            local rows,s=scan({a,body},p.builds,p)
            assert(#rows==0 and s.policy.buildLocks.ready==1 and not s.policy.buildAnchors)
            p.buildMaxPlus=true
            local full=mon('full','D','a','b','c')
            full.plus=100
            local rows,s=scan({a,body,full},p.builds,p)
            assert(count(rows)==0 and s.policy.buildLocks.full==1 and not s.policy.buildAnchors)
        """)

    def test_best_legal_donor_and_native_skill_rejection(self):
        self.vm.execute("""
            local p=policy()
            body.plus=8
            b.plus=48
            local rows=scan({body,a,b},p.builds,p)
            check(rows[1],body.id,1)
            assert(rows[1].a==b.id or rows[1].b==b.id)
            b.favorite=true
            rows=scan({body,a,b},p.builds,p)
            check(rows[1],body.id,1)
            assert(rows[1].a==a.id or rows[1].b==a.id)
            slots=2
            rows=scan({body,a},p.builds,p)
            assert(#rows==0)
            slots=nil
            omit='b'
            rows=scan({body,a},p.builds,p)
            assert(#rows==0)
        """)

    def test_protections_and_nonmatching_native_children_cannot_consume_anchor(self):
        self.vm.execute("""
            local p=policy()
            for _,field in ipairs({'protected','party','favorite','reserve'}) do
                body[field]=true
                local rows,s=scan({body,a},p.builds,p)
                assert(#rows==0 and s.policy.buildAnchors.ready==1)
                body[field]=false
            end
            offer=function() return {'Q'} end
            local rows,s=scan({body,a},p.builds,p)
            assert(#rows==0 and s.policy.buildAnchors.ready==1)
            assert(not safety.eligible(body,safety.routePolicy(s.policy)))
        """)

    def test_duplicate_slots_distinct_anchors_and_gain_guard(self):
        self.vm.execute("""
            local p=policy({[2]=goalD,[4]=goalD})
            local other=mon('ready2','D','a','b','c')
            other.plus=61
            local rows,s=scan({body,a,b,other},p.builds,p)
            assert(count(rows)==2)
            for _,row in ipairs(rows) do
                check(row,row.buildSlot==2 and 'ready' or 'ready2',row.buildSlot)
                local m,n=lookup[row.a],lookup[row.b]
                assert(safety.validBuildGain(s.policy,row,m,n))
                row.buildRequired.c=nil
                assert(not safety.validBuildGain(s.policy,row,m,n))
                row.buildRequired.c=true
                m.level,n.level=1,1
                assert(not safety.validBuildGain(s.policy,row,m,n))
            end
        """)

    def test_new_build_is_marked_for_future_enhancement(self):
        self.vm.execute("""
            local p=policy()
            local rows,s=scan({a,b},p.builds,p)
            assert(rows[1].buildFinal and rows[1].buildNeedsEnhancement)
            assert(s.buildReport[1].detail:find('+5 / +100',1,true))
        """)

    def test_higher_newborn_cannot_displace_a_queued_duplicate_during_batch(self):
        self.vm.execute("""
            local p=policy({goalD,goalD})
            local sibling=mon('sibling','D','a','b','c')
            sibling.plus=70
            local rows,s=scan({body,a,sibling,b},p.builds,p)
            assert(count(rows)==2)
            local first=rows[1].buildSlot==1 and rows[1] or rows[2]
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            local newborn=mon('new','D','c','a','b')
            newborn.plus=100
            local finished=safety.bindBuilds(job.policy,{newborn,body,a,b})
            assert(finished[2]=='new' and job.policy.buildAnchors.ready==1)
            assert(safety.validBuildGain(job.policy,first,lookup[first.a],lookup[first.b]))
        """)

    def test_late_slot_birth_keeps_both_siblings_and_can_fill_an_empty_slot(self):
        self.vm.execute("""
            local p=policy({goalD,goalD,goalD})
            local sibling=mon('sibling','D','a','b','c')
            local third=mon('third','D','a','b','c')
            sibling.plus,third.plus=70,69
            safety.bindBuilds(p,{body,sibling,third})
            assert(p.buildAnchors.ready==1 and p.buildAnchors.sibling==2 and p.buildAnchors.third==3)
            local newborn=mon('new','D','c','a','b')
            newborn.plus=100
            local born={new=3}
            local finished=safety.bindBuilds(p,{newborn,sibling,body},nil,born)
            assert(finished[3]=='new' and p.buildAnchors.ready==1 and p.buildAnchors.sibling==2)
            p=policy({goalD,goalD,goalD})
            finished=safety.bindBuilds(p,{newborn},nil,born)
            assert(finished[3]=='new' and not finished[1] and not finished[2])
            p=policy({goalD,goalD,goal('D','a')})
            finished=safety.bindBuilds(p,{newborn},nil,born)
            assert(finished[1]=='new' and not finished[3])
        """)

    def test_large_roster_sparse_pass_only_uses_matching_native_edge(self):
        self.vm.execute("""
            local p=policy()
            local stock={body,a}
            for i=1,240 do stock[#stock+1]=mon('x'..i,'P','extra') end
            offer=function(a,b)
                if a=='ready' or b=='ready' then return {'P','D'} end
                return {}
            end
            local rows,s=scan(stock,p.builds,p)
            assert(#rows==1 and s.input.sparseCleanup)
            check(rows[1],'ready',1)
        """)

    def test_immediately_unlockable_x_has_first_pick_of_donors(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            offer=function(x,y)
                if x=='ready' or y=='ready' then return {'D'} end
                return {'X','D'}
            end
            local p=policy()
            p.wantedSpecies={'X'}
            p.wantedIgnoreLimits=true
            local rows,s=scan({body,a,b},p.builds,p)
            assert(#rows==1 and rows[1].wantedTarget=='X' and rows[1].species=='X')
            assert(s.policy.buildAnchors.ready==1)
            assert(not s.buildReport[1].enhancing)
        """)

    def test_sp_gap_and_level_are_hard_but_skill_holds_are_not(self):
        self.vm.execute("""
            local p=policy()
            p.maxPointGap=20
            p.thresholds={a=50,b=50,c=50,extra=50}
            p.coopRare={extra=true}
            a.level=19
            local rows=scan({a,body},p.builds,p)
            assert(#rows==0)
            a.level=20
            a.unspent=21
            rows=scan({a,body},p.builds,p)
            assert(#rows==0)
            a.unspent=20
            rows=scan({a,body},p.builds,p)
            check(rows[1],body.id,1)
            assert(rows[1].buildOnlineLoss.extra==1)
        """)

    def test_special_x_pedigree_defers_enhancement_and_prefers_other_copy(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            local graph=require('species_route_graph')
            local left,right=graph.carrier('P','Z'),graph.carrier('D','Q')
            db.wantedGraph={rules={X={{left,right}},[left]={{'P','Z'}},[right]={{'D','Q'}}},
                rank={P=1,Q=1,X=9},carriers={[left]={'P','Z'},[right]={'D','Q'}},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                return (x=='1' and y=='2' or x=='2' and y=='1') and {'X','D'} or {}
            end
            local family={['1']={'Z','P'},['2']={'Q','D'}}
            local request={goal('P','a')}
            local settings={wantedEnabled=true,wantedSpecies={'X'},builds=request,overrides={},buildMaxPlus=true,maxPlus=50}
            local p=require('synthesis_settings').policy(settings,db,index,{})
            a.plus=24
            local rows,s=scan({a,b},request,p,nil,family)
            assert(#rows==0 and s.policy.buildAnchors['1']==1)
            assert(not safety.anchorEligible(a,s.policy))
            assert(not safety.validBuildGain(s.policy,{a='1',b='2'},a,b))
            local field=require('scout_tasks').forecast(raw,db,settings,{})
            assert(field.policy.buildAnchors['1']==1 and field.wantedRoute.blocked['1'])
            local spare=mon('other','P','a','extra')
            rows,s=scan({a,b,spare},request,p,nil,family)
            assert(s.policy.buildAnchors.other==1)
            assert(#rows==1 and rows[1].species=='X')
        """)
