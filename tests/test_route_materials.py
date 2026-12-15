"""End-to-end checks for cleanup of deferred species-route materials."""
import unittest

import test_batch_combinations


class RouteMaterialTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            G=require('species_route_graph')
            Batch=require('batch')
            g={rules={T={{'M','F'}},M={{'A','B'}}},carriers={},rank={},outputs={'M','T'}}
            db.wantedGraph=g
            for _,k in ipairs({'A','B','F','M','T','X','Z'}) do
                g.rank[k]=k=='T' and 8 or 7
                db.species[k]={name=k,rank=k=='T' and 'S' or 'A',innate='Plain'}
            end
            db.species.T.catalogId=require('species_recipes').species[35][1]
            function member(id,k,plus,lv)
                local m=mon(id,0,{{'P',0},{'Q',0}})
                m.kind,m.plus,m.level=k,plus or 0,lv or 30
                return m
            end
            function plan(stock,offers,policy)
                policy=policy or {minLevel=30,maxPlus=50}
                policy.wantedSpecies={'T'}
                return search(stock,function(a,b) return offers[a..b] or offers[b..a] or {} end,
                    policy,nil,{'M'},true)
            end
            function paused(plus,extra,witness)
                local stock={member('a','A',25),member('b','B'),member('c','A',plus),
                    member('x','X'),member('f','F',0,20)}
                local offers={ab={'M'},ax={'Z'}}
                if witness then offers.bc={'M'} end
                if extra then
                    stock[6],stock[7]=member('y','X'),member('z','X')
                    offers.yz={'Z'}
                end
                return plan(stock,offers)
            end
            function verify(scan,rows)
                local selected=assert(Search.subset(scan,rows))
                assert(#selected==#rows)
                local used={}
                for _,r in ipairs(selected) do
                    assert(not used[r.a] and not used[r.b] and r.a~=r.b)
                    used[r.a],used[r.b]=true,true
                    assert(not scan.wantedRoute.held[r.a] and not scan.wantedRoute.held[r.b])
                    assert(not r.wantedTarget)
                end
                local job=assert(Batch.prepare(selected,scan.raw,'room',scan.input.parentContext.policy))
                assert(Batch.confirm(job,scan.raw,'room') and Batch.recheck(job,scan.raw))
                return selected
            end
        """)

    def test_swap_needs_native_pair_and_same_future_enhancement(self):
        self.vm.execute("""
            for _,x in ipairs({{47,true},{25,false}}) do
                local s,r=paused(x[1],false,x[2])
                assert(#r==0)
                assert(s.wantedRoute.held.a and s.wantedRoute.held.b and s.wantedRoute.held.f)
            end
            local s,r=paused(25,false,true)
            assert(#r==1 and r[1].routeSwap=='T' and not r[1].routeCarry)
            assert(s.wantedRoute.held.c and s.wantedRoute.held.b and s.wantedRoute.held.f)
            assert(s.wantedRoute.goals.T.held.c=='M' and not s.wantedRoute.held.a)
            assert(s.wantedRoute.goals.T.ready==0)
            assert(verify(s,r)[1].routeSwap=='T')
        """)

    def test_discoveries_count_species_once_with_two_births(self):
        self.vm.execute("""
            local s,r=paused(25,true,true)
            assert(#r==2 and r[1].species=='Z' and r[2].species=='Z')
            assert(s.discovery.planned==1 and s.discovery.offered==1)
            verify(s,r)
        """)

    def test_spare_is_not_spent_on_a_known_child_without_a_gain(self):
        self.vm.execute("""
            local stock={member('a','A',25),member('b','B'),member('c','A',25),
                member('x','X'),member('f','F',0,20)}
            local s,r=plan(stock,{ab={'M'},bc={'M'},ax={'B'}})
            assert(#r==0 and s.wantedRoute.held.a and s.wantedRoute.held.b)
        """)

    def test_last_ordinary_parent_can_improve_without_losing_one_checklist_credit(self):
        self.vm.execute("""
            g.rules.T={{'A','B'}}
            local s,r=plan({member('a','A'),member('x','X')},{ax={'A','Z'}})
            assert(#r==1 and r[1].routeCarry=='T' and r[1].species=='A' and r[1].materialParent=='a')
            assert(s.wantedRoute.taskSlots.a=='A' and not s.wantedRoute.held.a)
            assert(s.materialReuse.carried==1 and s.wantedRoute.goals.T.ready==0)
            assert(verify(s,r)[1].routeCarry=='T')
            local settings={wantedEnabled=true,wantedSpecies={'T'}}
            for _,selected in ipairs({r,{}}) do
                local claims={}
                require('wanted_view').scouting(s.raw,s.db,settings,s.wantedRoute,selected,nil,nil,claims)
                assert(claims.owners.a and not claims.owners.x)
            end
            local waiting,none=plan({member('n','A',5,1),member('b','B')},{nb={'T'}})
            local goal=waiting.wantedRoute.goals.T
            assert(#none==0 and goal.missing==0 and goal.blockers.training)
            local after,nextRows=plan({member('n','A',5),member('b','B')},{nb={'T'}})
            assert(#nextRows==1 and nextRows[1].wantedTarget=='T')
        """)

    def test_no_rollover_for_other_species_thresholds_or_immediate_need(self):
        self.vm.execute("""
            g.rules.T={{'A','B'}}
            local function check(policy,offspring,additional)
                local s,r=plan({member('a','A'),member('x','X'),additional},{ax={offspring}},policy)
                assert(#r==0 and s.wantedRoute.held.a)
            end
            check(nil,'Z')
            check({minLevel=30,maxPlus=50,treeLocks={T=true}},'A')
            check({minLevel=30,maxPlus=4,wantedIgnoreLimits=true},'A')
            check(nil,'A',member('b','B',0,20))
            g.gates={T={'A',40}}
            check(nil,'A')
        """)

    def test_special_lineage_is_not_an_ordinary_carry_or_a_free_partner(self):
        self.vm.execute("""
            g.rules.T={{'A','B'}}
            g.carriers[G.carrier('M','F')]={'M','F'}
            for _,uid in ipairs({'a','x'}) do
                require('species_pedigree').known=function() return {[uid]={'M','F'}} end
                local s,r=plan({member('a','A'),member('x','X')},{ax={'A'}})
                assert(#r==0 and s.wantedRoute.held.a)
            end
        """)

    def test_regular_limits_and_last_talents_apply_to_extra_pairs(self):
        self.vm.execute("""
            g.rules.T={{'A','B'}}
            for _,k in ipairs({'plus','favorite','gap','floor','party','terminal'}) do
                local a,x=member('a','A'),member('x','X')
                local p={minLevel=30,maxPlus=99,wantedIgnoreLimits=true}
                if k=='plus' then x.plus=100
                elseif k=='favorite' then x.protected,x.favorite=true,true
                elseif k=='party' then x.protected,x.party=true,true
                elseif k=='gap' then x.unspent,p.maxPointGap=200,100
                elseif k=='floor' then p.thresholds={P=2,Q=2}
                else x.skills[1].id='F2' end
                local s,r=plan({a,x},{ax={'A'}},p)
                assert(#r==0,k)
            end
        """)

    def test_sparse_cleanup_retains_bounded_actual_offers(self):
        self.vm.execute("""
            local input={pairs={},pulse=function() end}
            local scan={input=input,wantedRoute={held={a=true,b=true},
                goals={T={held={a='A'},deferred={a={loose=true}}}}}}
            for i=1,1000 do input.pairs[i]={a='a',b=tostring(i)} end
            input.pairs[1001]={a='a',b='b'}
            input.pairs[1002]={a='a',b='x',routeOnly=true}
            local sample=require('route_materials').sample(scan)
            assert(#sample==16)
            for _,r in ipairs(sample) do assert(tonumber(r.b) and not r.routeOnly) end
            scan.byId={a=member('a','A')}
            scan.wantedRoute.goals.T.deferred.a={carry=true}
            scan.wantedRoute.taskSlots={['1']='A'}
            input.pairs[1].children={{species='A'}}
            input.pairs[3].children={{species='A'}}
            sample=require('route_materials').sample(scan)
            assert(#sample==16 and sample[1]==input.pairs[3])
            scan.goal={}
            assert(not require('route_materials').sample(scan))
        """)

    def test_sparse_birth_and_manual_exclusions_keep_their_identity(self):
        self.vm.execute("""
            g.rules.T={{'A','B'}}
            local stock={member('a','A'),member('x','X'),member('spare','A')}
            for i=1,240 do stock[#stock+1]=member('x'..i,'X') end
            local scan,rows=plan(stock,{ax={'A'}})
            assert(scan.input.sparseCleanup and #rows==1 and rows[1].materialParent=='a')
            local Scope=require('selection_scope')
            local selection=assert(Scope.new(scan,rows))
            assert(Scope.change(selection,'toggle') and #selection.rows==0)
            assert(Scope.change(selection,'toggle') and #selection.rows==1)
            local r=assert(Search.firstOnly(scan,selection.rows[1]))
            assert(r.routeSwap=='T' and r.materialParent=='a' and not r.wantedTarget)
            assert(scan.wantedRoute.held.spare and not scan.wantedRoute.held.a)
        """)

    def test_four_targets_share_only_one_spare_or_carry_their_own_copy(self):
        self.vm.execute("""
            local targets={'T','V','W','Y'}
            local stock={member('spare','A')}
            local offers={}
            g.outputs={}
            for i,k in ipairs(targets) do
                local missing='B'..i
                g.rank[k],g.rank[missing],g.rules[k]=8,7,{{'A',missing}}
                g.outputs[#g.outputs+1]=k
                db.species[k]={name=k,rank='S',innate='Plain',
                    catalogId=require('species_recipes').species[34+i][1]}
                db.species[missing]={name=missing,rank='A',innate='Plain'}
                stock[#stock+1]=member('a'..i,'A')
                stock[#stock+1]=member('x'..i,'X')
                offers['a'..i..'x'..i]={'Z'}
            end
            local scan,rows=search(stock,function(a,b) return offers[a..b] or offers[b..a] or {} end,
                {minLevel=30,maxPlus=50,wantedSpecies=targets})
            local seen={}
            for _,k in ipairs(targets) do
                local goal=assert(scan.wantedRoute.goals[k])
                local uid=assert(next(goal.held))
                assert(not next(goal.held,uid) and not seen[uid] and scan.byId[uid].kind=='A')
                seen[uid]=true
            end
            assert(#rows==1 and not seen[rows[1].a] and not seen[rows[1].b])
            verify(scan,rows)

            -- Without an extra copy each goal needs its own same-kind birth.
            table.remove(stock,1)
            for _,children in pairs(offers) do children[2]='A' end
            scan,rows=search(stock,function(a,b) return offers[a..b] or offers[b..a] or {} end,
                {minLevel=30,maxPlus=50,wantedSpecies=targets},nil,nil,true)
            assert(#rows==4 and scan.materialReuse.carried==4)
            local credits={}
            for _,r in ipairs(verify(scan,rows)) do
                assert(r.species=='A' and not credits[r.routeCarry])
                credits[r.routeCarry]=scan.wantedRoute.taskSlots[r.materialParent]
            end
            for _,k in ipairs(targets) do assert(credits[k]=='A') end
        """)
