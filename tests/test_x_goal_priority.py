"""Selected, unregistered X entries get first use of legal parents."""
import unittest

import test_species_routes


class XGoalPriorityTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            -- AS sorts before ZX and is selected first. Both the catalogue
            -- and the synthetic recipe graph must identify the real grades.
            function race(mons,rules,offers,wanted,registered,minimum)
                local s,g,raw=source(mons,rules,offers,wanted,{AS='S',ZX='X'},
                    registered,nil,minimum)
                for id,species in pairs(s.db.species) do g.rank[id]=G.grade(species.rank) end
                return s,raw
            end
            function shared(wanted)
                return race({mon('a','A'),mon('b','B'),mon('c','C')},
                    {AS={{'A','B'}},ZX={{'A','C'}}},{ab={'AS'},ac={'ZX'}},wanted)
            end
            function only(t)
                local key=next(t)
                return key and not next(t,key)
            end
            function tree(level,missing)
                local stock={mon('a','A',level),mon('b','B',level),mon('c','C',level)}
                if not missing then stock[#stock+1]=mon('d','D',level) end
                return race(stock,{ZX={{'Left','Right'}},Left={{'A','B'}},Right={{'C','D'}}},
                    {ab={'Left'},cd={'Right'}},{'ZX'})
            end
            function carrier(id,kind,trees)
                local m=mon(id,kind)
                m.skills={}
                for _,tree in ipairs(trees) do m.skills[#m.skills+1]={id=tree,points=0} end
                return m
            end
            function smart(minimum,copy,deny,extra)
                local mons={carrier('a','A',{'L','M'}),carrier('b','B',{'Plain'}),
                    carrier('c','C',{copy and 'L' or 'N'})}
                if extra then
                    local m=carrier('q','Q',{'L'})
                    m.protected,m.favorite=true,true
                    mons[4]=m
                end
                local stub,raw=race(mons,{AS={{'A','B'}},ZX={{'A','C'}}},
                    {ab={'AS'},ac={'ZX'}},{'AS','ZX'},nil,minimum)
                local db=stub.db
                db.evolutions,db.recipeGroups,db.maxPoints={},{},{}
                for _,id in ipairs({'L','M','N','Plain'}) do
                    db.skills[id]={name=id}
                    db.maxPoints[id]=100
                end
                for _,entry in pairs(db.species) do entry.innate='Plain' end
                local idx=assert(require('upgrade_plan').new(db))
                local filter=stub.input.parentContext
                local function preview(a,b,kind)
                    local options,seen={},{}
                    for _,id in ipairs({a,b}) do
                        for _,tree in ipairs(filter.byId[id].skills) do
                            if not seen[tree.id] and not (kind=='ZX' and deny=='missing' and tree.id=='M') then
                                options[#options+1]={id=tree.id,points=0}
                                seen[tree.id]=true
                            end
                        end
                    end
                    if not seen.Plain then options[#options+1]={id='Plain',points=0} end
                    return {slots=math.min(deny=='slots' and 2 or 3,#options),skills=options}
                end
                local scan=assert(P.begin(raw,db,idx,stub.children,preview,nil,filter))
                assert(scan.input.smart)
                return scan
            end
            function verifyStock(scan,rows,minimum)
                local stock=require('parent_policy').stock(scan.raw.monsters)
                for _,row in ipairs(rows) do
                    for _,id in ipairs({row.a,row.b}) do
                        assert(id~='q','protected original consumed')
                        for _,tree in ipairs(scan.byId[id].skills) do
                            stock[tree.id]=stock[tree.id]-1
                        end
                    end
                    for _,id in ipairs(row.skills) do stock[id]=(stock[id] or 0)+1 end
                    for id,n in pairs(minimum) do assert(stock[id]>=n,id) end
                end
                if #rows>0 then
                    local batch=require('batch')
                    local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
                    assert(batch.confirm(job,scan.raw,'room'))
                end
            end
        """)

    def test_x_beats_s_on_the_same_parent_regardless_of_selection_order(self):
        self.vm.execute("""
            for _,order in ipairs({{'AS','ZX'},{'ZX','AS'}}) do
                local s=shared(order)
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedTarget=='ZX')
                assert(rows[1].wantedFinal and s.wantedRoute.goals.ZX.ready==1)
            end
        """)

    def test_x_beats_s_offered_on_the_exact_same_pair(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('b','B')},{AS={{'A','B'}},ZX={{'A','B'}}},
                {ab={'AS','ZX'}},{'AS','ZX'})
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
        """)

    def test_two_s_unlocks_cannot_outvote_a_feasible_selected_x(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')},
                {AS={{'A','B'}},BS={{'C','D'}},ZX={{'A','C'}}},
                {ab={'AS'},cd={'BS'},ac={'ZX'}},{'AS','BS','ZX'})
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
            assert(table.concat(s.wanted,',')=='AS,BS,ZX','reordered user preferences')
            for _,id in ipairs({'AS','BS'}) do
                local d=s.wantedRoute.goals[id]
                assert(d.singleReserve and only(d.held))
            end
        """)

    def test_missing_or_unselected_x_does_not_displace_a_ready_s(self):
        self.vm.execute("""
            for _,wanted in ipairs({{'AS','ZX'},{'AS'}}) do
                local stock={mon('a','A'),mon('b','B')}
                if #wanted==1 then stock[3]=mon('c','C') end
                local s=race(stock,{AS={{'A','B'}},ZX={{'A','C'}}},
                    {ab={'AS'},ac={'ZX'}},wanted)
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='AS' and rows[1].wantedTarget=='AS')
            end
        """)

    def test_two_incomplete_routes_offer_their_only_common_parent_to_x(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('d','D')},
                {AS={{'A','B'}},ZX={{'A','C'}}},{},{'AS','ZX'})
            assert(#run(s)==0)
            local info=s.wantedRoute
            assert(only(info.held) and info.goals.ZX.held.a and info.goals.ZX.singleReserve)
            assert(not info.goals.AS.held.a)
        """)

    def test_complete_multibatch_x_keeps_its_future_parent_ahead_of_instant_s_and_cleanup(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')},
                {AS={{'A','C'}},ZX={{'F','C'}},F={{'A','B'}}},
                {ab={'F'},ac={'AS'},cd={'Extra'}},{'AS','ZX'})
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='F' and rows[1].wantedTarget=='ZX')
            local d=s.wantedRoute.goals.ZX
            assert(d.missing==0 and d.ready==1 and d.held.c and s.wantedRoute.held.c)
        """)

    def test_independent_s_alternative_is_not_discarded(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E')},
                {AS={{'A','B'},{'D','E'}},ZX={{'A','C'}}},
                {ab={'AS'},ac={'ZX'},de={'AS'}},{'AS','ZX'})
            local rows=run(s)
            assert(#rows==2 and count(rows,'species','ZX')==1 and count(rows,'species','AS')==1)
        """)

    def test_trainable_x_holds_the_shared_adult_but_waits_for_a_real_offer(self):
        self.vm.execute("""
            for _,lock in ipairs({false,true}) do
                local stock={mon('a','A'),mon('b','B'),mon('c','C',5,lock)}
                local s,raw=race(stock,{AS={{'A','B'}},ZX={{'A','C'}}},
                    {ab={'AS'},ac={'ZX'}},{'AS','ZX'})
                local rows=run(s)
                local d=s.wantedRoute.goals.ZX
                if lock then
                    assert(#rows==1 and rows[1].species=='AS' and not d.held.c)
                else
                    assert(#rows==0 and d.held.a and d.held.c and not d.singleReserve)
                    assert(d.manual and d.blockers.training and d.ready==0 and d.missing==0)
                    assert(raw.monsters[3].level==5)
                    raw.monsters[3].level=20
                    local filter=assert(P.prepare(raw,{maxPlus=3,wantedSpecies={'AS','ZX'}}))
                    local nextScan=assert(P.begin(raw,s.db,nil,s.children,s.readSkills,nil,filter))
                    rows=run(nextScan)
                    assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
                end
            end
        """)

    def test_registered_x_releases_its_route_even_if_the_player_no_longer_owns_it(self):
        self.vm.execute("""
            local before,raw=shared({'AS','ZX'})
            raw.saveKey='same-save'
            run(before)
            -- The species was unlocked outside the mod. No living X remains.
            raw.registered.ZX=true
            local filter=assert(P.prepare(raw,{maxPlus=3,wantedSpecies={'AS','ZX'}}))
            local after=assert(P.begin(raw,before.db,nil,before.children,before.readSkills,nil,filter))
            local rows=run(after)
            assert(#after.wanted==1 and after.wanted[1]=='AS' and not after.wantedRoute.goals.ZX)
            assert(#rows==1 and rows[1].species=='AS' and not next(after.wantedRoute.held))
            local done=tree(5,false)
            run(done)
            assert(next(done.wantedRoute.held))
            done.raw.registered.ZX=true
            local active=assert(P.prepare(done.raw,{maxPlus=3,wantedSpecies={'ZX'}}))
            local cleared=assert(P.begin(done.raw,done.db,nil,done.children,done.readSkills,nil,active))
            run(cleared)
            assert(#cleared.wanted==0 and not cleared.wantedRoute)
        """)

    def test_one_unlock_with_spare_parents_and_ordinary_offers(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')},
                {ZX={{'A','B'},{'C','D'}}},{ab={'ZX','Extra'},cd={'ZX','Extra'}},{'ZX'})
            local rows=run(s)
            assert(#rows==2 and count(rows,'wantedTarget','ZX')==1 and count(rows,'species','Extra')==1)
            assert(not next(s.wantedRoute.held))
        """)

    def test_incomplete_x_reserves_one_and_complete_x_reserves_each_concrete_input(self):
        self.vm.execute("""
            local partial=tree(5,true)
            assert(#run(partial)==0)
            local d=partial.wantedRoute.goals.ZX
            assert(d.missing>0 and d.singleReserve and only(d.held) and only(partial.wantedRoute.held))
            local complete=tree(5,false)
            assert(#run(complete)==0)
            local full=complete.wantedRoute.goals.ZX
            assert(full.missing==0 and not full.singleReserve)
            for _,id in ipairs({'a','b','c','d'}) do assert(full.held[id] and complete.wantedRoute.held[id]) end
            local trained=tree(20,false)
            local rows=run(trained)
            assert(#rows==2 and count(rows,'wantedTarget','ZX')==2 and not next(trained.wantedRoute.held))
        """)

    def test_smart_preview_seats_three_required_talents_on_x(self):
        self.vm.execute("""
            local minimum={L=1,M=1,N=1}
            local s=smart(minimum,false)
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and #rows[1].skills==3)
            verifyStock(s,rows,minimum)
            local checked=assert(P.subset(s,rows))
            assert(#checked==1 and checked[1].species=='ZX')
            verifyStock(s,checked,minimum)
        """)

    def test_native_inheritance_failure_pauses_the_complete_x_and_keeps_just_one_parent(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')}
            for i=2,#stock do stock[i].skills={{id='u',points=0},{id='v',points=0}} end
            local fixture=race(stock,{ZX={{'Left','Right'}}},{ab={'Left'},cd={'Right'}},
                {'ZX'},nil,{t=1})
            -- The only holder of t cannot pass it on in the game's preview.
            local function preview() return {slots=2,skills={{id='u',points=0},{id='v',points=0}}} end
            local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,preview,nil,fixture.input.parentContext))
            local rows=run(s)
            local d=s.wantedRoute.goals.ZX
            assert(d.missing==0 and d.manual and d.ready==0 and d.blockers.reserve)
            assert(d.singleReserve and only(d.held) and only(s.wantedRoute.held))
            for _,row in ipairs(rows) do
                assert(not row.wantedTarget and row.a~='a' and row.b~='a')
            end
        """)

    def test_four_grandparent_x_rebinds_a_rejected_carrier_before_yielding_to_s(self):
        self.vm.execute("""
            local ac,bd=G.carrier('A','C'),G.carrier('B','D')
            local rules={AS={{'A','B'}},ZX={{ac,bd}},[ac]={{'A','C'}},[bd]={{'B','D'}}}
            for _,spare in ipairs({true,false}) do
                local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')}
                if spare then stock[5]=mon('z','A') end
                local s=race(stock,rules,{ab={'AS'},ac={'foo'},bd={'bar'},cz={'foo'}},{'AS','ZX'})
                local g=s.db.wantedGraph
                g.carriers[ac]={'A','C'};g.carriers[bd]={'B','D'};g.rank[ac],g.rank[bd]=nil,nil
                local rejected
                function s.verifyRoute(row)
                    if row.species~='foo' then return true end
                    rejected=rejected or (row.a=='c' and row.b or row.a)
                    return row.a~=rejected and row.b~=rejected
                end
                local rows=run(s)
                assert(rejected and s.wantedRoute.attempts>=2)
                local d=s.wantedRoute.goals.ZX
                if spare then
                    assert(#rows==2 and count(rows,'wantedTarget','ZX')==2)
                    assert(d.ready==2 and d.missing==0 and s.wantedRoute.pedigreePins.c)
                    for _,row in ipairs(rows) do assert(row.a~=rejected and row.b~=rejected) end
                else
                    assert(#rows==1 and rows[1].species=='AS' and d.singleReserve and only(d.held))
                end
            end
        """)

    def test_one_inherited_copy_may_cover_a_floor_only_with_enough_live_stock(self):
        self.vm.execute("""
            local minimum={L=2,M=1}
            for _,spare in ipairs({true,false}) do
                local s=smart(minimum,true,nil,spare)
                local rows=run(s)
                assert(count(rows,'species','ZX')==(spare and 1 or 0))
                verifyStock(s,rows,minimum)
            end
        """)

    def test_missing_native_option_or_insufficient_slots_cannot_bypass_minimums(self):
        self.vm.execute("""
            for _,reason in ipairs({'missing','slots'}) do
                local minimum={L=1,M=1,N=1}
                local s=smart(minimum,false,reason)
                local rows=run(s)
                assert(count(rows,'species','ZX')==0)
                verifyStock(s,rows,minimum)
            end
        """)

    def test_x_does_not_take_party_standby_favorite_or_locked_parents(self):
        self.vm.execute("""
            for _,lock in ipairs({'party','reserve','favorite','locked'}) do
                local stub,raw=shared({'AS','ZX'})
                local m=raw.monsters[3]
                if lock~='locked' then m.protected,m[lock]=true,true end
                local filter=assert(P.prepare(raw,{maxPlus=3,wantedSpecies={'AS','ZX'},wantedIgnoreLimits=true}))
                if lock=='locked' then
                    filter.blocked={c=true}
                    filter.eligible={raw.monsters[1],raw.monsters[2]}
                end
                local scan=assert(P.begin(raw,stub.db,nil,stub.children,stub.readSkills,nil,filter))
                local rows=run(scan)
                assert(count(rows,'species','ZX')==0,lock)
                for _,row in ipairs(rows) do assert(row.a~='c' and row.b~='c',lock) end
            end
        """)
