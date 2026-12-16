"""Six-stat parent preferences must survive search, preview and F9."""
import unittest

import test_build_peak


class SeedPairTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            I=require("build_inheritance")
            p=goldPolicy()
            body.parents={'D','P'}
            weak=matter
            weak.parents={'Q','Z'}
            strong=known(mon('05','Q','b','other'),{'Q','Z'})
            body.level,weak.level,strong.level=100,100,100
            weak.baseStats={80,80,80,80,80,700}
            strong.baseStats={700,500,500,600,500,400}
            function seedCost(a,b) return assert(I.cost(goalD,a,b,p,1)) end
            function uses(pair,m) return pair.a==m.id or pair.b==m.id end
            function checked(list,chosen)
                local rows,s=scan(list,p.builds,p)
                assert(count(rows)==1)
                local pair=assert(s.buildReport[1].pair)
                assert(uses(pair,chosen),pair.a..' + '..pair.b)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                return pair,s
            end
        """)

    def crowded(self):
        self.vm.execute("""
            p.buildSeedMode='strict'
            body.baseStats={9999,9999,9999,9999,9999,9999}
            weak.baseStats={9999,9999,9999,9999,9999,100}
            strong.baseStats={9999,9999,9999,9999,9999,90}
            strong.level=30
            assert(seedCost(body,weak)==31 and seedCost(body,strong)==32)
            list={body}
            for i=1,40 do
                local m=known(mon(tostring(100+i),'Q','b','other'),{'Q','Z'})
                m.level,m.baseStats=100,weak.baseStats
                list[#list+1]=m
            end
            list[#list+1]=strong
        """)

    def test_only_trainable_mate_survives_cutoff_and_cache_during_rework(self):
        self.crowded()
        self.vm.execute("""
            body.completed,body.favorite,body.protected=true,true,true
            body.completionToken='0123456789abcdef'
            p.builds[1].rework=body.completionToken
            p.builds[1].redo={[body.completionToken]=true}
            local c=require('build_condition')
            local assess,probes=c.assess,0
            c.assess=function(...)
                probes=probes+1
                return assess(...)
            end
            for i=1,2 do
                -- The trainable edge may arrive last or be evicted later.
                if i==2 then table.insert(list,2,table.remove(list)) end
                cache,probes={},0
                local rows,s=scan(list,p.builds,p)
                local r=s.buildReport[1]
                assert(not hit and not r.pair and not r.condition.blocked)
                assert(r.training[strong.id]==100 and r.held[strong.id] and r.held[body.id])
                assert(probes<=2,probes)
                for _,row in ipairs(rows) do assert(not uses(row,strong) and not uses(row,body)) end
                local _,again=scan(list,p.builds,p)
                assert(hit and again.buildReport[1].training[strong.id]==100)
            end
            strong.level=100
            local _,stuck=scan(list,p.builds,p)
            assert(not hit and stuck.buildReport[1].condition.blocked)
            strong.baseStats={9999,9999,9999,9999,9999,500}
            checked(list,strong)
            assert(not hit)
        """)

    def test_ready_choice_never_estimates_training_for_overflow(self):
        self.crowded()
        self.vm.execute("""
            local ready=known(mon('07','Q','b','other'),{'Q','Z'})
            ready.level,ready.baseStats=100,{9999,9999,9999,9999,9999,500}
            list[#list+1]=ready
            local c=require('build_condition')
            local assess=c.assess
            c.assess=function(policy,slot,a,b,...)
                assert(a.id~=strong.id and b.id~=strong.id)
                return assess(policy,slot,a,b,...)
            end
            checked(list,ready)
        """)

    def test_overflow_training_keeps_native_slot_checks_and_continues_after_rejection(self):
        self.crowded()
        self.vm.execute("""
            local fallback=known(mon('06','Q','b','other'),{'Q','Z'})
            fallback.level,fallback.baseStats=30,{9999,9999,9999,9999,9999,80}
            list[#list+1]=fallback
            local real,rejected=native,0
            function native(x,y,kind)
                local preview=real(x,y,kind)
                if (x==strong.id or y==strong.id) and (x==body.id or y==body.id) then
                    preview.slots=2
                    rejected=rejected+1
                end
                return preview
            end
            local _,s=scan(list,p.builds,p)
            local r=s.buildReport[1]
            assert(rejected==1 and not r.condition.blocked and r.training[fallback.id])
            assert(r.held[fallback.id] and not r.held[strong.id])
            fallback.completed=true
            local _,stuck=scan(list,p.builds,p)
            assert(stuck.buildReport[1].condition.blocked)
        """)

    def test_overflow_does_not_steal_another_slots_only_trainable_mate(self):
        self.crowded()
        self.vm.execute("""
            local twin=known(mon('02','D','a','extra','b'),{'D','P'})
            twin.level,twin.plus,twin.baseStats=100,70,body.baseStats
            local extra=goal('D','a','extra','b')
            extra.focus,extra.size=goalD.focus,goalD.size
            p.builds[2]=extra
            R.setCaps(p,db)
            list[#list+1]=twin
            for i=1,40 do
                local m=known(mon(tostring(200+i),'Q','b','other'),{'Q','Z'})
                m.level,m.baseStats=100,{9999,9999,9999,9999,9999,10}
                list[#list+1]=m
            end
            -- Shared donor is 41st for #1 but already selected for #2.
            function offer(x,y)
                if x==body.id or x==twin.id then x,y=y,x end
                if (y==body.id and (x==strong.id or x:sub(1,1)=='1')) or
                    (y==twin.id and (x==strong.id or x:sub(1,1)=='2')) then return {'D'} end
                return {}
            end
            local _,s=scan(list,p.builds,p)
            local first,second=s.buildReport[1],s.buildReport[2]
            assert(first.body==body.id and first.condition.blocked and not first.held[strong.id])
            assert(second.body==twin.id and second.held[strong.id] and second.training[strong.id]==100)
        """)

    def test_only_in_budget_final_mate_survives_a_full_shortlist(self):
        self.vm.execute("""
            p.maxPlus,p.coopRare,p.buildSeedMode=99,{rare=true},'strict'
            body.baseStats={9999,9999,9999,9999,9999,9999}
            local list={body}
            for i=10,52 do
                local mate=known(mon(tostring(i),'Q','b','other'),{'Q','Z'})
                mate.level=100
                list[#list+1]=mate
            end
            local alt=known(mon('99','Q','b','rare'),{'Q','Z'})
            alt.baseStats,alt.level,alt.plus=body.baseStats,100,99
            list[#list+1]=alt
            assert(seedCost(body,list[2])>0 and seedCost(body,alt)==0)
            checked(list,alt)
        """)

    def test_impossible_max_level_partner_does_not_hide_trainable_branch(self):
        self.vm.execute("""
            p.buildSeedMode='strict'
            body.baseStats={9999,9999,9999,9999,9999,9999}
            weak.baseStats={9999,9999,9999,9999,9999,100}
            strong.baseStats={9999,9999,9999,9999,9999,500}
            strong.level=1
            assert(seedCost(body,weak)==31 and seedCost(body,strong)==0)
            for _,list in ipairs({{body,weak,strong},{strong,weak,body}}) do
                local mates=P.sources(goalD,body,p.buildFamilies,list,p,1)
                assert(mates[1]==strong)
                local rows,s=scan(list,p.builds,p)
                local r=s.buildReport[1]
                assert(#rows==0 and not r.pair and not r.condition)
                assert(r.held[strong.id] and not r.held[weak.id])
                raw.pairSession=true
                local claims,sections={},{}
                require("scout_builds").append(raw,db,s.policy,{},rows,claims,sections,true,s.buildReport,index)
                assert(#sections==1 and #sections[1].members==1)
                local task=sections[1].members[1]
                assert(task.uid==strong.id and task.threshold==p.minLevel)
            end
            strong.completed=true
            local rows,s=scan({body,weak,strong},p.builds,p)
            assert(#rows==0 and s.buildReport[1].condition.blocked)
            assert(not s.buildReport[1].held[strong.id])
            strong.completed=nil
            p.buildSeedMode='ignore'
            checked({body,weak,strong},weak)
            p.buildSeedMode='strict'
            strong.level=p.minLevel
            checked({body,weak,strong},strong)
        """)

    def test_prepared_mate_and_training_hold_minimize_seed_total(self):
        self.vm.execute("""
            assert(seedCost(body,strong)<seedCost(body,weak))
            for _,list in ipairs({{body,weak,strong},{strong,weak,body}}) do
                local pair=checked(list,strong)
                assert(uses(pair,body))
                local mates=P.sources(goalD,body,p.buildFamilies,list,p,1)
                assert(mates[1]==strong)
            end
            weak.level,strong.level=1,1
            local rows,s=scan({body,weak,strong},p.builds,p)
            assert(count(rows)==0 and s.buildReport[1].held[strong.id])
        """)

    def test_first_birth_and_reuse_after_a_secondary_stat_changes(self):
        self.vm.execute("""
            body.skills={{id='a',points=0},{id='extra',points=0}}
            body.plus=50
            cache={}
            local list={body,weak,strong}
            local pair=checked(list,strong)
            assert(not hit and uses(pair,body))
            checked(list,strong)
            assert(hit)
            for i=1,5 do strong.baseStats[i]=1 end
            assert(seedCost(body,weak)<seedCost(body,strong))
            checked(list,weak)
            assert(not hit)
        """)

    def test_same_batch_allocates_the_scarce_mate_where_it_saves_more(self):
        self.vm.execute("""
            local second=known(mon('06','D','a','b','other'),body.parents)
            second.level,second.plus=100,70
            p.builds[2]={species='D',skills={'a','b','other'},focus=6,size='S'}
            R.setCaps(p,db)
            body.baseStats={300,500,700,1100,500,1200}
            second.baseStats={60,60,60,60,60,120}
            local firstSaving=seedCost(body,weak)-seedCost(body,strong)
            local secondSaving=seedCost(second,weak)-seedCost(second,strong)
            assert(secondSaving>firstSaving and firstSaving>0)
            for _,list in ipairs({{body,second,weak,strong},{weak,strong,second,body}}) do
                local rows,s=scan(list,p.builds,p)
                assert(count(rows)==2)
                assert(uses(s.buildReport[1].pair,weak) and uses(s.buildReport[2].pair,strong))
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
        """)

    def test_body_choice_uses_the_newborn_not_the_old_personality(self):
        self.vm.execute("""
            local twin=known(mon('06','D','a','b','c'),body.parents)
            twin.level,twin.plus,twin.personality=100,70,'普通'
            twin.baseStats={300,500,500,600,500,400}
            assert(seedCost(twin,strong)<seedCost(body,strong))
            local _,s=checked({body,twin,strong},twin)
            assert(s.policy.buildAnchors[twin.id]==1)
            perfect()
            local rows,done=scan({body,twin,strong},p.builds,p)
            assert(count(rows)==0 and done.policy.buildLocks[body.id]==1)
            for _,row in ipairs(rows) do assert(not uses(row,body)) end
        """)

    def test_founder_and_sibling_choose_stronger_intermediate_parents(self):
        self.vm.execute("""
            weak.parents,strong.parents={},{}
            body.parents={}
            checked({body,weak,strong},strong)
            body.parents={'D','P'}
            local pair=checked({body,weak,strong,mystery},strong)
            assert(uses(pair,mystery) and not uses(pair,body))
        """)

    def test_protected_unknown_or_wrong_pedigree_never_wins_by_seed_cost(self):
        self.vm.execute("""
            strong.favorite,strong.protected=true,true
            checked({body,weak,strong},weak)
            strong.favorite,strong.protected=false,false
            strong.parents={'Q','Q'}
            checked({body,weak,strong},weak)
            strong.parents={'Q','Z'}
            strong.baseStats=nil
            checked({body,weak,strong},weak)
            weak.baseStats=nil
            checked({body,weak},weak)
        """)

    def test_independent_replacement_protects_body_and_holds_better_pair(self):
        self.vm.execute("""
            perfect()
            body.parents,body.plus={'D','D'},69
            weak.level,strong.level=30,30
            weak.parents,strong.parents={'D','P'},{'D','P'}
            weak.skills[2].id,strong.skills[2].id='a','a'
            mystery.parents,mystery.plus={'Q','Z'},50
            local list={body,weak,strong,mystery}
            local rows,s=scan(list,p.builds,p)
            assert(count(rows)==0)
            local waiting=s.buildReport[1].replacement
            assert(uses(waiting,strong) and uses(waiting,mystery))
            raw.pairSession=true
            local sections,claims={},{}
            require("scout_builds").append(raw,db,s.policy,{},rows,claims,sections,true,s.buildReport,index)
            assert(#sections==1 and #sections[1].members==2 and claims.checkedBuilds[1].replacement)
            local trainees={}
            for _,item in ipairs(sections[1].members) do trainees[item.uid]=item.threshold end
            assert(trainees[strong.id]==100 and trainees[mystery.id]==100 and not trainees[body.id])
            weak.level,strong.level,mystery.level=100,100,100
            local pair=checked(list,strong)
            assert(uses(pair,mystery) and not uses(pair,body))
        """)

    def test_independent_replacement_uses_eligible_seed_fallback(self):
        self.vm.execute("""
            perfect()
            body.parents,body.plus={'D','D'},69
            weak.level,strong.level,mystery.level=100,100,100
            weak.parents,strong.parents,mystery.parents={'D','P'},{'D','P'},{'Q','Z'}
            weak.skills[2].id,strong.skills[2].id='a','a'
            strong.skills[3]={id='rare',points=0}
            weak.kind,strong.kind,mystery.kind='D','D','D'
            weak.plus,strong.plus,mystery.plus=70,70,70
            p.maxPlus,p.coopRare,p.buildSeedMode=99,{rare=true},'light'
            mystery.baseStats={9999,9999,9999,9999,9999,9999}
            weak.baseStats={100,100,100,100,100,100}
            strong.baseStats={9999,9999,9999,9999,9999,9999}
            assert(seedCost(weak,mystery)==102 and seedCost(strong,mystery)==1)
            local pair=checked({body,weak,strong,mystery},strong)
            assert(uses(pair,mystery) and not uses(pair,body))
        """)

    def test_disabling_more_crosses_keeps_preference_for_a_capped_first_birth(self):
        self.vm.execute("""
            body.skills={{id='a',points=0},{id='extra',points=0}}
            body.plus,weak.plus,strong.plus=40,50,0
            p.buildMaxPlus=false
            checked({body,weak,strong},weak)
        """)

    def test_equal_seed_cost_uses_focus_and_goal_still_needs_plus(self):
        self.vm.execute("""
            strong.baseStats={80,80,80,80,80,701}
            assert(seedCost(body,strong)==seedCost(body,weak))
            checked({body,weak,strong},strong)
            body.plus,body.level=40,10
            weak.plus,strong.plus=50,0
            strong.baseStats={700,500,500,600,500,400}
            local pair=checked({body,weak,strong},weak)
            assert(uses(pair,body))
        """)
