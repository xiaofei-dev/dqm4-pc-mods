"""Retry actual grandparents before exhausting alternate offspring of one pair."""
import unittest

import test_species_routes


class PedigreeRetryTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            require('synth_locale').set('zh-Hans')
            local carrier=G.carrier
            local machine,super,dragon='キラーマシン2','Sキラーマシン','ドラゴンマシン'
            local goal,half='ケイローン','サージタウス'
            local first,second=carrier(machine,super),carrier(dragon,'C')
            -- A twelve-input route. The protected dragon has a complete
            -- alternative recipe. Neither grandparent pair is missing.
            local rules={[goal]={{half,'D'}},[half]={{first,second}},
                [first]={{machine,super}},[second]={{dragon,'C'}},
                [dragon]={{'X1','X2'}},X1={{'B1','B2'}},X2={{'B3','B4'}},
                B1={{'e','f'}},B2={{'g','h'}},B3={{'i','j'}},B4={{'k','l'}}}
            local function trees(x,y)
                return {{id=x,points=0},{id=y,points=0}}
            end
            function retry(locked,canUseSpare,secondChild)
                local stock={mon('a',machine),mon('b',super),mon('c','C'),mon('d','D'),
                    mon('e','e'),mon('f','f'),mon('g','g'),mon('h','h'),mon('i','i'),
                    mon('j','j'),mon('k','k'),mon('l','l'),mon('z',dragon,20,true)}
                for i=2,#stock do stock[i].skills=trees('u','v') end
                local spare=mon('zz',machine,20,locked)
                spare.skills=trees('w','z')
                stock[#stock+1]=spare
                local native={ab={'r1','r2','r3','r4'},bzz={'r1','r2','r3','r4'},
                    ef={'B1'},gh={'B2'},ij={'B3'},kl={'B4'}}
                local minimum={t=1,w=1,z=1}
                local f,g=source(stock,rules,native,{goal},nil,nil,nil,minimum)
                g.rank[goal],f.db.species[goal].rank=9,'X'
                g.carriers[first],g.carriers[second]={machine,super},{dragon,'C'}
                g.rank[first],g.rank[second],g.rank[machine],g.rank[dragon]=nil,nil,7,7
                g.group={[machine]='material',[dragon]='material'}
                local filter=assert(P.prepare(f.raw,{maxPlus=100,protectMaxPlus=false,
                    wantedIgnoreLimits=true,wantedSpecies={goal},thresholds=minimum}))
                local function preview(a,b,child)
                    -- A needs t, while the heavier spare needs w and z.
                    local choices=trees('u','v')
                    if (a=='zz' or b=='zz') and canUseSpare then choices=trees('w','z') end
                    if (a=='a' or b=='a') and secondChild and child=='r2' then choices=trees('t','u') end
                    return {slots=2,skills=choices}
                end
                local s=assert(P.begin(f.raw,f.db,nil,f.children,preview,nil,filter))
                local rows=run(s)
                local route=s.wantedRoute
                local d=route.goals[goal]
                assert(d.remaining==11 and d.missing==0)
                local guides=require('wanted_view').scouting(f.raw,f.db,
                    {wantedEnabled=true,moleDlc=true,wantedSpecies={goal}},route,rows)
                local selected
                for _,r in ipairs(rows) do
                    assert(r.a~='z' and r.b~='z' and (not locked or r.a~='zz' and r.b~='zz'))
                    if r.a=='a' or r.b=='a' then
                        local inherited=false
                        for _,id in ipairs(r.skills) do if id=='t' then inherited=true end end
                        assert(inherited or (locked and not secondChild and r.xRouteGoal==goal and r.xReserveLoss.t==1))
                    end
                    if r.a=='b' or r.b=='b' then selected=r end
                end
                if selected then
                    assert(d.ready==5 and not d.manual and #guides==0)
                    assert(selected.wantedTarget==goal and #selected.skills==2)
                end
                return selected,route.attempts,d
            end
        """)

    def test_available_duplicate_succeeds_before_four_failed_offspring(self):
        self.vm.execute("""
            local selected,attempts=retry(false,true,false)
            assert(attempts==2 and (selected.a=='zz' or selected.b=='zz'))
            local keep={}
            for _,id in ipairs(selected.skills) do keep[id]=true end
            assert(keep.w and keep.z)
        """)

    def test_original_pair_can_still_use_another_child(self):
        self.vm.execute("""
            local selected,attempts=retry(false,false,true)
            assert(attempts==3 and selected.species=='r2' and (selected.a=='a' or selected.b=='a'))
            selected,attempts=retry(true,true,true)
            assert(attempts==2 and selected.species=='r2' and (selected.a=='a' or selected.b=='a'))
        """)

    def test_x_pedigree_can_spend_a_talent_when_the_only_spare_is_protected(self):
        self.vm.execute("""
            local selected,attempts,d=retry(true,true,false)
            assert(selected and attempts==4 and d.ready==5 and not d.manual)
            assert(selected.xReserveLoss.t==1 and (selected.a=='a' or selected.b=='a'))
            assert(not d.held.zz and not d.held.z)
        """)
