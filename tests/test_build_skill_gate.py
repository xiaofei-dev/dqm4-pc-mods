"""Missing external talents pause a build without stalling unrelated work."""
import unittest

import test_monster_builds


class BuildSkillGateTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            gate=require('build_skill_gate')
            body=mon('body','D','a','extra')
            l=mon('lower','Q','low')
            l.skills[1].points=100
            wanted=goal('D','a','b','rare')
        """)

    def test_external_blocks_even_with_ready_body_keeps_work_and_unblocks(self):
        self.vm.execute("""
            cache={}
            for i=1,2 do
                local rows,s=scan({body,b},{wanted})
                local r=assert(s.buildReport[1])
                assert(hit==(i==2))
                assert(not r.pair and not r.path and #rows==0)
                assert(r.body=='body' and r.held.body and r.held[b.id])
                assert(r.missingSkills[1]=='rare' and r.missingSources[1]=='rare')
                assert(r.detail:find('rare',1,true) and r.status=='Need talent')
            end
            b.skills[2].id='rare'
            local rows,s=scan({body,b},{wanted})
            assert(not hit and rows[1].buildFinal and rows[1].buildRequired.rare)
            assert(not s.buildReport[1].missingSkills)
        """)

    def test_independent_skill_step_has_real_inheritance_and_no_body(self):
        self.vm.execute("""
            local build=goal('D','a','high','rare')
            local rows,s=scan({body,b,l},{build})
            local r=s.buildReport[1]
            assert(r.missingSkills[1]=='rare' and not r.missingSkills[2])
            assert(r.held.body and r.pair and not r.pair.final)
            assert(count(rows)==1 and rows[1].buildSlot==1)
            assert(rows[1].species=='P' and rows[1].buildRequired.high)
            assert(r.detail:find('rare') and r.detail:find('Name P'))
            assert(not rows[1].buildFinal)
            omit='high'
            rows,s=scan({body,b,l},{build})
            assert(count(rows)==0 and s.buildReport[1].held.lower)
        """)

    def test_two_requested_tiers_can_be_prepared_together_while_waiting(self):
        self.vm.execute("""
            local rows,s=scan({l,b},{goal('D','low','high','rare')})
            assert(count(rows)==1 and s.buildReport[1].missingSkills[1]=='rare')
            local row=rows[1]
            assert(row.species~='D' and row.buildRequired.low and row.buildRequired.high)
            assert(not row.buildFinal)
            rows,s=scan({l,a},{goal('D','a','high','rare')})
            assert(count(rows)==1 and rows[1].buildRequired.high and rows[1].buildRequired.a)
            omit='a'
            rows,s=scan({l,a},{goal('D','a','high','rare')})
            assert(count(rows)==0 and s.buildReport[1].held.lower and s.buildReport[1].held[a.id])
        """)

    def test_resume_rechecks_other_donors_but_keeps_valid_preparation(self):
        self.vm.execute("""
            local rare=mon('future','Z','rare')
            rare.level=1
            resume=scan({body,b,rare},{wanted})
            assert(resume[1].buildSlot==1 and resume[1].species=='D')
            local rows,s=scan({body,b},{wanted})
            assert(#rows==0 and s.buildReport[1].missingSkills[1]=='rare')
            resume=nil
            local build=goal('D','a','high','rare')
            resume=scan({body,l,b},{build})
            rows,s=scan({body,l,b},{build})
            assert(count(rows)==1 and rows[1].buildRequired.high)
            assert(s.buildReport[1].missingSkills[1]=='rare')
        """)

    def test_available_part_of_blocked_recipe_survives_independent_step(self):
        self.vm.execute("""
            db.skills.dual={name='dual',catalogId='dual'}
            db.maxPoints.dual=100
            db.recipeGroups.dual={{'a'},{'rare'}}
            index=assert(require('upgrade_plan').new(db))
            l.skills[2]={id='a',points=0}
            local build=goal('D','high','dual')
            local rows,s=scan({l,b},{build})
            assert(count(rows)==1 and rows[1].buildRequired.high and rows[1].buildRequired.a)
            local r=s.buildReport[1]
            assert(r.missingSkills[1]=='dual' and r.missingSources[1]=='rare')
        """)

    def test_no_body_route_or_pointless_merging_of_two_available_talents(self):
        self.vm.execute("""
            db.wantedGraph={rules={D={{'Z','Q'}},Z={{'P','P'}}},rank={P=1,Q=1,D=1,Z=1},
                carriers={},outputs={'Z','D'},group={},lineage={},special={},gates={}}
            function offer(x,y) return {'P','Z'} end
            local routes=require('species_routes')
            routes.forBuild=function() error('unexpected species route') end
            local rows,s=scan({a,b,mon('3','P','extra')},{wanted})
            local r=s.buildReport[1]
            assert(count(rows)==0 and r.held[a.id] and r.held[b.id] and not r.path)
            assert(r.missingSkills[1]=='rare')
        """)

    def test_available_native_innate_does_not_require_external_source(self):
        self.vm.execute("""
            db.species.Z.innate='rare'
            function offer(x,y) return {'Z'} end
            local rows,s=scan({a,b},{wanted})
            assert(count(rows)==1 and rows[1].species=='Z' and rows[1].buildRequired.rare)
            assert(not s.buildReport[1].missingSkills)
            function offer(x,y) return {'P'} end
            rows,s=scan({a,b},{wanted})
            assert(count(rows)==0 and s.buildReport[1].missingSkills[1]=='rare')
        """)

    def test_already_owned_protected_or_young_is_not_external(self):
        self.vm.execute("""
            local rare=mon('restricted','Z','rare')
            rare.protected=true
            local rows,s=scan({body,b,rare},{wanted})
            assert(not s.buildReport[1].missingSkills)
            for _,row in ipairs(rows) do assert(row.a~=rare.id and row.b~=rare.id) end
            rare.protected=false
            rare.level=1
            rows,s=scan({rare},{goal('D','rare')},{minLevel=24})
            assert(not s.buildReport[1].missingSkills and s.buildReport[1].status=='Training')
        """)

    def test_alternatives_cycles_and_unique_missing_ingredients(self):
        self.vm.execute("""
            local item=goal('D','high','dual','quad')
            local graph={recipes={nextSkills={low={'high'},rare={'mid'},mid={'rare','quad'}},
                groups={dual={{'high'},{'mid','other'}}}}}
            local ranch={monsters={{skills={'low'}}}}
            local ids,leaves,ready=gate.check(item,db,graph,ranch)
            assert(#ids==2 and ids[1]=='dual' and ids[2]=='quad')
            assert(ready.high and not ready.dual and not ready.mid)
            assert(leaves[1]=='other' and leaves[2]=='quad')
            graph.recipes.nextSkills.egg={'mid'}
            graph.recipes.groups.dual[2]={'mid'}
            ids,leaves=gate.check(item,db,graph,ranch)
            assert(#ids==2 and #leaves==1 and leaves[1]=='egg')
            assert(not gate.check(item,db,graph,ranch,{egg=true}))
            assert(not gate.check(item,{species=db.species},nil,ranch))
        """)

    def test_other_slot_and_pinned_monsterpedia_take_priority(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            local c,d=mon('3','P','extra'),mon('4','Q','other')
            function offer(x,y)
                if x=='1' and y=='2' then return {'X'} end
                if x=='3' and y=='4' then return {'D'} end
                return {}
            end
            local builds={goal('Z','a','rare'),goal('D','extra','other','c')}
            local rows,s=scan({a,b,c,d},builds,{wantedSpecies={'X'},maxPlus=50})
            assert(#rows==2 and count(rows)==1 and s.buildReport[1].missingSkills[1]=='rare')
            for _,r in ipairs(rows) do
                assert(r.wantedTarget=='X' or (r.buildSlot==2 and r.buildFinal))
            end
        """)
