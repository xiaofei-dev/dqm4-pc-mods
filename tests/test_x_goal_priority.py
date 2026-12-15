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
                return key and not next(t,key) and key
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
            function nativeTalents(scan)
                function scan.readSkills(a,b)
                    local seen,skills={},{}
                    for _,uid in ipairs({a,b}) do
                        for _,item in ipairs(scan.byId[uid].skills) do
                            if not seen[item.id] then
                                skills[#skills+1]={id=item.id,points=0}
                                seen[item.id]=true
                            end
                        end
                    end
                    return {slots=math.min(#skills,3),skills=skills}
                end
                return scan
            end
            function smart(minimum,copy,deny,extra,asS)
                local mons={carrier('a','A',{'L','M'}),carrier('b','B',{'Plain'}),
                    carrier('c','C',{copy and 'L' or 'N'})}
                if extra then
                    local m=carrier('q','Q',{'L'})
                    m.protected,m.favorite=true,true
                    mons[4]=m
                end
                local stub,raw=race(mons,{AS={{'A','B'}},ZX={{'A','C'}}},
                    {ab={'AS'},ac={'ZX'}},asS and {'ZX'} or {'AS','ZX'},nil,minimum)
                local db=stub.db
                if asS then
                    db.species.ZX.rank='S'
                    db.wantedGraph.rank.ZX=G.grade('S')
                end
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

    def test_each_subset_of_four_registrations_releases_exactly_its_own_exceptions(self):
        self.vm.execute("""
            local wanted,ranks,rules,offers,floors={},{},{},{},{}
            local stock={mon('e','E'),mon('f','F')}
            offers.ef={'Plain'}
            for i=1,4 do
                local x,a,b='X'..i,'A'..i,'B'..i
                wanted[i],ranks[x],rules[x],offers[a..b]=x,'X',{{a,b}},{x}
                for _,uid in ipairs({a,b}) do
                    stock[#stock+1]=carrier(uid,uid,{uid..'1',uid..'2'})
                    floors[uid..'1'],floors[uid..'2']=1,1
                end
            end
            local base,g,raw=source(stock,rules,offers,wanted,ranks,{Plain=true},nil,floors)
            for id,sp in pairs(base.db.species) do g.rank[id]=G.grade(sp.rank) end
            local saved={wantedSpecies=wanted,wantedIgnoreLimits=true,thresholds=floors}
            for mask=0,16 do
                local open=0
                for i,id in ipairs(wanted) do
                    raw.registered[id]=(mask & (1<<(i-1)))~=0 or nil
                    if not raw.registered[id] then open=open+1 end
                end
                local filter=assert(P.prepare(raw,saved))
                local s=nativeTalents(assert(P.begin(raw,base.db,nil,base.children,base.readSkills,nil,filter)))
                local rows=run(s)
                assert(#rows==open+1 and #s.wanted==open,mask)
                assert((s.wantedRoute~=nil)==(open>0) and filter.policy.wantedIgnoreLimits==(open>0))
                local seen={}
                for _,r in ipairs(assert(P.subset(s,rows))) do
                    if r.wantedTarget then
                        assert(r.wantedFinal and r.xReserveLoss and not raw.registered[r.species])
                        assert(filter.policy.treeLocks[r.species] and s.wantedRoute.treeLocksByUid[r.a])
                    else
                        assert(r.species=='Plain' and not r.xReserveLoss)
                    end
                    seen[r.species]=true
                end
                assert(seen.Plain)
                for _,id in ipairs(wanted) do
                    assert(seen[id]==filter.policy.xGoals[id] and seen[id]==filter.policy.treeLocks[id])
                    assert((not seen[id])==(raw.registered[id]==true))
                end
            end
            assert(#saved.wantedSpecies==4 and saved.wantedIgnoreLimits)
        """)

    def test_four_equal_targets_use_the_shared_parent_for_the_immediate_unlock(self):
        self.vm.execute("""
            local grades={A1='X',B1='X',C1='X',D1='X'}
            for _,wanted in ipairs({{'A1','B1','C1','D1'},{'C1','D1','B1','A1'}}) do
                local s=source({mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E')},
                    {A1={{'Step','D'}},Step={{'A','B'}},B1={{'A','C'}},C1={{'E','F'}},D1={{'E','G'}}},
                    {ab={'Step'},ac={'B1'}},wanted,grades)
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='B1' and rows[1].wantedFinal)
            end
        """)

    def test_blocked_s_lineages_do_not_restart_even_with_spare_adult_grandparents(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            local roster={carrier('a','A',{'L','M','N'}),carrier('b','D',{'P','Q','R'}),
                mon('c','C'),mon('d','D'),mon('e','A'),mon('f','B')}
            local s,g=source(roster,{Final={{ab,cd}},[ab]={{'A','B'}},[cd]={{'C','D'}}},
                {cd={'D'},ef={'A'},ab={'Final'}},{'Final'},{Final='S'},nil,
                {a={'A','B'},b={'D','C'}},{L=1,M=1,N=1,P=1,Q=1,R=1})
            g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
            g.rank[ab],g.rank[cd]=nil,nil
            local rows=run(s)
            local plan=s.wantedRoute.goals.Final
            assert(plan.finishedLineage and plan.remaining==1 and plan.missing==0)
            assert(plan.blockers.reserve and plan.blockedStep.requiredSlots==6)
            assert(plan.held.a==ab and plan.held.b==cd and not plan.singleReserve)
            assert(count(rows,'wantedTarget','Final')==0)
        """)

    def test_unique_lineage_cannot_be_spent_as_an_ordinary_copy_by_a_peer(self):
        self.vm.execute("""
            local ab,cd=G.carrier('A','B'),G.carrier('C','D')
            for _,spare in ipairs({false,true}) do
                local roster={mon('a','A'),mon('b','E')}
                if spare then roster[3]=mon('c','A') end
                local s,g=source(roster,{Final={{ab,cd}},Peer={{'A','E'}},[ab]={{'A','B'}},[cd]={{'C','D'}}},
                    {ab={'Peer'},bc={'Peer'}},{'Peer','Final'},{Final='X',Peer='X'},nil,{a={'A','B'}})
                g.carriers[ab],g.carriers[cd]={'A','B'},{'C','D'}
                g.rank[ab],g.rank[cd]=nil,nil
                local rows=run(s)
                assert(s.wantedRoute.held.a and s.wantedRoute.goals.Final.held.a==ab)
                assert(#rows==(spare and 1 or 0))
                if spare then assert(rows[1].species=='Peer' and rows[1].a~='a' and rows[1].b~='a') end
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

    def test_missing_x_claims_its_ingredient_only_while_selected(self):
        self.vm.execute("""
            for _,wanted in ipairs({{'AS','ZX'},{'AS'}}) do
                local stock={mon('a','A'),mon('b','B')}
                if #wanted==1 then stock[3]=mon('c','C') end
                local s=race(stock,{AS={{'A','B'}},ZX={{'A','C'}}},
                    {ab={'AS'},ac={'ZX'}},wanted)
                local rows=run(s)
                if #wanted==1 then
                    assert(#rows==1 and rows[1].species=='AS' and rows[1].wantedTarget=='AS')
                else
                    assert(#rows==0 and s.wantedRoute.goals.ZX.held.a and s.wantedRoute.treeLocksByUid.a)
                end
            end
        """)

    def test_two_incomplete_routes_offer_their_only_common_parent_to_x(self):
        self.vm.execute("""
            local s=race({mon('a','A'),mon('d','D')},
                {AS={{'A','B'}},ZX={{'A','C'}}},{},{'AS','ZX'})
            assert(#run(s)==0)
            local info=s.wantedRoute
            assert(only(info.held) and info.goals.ZX.held.a and info.goals.ZX.treeLocked)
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
                    assert(#rows==0 and d.held.a and not d.held.c and d.treeLocked)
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

    def test_incomplete_and_complete_x_reserve_each_concrete_input(self):
        self.vm.execute("""
            local partial=tree(5,true)
            assert(#run(partial)==0)
            local d=partial.wantedRoute.goals.ZX
            assert(d.missing>0 and d.treeLocked and not d.singleReserve)
            for _,id in ipairs({'a','b','c'}) do assert(d.held[id] and partial.wantedRoute.treeLocksByUid[id]) end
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

    def test_final_x_breaches_only_the_unavoidable_duplicate_copy(self):
        self.vm.execute("""
            for _,spare in ipairs({false,true}) do
                local s=smart({L=2,M=1},true,nil,spare)
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
                local r=rows[1]
                local kept={}
                for _,id in ipairs(r.skills) do kept[id]=true end
                assert(kept.L and kept.M)
                if spare then
                    assert(not r.xReserveLoss)
                else
                    assert(only(r.xReserveLoss)=='L' and r.xReserveLoss.L==1)
                end
                verifyStock(s,rows,{L=spare and 2 or 1,M=1})
            end
        """)

    def test_final_x_keeps_as_many_reserved_talents_as_native_preview_allows(self):
        self.vm.execute("""
            for _,reason in ipairs({'missing','slots'}) do
                local s=smart({L=1,M=1,N=1},false,reason)
                local rows=run(s)
                local r=assert(rows[1])
                assert(#rows==1 and r.species=='ZX' and r.wantedFinal)
                local missing=assert(only(r.xReserveLoss))
                assert(r.xReserveLoss[missing]==1 and (reason~='missing' or missing=='M'))
                local kept={}
                for _,id in ipairs(r.skills) do kept[id]=true end
                for _,id in ipairs({'L','M','N'}) do assert((id==missing)==(not kept[id])) end
            end
        """)

    def test_direct_x_prefers_the_equivalent_safe_pair(self):
        self.vm.execute("""
            for _,first in ipairs({true,false}) do
                local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'L','T'}),carrier('c','C',{'N'})}
                if not first then stock[2],stock[3]=stock[3],stock[2] end
                local s=nativeTalents(race(stock,{ZX={{'A','B'},{'A','C'}}},
                    {ab={'ZX'},ac={'ZX'}},{'ZX'},nil,{L=2,M=1,N=1}))
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
                assert(rows[1].a~='b' and rows[1].b~='b' and not rows[1].xReserveLoss)
                verifyStock(s,rows,{L=2,M=1,N=1})
            end
        """)

    def test_native_preview_prefers_a_safe_alternative_unseen_by_the_slot_estimate(self):
        self.vm.execute("""
            local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'Q','T'}),carrier('c','C',{'N'})}
            local minimum={L=1,M=1,N=1}
            local s=nativeTalents(race(stock,{ZX={{'A','B'},{'A','C'}}},
                {ab={'ZX'},ac={'ZX'}},{'ZX'},nil,minimum))
            -- Both pairs appear safe before the game's preview. AB omits M.
            local normal=s.readSkills
            function s.readSkills(a,b)
                if a=='b' or b=='b' then
                    return {slots=2,skills={{id='L',points=0},{id='Q',points=0}}}
                end
                return normal(a,b)
            end
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
            assert(rows[1].a~='b' and rows[1].b~='b' and not rows[1].xReserveLoss)
            verifyStock(s,rows,minimum)
        """)

    def test_native_preview_prefers_losing_one_copy_over_two_when_no_safe_pair_exists(self):
        self.vm.execute("""
            local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'Q','T'}),carrier('c','C',{'N'})}
            local s=race(stock,{ZX={{'A','B'},{'A','C'}}},
                {ab={'ZX'},ac={'ZX'}},{'ZX'},nil,{L=1,M=1,N=1})
            function s.readSkills(a,b)
                if a=='b' or b=='b' then
                    return {slots=2,skills={{id='Q',points=0},{id='T',points=0}}}
                end
                return {slots=2,skills={{id='L',points=0},{id='N',points=0}}}
            end
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
            assert(rows[1].a~='b' and rows[1].b~='b' and only(rows[1].xReserveLoss)=='M')
            verifyStock(s,rows,{L=1,N=1})
        """)

    def test_x_exception_is_once_per_goal_not_per_offer_or_per_recipe(self):
        self.vm.execute("""
            local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'N','P'}),
                carrier('c','C',{'Q','R'}),carrier('d','D',{'S','T'})}
            local minimum={L=1,M=1,N=1,P=1,Q=1,R=1,S=1,T=1}
            local s=nativeTalents(race(stock,{ZX={{'A','B'},{'C','D'}}},
                {ab={'Extra','ZX'},cd={'ZX','Extra'}},{'ZX'},nil,minimum))
            local rows=run(s)
            assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal)
            local id=assert(only(rows[1].xReserveLoss))
            assert(minimum[id]==1 and rows[1].xReserveLoss[id]==1)
            local selected=assert(P.subset(s,rows))
            assert(#selected==1 and selected[1].xReserveLoss[id]==1)
            local again=nativeTalents(race(stock,{ZX={{'A','B'},{'C','D'}}},
                {ab={'Extra','ZX'},cd={'ZX','Extra'}},{'ZX'},{ZX=true},minimum))
            assert(#run(again)==0)
        """)

    def test_reserve_breach_never_leaks_to_an_unselected_x_or_other_offspring(self):
        self.vm.execute("""
            for _,output in ipairs({'AS','OtherX','A'}) do
                local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'N','P'})}
                local s=nativeTalents(source(stock,{AS={{'A','B'}},ZX={{'A','B'}}},
                    {ab={output}},{'AS','ZX'},{AS='S',ZX='X',OtherX='X'},nil,nil,
                    {L=1,M=1,N=1,P=1}))
                assert(#run(s)==0,output)
            end
        """)

    def test_cached_x_breach_disappears_when_goal_is_removed_or_registered(self):
        self.vm.execute("""
            local minimum={L=1,M=1,N=1,P=1}
            local fixture=nativeTalents(race({carrier('a','A',{'L','M'}),carrier('b','B',{'N','P'})},
                {ZX={{'A','B'}}},{ab={'ZX'}},{'ZX'},nil,minimum))
            local cache={}
            local function scan(wanted,hit)
                local p=assert(P.prepare(fixture.raw,{maxPlus=3,wantedSpecies=wanted,thresholds=minimum}))
                local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,p))
                s.preparePreview=require('selection_scope').new
                assert(P.reuse(s,cache,'room')==hit)
                return run(s)
            end
            local first=scan({'ZX'},false)
            assert(#first==1 and first[1].xReserveLoss)
            local repeated=scan({'ZX'},true)
            assert(#repeated==1 and repeated[1].xReserveLoss)
            assert(#scan({},false)==0)
            fixture.raw.registered.ZX=true
            assert(#scan({'ZX'},false)==0)
        """)

    def test_reserve_exception_keeps_parent_level_and_numeric_filters_independent(self):
        self.vm.execute("""
            local fixture=nativeTalents(race({carrier('a','A',{'L','M'}),carrier('b','B',{'N','P'})},
                {ZX={{'A','B'}}},{ab={'ZX'}},{'ZX'}))
            local a=fixture.raw.monsters[1]
            local function scan(ignore)
                local p=assert(P.prepare(fixture.raw,{maxPlus=3,wantedSpecies={'ZX'},
                    thresholds={L=1,M=1,N=1,P=1},wantedIgnoreLimits=ignore}))
                return run(assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,p)))
            end
            a.plus=100
            assert(#scan(false)==0)
            local allowed=scan(true)
            assert(#allowed==1 and allowed[1].wantedFinal and allowed[1].xReserveLoss)
            a.level=1
            assert(#scan(true)==0)
        """)

    def test_intermediate_x_spends_a_last_copy_absent_from_the_native_options(self):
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
            assert(d.missing==0 and not d.manual and d.ready==2 and #rows==2)
            local reviewed=assert(P.subset(s,rows))
            assert(#reviewed==2)
            for _,row in ipairs(reviewed) do
                assert(row.xRouteGoal=='ZX' and not row.wantedFinal)
                if row.species=='Left' then assert(row.xReserveLoss.t==1) end
            end
        """)

    def test_four_grandparent_x_retries_a_rejected_carrier_and_advances_the_other(self):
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
                    assert(#rows==1 and rows[1].species=='bar' and rows[1].xRouteGoal=='ZX')
                    assert(d.ready==1 and d.treeLocked and d.held.a and d.held.c)
                    assert(#assert(P.subset(s,rows))==1)
                    for _,bad in ipairs({{a='a',b='c',species='foo'},{a='b',b='d',species='bar'}}) do
                        assert(#assert(P.subset(s,{bad}))==0 and not P.firstOnly(s,bad))
                    end
                end
            end
        """)

    def test_two_registered_carriers_for_nested_four_way_and_cap_checks(self):
        self.vm.execute("""
            local ac,bd=G.carrier('A','C'),G.carrier('B','D')
            for _,sibling in ipairs({'available','missing','training'}) do
                local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'P','Q'}),
                     carrier('c','C',{'N','O'}),carrier('d','D',{'R','S'})}
                if sibling~='missing' then stock[5]=mon('e','E',sibling=='training' and 1 or 20) end
                local rules={ZX={{'Mid','E'}},Mid={{ac,bd}},[ac]={{'A','C'}},[bd]={{'B','D'}}}
                local fixture=race(stock,rules,{ac={'same'},bd={'same'},ab={'other'}},
                    {'ZX'},{same=true},{L=1,M=1,N=1,O=1,P=1,Q=1,R=1,S=1})
                local g=fixture.db.wantedGraph
                g.carriers[ac],g.carriers[bd]={'A','C'},{'B','D'}
                g.rank[ac],g.rank[bd]=nil,nil
                local s=nativeTalents(assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,
                    fixture.readSkills,nil,fixture.input.parentContext)))
                local rows=run(s)
                assert(#rows==2,sibling..' '..#rows)
                local d=s.wantedRoute.goals.ZX
                assert(d.ready==2 and (sibling~='missing' or d.missing>0))
                local seen={}
                for _,row in ipairs(rows) do
                    assert(row.wantedTarget=='ZX' and row.xRouteGoal=='ZX' and row.species=='same')
                    assert(not row.wantedFinal and only(row.xReserveLoss))
                    assert(not seen[row.a] and not seen[row.b])
                    seen[row.a],seen[row.b]=true,true
                end
                assert(#assert(P.subset(s,rows))==2)
                local r=rows[1]
                local forged={a=r.a,b=r.b,species='other',wantedTarget='ZX',xRouteGoal='ZX',wantedFinal=false}
                assert(#assert(P.subset(s,{forged}))==0)
                assert(#assert(P.subset(s,{rows[2]}))==1)
            end
        """)

    def test_large_roster_relaxes_only_the_checked_intermediate_pair(self):
        self.vm.execute("""
            local stock={carrier('a','A',{'L','M'}),carrier('b','B',{'N','O'}),mon('c','C'),
                carrier('d','D',{'P','Q'}),carrier('e','E',{'R','S'})}
            for i=1,240 do stock[#stock+1]=mon('f'..i,'F') end
            local fixture,raw=race(stock,{ZX={{'Left','C'}},Left={{'A','B'}}},
                {ab={'Left','Other'},de={'Other'}},{'ZX'},nil,{L=1,M=1,N=1,O=1,P=1,Q=1,R=1,S=1})
            local db=fixture.db
            db.evolutions,db.recipeGroups,db.maxPoints={},{},{}
            for _,id in ipairs({'L','M','N','O','P','Q','R','S','t','u'}) do
                db.skills[id],db.maxPoints[id]={name=id},100
            end
            for _,entry in pairs(db.species) do entry.innate='t' end
            local idx=assert(require('upgrade_plan').new(db))
            local s=nativeTalents(assert(P.begin(raw,db,idx,fixture.children,fixture.readSkills,nil,
                fixture.input.parentContext)))
            local rows=run(s)
            assert(s.input.sparseCleanup and #rows==1 and rows[1].species=='Left')
            local verified=assert(P.subset(s,rows))
            assert(#verified==1 and verified[1].xRouteGoal=='ZX' and only(verified[1].xReserveLoss))
        """)

    def test_intermediate_x_respects_ownership_and_does_not_approve_other_species(self):
        self.vm.execute("""
            for _,case in ipairs({'ready','team','level','locked','registered','other'}) do
                local a=carrier('a','A',{'L','M'})
                if case=='team' then a.party,a.protected=true,true end
                if case=='level' then a.level=1 end
                local fixture=race({a,carrier('b','B',{'N','O'}),mon('c','C')},
                    {ZX={{'Left','C'}},Left={{'A','B'}}},
                    {ab=case=='other' and {'Other'} or {'Other','Left'}},{'ZX'},
                    {ZX=case=='registered'},{L=1,M=1,N=1,O=1})
                if case=='locked' then fixture.input.parentContext.blocked={a=true} end
                local s=nativeTalents(assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,
                    fixture.readSkills,nil,fixture.input.parentContext)))
                local rows=run(s)
                if case=='ready' then
                    assert(#rows==1 and rows[1].species=='Left' and rows[1].xRouteGoal=='ZX')
                    assert(only(rows[1].xReserveLoss))
                else
                    for _,r in ipairs(rows) do assert(not r.xRouteGoal and not r.xReserveLoss,case) end
                end
            end
        """)

    def test_s_needs_an_inherited_copy_and_enough_live_stock_to_cover_a_floor(self):
        self.vm.execute("""
            local minimum={L=2,M=1}
            for _,spare in ipairs({true,false}) do
                local s=smart(minimum,true,nil,spare,true)
                local rows=run(s)
                assert(count(rows,'species','ZX')==(spare and 1 or 0))
                verifyStock(s,rows,minimum)
            end
        """)

    def test_s_missing_native_option_or_insufficient_slots_cannot_bypass_minimums(self):
        self.vm.execute("""
            for _,reason in ipairs({'missing','slots'}) do
                local minimum={L=1,M=1,N=1}
                local s=smart(minimum,false,reason,nil,true)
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
