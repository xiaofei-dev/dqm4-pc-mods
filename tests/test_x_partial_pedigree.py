"""Reuse live four-grandparent lineages in direct and nested Monsterpedia goals."""
from itertools import combinations
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS as SCRIPTS


class PartialPedigreeTests(unittest.TestCase):
    grandparents = (458, 460, 456, 77)

    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local P=require('pair_search')
            local scout=require('scout_tasks')
            local recipes=require('species_recipes')
            local function k(n) return recipes.species[n][1] end

            -- Only the ranch and native offers are simulated. Use the shipped
            -- recipe graph, including all three possible grandparent splits.
            function ranch(four,graph,configure)
                local db={species={},skills={},wantedGraph=graph}
                for _,v in pairs(recipes.species) do db.species[v[1]]={name=v[1],rank=v[3]} end
                local rules={maxPlus=100,protectMaxPlus=false,wantedIgnoreLimits=true,thresholds={},
                    wantedSpecies=four and {k(486),k(384),k(380),k(523)} or {k(380)},
                    treeLocks=four and {[k(523)]=true} or {}}
                local registered={}
                for _,n in ipairs({493,534,552,458,460,456,77}) do registered[k(n)]=true end
                return function(roster,ancestry,offers,inherited,young,minimum)
                    rules.minLevel=minimum
                    local raw={monsters={},registered=registered,pedigree=ancestry}
                    local index={}
                    for id,number in pairs(roster) do
                        local level=type(young)=='table' and young[id] or (id==young and 1 or 20)
                        local m={kind=k(number),id=id,level=level,plus=0,protected=false,skills={},unspent=0}
                        index[id]=m
                        for i=1,3 do
                            local sid=inherited and inherited[id] and inherited[id][i] or id..i
                            db.skills[sid]={name=sid}
                            rules.thresholds[sid]=1
                            m.skills[i]={id=sid,points=0}
                        end
                        raw.monsters[#raw.monsters+1]=m
                    end
                    table.sort(raw.monsters,function(a,b)return a.id<b.id end)
                    local function native(a,b)
                        local n=offers[a..b] or offers[b..a]
                        return n and {k(n)} or {}
                    end
                    local function inherit(a,b)
                        local list={}
                        for _,id in ipairs({a,b}) do
                            for _,skill in ipairs(index[id].skills) do list[#list+1]=skill end
                        end
                        return {skills=list,slots=3}
                    end
                    if configure then configure(rules,index) end
                    local s=assert(P.begin(raw,db,nil,native,inherit,nil,assert(P.prepare(raw,rules))))
                    s.moleDlc=true
                    for _=1,1000 do
                        local done,rows=P.step(s,100,0.05)
                        assert(done~=nil,rows)
                        if done then return s,rows end
                    end
                    error('scan timeout')
                end
            end

            local function check(s,rows,expected,missing)
                local goal=assert(s.wantedRoute.goals[k(380)])
                assert(goal.ready==#rows and goal.missing>0)
                for _,r in ipairs(rows) do
                    local key=r.a<r.b and r.a..r.b or r.b..r.a
                    assert(expected[key] and r.species==k(expected[key]),key)
                    assert(r.xRouteGoal==k(380) and r.wantedTarget==k(380) and not r.wantedFinal)
                    local loss=0
                    for _,n in pairs(r.xReserveLoss or {}) do loss=loss+n end
                    assert(#r.skills==3 and loss==3)
                    expected[key]=nil
                end
                assert(not next(expected),'skipped '..tostring(next(expected)))
                for _,section in ipairs(scout.sections(s.raw,s.db,s.wanted,s.wantedRoute,true,{})) do
                    if section.portraitKind==k(380) then
                        for _,item in ipairs(section.members) do
                            for _,n in ipairs({458,460,456,77,494}) do
                                if item.kind==k(n) then
                                    assert(missing[n] and item.count==1,'redundant scout '..item.kind)
                                    missing[n]=nil
                                end
                            end
                        end
                        assert(not next(missing),'omitted missing grandparent')
                        return
                    end
                end
                error('no Dark Dream task section')
            end

            function advance(four,i,j,m,n)
                local scan=ranch(four)
                local s,rows=scan({a=i,b=j},{},{ab=i})
                check(s,rows,{ab=i},{[m]=true,[n]=true})
                local skills={c=rows[1].skills}
                local ancestry={c={k(i),k(j)}}

                -- Extra copies of the same grandparents should not trigger
                -- the same costly cross a second time while its sibling is missing.
                s,rows=scan({c=i,p=i,q=j},ancestry,{pq=i,cp=i,cq=i},skills)
                check(s,rows,{},{[m]=true,[n]=true})
                assert(s.wantedRoute.held.c)

                -- After levelling the first offspring and catching the two
                -- missing grandparents, even valid c crosses must be skipped.
                s,rows=scan({c=i,x=m,y=n},ancestry,{xy=m,cx=i,cy=i},skills)
                check(s,rows,{xy=m},{})
                assert(s.wantedRoute.held.c)
                skills.d=rows[1].skills
                ancestry.d={k(m),k(n)}

                -- Only two live parents remain. The outer X still lacks three
                -- other materials but the intermediate S can be made now.
                s,rows=scan({c=i,d=m},ancestry,{cd=494},skills)
                check(s,rows,{cd=494},{})
            end

            function newborn(four)
                local scan=ranch(four)
                local blood={c={k(458),k(460)}}
                -- Do not replace a level-one carrier with another cross of
                -- spare grandparents, even when it would earn a ready pair.
                local s,rows=scan({c=458,p=458,q=460},blood,{pq=458},nil,'c')
                check(s,rows,{},{[456]=true,[77]=true})
                assert(s.wantedRoute.held.c and s.wantedRoute.goals[k(380)].training[k(458)]==1)
                s,rows=scan({c=458,x=456,y=77},blood,{xy=456},nil,'c')
                check(s,rows,{xy=456},{})
                assert(s.wantedRoute.held.c and s.wantedRoute.goals[k(380)].training[k(458)]==1)
            end

            function dragon()
                local scan=ranch(true)
                local id=k(486)
                local stock={c=534,d=331,p=469,q=534,x=331,y=366}
                local blood={c={k(469),k(534)},d={k(331),k(366)}}
                -- Cache a different grandparent split before the two
                -- completed halves arrive in the same workshop session.
                local s,rows=scan({p=469,q=534,x=331,y=366},{},{px=469,qy=534})
                assert(#rows==2)
                local offers={pq=534,xy=331,px=469,qy=534,py=469,qx=534}
                s,rows=scan(stock,blood,offers,nil,'c')
                local d=s.wantedRoute.goals[id]
                assert(#rows==0 and d.ready==0 and d.remaining==1 and d.missing==0)
                assert(d.held.c and d.held.d and d.training[k(534)]==1)
                for _,uid in ipairs({'p','q','x','y'}) do assert(not d.held[uid]) end
                local count=0
                for _,group in ipairs(scout.sections(s.raw,s.db,s.wanted,s.wantedRoute,true,{})) do
                    if group.portraitKind==id then
                        for _,m in ipairs(group.members) do
                            assert(m.kind==k(534) and m.mode=='training' and m.count==1)
                            count=count+1
                        end
                    end
                end
                assert(count==1)

                -- Another mature copy with the same parents can finish
                -- immediately. Neither an ordinary spare nor a different
                -- split should be used to rebuild the juvenile.
                stock.e,blood.e,offers.de=469,{k(534),k(469)},486
                s,rows=scan(stock,blood,offers,nil,'c')
                assert(#rows==1 and rows[1].species==id and rows[1].wantedFinal)
                assert(not s.wantedRoute.goals[id].held.c)
                stock.e,blood.e,offers.de=nil,nil,nil
                offers.cd=486
                s,rows=scan(stock,blood,offers)
                assert(#rows==1 and rows[1].species==id and rows[1].wantedFinal)
                assert(#assert(P.subset(s,rows))==1)

                -- Once the child disappears, the previous restriction must
                -- be gone even though the database and cached graph survive.
                stock.c,offers.cd=nil,nil
                s,rows=scan(stock,blood,offers)
                assert(#rows==1 and rows[1].species==k(534) and rows[1].xRouteGoal==id)
                assert(s.wantedRoute.held.d and s.wantedRoute.goals[id].remaining==2)
                stock.c,stock.d=534,nil
                s,rows=scan(stock,blood,offers,nil,'c')
                assert(#rows==1 and rows[1].species==k(331) and rows[1].xRouteGoal==id)
                assert(s.wantedRoute.held.c and s.wantedRoute.goals[id].training[k(534)]==1)
            end

            function dragonMinimum()
                require('synth_locale').set('zh-Hans')
                local scan,id=ranch(true),k(486)
                local stock={c=534,d=331,p=469,q=534}
                local blood={c={k(469),k(534)},d={k(331),k(366)}}
                local offers={cd=486,pq=534}
                local levels={c=1,d=50,p=50,q=50}
                local function checkMinimum(minimum,level)
                    levels.c=level
                    local s,rows=scan(stock,blood,offers,nil,levels,minimum)
                    local route=s.wantedRoute
                    local plan=route.goals[id]
                    assert(plan.minLevel==minimum and plan.missing==0 and plan.remaining==1)
                    local settings={minLevel=minimum,wantedEnabled=true,wantedSpecies={id},
                        wantedIgnoreLimits=true,moleDlc=true}
                    local model=require('wanted_view').model(s.raw,s.db,settings,route,rows)
                    local row
                    for _,r in ipairs(model.rows) do if r.id==id then row=r end end
                    local root=model.planTree(row).rows[1]
                    local picture=root.routePicture
                    local carrier=picture.first.uid=='c' and picture.first or picture.second
                    assert(carrier.uid=='c' and carrier.lineageMet and carrier.level==level)
                    if level>=minimum then
                        assert(not carrier.threshold and not next(plan.training))
                        assert(#rows==1 and rows[1].species==id and rows[1].wantedFinal)
                        local selected=assert(P.subset(s,rows))
                        local policy=assert(require('parent_policy').copy(s.input.parentContext.policy))
                        local batch=require('batch')
                        assert(#selected==1 and policy.minLevel==minimum)
                        assert(batch.prepare(selected,s.raw,'room',policy))
                        policy.minLevel=level+1
                        assert(not batch.prepare(selected,s.raw,'room',policy))
                        return
                    end
                    assert(#rows==0 and plan.held.c and plan.held.d and plan.training[k(534)]==1)
                    assert(carrier.threshold==minimum)
                    assert(root.sections[1].text:find('Lv.'..level..' → '..minimum,1,true))
                    local hint='练到 '..minimum..' 级'
                    assert(row.brief:find(hint,1,true),row.brief)
                    local field=scout.forecast(s.raw,s.db,settings,{})
                    for _,source in ipairs({route,field.wantedRoute}) do
                        local groups=scout.sections(s.raw,s.db,{id},source,true,{})
                        assert(#groups==1 and #groups[1].members==1)
                        local task=groups[1].members[1]
                        assert(task.mode=='training' and task.uid=='c' and task.threshold==minimum)
                        assert(task.action==hint and task.reason=='Lv.'..level)
                    end
                end
                -- Raising the floor must pause a previously ready pair.
                checkMinimum(30,1)
                checkMinimum(30,29)
                checkMinimum(30,30)
                checkMinimum(40,30)
                checkMinimum(40,39)
                checkMinimum(40,40)
            end

            function directPsaro()
                local id,reserve=k(494),true
                local scan=ranch(false,nil,function(rules,index)
                    rules.wantedSpecies={id}
                    -- Spare p can breed for this route, but not in cleanup.
                    rules.protectMaxPlus=true
                    index.p.plus=100
                    rules.thresholds={}
                    if reserve then
                        for _,m in ipairs({index.c,index.d}) do
                            for _,tree in ipairs(m.skills) do rules.thresholds[tree.id]=1 end
                        end
                    end
                end)
                local stock={c=458,d=456,p=458,q=460}
                local blood={c={k(458),k(460)},d={k(456),k(77)}}
                local offers={pq=458,cd=494}
                local levels={c=29,d=50,p=50,q=50}
                local s,rows=scan(stock,blood,offers,nil,levels,30)
                local d=s.wantedRoute.goals[id]
                assert(#rows==0 and d.held.c and d.held.d and d.remaining==1)
                local tasks=scout.sections(s.raw,s.db,{id},s.wantedRoute,true,{})
                assert(#tasks==1 and #tasks[1].members==1)
                local task=tasks[1].members[1]
                assert(task.mode=='training' and task.uid=='c' and task.threshold==30)

                -- A standalone S does not inherit an X route's talent exception.
                levels.c=30
                s,rows=scan(stock,blood,offers,nil,levels,30)
                d=s.wantedRoute.goals[id]
                assert(#rows==0 and d.blockers.reserve and not next(d.training))
                reserve=false
                s,rows=scan(stock,blood,offers,nil,levels,30)
                assert(#rows==1 and rows[1].species==id and rows[1].wantedFinal)
                stock.c=nil
                s,rows=scan(stock,blood,offers,nil,levels,30)
                assert(#rows==1 and rows[1].wantedTarget==id and rows[1].species==k(458))
            end

            function nestedLineage(four)
                local scan=ranch(four)
                local blood={c={k(458),k(460)},d={k(456),k(77)}}
                local s,rows=scan({c=458,d=456,p=458,q=460,x=456,y=77},blood,
                    {pq=458,xy=456,px=458,qy=460,py=458,qx=460},nil,'c')
                check(s,rows,{},{})
                local d=s.wantedRoute.goals[k(380)]
                assert(d.held.c and d.held.d and d.training[k(458)]==1)
            end

            function repeatedLineage()
                local a,b,out=k(469),k(534),k(380)
                local slot=require('species_route_graph').carrier(a,b)
                local graph={rank={[a]=8,[b]=9,[out]=9},carriers={[slot]={a,b}},
                    outputs={out,slot},rules={[out]={{slot,slot}},[slot]={{a,b}}}}
                local scan=ranch(false,graph)
                local stock,blood={a=469,b=534,x=469,y=534,c=534},{c={a,b}}
                local s,rows=scan(stock,blood,{ab=534,xy=534},nil,'c')
                assert(#rows==1 and s.wantedRoute.held.c and s.wantedRoute.goals[out].remaining==2)
                stock.d,blood.d=469,{b,a}
                s,rows=scan(stock,blood,{ab=534,xy=534},nil,'c')
                assert(#rows==0 and s.wantedRoute.held.c and s.wantedRoute.held.d)
                assert(s.wantedRoute.goals[out].remaining==1 and graph.rules[slot][1])
            end

            function existingPsaro(four,young)
                local scan=ranch(four)
                local s,rows=scan({p=458,q=460,x=456,y=77},{},{pq=458,xy=456})
                check(s,rows,{pq=458,xy=456},{})
                -- Same room, all previous pairs still legal. A newly acquired
                -- Psaro must supersede the cached two-pair preview.
                s,rows=scan({c=494,p=458,q=460,x=456,y=77},{c={k(458),k(456)}},
                    {pq=458,xy=456},nil,young and 'c' or nil)
                check(s,rows,{},{})
                local d=s.wantedRoute.goals[k(380)]
                assert(s.wantedRoute.held.c and d.held.c)
                assert(not young or d.training[k(494)]==1)
            end

            function parallel(four)
                local s,rows=ranch(four)({a=458,b=460,x=456,y=77},{},{ab=458,xy=456})
                check(s,rows,{ab=458,xy=456},{})
            end
        """)

    def test_each_available_pair_then_sibling_then_death_psaro(self):
        for four in (False, True):
            for pair in combinations(self.grandparents, 2):
                with self.subTest(four=four, pair=pair):
                    sibling = [n for n in self.grandparents if n not in pair]
                    self.vm.globals().advance(four, *pair, *sibling)

    def test_level_one_half_is_preserved_while_its_sibling_advances(self):
        for four in (False, True):
            with self.subTest(four=four):
                self.vm.globals().newborn(four)

    def test_shenlong_keeps_finished_halves_until_training_or_removal(self):
        self.vm.globals().dragon()

    def test_shenlong_training_and_preview_follow_the_configured_minimum(self):
        self.vm.globals().dragonMinimum()

    def test_direct_s_psaro_waits_for_training_and_respects_talent_reserves(self):
        self.vm.globals().directPsaro()

    def test_spares_cannot_restart_a_completed_nested_death_psaro_lineage(self):
        for four in (False, True):
            with self.subTest(four=four):
                self.vm.globals().nestedLineage(four)

    def test_identical_lineage_slots_need_two_distinct_carriers(self):
        self.vm.globals().repeatedLineage()

    def test_do_not_breed_existing_psaro_again_from_spare_grandparents(self):
        for four in (False, True):
            for young in (True, False):
                with self.subTest(four=four, young=young):
                    self.vm.globals().existingPsaro(four, young)

    def test_both_halves_in_one_scan(self):
        for four in (False, True):
            with self.subTest(four=four):
                self.vm.globals().parallel(four)
