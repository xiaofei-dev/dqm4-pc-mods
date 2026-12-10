"""Compare Monsterpedia discoveries with real talent plans and reserve policies."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class DiscoveryPriorityTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local search=require('pair_search')
            local db={species={},skills={},maxPoints={},evolutions={Apprentice='Master'},
                recipeGroups={Fusion={{'Left'},{'Right'}}}}
            for _,id in ipairs({'Plain','Spare','Apprentice','Master','Left','Right','Fusion'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            for id,types in pairs({parent={'G','Plain'},specialist={'X','Master'},
                    common={'S','Plain'},adept={'F','Master'},newA={'F','Plain'},newB={'G','Spare'}}) do
                db.species[id]={name=id,rank=types[1],innate=types[2]}
            end
            local index=assert(require('upgrade_plan').new(db))
            assert(index.terminal.Master and index.terminal.Fusion)
            function parent(id,talent,points)
                -- +3 fits even G rank so these tests isolate discovery and talent ties.
                return {id=id,kind='parent',nickname='',level=20,plus=0,unspent=0,protected=false,
                    skills={{id=talent or 'Plain',points=points or 0}}}
            end
            function run(parents,pairsById,additionalKnown,thresholds,previousBirths,priorities,goal,resume)
                local registered={parent=true,common=true,specialist=true}
                for _,id in ipairs(additionalKnown or {}) do registered[id]=true end
                local raw={registered=registered,monsters=parents}
                local filter=assert(search.prepare(raw,{thresholds=thresholds,priorities=priorities}))
                local function choices(a,b)
                    if a>b then a,b=b,a end
                    return pairsById[a..b] or {}
                end
                -- The two native queries are the game boundary. Each candidate
                -- supplies its own innate talent in addition to the two parents.
                local function skills(a,b,child,allocation)
                    local totals={}
                    for _,id in ipairs({a,b}) do
                        local m=filter.byId[id]
                        for slot,talent in ipairs(m.skills) do
                            local added=allocation and allocation[id].skills[slot].add or 0
                            totals[talent.id]=(totals[talent.id] or 0)+talent.points+added
                        end
                    end
                    local options={[db.species[child].innate]=0}
                    for id,total in pairs(totals) do options[id]=total//2 end
                    if (totals.Apprentice or 0)>=100 then options.Master=options.Master or 0 end
                    if (totals.Left or 0)>=100 and (totals.Right or 0)>=100 then options.Fusion=0 end
                    local result={}
                    for id,points in pairs(options) do result[#result+1]={id=id,points=points} end
                    table.sort(result,function(x,y) return x.id<y.id end)
                    return {slots=math.min(3,#result),skills=result}
                end
                local scan=assert(search.begin(raw,db,index,choices,skills,nil,filter,goal))
                if resume then assert(search.restrict(scan,resume)) end
                scan.input.previousBirths=previousBirths
                local done,rows
                repeat
                    done,rows=search.step(scan,32,0.1)
                    assert(done~=nil,rows)
                until done
                local kinds,trees={},{}
                for _,row in ipairs(rows) do
                    kinds[row.species]=(kinds[row.species] or 0)+1
                    for _,id in ipairs(row.skills) do trees[id]=(trees[id] or 0)+1 end
                end
                return kinds,trees,rows,scan
            end
        """)

    def test_unregistered_child_beats_known_child_with_innate_graduate(self):
        self.vm.execute("""
            local parents={parent('a'),parent('b')}
            local choices={ab={'specialist','newA'}}
            local kinds,trees,rows=run(parents,choices)
            assert(#rows==1 and kinds.newA==1 and not trees.Master,'missed new species for an innate graduate')
            kinds,trees=run(parents,choices,{'newA'})
            assert(kinds.specialist==1 and trees.Master==1,'registered alternative still received discovery credit')
        """)

    def test_one_discovery_per_species_leaves_other_pair_free_for_a_graduate(self):
        self.vm.execute("""
            local parents={parent('a'),parent('b'),parent('c'),parent('d')}
            local choices={ab={'newA','specialist'},cd={'newA'}}
            local kinds,trees,rows=run(parents,choices)
            assert(#rows==2 and kinds.newA==1 and kinds.specialist==1 and trees.Master==1)
            choices.cd={'specialist','newB'}
            kinds,trees=run(parents,choices,{'newA','newB'})
            assert(kinds.specialist==1 and trees.Master==1,'default variety should split registered species')
            local talents={'discovery','talents','diversity','rank'}
            kinds,trees=run(parents,choices,{'newA','newB'},nil,nil,talents)
            assert(kinds.specialist==2 and trees.Master==2,'custom talent priority should keep both graduates')
        """)

    def test_earlier_planned_birth_cannot_earn_another_discovery(self):
        self.vm.execute("""
            local parents={parent('a'),parent('b')}
            local kinds,trees=run(parents,{ab={'newA','specialist'}},nil,nil,{newA=1})
            assert(kinds.specialist==1 and trees.Master==1)
            kinds=run(parents,{ab={'newA','newB','specialist'}},nil,nil,{newA=1})
            assert(kinds.newB==1)
        """)

    def test_rearranges_parents_for_two_discoveries_before_a_real_two_talent_fusion(self):
        self.vm.execute("""
            local parents={parent('a','Left',100),parent('b','Right',100),parent('c'),parent('d')}
            local choices={ab={'common'},cd={'common'},ac={'newA'},bd={'newB'}}
            local kinds,trees,rows=run(parents,choices)
            assert(#rows==2 and kinds.newA==1 and kinds.newB==1 and not trees.Fusion,'chose fusion over two discoveries')
            kinds,trees=run(parents,choices,{'newA','newB'})
            assert(kinds.newA==1 and kinds.newB==1 and not trees.Fusion)
            kinds,trees=run(parents,choices,{'newA','newB'},nil,nil,{'discovery','talents','diversity','rank'})
            assert(trees.Fusion==1 and kinds.common==2,'talents-first tiebreak missed an available fusion')
        """)

    def test_discovery_can_pass_on_a_reserved_tree_but_cannot_use_a_favourite(self):
        self.vm.execute("""
            local a,b,c,d=parent('a','Master'),parent('b'),parent('c'),parent('d')
            d.favorite,d.protected=true,true
            local choices={ab={'newA'},ac={'newA'},bd={'newB'},cd={'newB'},bc={'common'}}
            local kinds,trees,rows=run({a,b,c,d},choices,nil,{Master=1})
            assert(#rows==1 and kinds.newA==1 and not kinds.newB and trees.Master==1)
            assert(rows[1].a~='d' and rows[1].b~='d')
        """)

    def test_repeated_offspring_do_not_count_as_two_new_entries_across_parent_matchings(self):
        self.vm.execute("""
            local parents={parent('a','Left',100),parent('b','Right',100),parent('c'),parent('d')}
            local choices={ab={'newA'},cd={'newA'},ac={'newA'},bd={'newB'}}
            local kinds,trees,rows=run(parents,choices)
            assert(#rows==2 and kinds.newA==1 and kinds.newB==1 and not trees.Fusion,
                'credited two births of the same unregistered species as two discoveries')
            kinds,trees=run(parents,choices,{'newB'})
            assert(kinds.newA==1 and kinds.newB==1 and not trees.Fusion)
            kinds,trees=run(parents,choices,{'newB'},nil,nil,{'discovery','talents','diversity','rank'})
            assert(kinds.newA==2 and trees.Fusion==1,'equal discoveries should let the configured fusion priority win')
        """)

    def test_discoveries_still_win_in_a_connected_large_paddock(self):
        self.vm.execute("""
            local parents={parent('a','Left',100),parent('b','Right',100),parent('c'),parent('d')}
            local choices={ab={'newA'},cd={'newA'},ac={'newA'},bd={'newB'}}
            local previous='d'
            for i=1,28 do
                local id=('p%02d'):format(i)
                parents[#parents+1]=parent(id)
                choices[previous..id]={'common'}
                previous=id
            end
            local kinds,trees,rows=run(parents,choices)
            assert(#rows==16 and kinds.newA==1 and kinds.newB==1 and not trees.Fusion,
                'a larger connected plan lost a catalogue entry to a duplicate and a talent fusion')
        """)

    def test_rank_and_talent_choices_survive_first_pair_subset_and_recovery(self):
        self.vm.execute("""
            local parents={parent('a','Left',100),parent('b','Right',100),parent('c'),parent('d')}
            local choices={ab={'adept','common'},cd={'specialist'}}
            local rank={'rank','talents','discovery','diversity'}
            local talents={'talents','rank','discovery','diversity'}
            local remaining={{a='a',b='b'}}
            local kinds,trees,rows,scan=run(parents,choices,{'adept'},nil,nil,rank,nil,remaining)
            assert(#rows==1 and kinds.common==1 and trees.Fusion==1 and not trees.Master)
            local search=require('pair_search')
            assert(search.firstOnly(scan,rows[1]).species=='common')
            assert(search.subset(scan,rows)[1].species=='common')
            kinds,trees,rows=run(parents,choices,{'adept'},nil,nil,talents,nil,remaining)
            assert(#rows==1 and kinds.adept==1 and trees.Master==1 and trees.Fusion==1)
            assert(rows[1].a=='a' and rows[1].b=='b')
        """)

    def test_one_target_copy_considers_parents_that_two_copies_must_split(self):
        self.vm.execute("""
            local parents={parent('a'),parent('b'),parent('c'),parent('d')}
            local choices={ab={'specialist'},ac={'adept'},bd={'adept'}}
            local rank={'rank','discovery','diversity','talents'}
            local function goal(n)
                return run(parents,choices,{'adept'},nil,nil,rank,{target='Master',copies=n})
            end
            local kinds,trees,rows=goal(1)
            assert(#rows==1 and kinds.specialist==1 and trees.Master==1 and rows[1].goalSkill=='Master')
            kinds,trees,rows=goal(2)
            assert(#rows==2 and kinds.adept==2 and trees.Master==2)
        """)
