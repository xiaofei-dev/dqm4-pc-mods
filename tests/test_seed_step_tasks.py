"""The route must notice a living child before replacing its consumed inputs."""
import unittest

import test_seed_band_flow


class SeedStepTasks(unittest.TestCase):
    def setUp(self):
        test_seed_band_flow.SeedBandFlowTests.setUp(self)
        self.vm.execute("""
            cat='キャット・リベリオ'
            for _,kind in ipairs({duck,dracky,gold,'ミリエラ',cat}) do
                db.species[kind]={name=kind,rank='C',innate='plain'}
            end
            a.skills=mon('a',metal,'a','b','c').skills
            p.minLevel=60
            require('build_roster').setCaps(p,db)
            policy=require('parent_policy')
            function task(...)
                local raw={monsters={a,...},registered={},pedigree={}}
                policy.bindBuilds(p,raw.monsters,raw)
                return require('build_seed_steps').task(p,1,db,raw,false,raw.monsters)
            end
            function young(id,kind,parents,grand,size,plus)
                local m=mon(id,kind,'other','extra')
                m.size,m.plus,m.personality,m.level=size or 'S',plus or 0,'積極的',1
                m.parents,m.grandparents=parents or {},grand or {}
                m.baseStats={300,300,300,300,300,300}
                return m
            end
            function live(...)
             local raw={monsters={a,...},nativeRoster=true,pairSession='test',saveKey='slot',registered={},pedigree={}}
             for _,m in ipairs(raw.monsters) do m.pairIdentity='g'..m.id end
             local filter=assert(Search.prepare(raw,p))
             lookup=filter.byId
             local s=assert(Search.begin(raw,db,index,offer,native,nil,filter))
             s.policy=filter.policy
             s.preparePreview=require('selection_scope').new
             local done,rows
             repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
             return s.buildReport[1],rows
            end
        """)

    def test_step_12_is_trained_instead_of_repeating_steps_9_to_11(self):
        self.vm.execute("""
            d.level,d.baseStats=1,{455,230,185,256,192,274}
            local t,h=task(d)
            assert(t.seedTrainingStep==12 and t.uid==d.id and not t.seedInput)
            assert(t.threshold==100 and h[d.id] and h[a.id])
            assert(t.text:find('#12',1,true) and not t.text:find('#9',1,true))
            local report,rows=live(d)
            assert(#rows==0 and report.seedTask.seedTrainingStep==12 and report.training[d.id]==100)
            d.level=56
            assert(task(d).seedTrainingStep==12)
            d.level,d.baseStats=100,{1092,655,528,731,546,782}
            assert(not task(d).seedTrainingStep)
        """)

    def test_golden_slime_and_dracky_materials_keep_their_own_step_and_size(self):
        self.vm.execute("""
            a.parents,a.grandparents={metal,'ミリエラ'},{metal,metal}
            local third=young('v',gold,{cat,gold},{},'L',20)
            local t=task(third)
            assert(t.seedTrainingStep==3 and t.uid=='v' and t.seedSize=='L' and t.seedNature and t.seedSlot==1)
            a.parents,a.grandparents={metal,gold},{metal,'ミリエラ',gold,cat}
            a.baseStats={151,837,385,1322,1340,607}
            local seventh=young('w',dracky,{dracky,gold},{dracky,dracky,gold,gold},'S',3)
            seventh.level=37
            t=task(seventh)
            assert(t.seedTrainingStep==7 and t.uid=='w' and t.seedSize=='S' and t.seedNature and t.seedSlot==1)
        """)

    def test_no_duplicate_reservation_and_no_use_of_archived_or_unverified_copy(self):
        self.vm.execute("""
            d.level,d.baseStats=1,{455,230,185,256,192,274}
            for _,flag in ipairs({'completed','completionUnverified','protected'}) do
                d[flag]=true
                local t,h=task(d)
                assert(not h[d.id] and not t.seedTrainingStep and t.seedInput==donor,flag)
                d[flag]=false
            end
            p.buildUnavailable={[d.id]=true}
            local t,h=task(d)
            assert(not h[d.id] and not t.seedTrainingStep)
        """)

    def test_measured_adult_needs_a_better_partner_not_another_f6_loop(self):
        self.vm.execute("""
            a.parents,a.grandparents={metal,'ミリエラ'},{metal,metal}
            local left,right=young('v',gold,{}, {},'L'),young('w',cat)
            left.level,right.level=100,100
            left.baseStats={450,450,450,450,450,450}
            right.baseStats={1,1,1,1,1,1}
            local t,h=task(left,right)
            assert(t.seedReplace and t.seedInput==cat and t.seedSize=='S' and h.v and not h.w)
            local usable=young('z',cat)
            usable.level,usable.baseStats=100,{500,500,500,500,500,500}
            t,h=task(left,right,usable)
            assert(not t.seedInput and not t.seedReplace and h.v and h.z and not h.w)
        """)

    def test_newborn_carrier_has_a_training_task_below_parent_filter_level(self):
        self.vm.execute("""
            a.level,a.parents,a.grandparents=1,{metal,metal},{}
            a.baseStats={60,280,130,450,516,229}
            local t,h=task()
            assert(t.uid==a.id and t.threshold==100 and h[a.id] and not t.seedInput)
            assert(not policy.anchorEligible(a,p))
            local report,rows=live()
            assert(#rows==0 and report.training[a.id]==100)
        """)


if __name__ == "__main__":
    unittest.main()
