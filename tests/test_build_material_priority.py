"""A recipe ingredient is still visible to the higher-priority build."""
import unittest

import test_build_fallback
import test_build_mate_followup
import test_seed_carrier


class MaterialPriority(unittest.TestCase):
    def test_losing_a_finisher_to_another_slot_retains_the_trainee(self):
        test_build_fallback.BuildFallbackTests.setUp(self)
        self.vm.execute("""
            local base=offer
            function offer(a,c)
                local k=a<c and a..c or c..a
                if k=='25' then return {'D'} end
                if k=='16' or k=='13' then return {gold} end
                if k=='56' then return {} end
                return base(a,c)
            end
            local d=goal('D','other','plain','c')
            party[5].skills[2].id='plain'
            party[6].kind,party[6].parents=adult,party[2].parents
            party[6].level,party[6].plus=100,66
            party[6].baseStats={400,400,400,400,400,400}
            local birth
            for pass=1,2 do
                local rows,s=scan(party,{b,d},p)
                assert(hit==(pass==2) and s.buildReport[1].progress)
                local sc=s.preparedScope
                for i,r in ipairs(rows) do
                    assert(r.a~='3' and r.b~='3')
                    if r.buildSlot==2 then birth=r end
                    if r.buildSlot==1 then sc.cursor=i end
                end
                assert(birth and birth.a=='2' and birth.b=='5' and birth.species=='D')
                assert(scope.change(sc,'toggle'))
                assert(#sc.rows==1 and sc.rows[1].buildSlot==2)
                review(s,sc.rows,true)
            end
            local child=mon('7','D',table.unpack(birth.skills))
            child.level,child.pairIdentity,child.plus=1,'g7',birth.plus or 1
            child.parents,child.grandparents={adult,'P'},{}
            party={party[1],party[3],party[4],party[6],child}
            local _,s=scan(party,{b,d},p)
            assert(s.buildReport[1].seedTask.uid=='3')
            party[2].level=100
            local after=scan(party,{b,d},p)
            assert(after[1].buildSlot==1 and after[1].seedStep==3)
            assert(after[1].a=='3' and after[1].b=='1')
        """)

    def test_scheduled_material_cannot_reenter_an_ordinary_batch(self):
        test_build_fallback.BuildFallbackTests.setUp(self)
        self.vm.execute("""
            local plainOffer=offer
            function offer(a,b)
                if a=='2' and b=='4' or b=='2' and a=='4' then return {'P'} end
                return {}
            end
            local ordinary,old=scan(party,{},p)
            assert(#ordinary==1)
            review(old,ordinary,true)
            offer=plainOffer
            for pass=1,2 do
                local rows,s=scan(party,{b},p)
                assert(rows[1].buildSlot==1 and hit==(pass==2))
                review(s,rows,true)
                review(s,ordinary,false)
                assert(not Search.firstOnly(s,ordinary[1]))
                local job=assert(B.prepare({rows[1]},raw,'room',s.policy))
                job.rows[1]=ordinary[1]
                assert(not B.confirm(job,raw,'room') and job.state=='stopped')
            end
        """)

    def test_level_gate_claim_rescan_and_stale_review(self):
        test_build_fallback.BuildFallbackTests.setUp(self)
        self.vm.execute("""
            party[2].level=59
            party[3].skills[2].id='low'
            p.thresholds={high=1}
            local ordinary,plain=scan(party,{},p)
            local stale
            for _,r in ipairs(ordinary) do
                if r.a=='3' or r.b=='3' then stale=r end
            end
            assert(stale and plain.claims['3'].trees.low)
            review(plain,{stale},true)
            for _,level in ipairs({59,60,60,85,99,100}) do
                party[3].level=level
                local rows,s=scan(party,{b},p)
                assert((s.claims['3']~=nil)==(level>=60))
                assert(s.policy.thresholds.high==1)
                local pin=assert(s.policy.buildFallback[1])
                assert(pin.held['3'] and not pin.a)
                assert(#rows==1 and rows[1].a=='5')
                assert(not Search.firstOnly(s,stale))
                review(s,{stale},false)
                review(s,rows,true)
            end
            local released,after=scan(party,{},p)
            assert(not after.policy.buildFallback and after.claims['3'])
            review(after,released,true)
        """)

    def test_other_recipe_branch_uses_only_verified_free_materials(self):
        test_build_mate_followup.MateFollowup.setUp(self)
        self.vm.execute("""
            x.skills={{id='low',points=0}}
            local claims={[x.id]={trees={low=true}}}
            expectDonor(stage({claims=claims}))
            noStep({claims=claims,loss=true})
            noStep({claims=claims,blocked={[x.id]=true}})
            noStep({claims=claims,reject=true})
            assert(claims[x.id].trees.low)
        """)

    def test_ordinary_eligibility_does_not_change_the_training_assignment(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute("""
            local claims={[strong.id]={trees={other=true}}}
            for _,min in ipairs({10,50,60,99}) do
                p.minLevel=min
                for _,level in ipairs({min-1,min,99,100}) do
                    strong.level=level
                    local ctx=snapshot(strong)
                    local claimed=level>=min and claims or {}
                    ctx.policy.materialClaims=claimed
                    local s={raw=raw,db=db,claims=claimed,buildReport={},byId=ctx.byId,
                        input={parentContext=ctx,pulse=function() end}}
                    local t,held=steps.fallback(s,1,{rows={},held={}},{})
                    assert(t and held[strong.id] and held[body.id])
                    if level<100 then assert(t.uid==strong.id and t.threshold==100) end
                    assert(ctx.policy.materialClaims==claimed and s.claims==claimed)
                    local _,other=steps.fallback(s,1,{rows={},held={}},{[strong.id]=true})
                    assert(not other or not other[strong.id])
                end
            end
        """)
