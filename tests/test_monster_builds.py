"""Monster builds exercise the normal F6 -> edit selection -> F9 path."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class MonsterBuildTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            Search=require('pair_search')
            B=require('batch')
            db={species={},skills={},maxPoints={},evolutions={low='high'},recipeGroups={}}
            for _,id in ipairs({'P','Q','D','Z'}) do
                db.species[id]={name='Name '..id,rank='F',innate='plain'}
            end
            db.species.D.innate='c'
            for _,id in ipairs({'a','b','c','plain','extra','other','low','high','rare'}) do
                db.skills[id]={name=id,catalogId=id}
                db.maxPoints[id]=100
            end
            index=assert(require('upgrade_plan').new(db))
            function mon(id,kind,...)
                local m={id=id,kind=kind,level=30,plus=0,protected=false,unspent=0,skills={}}
                for i,t in ipairs({...}) do m.skills[i]={id=t,points=0} end
                return m
            end
            function goal(kind,...) return {species=kind,skills={...}} end
            function offer(a,b) return {'P','D'} end
            function native(a,b,child)
                local ids,skills={},{}
                local function add(id)
                    if not ids[id] and id~=omit then
                        skills[#skills+1]={id=id,points=0}
                        ids[id]=true
                    end
                end
                add(db.species[child].innate)
                for _,m in ipairs({lookup[a],lookup[b]}) do
                    for _,t in ipairs(m.skills) do
                        add(t.id)
                        if t.id=='low' and t.points+m.unspent>=100 then add('high') end
                    end
                end
                return {skills=skills,slots=math.min(#skills,slots or 3)}
            end
            function scan(monsters,builds,p,registered,pedigree)
                p=p or {}
                p.builds=builds
                raw={monsters=monsters,registered=registered or {P=true,Q=true,D=true,Z=true},saveKey='replay',pedigree=pedigree or {}}
                local filter=assert(Search.prepare(raw,p))
                lookup=filter.byId
                local s=assert(Search.begin(raw,db,index,offer,native,nil,filter))
                s.policy=filter.policy
                s.preparePreview=require('selection_scope').new
                if resume then
                    s.resume=true
                    assert(Search.restrict(s,resume))
                elseif cache then hit=Search.reuse(s,cache,'room') end
                local done,rows
                repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
                if #rows>0 then
                    local selected=assert(Search.subset(s,rows))
                    assert(#selected==#rows)
                    assert(B.prepare(selected,raw,'room',filter.policy))
                end
                return rows,s
            end
            function count(rows)
                local n=0
                for _,r in ipairs(rows) do if r.buildSlot then n=n+1 end end
                return n
            end
            a,b=mon('1','P','a','extra'),mon('2','Q','b','other')
            goalD=goal('D','a','b','c')
        """)

    def test_native_innate_and_inherited_pins_survive_rescan_review_and_resume(self):
        self.vm.execute("""
            cache={}
            local rows,s=scan({a,b},{[3]=goalD})
            assert(not hit)
            local r=assert(rows[1])
            assert(r.buildSlot==3 and r.buildFinal and r.buildTarget=='D' and #r.skills==3)
            assert(r.buildRequired.a and r.buildRequired.b and r.buildRequired.c)
            assert(s.buildReport[3].status)
            local again,cached=scan({a,b},{[3]=goalD})
            assert(hit and again[1].buildSlot==3 and cached.buildReport[3].status)
            resume=rows
            local retry=scan({a,b},{[3]=goalD})
            assert(#retry==1 and retry[1].buildFinal and retry[1].buildSlot==3)
        """)

    def test_four_equal_slots_not_deduplicated_or_reusing_a_parent(self):
        self.vm.execute("""
            local all,builds={},{}
            for i=1,4 do
                all[#all+1]=mon(i..'a','P','a','extra')
                all[#all+1]=mon(i..'b','Q','b','other')
                builds[i]=goalD
            end
            local rows=scan(all,builds)
            assert(count(rows)==4,count(rows))
            local seen={}
            for _,r in ipairs(rows) do
                assert(r.buildFinal and not seen[r.buildSlot])
                seen[r.buildSlot]=true
            end
            local existing=mon('done','D','a','b','c')
            existing.level=1
            all[#all+1]=existing
            rows=scan(all,builds)
            assert(count(rows)==3)
            for _,r in ipairs(rows) do assert(r.a~='done' and r.b~='done') end
        """)

    def test_direct_build_waits_for_a_spare_instead_of_stripping_a_sibling(self):
        self.vm.execute("""
            local body=mon('1','Q','extra','b')
            local mate=mon('2','Z','rare','a')
            local train=mon('4','P','other','low')
            local spare=mon('3','P','b','high')
            local one=goal('Q','extra','b','other')
            local two=goal('D','b','c','rare')
            for _,mode in ipairs({'best','strict','ignore'}) do
                for _,i in ipairs({1,3}) do
                    local j=4-i
                    local goals={[i]=one,[j]=two}
                    local policy={buildSeedMode=mode}
                    local rows,s=scan({body,mate,train},goals,policy)
                    assert(s.buildReport[i].held[body.id])
                    assert(not s.buildReport[j].pair)
                    for _,r in ipairs(rows) do assert(r.a~=body.id and r.b~=body.id) end
                    rows=scan({body,mate,train,spare},goals,policy)
                    assert(rows[1].buildSlot==j and rows[1].a==mate.id and rows[1].b==spare.id)
                    goals[i]=nil
                    rows=scan({body,mate,train},goals,policy)
                    assert(rows[1].buildSlot==j and rows[1].a==body.id and rows[1].b==mate.id)
                end
            end
        """)

    def test_preparation_with_evolution_and_existing_target(self):
        self.vm.execute("""
            local base=mon('t','D','a','other')
            local l=mon('l','Q','low')
            l.skills[1].points=100
            local rows=scan({base,l},{goal('D','a','high','c')})
            assert(count(rows)==1 and rows[1].buildFinal and rows[1].buildRequired.high)
            local partial=scan({base,b},{goal('D','a','b','other')})
            assert(partial[1].buildFinal)
            -- A young donor is available in a future batch. This is not
            -- a skill which needs to be acquired outside the paddock.
            local rare=mon('rare','Z','rare')
            rare.level=1
            local middle=scan({base,b,rare},{goal('D','a','b','rare')})
            assert(count(middle)==1 and not middle[1].buildFinal)
            local child=mon('baby','D','a','b','c')
            child.level=1
            local waiting,s=scan({child,a,b,rare},{goal('D','a','b','rare')},{minLevel=27})
            assert(count(waiting)==0 and s.buildReport[1].detail:find('27'))
            assert(s.buildReport[1].status=='Training')
        """)

    def test_build_spends_reserves_but_still_needs_native_options_and_slots(self):
        self.vm.execute("""
            omit='b'
            local rows=scan({a,b},{goalD})
            assert(count(rows)==0)
            omit=nil
            slots=2
            rows=scan({a,b},{goalD})
            assert(count(rows)==0)
            slots=nil
            rows=scan({a,b},{goalD},{thresholds={extra=1}})
            assert(count(rows)==1 and rows[1].buildFinal and rows[1].buildReserveLoss.extra==1)
            assert(not rows[1].xReserveLoss and #rows[1].skills==3)
        """)

    def test_build_only_reserve_exceptions_survive_cache_and_preserve_native_gate(self):
        self.vm.execute("""
            local p={thresholds={a=50,extra=50,b=50,other=50},coopRare={a=true,b=true,extra=true,other=true}}
            cache={}
            assert(#scan({a,b},{},p)==0)
            local rows,s=scan({a,b},{goalD},p)
            assert(not hit and #rows==1 and rows[1].buildFinal)
            assert(rows[1].buildOnlineLoss.extra==1 and rows[1].buildOnlineLoss.other==1)
            assert(not rows[1].buildOnlineLoss.a and not rows[1].buildOnlineLoss.b)
            local replay,cached=scan({a,b},{goalD},p)
            assert(hit and cached.reused and replay[1].buildOnlineLoss.extra==1)
            local edited={}
            for k,v in pairs(replay[1]) do edited[k]=v end
            edited.buildRequired={a=true}
            assert(#Search.subset(cached,{edited})==0)
            assert(#scan({a,b},{},p)==0)
            cache=nil
            omit='b'
            assert(#scan({a,b},{goalD},p)==0)
            omit=nil
            slots=2
            assert(#scan({a,b},{goalD},p)==0)
            slots=nil
            a.level=18
            p.minLevel=19
            assert(#scan({a,b},{goalD},p)==0)
        """)

    def test_prefer_spare_seat_then_alternate_parent_without_online_loss(self):
        self.vm.execute("""
            local p={thresholds={extra=50,other=50},coopRare={extra=true}}
            local r=scan({a,b},{goal('D','a','b')},p)[1]
            assert(r.buildFinal and not r.buildOnlineLoss and r.buildReserveLoss.other==1)
            local twin=mon('3','P','a','plain')
            a.plus,p.maxPlus=70,99
            for _,pool in ipairs({{a,b,twin},{twin,b,a}}) do
                local best=scan(pool,{goalD},p)[1]
                assert(best.buildFinal and not best.buildOnlineLoss and best.a~='1' and best.b~='1')
            end
            local only=scan({a,b},{goalD},p)[1]
            assert(only.buildFinal and only.buildOnlineLoss.extra==1)
            p.thresholds={}
            local paused=scan({a,b},{goalD},p)[1]
            assert(paused.buildOnlineLoss.extra==1 and not (paused.buildReserveLoss or {}).extra)
        """)

    def test_family_upgrade_reports_exact_online_tier_without_charging_family(self):
        self.vm.execute("""
            local p={thresholds={high=50},families={high={'low','high'}},
                family={low='high',high='high'},coopRare={high=true}}
            local low=mon('3','P','low','extra')
            low.unspent=120
            local r=scan({low,b},{goal('D','high','b','c')},p)[1]
            assert(r.buildFinal and r.buildRequired.high and r.buildOnlineLoss.low==1)
            assert(not r.buildReserveLoss)
        """)

    def test_missing_body_uses_native_offer_then_locks_the_actual_child(self):
        self.vm.execute("""
            cache={}
            for _,dex in ipairs({{P=true,Q=true},{P=true,Q=true,D=true}}) do
                local rows,s=scan({a,b},{goalD},{},dex)
                assert(#s.wanted==0 and #rows==1)
                assert(rows[1].buildSlot==1 and rows[1].buildFinal and rows[1].species=='D')
                assert(s.buildReport[1].status=='Ready this batch')

                -- Another pair could still make D. The actual child, even at
                -- level one, finishes this slot independently of that offer.
                local baby=mon('new','D','a','b','c')
                baby.level=1
                local again,nextScan=scan({a,b,baby},{goalD},{},{P=true,Q=true,D=true})
                assert(not hit and count(again)==0 and nextScan.policy.buildLocks.new==1)
            end
        """)

    def test_missing_body_walks_recipe_then_trains_before_finishing_with_or_without_entry(self):
        self.vm.execute("""
            db.wantedGraph={rules={D={{'Z','Q'}},Z={{'P','P'}}},rank={P=1,Q=1,D=1,Z=1},
                carriers={},outputs={'Z','D'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                if x=='1' and y=='3' then return {'Z'} end
                if x=='z' or y=='z' then return {'D'} end
                return {'P'}
            end
            for _,dex in ipairs({{P=true,Q=true},{P=true,Q=true,D=true}}) do
                local p={minLevel=20,maxPlus=99}
                local rows,s=scan({a,b,mon('3','P','other')},{goalD},p,dex)
                assert(#s.wanted==0 and count(rows)==1 and not rows[1].buildFinal)
                assert(rows[1].species=='Z' and rows[1].buildTarget=='D')
                local z=mon('z','Z','a','plain')
                z.level,dex.Z=1,true
                rows,s=scan({z,b},{goalD},p,dex)
                local waiting=s.buildReport[1]
                assert(count(rows)==0 and waiting.held.z and waiting.status=='Training')
                assert(waiting.detail:find('Name Z') and waiting.detail:find('20'))
                z.level=20
                rows,s=scan({z,b},{goalD},p,dex)
                assert(#rows==1 and rows[1].buildFinal and rows[1].species=='D')
            end
        """)

    def test_missing_ordinary_body_keeps_donors_and_can_prepare_talents(self):
        self.vm.execute("""
            function offer() return {'P'} end
            for _,dex in ipairs({{P=true,Q=true},{P=true,Q=true,D=true}}) do
                local rows,s=scan({a},{goalD},{},dex)
                local waiting=s.buildReport[1]
                assert(#rows==0 and waiting.held[a.id])
                assert(waiting.status=='Need talent' and waiting.missingSkills[1]=='b')
                assert(waiting.detail:find(dex.D and 'Missing' or 'Uncollected'))
                assert(waiting.detail:find('Name D') and waiting.detail:find('Talents needed'))
                rows=scan({a,b},{goalD},{},dex)
                assert(#rows==1 and rows[1].buildSlot==1 and not rows[1].buildFinal)
                assert(rows[1].buildRequired.a and rows[1].buildRequired.b)
            end
        """)

    def test_missing_gift_skips_donor_merge_but_keeps_other_slot_and_real_offers(self):
        self.vm.execute("""
            db.species.G={name='Gift',rank='F',innate='plain',catalogId='ファミリナイト'}
            local builds={goal('G','a','b'),[4]=goal('D','extra','other','c')}
            local c,d=mon('3','P','extra'),mon('4','Q','other')
            local p={thresholds={a=50,b=50,extra=50,other=50},coopRare={a=true,b=true,extra=true,other=true}}
            function offer(x,y)
                if x=='1' and y=='2' then return {'P'} end
                if x=='3' and y=='4' then return {'D'} end
                return {}
            end
            for _,dex in ipairs({{P=true,Q=true},{P=true,Q=true,G=true}}) do
                local rows,s=scan({a,b,c,d},builds,p,dex)
                assert(#rows==1 and rows[1].buildSlot==4 and rows[1].buildFinal)
                local paused=s.buildReport[1]
                assert(paused.gift and not next(paused.held or {}))
                assert(paused.status==(dex.G and 'Missing' or 'Uncollected'))
            end
            -- Native offers take precedence even if a future update adds
            -- a way to make this species without owning it beforehand.
            function offer() return {'G'} end
            local rows=scan({a,b},{builds[1]},p,{P=true,Q=true})
            assert(#rows==1 and rows[1].buildFinal and rows[1].species=='G')
            local gift=mon('gift','G','a','plain')
            rows=scan({gift,b},{builds[1]},p,{G=true,Q=true})
            assert(#rows==1 and rows[1].buildFinal and rows[1].species=='G')
        """)

    def test_missing_species_walk_respects_held_pair_and_progress(self):
        self.vm.execute("""
            db.wantedGraph={rules={D={{'Z','Q'}},Z={{'P','P'}}},rank={P=1,Q=1,D=1,Z=1},
                carriers={},outputs={'Z','D'},group={},lineage={},special={},gates={}}
            function offer(x,y)
                if x=='1' and y=='3' then return {'Z'} end
                return {'P'}
            end
            local rows=scan({a,b,mon('3','P','other')},{goal('D','a')},{maxPlus=99})
            assert(count(rows)==1 and not rows[1].buildFinal and rows[1].species=='Z')
            local p={maxPlus=99,thresholds={a=50,extra=50,b=50,other=50},
                coopRare={a=true,b=true,extra=true,other=true}}
            rows=scan({a,b,mon('3','P','other','b')},{goal('D','a')},p)
            assert(count(rows)==1 and rows[1].species=='Z' and rows[1].buildOnlineLoss)
            assert(not rows[1].buildOnlineLoss.a and not rows[1].buildFinal)
        """)

    def test_missing_x_precedes_build_and_returns_parents_after_registration(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer() return {'X','D'} end
            local rows=scan({a,b},{goalD},{wantedSpecies={'X'},maxPlus=50})
            assert(#rows==1 and rows[1].wantedTarget=='X' and not rows[1].buildSlot)
            rows=scan({a,b},{goalD},{wantedSpecies={'X'},maxPlus=50},{X=true,D=true})
            assert(#rows==1 and rows[1].buildFinal and rows[1].species=='D')
        """)

    def test_one_unlock_waits_for_real_talents_but_other_build_can_proceed(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer(x,y) return lookup[x].kind~=lookup[y].kind and {'X','D'} or {} end
            local c,d=mon('3','P','a'),mon('4','Q','b')
            local p={wantedSpecies={'X'},maxPlus=50}
            local builds={goal('X','a','b','plain'),goalD}
            cache={}
            local rows,s=scan({a,b,c,d},builds,p)
            assert(#rows==2 and count(rows)==1 and s.buildReport[1].status=='Monsterpedia first')
            for _,r in ipairs(rows) do
                assert((r.species=='X' and r.wantedTarget=='X' and not r.buildSlot)
                    or (r.species=='D' and r.buildSlot==2 and r.buildFinal))
            end
            local scope=s.preparedScope
            local change=require('selection_scope').change
            local function review()
                local m=require('workshop_ui').preview({search=s,rows=scope.rows,scope=scope,actionable=true})
                assert(m.screen=='preview' and #m.rows==2)
                local any=0
                for _,row in ipairs(m.rows) do
                    if row.selected then
                        assert(row.estimate==require('synthesis_count').label(1,false,true),tostring(row.estimate))
                        any=any+1
                    else assert(not row.estimate) end
                end
                return any
            end
            assert(review()==2)
            assert(change(scope,'builds') and scope.buildOnly and #scope.rows==1)
            assert(review()==1)
            assert(scope.rows[1].buildSlot==2 and change(scope,'all') and not scope.buildOnly)
            assert(review()==2)
            local cached,replay=scan({a,b,c,d},builds,p)
            assert(hit and #cached==2 and count(cached)==1 and replay.buildReport[1].status==s.buildReport[1].status)

            -- Keep the same selected IDs. The live registration closes the
            -- goal, then actual inherited talents decide whether to breed.
            local live={X=true,P=true,Q=true,D=true}
            local child=mon('baby','X','a','b','plain')
            child.level=1
            local complete,nextScan=scan({child,c,d},{builds[1]},p,live)
            assert(not hit and count(complete)==0 and nextScan.policy.buildLocks.baby==1)
            child.skills[3].id='extra'
            local partial,unlocked=scan({child,c,d},{builds[1]},p,live)
            assert(not hit and #unlocked.wanted==0 and count(partial)==1 and partial[1].buildFinal)
        """)

    def test_explicit_build_preview_never_spends_an_unlock_pair(self):
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','Q'}}},rank={P=1,Q=1,X=9},carriers={},
                outputs={'X'},group={},lineage={},special={},gates={}}
            function offer() return {'X','D'} end
            local rows,s=scan({a,b},{goal('X','plain')},{wantedSpecies={'X'},maxPlus=50})
            assert(#rows==1 and rows[1].wantedTarget=='X')
            local scope=s.preparedScope
            local change=require('selection_scope').change
            assert(change(scope,'builds') and #scope.rows==0 and scope.buildOnly)
            assert(change(scope,'toggle') and #scope.rows==1 and not scope.buildOnly)
        """)

    def test_large_paddock_keeps_independent_alternatives_and_build_only_selection(self):
        self.vm.execute("""
            local m={}
            for i=1,241 do m[i]=mon('n'..i,'P','a','b') end
            local rows,s=scan(m,{goalD,goalD,goalD,goalD})
            assert(s.input.sparseCleanup and #rows>4 and count(rows)==4)
            local change=require('selection_scope').change
            local scope=s.preparedScope
            assert(change(scope,'builds'))
            assert(scope.mode=='manual' and #scope.rows==4 and count(scope.rows)==4)
            assert(change(scope,'all') and #scope.rows==#rows)
        """)

    def test_different_talents_on_identical_species_and_low_level_lock(self):
        self.vm.execute("""
            local one,two=goal('D','a','c'),goal('D','b','other')
            local m1,m2=mon('3','D','extra'),mon('4','D','plain')
            local rows=scan({a,b,m1,m2},{one,two})
            assert(count(rows)==2)
            for _,row in ipairs(rows) do assert(row.buildFinal and row.species=='D') end
            local child=mon('baby','D','a','c')
            child.level=1
            local _,s=scan({child},{one},{minLevel=42})
            assert(s.policy.buildLocks.baby==1)
            local field=require('scout_tasks').forecast(raw,db,s.policy,{})
            assert(field.wantedRoute.blocked.baby)
        """)

    def test_consolidated_donor_is_kept_ahead_of_separate_older_copies(self):
        self.vm.execute("""
            function offer() return {'P'} end
            local donor=mon('combined','P','a','b')
            donor.level=31
            a.level,b.level=75,78
            local rows=scan({a,b,donor,mon('4','P','extra')},{goal('D','a','b','rare')})
            for _,row in ipairs(rows) do assert(row.a~='combined' and row.b~='combined') end
        """)

    def test_low_level_held_copy_explains_the_priority_instead_of_rebreeding(self):
        self.vm.execute("""
            local base=mon('reserved','D','other')
            base.level=1
            local p={builds={goalD},minLevel=35}
            local raw={monsters={base,a,b},registered={},pedigree={}}
            local ctx=assert(Search.prepare(raw,p))
            local s=assert(Search.begin(raw,db,index,offer,native,nil,ctx))
            s.wantedRoute={held={reserved=true},rows={}}
            s.input.pulse=function() end
            require('build_planner').plan(s,nil,function() error('duplicate') end)
            assert(s.buildReport[1].detail:find('35') and s.buildReport[1].detail:find('Name D'))
            assert(s.buildReport[1].status=='Held for dex')
            s.wantedRoute.rows={{species='D',a=a.id,b=b.id}}
            require('build_planner').plan(s,nil,function() error('duplicate') end)
            assert(s.buildReport[1].status=='From dex route')
        """)

    def test_unavailable_mates_are_not_described_as_a_talent_reserve_block(self):
        self.vm.execute("""
            local base=mon('base','D','a')
            local _,s=scan({base},{goal('D','b')})
            assert(s.buildReport[1].status=='Need talent' and s.buildReport[1].missingSkills[1]=='b')
            -- Two-tree mode pauses all builds. Use an over-cap parent to
            -- exercise the eligibility message while builds are active.
            base.plus=55
            local _,blocked=scan({base,b},{goal('D','a','b')},{minLevel=10,maxPlus=50})
            local report=blocked.buildReport[1]
            assert(report.status=='Check parents',report.status)
            assert(not report.detail:find('talent reserves',1,true))
        """)

    def test_do_not_consume_finished_target_or_ingredient_for_cleanup(self):
        self.vm.execute("""
            local complete=mon('existing','D','a','b','c')
            local base=mon('base','D','a','plain')
            function offer() return {'P'} end
            local rows=scan({a,b,base,complete},{goalD,goal('D','a','rare')})
            for _,r in ipairs(rows) do
                assert(r.a~='existing' and r.b~='existing' and r.a~='base' and r.b~='base')
            end
        """)
