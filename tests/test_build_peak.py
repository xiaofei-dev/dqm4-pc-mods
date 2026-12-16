"""Two-generation build planning on real catalogue data and simulated native offers."""
import unittest

import test_monster_builds


class PeakTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            R=require("build_roster")
            P=require("build_peak")
            S=require("parent_policy")
            bp=require("build_planner")
            db.species.D.catalogId="ゴールデンスライム"
            db.species.D.rank="A"
            db.species.P.catalogId="ピッキー"
            db.species.Q.catalogId="おどるほうせき"
            db.species.Z.catalogId="ダークドレアム"
            goalD.focus,goalD.size=6,"S"
            function goldPolicy()
                local p={buildMaxPlus=true,builds={goalD},maxPlus=50,minLevel=10}
                R.setCaps(p,db)
                return p
            end
            function known(m,parents,grand)
                m.size="S"
                m.parents,m.grandparents=parents or {},grand or {}
                m.personality="冷静"
                m.baseStats={100,100,100,100,100,500}
                m.favorite=false
                return m
            end
            body=known(mon('01','D','a','b','c'))
            body.plus=70
            nature=known(mon('02','P','a','extra'))
            matter=known(mon('03','Q','b','other'))
            mystery=known(mon('04','Z','c','extra'))
            offer=function(a,b) return {'P','D','Q','Z'} end
            function perfect()
                body.parents={'D','Q'}
                body.grandparents={'D','P','Q','Z'}
            end
        """)

    def test_explicit_and_recovery_holds_rebind_before_scan_and_cache(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents={'D','P'}
            body.grandparents={'D','P','P','D'}
            local spare=known(mon('06','D','a','b','c'),{'D','P'})
            spare.plus=70
            matter.parents={'Q','Z'}
            local list={body,spare,matter}
            cache={}
            local rows,s=scan(list,p.builds,p)
            assert(count(rows)==1 and s.policy.buildAnchors[body.id]==1)
            local prior=rows
            p.blockedParents={[body.id]=true}
            rows,s=scan(list,p.builds,p)
            assert(not hit and count(rows)==1 and s.policy.buildAnchors[spare.id]==1)
            assert(not S.eligible(body,S.routePolicy(s.policy)) and not B.prepare(prior,raw,"room",s.policy))
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            rows,s=scan(list,p.builds,p)
            assert(hit and count(rows)==1)
            p.blockedParents[matter.id]=true
            assert(not s.policy.blockedParents[matter.id])
            rows,s=scan(list,p.builds,p)
            assert(not hit and count(rows)==0)
            p.blockedParents=nil
            rows,s=scan(list,p.builds,p)
            assert(count(rows)==1 and s.policy.buildAnchors[body.id]==1)
        """)

    def test_calculation_and_metal_body(self):
        self.vm.execute("""
            local function check(key,i,size,plus,score,book,expected)
                local n=P.limit(key,i,size,plus,score,book)
                assert(n==expected,tostring(n)..' instead of '..expected)
            end
            for score,value in pairs({[0]=1220,[4]=1277,[6]=1305,[8]=1334,[10]=1362}) do
                check('ゴールデンスライム',6,'S',70,score,'冷静',value)
            end
            check('ゴールデンスライム',6,'S',70,10,'気まぐれ',1062)
            check('ゴールデンスライム',6,'L',70,10,'冷静',1095)
            check('ゴールデンスライム',4,'L',70,10,'負けず嫌い',1704)
            check('キラーマシン2',3,'S',70,10,'勇敢',866)
            check('はぐれメタル',1,'S',35,5,'頑張り屋',469)
            check('ドラゴン',1,'L',50,10,'頑張り屋',1995)
        """)

    def test_perfect_blood_in_each_stat_and_six_relative_positions(self):
        self.vm.execute("""
            local sets={{1,2,7,8},{2,4,6,7},{2,5,6,8},{3,4,5,6},{1,3,4,7},{1,3,5,8}}
            local families={1,2,3,4,5,6,7,8}
            for i,s in ipairs(sets) do
                assert(P.score(i,{s[1],s[1]},s,families)==10)
                assert(P.score(i,{s[1],s[2]},{s[1],s[2],s[3],s[1]},families)==8)
                assert(P.score(i,{s[1]},{[3]=s[3],[4]=s[4]},families)==4)
                assert(P.score(i,{},nil,families)==nil and P.score(i,{},{},families)==0)
                assert(P.score(i,{s[1],'unmapped'},s,families)==nil)
            end
        """)

    def test_only_verified_individual_is_favorited_no_seeds_or_equipment_needed(self):
        self.vm.execute("""
            local p=goldPolicy()
            p.buildMaxPlus=false
            local raw={nativeRoster=true,pairSession='new',monsters={body},pedigree={}}
            local stars=0
            require('roster').favoriteBuild=function(_,m) stars=stars+1; return true end
            local function verify(complete)
                local finished=S.bindBuilds(p,raw.monsters)
                assert((finished[1]==body.id)==complete)
                require('build_favorites').refresh(raw,p,db,function() end)
                assert(stars==(complete and 1 or 0))
                if not complete then assert(p.buildAnchors[body.id]==1 and not S.eligible(body,p)) end
            end
            verify(false)
            perfect()
            body.grandparents=nil
            verify(false)
            perfect()
            body.plus=69
            verify(false)
            body.plus=70
            body.personality=nil
            verify(false)
            body.personality='気まぐれ'
            verify(true)
            require('synth_locale').set('zh-Hans')
            local result=bp.report(p.builds,raw,db,nil,p)[1]
            assert(result.finished and result.adjust and not result.strict)
            assert(p.buildLocks[body.id]==1 and p.buildAdjustments[body.id]==1)
            assert(not p.buildAnchors and not S.eligible(body,p))
            assert(result.detail:find('使用冷静之书') and result.detail:find('1062 → 1362'))
            body.personality='冷静'
            body.size='L'
            verify(true)
            local pending=bp.report(p.builds,raw,db,nil,p)[1]
            assert(pending.adjust and pending.detail:find('调整体型') and not pending.detail:find('使用冷静之书'))
            body.size='S'
            body.level=1
            body.equipment='irrelevant'
            verify(true)
            local complete=bp.report(p.builds,raw,db,nil,p)[1]
            assert(complete.finished and complete.strict and not complete.adjust and not p.buildAdjustments)
        """)

    def test_two_generations_prepare_the_other_branch_and_reuse_it(self):
        self.vm.execute("""
            local p=goldPolicy()
            local rows,s=scan({body,nature,matter,mystery},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==4 and rows[1].species=='D')
            assert(s.buildReport[1].held[matter.id] and s.buildReport[1].held[mystery.id])
            local tree=require('build_tree')
            local function steps(r,s)
                return tree.project(raw,db,index,goalD,1,s.buildReport[1],s.policy).remaining
            end
            assert(steps(rows,s)==3)
            body.parents={body.kind,nature.kind}
            body.level=1
            rows,s=scan({body,matter,mystery},p.builds,p)
            assert(#rows==0 and s.buildReport[1].held[matter.id])
            body.level=30
            rows,s=scan({body,matter,mystery},p.builds,p)
            assert(#rows==1 and rows[1].buildSlot==1 and not rows[1].buildFinal)
            assert(steps(rows,s)==2)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            local child=known(mon('05',rows[1].species,'b','other'),{'Q','Z'})
            child.level=1
            rows,s=scan({body,child},p.builds,p)
            assert(#rows==0 and s.buildReport[1].held[child.id])
            assert(s.buildReport[1].note:find(child.id) and s.buildReport[1].note:find("10"))
            child.level=30
            rows,s=scan({body,child},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==10 and rows[1].buildFinal)
            assert(steps(rows,s)==1)
            assert(not s.buildReport[1].finished and s.buildReport[1].status~= 'Ready this batch')
            child.parents[1]='D'
            assert(not B.prepare(rows,raw,'room',s.policy))
        """)

    def test_do_not_consume_prepared_partner_for_a_small_initial_gain(self):
        self.vm.execute("""
            local p=goldPolicy()
            matter.parents={'Q','Z'}
            matter.baseStats[6]=1100
            for _,level in ipairs({30,1}) do
                matter.level=level
                local rows,s=scan({body,matter,nature},p.builds,p)
                local r=s.buildReport[1].pair
                assert(r and (r.a==nature.id or r.b==nature.id))
                assert(s.buildReport[1].held[matter.id])
                assert(require('build_tree').project(raw,db,index,goalD,1,s.buildReport[1],s.policy).remaining==2)
            end
        """)

    def test_seed_shortfall_does_not_block_and_base_breaks_ties(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            mystery.parents={'Z','Q'}
            matter.baseStats[6]=800
            mystery.baseStats[6]=200
            local rows,s=scan({body,matter,mystery},p.builds,p)
            local r=s.buildReport[1].pair
            assert(r and (r.a==matter.id or r.b==matter.id))
            perfect()
            body.baseStats[6]=1
            assert(S.bindBuilds(p,{body})[1]==body.id)
        """)

    def test_score_before_base_and_no_rebreed_for_books(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            mystery.parents={'Z','Q'}
            nature.baseStats[6]=9000
            mystery.baseStats[6]=1000
            local rows,s=scan({body,matter,nature,mystery},p.builds,p)
            local r=s.buildReport[1].pair
            assert(r and (r.a==mystery.id or r.b==mystery.id))
            perfect()
            body.personality='普通'
            rows,s=scan({body,matter},p.builds,p)
            assert(#rows==0 and s.policy.buildLocks[body.id] and s.policy.buildAdjustments[body.id])
            body.personality='冷静'
            body.plus=69
            matter.parents={'Q','D'}
            rows,s=scan({body,matter},p.builds,p)
            assert(#rows==0)
        """)

    def test_incompatible_family_keeps_anchor_and_uses_only_independent_perfect_offers(self):
        self.vm.execute("""
            -- This real species requires an independent recipe for HP 10.
            -- Killing Machine 2 now caps at 7 with a retained body.
            db.species.D.catalogId='サンダーフロッグ'
            db.species.D.rank='D'
            db.species.Z.catalogId='スマイルリザード'
            db.species.Q.catalogId='デススパーク'
            goalD.focus=1
            local p=goldPolicy()
            body.plus=20
            matter.parents={'スライム','ダークドレアム'}
            mystery.parents={'ドラゴン','くさった死体'}
            matter.skills[2].id='a'
            local rows,s=scan({body,matter,mystery},p.builds,p)
            assert(count(rows)==0 and s.policy.buildAnchors[body.id])
            matter.level,mystery.level=100,100
            rows,s=scan({body,matter,mystery},p.builds,p)
            assert(count(rows)==1 and rows[1].buildPeakScore==10 and rows[1].buildFinal)
            assert(rows[1].a~=body.id and rows[1].b~=body.id)
        """)

    def test_distinct_allocations_for_the_same_species_and_talents(self):
        self.vm.execute("""
            perfect()
            local p=goldPolicy()
            p.builds[2]={species='D',skills={'a','b','c'},focus=6,size='L'}
            R.setCaps(p,db)
            local big=known(mon('00','D','a','b','c'),body.parents,body.grandparents)
            big.size,big.plus='L',70
            for _,list in ipairs({{body,big},{big,body}}) do
                local matched=S.bindBuilds(p,list)
                assert(matched[1]==body.id and matched[2]==big.id)
            end
            local matched=S.bindBuilds(p,{big})
            assert(not matched[1] and matched[2]==big.id)
        """)

    def test_a_finished_build_is_never_reassigned_to_make_two_partial_bodies(self):
        self.vm.execute("""
            perfect()
            local p=goldPolicy()
            p.builds[1].skills={'a'}
            p.builds[2]={species='D',skills={'a','b','c'},focus=1,size='S'}
            R.setCaps(p,db)
            local partial=known(mon('05','D','a','other'))
            body.personality='普通'
            for _,list in ipairs({{partial,body},{body,partial}}) do
                local done=S.bindBuilds(p,list)
                assert(done[1]==body.id and not done[2] and not p.buildAnchors)
                assert(p.buildAdjustments[body.id]==1 and not S.eligible(body,p))
            end
            local better=known(mon('06','D','a','other'),body.parents,body.grandparents)
            better.plus=70
            body.favorite=true
            local done=S.bindBuilds(p,{body,better})
            assert(done[1]==better.id and not p.buildAdjustments)
        """)

    def test_protected_higher_scoring_body_cannot_stall_an_upgradeable_twin(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents,body.grandparents={'D','P'},{'D','P','P','D'}
            local spare=known(mon('06','D','a','b','c'),{'D','P'})
            spare.plus=70
            matter.parents={'Q','Z'}
            for _,flag in ipairs({'favorite','party','reserve'}) do
                body[flag],body.protected=true,true
                local rows,s=scan({body,spare,matter},p.builds,p)
                assert(count(rows)==1 and s.policy.buildAnchors[spare.id]==1)
                assert(rows[1].a~=body.id and rows[1].b~=body.id and rows[1].buildPeakScore==10)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                body[flag],body.protected=false,false
            end
            -- A protected copy can still complete the build and retire it.
            perfect()
            body.favorite,body.protected=true,true
            local rows,s=scan({body,spare,matter},p.builds,p)
            assert(count(rows)==0 and s.policy.buildLocks[body.id]==1)
        """)

    def test_available_complement_beats_progress_and_rechecks_level_and_sp(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents,body.grandparents={'D','P'},{'D','P','P','D'}
            local spare=known(mon('06','D','a','b','c'),{'D','Q'})
            spare.plus=70
            matter.parents={'P','Z'}
            for _,list in ipairs({{body,spare,matter},{matter,spare,body}}) do
                local rows,s=scan(list,p.builds,p)
                assert(count(rows)==1 and s.policy.buildAnchors[spare.id]==1)
                assert(rows[1].buildPeakScore==10 and rows[1].buildFinal)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
            local function selected(uid)
                S.bindBuilds(p,{body,spare,matter})
                assert(p.buildAnchors[uid]==1)
            end
            selected(spare.id)
            matter.level=5
            selected(body.id)
            matter.level=30
            p.maxPointGap,matter.unspent=20,21
            selected(body.id)
            matter.unspent=20
            selected(spare.id)
            matter.favorite=true
            selected(body.id)
            matter.favorite=false
            selected(spare.id)
            matter.parents={'Q','Z'}
            selected(body.id)
        """)

    def test_f9_blocks_replay_after_an_already_bred_copy_is_found(self):
        self.vm.execute("""
            local p=goldPolicy()
            local rows,s=scan({body,nature,matter,mystery},p.builds,p)
            assert(#rows==1)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            perfect()
            body.personality='普通'
            body.size='L'
            assert(not B.confirm(job,raw,'room'))
            assert(not B.prepare(rows,raw,'room',s.policy))
            local again,update=scan({body,nature,matter,mystery},p.builds,p)
            assert(update.policy.buildLocks[body.id] and update.policy.buildAdjustments[body.id])
            for _,r in ipairs(again) do
                assert(not r.buildSlot and r.a~=body.id and r.b~=body.id)
            end
        """)

    def test_two_same_family_parents_do_not_cause_an_unreachable_upgrade_loop(self):
        self.vm.execute("""
            perfect()
            local p=goldPolicy()
            body.parents={'D','D'}
            body.plus=69
            local check=P.check(p,1,body)
            assert(check.score==10 and not check.met and not check.direct)
            local rows,s=scan({body,matter,mystery},p.builds,p)
            assert(count(rows)==0 and s.policy.buildAnchors[body.id])
            matter.parents={'D','P'}
            mystery.parents={'Q','Z'}
            matter.skills[2].id='a'
            mystery.plus=50
            matter.level,mystery.level=100,100
            rows,s=scan({body,matter,mystery},p.builds,p)
            assert(count(rows)==1 and rows[1].buildPeakScore==10 and rows[1].buildFinal)
            assert(rows[1].a~=body.id and rows[1].b~=body.id)
            assert(B.prepare(rows,raw,'room',s.policy))
        """)

    def test_same_family_partner_must_allow_the_last_cross_to_cap_plus(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.parents={'D','P'}
            local other=known(mon('06','D','a','other'),{'Q','Z'})
            body.plus=40
            assert(not P.partnerLevels(p,1,body,other))
            local rows,s=scan({body,other,matter,mystery},p.builds,p)
            local step=s.buildReport[1].pair
            assert(step and not step.final and step.species~='D')
            assert(not (step.a==other.id or step.b==other.id))
            body.plus=60
            local l,r=P.partnerLevels(p,1,body,other)
            assert(l==50 and r==50)
            rows,s=scan({body,other},p.builds,p)
            local report=s.buildReport[1]
            assert(#rows==0 and report.held[other.id])
            assert(report.note:find("50") and report.training[body.id]==50 and report.training[other.id]==50)
            body.level,other.level=l,r
            rows,s=scan({body,other},p.builds,p)
            assert(#rows==1 and rows[1].buildFinal and rows[1].buildPeakScore==10 and not rows[1].buildNeedsEnhancement)
            assert(B.prepare(rows,raw,'room',s.policy))
        """)

    def test_satisfied_slot_cannot_claim_unrelated_parents_in_same_batch(self):
        self.vm.execute("""
            perfect()
            body.personality='普通'
            local p=goldPolicy()
            local done=S.bindBuilds(p,{body,matter,mystery})
            assert(done[1]==body.id and p.buildAdjustments[body.id])
            local row={a=matter.id,b=mystery.id,buildSlot=1}
            assert(not S.validBuildGain(p,row,matter,mystery))
            row.buildSlot=nil
            assert(S.validBuildGain(p,row,matter,mystery))
        """)

    def test_old_slot_cannot_skip_live_verification_when_auto_is_off(self):
        self.vm.execute("""
            local p={builds={{species='D',skills={'a'}}},buildMaxPlus=false}
            R.setCaps(p,db)
            assert(p.builds[1].focus and p.builds[1].size and p.buildCaps[1].cap==70)
            body.personality=nil
            S.bindBuilds(p,{body})
            assert(p.buildAnchors[body.id] and not p.buildLocks[body.id])
        """)

    def test_x_at_plus_100_can_finish_only_its_own_lineage_without_losing_protection(self):
        self.vm.execute("""
            db.species.D.rank='X'
            db.species.D.catalogId='ダークドレアム'
            db.species.Z.catalogId='スライム'
            local p=goldPolicy()
            body.plus,body.parents=100,{'D','P'}
            matter.parents={'Q','Z'}
            local rows,s=scan({body,matter},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==10 and rows[1].buildFinal)
            assert(not rows[1].buildNeedsEnhancement and not S.eligible(body,s.policy))
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            assert(B.recheck(job,raw))
            local unlock=S.routePolicy(s.policy)
            assert(not S.eligible(body,unlock))
            s.policy.buildAncestry={[body.id]=true}
            assert(not S.anchorEligible(body,s.policy))
            assert(not S.validBuildGain(s.policy,rows[1],lookup[rows[1].a],lookup[rows[1].b]))
            for _,flag in ipairs({'favorite','party','reserve'}) do
                body[flag],body.protected=true,true
                local filtered=scan({body,matter},p.builds,p)
                assert(#filtered==0)
                body[flag],body.protected=false,false
            end
            matter.plus=100
            assert(#scan({body,matter},p.builds,p)==0)
            matter.plus=0
            perfect()
            body.personality='普通'
            rows,s=scan({body,matter},p.builds,p)
            assert(#rows==0 and s.policy.buildLocks[body.id])
        """)
