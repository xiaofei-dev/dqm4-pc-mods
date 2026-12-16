"""Exercise completion, replay, and invalidation with the actual pair planner."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RepeatScanTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            search=require('pair_search')
            scopes=require('selection_scope')
            db={species={p={name='P',rank='G',innate='a'},q={name='Q',rank='F',innate='a'}},
                skills={a={name='A'}},maxPoints={a=100},evolutions={},recipeGroups={}}
            idx=assert(require('upgrade_plan').new(db))
            function mon(id,level)
                return {id=id,kind='p',level=level,plus=0,unspent=0,protected=false,
                    skills={{id='a',points=0}}}
            end
            cache={}; queries=0; previews=0; room='room'; policy={minLevel=30}
            raw={monsters={mon('a',30),mon('b',30),mon('c',30),mon('d',30),mon('e',1)},
                 registered={p=true}}
            function children(a,b)
                queries=queries+1
                if fail then return nil,'native failed' end
                if zero then return {} end
                return {'q'}
            end
            function skills()
                previews=previews+1
                return {slots=1,skills={{id='a',points=0}}}
            end
            function start()
                local filter=assert(search.prepare(raw,policy,cap))
                filter.blocked=locks
                if locks then
                    local eligible={}
                    for _,m in ipairs(filter.eligible) do
                        if not locks[m.id] then eligible[#eligible+1]=m end
                    end
                    filter.eligible=eligible
                end
                local s=assert(search.begin(raw,db,idx,children,skills,nil,filter,config))
                if subset then
                    assert(search.restrict(s,subset))
                    s.resume=true
                    for _,m in pairs(filter.byId) do
                        if spent==m.id then filter.byId[m.id]=setmetatable({unspent=0},{__index=m}) end
                    end
                end
                s.filterCounts=require('parent_policy').explain(raw.monsters,filter.policy,locks)
                s.preparePreview=scopes.new
                s.moleDlc=moleDlc
                return s,search.reuse(s,cache,room,continuity)
            end
            function run(hit)
                local n,p=queries,previews
                local s,actual=start()
                assert(actual==hit,'unexpected cache status')
                local done,rows
                repeat done,rows=search.step(s,64,1); assert(done~=nil,rows) until done
                if hit then
                    assert(queries==n and previews==p and s.queryCalls==0)
                end
                return s,rows
            end
        """)

    def test_production_roster_wire_exposes_only_available_native_identities(self):
        self.vm.execute(r"""
            local roster=require('roster')
            local base='ROSTER2\nM\ta\t70\t0\t0\t0\t0\t0\t0\t\t40\n'..
                'M\tb\t70\t0\t0\t0\t0\t0\t0\t\t40\n'
            local wire=base
            package.loadlib=function(_,name)
                assert(name=='roster_snapshot')
                return function() return wire end
            end
            local old=assert(roster.snapshot())
            assert(old.nativeRoster and not old.pairSession and not old.monsters[1].pairIdentity)
            wire=base..'S\t13\nI\tb\t24\n'
            local mix=assert(roster.snapshot())
            assert(mix.pairSession=='13' and not mix.monsters[1].pairIdentity and mix.monsters[2].pairIdentity=='24')
            wire=wire..'I\tb\t25\n'
            assert(not roster.snapshot())
        """)

    def test_partial_replay_rechecks_changed_parents_and_rescores_everything(self):
        self.vm.execute("""
            raw.nativeRoster,raw.pairSession=true,'session1'
            for i,m in ipairs(raw.monsters) do m.pairIdentity='parent'..i end
            policy.maxPlus=50
            local function signature(rows)
                local out={}
                for _,r in ipairs(rows) do
                    out[#out+1]=table.concat({r.a,r.b,r.species,table.concat(r.skills,','),
                        table.concat(r.skillPoints,',')},'|')
                end
                return table.concat(out,';')
            end
            local cold=run(false)
            assert(cold.nativePairReads==6 and not cold.pairCacheHits)
            raw.monsters[1].level=31
            local before=previews
            local warm,rows=run(false)
            assert(warm.nativePairReads==3 and warm.pairCacheHits==3 and previews>before)
            local retained=cache; cache={}
            local fresh,freshRows=run(false)
            assert(fresh.nativePairReads==6 and signature(rows)==signature(freshRows))
            cache=retained
            raw.monsters[2].unspent=4
            raw.registered.q=true
            local rescored=run(false)
            assert(rescored.queryCalls==0 and rescored.pairCacheHits==6)
            raw.monsters[1].pairIdentity='another individual with the same UID'
            assert(run(false).nativePairReads==3)
            raw.pedigree={b={'p','q'}}
            assert(run(false).nativePairReads==3)
            raw.monsters[3].pairIdentity=nil
            assert(run(false).nativePairReads==3)
            assert(run(false).nativePairReads==3 and not cache.last)
            raw.monsters[3].pairIdentity='restored'
            assert(run(false).nativePairReads==3)
            room='other room'
            assert(run(false).nativePairReads==6)
            raw.pairSession='different save, same UID, room and attributes'
            assert(run(false).nativePairReads==6)
            raw.registered.q=nil
            assert(run(false).nativePairReads==6)
            subset={{a='a',b='b'}}
            assert(run(false).nativePairReads==1)
            assert(run(false).nativePairReads==1 and not cache.edges and not cache.last)
            subset=nil
            raw.pairSession=nil
            assert(run(false).nativePairReads==6 and not cache.edges)
            assert(run(false).nativePairReads==6)
        """)

    def test_verified_block_replay_stays_within_twice_the_regular_pair_budget(self):
        self.vm.execute("""
            raw.monsters={}
            raw.pairSession='same workshop'
            raw.nativeRoster=true
            for i=1,243 do
                local m=mon('p'..i,30)
                m.pairIdentity='uid'..i
                raw.monsters[i]=m
            end
            zero=true
            run(false)
            raw.monsters[7].unspent=1
            local s,hit=start()
            assert(not hit)
            local n=queries
            assert(search.step(s,32,1)==false)
            assert(s.bulkPairHits>32 and s.checked==s.bulkPairHits and s.checked<=64)
            assert(n==queries)
        """)

    def test_cancelled_or_failed_partial_queries_leave_only_completed_native_evidence(self):
        self.vm.execute("""
            raw.pairSession='same session'
            for i,m in ipairs(raw.monsters) do m.pairIdentity='parent'..i end
            zero=true
            run(false)
            raw.monsters[2].pairIdentity='new ID'
            local original=cache.edges
            local scan,hit=start()
            assert(not hit)
            assert(search.step(scan,1,1)==false)
            assert(cache.edges==original)
            local newer=start();fail=true
            local ok,why=search.step(newer,64,1)
            assert(ok==nil and why=='native failed' and cache.edges==original)
            fail=false
            repeat ok=search.step(scan,64,1);assert(ok~=nil) until ok
            assert(cache.edges==original)
            local s,rows=run(false)
            assert(#rows==0 and s.nativePairReads==3 and s.pairCacheHits==3)
        """)

    def test_replay_rebinds_to_fresh_roster_and_resets_edits(self):
        self.vm.execute("""
            local s,rows=run(false)
            assert(#rows==2 and queries==6 and previews>0)
            local base=s.preparedScope
            assert(scopes.change(base,'toggle') and #base.rows==1)
            raw.monsters[1]=mon('a',30)
            raw.monsters[1].nickname='New display name'
            raw.monsters[5].level=2
            raw.monsters[5].experience=123
            raw.monsters[2],raw.monsters[3]=raw.monsters[3],raw.monsters[2]
            local again,copy=run(true)
            assert(#copy==2 and again.preparedScope.scan==again and again.preparedScope.mode=='all')
            assert(again.byId.a==raw.monsters[1] and again.byId.a.nickname=='New display name')
            assert(copy~=rows and copy[1]~=rows[1] and copy[1].skills~=rows[1].skills)
            assert(again.filterCounts.pairStats.planned==2)
            assert(scopes.change(again.preparedScope,'toggle') and #again.preparedScope.rows==1)
            assert(#run(true).preparedScope.rows==2)
        """)

    def test_two_talent_reasons_survive_replay_and_use_current_roster(self):
        self.vm.execute("""
            local ui=require('workshop_ui')
            local locale=require('synth_locale')
            policy.thresholds={}
            db.species.p.name='First'
            for i,m in ipairs(raw.monsters) do
                m.skills={}
                for j=1,2 do
                    local id='skill'..i..j
                    db.skills[id]={name='Tree'..i..j}
                    db.maxPoints[id]=100
                    policy.thresholds[id]=1
                    m.skills[j]={id=id,points=0}
                end
            end
            idx=assert(require('upgrade_plan').new(db))
            for _,hit in ipairs({false,true}) do
                local s,rows=run(hit)
                local stats=s.filterCounts.pairStats
                assert(#rows==0 and stats.unmatched.total==4 and stats.unmatched.loss==4)
                assert(stats.twoSkill.a=='loss' and not stats.twoSkill.e)
                for _,code in ipairs(locale.option().values) do
                    locale.set(code)
                    local m=ui.preview({search=s,rows=rows,scope=s.preparedScope})
                    local detail=m.emptyReport[3]
                    assert(detail.kind=='twoSkill' and detail.text:find('#a',1,true),code)
                    assert(detail.text:find('Tree11 1/1',1,true) and detail.text:find('Tree42 1/1',1,true),code)
                    assert(not detail.text:find('Tree51',1,true),code)
                    assert(detail.label:find('Unpaired',1,true)~=nil or code~='en')
                    assert(detail.text:find((hit and 'Fresh' or 'First'),1,true),code)
                end
                db.species.p.name='Fresh'
            end
        """)

    def test_filters_goal_stock_registry_and_recovery_scope_invalidate(self):
        self.vm.execute("""
            run(false); run(true)
            raw.monsters[1].skills[1].points=12; run(false)
            raw.monsters[1].plus=2; policy.maxPlus=50; run(false)
            raw.monsters[1].level=35; run(false)
            raw.registered.q=true; run(false)
            raw.monsters[5].skills[1].id='b'; run(false)
            policy.thresholds={a=1}; run(false)
            policy.priorities={'rank','talents','diversity','discovery','enhancement'}; run(false)
            locks={b=true}; run(false); run(true)
            locks=nil; config={target='a',copies=8}; run(false); run(true)
            config.copies=7; run(false)
            config=nil; subset={{a='a',b='b'}}; raw.monsters[1].unspent=2; run(false); run(false)
            spent='a'; run(false)
            subset={{a='a',b='c'}}; run(false)
            cap={a=0}; run(false)
            raw.pedigree={a={'p','q'}}; run(false)
            raw.saveKey='different slot'; run(false)
            room='other room'; run(false)
        """)

    def test_recent_variants_are_bounded_and_confined_to_current_ranch(self):
        self.vm.execute("""
            raw.nativeRoster,raw.pairSession=true,'first'
            for _,m in ipairs(raw.monsters) do m.pairIdentity='id-'..m.id end
            local function check(max,hit)
                policy.maxPlus=max
                local s,rows=run(hit)
                assert(#rows==2 and s.preparedScope.scan==s)
                assert(cache.variants.size<=3)
            end
            check(10,false); check(20,false); check(30,false); check(10,true)
            check(40,false); check(10,true); check(30,true); check(20,false)
            assert(cache.variants.size==3)
            raw.monsters[1].level=31
            check(20,false); assert(cache.variants.size==1)
            raw.monsters[1].level=30
            check(20,false)
            raw.monsters[1].pairIdentity='other'; check(20,false)
            raw.pairSession='second'; check(20,false)
            raw.saveKey='other'; check(20,false)
            room='different'; check(20,false)
            require('scan_reuse').clear(cache)
            assert(not cache.last and not cache.variants and not cache.matches)
            check(20,false)
        """)

    def test_talent_report_and_subset_replay_use_compact_pair_evidence(self):
        self.vm.execute("""
            for _,id in ipairs({'b','c','target'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            db.evolutions={b='target',c='target'}
            db.species.q.innate='b'
            idx=assert(require('upgrade_plan').new(db))
            function skills()
                previews=previews+1
                return {slots=2,skills={{id='a',points=0},{id='b',points=0}}}
            end
            config={target='target',copies=3}
            local goals=require('goal_planner')
            local first,rows=run(false)
            assert(#first.goal.routes==2 and #rows>0 and #first.goal.offers.b==6)
            local function report(s)
                return table.concat(goals.report(s,s.preparedScope.rows).lines,'|')
            end
            local initial=report(first)
            assert(scopes.change(first.preparedScope,'toggle'))
            local edited=report(first)
            first.goal.offers.b[1].children=nil
            local replay=run(true)
            assert(replay.goal.reportOffers.trees.b:len()==6*4 and not next(replay.goal.offers))
            assert(report(replay)==initial)
            assert(scopes.change(replay.preparedScope,'toggle') and report(replay)==edited)
        """)

    def test_empty_completion_is_cacheable_but_failed_or_cancelled_scans_are_not(self):
        self.vm.execute("""
            zero=true
            assert(#run(false).preparedScope.rows==0); assert(#run(true).preparedScope.rows==0)
            zero=false; raw.monsters[1].plus=1; policy.maxPlus=2
            local s,hit=start()
            assert(not hit)
            local done=search.step(s,1,1)
            assert(done==false and not cache.last)
            fail=true
            local restart,stillHit=start(); assert(not stillHit)
            local failed,reason=search.step(restart,64,1)
            assert(failed==nil and reason=='native failed' and not cache.last)
            -- A superseded coroutine cannot publish even if a late caller
            -- resumes it after the new scan has failed.
            fail=false
            repeat done=search.step(s,64,1); assert(done~=nil) until done
            assert(not cache.last)
            run(false); run(true)
        """)

    def test_rare_exception_and_manual_block_survive_replay_without_unlocking_cleanup(self):
        self.vm.execute("""
            local catalog=require('species_recipes').species[35][1]
            db.species.q.rank,db.species.q.catalogId='X',catalog
            for _,id in ipairs({'r','z','spare'}) do db.species[id]={name=id,rank='G',innate='a'} end
            db.wantedGraph={rules={q={{'p','r'}}},carriers={},rank={p=1,r=1,z=1,spare=1,q=9},outputs={'q'}}
            raw.monsters[1].plus,raw.monsters[2].unspent=100,450
            raw.monsters[2].kind='r'
            for i=3,5 do raw.monsters[i].kind='z' end
            raw.registered={p=true,r=true,z=true}
            policy.maxPlus,policy.maxPointGap,policy.wantedSpecies=50,100,{'q'}
            function children(a,b)
                queries=queries+1
                if a=='a' and b=='b' then return {'q','spare'} end
                return {'spare'}
            end
            local function checkBlocked(s,rows)
                local d=s.wantedRoute.goals.q
                assert(d.manual and d.blockers.maxed and d.blockers.gap and s.wantedRoute.held.a and s.wantedRoute.held.b)
                assert(#rows==1 and rows[1].a=='c' and rows[1].b=='d')
            end
            checkBlocked(run(false))
            checkBlocked(run(true))
            policy.wantedIgnoreLimits=true
            local function checkActive(s,rows)
                assert(#rows==2 and not s.wantedRoute.goals.q.manual)
                local routed
                for _,row in ipairs(rows) do
                    if row.wantedTarget then
                        assert(row.wantedTarget=='q' and row.species=='q' and row.a=='a' and row.b=='b')
                        routed=row
                    else assert(row.a=='c' and row.b=='d') end
                end
                assert(routed and search.firstOnly(s,routed))
                local wrong={a='a',b='b',species='spare'}
                assert(#assert(search.subset(s,{wrong}))==0)
                wrong.wantedTarget='q'
                assert(#assert(search.subset(s,{wrong}))==0 and not search.firstOnly(s,wrong))
            end
            local direct,rows=run(false)
            assert(not direct.routeReused)
            checkActive(direct,rows)
            checkActive(run(true))
            -- Changing DLC availability can change which branch needs
            -- breeding. Never borrow a checked X route from another mode.
            moleDlc=false
            local changed,active=run(false)
            assert(not changed.routeReused)
            checkActive(changed,active)
            moleDlc=true
            checkActive(run(true))
            policy.treeLocks={q=true}
            -- X trees are locked with or without a saved manual preference.
            local locked,held=run(true)
            assert(locked.reused and locked.wantedRoute.goals.q.treeLocked)
            checkActive(locked,held)
            locked.wantedRoute.goals.q.manual=true
            local routes=require('species_routes')
            routes.forgetPlan(db,'q')
            assert(not locked.routeHint.plans.q)
            policy.treeLocks={}
            local restored,base=run(true)
            assert(restored.wantedRoute.goals.q.treeLocked)
            assert(restored.routeHint.plans.q)
            routes.forgetPlan(db,'q')
            assert(not restored.routeHint.plans.q)
            checkActive(restored,base)
            policy.treeLocks.q=true
            local again,selected=run(true)
            assert(again.routeHint.plans.q)
            checkActive(again,selected)
            raw.monsters[1].level=31
            assert(not run(false).routeReused)
            policy.thresholds={a=1}
            assert(not run(false).routeReused)
            policy.thresholds=nil
            policy.treeLocks={}
            raw.monsters[1].level=30
            checkActive(run(false))
            -- Even a cached complete result cannot authorize an old pair
            -- for a different child during recovery.
            subset={{a='a',b='b',species='spare',wantedTarget='q'}}
            assert(#run(false).preparedScope.rows==0)
            subset={{a='a',b='b',species='q',wantedTarget='q'}}
            assert(#run(false).preparedScope.rows==1)
            subset=nil
            raw.monsters[1].favorite=true
            local s,rows=run(false)
            assert(s.wantedRoute.goals.q.manual and #rows==1 and not rows[1].wantedTarget)
            raw.monsters[1].favorite=nil
            policy.wantedIgnoreLimits=false
            raw.monsters[1].plus=0
            local gap=run(false).wantedRoute.goals.q
            assert(gap.manual and gap.blockers.gap and not gap.blockers.maxed)
            raw.monsters[1].plus,raw.monsters[2].unspent=80,0
            local plus=run(false).wantedRoute.goals.q
            assert(plus.manual and plus.blockers.maxPlus and not plus.blockers.gap)
            raw.monsters[1].plus=0
            subset={{a='a',b='b',species='spare',wantedTarget='q'}}
            assert(#run(false).preparedScope.rows==0) -- Native spare still exists but it cannot advance q.
            subset={{a='a',b='b',species='q',wantedTarget='q'}}
            local exact=run(false).preparedScope.rows
            assert(#exact==1 and exact[1].species=='q' and exact[1].wantedTarget=='q')
            raw.registered.q=true
            local completed,finished=run(false)
            assert(#completed.wanted==0 and #finished==0 and completed.total==0)
            -- Abandon F5 and reopen the same ranch with the saved
            -- selection still present. Only ordinary rules may apply.
            subset=nil
            policy.wantedIgnoreLimits=true
            policy.treeLocks={q=true}
            policy.xGoals={q=true}
            raw.monsters[1].plus=100
            local normal,clean=run(false)
            local rules=normal.input.parentContext.policy
            assert(not normal.wantedRoute and not normal.queryParents and not normal.unlockCandidate)
            assert(not next(rules.treeLocks) and not next(rules.xGoals))
            assert(not rules.wantedIgnoreLimits and #rules.wantedSpecies==0)
            assert(#clean==1 and not clean[1].wantedTarget and not clean[1].xReserveLoss)
            assert(#assert(search.subset(normal,active))==1)
            assert(not search.firstOnly(normal,active[1].wantedTarget and active[1] or active[2]))
            assert(run(true).reused)
            -- Reopening an earlier save must enable X planning again.
            raw.registered.q=nil
            checkActive(run(false))
            subset={{a='a',b='b',species='q',wantedTarget='q'}}
            policy.wantedSpecies={}
            local removed,finished=run(false)
            assert(#removed.wanted==0 and #finished==0 and removed.total==0)
        """)

    def test_large_route_query_only_releases_verified_pin_to_sparse_cleanup(self):
        self.vm.execute("""
            db.species.q.rank='X'
            db.species.q.catalogId=require('species_recipes').species[35][1]
            for _,id in ipairs({'r','z','spare'}) do db.species[id]={name=id,rank='G',innate='a'} end
            db.wantedGraph={rules={q={{'p','r'}}},carriers={},rank={p=1,r=1,z=1,spare=1,q=9},outputs={'q'}}
            raw={registered={p=true,r=true,z=true},monsters={}}
            for i=1,242 do
                local m=mon(string.format('%03d',i),30)
                m.kind=i==1 and 'p' or i==2 and 'r' or 'z'
                m.plus=i==1 and 100 or 0
                raw.monsters[i]=m
            end
            function children(a,b)
                if a=='001' and b=='002' then return {'q','spare'} end
                if a=='001' or (a=='003' and b=='004') then return {'spare'} end
                return {}
            end
            local function batch(pairs)
                local results={}
                for i,v in ipairs(pairs) do results[i]=children(v[1],v[2]) end
                return results
            end
            policy={minLevel=30,maxPlus=50,maxPointGap=100,wantedSpecies={'q'}}
            for _,allow in ipairs({false,true}) do
                policy.wantedIgnoreLimits=allow
                local s=assert(search.begin(raw,db,idx,children,skills,batch,assert(search.prepare(raw,policy))))
                local done,rows
                repeat done,rows=search.step(s,2048,0.1); assert(done~=nil,rows) until done
                assert(s.input.sparseCleanup and s.checked==29161 and #rows==(allow and 2 or 1))
                for _,r in ipairs(rows) do
                    if r.a=='001' then assert(allow and r.b=='002' and r.wantedTarget=='q' and r.species=='q')
                    else assert(r.a=='003' and r.b=='004' and not r.wantedTarget) end
                end
                for _,e in ipairs(s.input.pairs) do
                    if e.a=='001' then assert(e.b=='002' and #e.children==1 and e.children[1].species=='q') end
                end
            end
        """)
