"""A seed-route founder must not consume another build's partial body."""
import unittest

import test_build_peak
import test_seed_carrier


class SeedSiblingTests(unittest.TestCase):
    def setUp(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute("""
            -- Slot 1 can use either turtle. Only 004 has two talents for slot 2.
            p.builds[2]=goal(mate,'other','extra','rare')
            p.builds[2].focus,p.builds[2].size=3,'L'
            p.buildCaps[2]={key=mate,rank=2,cap=10}
            alt=trained('005',mate,'L','頑張り屋','plain','low')
            function run(...)
                local raw={nativeRoster=true,pairSession='live',saveKey='replay',
                    registered={},monsters={...}}
                local ctx=assert(Search.prepare(raw,p))
                assert(ctx.policy.buildBodies[1]==body)
                local s={raw=raw,db=db,byId=ctx.byId,buildReport={},
                    input={parentContext=ctx,pulse=function() end}}
                local task,held=steps.fallback(s,1,{rows={},held={}},{})
                assert(task and held[body.id] and s.buildFallback[1]==held)
                return task,held
            end
            function missing(...)
                local task,held=run(...)
                assert(not held[strong.id] and not held[alt.id])
                assert(task.mode=='required' and task.seedInput==mate and not task.nextPair)
            end
            function uses(wanted,other,...)
                local task,held=run(...)
                assert(held[wanted.id] and not held[other.id])
                if wanted.level<100 then
                    assert(task.mode=='training' and task.uid==wanted.id and task.threshold==100)
                else
                    assert(task.nextPair and not task.seedInput)
                end
            end
        """)

    def test_only_partial_body_is_not_a_founder_or_trainee(self):
        for level in (59, 100):
            with self.subTest(level=level):
                self.vm.globals().strong.level = level
                self.vm.execute("missing(body,strong); missing(strong,body)")

    def test_unrelated_talents_leave_the_same_species_usable(self):
        self.vm.execute("""
            for _,level in ipairs({59,100}) do
                alt.level=level
                uses(alt,strong,body,alt)
                uses(alt,strong,alt,body)
            end
        """)

    def test_choose_the_free_copy_in_either_order(self):
        for level in (59, 100):
            with self.subTest(level=level):
                self.vm.globals().strong.level = level
                self.vm.globals().alt.level = level
                self.vm.execute("""
                    uses(alt,strong,body,strong,alt)
                    uses(alt,strong,alt,strong,body)
                    uses(alt,strong,strong,body,alt)
                """)

    def test_tied_bodies_leave_the_compatible_partner_in_both_orders(self):
        self.vm.execute("""
            function offer(a,b) if a==body.id or b==body.id then return {target} end return {} end
            for _,reverseIds in ipairs({false,true}) do
                if reverseIds then strong.id,weak.id=weak.id,strong.id end
                for _,plus in ipairs({0,100}) do
                    weak.plus=plus
                    for _,pair in ipairs({{strong,weak},{weak,strong}}) do
                        local ctx=snapshot(table.unpack(pair))
                        lookup=ctx.byId
                        local owners=steps.progress(ctx.policy,raw,{},ctx.blocked,nil,nil,db)
                        assert(owners[weak.id]==2 and not owners[strong.id])
                        local task,held=run(body,table.unpack(pair))
                        assert(task.nextPair and held[strong.id] and not held[weak.id])
                        local s=assert(Search.begin(raw,db,index,offer,native,nil,ctx))
                        s.policy,s.preparePreview=ctx.policy,require("selection_scope").new
                        local done,rows
                        repeat done,rows=Search.step(s,20000,.02);assert(done~=nil,rows) until done
                        local selected=assert(Search.subset(s,rows))
                        assert(s.buildReport[2].body==weak.id and #selected==1)
                        local r=selected[1]
                        assert(r.buildSlot==1 and r.seedStep==1 and
                            (r.a==body.id and r.b==strong.id or r.b==body.id and r.a==strong.id))
                        local job=assert(B.prepare(rows,s.raw,"room",s.policy))
                        assert(B.confirm(job,s.raw,"room") and job.state=="ready")
                    end
                end
            end
        """)

    def test_protected_partner_is_never_lent_to_a_sibling(self):
        self.vm.execute("""
            for _,flag in ipairs({'favorite','party','completed','completionUnverified'}) do
                strong[flag]=true
                for _,pair in ipairs({{strong,weak},{weak,strong}}) do
                    local task,held=run(body,table.unpack(pair))
                    assert(task.seedInput==mate and not held[strong.id] and not held[weak.id])
                end
                strong[flag]=false
            end
            uses(strong,weak,body,strong,weak)
        """)

    def test_previous_body_only_breaks_a_true_tie(self):
        self.vm.execute("""
            local twin=trained('005',mate,'L','頑張り屋','other','extra')
            for _,pair in ipairs({{strong,twin},{twin,strong}}) do
                local policy=snapshot(table.unpack(pair)).policy
                assert(steps.progress(policy,raw,{},nil,nil,nil,db)[strong.id]==2)
                policy.buildFallback={[2]={held={[twin.id]=true}}}
                assert(steps.progress(policy,raw,{},nil,nil,nil,db)[twin.id]==2)
                assert(steps.progress(policy,raw,{[twin.id]=true},nil,nil,nil,db)[strong.id]==2)
            end
            local policy=snapshot(weak,strong).policy
            policy.buildFallback={[2]={held={[strong.id]=true}}}
            assert(steps.progress(policy,raw,{},nil,nil,nil,db)[weak.id]==2)
        """)

    def test_an_exclusive_talent_is_not_counted_as_a_spare(self):
        self.vm.execute("""
            local only=trained('004',mate,'L','頑張り屋','other','rare')
            local donor=trained('006',target,'L','普通','extra','plain')
            for _,pair in ipairs({{only,weak},{weak,only}}) do
                local ctx=snapshot(donor,table.unpack(pair))
                local progress=steps.progress(ctx.policy,raw,{},nil,nil,nil,db)
                assert(progress[only.id]==2 and not progress[weak.id])
                uses(weak,only,body,donor,table.unpack(pair))
                -- Without a third copy of either missing talent, both are held.
                local task,held=run(body,table.unpack(pair))
                assert(task.seedInput==mate and not held[only.id] and not held[weak.id])
            end
        """)

    def test_two_identical_carriers_and_two_tied_bodies_get_distinct_copies(self):
        self.vm.execute("""
            for i=1,2 do
                p.builds[i+2],p.buildCaps[i+2],p.reworkItems[i+2]=p.builds[i],p.buildCaps[i],p.reworkItems[i]
            end
            local second=trained('002',target,'S','普通','a','b','c')
            local slow=trained('005',mate,'L','積極的','other','extra')
            local ready=trained('006',mate,'L','頑張り屋','other','extra')
            for _,pair in ipairs({{slow,strong,weak,ready},{strong,ready,weak,slow},{ready,slow,strong,weak}}) do
                local raw={nativeRoster=true,pairSession='live',saveKey='replay',registered={},
                    monsters={body,second,table.unpack(pair)}}
                local ctx=assert(Search.prepare(raw,p))
                local progress=steps.progress(ctx.policy,raw,{},nil,nil,nil,db)
                assert(progress[weak.id]==2 and progress[slow.id]==4)
                assert(not progress[ready.id] and not progress[strong.id])
                local s={raw=raw,db=db,byId=ctx.byId,buildReport={},
                    input={parentContext=ctx,pulse=function() end}}
                local info={rows={},held={},progress=progress}
                for _,slot in ipairs({1,3}) do
                    local task,held=steps.fallback(s,slot,info,{})
                    assert(task and task.nextPair and (held[ready.id] or held[strong.id]))
                    for id in pairs(held) do assert(not info.held[id]); info.held[id]=true end
                end
                assert(info.held[ready.id] and info.held[strong.id])
            end
        """)

    def test_archived_copy_does_not_make_the_partial_body_expendable(self):
        self.vm.execute("""
            alt.completed=true
            missing(alt,body,strong)
            missing(strong,body,alt)
            p.builds[2]=nil
            uses(strong,alt,alt,body,strong)
        """)

    def test_two_other_slots_need_distinct_copies_of_the_same_species(self):
        self.vm.execute("""
            p.builds[4]=goal(mate,'extra','high','a')
            p.builds[4].focus,p.builds[4].size=3,'L'
            p.buildCaps[4]={key=mate,rank=2,cap=10}
            local other=trained('006',mate,'L','頑張り屋','extra','high')
            for _,pool in ipairs({{body,strong,other,alt},{other,alt,strong,body},
                                  {alt,other,body,strong}}) do
                local task,held=run(table.unpack(pool))
                assert(task.nextPair and held[alt.id] and not held[strong.id] and not held[other.id])
            end
            p.builds[4]=nil
            uses(other,strong,other,body,strong)
        """)

    def test_review_cannot_reassign_a_siblings_parent_or_trainee(self):
        self.vm.execute("""
            local step=require('build_seed_step')
            local policy={buildFallback={[2]={parents={a=true,b=true},held={c=true},
                a='a',b='b',species=mate}}}
            local reviewed={buildSlot=2,a='a',b='b',species=mate,buildFinal=true}
            for _,uid in ipairs({'a','b','c'}) do
                for _,ids in ipairs({{uid,'free'},{'free',uid}}) do
                    local stale={buildSlot=3,a=ids[1],b=ids[2],seedStep=3}
                    assert(step.fallbackConflicts(policy,{stale})[stale.a]==2)
                    assert(step.fallbackConflicts(policy,{stale,reviewed})[stale.a]==2)
                    assert((step.fallbackConflicts(policy,{reviewed,stale})==nil)==(uid=='c'))
                    stale.buildSlot=2
                    assert(not step.fallbackConflicts(policy,{stale}))
                end
            end
            assert(not step.fallbackConflicts(policy,{{a='free',b='new',buildSlot=3}}))
        """)

    def test_rescan_releases_the_copy_when_the_other_goal_is_removed(self):
        self.vm.execute("""
            missing(body,strong)
            p.builds[2]=nil
            uses(strong,alt,strong,body)
        """)


class IdenticalBirthTests(unittest.TestCase):
    def test_second_slot_born_first_keeps_the_first_slot_eligible(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            -- The goldrush replay submits the second of two equivalent
            -- goals first. Neither pair starts with a complete body.
            local p=goldPolicy()
            p.builds[2]={species='D',skills={'a','b','c'},focus=6,size='S'}
            R.setCaps(p,db)
            local x=known(mon('05','P','a','extra'))
            local y=known(mon('06','Q','b','other'))
            local rows,s=scan({nature,matter,x,y},p.builds,p)
            assert(count(rows)==2)
            if rows[1].buildSlot==1 then rows[1],rows[2]=rows[2],rows[1] end
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            for i,row in ipairs(rows) do
                assert(row.buildSlot==3-i and row.buildFinal)
                if i==2 then
                    -- The tie preference must not waive a real roster change.
                    local m=lookup[row.a]
                    m.level=m.level+1
                    assert(not B.recheck(job,raw))
                    m.level=m.level-1
                end
                assert(B.recheck(job,raw))
                local id='child'..i
                assert(B.advance(job,raw,'room',i*2,function() return true,nil,id end))
                local child=known(mon(id,'D',table.unpack(row.skills)),{'P','Q'})
                child.level,child.plus=1,5
                local fresh={child}
                for _,m in ipairs(raw.monsters) do
                    if m.id~=row.a and m.id~=row.b then fresh[#fresh+1]=m end
                end
                raw.monsters=fresh
                assert(B.advance(job,raw,'room',i*2+1))
                assert(job.policy.buildAnchors[id]==row.buildSlot)
            end
            assert(job.state=='done' and job.policy.buildAnchors.child1==2)
        """)
