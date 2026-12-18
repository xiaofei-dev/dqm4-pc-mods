"""Persist four independent monster builds and protect only completed UIDs."""
import unittest

import test_entry


class BuildSettingsTests(unittest.TestCase):
    def setUp(self):
        self.vm = test_entry.EntryTest.entry_vm(self)
        self.vm.execute(r"""
            prefs=require('synthesis_settings')
            store=prefs.open()
            policy=require('parent_policy')
            builds=require('build_roster')
            batch,journal=require('batch'),require('resume_journal').open()
            db={species={Slime={rank='G'},Dragon={rank='Ｘ'},['ボス_Dragon']={rank='X'},
                         Unknown={rank='none'}},
                skills={a={name='A'},b={name='B'},c={name='C'},unused={name='Unused'}},
                maxPoints={a=100,b=150,c=200}}
            function goal(...) return {species='Slime',skills={...}} end
            function mon(id,...)
                local m={id=id,kind='Slime',level=60,plus=0,skills={},protected=false,unspent=0}
                for i,k in ipairs({...}) do m.skills[i]={id=k,points=0} end
                return m
            end
            function row(a,b)
                return {a=a,b=b,species='Slime',skills={'a','b'},skillPoints={0,0},
                    buildSlot=1,buildRequired={a=true},buildFinal=true}
            end
            raw={monsters={mon('A','a'),mon('B','b'),mon('C','c'),mon('D','b')},registered={}}
            p={builds={goal('a','b')}}
        """)

    def test_rank_cap_is_independent_persistent_and_generation_checked(self):
        self.vm.execute(r"""
            local s=assert(store:read())
            assert(s.buildMaxPlus and not s.wantedEnabled)
            s=assert(store:setBuilds({goal('a'),[3]={species='Dragon',skills={'b'}}},s.generation,db))
            local p=prefs.policy(s,db,{},raw.registered)
            assert(p.buildMaxPlus and p.buildCaps[1].cap==3 and p.buildCaps[3].cap==100)
            assert(not store:quota('@settings.buildMaxPlus',1))
            assert(not store:setBuildMaxPlus(false,s.generation-1))
            s=assert(store:setBuildMaxPlus(false,s.generation))
            assert(not s.buildMaxPlus and not store:read().buildMaxPlus and s.builds[1].species=='Slime')
            assert(not prefs.policy(s,db,{},raw.registered).buildCaps)
            assert(store:setBuildMaxPlus(true,s.generation))
            assert(store:read().buildMaxPlus and store:read().builds[3].skills[1]=='b')
        """)

    def test_seed_mode_is_saved_independently_and_propagated_to_policy(self):
        self.vm.execute(r"""
            local s=assert(store:read())
            assert(s.buildTrain and s.buildSeedMode=='best')
            s=assert(store:setBuilds({[3]=goal('b')},s.generation,db))
            assert(not store:quota('@settings.buildSeedMode',1))
            assert(not store:setSeedMode('unknown',s.generation))
            assert(not store:setSeedMode('ignore',s.generation-1))
            assert(not store:setSeedMode('ignore',nil))
            assert(not store:setSeedMode('strict',s.generation))
            assert(store:setSeedMode('best',s.generation).generation==s.generation)
            for _,mode in ipairs({'ignore','best'}) do
                s=assert(store:setSeedMode(mode,s.generation))
                s=assert(store:setBuildTrain(not s.buildTrain,s.generation))
                local saved=assert(store:read())
                assert(saved.generation==s.generation and saved.buildSeedMode==mode)
                assert(saved.buildTrain==s.buildTrain and saved.builds[3].skills[1]=='b')
                assert(saved.overrides['@settings.buildSeedMode']==nil)
                local copied=assert(policy.copy(prefs.policy(saved,db,{},raw.registered)))
                assert(copied.buildSeedMode==mode and copied.buildTrain==saved.buildTrain)
            end
        """)

    def test_old_roster_gets_cap_default_without_losing_sparse_build(self):
        self.vm.execute(r"""
            local body='DQMSET1 1 50 150 1 1\n1\t@settings.build.4.0.Dragon\n1\t@settings.build.4.1.a\n'
            local n=2166136261
            for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
            local file=assert(io.open(store.path..'.1','wb'))
            assert(file:write(body..('%08x\n'):format(n))); file:close()
            local saved=assert(store:read())
            assert(saved.buildMaxPlus and saved.builds[4].species=='Dragon')
            assert(saved.buildTrain and saved.buildSeedMode=='best')
            assert(prefs.policy(saved,db,{},raw.registered).buildCaps[4].cap==100)
            assert(store:setBuildMaxPlus(false,saved.generation))
            assert(not store:read().buildMaxPlus and store:read().builds[4].skills[1]=='a')
        """)

    def test_old_training_opt_out_migrates_once_to_ignore(self):
        self.vm.execute(r"""
            local body='DQMSET1 1 50 150 1 1\n0\t@settings.buildTrain\n'
            local n=2166136261
            for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
            local f=assert(io.open(store.path..'.1','wb'))
            assert(f:write(body..('%08x\n'):format(n))); f:close()
            local s=assert(store:read())
            assert(not s.buildTrain and s.buildSeedMode=='ignore')
            s=assert(store:setBuildTrain(true,s.generation))
            assert(store:read().buildTrain and store:read().buildSeedMode=='ignore')
            s=assert(store:setSeedMode('best',s.generation))
            assert(store:setBuildTrain(false,s.generation))
            assert(not store:read().buildTrain and store:read().buildSeedMode=='best')
        """)

    def test_sparse_slots_repeats_filters_and_independent_edits(self):
        self.vm.execute(r"""
            assert(not next(store:read().builds))
            local old=assert(store:quota('a',7))
            local goals={goal('c','a','b'),goal('b'),goal('a'),goal('c','a','b')}
            local s=assert(store:setBuilds(goals,old.generation,db))
            goals[1].skills[1]='a'
            assert(s.builds[1].skills[1]=='c')
            s.builds[2]=nil
            s.builds[3]={species='Dragon',skills={'a','b'}}
            s=assert(store:setBuilds(s.builds,s.generation,db))
            s.onlyTwoSkills=true
            s=assert(store:filters(s))
            assert(store:pauseQuotas(true,s.generation))
            local saved=assert(store:read())
            assert(saved.onlyTwoSkills and saved.quotasPaused and saved.overrides.a==7)
            assert(not saved.builds[2] and saved.builds[3].species=='Dragon')
            assert(table.concat(saved.builds[1].skills)=='cab' and table.concat(saved.builds[4].skills)=='cab')
            assert(not next(prefs.policy(saved,db,{}).builds) and not store:setBuilds({},saved.generation,db))
            saved.onlyTwoSkills=false
            saved=assert(store:filters(saved))
            local copy=prefs.policy(saved,db,{})
            local q=assert(policy.copy(copy))
            copy.builds[1].skills[1]='b'
            assert(saved.builds[1].skills[1]=='c' and q.builds[1].skills[1]=='c')
            assert(store:setBuilds({},saved.generation,db))
            local empty=assert(store:read())
            assert(not next(empty.builds) and empty.overrides.a==7 and not empty.onlyTwoSkills)
        """)

    def test_invalid_or_stale_edits_cannot_rewrite_a_slot_or_inject_settings(self):
        self.vm.execute(r"""
            local g=assert(store:setBuilds({goal('a')},0,db)).generation
            for _,bad in ipairs({
                false, {[0]=goal('a')}, {[5]=goal('a')}, {['1']=goal('a')}, {false},
                {goal()}, {goal('a','a')}, {goal('a','b','c','a')}, {goal('missing')},
                {goal('unused')}, {goal(5)}, {goal('a',nil,'b')}, {goal('@settings.enableWanted')},
                {{species='Slime',skills='a'}}, {{species='Unknown',skills={'b'}}},
                {{species='ボス_Dragon',skills={'c'}}}, {{species='Missing',skills={'a'}}},
            }) do
                assert(not store:setBuilds(bad,g,db))
            end
            assert(not store:setBuilds({},nil,db))
            assert(not store:setBuilds({},g-1,db))
            assert(not store:setBuilds({},g))
            assert(not store:quota('@settings.build.4.1.a',1))
            local s=assert(store:read())
            assert(s.generation==g and s.builds[1].skills[1]=='a')
        """)

    def test_old_reader_can_sort_override_keys_and_malformed_payloads_fail_closed(self):
        self.vm.execute(r"""
            local function fixture(extra)
                local body='DQMSET1 3 10 100 1 1\n5\tother\n'..extra
                local n=2166136261
                for i=1,#body do n=((n~body:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(store.path..'.1','wb'))
                assert(f:write(body..('%08x\n'):format(n))); f:close()
            end
            local species='1\t@settings.build.4.0.Slime\n'
            local a='1\t@settings.build.4.1.a\n'
            local b='1\t@settings.build.4.2.b\n'
            fixture(b..a..species)
            local s=assert(store:read())
            assert(not s.builds[1] and table.concat(s.builds[4].skills)=='ab' and s.overrides.other==5)
            for _,bad in ipairs({'3\t@settings.buildSeedMode\n',species, a, species..b, species..a..'1\t@settings.build.4.1.b\n',
                species..a..'1\t@settings.build.4.2.a\n', species..a..'1\t@settings.build.4.0.Dragon\n',
                '1\t@settings.build.5.0.Dragon\n', species..'2\t@settings.build.4.1.a\n'}) do
                fixture(bad)
                assert(not store:read())
            end
        """)

    def test_interrupted_update_leaves_previous_generation_readable(self):
        self.vm.execute("""
            assert(store:setBuilds({goal('a')},0,db))
            assert(store:setBuilds({goal('b')},1,db))
            local rename=os.rename
            os.rename=function() return nil,'locked' end
            local failed=store:setBuilds({},2,db)
            os.rename=rename
            local s=assert(store:read())
            assert(not failed and s.generation==2 and s.builds[1].skills[1]=='b')
            assert(store:setBuilds({goal('c')},2,db))
            assert(store:read().builds[1].skills[1]=='c')
        """)

    def test_matching_reroutes_earlier_choices_and_prefers_stricter_goals(self):
        self.vm.execute("""
            local ab,bc,a=mon('A','a','b'),mon('B','b','c'),mon('C','a')
            local done,held=builds.match({goal('a'),goal('b'),goal('c')},{ab,bc,a})
            assert(done[1]=='C' and done[2]=='A' and done[3]=='B')
            assert(held.A==2 and held.B==3 and held.C==1)
            local strict={[1]=goal('a'),[4]=goal('b','a')}
            done,held=builds.match(strict,{ab,ab})
            assert(not done[1] and done[4]=='A' and held.A==4)
            local extra=mon('D','b','a')
            done,held=builds.match({goal('a'),goal('a')},{ab,a,extra})
            assert(done[1]=='A' and done[2]=='C' and not held.D)
            a.kind='Dragon'
            done,held=builds.match({goal('a'),goal('a')},{ab,a})
            assert(done[1]=='A' and not done[2] and not held.C)
        """)

    def test_completion_includes_party_favourites_and_low_levels_and_rebinds(self):
        self.vm.execute("""
            local monsters={mon('A','a'),mon('B','b'),mon('C','c'),mon('D','a')}
            monsters[1].party,monsters[2].favorite,monsters[3].reserve=true,true,true
            monsters[4].level=1
            local q={builds={goal('a'),goal('b'),goal('c'),goal('a')}}
            local done=policy.bindBuilds(q,monsters)
            for i=1,4 do assert(done[i]==monsters[i].id and q.buildLocks[done[i]]==i) end
            local copy=assert(policy.copy(q))
            q.builds[1]=nil
            policy.bindBuilds(q,{monsters[2]})
            assert(not q.buildLocks.A and copy.buildLocks.A and copy.builds[1])
            q.builds={}
            policy.bindBuilds(q,monsters)
            assert(not next(q.buildLocks))
        """)

    def test_completed_monster_cannot_be_consumed_even_by_an_x_unlock(self):
        self.vm.execute("""
            local monsters={mon('A','a'),mon('B','a'),mon('C','c')}
            local raw={monsters=monsters,registered={}}
            local q={builds={goal('a')},protectTeam=false,protectFavorite=false,wantedIgnoreLimits=true,
                wantedSpecies={'Dragon'},xGoals={Dragon=true}}
            policy.bindBuilds(q,monsters)
            local filtered=assert(require('pair_search').prepare(raw,q))
            assert(#filtered.eligible==2 and filtered.eligible[1].id=='B')
            assert(policy.explain(monsters,filtered.policy).locked==1)
            local r={a='A',b='C',species='Dragon',skills={'a'},skillPoints={0},
                wantedTarget='Dragon',wantedFinal=true}
            local rule=policy.forRow(filtered.policy,r)
            assert(rule.xUnlock and not policy.flags(monsters[1],rule))
            assert(not policy.pair(monsters[1],monsters[3],rule,{}))
            assert(policy.pair(monsters[2],monsters[3],rule,{}))
            q.buildLocks=nil
            assert(not batch.prepare({r},raw,'room',q))
        """)

    def test_final_species_exact_talents_each_slot_once_and_real_ingredients(self):
        self.vm.execute("""
            local a,b=row('A','B'),row('C','D')
            local function preview(...) return batch.prepare({...},raw,'room',p) end
            assert(preview(a) and not preview(a,b))
            b.buildSlot=2
            assert(not preview(a,b))
            p.builds[2]=goal('a','b')
            assert(preview(a,b))
            a.species='Dragon'
            assert(not preview(a))
            a.buildFinal=false
            assert(preview(a))
            a.buildRequired.c=true
            assert(not preview(a))
            a.buildRequired,a.species,a.buildFinal={},'Slime',true
            a.skills[2]='c'
            assert(not preview(a))
            a.skills[2]='b'
            a.wantedTarget='Dragon'
            p.wantedSpecies={'Dragon'}
            assert(not preview(a))
            a.wantedTarget=nil
            raw.monsters[5]=mon('E','a','b')
            assert(not preview(a) and preview(b))
        """)

    def test_confirmation_and_submit_cannot_swap_even_an_identical_parent(self):
        self.vm.execute("""
            local function prepare() return assert(batch.prepare({row('A','B')},raw,'room',p)) end
            local job=prepare()
            job.rows[1].b='D'
            assert(not batch.confirm(job,raw,'room'))
            job=prepare()
            assert(batch.confirm(job,raw,'room') and batch.recheck(job,raw))
            job.rows[1].b='D'
            assert(not batch.recheck(job,raw))
            job.rows[1].b='B'
            job.rows[1].skills[2]='c'
            assert(not batch.recheck(job,raw))
        """)

    def test_f5_recovery_checks_slot_target_skills_individuals_and_completion(self):
        self.vm.execute("""
            local r=row('A','B')
            local job=assert(batch.prepare({r},raw,'room',p))
            assert(batch.confirm(job,raw,'room'))
            assert(journal:begin(job,raw))
            local function inspect() return assert(journal:inspect(raw,p)) end
            local c=assert(inspect().pairs[1])
            assert(c.buildSlot==1 and c.buildFinal and c.buildRequired.a and c.buildRequired.b)
            assert(c.species=='Slime' and c.a=='A' and c.b=='B')
            p.builds[1].skills[2]='c'
            assert(#inspect().pairs==0)
            p.builds[1]=nil
            assert(#inspect().pairs==0)
            p.builds[1]=goal('a','b')
            p.builds[4]=goal('a','b')
            assert(#inspect().pairs==1)
            local other=row('A','B')
            other.buildSlot=4
            local function resume(pair)
                local new=assert(batch.prepare({pair},raw,'room',p))
                return journal:begin(new,raw,{resuming=true})
            end
            assert(not resume(other))
            assert(not resume(row('A','D')))
            other.buildSlot=nil
            other.buildFinal,other.buildRequired=nil,nil
            assert(not resume(other))
            assert(resume(r))
            raw.monsters[5]=mon('E','a','b')
            raw.monsters[5].level=1
            assert(#inspect().pairs==0)
        """)

    def test_recovery_preserves_intermediate_and_rejects_changed_child_or_skills(self):
        self.vm.execute("""
            local r=row('A','B')
            r.buildFinal=false
            r.species='Dragon'
            local function start(resuming)
                local job=assert(batch.prepare({r},raw,'room',p))
                return journal:begin(job,raw,{resuming=resuming})
            end
            assert(start(false))
            local c=assert(journal:inspect(raw,p)).pairs[1]
            assert(c.buildSlot==1 and not c.buildFinal and c.species=='Dragon' and c.buildRequired.b)
            r.skills[2]='c'
            assert(not start(true))
            r.skills[2]='b'
            r.species='Slime'
            assert(not start(true))
            r.species='Dragon'
            assert(start(true))
            local replacement=row('C','D')
            local new=assert(batch.prepare({replacement},raw,'room',p))
            assert(journal:begin(new,raw))
            local rows=assert(journal:load()).rows
            assert(#rows==1 and rows[1].a=='C')
        """)

    def test_recovery_also_protects_newly_configured_goals_from_older_cleanup_pairs(self):
        self.vm.execute("""
            local r={a='A',b='B',species='Dragon',skills={'a'},skillPoints={0}}
            local job=assert(batch.prepare({r},raw,'room'))
            assert(journal:begin(job,raw))
            assert(#journal:inspect(raw,p).pairs==1)
            p.builds[1]=goal('a')
            assert(#journal:inspect(raw,p).pairs==0)
            assert(not batch.prepare({r},raw,'room',p))
        """)
