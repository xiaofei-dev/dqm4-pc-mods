"""Verify outgoing and returning rebuilds at the review and native request boundaries."""
import unittest

import test_ranch_partner_switch


class BridgeGateTests(unittest.TestCase):
    def setUp(self):
        test_ranch_partner_switch.RanchPartnerSwitch.setUp(self)
        test_ranch_partner_switch.RanchPartnerSwitch.metal_slime(self)
        self.vm.execute(r"""
            db.species.H={name="H",rank="S",innate='plain',catalogId='ブオーン'}
            db=setmetatable({}, {__index=db})
            body.level,body.baseStats=100,stats(200)
            donor=known(mon('af','H','plain','other'),{'P','Z'},{'P','Z','Q','D'})
            spare=known(mon('7a','D','a','c'),{'P','ゴースト'},{'P','Z','D','Q'})
            donor.level,donor.plus,donor.baseStats=100,85,stats(850)
            spare.level,spare.plus,spare.baseStats=100,10,stats(1200)
            R.setCaps(p,db)
            p.protectFavorite,p.protectTeam=true,true
            p.reworkItems={}
            raw={monsters={body,donor,spare},registered={},saveKey='sample',nativeRoster=true,pairSession='round'}
            for _,v in ipairs(raw.monsters) do v.pairIdentity='generation-'..v.id end
            local q=assert(S.copy(p))
            S.bindBuilds(q,raw.monsters,raw)
            p=q
            engine=require('build_bridge')
            plan,err=engine.evaluate(p,1,body,donor,spare,db)
            assert(plan,err and err.reason)
            assert(plan.ready and plan.score==7 and plan.secondary==9 and plan.plus==85)
            out={buildSlot=1,a=body.id,b=donor.id,species='H',buildTarget='D',buildFinal=false,bridge=plan,
                buildRequired={a=true,b=true,c=true},skills={'a','b','c'},skillPoints={0,0,0}}
            function pin()
                return assert(S.pinBridge(p,1,body,donor,body,spare,plan,db,raw.pairSession))
            end
            function review()
                return assert(B.prepare({out},raw,'room',p))
            end
            function live()
                local job=review()
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                return job
            end
            function returning()
                local goal=p.builds[1]
                goal.bridgeKind,goal.bridgeKey,goal.bridgeReturn=plan.kind,plan.key,spare.id
                goal.reworkBest,goal.reworkChild=plan.before,true
                goal.rework='f0f0f0f0f0f0f0f0'
                goal.redo={[goal.rework]=true}
                carrier=known(mon('bf','H','a','b','c'),{'D','H'},{'P','D','P','Z'})
                carrier.level,carrier.plus,carrier.baseStats=100,85,stats(850)
                carrier.completed,carrier.protected,carrier.favorite=true,true,true
                carrier.completionToken,carrier.pairIdentity=goal.rework,'generation-bf'
                raw.monsters={spare,carrier}
                S.bindBuilds(p,raw.monsters,raw)
                local back,e=engine.returnPlan(p,1,carrier,spare,db)
                assert(back and back.ready,e and e.reason)
                local r={buildSlot=1,a=spare.id,b=carrier.id,species='D',buildTarget='D',buildFinal=true,
                    buildRequired={a=true,b=true,c=true},skills={'c','a','b'},skillPoints={0,0,0}}
                return back,r
            end
        """)

    def test_verified_departure_keeps_skills_holds_spare_and_uses_high_rank(self):
        self.vm.execute(r"""
            assert(not B.prepare({out},raw,'room',p))
            pin()
            assert(not S.flags(spare,p) and not S.flags(spare,S.routePolicy(p)))
            local job=live()
            local row=job.rows[1]
            assert(row.intermediate and row.bridge.rank==8 and row.bridge~=out.bridge)
            assert(row.reworkParent==body.id and row.approvedFavoriteA==body.id)
            assert(not row.approvedFavoriteB and row.policy.protectFavorite)
            assert(row.bridge.after==plan.after and not row.buildFinal)
            local wire
            local root={GetFullName=function() return 'Fixture' end}
            package.loaded.room_view={stageForRoot=function() return 'parents_and_child' end}
            package.loaded.mating_controller=nil
            package.loadlib=function(_,symbol)
                return function(value) wire=value:match('\n(.*)$');return 'submitted' end
            end
            local controller=require('mating_controller')
            assert(controller.parents(root,row))
            assert(wire:match('^@99:10010/') and not wire:find('!',1,true))
            row.bridge.uid=donor.id
            assert(not controller.parents(root,row))
            row.bridge.uid=spare.id
            assert(B.advance(job,raw,'room',0,function(r) return true,nil,'bc' end))
            local child=known(mon('bc','H','a','b','c'),{'H','D'},{'P','Z','P','D'})
            child.level,child.plus,child.pairIdentity=1,85,'generation-bc'
            raw.monsters={child,spare}
            assert(B.advance(job,raw,'room',1,nil))
            assert(job.state=='done' and job.lastBornId==child.id)
            assert(row.reworkToken==body.completionToken)
            child.completed=true
            assert(B.trainNewborn(job,raw,{live={bc=child}},function() error('premature adjustment') end)==raw)
        """)

    def test_real_review_receipt_and_archive_transfer_round_trip(self):
        self.vm.execute(r"""
            local rework=require('build_rework')
            local store=assert(require('completed_store').open(root))
            local prefs=require('synthesis_settings').open(root..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            local journal=require('resume_journal').open(root)
            journal.store=store
            local function identity(m)
                local fields={'S','0','6'}
                for _,generation in ipairs({m.parents,m.grandparents}) do
                    for _,name in ipairs(generation) do
                        fields[#fields+1]=(name:gsub('.',function(c) return ('%02x'):format(c:byte()) end))
                    end
                end
                m.buildIdentity=table.concat(fields,'\t')
            end
            for _,m in ipairs(raw.monsters) do identity(m) end
            assert(store:bind(raw))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            local goal=p.builds[1]
            goal.rework,goal.redo=body.completionToken,{[body.completionToken]=true}
            local settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            local function place(child,remaining)
                child.level,child.pairIdentity=1,'generation-'..child.id
                identity(child)
                local job=live()
                assert(journal:begin(job,raw))
                assert(journal:event(1,'submitting'))
                assert(B.advance(job,raw,'room',0,function() return true,nil,child.id end))
                assert(journal:event(1,'submitted',child.id))
                raw.monsters={child,remaining}
                assert(B.advance(job,raw,'room',1,nil))
                assert(journal:event(1,'born',child.id,child))
                local ok,saved=rework.transfer(raw,job,store,prefs,settings,db)
                assert(ok,saved)
                settings,p=saved,job.policy
                assert(child.completed)
                return saved.builds[1]
            end
            S.bindBuilds(p,raw.monsters,raw)
            pin()
            local carrier=known(mon('bc','H','a','b','c'),{'H','D'},{'P','Z','P','D'})
            carrier.plus,carrier.baseStats=85,stats(850)
            local away=place(carrier,spare)
            assert(away.bridgeKind=='H' and away.bridgeReturn==spare.id and away.rework==carrier.completionToken)
            assert(p.bridgeHolds[spare.id]==1 and not carrier.archivedBuild)
            carrier.level=100
            S.bindBuilds(p,raw.monsters,raw)
            local back=assert(engine.returnPlan(p,1,carrier,spare,db))
            assert(S.pinBridge(p,1,carrier,spare,carrier,spare,back,db,raw.pairSession))
            out.a,out.b,out.species,out.buildFinal,out.bridge=carrier.id,spare.id,'D',true,nil
            local target=known(mon('bd','D','a','b','c'),{'H','D'},{'H','D','P','ゴースト'})
            target.plus,target.baseStats,target.personality=10,stats(9999),'情熱家'
            local final=place(target)
            assert(not final.bridgeKind and not p.bridgeHolds and not final.rework)
            assert(target.archivedBuild and store.records[target.id].choice=='custom')
        """)

    def test_stale_ranch_held_spare_and_unreviewed_departures_cannot_start(self):
        self.vm.execute(r"""
            pin()
            local function invalid(row) assert(not B.prepare({row or out},raw,'room',p)) end
            for _,change in ipairs({
                {spare,'party',true}, {spare,'favorite',true}, {spare,'completed',true},
                {spare,'pairIdentity','different'}, {spare,'parents',{'P','P'}},
                {spare,'baseStats',stats(1)}, {donor,'level',1}, {donor,'plus',100},
                {body,'completionToken','abcdefabcdefabcd'}, {body,'party',true},
                {raw,'nativeRoster',false}, {raw,'pairSession','new'},
                {out,'buildFinal',true}, {out,'buildRequired',{a=true,b=true}},
                {out,'skills',{'a','b','other'}}, {out,'bridge',false},
                {p,'blockedParents',{[spare.id]=true}},
            }) do
                local t,key,v=table.unpack(change)
                local old=t[key]
                t[key]=v
                invalid()
                t[key]=old
            end
            local extra=known(mon('bf','D','a','b'))
            extra.pairIdentity,extra.level='other',100
            raw.monsters[4]=extra
            local r={a=spare.id,b=extra.id,species='D',skills={'a','b'},skillPoints={0,0}}
            assert(not B.prepare({out,r},raw,'room',p) and not B.prepare({r,out},raw,'room',p))
            assert(B.prepare({out},raw,'room',p))
            S.clearBridge(p,1)
            assert(S.flags(spare,p))
            invalid()
        """)

    def test_changed_progress_or_missing_spare_stops_before_submit(self):
        self.vm.execute(r"""
            pin()
            local job=review()
            local prior=spare.baseStats
            spare.baseStats=stats(20)
            assert(not B.confirm(job,raw,'room'))
            spare.baseStats=prior
            for _,change in ipairs({
                function(j) j.rows[1].bridge.key='swapped' end,
                function(j) j.rows[1].bridge.after=0 end,
                function(j) j.rows[1].bridge.rank=3 end,
                function(j) j.rows[1].bridge=nil end,
                function(j) j.policy.bridgeOffers[1].spare='wrong-generation' end,
                function(j) j.policy.bridgeOffers[1]=nil end,
                function(j) j.policy.builds[1].reworkBest=1 end,
                function(j) j.policy.builds[1].bridgeTried=plan.key end,
                function(j) j.policy.blockedParents={[spare.id]=true} end,
                function(j) raw.monsters[3]=nil end,
            }) do
                local j=live()
                change(j)
                assert(not B.recheck(j,raw))
                local sent=false
                assert(not B.advance(j,raw,'room',1,function() sent=true end))
                assert(not sent)
            end
        """)

    def test_return_holds_one_partner_and_verifies_exact_child_kind(self):
        self.vm.execute(r"""
            local back,r=returning()
            assert(p.bridgeHolds[spare.id]==1 and S.anchorEligible(carrier,p))
            assert(not S.flags(spare,p) and not S.flags(spare,S.routePolicy(p)))
            assert(S.pair(carrier,spare,setmetatable({buildAnchor=carrier.id,buildUse=true,bridgeSlot=1},{__index=p}),{}))
            assert(not B.prepare({r},raw,'room',p))
            assert(S.pinBridge(p,1,spare,carrier,carrier,spare,back,db,raw.pairSession))
            local job=assert(B.prepare({r},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            local entry=job.rows[1]
            assert(entry.reworkParent==carrier.id and entry.approvedFavoriteB==carrier.id)
            assert(not entry.bridge and entry.buildFinal and entry.intermediate and entry.reworkProgress.after==back.after)
            local old=carrier.baseStats
            carrier.baseStats=stats(10)
            assert(not B.recheck(job,raw))
            carrier.baseStats=old
            assert(B.advance(job,raw,'room',0,function() return true,nil,'ac' end))
            local child=known(mon('ac','D','c','a','b'),{'D','H'},{'P','ゴースト','D','H'})
            child.level,child.plus,child.pairIdentity=1,10,'generation-ac'
            raw.monsters={child}
            assert(B.advance(job,raw,'room',1,nil))
            assert(job.state=='done' and job.lastBornId==child.id)
            assert(entry.reworkToken==carrier.completionToken and not p.builds[1].fresh)
        """)

    def test_unrelated_spare_stays_usable_and_rescan_can_substitute_after_loss(self):
        self.vm.execute(r"""
            local back,r=returning()
            local replacement={}
            for k,v in pairs(spare) do replacement[k]=v end
            replacement.id,replacement.pairIdentity='35','new-spare'
            raw.monsters={carrier,replacement}
            S.bindBuilds(p,raw.monsters,raw)
            assert(S.flags(replacement,p))
            r.a=replacement.id
            assert(not B.prepare({r},raw,'room',p))
            local new=assert(engine.returnPlan(p,1,carrier,replacement,db))
            assert(S.pinBridge(p,1,replacement,carrier,carrier,replacement,new,db,raw.pairSession))
            assert(p.bridgeHolds[replacement.id]==1 and p.bridgeHolds[spare.id]==1)
            local job=assert(B.prepare({r},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            replacement.pairIdentity='another'
            assert(not B.recheck(job,raw))
        """)

    def test_missing_carrier_preserves_saved_partner_claims_through_review(self):
        self.vm.execute(r"""
            local parked={}
            for k,v in pairs(p.builds[1]) do parked[k]=v end
            parked.rework='abcdefabcdefabcd'
            parked.redo={[parked.rework]=true}
            parked.reworkBest,parked.reworkChild=plan.before,true
            parked.bridgeKey,parked.bridgeKind,parked.bridgeReturn=plan.key,'H',spare.id
            pin()
            p.builds[2]=parked
            R.setCaps(p,db)
            assert(S.otherBridgeHold(p,1,spare.id))
            assert(not S.bridgePin(p,out) and not B.prepare({out},raw,'room',p))
            S.clearBridge(p,1)
            S.bindBuilds(p,raw.monsters,raw)
            assert(p.bridgeHolds[spare.id]==2 and not S.flags(spare,p))
            assert(not S.pinBridge(p,1,body,donor,body,spare,plan,db,raw.pairSession))
            parked.bridgeReturn,parked.bridgeVia,parked.bridgeViaKind='44',spare.id,spare.kind
            assert(S.otherBridgeHold(p,1,spare.id) and not S.otherBridgeHold(p,2,spare.id))
            assert(not S.pinBridge(p,1,body,donor,body,spare,plan,db,raw.pairSession))
        """)

    def test_slots_cannot_share_the_same_spare_even_across_two_births(self):
        self.vm.execute(r"""
            local function copy(t,id)
                local x={}
                for k,v in pairs(t) do x[k]=v end
                if id then x.id,x.pairIdentity=id,'v-'..id end
                return x
            end
            local newbody,high,back=copy(body,'fc'),copy(donor,'fd'),copy(spare,'fe')
            newbody.completionToken='0123012301230123'
            local goal=copy(p.builds[1])
            goal.rework,goal.redo=newbody.completionToken,{[newbody.completionToken]=true}
            p.builds[2]=goal
            raw.monsters={body,spare,high,newbody,back,donor}
            R.setCaps(p,db)
            S.bindBuilds(p,raw.monsters,raw)
            pin()
            local other=assert(engine.evaluate(p,2,newbody,high,spare,db))
            assert(not S.pinBridge(p,2,newbody,high,newbody,spare,other,db,raw.pairSession))
            other=assert(engine.evaluate(p,2,newbody,high,back,db))
            assert(S.pinBridge(p,2,newbody,high,newbody,back,other,db,raw.pairSession))
            local out2=copy(out)
            out2.buildSlot,out2.a,out2.b,out2.bridge=2,newbody.id,high.id,other
            local job=assert(B.prepare({out,out2},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            assert(B.advance(job,raw,'room',0,function(r) return true,nil,'bc' end))
            local child=known(mon('bc','H','a','b','c'),{'H','D'},{'P','Z','P','D'})
            child.level,child.plus,child.pairIdentity=1,85,'generation-bc'
            raw.monsters={child,spare,high,newbody,back}
            assert(B.advance(job,raw,'room',1,nil))
            assert(job.index==2 and job.state=='ready')
            assert(job.policy.bridgeHolds[back.id]==2)
            assert(B.recheck(job,raw))
            back.favorite=true
            assert(not B.recheck(job,raw))
        """)

    def test_species_change_cannot_use_the_retained_parent_plus_exception(self):
        self.vm.execute(r"""
            local back,r=returning()
            assert(S.pinBridge(p,1,spare,carrier,carrier,spare,back,db,raw.pairSession))
            local job=assert(B.prepare({r},raw,'room',p))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            job.policy.maxPlus=84
            assert(not B.recheck(job,raw))
            p.maxPlus=84
            assert(not B.prepare({r},raw,'room',p))
        """)

    def test_four_individuals_remain_distinct_through_the_extra_generation(self):
        self.vm.execute(r"""
            db.species.U={name='U',catalogId='ゴースト',rank='G',innate='plain'}
            db=setmetatable({}, {__index=db})
            R.setCaps(p,db)
            via=known(mon('fb','U','b','extra'),{'P','Z'},{'P','Z','D','Q'})
            via.plus,via.level,via.baseStats,via.pairIdentity=3,100,stats(1300),'v-fb'
            raw.monsters[#raw.monsters+1]=via
            spare.parents={'D','P'}
            assert(not engine.evaluate(p,1,body,donor,spare,db))
            plan,err=engine.evaluate(p,1,body,donor,spare,db,via)
            assert(plan,err and err.reason)
            assert(plan.ready and plan.via==via.id)
            out.bridge=plan
            local function pinExtra()
                return S.pinBridge(p,1,body,donor,body,spare,plan,db,raw.pairSession,via)
            end
            assert(not S.pinBridge(p,1,body,donor,body,spare,plan,db,raw.pairSession))
            assert(pinExtra())
            assert(pinExtra()) -- Rechecking our own offer keeps both holds.
            assert(not S.flags(via,p) and not S.flags(spare,p))
            local job=live()
            assert(job.rows[1].bridge.via==via.id)
            via.favorite=true
            assert(not B.recheck(job,raw))
            via.favorite=false
            local id=via.pairIdentity
            via.pairIdentity='substitute'
            assert(not B.prepare({out},raw,'room',p))
            via.pairIdentity=id
            assert(B.recheck(job,raw))
            local goal=p.builds[1]
            goal.bridgeKind,goal.bridgeKey,goal.bridgeReturn=plan.kind,plan.key,plan.uid
            goal.bridgeVia,goal.bridgeViaKind=via.id,via.kind
            goal.reworkBest,goal.reworkChild=plan.before,true
            goal.rework='f0f0f0f0f0f0f0f0'
            goal.redo={[goal.rework]=true}
            carrier=known(mon('bf','H','a','b','c'),{'D','H'},{'P','D','P','Z'})
            carrier.level,carrier.plus,carrier.baseStats=100,85,stats(850)
            carrier.completed,carrier.protected,carrier.favorite=true,true,true
            carrier.completionToken,carrier.pairIdentity=goal.rework,'generation-bf'
            raw.monsters={spare,carrier,via}
            p.bridgeOffers=nil
            S.bindBuilds(p,raw.monsters,raw)
            local second,why=engine.viaPlan(p,1,carrier,via,spare,db)
            assert(second and second.ready,why and why.reason)
            assert(not second.via and second.mateKind==via.kind and second.key~=plan.key)
            out.a,out.b,out.bridge=carrier.id,via.id,second
            assert(S.pinBridge(p,1,carrier,via,carrier,spare,second,db,raw.pairSession))
            local j=live()
            assert(j.rows[1].bridge.mateKind==via.kind)
            j.rows[1].bridge.mateKind='Q'
            assert(not B.recheck(j,raw))
            spare.completionToken,spare.completed='ab',true
            assert(not B.prepare({out},raw,'room',p))
            spare.completed,spare.completionToken=false,nil
            -- Only a new review may change the return partner. The
            -- intermediate's mate remains bound to its saved UID.
            local replacement={}
            for k,v in pairs(spare) do replacement[k]=v end
            replacement.id,replacement.pairIdentity='bc','new-return'
            raw.monsters={carrier,via,replacement}
            local updated=assert(engine.viaPlan(p,1,carrier,via,replacement,db))
            out.bridge=updated
            assert(not B.prepare({out},raw,'room',p))
            assert(S.pinBridge(p,1,carrier,via,carrier,replacement,updated,db,raw.pairSession))
            assert(p.bridgeHolds[replacement.id]==1 and p.bridgeHolds[spare.id]==1 and p.bridgeHolds[via.id]==1)
            local refreshed=live()
            assert(refreshed.rows[1].bridge.uid==replacement.id)
            via.pairIdentity='stale'
            assert(not B.recheck(refreshed,raw))
            second,spare,goal.bridgeReturn=updated,replacement,replacement.id
            goal.bridgeKey,goal.bridgeTried=second.key,goal.bridgeKey
            goal.bridgeVia,goal.bridgeViaKind=nil,nil
            goal.rework='0000ff0000ff0000'
            goal.redo={[goal.rework]=true}
            carrier.parents,carrier.grandparents={'H','U'},{'D','H','P','Z'}
            carrier.id,carrier.pairIdentity,carrier.completionToken='ae','generation-ae',goal.rework
            raw.monsters={carrier,spare}
            p.bridgeOffers=nil
            S.bindBuilds(p,raw.monsters,raw)
            local last=assert(engine.returnPlan(p,1,carrier,spare,db))
            assert(last.ready and last.score==7 and last.secondary==9)
            assert(S.pinBridge(p,1,carrier,spare,carrier,spare,last,db,raw.pairSession))
            out.a,out.b,out.species,out.buildFinal,out.bridge=carrier.id,spare.id,'D',true,nil
            local job3=live()
            assert(job3.rows[1].buildFinal and job3.rows[1].species=='D')
            carrier.grandparents={}
            assert(not B.recheck(job3,raw))
        """)
