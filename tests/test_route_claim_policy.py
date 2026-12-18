"""Reconcile live Monsterpedia reservations before ordinary cleanup and review."""
import unittest

import test_species_routes


class RouteClaimPolicyTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            reservations=require('route_reservations')
            function search(stock,rank,options,rules,offers,wanted,registered,ancestry)
                wanted=wanted or {'ZX'}
                local stub,g,raw=source(stock,rules or {ZX={{'A','C'}}},offers or {ab={'Extra'}},
                    wanted,{ZX=rank},registered,ancestry)
                g.rank.ZX=G.grade(rank)
                if stub.db.species.C then stub.db.species.C.catalogId=require('species_recipes').species[7][1] end
                options.wantedSpecies=wanted
                options.maxPlus=3
                local f=assert(P.prepare(raw,options))
                return assert(P.begin(raw,stub.db,nil,stub.children,stub.readSkills,nil,f))
            end
            function tasks(s)
                local claims={}
                local groups=require('scout_tasks').sections(s.raw,s.db,s.wanted,s.wantedRoute,true,claims)
                return claims.owners or {},groups
            end
            function only(t,uid)
                return next(t)==uid and not next(t,uid)
            end
        """)

    def test_effective_switches_agree_at_proposal_commit_cleanup_hud_and_review(self):
        self.vm.execute("""
            local commit=reservations.commit
            function reservations.commit(s)
                s.before=s.wantedRoute.held.a
                commit(s)
                s.after=s.wantedRoute.held.a
            end
            for _,rank in ipairs({'S','X'}) do
                for flags=0,7 do
                    for switches=0,3 do
                        local a=mon('a','A')
                        a.favorite,a.party,a.reserve=flags&1~=0,flags&2~=0,flags&4~=0
                        a.protected=flags~=0
                        local opts={protectFavorite=switches&1~=0,protectTeam=switches&2~=0}
                        local free=not (opts.protectFavorite and a.favorite or opts.protectTeam and (a.party or a.reserve))
                        local s=search({a,mon('b','B'),mon('d','D'),mon('e','E')},rank,opts,
                            nil,{ab={'Extra'},de={'Other'}})
                        local rows=run(s)
                        local label=('%s flags=%d switches=%d'):format(rank,flags,switches)
                        assert(#s.eligible==(free and 4 or 3),label)
                        assert((s.before==true)==free and (s.after==true)==free,label)
                        local t=s.wantedRoute
                        assert((t.held.a==true)==free and (t.goals.ZX.held.a~=nil)==free,label)
                        assert(#rows==1 and rows[1].species=='Other',label)
                        local owners,groups=tasks(s)
                        assert((owners.a~=nil)==free,label)
                        if free then
                            assert(owners.a.target=='ZX' and #groups==1 and #groups[1].members==1,label)
                            assert(groups[1].members[1].kind=='C',label)
                        end
                        local checked=assert(P.subset(s,rows))
                        assert(#checked==1 and checked[1].species=='Other',label)
                        local batch=require('batch')
                        local job=assert(batch.prepare(checked,s.raw,'room',s.input.parentContext.policy))
                        assert(batch.confirm(job,s.raw,'room'))
                        assert(a.protected==(flags~=0),label)
                    end
                end
            end
        """)

    def test_underlevel_parent_keeps_its_training_task_without_breeding_permission(self):
        self.vm.execute("""
            for _,rank in ipairs({'S','X'}) do
                local a=mon('a','A',3,true)
                a.reserve=true
                local s=search({a,mon('b','B')},rank,{protectFavorite=false,protectTeam=false})
                assert(#s.eligible==1 and #run(s)==0 and s.wantedRoute.held.a and a.level==3)
                local owners,groups=tasks(s)
                assert(owners.a.target=='ZX' and #groups[1].members==2)
                local task=groups[1].members[2]
                assert(task.mode=='training' and task.uid=='a' and task.threshold==10)
            end
        """)

    def test_competing_goals_reallocate_a_new_catch_and_release_registered_owners(self):
        self.vm.execute("""
            local stock={mon('a','A',20,true),mon('b','B')}
            local rules={ZX={{'A','C'}},AS={{'A','D'}}}
            local function scan(registered)
                local s=search(stock,'X',{protectFavorite=false},rules,
                    {ab={'Extra'},zb={'Extra'}},{'AS','ZX'},registered)
                local rows=run(s)
                return s.wantedRoute,rows,s.wantedRoute and tasks(s)
            end
            local one,rows,owners=scan()
            assert(#rows==0 and only(one.held,'a') and one.treeLocksByUid.a and owners.a.target=='ZX')
            stock[3]=mon('z','A')
            local two,rows,owners=scan()
            assert(#rows==0 and two.held.a and two.held.z and owners.a.target~=owners.z.target)
            stock[3]=nil
            local remaining,rows,owners=scan({ZX=true})
            assert(#rows==0 and not remaining.goals.ZX and only(remaining.held,'a'))
            assert(remaining.goals.AS.held.a and owners.a.target=='AS' and not remaining.treeLocksByUid)
            local done,rows=scan({ZX=true,AS=true})
            assert(not done and #rows==1 and rows[1].species=='Extra')
        """)

    def test_tree_and_scout_passes_cannot_reclaim_a_newly_blocked_uid(self):
        self.vm.execute("""
            local commit=reservations.commit
            local block
            function reservations.commit(s)
                assert(s.wantedRoute.held.a)
                local ctx=s.input.parentContext
                if block=='manual' then ctx.blocked={a=true}
                elseif block=='completed' then s.raw.monsters[1].completed=true
                elseif block then ctx.policy[block]={a=1} end
                commit(s)
            end
            for _,rank in ipairs({'S','X'}) do
                for _,kind in ipairs({'manual','blockedParents','completed','buildLocks','buildAnchors','bridgeHolds',false}) do
                    block=kind
                    local s=search({mon('a','A'),mon('b','B')},rank,{treeLocks={ZX=true}})
                    assert(#run(s)==0,kind)
                    local t=s.wantedRoute
                    assert((t.held.a==true)==(not block) and (t.treeLocksByUid.a==true)==(not block),kind)
                    assert((tasks(s).a~=nil)==(not block),kind)
                end
            end
        """)

    def test_lineage_stays_on_the_actual_carrier_even_with_a_same_species_spare(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            for _,uid in ipairs({'a','z'}) do
                local stock={mon('a','A',20,true),mon('e','E'),mon('z','A')}
                local s=search(stock,'S',{protectFavorite=false},
                    {ZX={{ab,cd}},[ab]={{'A','B'}},[cd]={{'C','D'}}},
                    {ae={'Extra'},ze={'Side'}},nil,nil,{[uid]={'A','B'}})
                local g=s.db.wantedGraph
                g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
                g.rank[ab],g.rank[cd]=nil,nil
                local rows=run(s)
                local d=s.wantedRoute.goals.ZX
                assert(d.singleReserve and only(d.held,uid) and d.held[uid]==ab)
                assert(not (d.deferred and d.deferred[uid]))
                assert(#rows==1 and rows[1].species==(uid=='a' and 'Side' or 'Extra'))
            end
        """)

    def test_scarcity_uses_only_available_copies_under_the_effective_policy(self):
        self.vm.execute("""
            for _,mode in ipairs({'free','favorite','reserved','opaque','completed','blocked','busy'}) do
                local spare=mon('z','A',30,mode=='favorite' or mode=='reserved')
                spare.completed=mode=='completed'
                if mode=='opaque' then spare.protected=true end
                local s=search({mon('a','A',40),mon('b','B'),spare,mon('q','Q')},'S',
                    {protectFavorite=mode=='reserved',blockedParents={z=mode=='blocked'}})
                local d={missing=1,held={a='ZX',b='ZX'},recipe={'A','B'}}
                s.wantedRoute={goals={ZX=d},held={a=true,b=true},rows=mode=='busy' and {{a='z',b='q'}} or {}}
                reservations.commit(s)
                local expected=(mode=='free' or mode=='favorite') and 'b' or 'a'
                assert(only(d.held,expected) and only(s.wantedRoute.held,expected),mode)
            end
        """)

    def test_exact_owner_wins_once_and_stale_bindings_cannot_survive(self):
        self.vm.execute("""
            local s=search({mon('a','A'),mon('b','B'),mon('d','D'),mon('q','Q')},'X',{},
                {ZX={{'A','C'}},AS={{'A','D'}}},{},{'AS','ZX'})
            local x={missing=1,held={a='A',b='B',q='Q',gone='A'}}
            local other={missing=1,held={a='A',d='D'},supplyHolds={M={a=true,d=true}},
                familyReserves={{slot='A',held=1}},deferred={a={loose=true},d={loose=true}}}
            local t={goals={ZX=x,AS=other},held={a=true,d=true,q=true,gone=true,orphan=true},
                rows={{a='b',b='q'}},treeLocksByUid={gone=true},taskSlots={orphan='A'}}
            s.wantedRoute=t
            reservations.commit(s)
            assert(only(x.held,'a') and only(other.held,'d'))
            assert(not t.held.gone and not t.held.orphan and not t.held.b and not t.held.q)
            assert(t.held.a and t.held.d and not t.taskSlots and not t.treeLocksByUid)
            assert(only(other.supplyHolds.M,'d') and other.familyReserves[1].held==0)
            assert(only(other.deferred,'d') and other.deferred.d.carry)
            s.raw.registered.ZX=true
            reservations.commit(s)
            assert(not next(x.held) and only(t.held,'d') and only(other.held,'d'))
        """)

    def test_allocate_is_repeatable_and_does_not_edit_proposals_or_promote_orphans(self):
        self.vm.execute("""
            local allocate=require('route_claim_policy').allocate
            local pool={a=mon('a','A'),b=mon('b','B'),c=mon('c','C'),z=mon('z','A')}
            local active={AS={locked=true,x=false},ZX={locked=true,x=true},S={x=false}}
            local route={rows={},held={a=true,b=true,c=true,z=true},goals={
                AS={missing=1,held={z='Z',b='B'}},ZX={missing=1,held={z='Z'}},
                S={missing=1,held={a='A',b='B',c='C'}},Expired={held={a='A'}}}}
            local function sameScore() return 2,1 end
            for pass=1,2 do
                local held,plans=allocate(route,pool,active,sameScore)
                assert(only(plans.ZX.held,'z') and only(plans.AS.held,'b'))
                -- With z committed, A and C each have one available copy.
                assert(only(plans.S.held,'a') and plans.S.single and not held.c)
                assert(not next(plans.Expired.held) and route.goals.Expired.held.a)
                assert(pool.z.kind=='A' and route.held.c and route.goals.AS.held.z)
                plans.ZX.held.z=nil
                held.b=nil
                assert(route.goals.ZX.held.z and route.held.b)
            end
            local ok=pcall(allocate,route,pool,active,function() error('cancelled') end)
            assert(not ok and route.goals.AS.held.z and route.held.b and route.held.c)
        """)
