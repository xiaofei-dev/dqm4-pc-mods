"""Full-catalog eligibility, spoiler consent, and live pairing behavior."""

import unittest

import test_entry


class AllRanksTests(unittest.TestCase):
    def setUp(self):
        self.vm = test_entry.EntryTest.entry_vm(self)
        self.vm.execute("""
            settings=require('synthesis_settings')
            store=settings.open()
            graph=require('species_route_graph')
            data=require('species_recipes').species
            function name(i) return data[i][1] end
            db={species={},skills={a={name='A'},b={name='B'}},maxPoints={a=100,b=100}}
            for _,s in pairs(data) do db.species[s[1]]={rank=s[3],name=s[1]} end
        """)

    def test_all_playable_entries_have_first_recipe_or_acquisition_only_status(self):
        self.vm.execute("""
            local g=graph.build(db)
            local s=assert(store:setMonsterConsent(true,0))
            local planned,advisory,ranks=0,0,{}
            for id,row in pairs(db.species) do
                assert(graph.isEntry(db,id))
                if graph.canPlan(db,id) then
                    assert(g.rules[id] and g.rules[id][1])
                    ranks[row.rank]=(ranks[row.rank] or 0)+1
                    planned=planned+1
                else
                    assert(not store:setWanted(id,'add',s.generation,db,{}))
                    assert(not next(graph.goals(db,{id},{})))
                    advisory=advisory+1
                end
            end
            assert(planned==571 and advisory==9)
            for rank,count in pairs({G=78,F=79,E=75,D=79,C=80,B=74,A=58,S=38,X=10}) do
                assert(ranks[rank]==count,rank)
            end
            local alias={species={real={rank='ランクＧ',catalogId=name(1)},
                ['ボス_test']={rank='G',catalogId=name(1)},
                ['キャラクターライブラリ_test']={rank='G',catalogId=name(1)}}}
            assert(graph.canPlan(alias,'real') and not graph.isEntry(alias,'ボス_test'))
            assert(not graph.isEntry(alias,'キャラクターライブラリ_test'))
            assert(not graph.isEntry(alias,'nonexistent'))
        """)

    def test_suspended_goals_and_builds_survive_skill_edits_and_conflicting_filters(self):
        self.vm.execute("""
            local s=assert(store:read())
            assert(not s.monsterConsent and not s.wantedEnabled and not next(s.builds))
            assert(not store:setMonsterConsent(1,0) and not store:setMonsterConsent(true,nil))
            assert(not store:quota('@settings.monsterConsent',1))
            assert(not store:quota('@settings.slots.3.0.x',1))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.monsterConsent and s.wantedEnabled)
            local low,x=name(1),name(395)
            for _,i in ipairs({1,33,36,395}) do
                s=assert(store:setWanted(name(i),'add',s.generation,db,{}))
            end
            s=assert(store:setTreeLock(low,true,s.generation,db,{}))
            s=assert(store:setWantedIgnoreLimits(true,s.generation))
            s=assert(store:setBuilds({[3]={species=name(33),skills={'a','b'}}},s.generation,db))
            local rule=settings.policy(s,db,{},{})
            assert(rule.treeLocks[x] and rule.treeLocks[low] and not rule.xGoals[low] and rule.xGoals[x])
            s=assert(store:setMonsterConsent(false,s.generation))
            assert(not store:setMonsterConsent(true,s.generation-1))
            assert(not store:setWanted(name(2),'add',s.generation,db,{}))
            s=assert(store:quota('a',13,nil,s.generation))
            s=assert(store:read())
            assert(not s.monsterConsent and not s.wantedEnabled and not next(s.wantedSpecies))
            assert(not next(s.treeLocks) and not next(s.builds))
            rule=settings.policy(s,db,{},{})
            assert(not next(rule.wantedSpecies) and not next(rule.treeLocks) and not rule.wantedIgnoreLimits)
            assert(not next(rule.builds) and rule.thresholds.a==13)
            local raw={monsters={},registered={}}
            local forecast=require('scout_tasks').forecast(raw,db,s,{})
            assert(not next(forecast.wanted) and not next(forecast.policy.builds))
            s.onlyTwoSkills=true
            s=assert(store:filters(s))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.monsterConsent and not s.wantedEnabled and s.builds[3].species==name(33))
            assert(not store:enableWanted(true,s.generation))
            s.onlyTwoSkills=false
            s=assert(store:filters(s))
            s=assert(store:enableWanted(true,s.generation))
            s=assert(store:read())
            assert(#s.wantedSpecies==4 and s.treeLocks[low] and s.wantedIgnoreLimits and s.overrides.a==13)
            assert(s.builds[3].skills[1]=='a' and s.builds[3].skills[2]=='b')
            rule=settings.policy(s,db,{},{[x]=true})
            assert(#rule.wantedSpecies==3 and not next(rule.xGoals) and not rule.treeLocks[x])
            assert(not store:setWanted(name(2),'add',s.generation,db,{}))
            s=assert(store:setWanted(name(2),'add',s.generation,db,{[x]=true}))
            assert(#s.wantedSpecies==4 and #graph.goals(db,s.wantedSpecies,{[x]=true})==4)
            s=assert(store:enableWanted(false,s.generation))
            assert(s.monsterConsent and not s.wantedEnabled and s.builds[3] and not next(s.wantedSpecies))
            s=assert(store:setMonsterConsent(false,s.generation))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.monsterConsent and s.wantedEnabled and s.builds[3] and #s.wantedSpecies==4)
        """)

    def test_migration_preserves_explicit_consent_and_saved_teams_only(self):
        self.vm.execute(r"""
            local function migrate(extra)
                local body='DQMSET1 7 50 100 1 1\n1\t@settings.wanted.'..name(395)..'\n'..extra
                local hash=2166136261
                for i=1,#body do hash=((hash~body:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(store.path..'.1','wb'))
                assert(f:write(body..('%08x\n'):format(hash)))
                assert(f:close())
                return assert(store:read())
            end
            local directed='1\t@settings.enableWanted\n'
            local s=migrate(directed..'1\t@settings.rareEntryConsent\n')
            assert(s.monsterConsent and s.wantedEnabled and s.wantedSpecies[1]==name(395))
            s=migrate('1\t@settings.build.3.0.'..name(33)..'\n1\t@settings.build.3.1.a\n')
            assert(s.monsterConsent and not s.wantedEnabled and not next(s.wantedSpecies))
            assert(s.builds[3].species==name(33) and s.builds[3].skills[1]=='a')
            s=migrate('')
            assert(not s.monsterConsent and not s.wantedEnabled and not next(s.wantedSpecies))
            s=migrate(directed)
            assert(not s.monsterConsent and not s.wantedEnabled and not next(s.wantedSpecies))
            s=assert(store:quota('a',5,nil,s.generation))
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(s.wantedEnabled and s.wantedSpecies[1]==name(395) and s.overrides.a==5)
        """)

    def test_direct_recipes_at_all_ranks_and_ordinary_discoveries_without_targets(self):
        self.vm.execute("""
            local search=require('pair_search')
            local function parent(uid,i)
                return {id=uid,kind=name(i),nickname='',level=70,plus=0,unspent=0,protected=false,
                    skills={{id='a',points=0},{id='b',points=0}}}
            end
            local function run(s,t,a,b)
                local raw={monsters={parent('1',a),parent('2',b)},registered={[name(a)]=true,[name(b)]=true},pedigree={}}
                local rules=settings.policy(s,db,{},raw.registered)
                local filter=assert(search.prepare(raw,rules))
                local scan=assert(search.begin(raw,db,nil,function() return {name(a),name(t)} end,
                    function() return {slots=2,skills={{id='a',points=0},{id='b',points=0}}} end,nil,filter))
                for _=1,100 do
                    local done,rows=search.step(scan,100,0.10)
                    assert(done~=nil,rows)
                    if done then
                        assert(#rows==1 and rows[1].species==name(t),name(t))
                        return rows[1],scan
                    end
                end
                error('search stalled')
            end
            local s=store:read()
            local row,scan=run(s,1,5,179)
            assert(not row.wantedTarget and #scan.wanted==0)
            s=assert(store:setMonsterConsent(true,s.generation))
            assert(not run(s,1,5,179).wantedTarget)
            for _,recipe in ipairs({{1,5,179},{16,258,256},{2,262,123},{58,451,52},{20,292,76},
                                    {18,369,115},{33,106,144},{36,520,39},{395,486,573}}) do
                local t,a,b=table.unpack(recipe)
                local target=name(t)
                s=assert(store:setWanted(target,'add',s.generation,db,{}))
                row,scan=run(s,t,a,b)
                assert(row.wantedTarget==target and #scan.wanted==1)
                assert((scan.input.parentContext.policy.xGoals[target]==true)==(t==395))
                s=assert(store:setWanted(target,'remove',s.generation,db,{}))
            end
            s=assert(store:setWanted(name(1),'add',s.generation,db,{}))
            s=assert(store:enableWanted(false,s.generation))
            assert(not run(s,1,5,179).wantedTarget)
        """)
