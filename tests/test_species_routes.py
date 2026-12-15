"""Multigeneration, one-sample species routing against the shipped Lua planner."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from lupa.lua54 import LuaRuntime


from mod_paths import SYNTH_SCRIPTS as SCRIPTS


class SpeciesRouteTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            R=require('species_routes'); G=require('species_route_graph'); P=require('pair_search')
            function mon(id,k,level,locked)
                return {id=id,kind=k,nickname='',level=level or 20,plus=0,unspent=0,favorite=locked,
                    protected=locked==true,skills={{id='t',points=0},{id='u',points=0}}}
            end
            function source(monsters,rules,offers,wanted,ranks,registered,ancestry,thresholds,coopRare)
                local g={rules=rules,carriers={},rank={},outputs={}}
                local db={species={},skills={},wantedGraph=g}
                for out,rs in pairs(rules) do
                    g.outputs[#g.outputs+1]=out
                    for _,r in ipairs(rs) do for _,id in ipairs(r) do g.rank[id]=1 end end
                    g.rank[out]=1
                end
                table.sort(g.outputs)
                for _,m in ipairs(monsters) do g.rank[m.kind]=1 end
                for _,c in pairs(offers) do for _,id in ipairs(c) do g.rank[id]=1 end end
                for _,id in ipairs(wanted) do g.rank[id]=8 end
                for id in pairs(g.rank) do db.species[id]={name=id,rank=(ranks or {})[id] or ('GFEDCBASX'):sub(g.rank[id],g.rank[id])} end
                -- The artificial graph provides the route, but goals still
                -- need distinct, valid species identities in the catalogue.
                local ids={35,36,37,38,39,120,314,430}
                for i,id in ipairs(wanted) do db.species[id].catalogId=require('species_recipes').species[ids[i]][1] end
                local raw={monsters=monsters,registered=registered or {},pedigree=ancestry or {}}
                for _,m in ipairs(monsters) do raw.registered[m.kind]=true end
                local filter=assert(P.prepare(raw,{maxPlus=3,wantedSpecies=wanted,thresholds=thresholds,coopRare=coopRare}))
                local scan=assert(P.begin(raw,db,nil,function(a,b)
                    return offers[a..b] or offers[b..a] or {}
                end,function() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end,nil,filter))
                return scan,g,raw
            end
            function run(s)
                local n=0
                while n<1000 do
                    local done,result=P.step(s,100,0.10)
                    assert(done~=nil,tostring(result))
                    if done then
                        local route=s.wantedRoute
                        if route then
                            local seen={}
                            for target,plan in pairs(route.goals) do
                                if not s.onlyPairs and not s.resume and plan.missing>0 then
                                    local first=next(plan.held)
                                    if s.input.parentContext.policy.treeLocks[target] then
                                        assert(plan.treeLocked and not plan.singleReserve,target)
                                    else
                                        assert(plan.singleReserve and (not first or not next(plan.held,first)),target)
                                    end
                                end
                                for uid,slot in pairs(plan.held) do
                                    assert(route.held[uid] and not seen[uid] and type(slot)=='string',
                                        'incorrect route reserve: '..target..'/'..uid)
                                    seen[uid]=target
                                end
                            end
                            for uid in pairs(route.held) do assert(seen[uid],'unattributed route reserve: '..uid) end
                        end
                        return result
                    end
                    n=n+1
                end
                error('scan stalled')
            end
            function count(rs,field,value)
                local n=0;for _,r in ipairs(rs) do if r[field]==value then n=n+1 end end;return n
            end
            function checkDiscoveries(scan,offers,pairCount,expected)
                local rows=run(scan)
                assert(#rows==pairCount,('expected %d pairs, got %d'):format(pairCount,#rows))
                local used,found,n={},{},0
                for _,row in ipairs(rows) do
                    local a,b=row.a,row.b
                    assert(a~=b and not used[a] and not used[b],'reused parent')
                    used[a],used[b]=true,true
                    local choices=offers[a..b] or offers[b..a]
                    assert(choices and choices[1]==row.species,'invalid offspring for '..a..' + '..b)
                    if not scan.raw.registered[row.species] and not found[row.species] then
                        found[row.species]=true
                        n=n+1
                    end
                end
                for _,id in ipairs(expected) do assert(found[id],'missed discovery '..id) end
                assert(n==#expected)
                return rows
            end
            function checkPool(size,edges,expected,tail)
                local monsters,offers={},{}
                for i=1,size do monsters[i]=mon(('%03d'):format(i),'P'..i) end
                for _,edge in ipairs(edges) do
                    offers[('%03d%03d'):format(edge[1],edge[2])]={edge[3]}
                end
                for i=tail or size,size-1 do offers[('%03d%03d'):format(i,i+1)]={'Old'} end
                local scan=source(monsters,{},offers,{},nil,{Old=true})
                checkDiscoveries(scan,offers,size//2,expected)
            end
            function checkSpareParent(size)
                -- 14 B, 28 D, 56 C, 79 A leave 3 free. A second B loses a discovery.
                checkPool(size,{{1,4,'B'},{2,8,'D'},{2,9,'C'},{3,6,'B'},
                    {4,6,'B'},{5,6,'C'},{5,7,'A'},{7,9,'A'}},{'A','B','C','D'},9)
            end
            function explanation(s,id,selected,rows)
                local vm=require('wanted_view').model(s.raw,s.db,
                    {wantedEnabled=true,wantedSpecies=selected and {id} or {}},s.wantedRoute,rows)
                assert(vm.detail and vm.detailTitle)
                for _,row in ipairs(vm.rows) do
                    if row.id==id then
                        vm.ensureDetails(row)
                        local lines={}
                        for _,section in ipairs(row.sections) do
                            lines[#lines+1]=section.label
                            lines[#lines+1]=section.text
                        end
                        return table.concat(lines,string.char(10))
                    end
                end
                error('missing goal '..id)
            end
        """)

    def test_equivalent_goal_parents_leave_room_for_an_extra_discovery(self):
        self.vm.execute("""
            local monsters={mon('1','P'),mon('2','Q'),mon('3','U'),mon('4','R'),mon('5','S'),mon('6','T')}
            local rules={X={{'P','Q'},{'P','U'}},Y={{'S','T'}}}
            -- Choosing 13 for X frees 24 for New without losing Y or a pair.
            local offers={['12']={'X'},['13']={'X'},['24']={'New'},['34']={'Old'},['56']={'Y'}}
            local scan=source(monsters,rules,offers,{'X','Y'},nil,{Old=true})
            local rows=checkDiscoveries(scan,offers,3,{'X','Y','New'})
            assert(count(rows,'wantedFinal',true)==2)
            assert(count(rows,'wantedTarget','X')==1 and count(rows,'wantedTarget','Y')==1)
            assert(scan.discovery.planned==3 and scan.discovery.offered==3 and scan.discovery.added==1)
        """)

    def test_four_entries_can_reassign_shared_parents_across_generations(self):
        self.vm.execute("""
            local function check(kinds,rules)
                local stock={}
                for index,kind in ipairs(kinds) do stock[index]=mon(('%03d'):format(index),kind) end
                local offers={}
                for i,a in ipairs(stock) do
                    for j=i+1,#stock do
                        local b=stock[j]
                        for out,recipes in pairs(rules) do
                            for _,r in ipairs(recipes) do
                                if (a.kind==r[1] and b.kind==r[2]) or (a.kind==r[2] and b.kind==r[1]) then
                                    local key=a.id..b.id
                                    offers[key]=offers[key] or {}
                                    table.insert(offers[key],out)
                                end
                            end
                        end
                    end
                end
                local goals={'TargetA','TargetB','TargetC','TargetD'}
                local scan=source(stock,rules,offers,goals)
                scan.input.parentContext.policy.wantedIgnoreLimits=true
                local rows=run(scan)
                assert(#rows==3)
                for _,goal in ipairs(goals) do
                    assert(scan.wantedRoute.goals[goal].missing==0 and not scan.wantedRoute.goals[goal].manual)
                end
            end
            -- D is the only way to make MidA while keeping G for TargetB.
            check({'A','B','C','D','E','F','G','A','B','F'},{
                MidA={{'A','D'},{'A','G'}},MidB={{'E','G'}},MidC={{'B','F'},{'D','F'}},
                TargetA={{'A','MidC'},{'C','MidC'},{'F','MidA'}},
                TargetB={{'A','MidA'},{'G','MidB'},{'G','MidC'},{'G','TargetA'}},
                TargetC={{'B','MidB'},{'MidA','MidC'}},TargetD={{'C','MidC'},{'E','TargetC'}}
            })
            -- TargetB must feed TargetC; using B to make MidB loses that option.
            check({'A','B','C','D','E','F','G','G','C','F'},{
                MidA={{'B','E'}},MidB={{'B','G'},{'C','D'},{'C','E'}},MidC={{'C','G'},{'E','F'},{'F','G'}},
                TargetA={{'F','MidB'},{'G','MidC'},{'MidA','MidB'}},TargetB={{'A','MidB'},{'MidA','MidB'}},
                TargetC={{'D','MidB'},{'E','MidC'},{'MidA','MidC'},{'B','TargetB'}},
                TargetD={{'C','MidC'},{'F','MidA'},{'F','MidC'}}
            })
        """)

    def test_discovery_keeps_the_projected_enhancement_of_future_parents(self):
        self.vm.execute("""
            local function check(rank,targets,expectedMate)
                local stock={mon('1','P'),mon('2','Q'),mon('3','U'),mon('4','R'),mon('5','End')}
                stock[3].plus=3
                local rules={X={{'Mid','End'}},Mid={{'P','Q'},{'P','U'}}}
                local offers={['12']={'Mid'},['13']={'Mid'},['24']={'New'},['34']={'Old'}}
                local s,g=source(stock,rules,offers,targets,nil,{Old=true})
                g.rank.Mid=rank
                local rows=run(s)
                assert(#rows==2 and not s.wantedRoute.goals.X.manual and s.wantedRoute.held['5'])
                local mid=rows[1].species=='Mid' and rows[1] or rows[2]
                assert(mid.a=='1' and mid.b==expectedMate and mid.species=='Mid')
                assert(s.discovery.added==(expectedMate=='3' and 1 or 0))
                if #targets==2 then assert(s.wantedRoute.goals.X.shared.Mid) end
            end
            for _,targets in ipairs({{'X'},{'X','Mid'}}) do
                -- The alternate parents make Mid +6 instead of +3, above the +3 parent cap.
                check(5,targets,'2')
                -- A G-rank Mid caps both births at +3. The extra discovery is safe here.
                check(1,targets,'3')
            end
        """)

    def test_discovery_cannot_bypass_route_holds_or_failed_native_preview(self):
        self.vm.execute("""
            local monsters={mon('1','P'),mon('2','Q'),mon('3','U'),mon('4','R')}
            local offers={['12']={'Old'},['13']={'New'}}
            local scan=source(monsters,{},offers,{},nil,{Old=true})
            run(scan)
            local exchange=require('pair_exchange')
            local rows={{a='1',b='2',species='Old',rank=1,skills={'t'},skillPoints={0}}}
            local function reject() error('protected parent reached review') end
            for _,route in ipairs({{held={['3']=true}},{pedigreePins={['1']=true,['2']=true}},
                    {rows={{a='3',b='4',species='X',wantedTarget='X'}}}}) do
                scan.wantedRoute=route
                assert(exchange.discover(scan,rows,reject)==rows)
            end
            scan.wantedRoute=nil
            scan.input.priorities={'rank','discovery','talents','diversity','enhancement'}
            assert(exchange.discover(scan,rows,reject)==rows)
            scan.input.priorities=require('synthesis_priorities').normalize()
            scan.input.pulse=function() end
            local original=scan.inherited['1']
            local result,d=exchange.discover(scan,rows,function(s,plan)
                assert(plan[1].species=='New')
                s.inherited['1']={corrupt=1}
                return nil,'native preview failed'
            end)
            assert(result==rows and d.added==0 and d.reviews==1 and scan.inherited['1']==original)
            local result,d=exchange.discover(scan,rows,function(s,plan)
                plan[1].skills={'t'}
                plan[1].skillPoints={-1}
                return plan
            end)
            assert(result==rows and d.added==0 and d.reviews==1)
        """)

    def test_reassign_spare_parent_for_four_distinct_discoveries(self):
        self.vm.execute("checkSpareParent(9)")

    def test_reassign_spare_parent_in_large_connected_pool(self):
        # Attach a chain of 64 more parents offering only registered offspring.
        self.vm.execute("checkSpareParent(73)")

    def test_reassign_full_matching_without_losing_a_pair(self):
        self.vm.execute("""
            -- 12 C, 3+10 Old, 48 E, 56 D, 79 A use all parents and discover four species.
            checkPool(10,{{1,2,'C'},{1,6,'E'},{1,7,'D'},{2,9,'A'},{3,5,'D'},{3,10,'Old'},
                {4,5,'C'},{4,8,'E'},{5,6,'D'},{6,8,'Old'},{7,9,'A'},{7,10,'E'}},{'A','C','D','E'})
        """)

    def test_requirements_follow_the_selected_branch_and_edited_preview(self):
        self.vm.execute("""
            local rules={X={{'A','C'},{'AB','CD'}}, AB={{'P','Q'}}, CD={{'L','D'}}}
            local s=source({mon('1','P'),mon('2','Q'),mon('3','L')},rules,{['12']={'AB'}},{'X'})
            local rows=run(s)
            local plan=s.wantedRoute.goals.X
            assert(plan.missing==1 and plan.needs.D==1 and plan.remaining==3)
            local text=explanation(s,'X',true,rows)
            assert(plan.manual and plan.blockers.missing and plan.blockedStep.b=='D' and plan.ready==0)
            assert(text:find('This route needs D × 1',1,true) and not text:find('Breed this batch',1,true),text)
            assert(not text:find('A  (Owned') and not text:find('Pairs ready'))
            local excluded=explanation(s,'X',true,{})
            assert(not excluded:find('Breed this batch') and excluded:find('This route needs D × 1',1,true),excluded)
            s=source({mon('1','A'),mon('2','C')},rules,{['12']={'X'}},{'X'})
            rows=run(s)
            assert(explanation(s,'X',true,rows):find('Can unlock this batch'))
            assert(not explanation(s,'X',true,{}):find('Can unlock this batch'))
            assert(not explanation(s,'X',false,rows):find('Can unlock this batch'))
        """)

    def test_repeated_missing_ingredients_protection_training_and_rejected_offers(self):
        self.vm.execute("""
            local s=source({mon('1','A',20,true),mon('2','B')},{T={{'A','A'}}},{},{'T'})
            run(s)
            local p=s.wantedRoute.goals.T
            assert(p.needs.A==2 and p.unavailable.A==1)
            local text=explanation(s,'T',true)
            assert(text:find('Protected monsters',1,true) and p.blockers.protected,text)
            s=source({mon('1','A',1),mon('2','B')},{T={{'A','B'}}},{},{'T'})
            run(s)
            text=explanation(s,'T',true)
            assert(s.wantedRoute.goals.T.training.A==1 and s.wantedRoute.goals.T.blockers.training,text)
            assert(not text:find('Eligible monsters missing'))
            s=source({mon('1','A'),mon('2','B')},{T={{'A','B'}}},{},{'T'})
            run(s)
            text=explanation(s,'T',true)
            assert(s.wantedRoute.goals.T.blockers.native and text:find('Pair failed the in-game check',1,true)
                and text:find('Try different parents and rescan.',1,true),text)
            assert(not text:find('Eligible monsters missing') and not s.wantedRoute.goals.T.needs.T)
        """)

    def test_enhancement_training_details_distinguish_live_copies_and_future_parents(self):
        self.vm.execute("""
            local locale=require('synth_locale')
            local view=require('wanted_view')
            local status=require('rare_route_status')
            local s=source({mon('low','A',20),mon('ready','A',60)},
                {T={{'A','A'}}},{},{'T'})
            local goal={held={low='T',ready='T'},manual=true,blockers={training=true},
                minLevel=10,remaining=1,ready=0,missing=0,needs={},training={},
                gateTraining={A=45},gateTrainingById={low=45},
                branches={{out='T',a='A',b='A',gateKind='A',gateLevel=45}}}
            s.wantedRoute={held={low=true,ready=true},goals={T=goal},rows={}}
            local prefs={wantedEnabled=true,wantedSpecies={'T'}}
            local labels={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local label=status.gateLabel()
                assert(not labels[label],code); labels[label]=true
                local train=locale.t('需练到 %d 级','Train to level %d'):format(45)
                local detail=explanation(s,'T',true)
                assert(detail:find(label,1,true) and detail:find('A · '..train,1,true),detail)
                local message=status.message(s.db,goal,prefs,true)
                assert(message:find(train,1,true) and not message:find('(10)',1,true),message)
                local rows=view.reserves(s.raw,s.db,prefs,s.wantedRoute).rows
                assert(#rows==2 and rows[1].id=='low' and rows[2].id=='ready')
                assert(rows[1].sections[4].label==label and rows[1].sections[4].text=='20 / 45')
                assert(not rows[2].sections[4],code)
            end
            goal.gateTrainingById=nil
            local rows=view.reserves(s.raw,s.db,prefs,s.wantedRoute).rows
            assert(not rows[1].sections[4] and not rows[2].sections[4])
            assert(explanation(s,'T',true):find(status.gateLabel(),1,true))
        """)

    def test_each_real_goal_shows_its_recipe_even_without_an_active_search(self):
        self.vm.execute("""
            local db={species={}}
            local data=require('species_recipes')
            local names=require('local_names')
            for _,v in pairs(data.species) do db.species[v[1]]={name=names.species[v[1]],rank=v[3]} end
            local raw={registered={},monsters={mon('1','サージタウス')}}
            local settings={wantedEnabled=true,wantedSpecies={'ゾーマ','ケイローン'}}
            local view=require('wanted_view')
            local model=view.model(raw,db,settings)
            assert(#model.rows==580)
            for _,row in ipairs(model.rows) do
                local auto=row.id=='ケイローン' or row.id=='ゾーマ'
                if not auto and not row.advisory then assert(not row.sections,row.label) end
                model.ensureDetails(row)
                if row.advisory then
                    assert(#row.actions==0 and row.sections[1].text and not model.planTree(row),row.label)
                else
                    assert(#row.sections==(auto and 3 or 2) and not row.sections[2].text:find('%z'),row.label)
                end
                if auto then assert(row.sections[3].mark=='lock' and row.treeLocked) end
                if row.id=='ゾーマ' then
                    assert(row.sections[2].label=='Four-grandparent recipe')
                    for _,i in ipairs({523,481,463,585}) do
                        assert(row.sections[2].text:find(db.species[data.species[i][1]].name,1,true))
                    end
                elseif row.id=='ケイローン' then
                    assert(row.sections[2].text:find('半人马机器  (Owned 1)',1,true))
                end
            end
            settings.wantedEnabled=false
            model=view.model(raw,db,settings)
            assert(not model.rows and not model.detail and not model.detailTitle)
        """)

    def test_deep_catalog_search_cannot_hide_a_ready_grandparent_pair_or_name_the_target_as_missing(self):
        self.vm.execute("""
            local db={species={},skills={}}
            local data=require('species_recipes')
            local names=require('local_names')
            local function kind(i) return data.species[i][1] end
            for _,v in pairs(data.species) do db.species[v[1]]={name=names.species[v[1]],rank=v[3]} end
            local raw={registered={},monsters={},pedigree={}}
            for i,v in ipairs({523,481,463,217}) do
                raw.monsters[i]=mon(tostring(i),kind(v))
                raw.registered[kind(v)]=true
            end
            local wanted={kind(384),kind(576),kind(380)}
            local scan={raw=raw,db=db,eligible=raw.monsters,input={parentContext=assert(P.prepare(raw,{maxPlus=100}))}}
            local rows={{a='1',b='2',children={{species=kind(3),rank=1}}}}
            local plan=R.select(scan,rows,wanted)
            scan.wantedRoute=plan
            local goal=plan.goals[kind(384)]
            assert(goal.missing==1 and goal.needs[kind(585)]==1 and not goal.unresolved)
            assert(plan.held['3'] and plan.held['1'] and plan.held['2'] and #plan.rows==0 and goal.manual)
            assert(plan.goals[kind(380)].missing==4 and plan.goals[kind(576)].missing==1)
            local text=explanation(scan,kind(384),true)
            local status=require('rare_route_status').message(db,goal)
            assert(status:find(db.species[kind(585)].name..' × 1',1,true) and goal.blockers.missing,status)
            for _,i in ipairs({485,146,98,131}) do
                assert(text:find('Scout '..db.species[kind(i)].name..' × 1',1,true),text)
            end
            -- The two Undead slots no longer force a specific B-rank
            -- species for both. Only one of them needs the rank.
            assert(text:find('Scout Rank B or higher · Undead family × 1',1,true),text)
            assert(text:find('Scout Undead family × 1',1,true),text)
            assert(text:find('Scout Demon family × 1',1,true),text)
            assert(not text:find('Scout '..db.species[kind(482)].name,1,true),text)
            assert(not text:find('Scout '..db.species[kind(384)].name,1,true),text)
            assert(not text:find('Eligible monsters missing: 1'..string.char(10)..'索玛',1,true))
        """)

    def test_route_rechecks_competing_parents_beyond_the_cached_offer_prefix(self):
        self.vm.execute("""
            -- The first 70 offers for A all spend the only possible source
            -- of B. A complete solution exists late in the native results.
            local monsters,offers={},{}
            for i=1,74 do monsters[i]=mon(('%02d'):format(i),'P'..i) end
            for i=2,71 do offers[('01%02d'):format(i)]={'A'} end
            offers['7273']={'A'}
            offers['0174']={'B'}
            local scan=source(monsters,{T={{'A','B'}}},offers,{'T'})
            local rows=checkDiscoveries(scan,offers,2,{'A','B'})
            local goal=scan.wantedRoute.goals.T
            assert(goal.missing==0 and goal.remaining==3 and goal.ready==2)
            assert(count(rows,'wantedTarget','T')==2)
            assert(scan.wantedRoute.steps.A==1 and scan.wantedRoute.steps.B==1)
            monsters[75]=mon('75','Later',1)
            local nested=source(monsters,{T={{'Mid','B'}},Mid={{'A','Later'}}},offers,{'T'})
            rows=run(nested)
            local p=nested.wantedRoute.goals.T
            assert(p.missing==0 and p.remaining==4 and p.ready==0 and nested.wantedRoute.held['75'])
            assert(p.manual and p.blockers.training and #nested.wantedRoute.rows==0 and p.branches[#p.branches].out=='T')
        """)

    def test_deep_siblings_swap_leaf_pairs_for_two_disjoint_native_offers(self):
        self.vm.execute("""
            -- 12 takes one parent from each possible c. Conversely 13
            -- takes one from each a. Only 34 and 25 work together.
            local monsters={mon('1','P'),mon('2','Q'),mon('3','R'),mon('4','S'),mon('5','U'),
                mon('7','b',1),mon('8','d',1)}
            local rules={T={{'A','B'}},A={{'a','b'}},B={{'c','d'}}}
            local offers={['12']={'a'},['34']={'a'},['13']={'c'},['25']={'c'}}
            local scan=source(monsters,rules,offers,{'T'})
            local rows=run(scan)
            local goal=scan.wantedRoute.goals.T
            assert(goal.missing==0 and goal.remaining==5 and goal.ready==0 and goal.blockers.training)
            assert(#rows==0 and scan.wantedRoute.held['3'] and scan.wantedRoute.held['4'])
            assert(scan.wantedRoute.held['7'] and scan.wantedRoute.held['8'])
            assert(goal.training.b==1 and goal.training.d==1)
        """)

    def test_route_retries_when_the_selected_pair_cannot_return_a_reserved_tree(self):
        self.vm.execute("""
            local monsters={mon('1','P'),mon('2','Q'),mon('3','R'),mon('4','S')}
            for i=2,4 do monsters[i].skills={{id='u',points=0},{id='v',points=0}} end
            local rules={X={{'P','Q'},{'R','S'}}}
            local offers={['12']={'X'},['34']={'X','A'}}
            -- Pair 12 looks attractive until the native preview reports
            -- that its child cannot inherit the only remaining t.
            local fixture=source(monsters,rules,offers,{'X'},nil,nil,nil,{t=1})
            local function preview()
                return {slots=2,skills={{id='u',points=0},{id='v',points=0}}}
            end
            local scan=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,preview,nil,fixture.input.parentContext))
            local rows=run(scan)
            assert(#rows==1 and rows[1].species=='X' and rows[1].wantedTarget=='X' and rows[1].wantedFinal)
            local a,b=rows[1].a,rows[1].b
            assert((a=='3' and b=='4') or (a=='4' and b=='3'))
            assert(scan.wantedRoute.goals.X.ready==1 and scan.wantedRoute.steps.X==1)
            assert(require('batch').prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
        """)

    def test_numeric_exception_cannot_leak_to_another_goal_or_cleanup(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E'),mon('f','F')}
            stock[1].plus,stock[1].unspent=100,300
            stock[5].plus=100
            local native={ab={'X'},cd={'Y'},ef={'New'},bf={'Cleanup'}}
            local fixture=source(stock,{X={{'A','B'}},Y={{'C','D'}}},native,{'X','Y'})
            local function scan(override)
                local policy={wantedSpecies={'X','Y'},wantedIgnoreLimits=override,maxPlus=50,maxPointGap=100}
                local filter=assert(P.prepare(fixture.raw,policy))
                local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,filter))
                local rows=run(s)
                return rows,s.wantedRoute
            end
            local rows,plan=scan(false)
            assert(#rows==1 and rows[1].species=='Y',#rows)
            local x=plan.goals.X
            assert(x.manual and x.blockers.maxed and x.blockers.gap and x.blockedStep.out=='X')
            assert(plan.held.a and plan.held.b)
            rows,plan=scan(true)
            assert(#rows==2 and not plan.goals.X.manual and count(rows,'wantedTarget','X')==1)
            assert(count(rows,'species','New')==0 and count(rows,'species','Y')==1)
            native.df={'X'}
            rows,plan=scan(false)
            assert(not plan.goals.X.manual or not plan.goals.Y.manual)
            for _,row in ipairs(rows) do assert(row.a~='a' and row.b~='a') end
            fixture.raw.registered.X=true
            rows,plan=scan(false)
            assert(not plan.goals.X and not plan.held.a and not plan.held.b)
        """)

    def test_blocked_deep_sibling_freezes_target_but_legal_alternative_resumes(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E'),mon('f','F')}
            stock[3].unspent=300
            local native={ab={'Left'},cd={'Right'},ae={'Cleanup'},bf={'Cleanup'}}
            local rules={X={{'Left','Right'}},Left={{'A','B'}},Right={{'C','D'},{'E','F'}}}
            local fixture=source(stock,rules,native,{'X'})
            local function scan()
                local filter=assert(P.prepare(fixture.raw,{wantedSpecies={'X'},maxPlus=50,maxPointGap=100}))
                local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,filter))
                local rows=run(s)
                return rows,s.wantedRoute
            end
            local rows,plan=scan()
            assert(#rows==0 and plan.goals.X.blockers.gap and plan.goals.X.blockedStep.out=='Right')
            for _,id in ipairs({'a','b','c','d'}) do assert(plan.held[id],id) end
            native.ef={'Right'}
            rows,plan=scan()
            assert(#rows==2 and not plan.goals.X.manual and plan.steps.Left==1 and plan.steps.Right==1)
            for _,row in ipairs(rows) do assert(row.a~='c' and row.b~='c') end
        """)

    def test_chiron_stalled_grandparents_explain_reserve_without_inventing_a_shortage(self):
        # Four holders of Selflessness, including both grandparents in
        # step 3. The last two holders are too young to be parents.
        self.vm.execute("""
            local skill='じこぎせい'
            local data=require('species_recipes')
            local names=require('local_names')
            local db={species={},skills={}}
            for _,id in ipairs({skill,'ソーサラー','光の心','ドラゴンレイジ','吹雪'}) do
                db.skills[id]={name=names.skills[id]}
            end
            local function kind(i) return data.species[i][1] end
            for _,v in pairs(data.species) do db.species[v[1]]={name=names.species[v[1]],rank=v[3]} end
            local raw={registered={},monsters={},pedigree={}}
            for i,v in ipairs({407,317,461,320,75,188,290,103,18,332,334,307,317,334,18,1}) do
                raw.monsters[i]=mon(tostring(i),kind(v),i>=15 and 1 or 20)
                raw.registered[kind(v)]=true
            end
            raw.monsters[6].level=25
            for _,i in ipairs({15,16}) do raw.monsters[i].skills={{id=skill,points=0}} end
            raw.monsters[5].skills={{id=skill,points=0},{id='ソーサラー',points=0},{id='光の心',points=0}}
            raw.monsters[6].skills={{id=skill,points=0},{id='ドラゴンレイジ',points=0},{id='吹雪',points=0}}
            for _,i in ipairs({1,3,7,9,10}) do raw.monsters[i].skills[2]={id='ソーサラー',points=0} end
            local target=kind(576)
            local function offer(a,b,id)
                return {a=tostring(a),b=tostring(b),children={{species=kind(id),rank=1}}}
            end
            local rows={offer(1,2,407),offer(3,4,133),offer(7,8,187),offer(12,13,120)}
            local function selectRoute(thresholds)
                local filter=assert(P.prepare(raw,{maxPlus=100,protectMaxPlus=false,
                    wantedIgnoreLimits=true,thresholds=thresholds}))
                local scan={raw=raw,db=db,eligible=filter.eligible,input={pairs=rows,parentContext=filter}}
                local plan=R.select(scan,rows,{target})
                scan.wantedRoute=plan
                require('route_reservations').commit(scan)
                return plan.goals[target],plan,filter
            end
            require('synth_locale').set('zh-Hans')
            local status=require('rare_route_status')
            local thresholds=require('endgame_skills').minimums(db,{})
            assert(thresholds[skill]==4)
            local g,plan,filter=selectRoute(thresholds)
            assert(g.manual and g.remaining==12 and g.missing==1 and g.ready==0 and g.stalled==1)
            assert(g.blockers.reserve and not g.blockers.native and not next(g.needs))
            assert(g.singleReserve and next(g.held)=='6' and not next(g.held,'6'))
            local step=g.blockedStep
            assert(step.stalled and step.a==kind(75) and step.b==kind(188))
            assert(step.out==G.carrier(step.a,step.b) and step.out==g.held['6'])
            assert(#g.branches==12 and count(g.branches,'stalled',true)==1)
            assert(g.branches[3].stalled and g.branches[3].out==step.out)
            local conflict=step.reserveConflict
            assert(conflict.id==skill and conflict.stock==4 and conflict.after==3 and conflict.minimum==4)
            assert(step.requiredSlots==4 and filter.quota[skill]==0 and filter.stock[skill]==4)
            local text=status.message(db,g,filter.policy,true)
            assert(text:find('熔岩魔神 / 冰河魔神',1,true) and text:find('自我牺牲',1,true)
                and text:find('最多剩 3 份，需预留 4 份',1,true) and text:find('技能 / 技能预留',1,true)
                and text:find('4 条预留技能',1,true),text)
            assert(status.brief(g,db)=='技能预留 · 自我牺牲')
            local field=require('wanted_view').scouting(raw,db,{wantedEnabled=true,wantedSpecies={target},moleDlc=false},plan,{})
            assert(#field==1 and #field[1].advice.items==1)
            assert(field[1].advice.kind==kind(188) and not field[1].advice.text:find('DLC',1,true))
            -- Two missing but registered intermediate species. Only one
            -- is on the blocked branch. It covers the entire carrier pair.
            local view=require('wanted_view')
            raw.registered[kind(144)],raw.registered[kind(133)]=true,true
            local goals={wantedEnabled=true,wantedSpecies={target},moleDlc=true}
            local guide=view.scouting(raw,db,goals,plan,{})
            assert(#guide==1 and #guide[1].advice.items==1 and guide[1].advice.complete)
            local catch=guide[1].advice.items[1]
            assert(catch.kind==kind(144) and catch.count==1 and catch.location:find('选 B 级 · 物质系',1,true))
            local tracker=require('scout_tracker')
            raw.pairSession='abc'
            local search={raw=raw,db=db,wantedRoute=plan,policy=goals}
            tracker.remember({search=search,rows={}},{},true)
            assert(tracker.remaining(raw,false).items[1].kind==kind(188))
            assert(tracker.remaining(raw,true).items[1].kind==catch.kind)
            assert(tracker.remaining(raw,false).items[1].kind==kind(188))
            assert(tracker.remaining(raw,true).items[1].count==1)
            table.insert(raw.monsters,mon('new',catch.kind,25))
            assert(not tracker.remaining(raw,true))
            table.remove(raw.monsters)
            raw.registered[kind(144)],raw.registered[kind(133)]=nil,nil
            -- A different pair with four non-overlapping required trees hits the slot limit.
            raw.monsters[5].skills={{id='x',points=0},{id='y',points=0}}
            raw.monsters[6].skills={{id='z',points=0},{id='w',points=0}}
            g=selectRoute({x=1,y=1,z=1,w=1})
            assert(g.blockers.reserve and g.blockedStep.requiredSlots==4 and not g.blockedStep.reserveConflict)
            assert(status.message(db,g,{},true):find('4 条预留技能',1,true))
            -- If pair preflight succeeds, a missing native offer proves no particular loss.
            g=selectRoute(thresholds)
            assert(g.blockers.native and not g.blockers.reserve and not g.blockedStep.reserveConflict)
            rows[#rows+1]=offer(5,6,188)
            g=selectRoute(thresholds)
            assert(not g.manual and not g.stalled and g.ready==5 and g.missing==0)
        """)

    def test_native_talent_floor_holds_all_siblings_of_one_route(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E'),mon('f','F')}
            for i=2,#stock do stock[i].skills={{id='u',points=0},{id='v',points=0}} end
            local native={ab={'Left'},cd={'Right'},ef={'Y'},ce={'Cleanup'}}
            local fixture=source(stock,{X={{'Left','Right'}},Y={{'E','F'}}},native,{'X','Y'},nil,nil,nil,{t=1})
            local function preview() return {slots=2,skills={{id='u',points=0},{id='v',points=0}}} end
            for _,recovery in ipairs({false,true}) do
                local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,preview,nil,fixture.input.parentContext))
                if recovery then
                    assert(P.restrict(s,{{a='a',b='b',species='Left',wantedTarget='X'},
                        {a='c',b='d',species='Right',wantedTarget='X'},{a='e',b='f',species='Y',wantedTarget='Y'}}))
                    s.resume=true
                end
                local rows=run(s)
                assert(#rows==1 and rows[1].wantedTarget=='Y',tostring(recovery))
                local plan=s.wantedRoute
                assert(plan.goals.X.blockers.reserve and plan.goals.X.blockedStep.out=='Left')
                for _,id in ipairs({'a','b','c','d'}) do assert(plan.held[id],id) end
            end
        """)

    def test_recovery_does_not_substitute_another_native_child_on_the_same_parents(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('e','E'),mon('f','F')}
            local rules={X={{'Left','Right'}},Left={{'A','B'}},Right={{'C','D'}},Y={{'E','F'}}}
            -- A+B no longer offers Left. X itself and an unrelated discovery
            -- are tempting, but neither was confirmed for these parents.
            local fixture=source(stock,rules,{ab={'X','New'},cd={'Right'},ef={'Y'}},{'X','Y'})
            local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,fixture.input.parentContext))
            assert(P.restrict(s,{{a='a',b='b',species='Left',wantedTarget='X'},
                {a='c',b='d',species='Right',wantedTarget='X'},{a='e',b='f',species='Y',wantedTarget='Y'}}))
            s.resume=true
            local rows=run(s)
            assert(#rows==1 and rows[1].a=='e' and rows[1].species=='Y')
            assert(s.wantedRoute.goals.X.manual and s.wantedRoute.goals.X.ready==0)
            for _,id in ipairs({'a','b','c','d'}) do assert(s.wantedRoute.held[id],id) end
        """)

    def test_recovery_shared_intermediate_respects_each_confirmed_goal(self):
        self.vm.execute("""
            local stock={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D'),mon('x','PartnerX'),mon('y','PartnerY')}
            local rules={X={{'Mid','PartnerX'}},Y={{'Mid','PartnerY'}}}
            local fixture=source(stock,rules,{ab={'Mid'},cd={'Mid'}},{'X','Y'})
            local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,fixture.readSkills,nil,fixture.input.parentContext))
            assert(P.restrict(s,{{a='a',b='b',species='Mid',wantedTarget='Y'},{a='c',b='d',species='Mid',wantedTarget='X'}}))
            s.resume=true
            local rows=run(s)
            assert(#rows==2)
            for _,row in ipairs(rows) do
                assert(row.species=='Mid' and row.wantedTarget==(row.a=='a' and 'Y' or 'X'))
            end
        """)

    def test_nested_branches_can_both_reject_a_shortcut_to_avoid_reusing_one_parent(self):
        self.vm.execute("""
            -- Both shortcuts need X. Taking X+Y also cuts off K, and taking
            -- X+Z cuts off F. Reversing the two branches alone cannot help.
            local rules={T={{'AL','BR'}},AL={{'A','C'}},BR={{'B','D'}},
                A={{'X','Y'},{'F','W'}},B={{'X','Z'},{'K','Q'}},F={{'Z','V'}},K={{'Y','U'}}}
            local mons={mon('a','X'),mon('b','Y'),mon('c','Z'),mon('d','W'),mon('e','V'),
                mon('f','U'),mon('g','Q'),mon('h','C'),mon('i','D'),mon('j','X',20,true)}
            local offers={ab={'A'},ac={'B'},ce={'F'},bf={'K'},jb={'A'},jc={'B'},dh={'Other'}}
            for _,order in ipairs({{'AL','BR'},{'BR','AL'}}) do
                rules.T={order}
                local s=source(mons,rules,offers,{'T'})
                local rows=run(s)
                local p=s.wantedRoute.goals.T
                assert(p.missing==0 and p.remaining==7 and p.ready==2,
                    ('missing %d, remaining %d, ready %d'):format(p.missing,p.remaining,p.ready))
                assert(#rows==2 and count(rows,'wantedTarget','T')==2)
                assert(s.wantedRoute.steps.F==1 and s.wantedRoute.steps.K==1)
                local seen={}
                for _,row in ipairs(rows) do
                    local a,b=row.a,row.b
                    assert(a~=b and not seen[a] and not seen[b] and a~='j' and b~='j')
                    seen[a],seen[b]=true,true
                    assert((offers[a..b] or offers[b..a])[1]==row.species)
                end
                for _,uid in ipairs({'d','g','h','i'}) do
                    assert(s.wantedRoute.held[uid] and not seen[uid],uid)
                end
            end
        """)

    def test_chiron_route_advances_without_other_final_parent_and_uses_only_live_births(self):
        self.vm.execute("""
            -- Native offers are fixtures. All upstream paths use the full
            -- shipped grammar, including the other four-grandparent branch.
            local data=require('species_recipes')
            local function kind(i) return data.species[i][1] end
            local db={species={},skills={}}
            for _,v in pairs(data.species) do db.species[v[1]]={name=v[1],rank=v[3]} end
            local target=kind(576)
            local function batch(roster,left,right,child)
                local raw={monsters=roster,registered={},pedigree={}}
                for _,m in ipairs(roster) do raw.registered[m.kind]=true end
                local filter=assert(P.prepare(raw,{wantedSpecies={target},maxPlus=100}))
                local s=assert(P.begin(raw,db,nil,function(a,b)
                    if (a==left and b==right) or (a==right and b==left) then return {kind(child)} end
                    return {}
                end,function() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end,nil,filter))
                local rows=run(s)
                local route=s.wantedRoute
                assert(#rows==#route.rows,'cleanup alone does not count as route progress')
                if #rows>0 then
                    assert(#rows==1 and rows[1].wantedTarget==target and rows[1].species==kind(child))
                    assert((rows[1].a==left and rows[1].b==right) or (rows[1].a==right and rows[1].b==left))
                end
                return route,route.goals[target]
            end
            -- Advance the available side of Chiron and retain one other ingredient.
            local a,b,c=mon('a',kind(29)),mon('b',kind(316)),mon('c',kind(307))
            local plan,goal=batch({a,b,c},'a','b',317)
            assert(#plan.rows==1 and goal.ready==1 and goal.manual and goal.missing==1 and plan.held.c)
            assert(plan.rows[1].xRouteGoal==target and not plan.held.a and not plan.held.b)
            -- The next roster also gained the other final parent. Do not
            -- use a newborn as if it were already levelled or breed it again.
            local d,e=mon('d',kind(317),1),mon('e',kind(217))
            plan,goal=batch({c,d,e},'c','d',120)
            assert(goal.missing==0 and goal.remaining==2 and goal.training[kind(317)]==1)
            assert(#plan.rows==0 and plan.held.c and plan.held.d and plan.held.e)
            d.level=20
            plan,goal=batch({c,d,e},'c','d',120)
            assert(goal.remaining==2 and plan.steps[kind(120)]==1 and plan.held.e)
            plan,goal=batch({e,mon('f',kind(120))},'e','f',576)
            assert(goal.remaining==1 and plan.rows[1].wantedFinal and plan.steps[target]==1)
        """)

    def _run_f_roster(self, stock, target, result, expected_births):
        self.vm.globals().stock = self.vm.table_from(stock, recursive=True)
        self.vm.globals().desired = target
        self.vm.globals().milestone = result
        self.vm.globals().expectedBirths = expected_births
        self.vm.execute("""
            -- Query every matching two-parent recipe, including both rank/family
            -- orientations. No hand-picked successful edges or future offspring.
            -- Neither tested milestone requires a four-grandparent birth.
            local data=require('species_recipes')
            local names=require('local_names').species
            local db,byName,index={species={},skills={}},{},{}
            for i,s in pairs(data.species) do
                local k=s[1]
                db.species[k]={name=names[k] or k,rank=s[3]}
                index[k]=i
                if s[3]=='F' and names[k] then byName[names[k]]=k end
            end
            local target,finish=data.species[desired][1],data.species[milestone][1]
            local raw={monsters={},registered={},pedigree={}}
            local serial=0
            local graph=G.build(db)
            local function add(k,plus)
                serial=serial+1
                -- Each new generation has been trained before the next F6.
                raw.monsters[#raw.monsters+1]=mon(('%03d'):format(serial),k,50)
                raw.monsters[#raw.monsters].plus=plus or 0
                raw.registered[k]=true
            end
            for _,name in ipairs(stock) do add(assert(byName[name],name),0) end
            assert(#raw.monsters==expectedBirths+1)
            local function match(i,slot) return slot==i or slot==data.species[i][2] end
            local function preview() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end
            local births=0
            for turn=1,expectedBirths+1 do
                local filter=assert(P.prepare(raw,{minLevel=40,maxPlus=100,wantedSpecies={target}}))
                local function children(u,v)
                    local a,b=index[filter.byId[u].kind],index[filter.byId[v].kind]
                    local out,seen={},{}
                    local gain=math.max(filter.byId[u].plus,filter.byId[v].plus)+10
                    local ra,rb=math.min(6,graph.rank[data.species[a][1]]),math.min(6,graph.rank[data.species[b][1]])
                    local up=gain>=36 and 6 or gain>=21 and 5 or gain>=11 and 4 or 3
                    local gated={[294]=2,[327]=5,[355]=3,[363]=5,[317]=20}
                    for _,r in ipairs(data.recipes) do
                        local id,rank,x,y=r[1],r[2],r[3],r[4]
                        if not r[5] and not seen[id] and
                            (not rank or G.grade(rank)==ra or G.grade(rank)==rb or
                                (up>math.max(ra,rb) and G.grade(rank)==up)) and
                            (a~=b or gain>=(gated[id] or 0)) and
                            ((match(a,x) and match(b,y)) or (match(b,x) and match(a,y))) then
                            out[#out+1]=data.species[id][1]
                            seen[id]=true
                        end
                    end
                    for _,i in ipairs({a,b}) do
                        if not seen[i] then out[#out+1]=data.species[i][1];seen[i]=true end
                    end
                    return out
                end
                local s=assert(P.begin(raw,db,nil,children,preview,nil,filter))
                local rows=run(s)
                local route=s.wantedRoute
                local goal=route.goals[target]
                local info=('batch %d, roster %d, missing %d, ready %d, cleanup %d'):format(
                    turn,#raw.monsters,goal.missing,goal.ready,#rows-#route.rows)
                if target==finish then
                    assert(goal.missing==0 and goal.remaining>=1 and goal.remaining<#raw.monsters,info)
                else
                    assert(goal.missing>0 and goal.manual and not raw.registered[target],info)
                    -- All 19 individuals are needed on the current tree.
                    -- Breed three pairs and keep the other 13 out of cleanup.
                    assert(goal.treeLocked and goal.ready==3 and #route.rows==3 and #rows==3,info)
                    local used={}
                    for _,r in ipairs(rows) do
                        assert(r.wantedTarget==target and r.xRouteGoal==target,info)
                        assert(not used[r.a] and not used[r.b],info)
                        used[r.a],used[r.b]=true,true
                    end
                    for _,m in ipairs(raw.monsters) do
                        assert(route.treeLocksByUid[m.id] and ((not not route.held[m.id])~= (not not used[m.id])),info)
                    end
                    break
                end
                assert(#route.rows>0 and #route.rows==goal.ready,info)
                if target~=finish then assert(#rows==#route.rows,info) end
                local protected=0
                for _ in pairs(route.held) do protected=protected+1 end
                assert(protected+#route.rows*2>=goal.remaining+1-goal.missing,info)
                local used,waiting={},{}
                for _,row in ipairs(rows) do
                    assert(not row.wantedTarget or row.wantedTarget==target,info)
                    local legal=false
                    for _,k in ipairs(children(row.a,row.b)) do if k==row.species then legal=true end end
                    assert(legal,info)
                    for _,uid in ipairs({row.a,row.b}) do
                        assert(not used[uid] and not route.held[uid],info)
                        used[uid]=true
                    end
                end
                for _,m in ipairs(raw.monsters) do
                    if not used[m.id] then
                        if target~=finish then assert(route.held[m.id],info..' unreserved '..names[m.kind]) end
                        waiting[#waiting+1]=m
                    end
                end
                raw.monsters=waiting
                for _,row in ipairs(rows) do
                    local gain=math.max(filter.byId[row.a].plus,filter.byId[row.b].plus)+10
                    add(row.species,math.min(gain,({3,5,10,20,35,50,70,85,100})[graph.rank[row.species]]))
                end
                births=births+#rows
                if raw.registered[target] then break end
            end
            assert(births<=expectedBirths and #raw.monsters==#stock-births)
            if target==finish then assert(raw.registered[finish]) else assert(births==0) end
        """)

    def test_25_f_parents_reach_baramos_zombie_without_cleanup_spending_future_materials(self):
        roster = (
            '黑夜妖蝠 纯水史莱姆 青蜂骑兵 山贼狼 狂暴狛犬 阴影 妖怪海星 甜点恶魔 点点龙 洋葱史莱姆 '
            '泥手 黑夜妖蝠 黑夜妖蝠 热带史莱姆 恶魔罐 点点龙 热带史莱姆 恶魔罐 妖怪海星 钢铁甲龟 '
            '甜点恶魔 点点龙 洋葱史莱姆 泥手 黑夜妖蝠'
        ).split()
        for reverse in (False, True):
            with self.subTest(reverse=reverse):
                self._run_f_roster(roster[::-1] if reverse else roster, target=585, result=585, expected_births=24)

    def test_19_f_parents_missing_chiron_branch_advances_and_locks_all_ingredients(self):
        roster = ['金属猎人']*3 + ['彷徨甲胄']*3 + ['空龙']*4 + ['飞猫']*3 + ['龙史莱姆']*3 + ['黑夜妖蝠']*3
        self._run_f_roster(roster, target=576, result=120, expected_births=18)

    def test_missing_branch_keeps_one_named_input_only_while_other_steps_advance(self):
        self.vm.execute("""
            local stock={mon('1','A'),mon('2','B'),mon('3','P'),mon('4','P'),
                         mon('5','Q'),mon('6','D'),mon('7','Free')}
            local rules={X={{'A','B'}},Y={{'C','D'}},C={{'P','Q'}}}
            -- No P x Q offer makes C. Keep direct sibling D only.
            local offers={['12']={'X'},['37']={'Other'},['47']={'Other'}}
            local s=source(stock,rules,offers,{'X','Y'})
            local rows=run(s)
            local p=s.wantedRoute
            assert(p.goals.Y.needs.C==1 and p.held['6'])
            assert(not p.held['3'] and not p.held['4'] and not p.held['5'] and not p.held['7'])
            assert(#rows==2 and count(rows,'species','X')==1 and count(rows,'species','Other')==1)
            local idle=source(stock,rules,offers,{'Y'})
            local cleanup=run(idle)
            assert(count(cleanup,'species','Other')==1 and idle.wantedRoute.held['6']
                   and idle.wantedRoute.goals.Y.blockers.native)
            offers['35']={'C'}
            local nextScan=source(stock,rules,offers,{'Y'})
            assert(count(run(nextScan),'species','C')==1 and nextScan.wantedRoute.goals.Y.missing==0)
        """)

    def test_idle_family_reserves_hold_one_qualified_individual_and_allow_surplus_cleanup(self):
        self.vm.execute("""
            local slot=string.char(0)..'fdragon:F'
            local all=string.char(0)..'fdragon:*'
            local wild,rank=G.familySlot(slot)
            assert(wild=='dragon' and rank=='F' and G.familySlot('Dragon')==nil)
            local stock={mon('a','Dragon'),mon('b','Dragon'),mon('c','Dragon'),
                         mon('d','LowDragon'),mon('e','Dragon',30,true),mon('f','Other')}
            local rules={X={{'Missing',slot}},[slot]={{'Dragon'}},[all]={{'Dragon'},{'LowDragon'}}}
            local s,g=source(stock,rules,{ab={'Free'},ac={'Free'},bc={'Free'},df={'Free'}},{'X'})
            g.rank[slot],g.rank[all]=nil,nil
            local rows=run(s)
            local info=s.wantedRoute
            assert(#info.rows==0 and #rows==2)
            local d=info.goals.X
            local r=d.familyReserves[1]
            assert(#d.familyReserves==1 and r.family=='dragon' and r.rank=='F')
            assert(r.required==1 and r.eligible==3 and r.held==1 and not info.held.d and not info.held.e)
            local n=0
            for uid in pairs(info.held) do assert(uid=='a' or uid=='b' or uid=='c');n=n+1 end
            assert(n==1)
            for _,p in ipairs(rows) do assert(not info.held[p.a] and not info.held[p.b]) end
            local uid=next(info.held)
            for _,m in ipairs(stock) do if m.id==uid then m.nickname='Blue' end end
            local prefs={wantedEnabled=true,wantedSpecies={'X'}}
            local model=require('wanted_view').reserves(s.raw,s.db,prefs,info)
            assert(#model.rows==1 and model.rows[1].id==uid)
            local row=model.rows[1]
            assert(row.label=='Blue · Dragon' and row.cells[1].text=='X' and not row.actions and not row.detailActions)
            assert(row.sections[2].text:find('ID '..uid,1,true))
            assert(row.sections[3].text=='Dragon family (F)' and info.goals.X.held[uid]==slot)
            prefs.wantedSpecies={}
            assert(not require('wanted_view').reserves(s.raw,s.db,prefs,info).rows)
            prefs.wantedSpecies={'X'}
            s.raw.registered.X=true
            assert(not require('wanted_view').reserves(s.raw,s.db,prefs,info).rows)
            s.raw.registered.X=nil; prefs.wantedEnabled=false
            assert(not require('wanted_view').reserves(s.raw,s.db,prefs,info).rows)
        """)

    def test_collapsed_family_branch_keeps_stock_without_a_ready_route_and_reports_empty_domain(self):
        self.vm.execute("""
            local f=string.char(0)..'fdragon:*'
            local rules={X={{'Mid','Sibling'}},Mid={{'Named',f}},[f]={{'Dragon'}}}
            local function check(hasDragon)
                local stock={mon('a','Named'),mon('s','Sibling'),mon('b','Base')}
                if hasDragon then stock[#stock+1]=mon('d','Dragon') end
                local s,g=source(stock,rules,{db={'Free'},ab={'Free'}},{'X'})
                g.rank[f]=nil
                local rows=run(s)
                local info=s.wantedRoute
                local r=info.goals.X.familyReserves[1]
                assert(r.required==1 and r.eligible==(hasDragon and 1 or 0))
                assert(r.held==0 and not info.held.d and not info.held.a and info.held.s)
                assert(#rows==1 and rows[1].species=='Free')
            end
            check(true);check(false)
        """)

    def test_shared_family_and_named_demands_bind_distinct_individuals(self):
        self.vm.execute("""
            local f=string.char(0)..'fdragon:*'
            local rules={X={{'Gap',f}},Y={{'Scarce','Else'}},[f]={{'Scarce'},{'Dragon'}}}
            local function calc(extra)
                local stock={mon('a','Scarce'),mon('p','Free'),mon('q','Free')}
                if extra then stock[#stock+1]=mon('z','Dragon') end
                local s,g=source(stock,rules,{pq={'Other'},ap={'Other'},zp={'Other'}},{'X','Y'})
                g.rank[f]=nil
                run(s);return s.wantedRoute
            end
            local plan=calc(true)
            assert(plan.held.a and plan.held.z and plan.goals.X.familyReserves[1].held==1)
            assert(plan.goals.X.held.z==f and not plan.goals.X.held.a and plan.goals.Y.held.a)
            plan=calc(false)
            assert(plan.held.a and plan.goals.X.familyReserves[1].held==0)
            assert(not next(plan.goals.X.held) and plan.goals.Y.held.a)
        """)

    def test_collapsed_gap_stages_one_recipe_and_never_duplicates_an_active_goal(self):
        self.vm.execute("""
            local f=string.char(0)..'fdragon:*'
            local n=string.char(0)..'fnature:*'
            local rules={X={{'Mid','Sibling'}},Y={{'X','Tail'}},Mid={{'Named',f},{'Other',n}},
                         [f]={{'Dragon'}},[n]={{'Plant'}}}
            local stock={mon('d','Dragon'),mon('p','Plant'),mon('a','Named'),mon('b','Other'),
                         mon('s','Sibling'),mon('t','Tail'),mon('j','Cleanup')}
            -- Both catalogue alternatives are unavailable from today's
            -- native pairs. Keep just X's sibling and Y's tail.
            local s,g=source(stock,rules,{dj={'Free'},pj={'Free'}},{'X','Y'})
            g.rank[f],g.rank[n]=nil,nil
            local rows=run(s)
            local plan=s.wantedRoute
            local held=(plan.held.d and 1 or 0)+(plan.held.p and 1 or 0)
            assert(held==0 and #plan.goals.X.familyReserves==1)
            assert(plan.goals.X.familyReserves[1].held==0 and plan.held.s and plan.held.t)
            assert(not plan.goals.Y.familyReserves and #rows==1)
        """)

    def test_overlapping_open_and_exact_rank_domains_hold_distinct_dragons(self):
        self.vm.execute("""
            local all=string.char(0)..'fdragon:*'
            local f=string.char(0)..'fdragon:F'
            local rules={X={{'Gap1',all}},Y={{'Gap2',f}},
                         [all]={{'OnlyF'},{'OtherRank'}},[f]={{'OnlyF'}}}
            local stock={mon('a','OnlyF'),mon('b','OtherRank'),mon('p','Free'),mon('q','Free')}
            local s,g=source(stock,rules,{ap={'Other'},bq={'Other'},pq={'Other'}},{'X','Y'})
            g.rank[all],g.rank[f]=nil,nil
            local rows=run(s)
            local p=s.wantedRoute
            local x,y=p.goals.X.familyReserves[1],p.goals.Y.familyReserves[1]
            assert(x.held==1 and y.held==1 and x.eligible==2 and y.eligible==1)
            assert(p.held.a and p.held.b and #rows==1)
        """)

    def test_four_routes_leave_scarce_pair_for_its_only_goal_and_hold_later_partners(self):
        self.vm.execute("""
            local stock,rules,offers,wants={},{},{},{}
            for i=1,4 do
                local a,b,c='a'..i,'b'..i,'c'..i
                stock[#stock+1]=mon(a,'A'..i)
                stock[#stock+1]=mon(b,'B'..i)
                stock[#stock+1]=mon(c,'C'..i)
                wants[i]='T'..i
                rules[wants[i]]={{'Mid'..i,'C'..i}}
                offers[a..b]={'Mid'..i}
                if i%2==1 then offers[c..'c'..(i+1)]={'New'..i} end
            end
            -- Goal 1 can use pair 2 instead. Taking pair 1 for it strands
            -- goal 2. The later partners also offer unrelated new entries.
            offers.a1b1={'Mid1','Mid2'}
            offers.a2b2={'Mid1','Other'}
            for pass=1,2 do
                local s=source(stock,rules,offers,wants)
                local rows=run(s)
                assert(#rows==4 and #s.wantedRoute.rows==4)
                for i=1,4 do
                    local goal=s.wantedRoute.goals['T'..i]
                    assert(goal.missing==0 and goal.ready==1 and goal.remaining==2)
                    assert(count(rows,'species','Mid'..i)==1 and s.wantedRoute.held['c'..i])
                end
                for i=1,2 do wants[i],wants[5-i]=wants[5-i],wants[i] end
            end
        """)

    def test_four_goals_complete_route_beats_competing_partial_routes_and_preserves_cleanup_order(self):
        self.vm.execute("""
            local wants={'T2','T3','T4','T1'}
            local rules={T1={{'Mid1','End1'}}}
            local stock={mon('c','End1'),mon('d','Spare'),mon('p','P'),mon('q','Q')}
            local offers={cd={'Bonus','Mid2'},pq={'KnownHigh','NewLow'}}
            for i=1,4 do
                if i>1 then rules['T'..i]={{'Mid'..i,'Missing'..i}} end
                stock[#stock+1]=mon('a'..i,'A'..i)
                stock[#stock+1]=mon('b'..i,'B'..i)
                offers['a'..i..'b'..i]={'Mid'..i,'Other'..i}
            end
            -- T2 can take T1's only pair or its later partner. It must
            -- use its own alternative to keep T1 reachable.
            offers.a1b1={'Mid2','Mid1','Other1'}
            for _,byRank in ipairs({false,true}) do
                local s=source(stock,rules,offers,wants,{KnownHigh='A'},{Mid1=true,Mid2=true,KnownHigh=true})
                if byRank then s.input.priorities={'rank','discovery','talents','enhancement','diversity'} end
                local rows=run(s)
                local plan=s.wantedRoute
                assert(plan.goals.T1.missing==0 and plan.goals.T1.remaining==2 and plan.held.c)
                assert(#plan.rows==1 and #rows==2 and count(rows,'species','Bonus')==0)
                local used={}
                for _,row in ipairs(rows) do
                    for _,id in ipairs({row.a,row.b}) do
                        assert(not used[id] and not plan.held[id],id)
                        used[id]=true
                    end
                end
                for i=1,4 do
                    local goal=plan.goals['T'..i]
                    local expected=i==1 and 1 or 0
                    assert(goal.ready==expected and goal.missing==(i==1 and 0 or 1))
                    assert(count(plan.rows,'wantedTarget','T'..i)==expected and count(rows,'species','Mid'..i)==expected)
                end
                assert(count(rows,'species',byRank and 'KnownHigh' or 'NewLow')==1)
            end
        """)

    def test_scarce_parent_schedules_survive_later_batches(self):
        self.vm.execute("""
            local wants={'TargetA','TargetB','TargetC','TargetD'}
            local function replay(initial,rules,expected)
                local stock,registered,sequence={},{},0
                local function newborn(kind)
                    sequence=sequence+1
                    return mon(('%03d'):format(sequence),kind)
                end
                for _,kind in ipairs(initial) do stock[#stock+1]=newborn(kind) end
                for round=1,8 do
                    local offers={}
                    for i,x in ipairs(stock) do
                        for j=i+1,#stock do
                            local y=stock[j]
                            local results={}
                            for out,recipes in pairs(rules) do
                                for _,ab in ipairs(recipes) do
                                    if ab[1]==x.kind and ab[2]==y.kind or ab[1]==y.kind and ab[2]==x.kind then
                                        results[#results+1]=out
                                        break
                                    end
                                end
                            end
                            table.sort(results)
                            offers[x.id..y.id]=results
                        end
                    end
                    local s=source(stock,rules,offers,wants,nil,registered)
                    s.preparePreview=require('selection_scope').new
                    s.filterCounts={}
                    run(s)
                    local nextStock,spent={},{}
                    local rows=s.preparedScope.rows
                    if #rows==0 then break end
                    for _,row in ipairs(rows) do
                        assert(not spent[row.a] and not spent[row.b] and row.a~=row.b)
                        assert(not s.wantedRoute.held[row.a] and not s.wantedRoute.held[row.b])
                        nextStock[#nextStock+1]=newborn(row.species)
                        spent[row.a],spent[row.b],registered[row.species]=true,true,true
                    end
                    for _,m in ipairs(stock) do if not spent[m.id] then nextStock[#nextStock+1]=m end end
                    stock=nextStock
                end
                local count=0
                for _,id in ipairs(wants) do if registered[id] then count=count+1 end end
                assert(count==(expected or 3),'registered '..count)
            end
            -- Spending the only G on a first-generation MidB strands TargetC.
            replay({'A','B','C','D','E','F','G','B','A','B'},{
                MidA={{'D','E'}},MidB={{'A','E'},{'B','D'},{'B','G'}},MidC={{'B','F'},{'B','G'}},
                TargetA={{'E','MidB'},{'G','MidA'}},TargetB={{'A','MidB'},{'B','MidB'},{'G','MidB'}},
                TargetC={{'G','MidB'},{'MidA','MidA'}},TargetD={{'A','MidB'},{'B','MidC'}}})
            -- Finishing B and C together looks faster, but spends the spare D
            -- that could register TargetD. Leave that alternative open.
            replay({'A','B','C','D','E','F','G','C','D','C'},{
                MidA={{'B','D'}},MidB={{'C','G'}},MidC={{'D','G'}},TargetA={{'MidA','MidB'}},
                TargetB={{'C','MidA'},{'E','MidB'}},TargetC={{'C','MidC'},{'D','MidC'},{'A','TargetB'}},
                TargetD={{'D','MidA'}}})
            -- MidA can use E instead of the only D. Preserve TargetB's
            -- intermediate registration on the way to TargetC while
            -- freeing D for TargetD's next generation.
            replay({'A','B','C','D','E','F','G','B','G','E'},{
                MidA={{'D','F'},{'E','F'}},MidB={{'A','C'}},MidC={{'B','E'}},
                TargetA={{'B','MidB'},{'D','MidA'},{'E','MidB'}},
                TargetB={{'A','MidA'},{'B','MidB'},{'G','MidA'}},
                TargetC={{'MidA','MidC'},{'G','TargetB'}},TargetD={{'C','MidB'},{'D','MidC'}}},4)
        """)

    def test_next_generation_projection_requires_distinct_proven_parents(self):
        self.vm.execute("""
            local look=require('species_lookahead')
            local ab,cd,wrong=G.carrier('A','B'),G.carrier('C','D'),G.carrier('A','C')
            local live={a=mon('a','A'),b=mon('b','B'),k=mon('k','Carrier'),p=mon('p','Spare'),
                f=mon('f','Favorite',20,true)}
            local c={live=live,g={carriers={[ab]=true,[cd]=true,[wrong]=true}},eligible={p=true,k=true},pulse=function() end}
            local owned={[cd]={live.k},Spare={live.p},Favorite={live.f}}
            local row={a='a',b='b',species='Kid'}
            local leaf={id='Kid',offer={a='a',b='b',child=row}}
            local tree={id='TooSoon',first={id='Mid',first=leaf,second={id='Carrier',uid='k'}},
                second={id='Spare',uid='p'}}
            local function breed(_,_,x,y) assert(x and y); return {} end
            local function check(n,unknown)
                local info={rows={row},held={k=true,p=true,f=true},trees={[n.id]=n},goals={[n.id]={remaining=3,missing=0}}}
                return look.frontier(c,{{id=n.id}},owned,info,function() if not unknown then return {kind='Kid'} end end,breed)
            end
            local f=check(tree)
            assert(f.stages.Mid==2 and f.stages.TooSoon==3)
            local four={id='Four',first={id=ab,offer=leaf.offer},second={id=cd,uid='k'}}
            assert(check(four).stages.Four==2)
            four.first.id=wrong
            assert(not check(four).stages.Four)
            four.first.id=ab
            four.second={id=ab,offer=leaf.offer}
            assert(not check(four).stages.Four)
            assert(not check({id='Favorite',first=leaf,second={id='Favorite',uid='f'}}).stages.Favorite)
            local unknown=check(tree,true)
            assert(unknown.uncertain and not unknown.stages.Mid)
        """)

    def test_missing_later_parent_is_reopened_after_early_disputes(self):
        self.vm.execute("""
            local look=require('species_lookahead')
            for _,held in ipairs({false,true}) do
                local adults,owned,eligible={},{},{}
                for _,id in ipairs({'a','b','c','d','e','f','p','q','x'}) do
                    adults[id]=mon(id,id)
                    owned[id],eligible[id]={adults[id]},true
                end
                local c={live=adults,g={carriers={}},eligible=eligible,pulse=function() end,visits=0,visitLimit=77}
                local function row(a,b,id,owner)
                    return {a=a,b=b,species=id,wantedTarget=owner or 'Goal'}
                end
                local function leaf(r) return {id=r.species,offer={a=r.a,b=r.b,child=r}} end
                local rows={row('a','b','A'),row('c','d','B'),row('e','f','C')}
                local later
                if held then
                    later={id='p',uid='p'}
                else
                    rows[4]=row('p','q','Later')
                    later=leaf(rows[4])
                end
                local tree={id='Goal',first={id='I',first=leaf(rows[1]),second=leaf(rows[2])},
                    second={id='J',first=leaf(rows[3]),second=later}}
                local owner={id='Goal',plan={node=tree,used={a=true,b=true,c=true,d=true,e=true,f=true,p=true}}}
                local missing={id='Missing',plan={used={a=true,b=true,c=true,p=true}}}
                local old={rows=rows,held={p=held},activeParents=owner.plan.used,order={owner,missing},
                    trees={Goal=tree},goals={Goal={missing=0,remaining=6},Missing={manual=true,missing=1,needs={p=1}}}}
                local replacement={missing=0}
                local binds,repairs=0,0
                local function bind(_,_,skip)
                    assert(not skip.p)
                    binds=binds+1
                end
                local function reopen(_,n,busy)
                    assert(n==tree and busy.p and not busy.a)
                    repairs=repairs+1
                    return replacement
                end
                local function schedule(order)
                    assert(order[1].fixed and order[1].plan==replacement)
                    return old
                end
                local function model(_,n) return {kind=n.id} end
                assert(look.choose(c,old.order,owned,old,schedule,bind,model,model,reopen)==old)
                assert(binds==3 and repairs==1 and c.visitLimit==77)
            end
        """)

    def test_equal_coverage_switch_needs_evidence_for_every_goal(self):
        self.vm.execute("""
            local look=require('species_lookahead')
            local c={live={},eligible={},g={carriers={}},pulse=function() end,visits=0,visitLimit=50}
            local owned={}
            for _,id in ipairs({'a','b','x','d','p','q'}) do
                c.live[id]=mon(id,id)
                c.eligible[id]=true
                owned[id]={c.live[id]}
            end
            local function schedulePortfolio(long)
                local first={a='a',b='b',species='First',wantedTarget='First',wantedFinal=true}
                local material={a='x',b='d',species=long and 'Seed' or 'Fast',wantedTarget='Second'}
                local function leaf(r) return {id=r.species,offer={a=r.a,b=r.b,child=r}} end
                local branch=leaf(material)
                if long then branch={id='Slow',first=branch,second={id='p',uid='p'}} end
                local tree={id='Second',first=branch,second={id='q',uid='q'}}
                return {rows={first,material},held={p=long,q=true},trees={First=leaf(first),Second=tree},
                    goals={First={remaining=1,missing=0},Second={remaining=long and 3 or 2,missing=0}}}
            end
            local old,candidate=schedulePortfolio(true),schedulePortfolio(false)
            local function schedule() return candidate end
            local function bind() return {{}} end
            local function predict(_,n) return {kind=n.id} end
            local function breed() return {} end
            local goals={{id='First',plan={used={x=true}}},{id='Second',plan={used={x=true}}}}
            local function choose() return look.choose(c,goals,owned,old,schedule,bind,predict,breed) end
            assert(choose()==candidate and c.visitLimit==50)
            -- A scarce parent touched by an unresolved third goal prevents a
            -- tie switch: its future schedule cannot be dated yet.
            goals[3]={id='Third',plan={used={x=true}}}
            assert(choose()==old)
            -- Discovering a faster intermediate alone is insufficient.
            goals[3]=nil
            candidate=schedulePortfolio(true)
            assert(choose()==old)
        """)

    def test_four_goals_make_one_each_and_skip_already_registered_targets_next_batch(self):
        self.vm.execute("""
            local wants,rules,stock,offers={},{},{},{}
            for i=1,4 do
                wants[i]='T'..i
                rules[wants[i]]={{'Mid'..i,'End'..i}}
                stock[#stock+1]=mon('a'..i,'A'..i)
                stock[#stock+1]=mon('b'..i,'B'..i)
                stock[#stock+1]=mon('c'..i,'End'..i)
                offers['a'..i..'b'..i]={'Mid'..i}
            end
            local db=source(stock,rules,{sample={'Fresh'}},wants).db
            local registered={}
            local function search(roster,choices,targets)
                local raw={monsters=roster,registered=registered,pedigree={},saveKey='multi-goal-pool'}
                for _,m in ipairs(roster) do registered[m.kind]=true end
                local context=assert(P.prepare(raw,{wantedSpecies=targets or wants,maxPlus=50}))
                local s=assert(P.begin(raw,db,nil,function(a,b)
                    return choices[a..b] or choices[b..a] or {}
                end,function() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end,nil,context))
                local rows=run(s)
                return s.wantedRoute,rows
            end
            local plan,rows=search(stock,offers)
            assert(#rows==4 and #plan.rows==4)
            local nextStock,nextOffers={},{}
            for i=1,4 do
                assert(plan.goals[wants[i]].missing==0 and count(rows,'species','Mid'..i)==1)
                assert(plan.held['c'..i])
                nextStock[#nextStock+1]=mon('m'..i,'Mid'..i,50)
                nextStock[#nextStock+1]=mon('c'..i,'End'..i)
                nextOffers['m'..i..'c'..i]={wants[i]}
            end
            plan,rows=search(nextStock,nextOffers)
            assert(#rows==4 and count(rows,'wantedFinal',true)==4)
            for _,id in ipairs(wants) do assert(count(rows,'species',id)==1) end
            -- Submit just one pair. The next search can still make that
            -- species from another pair, but it no longer needs a goal pin.
            local done=plan.rows[1]
            local first=done.species
            local remaining={mon('new',first,1),mon('x','A1'),mon('y','B1')}
            nextOffers.xy={first,'Fresh'}
            for _,m in ipairs(nextStock) do
                if m.id~=done.a and m.id~=done.b then remaining[#remaining+1]=m end
            end
            plan,rows=search(remaining,nextOffers)
            assert(not plan.goals[first] and #plan.rows==3 and #rows==4)
            assert(count(rows,'species',first)==0 and count(rows,'species','Fresh')==1)
            for _,id in ipairs(wants) do
                if id~=first then assert(count(plan.rows,'wantedTarget',id)==1) end
            end
            local second=plan.rows[1].wantedTarget
            local single,again=search(remaining,nextOffers,{second})
            assert(#single.rows==1 and single.rows[1].wantedTarget==second and #again==#rows)
        """)

    def test_sparse_cleanup_checks_all_route_offers_before_sampling_and_honors_reserves(self):
        self.vm.execute("""
            local monsters={}
            for i=1,248 do monsters[i]=mon(('%03d'):format(i),i==5 and 'Later' or 'P') end
            monsters[249]=mon('249','P',50,true)
            local rare={['001']='Blocked',['003']='RouteTree',['006']='CleanupTree'}
            for id,tree in pairs(rare) do monsters[tonumber(id)].skills[3]={id=tree,points=0} end
            local rules={T={{'Mid','Later'}}}
            local fixture=source(monsters,rules,{sample={'Mid','Old','New'}},{'T'},nil,{Old=true},
                nil,{Blocked=1,RouteTree=1,CleanupTree=1})
            local db=fixture.db
            db.maxPoints,db.evolutions,db.recipeGroups={},{},{}
            for _,id in ipairs({'t','u','Blocked','RouteTree','CleanupTree'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            for _,kind in pairs(db.species) do kind.innate='t' end
            local queried,refused=0,0
            local function choices(a,b)
                assert(a~='249' and b~='249')
                queried=queried+1
                if (a=='001' and b=='002') or (a=='003' and b=='004') then return {'Mid'} end
                if a=='006' and b=='007' then return {'New'} end
                if a=='006' or b=='006' or a=='007' or b=='007' then return {} end
                return {'Old'}
            end
            local function skills(a,b,child)
                local options={{id='t',points=0},{id='u',points=0}}
                for _,id in ipairs({a,b}) do
                    if id=='001' then
                        -- The first candidate only fails at native inheritance.
                        if child=='Mid' then refused=refused+1 end
                    elseif rare[id] then options[#options+1]={id=rare[id],points=0} end
                end
                return {slots=math.min(3,#options),skills=options}
            end
            local index=assert(require('upgrade_plan').new(db))
            local scan=assert(P.begin(fixture.raw,db,index,choices,skills,nil,fixture.input.parentContext))
            scan.filterCounts={}
            -- The first subset leaves the inheritance phase active. Every
            -- retry must switch back before even the first unnamed yield.
            local selectRoutes=R.select
            local passes,lastChecks,ticks=0,0,0
            R.select=function(s,...)
                passes=passes+1
                assert(s.routePass==passes and s.phase=='routes')
                local pulse=s.input.pulse
                s.input.pulse=function(...)
                    pulse(...)
                    assert(s.phase=='routes')
                    assert((s.routeChecks or 0)>=lastChecks)
                    lastChecks=s.routeChecks or 0
                    if passes>1 then ticks=ticks+1 end
                end
                local info=selectRoutes(s,...)
                s.input.pulse=pulse
                return info
            end
            local rows=run(scan)
            local plan=scan.wantedRoute
            assert(passes>1 and ticks>0 and lastChecks>0)
            assert(scan.input.sparseCleanup and queried==248*247//2)
            assert(scan.nativeOffers>#scan.input.pairs and scan.filterCounts.pairStats.offers==scan.nativeOffers)
            assert(refused>0 and plan.attempts>1 and plan.held['005'])
            assert(plan.goals.T.missing==0 and plan.goals.T.ready==1 and plan.goals.T.remaining==2)
            assert(#rows>100 and #plan.rows==1 and count(rows,'species','New')==1)
            local used={}
            for _,row in ipairs(rows) do
                for _,id in ipairs({row.a,row.b}) do
                    assert(not used[id] and not plan.held[id] and id~='001' and id~='249')
                    used[id]=row
                    if rare[id] then
                        local kept=false
                        for _,tree in ipairs(row.skills) do if tree==rare[id] then kept=true end end
                        assert(kept,rare[id])
                    end
                end
            end
            assert(used['003']==used['004'] and used['003'].wantedTarget=='T' and used['003'].species=='Mid')
            assert(used['006']==used['007'] and not used['006'].wantedTarget and used['006'].species=='New')
            assert(require('batch').prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
        """)

    def test_route_continuation_rebinds_births_and_rechecks_each_live_pair(self):
        self.vm.execute("""
            local rules={T={{'AB','CD'}},AB={{'A','B'}},CD={{'C','D'}}}
            local first={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D',1),mon('p','P')}
            local db=source(first,rules,{sample={'Other'}},{'T'}).db
            local function scan(roster,offers)
                -- Reuse the loaded catalogue and save, but replace every live
                -- object and the entire list of native offers between searches.
                local raw={monsters=roster,registered={},pedigree={},saveKey='same-slot'}
                for _,m in ipairs(roster) do raw.registered[m.kind]=true end
                local context=assert(P.prepare(raw,{wantedSpecies={'T'},maxPlus=50}))
                local function choices(a,b)
                    assert(not context.byId[a].protected and not context.byId[b].protected)
                    return offers[a..b] or offers[b..a] or {}
                end
                local function skills() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end
                local s=assert(P.begin(raw,db,nil,choices,skills,nil,context))
                local rows=run(s)
                for _,r in ipairs(rows) do
                    local allowed=false
                    for _,k in ipairs(choices(r.a,r.b)) do if k==r.species then allowed=true end end
                    assert(allowed and not s.wantedRoute.held[r.a] and not s.wantedRoute.held[r.b])
                end
                return s.wantedRoute,rows
            end
            local plan,rows=scan(first,{ab={'AB'},cp={'Other'}})
            assert(#rows==0 and plan.goals.T.blockers.training and plan.held.a and plan.held.b and plan.held.c and plan.held.d)
            plan,rows=scan({mon('x','AB',1),mon('c','C'),mon('d','D'),mon('p','P')},{cd={'CD'}})
            assert(#rows==0 and plan.held.c and plan.held.d and plan.held.x and plan.goals.T.training.AB==1)
            -- A stronger copy appears. Reserve one AB, leaving the surplus free.
            plan,rows=scan({mon('x','AB'),mon('z','AB',50),mon('y','CD',1),mon('p','P')},{xp={'Other'}})
            assert((plan.held.x or plan.held.z) and plan.held.y and plan.goals.T.training.CD==1)
            for _,change in ipairs({'removed','protected','unavailable','reused-id'}) do
                plan,rows=scan({mon('x','AB'),mon('y','CD')},{xy={'T'}})
                assert(#rows==1 and rows[1].wantedFinal and plan.steps.T)
                local current={mon('x','AB'),mon('y','CD')}
                local offers={xy={'T'}}
                if change=='removed' then table.remove(current,1)
                elseif change=='protected' then current[1]=mon('x','AB',20,true)
                elseif change=='unavailable' then offers.xy={'Other'}
                else current[1]=mon('x','P');offers={} end
                plan,rows=scan(current,offers)
                assert(not plan.steps.T and plan.goals.T.ready==0 and plan.goals.T.missing>0,change)
                assert(#plan.rows==0 and count(rows,'species','T')==0,change)
                if change=='unavailable' then
                    assert(plan.held.x and not plan.held.y and #rows==0,change)
                else assert(not plan.held.x and #rows==0,change) end
            end
        """)

    def test_cached_missing_parents_are_rechecked_before_cleanup_across_goals(self):
        self.vm.execute("""
            local rules={T={{'AB','CD'}},AB={{'A','B'}},CD={{'C','D'}},U={{'J','K'}}}
            local wants={'T','U'}
            local stock={mon('a','A'),mon('c','C'),mon('p','P'),mon('q','Q')}
            local first=source(stock,rules,{pq={'Other'}},wants)
            run(first)
            assert(first.wantedRoute.goals.T.needs.B==1 and first.wantedRoute.goals.T.needs.D==1)
            local function revisit(extra)
                local roster={table.unpack(stock)}
                for _,m in ipairs(extra) do roster[#roster+1]=m end
                local s=source(roster,rules,{ab={'AB'},bp={'Other'}},wants)
                s.db=first.db -- same loaded catalogue and save, new native offers
                local rows=run(s)
                return s.wantedRoute,rows
            end
            local protected=mon('f','B',50,true)
            local capped=mon('h','B',60); capped.plus=100
            local plan,rows=revisit({protected,capped})
            assert(plan.goals.T.manual and plan.goals.T.needs.D==1 and not plan.held.f)
            plan,rows=revisit({protected,capped,mon('b','B',1)})
            assert(plan.goals.T.manual and not plan.held.f and plan.held.a and not plan.held.c)
            assert(not plan.held.b and not plan.held.h and plan.goals.T.training.B==1)
            plan,rows=revisit({protected,capped,mon('b','B')})
            assert(#rows==1 and rows[1].species=='Other' and not rows[1].wantedTarget and plan.goals.T.manual)
            assert(plan.goals.T.missing==1 and plan.goals.T.needs.D==1 and not plan.held.c)
            assert(plan.held.a and not plan.held.b and not plan.held.f)
            -- A newly available recipe can also fill a gap before the
            -- ingredient itself is owned. Start with a separate cache.
            local prior=source(stock,rules,{pq={'Other'}},wants)
            run(prior)
            local bridge=source(stock,rules,{pq={'B'},ap={'Other'}},wants)
            bridge.db=prior.db
            local made=run(bridge)
            assert(#made==1 and made[1].species=='B' and not made[1].wantedTarget)
            assert(not bridge.wantedRoute.held.p and not bridge.wantedRoute.held.q)
            assert(bridge.wantedRoute.goals.T.missing==1 and bridge.wantedRoute.held.a)
        """)

    def test_cached_training_route_yields_to_an_immediate_native_unlock(self):
        self.vm.execute("""
            local rules={T={{'A','B'},{'C','D'}}}
            local stock={mon('a','A',1),mon('b','B'),mon('p','P'),mon('q','Q')}
            local first=source(stock,rules,{pq={'Other','New','Shiny'}},{'T'})
            run(first)
            assert(first.wantedRoute.goals.T.training.A==1 and first.wantedRoute.held.b)
            stock[#stock+1]=mon('c','C')
            stock[#stock+1]=mon('d','D')
            local nextScan=source(stock,rules,{cd={'T'},cp={'Shiny'},dq={'New'}},{'T'})
            nextScan.db=first.db
            local rows=run(nextScan)
            local plan=nextScan.wantedRoute
            assert(#rows==1 and rows[1].species=='T' and rows[1].wantedFinal)
            assert(plan.goals.T.ready==1 and not next(plan.goals.T.training))
            assert(not next(plan.held))
        """)

    def test_stalled_route_assigns_the_only_low_plus_parent_to_the_unclipped_branch(self):
        self.vm.execute("""
            local rules={X={{'High','Low'}},High={{'A','Left'}},Low={{'A','Right'}},
                Left={{'P','Q'}},Right={{'R','S'}}}
            local roster={mon('p','P'),mon('q','Q'),mon('r','R'),mon('s','S')}
            for i=1,15 do
                local m=mon(('%02d'):format(i),'A')
                m.plus=50;roster[#roster+1]=m
            end
            roster[#roster+1]=mon('zz','A')
            local first,g=source(roster,rules,{}, {'X'})
            g.rank.High,g.rank.Low,g.rank.X=8,1,9
            local serial,births=0,{}
            for batch=1,3 do
                local raw={registered={},monsters=roster,saveKey='rescue'}
                for _,m in ipairs(roster) do raw.registered[m.kind]=true end
                local f=assert(P.prepare(raw,{wantedSpecies={'X'},maxPlus=50}))
                local function choices(a,b)
                    local x,y=f.byId[a].kind,f.byId[b].kind
                    for out,recipes in pairs(rules) do
                        local u,v=table.unpack(recipes[1])
                        if (x==u and y==v) or (y==u and x==v) then return {out} end
                    end
                    return {}
                end
                local s=assert(P.begin(raw,first.db,nil,choices,first.readSkills,nil,f))
                run(s)
                assert(not s.wantedRoute.goals.X.manual and s.wantedRoute.goals.X.missing==0)
                local spent,kids={},{}
                for _,row in ipairs(s.wantedRoute.rows) do
                    local a,b=f.byId[row.a],f.byId[row.b]
                    assert(not spent[a.id] and not spent[b.id])
                    spent[a.id],spent[b.id]=true,true
                    if row.species=='High' then assert(a.id=='zz' or b.id=='zz') end
                    births[row.species]=(births[row.species] or 0)+1
                    serial=serial+1
                    local baby=mon('baby'..serial,row.species)
                    baby.plus=G.birth(g,row.species,G.plus(a,b,10))
                    kids[#kids+1]=baby
                end
                for _,m in ipairs(roster) do if not spent[m.id] then kids[#kids+1]=m end end
                roster=kids
            end
            assert(serial==5 and births.X==1 and births.High==1 and births.Low==1)
        """)

    def test_manual_roster_change_replaces_a_longer_valid_route_and_keeps_an_equal_one(self):
        self.vm.execute("""
            local rules={X={{'Large','Partner'},{'Quick','Spare'},{'Peer','Spare'}},
                Large={{'Left','Right'}},Left={{'A','B'}},Quick={{'C','D'}},Peer={{'E','F'}}}
            local initial={mon('a','A'),mon('b','B'),mon('r','Right'),mon('p','Partner')}
            local s=source(initial,rules,{ab={'Left'}},{'X'})
            s.raw.pairSession='room'
            run(s)
            assert(s.wantedRoute.steps.Left==1 and s.wantedRoute.goals.X.remaining==3)
            local roster={table.unpack(initial)}
            for _,id in ipairs({'C','D','Spare'}) do roster[#roster+1]=mon(id,id) end
            local function revisit(offers)
                local fresh=source(roster,rules,offers,{'X'})
                fresh.db=s.db; fresh.raw.pairSession='room'; run(fresh)
                return fresh.wantedRoute
            end
            local plan=revisit({ab={'Left'},CD={'Quick'}})
            assert(plan.steps.Quick==1 and not plan.steps.Left and plan.goals.X.remaining==2)
            -- A different route with the same cost arrives manually. It
            -- should not churn the previously selected two-birth route.
            for _,id in ipairs({'E','F'}) do roster[#roster+1]=mon(id,id) end
            plan=revisit({ab={'Left'},CD={'Quick'},EF={'Peer'}})
            assert(plan.steps.Quick==1 and not plan.steps.Peer)
            for _,m in ipairs(roster) do if m.id=='C' then m.protected=true;m.favorite=true end end
            plan=revisit({ab={'Left'},CD={'Quick'},EF={'Peer'}})
            assert(plan.steps.Peer==1 and not plan.steps.Quick and not plan.held.C)
        """)

    def test_large_query_budget_responds_to_cost_and_tick_rate_with_a_hard_cap(self):
        self.vm.execute("""
            local s={total=499500,checked=5000,queryWork=0.05}
            assert(P.queryBudget(s,0)==0.006 and P.queryBudget(s,1/30)==0.006)
            s.queryWork=1
            assert(P.queryBudget(s,2/30)==0.013)
            for i=1,90 do P.queryBudget(s,2/30+i/60) end
            local budget=P.queryBudget(s,15)
            assert(budget>0.007 and budget<0.008)
            s.checked=s.total
            assert(P.queryBudget(s,16)==0.006)
        """)

    def test_sparse_cleanup_distributes_partners_when_every_species_is_registered(self):
        self.vm.execute("""
            local db={species={},skills={t={name='t'},u={name='u'}},maxPoints={t=100,u=100},
                evolutions={},recipeGroups={}}
            for _,k in ipairs({'Parent','Known'}) do db.species[k]={name=k,rank='G',innate='t'} end
            local raw={monsters={},registered={Parent=true,Known=true}}
            for i=1,256 do raw.monsters[i]=mon(('%03d'):format(i),'Parent') end
            local function choices() return {'Known'} end
            local function skills() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end
            local s=assert(P.begin(raw,db,assert(require('upgrade_plan').new(db)),choices,skills))
            local rows=run(s)
            assert(s.input.sparseCleanup and s.nativeOffers==256*255//2 and #s.input.pairs<s.nativeOffers//2)
            local degree,used={},{}
            for _,e in ipairs(s.input.pairs) do
                degree[e.a]=(degree[e.a] or 0)+1
                degree[e.b]=(degree[e.b] or 0)+1
            end
            -- Starting every sample at the first partner creates hubs with
            -- 255 neighbours and leaves most of the paddock unmatched.
            for _,m in ipairs(raw.monsters) do
                assert(degree[m.id] and degree[m.id]<64,m.id..' degree '..tostring(degree[m.id]))
            end
            assert(#rows>=120,'dense registered pool yielded '..#rows..' pairs')
            for _,row in ipairs(rows) do
                assert(row.species=='Known' and row.a~=row.b and not used[row.a] and not used[row.b])
                used[row.a],used[row.b]=true,true
            end
        """)

    def test_selected_intermediate_two_generations_away_counts_once_and_holds_its_consumer(self):
        self.vm.execute("""
            local rules={Mid={{'P','Q'}},A={{'Mid','R'}},X={{'A','S'}},Y={{'A','T'}}}
            local offers={pq={'Mid'}}
            local stock={mon('p','P'),mon('q','Q'),mon('r','R'),mon('s','S'),mon('t','T')}
            local s,g=source(stock,rules,offers,{'A','X','Y'})
            -- Keep enhancement out of this competition for a single A.
            g.rank.A=1
            local rows=run(s)
            local route=s.wantedRoute
            assert(#rows==1 and rows[1].species=='Mid')
            local owner=rows[1].wantedTarget
            assert(owner=='X' or owner=='Y',owner)
            local sibling=owner=='X' and 'Y' or 'X'
            assert(route.goals[owner].missing==0 and not route.goals[owner].manual)
            local mid=route.goals.A
            assert(mid.shared[owner] and mid.remaining==2 and mid.ready==1 and not mid.rejected)
            assert(rows[1].alsoTargets.A and not rows[1].alsoTargets[sibling])
            assert(route.goals[sibling].manual and route.goals[sibling].ready==0)
            assert(route.held.r and route.held[owner=='X' and 's' or 't'])
            assert(not route.held.p and not route.held.q)
        """)

    def test_training_sibling_allows_a_live_shared_intermediate_birth(self):
        self.vm.execute("""
            -- A is both a selected S rank and an ingredient of X. A live
            -- pair supplies both even while the other parent needs training.
            local rules={A={{'P','Q'}},X={{'A','S'}}}
            for _,targets in ipairs({{'A','X'},{'X','A'}}) do
                for _,level in ipairs({9,10}) do
                    local stock={mon('p','P'),mon('q','Q'),mon('s','S',level)}
                    local s=source(stock,rules,{pq={'A'}},targets,{X='X'})
                    local rows=run(s)
                    local goals=s.wantedRoute.goals
                    assert(#rows==1 and rows[1].species=='A' and rows[1].wantedFinal)
                    assert(rows[1].a=='p' and rows[1].b=='q')
                    assert(not goals.A.manual and goals.A.ready==1)
                    if level<10 then
                        assert(goals.X.manual and goals.X.ready==1 and goals.X.training.S==1)
                        assert(rows[1].xRouteGoal=='X' and rows[1].alsoTargets.A and goals.A.shared.X)
                    else
                        assert(not goals.X.manual and goals.X.ready==1 and goals.X.missing==0)
                    end
                end
            end
        """)

    def test_training_only_route_does_not_send_shared_goal_to_scout_held_parents(self):
        self.vm.execute("""
            local rules={Mid={{'P','Q'}},A={{'Mid','R'}},X={{'A','S'}},Z={{'J','K'}}}
            for _,targets in ipairs({{'X','A','Z'},{'Z','A','X'}}) do
                for _,level in ipairs({9,10}) do
                    local stock={mon('p','P'),mon('q','Q'),mon('r','R'),mon('s','S',level),mon('j','J'),mon('k','K')}
                    local s,g=source(stock,rules,{pq={'Mid'},jk={'Z'}},targets,{X='X'})
                    g.rank.A=1
                    local rows=run(s)
                    local goals=s.wantedRoute.goals
                    local a=goals.A
                    assert(goals.Z.ready==1 and not goals.Z.manual)
                    assert(not a.rejected and a.missing==0 and not next(a.needs))
                    assert(#rows==2 and not a.manual and not a.waitingFor and a.ready==1)
                    assert(a.shared.X and a.remaining==2 and goals.X.ready==1)
                    local mid=rows[1].species=='Mid' and rows[1] or rows[2]
                    assert(mid.species=='Mid' and mid.xRouteGoal=='X' and mid.alsoTargets.A)
                    if level==9 then assert(goals.X.training.S==1) end
                end
            end
        """)

    def test_real_four_goals_share_one_checked_birth_without_recruiting_its_parents_twice(self):
        self.vm.execute("""
            local data,names=require('species_recipes').species,require('local_names').species
            local function k(id) return data[id][1] end
            local db={species={},skills={}}
            for _,v in pairs(data) do db.species[v[1]]={name=names[v[1]],rank=v[3]} end
            -- Use the shipped four-grandparent recipes, with synthetic live offers.
            local targets={k(486),k(576),k(585),k(526)}
            local function offer(a,b,id)
                return {a=tostring(a),b=tostring(b),children={{species=k(id),rank=G.grade(data[id][3])}}}
            end
            local pairs={offer(1,2,526),offer(3,4,533),offer(7,8,366),offer(9,10,576),offer(11,12,585)}
            local settings={wantedEnabled=true,wantedSpecies=targets,moleDlc=true}
            for _,level in ipairs({9,10}) do
                local raw={registered={},monsters={},pedigree={}}
                for i,n in ipairs({433,410,533,551,519,469,331,366,217,120,421,548}) do
                    raw.monsters[i]=mon(tostring(i),k(n),i==6 and level or 20)
                    raw.registered[k(n)]=true
                end
                local filter=assert(P.prepare(raw,{maxPlus=100,protectMaxPlus=false,wantedSpecies=targets,wantedIgnoreLimits=true}))
                local scan={raw=raw,db=db,eligible=filter.eligible,input={pairs=pairs,parentContext=filter,pulse=function() end}}
                local route=R.select(scan,pairs,targets)
                local births,alternate=0,{}
                for _,r in ipairs(route.rows) do
                    if r.species==k(526) then
                        births=births+1
                        alternate[#alternate+1]={a=r.a,b=r.b,species=k(3)}
                    else alternate[#alternate+1]=r end
                end
                assert(births==1 and not raw.registered[k(526)])
                local function guide(selected)
                    return require('wanted_view').scouting(raw,db,settings,route,selected)
                end
                local list=guide(route.rows)
                if level==9 then
                    assert(#list==1 and list[1].id==k(486))
                    local items=list[1].advice.items
                    assert(#items==1 and items[1].mode=='training' and items[1].uid=='6')
                    -- Giving the two parents to an unrelated pair removes the credit.
                    assert(#guide(alternate)[1].advice.items>1)
                else assert(#list==0) end
                assert(not raw.registered[k(526)] and #raw.monsters==12)
            end
        """)

    def test_native_talent_check_cancels_both_goals_on_one_multigeneration_route(self):
        self.vm.execute("""
            local rules={Mid={{'P','Q'}},A={{'Mid','R'}},X={{'A','S'}}}
            local stock={mon('p','P'),mon('q','Q'),mon('r','R'),mon('s','S')}
            for i=2,#stock do stock[i].skills={{id='u',points=0},{id='v',points=0}} end
            local fixture,g=source(stock,rules,{pq={'Mid'}},{'A','X'},nil,nil,nil,{t=1})
            g.rank.A=1
            local function preview() return {slots=2,skills={{id='u',points=0},{id='v',points=0}}} end
            local s=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,preview,nil,fixture.input.parentContext))
            assert(#run(s)==0)
            for _,id in ipairs({'A','X'}) do
                local d=s.wantedRoute.goals[id]
                assert(d.manual and d.blockers.reserve and d.ready==0)
            end
            for _,id in ipairs({'p','q','r','s'}) do assert(s.wantedRoute.held[id],id) end
        """)

    def test_multiple_batches_one_sample_and_manually_changed_roster(self):
        self.vm.execute("""
            local rules={X={{'AB','CD'}}, AB={{'A','B'}}, CD={{'C','D'}}}
            local first={mon('1','A'),mon('2','B'),mon('3','A'),mon('4','B'),mon('5','C')}
            local s=source(first,rules,{['12']={'AB','Other'},['34']={'AB','Other'},['15']={'Rare'}},{'X'})
            local rows=run(s)
            assert(count(rows,'wantedTarget','X')==0 and s.wantedRoute.held['5'])
            assert(not s.wantedRoute.steps.AB and s.wantedRoute.goals.X.missing==1 and s.wantedRoute.goals.X.manual)
            -- The produced sample lives in the paddock; its level can be raised
            -- later. The other branch is now ready.
            local mid={mon('6','AB',1),mon('5','C'),mon('7','D'),mon('8','A'),mon('9','B')}
            s=source(mid,rules,{['57']={'CD'},['89']={'AB','New'}},{'X'})
            -- A legal alternative can produce AB without waiting for the low-level copy.
            rows=run(s);assert(s.wantedRoute.steps.CD==1 and s.wantedRoute.steps.AB==1)
            table.remove(mid,1)
            s=source(mid,rules,{['57']={'CD'},['89']={'AB'}},{'X'})
            rows=run(s);assert(s.wantedRoute.steps.CD==1 and s.wantedRoute.steps.AB==1)
            s=source({mon('6','AB'),mon('a','CD')},rules,{['6a']={'Other','X'}},{'X'})
            rows=run(s);assert(#rows==1 and rows[1].species=='X' and rows[1].wantedFinal)
            local checked=assert(P.firstOnly(s,rows[1]));assert(checked.wantedFinal)
            for floor=1,2 do
                local pin=source({mon('6','AB'),mon('a','CD')},rules,{['6a']={'Other','X'}},{'X'},
                    nil,nil,nil,{t=floor})
                local picked=run(pin)
                if floor==1 then
                    assert(#picked==1 and picked[1].wantedFinal and picked[1].species=='X')
                    assert(require('batch').prepare(picked,pin.raw,'room',pin.input.parentContext.policy))
                else assert(#picked==0) end
            end
            s=source({mon('6','AB'),mon('a','CD')},rules,{['6a']={'Other','X'}},{'X'},nil,{X=true})
            rows=run(s);assert(not s.wantedRoute)
        """)

    def test_alternative_inventory_and_hard_limits(self):
        self.vm.execute("""
            local rules={T={{'A','B'},{'C','D'}},A={{'p','q'}},C={{'r','s'}}}
            local s=source({mon('1','p'),mon('2','q'),mon('3','r'),mon('4','s'),mon('5','D')},
                rules,{['12']={'A'},['34']={'C'},['15']={'Shiny'}},{'T'})
            local rows=run(s)
            assert(s.wantedRoute.steps.C==1 and not s.wantedRoute.steps.A and s.wantedRoute.held['5'])
            s=source({mon('3','r',20,true),mon('4','s'),mon('5','D')},rules,{['34']={'C'}},{'T'})
            rows=run(s);assert(#rows==0 and not s.wantedRoute.steps.C)
            s=source({mon('1','p'),mon('2','q')},rules,{['12']={'T','New'}},{'T'},{T='A'})
            rows=run(s);assert(not s.wantedRoute)
        """)

    def test_conflicting_concrete_offers_and_seeded_discovery(self):
        self.vm.execute("""
            local m={mon('1','p'),mon('2','q'),mon('3','r'),mon('4','s'),mon('5','z')}
            local s=source(m,{},{['12']={'X'},['34']={'X','New'}},{'X'})
            local rows=run(s)
            assert(count(rows,'species','X')==1 and count(rows,'species','New')==1)
            for _,w in ipairs({{'T','U'},{'U','T'}}) do
                s=source(m,{},{['12']={'T','U'},['34']={'T'}},w)
                rows=run(s);assert(#rows==2 and count(rows,'species','T')==1 and count(rows,'species','U')==1)
            end
            s=source(m,{T={{'A','B'}}},{['12']={'A'},['34']={'A'},['13']={'B'},['25']={'B'}},{'T'})
            rows=run(s)
            assert(s.wantedRoute.goals.T.missing==0)
            assert(count(rows,'species','A')==1 and count(rows,'species','B')==1)
            -- T is requested in its own right and as an ingredient for U.
            -- One birth registers T and supplies the next generation's parent.
            s=source(m,{U={{'T','z'}}},{['12']={'T'},['34']={'T','New'}},{'U','T'})
            rows=run(s)
            assert(count(rows,'species','T')==1 and count(rows,'species','New')==1)
            assert(s.wantedRoute.goals.U.missing==0 and s.wantedRoute.held['5'])
        """)

    def test_pedigree_rebuild_prefers_spares_with_room_for_the_next_generation(self):
        self.vm.execute("""
            local ac,bd=G.carrier('A','C'),G.carrier('B','D')
            local rules={T={{ac,bd}},[ac]={{'A','C'}},[bd]={{'B','D'}}}
            local m={mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D'),mon('5','A')}
            m[1].skills={{id='unique',points=0}}
            local s,g=source(m,rules,{['13']={'foo'},['35']={'foo'},['24']={'bar'}},
                {'T'},nil,nil,nil,{unique=1})
            g.carriers[ac]={'A','C'};g.carriers[bd]={'B','D'};g.rank[ac],g.rank[bd]=nil,nil
            local p=R.select(s,{{a='1',b='3',children={{species='foo',rank=1}}},
                {a='2',b='4',children={{species='bar',rank=1}}},
                {a='3',b='5',children={{species='foo',rank=1}}}}, {'T'})
            assert(p.pedigreePins['5'] and not p.pedigreePins['1'])
            assert(#p.rows==2 and p.goals.T.remaining==3)
        """)

    def test_four_grandparents_and_competing_final_goals(self):
        self.vm.execute("""
            local ac=G.carrier('A','C');local bd=G.carrier('B','D')
            local rules={T={{ac,bd}},[ac]={{'A','C'}},[bd]={{'B','D'}}}
            local first={mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D')}
            local s,g=source(first,rules,{['13']={'foo'},['24']={'bar'}},{'T'})
            g.carriers[ac]={'A','C'};g.carriers[bd]={'B','D'};g.rank[ac],g.rank[bd]=nil,nil
            local rows=run(s);assert(count(rows,'wantedTarget','T')==2 and s.wantedRoute.steps.foo==1 and s.wantedRoute.steps.bar==1)
            s,g=source({mon('5','foo',2),mon('2','B'),mon('4','D')},rules,{['24']={'bar'}},{'T'},nil,nil,{['5']={'A','C'}})
            g.carriers[ac]={'A','C'};g.carriers[bd]={'B','D'};g.rank[ac],g.rank[bd]=nil,nil
            rows=run(s);assert(#rows==0 and s.wantedRoute.held['2'] and s.wantedRoute.held['4'] and s.wantedRoute.held['5'])
            local text=explanation(s,'T',true,rows)
            assert(text:find('A  +  C  →  foo',1,true) and s.wantedRoute.goals.T.blockers.training,text)
            assert(not text:find('%z'))
            s=source({mon('1','A'),mon('2','B'),mon('3','C'),mon('4','D')},{T={{'K','Q'}},U={{'K','R'}}},
                {['12']={'K'},['34']={'K'}},{'T','U'})
            rows=run(s);assert(#rows==0 and s.wantedRoute.goals.T.manual and s.wantedRoute.goals.U.manual)
        """)

    def test_verified_genealogy_survives_restart_and_rejects_other_roster(self):
        with TemporaryDirectory() as folder:
            self.vm.globals().journal = (Path(folder)/'ancestry').as_posix()
            self.vm.execute("""
                local p=require('species_pedigree')
                local raw={monsters={mon('1','Dragon'),mon('2','Slime'),mon('3','Witness')}}
                assert(p.remember(raw,'4','Odd','1','2',journal))
                local nextRoster={monsters={mon('3','Witness'),mon('4','Odd')}}
                assert(p.known(nextRoster,journal)['4'][1]=='Dragon')
                nextRoster.monsters[1].kind='Foreign'
                assert(not p.known(nextRoster,journal)['4'])
                local before={monsters={mon('a','A'),mon('b','B'),mon('c','C'),mon('d','D')}}
                local mid={monsters={mon('c','C'),mon('d','D'),mon('e','E')}}
                local last={monsters={mon('e','E'),mon('f','F')}}
                assert(not p.remember(before,'e','E','a','b',journal,last))
                assert(p.remember(before,'e','E','a','b',journal,mid))
                assert(p.remember(mid,'f','F','c','d',journal,last))
                package.loaded.species_pedigree=nil
                local saved=require('species_pedigree').known(last,journal)
                assert(saved.e[1]=='A' and saved.e[2]=='B' and saved.f[1]=='C' and saved.f[2]=='D')
            """)

    def test_special_only_species_are_not_promoted_to_routes_even_by_stale_preferences(self):
        self.vm.execute("""
            local db={species={gift={rank='X',name='Gift'},['ケイローン']={rank='X',name='Result'},
                a={rank='G',name='A'},b={rank='G',name='B'}},skills={}}
            local monsters={mon('a','a'),mon('b','b')}
            local raw={monsters=monsters,registered={},pedigree={}}
            local filtered=assert(P.prepare(raw,{wantedSpecies={'gift','ケイローン'}}))
            local scan=assert(P.begin(raw,db,nil,function() return {} end,nil,nil,filtered))
            assert(#scan.wanted==1 and scan.wanted[1]=='ケイローン')
            local route=R.select(scan,{},filtered.policy.wantedSpecies)
            assert(not route.goals.gift and route.goals['ケイローン'].missing>0)
            assert(not next(route.held) and #route.rows==0)
        """)

    def test_first_birth_rules_cover_fixed_family_and_four_grandparent_inputs(self):
        self.vm.execute("""
            local data={species={
                {'gift','alone','X'}, {'needsSelf','one','S'}, {'familySelf','two','S'},
                {'quadSelf','three','X'}, {'a','base','G'}, {'b','base','G'},
                {'family','four','S'}, {'quad','five','X'}, {'special','six','S'},
                {'lower','two','G'}},
                recipes={{2,false,2,5},{3,'S','two','base'},{4,false,5,6,4,6},
                    {7,'G','base','base'},{8,false,5,6,5,6},{9,false,9,6},{9,false,5,6}}}
            package.loaded.species_recipes=data
            package.loaded.species_route_graph=nil
            local graph=require('species_route_graph')
            local db={species={}}
            for _,s in ipairs(data.species) do db.species[s[1]]={name=s[1],rank=s[3]} end
            local g=graph.build(db)
            for _,id in ipairs({'gift','needsSelf','familySelf','quadSelf'}) do
                assert(not graph.canPlan(db,id) and not g.rules[id],id)
            end
            for _,id in ipairs({'family','quad','special'}) do
                assert(graph.canPlan(db,id) and g.rules[id],id)
            end
            assert(#g.rules.special==1 and #g.rules.quad==3)
        """)

    def test_real_recipe_catalog_and_top_rank_chain(self):
        self.vm.execute("""
            local fact=require('species_recipes')
            local db={species={}};local speciesCount=0
            for _,s in pairs(fact.species) do speciesCount=speciesCount+1;db.species[s[1]]={catalogId=s[1],rank=s[3]} end
            assert(speciesCount==580 and #fact.recipes==850)
            local g=G.build(db);local total=0
            for _ in pairs(g.carriers) do total=total+1 end
            assert(total>60)
            assert(g.rules['竜王'] and g.rank['竜王']==8)
            local r=fact.species
            local expected=false
            for _,recipe in ipairs(g.rules[r[533][1]]) do
                if recipe[1]==r[423][1] and recipe[2]==r[425][1]
                    or recipe[1]==r[425][1] and recipe[2]==r[423][1] then expected=true end
            end
            assert(expected)
        """)

    def test_real_catalog_four_goals_with_dense_and_unreachable_offers(self):
        self.vm.execute("""
            local data=require('species_recipes')
            local db={species={}};local monsters,eligible,wants,children={},{},{},{}
            for i=1,1000 do
                local s=data.species[i]
                if s then
                    db.species[s[1]]={catalogId=s[1],rank=s[3]}
                    if #monsters<110 then monsters[#monsters+1]=mon(tostring(i),s[1]) end
                    if i>125 and i<200 then children[#children+1]=s[1] end
                    if i>500 and (s[3]=='X' or s[3]=='S') and #wants<4 then wants[#wants+1]=s[1] end
                end
            end
            local raw={monsters=monsters,registered={},pedigree={}}
            for _,m in ipairs(monsters) do raw.registered[m.kind]=true end
            local scan={raw=raw,db=db,eligible=monsters,input={parentContext=assert(P.prepare(raw,{}))}}
            local offers={}
            for i,a in ipairs(monsters) do
                for j=i+1,#monsters do
                    local b=monsters[j]
                    local x=children[1+(i*j)%#children]; local y=children[1+(i+j)%#children]
                    offers[#offers+1]={a=a.id,b=b.id,children={{species=x,rank=2},{species=y,rank=2}}}
                end
            end
            local function inspect(input)
                local slices,largest,total,deadline=0,0,0,0
                scan.input.pulse=function() if os.clock()>=deadline then coroutine.yield() end end
                local th=coroutine.create(function() return R.select(scan,input,wants) end)
                local out
                repeat
                    local start=os.clock();deadline=start+0.002
                    local ok,value=coroutine.resume(th);assert(ok,value);out=value
                    local elapsed=os.clock()-start
                    slices=slices+1;largest=math.max(largest,elapsed);total=total+elapsed
                until coroutine.status(th)=='dead'
                local seen,n={},0
                for _,w in ipairs(wants) do assert(out.goals[w]) end
                for _,row in ipairs(out.rows) do
                    assert(not seen[row.a] and not seen[row.b]);seen[row.a],seen[row.b]=true,true;n=n+1
                end
                return {pairs=#input,births=n,slices=slices,largest=largest,total=total}
            end
            assert(#wants==4 and #offers==5995)
            perfDense=inspect(offers);perfUnreachable=inspect({})
        """)

    def test_discovery_leaves_both_parents_of_a_reserve_withheld_goal_untouched(self):
        self.vm.execute("""
            local monsters={mon('1','P'),mon('2','Q'),mon('3','R'),mon('4','S'),mon('5','K'),mon('6','L')}
            for i=5,6 do monsters[i].skills={{id='u',points=0},{id='v',points=0}} end
            local rules={X={{'P','Q'}},Y={{'R','S'}}}
            local offers={['12']={'X'},['34']={'Y'},['35']={'New'},['56']={'Old'}}
            -- Each goal costs one of four copies of t. Only one can run.
            -- 35 could return t and unlock New, but 3 is reserved for Y.
            local fixture=source(monsters,rules,offers,{'X','Y'},nil,{Old=true},nil,{t=3})
            local function preview(a,b,child)
                local trees={X={'t','u'},Y={'t','u'},New={'t','u','v'},Old={'u','v'}}
                local skills={}
                for i,id in ipairs(trees[child]) do skills[i]={id=id,points=0} end
                return {slots=#skills,skills=skills}
            end
            local scan=assert(P.begin(fixture.raw,fixture.db,nil,fixture.children,preview,nil,fixture.input.parentContext))
            local rows=checkDiscoveries(scan,offers,2,{'X'})
            assert(count(rows,'wantedTarget','X')==1 and count(rows,'species','Old')==1)
            assert(scan.wantedRoute.goals.Y.ready==0)
            local initial=R.select(scan,scan.input.pairs,scan.wanted)
            assert(initial.steps.X==1 and initial.steps.Y==1)
        """)
