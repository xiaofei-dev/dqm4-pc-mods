"""F6 releases abandoned plans without revoking live protection or F9 proof."""
import unittest

import test_auto_rebuild
import test_monster_builds
import test_ranch_partner_switch


class LiveReserveRefresh(unittest.TestCase):
    def test_new_build_keeps_a_needed_donor_until_body_and_innate_cover_every_skill(self):
        test_ranch_partner_switch.RanchPartnerSwitch.setUp(self)
        test_ranch_partner_switch.RanchPartnerSwitch.metal_slime(self)
        self.vm.execute("""
            body.completionToken,body.completed,body.protected,body.favorite=nil,nil,false,false
            body.level,body.skills[3]=100,nil
            local g=p.builds[1]
            -- This synthetic graph isolates donor claims before any catalogue bound.
            package.loaded.seed_certificates={}
            g.rework,g.redo,g.fresh=nil,nil,nil
            local original=offer
            function offer(x,y)
                if x~=body.id and y~=body.id then return {'P'} end
                return original(x,y)
            end
            assert(db.species.D.innate=='c' and weak.skills[1].id=='b')
            body.skills[2].id='extra'
            local pending,rows=trial({body,weak,wrong})
            assert(pending.condition.blocked and pending.held[weak.id] and #rows==0)
            body.skills[2].id='b'
            for _,list in ipairs({{body,weak,wrong},{weak,body,wrong}}) do
                local active,nextRows=trial(list)
                assert(active.condition.blocked and active.held[body.id] and not active.held[weak.id])
                assert(#nextRows==1 and not nextRows[1].buildSlot)
            end
        """)

    def test_blocked_comparison_does_not_hold_an_ordinary_parent(self):
        test_ranch_partner_switch.RanchPartnerSwitch.setUp(self)
        test_ranch_partner_switch.RanchPartnerSwitch.metal_slime(self)
        self.vm.execute("""
            local original=offer
            function offer(x,y)
                if x~=body.id and y~=body.id then return {'P'} end
                return original(x,y)
            end
            for pass=1,2 do
                local r,rows,s=trial({body,weak,wrong})
                assert(hit==(pass==2) and r.condition.blocked and r.condition.cost>0)
                assert(r.condition.a==weak.id or r.condition.b==weak.id)
                assert(not r.held[weak.id] and s.policy.buildAnchors[body.id]==1)
                assert(#rows==1 and not rows[1].buildSlot and rows[1].species=='P')
                assert(rows[1].a==weak.id or rows[1].b==weak.id)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
            local train=trial({body,weak,wrong,strong})
            assert(not hit and train.held[strong.id] and train.training[body.id])
            assert(not train.held[weak.id] and body.completed)
        """)

    def test_fresh_search_and_field_drop_offers_but_review_keeps_them(self):
        test_auto_rebuild.NativeChoice.setUp(self)
        self.vm.execute("""
            local r,s,rows=report()
            local old=s.policy
            local original=body.completionToken
            assert(r.autoFresh and old.autoFresh[1] and old.buildAnchors[body.id]==1)
            local filtered=assert(Search.prepare(raw,old))
            assert(not filtered.policy.autoFresh and filtered.policy.buildAnchors[body.id]==1)
            assert(old.autoFresh[1] and body.completed and body.completionToken==original)
            local job=assert(B.prepare(rows,raw,'room',old))
            assert(job.policy.autoFresh[1] and B.confirm(job,raw,'room') and B.recheck(job,raw))
            local edited=assert(require("parent_policy").copy(old))
            edited.builds={}
            edited.blockedParents={[fresh.id]=true,[weak.id]=true}
            local rescan=assert(Search.prepare(raw,edited))
            local field=require("scout_tasks").forecast(raw,db,edited,edited.blockedParents)
            for _,p in ipairs({rescan.policy,field.policy}) do
                assert(not p.autoFresh and not p.buildAnchors and not p.buildBodies)
                assert(p.blockedParents[fresh.id] and p.blockedParents[weak.id])
            end
            assert(field.wantedRoute.blocked[body.id] and field.wantedRoute.blocked[fresh.id])
            for _,m in ipairs(rescan.eligible) do assert(m.id~=body.id) end
        """)

    def test_fulfilled_skill_releases_its_source_without_erasing_the_floor(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            local low,high=mon('3','Z','low'),mon('4','Z','high')
            local p={thresholds={high=1}}
            cache={}
            for pass=1,4 do
                local stock=pass<3 and {low,a} or {low,high,a}
                local _,s=scan(stock,{},p)
                assert(hit==(pass%2==0) and s.policy.thresholds.high==1)
                assert((s.policy.materialClaims[low.id]~=nil)==(pass<3))
                local clean=assert(Search.prepare(raw,s.policy))
                assert(not clean.policy.materialClaims and clean.policy.thresholds.high==1)
                p=s.policy
            end
        """)

    def test_ready_dex_rebuilds_aggregate_holds_even_without_paused_goals(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.vm.execute("""
            local c=mon('3','Z','plain')
            local route={rows={{a=b.id,b=c.id}},held={[a.id]=true,[b.id]=true,orphan=true,gone=true},
                goals={D={ready=1,held={[a.id]='P',[b.id]='Q',gone='Q'}}},
                taskSlots={orphan='Q'},treeLocksByUid={orphan=true}}
            local p={treeLocks={D=true}}
            local scan={db=db,input={parentContext={policy=p}},raw={monsters={a,b,c}},wantedRoute=route}
            require("route_reservations").commit(scan)
            assert(route.held[a.id] and not route.held[b.id] and not route.held.orphan and not route.held.gone)
            assert(p.treeLocks.D and not route.treeLocksByUid and not route.taskSlots)
        """)
