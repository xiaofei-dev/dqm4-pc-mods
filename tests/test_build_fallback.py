"""A direct build releases a training material only in that selection."""
from pathlib import Path
import tempfile
import unittest

import test_monster_builds


class BuildFallbackTests(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            gold,adult,young='ゴールデンスライム','神獣カシャル','ミミック'
            db.species[gold]={name='Gold',rank='A',innate='c'}
            db.species[adult]={name='Adult',rank='S',innate='other'}
            db.species[young]={name='Mimic',rank='B',innate='other'}
            local function member(id,kind,level,plus,parents,...)
                local m=mon(id,kind,...)
                m.level,m.plus,m.size,m.personality=level,plus,'S','普通'
                m.parents,m.grandparents=parents or {},{}
                m.baseStats={1000,1000,900,1000,800,1200}
                m.pairIdentity='g'..id
                return m
            end
            party={
                member('1',gold,100,70,{'ラーミア',gold},'a','b','c'),
                member('2',adult,100,66,{'ホワイトビート',adult},'other','extra'),
                member('3',young,60,0,nil,'other','extra'),
                member('4','P',60,0,nil,'b','plain'),
                member('5','P',60,0,nil,'other','extra'),
                member('6','P',60,0,nil,'b','plain')
            }
            function offer(a,b)
                local k=a<b and a..b or b..a
                if k=='12' then return {gold} end
                if k=='34' or k=='56' then return {'P'} end
                return {}
            end
            local prepare=Search.prepare
            function Search.prepare(raw,...)
                raw.pairSession,raw.nativeRoster='live',true
                return prepare(raw,...)
            end
            b=goal(gold,'a','b','c')
            b.size,b.focus,b.secondary='S',6,5
            p={builds={b},buildMaxPlus=true,minLevel=60,maxPlus=99,buildSeedMode='best',
               reworkItems={{nature=true,size=true,observed=true}}}
            require('build_roster').setCaps(p,db)
            cache={}
            scope=require('selection_scope')
            ui=require('workshop_ui')
            function review(s,rows,valid)
                assert((not not ui.batchConfirmation(s,rows,true))==valid)
                assert((not not B.prepare(rows,raw,'room',s.policy))==valid)
            end
        """)

    def test_rejected_finish_restores_the_same_checked_material_step_as_no_offer(self):
        self.vm.execute("""
            local preview=native
            function native(x,y,c)
                local prior=omit
                if reject and (x=='2' or y=='2') then omit='a' end
                local result=preview(x,y,c)
                omit=prior
                return result
            end
            for _,level in ipairs({100,60}) do
                party[3].level,party[3].size,party[3].personality=level,'L','積極的'
                for _,kind in ipairs({'invalid','absent','valid'}) do
                    reject,cache=kind=='invalid',{}
                    function offer(a,d)
                        local k=a<d and a..d or d..a
                        if kind~='absent' and k=='12' or level==100 and k=='13' then return {gold} end
                        return {}
                    end
                    for pass=1,2 do
                        local rows,s=scan(party,{b},p)
                        assert(hit==(pass==2))
                        local r=s.buildReport[1]
                        local guard=s.policy.buildFallback[1]
                        if kind=='valid' then
                            assert(#rows==1 and rows[1].buildFinal and rows[1].a=='2' and rows[1].b=='1')
                            assert(guard.a=='2' and guard.held['3'])
                        elseif level==100 then
                            local row=assert(rows[1])
                            assert(#rows==1 and r.seedRoute and not r.seedTask and not row.buildFinal)
                            assert(row.a=='3' and row.b=='1' and row.seedStep==3 and row.buildSlot==1)
                            assert(row.buildRequired.a and row.buildRequired.b and row.buildRequired.c)
                            assert(r.pair.a==row.a and r.pair.b==row.b and not r.held['2'])
                            assert(guard.parents['1'] and guard.parents['3'] and not guard.parents['2'])
                            local merge=require('build_receipts').checkedBuilds
                            local route={field=true,buildPolicy=s.policy}
                            local pair=assert(merge(s,route,{['1']=gold,['3']=young}))[1].seedPair
                            assert(pair.step==3 and pair.a==row.a and pair.b==row.b and pair.species==row.species)
                            assert(not merge(s,route,{['1']=gold}))
                            local job=assert(B.prepare(rows,s.raw,'room',s.policy))
                            assert(B.confirm(job,s.raw,'room') and job.state=='ready')
                        else
                            assert(#rows==0 and not r.pair and r.seedTask.uid=='3' and r.training['3']==100)
                            assert(guard.held['1'] and guard.held['3'] and not guard.held['2'])
                        end
                    end
                end
            end
        """)

    def test_no_native_inheritance_offer_cannot_authorize_or_advertise_a_step(self):
        self.vm.execute("""
            party[3].level=100
            local tracker=require('scout_tracker')
            omit='a'
            for _,direct in ipairs({true,false}) do
                cache={}
                function offer(x,y)
                    local k=x<y and x..y or y..x
                    if direct and k=='12' or k=='13' then return {gold} end
                    return {}
                end
                for pass=1,2 do
                    local rows,s=scan(party,{b},p)
                    local r=s.buildReport[1]
                    assert(hit==(pass==2) and #rows==0 and not r.pair)
                    assert(r.seedRejected and r.retryNotice and not r.seedTask and r.detail:find('inherited'))
                    local guard=s.policy.buildFallback[1]
                    assert(guard.held['1'] and guard.held['3'] and not guard.held['2'])
                    local view={search=s,rows=rows,scope=s.preparedScope,actionable=true,autoBackup=true}
                    tracker.remember(view,ui.preview(view,'Tab',false),false)
                    local items=assert(tracker.remaining(s.raw,false,true)).items
                    assert(#items==1 and not items[1].nextPair and items[1].action==r.status)
                    local report=assert(tracker.checkedBuilds(s,{buildPolicy=s.policy}, {['1']=gold,['3']=young}))[1]
                    assert(report.seedRejected and not report.held and not report.materials)
                end
            end
        """)

    def test_toggle_filters_cache_and_submission_share_the_same_material_guard(self):
        self.vm.execute("""
            for pass=1,2 do
                local rows,s=scan(party,{b},p)
                assert(hit==(pass==2) and #rows==3 and rows[1].buildFinal)
                local sc=s.preparedScope
                local dependent=rows[2].a=='3' and 2 or 3
                local cleanup,other=rows[dependent],rows[5-dependent]
                assert(cleanup.a=='3' and other.a=='5')
                review(s,rows,true)
                assert(not sc.materialHolds and not Search.firstOnly(s,cleanup))
                assert(Search.firstOnly(s,other))
                assert(scope.change(sc,'toggle'))
                assert(#sc.rows==1 and sc.rows[1].a==other.a and sc.materialHolds[cleanup.a]==1)
                review(s,sc.rows,true)
                -- A stale preview, reordered batch, or include-only click
                -- must not take this shortcut without its real owner.
                review(s,{cleanup,other},false)
                review(s,{cleanup,rows[1]},false)
                sc.cursor=dependent
                assert(scope.change(sc,'toggle'))
                assert(#sc.rows==1 and sc.held[cleanup.a] and sc.materialHolds[cleanup.a]==1)
                assert(scope.change(sc,'builds') and #sc.rows==0)
                assert(scope.change(sc,'all') and #sc.rows==3 and not sc.materialHolds)
                review(s,sc.rows,true)
            end
        """)

    def test_no_stale_release_after_new_scan_or_permanent_hold_after_cancel(self):
        self.vm.execute("""
            local rows,s=scan(party,{b},p)
            assert(s.policy.buildFallback[1].held['3'])
            assert(not require('parent_policy').forScan(s.policy).buildFallback)
            party[2].level=59
            local remaining,wait=scan(party,{b},p)
            local guard=wait.policy.buildFallback[1]
            assert(not hit and guard.held['3'] and not guard.a and #remaining==1)
            assert(wait.buildReport[1].seedTask.uid=='3' and remaining[1].a=='5')
            review(wait,{rows[2].a=='3' and rows[2] or rows[3]},false)
            local released,plain=scan(party,{},p)
            assert(not hit and not plain.policy.buildFallback and #released==2)
            review(plain,released,true)
        """)

    def test_two_claims_need_two_exact_finishes_but_do_not_block_other_goals(self):
        self.vm.execute("""
            local check=require('build_seed_step').fallbackConflicts
            local policy={buildFallback={
                [1]={a='a',b='b',species='C',held={x=true}},
                [2]={a='d',b='e',species='F',held={y=true}}
            }}
            local a={a='a',b='b',species='C',buildSlot=1,buildFinal=true}
            local b={a='d',b='e',species='F',buildSlot=2,buildFinal=true}
            local shared={a='x',b='y'}
            assert(not check(policy,{a,b,shared}))
            assert(check(policy,{a,shared}).x==2 and check(policy,{b,shared}).x==1)
            a.a='other'
            assert(check(policy,{a,b,shared}).x==1)
            a.a,a.buildFinal='a',false
            assert(check(policy,{a,b,shared}).x==1)
            local dex={a='x',b='v',wantedTarget='W'}
            local other={a='y',b='w',buildSlot=3}
            -- A discovery retains priority. Slot 3 must wait for slot 2's
            -- confirmed finish or supply a separate ingredient.
            assert(check(policy,{dex,other}).y==2)
            assert(not check(policy,{dex,b,other}))
            other.a='z'
            assert(not check(policy,{dex,other}))
        """)

    def test_second_slot_prices_a_spare_before_review_instead_of_stalling(self):
        self.vm.execute("""
            local buddy=goal('D','other','plain','c')
            local steps=require('build_seed_steps')
            local original=steps.apply
            steps.apply=function(s,slot,info,...)
                if slot==1 then
                    -- The guide picked the final material, but the native
                    -- final pair has yet to pass its ordinary cross check.
                    s.buildFallback={[1]={['1']=true,['3']=true}}
                    return
                end
                return original(s,slot,info,...)
            end
            function offer(a,b)
                local k=a<b and a..b or b..a
                if k=='34' or k=='45' then return {'D'} end
                return {}
            end
            local pool={party[1],party[3],party[4]}
            local rows,s=scan(pool,{b,buddy},p)
            assert(#rows==0 and not s.buildReport[2].pair and s.policy.buildFallback[1].held['3'])
            pool[4]=party[5]
            rows,s=scan(pool,{b,buddy},p)
            assert(#rows==1 and rows[1].buildSlot==2 and rows[1].buildFinal)
            assert(rows[1].a=='4' and rows[1].b=='5' and s.policy.buildFallback[1].held['3'])
            review(s,rows,true)
        """)

    def test_resume_rebuilds_current_holds_before_selection_and_confirmation(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vm.globals().history=(Path(tmp.name)/"history").as_posix()
        self.vm.execute("""
            local driver=require('batch_driver')
            local journal=require('resume_journal')
            require('roster').items=function()
                return {S=2,[require('build_peak').targetNature(6)]=2}
            end
            for i=1,2 do
                resume=nil
                party[2].level=100
                local rows,s=scan(party,{b},p)
                local path=history..i
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(driver.start(job,raw,'room',0,journal.open(path),{}))
                -- No submission. On the second run the old owner is no
                -- longer eligible, but cleanup is still in the journal.
                if i==2 then party[2].level=59 end
                local report=assert(journal.open(path):inspect(raw,s.policy))
                assert(report.enabled and #report.pairs==(i==1 and 3 or 2))
                resume=report.pairs
                local again,r=scan(party,{b},p)
                local sc=r.preparedScope
                if i==1 then
                    assert(#again==3 and again[1].buildFinal)
                    review(r,again,true)
                    assert(scope.change(sc,'toggle'))
                end
                local dependent=rows[2].a=='3' and rows[2] or rows[3]
                assert(dependent.a=='3')
                review(r,{dependent},false)
                assert(#sc.rows==1 and sc.rows[1].a=='5')
                local safe=assert(B.prepare(sc.rows,raw,'room',r.policy))
                assert(driver.start(safe,raw,'room',0,journal.open(path),{resuming=true}))
            end
        """)
