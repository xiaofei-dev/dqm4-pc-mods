"""A pending Monsterpedia entry may supply one later recipe, once."""
import unittest

import test_species_routes


class SharedForecastTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            function forecast(targets, level, lastParent)
                local monsters={mon('a','A'),mon('b','B',level),mon('c','C'),mon('d','D')}
                local rules={T={{'A','B'}},U={{'T','C'}},V={{lastParent or 'T','D'}}}
                local offers=level>=10 and {ab={'T'}} or {}
                local s=source(monsters,rules,offers,targets,{T='X',U='X',V='X'})
                s.raw.pairSession='local'
                local rows=run(s)
                return s.wantedRoute,rows,s
            end
            function waiting(d,steps)
                assert(d.manual and d.ready==0 and d.proposed==0)
                assert(d.missing==0 and not next(d.needs) and d.remaining==steps)
                assert(d.blockers.training and not d.blockers.native and not d.blockers.missing)
            end
        """)

    def test_training_birth_supplies_outer_goal_in_either_order(self):
        self.vm.execute("""
            for _,targets in ipairs({{'T','U'},{'U','T'}}) do
                local route,rows=forecast(targets,1)
                assert(#rows==0 and #route.rows==0)
                waiting(route.goals.T,1)
                waiting(route.goals.U,2)
                for _,uid in ipairs({'a','b','c'}) do assert(route.held[uid],uid) end
                assert(not route.held.d)
                local trained,ready=forecast(targets,10)
                assert(#ready==1 and ready[1].species=='T')
                assert(trained.goals.U.missing==0 and trained.goals.U.ready==1)
                assert(ready[1].wantedTarget=='U' and ready[1].wantedFinal and trained.held.c)
                assert(trained.goals.T.ready==1)
            end
        """)

    def test_two_outer_goals_cannot_both_spend_the_same_future_child(self):
        self.vm.execute("""
            for _,targets in ipairs({{'T','U','V'},{'V','U','T'}}) do
                local route,rows=forecast(targets,1)
                assert(#rows==0 and #route.rows==0)
                waiting(route.goals.T,1)
                local u,v=route.goals.U,route.goals.V
                if u.missing>0 then u,v=v,u end
                waiting(u,2)
                assert(v.missing>0 and v.ready==0 and v.proposed==0)
            end
        """)

    def test_three_nested_entries_keep_the_full_training_dependency(self):
        self.vm.execute("""
            for _,targets in ipairs({{'T','U','V'},{'V','U','T'}}) do
                local route,rows,s=forecast(targets,1,'U')
                assert(#rows==0 and #route.rows==0)
                waiting(route.goals.T,1)
                waiting(route.goals.U,2)
                waiting(route.goals.V,3)
                for _,uid in ipairs({'a','b','c','d'}) do assert(route.held[uid],uid) end
                local tree=require('plan_tree').build(s.raw,s.db,'V',route,rows)
                assert(tree.count==4 and tree.steps==3 and #tree.rows==3)
                assert(tree.rows[3].routePicture.second.uid=='b')
                assert(tree.rows[3].routePicture.second.threshold==10)
            end
        """)

    def test_outer_lock_keeps_the_reserved_supplier_as_sole_parent_owner(self):
        self.vm.execute("""
            local trees=require('plan_tree')
            for _,targets in ipairs({{'T','U'},{'U','T'}}) do
                -- A real reserve blocker on a selected X requires a hard
                -- minimum. Both parents carry the same protected copies.
                local s=source({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')},
                    {T={{'A','B'}},U={{'T','C'}}},{},targets,{T='X',U='X'},nil,nil,{t=4,u=4},{t=true,u=true})
                s.raw.pairSession='local'
                s.input.parentContext.policy.treeLocks={U=true}
                assert(#run(s)==0)
                local route=s.wantedRoute
                local t,u=route.goals.T,route.goals.U
                assert(t.blockers.reserve and u.blockers.reserve and u.treeLocked)
                assert(t.held.a and t.held.b and not t.held.c and not t.singleReserve)
                assert(u.held.c and not u.held.a and not u.held.b and not route.held.d)
                local outer=trees.materials(s.raw,s.db,'U',route)
                local inner=trees.materials(s.raw,s.db,'T',route)
                assert(outer.a=='A' and outer.b=='B' and outer.c=='C' and not outer.d)
                assert(inner.a=='A' and inner.b=='B' and not inner.c)
                local nested=trees.build(s.raw,s.db,'U',route).rows[2].routePicture
                assert(nested.first.locked and nested.second.locked)
                -- When a shortcut replaces this subtree, the outer lock
                -- must stop claiming the supplier's independent parents.
                local cuts={shortcuts={U={[1]=true}}}
                local cut=trees.materials(s.raw,s.db,'U',route,nil,cuts)
                assert(not cut.a and not cut.b)
            end
        """)

    def test_x_waiting_for_level_ignores_ordinary_duplicate_floor(self):
        self.vm.execute("""
            for _,hard in ipairs({false,true}) do
                local s=source({mon('a','A',9),mon('b','B')},
                    {T={{'A','B'}}},{},{'T'},{T='X'},nil,nil,{t=99,u=99},{u=hard})
                assert(#run(s)==0)
                local d=s.wantedRoute.goals.T
                assert(d.blockers.training and d.training.A==1 and not d.training.B)
                local conflict=d.blockedStep.reserveConflict
                if hard then assert(conflict and conflict.id=='u')
                else
                    assert(not conflict and not d.blockedStep.requiredSlots)
                    require('synth_locale').set('en')
                    local text=require('rare_route_status').message(s.db,d)
                    assert(text:find('A · Train to level 10',1,true) and not text:find('/ B',1,true),text)
                end
            end
        """)

    def test_two_finished_pedigrees_and_a_nested_training_goal_match_field_tasks(self):
        self.vm.execute("""
            local data,names=require('species_recipes').species,require('local_names').species
            local tasks=require('scout_tasks')
            local function k(id) return data[id][1] end
            local db={species={},skills={}}
            for _,v in pairs(data) do db.species[v[1]]={name=names[v[1]],rank=v[3]} end
            -- Both grandparent pairs have already produced living carriers.
            -- Only the second parent of the nested X entry needs training.
            for _,targets in ipairs({{k(526),k(486)},{k(486),k(526)}}) do
                local raw={monsters={},registered={},pairSession='local',pedigree={
                    ['5']={k(533),k(551)},['6']={k(331),k(366)}}}
                for i,n in ipairs({433,410,519,469,533,331}) do
                    raw.monsters[i]=mon(tostring(i),k(n),i==2 and 1 or 20)
                    raw.registered[k(n)]=true
                end
                local settings={wantedEnabled=true,wantedSpecies=targets,wantedIgnoreLimits=true,
                    maxPlus=100,treeLocks={[k(526)]=true},thresholds={}}
                local f=assert(P.prepare(raw,settings))
                local s=assert(P.begin(raw,db,nil,function() return {} end,nil,nil,f))
                s.moleDlc=true
                assert(#run(s)==0)
                waiting(s.wantedRoute.goals[k(526)],1)
                waiting(s.wantedRoute.goals[k(486)],5)
                for _,m in ipairs(raw.monsters) do assert(s.wantedRoute.held[m.id],m.kind) end
                local locale=require('synth_locale')
                for _,code in ipairs(locale.option('').values) do
                    locale.set(code)
                    local tree=require('plan_tree').build(raw,db,k(486),s.wantedRoute,{},nil,{moleDlc=true})
                    assert(tree.count==6 and tree.steps==5)
                    local nested
                    for _,row in ipairs(tree.rows) do
                        if row.portraitKind==k(526) then nested=row.routePicture end
                        assert(not row.sections[1].text:find('%z'))
                    end
                    assert(nested.first.uid=='1' and nested.second.uid=='2')
                    assert(nested.first.state=='held' and nested.second.threshold==10)
                    assert(nested.first.locked and nested.second.locked)
                end
                local field=tasks.forecast(raw,db,settings,{})
                for _,route in ipairs({s.wantedRoute,field.wantedRoute}) do
                    local sections=tasks.sections(raw,db,targets,route,true,{})
                    assert(#sections==1 and #sections[1].members==1)
                    local item=sections[1].members[1]
                    assert(item.mode=='training' and item.uid=='2' and item.threshold==10)
                end
            end
        """)
