"""Cross-species archive transfers, persisted goals and interrupted receipts."""
import unittest

import test_rebuild_lifecycle


class BridgeStorageTests(unittest.TestCase):
    def setUp(self):
        test_rebuild_lifecycle.Lifecycle.setUp(self)
        self.vm.execute(r"""
            db.species.Q.rank='S'
            local ranks=require('synthesis_priorities')
            prefsModule=require('synthesis_settings')
            roster=require('build_roster')
            speciesTrip={kind='Q',uid=fresh.id,key='01abcdef23456789',before=142,after=69,rank=8}
            function encodeIdentity(m)
                local fields={'S','0','6'}
                local function hex(s)
                    return ((s or ""):gsub(".",function(c) return ("%02x"):format(c:byte()) end))
                end
                for i=1,2 do fields[#fields+1]=hex(m.parents[i]) end
                for i=1,4 do fields[#fields+1]=hex(m.grandparents[i]) end
                m.buildIdentity=table.concat(fields,"\t")
            end
            fresh.parents={'P','Z'}
            encodeIdentity(fresh)
            function source(list)
                return {nativeRoster=true,pairSession='local',saveKey='replay',monsters=list,
                    registered={D=true,P=true,Q=true,Z=true}}
            end
            function stage(a,b,id,species,rank,trip)
                local g=assert(settings.builds[1])
                p.builds=roster.copy(settings.builds)
                local policy=assert(S.copy(p))
                local parentToken=g.rework
                row={a=a.id,b=b.id,species=species,policy=policy,skills={'a','b','c'},skillPoints={0,0,0},
                     buildSlot=1,buildFinal=not trip,buildRequired={a=true,b=true,c=true},
                     buildTarget=g.species,reworkParent=a.id,bridge=trip}
                job={policy=policy,rows={row},index=1,expected={},identities={},
                     pairSession='local',saveKey='replay'}
                for _,m in ipairs(raw.monsters) do
                    job.expected[m.id],job.identities[m.id]=B.fingerprint(m),m.pairIdentity
                end
                journal=J.open(root)
                journal.store=store
                assert(journal:begin(job,raw))
                local pending=assert(journal:inspect(raw,p))
                assert(not next(pending.pairs) and pending.routeNotice)
                assert(journal:event(1,'submitting'))
                child=known(mon(id,species,'a','b','c'),{a.kind,b.kind},
                    {a.parents[1],a.parents[2],b.parents[1],b.parents[2]})
                child.plus=select(3,ranks.enhancement(a,b,rank))
                child.level,child.pairIdentity=1,'uid-'..id
                child.baseStats={9999,9999,9999,9999,9999,9999}
                encodeIdentity(child)
                result=source({child})
                for _,m in ipairs(raw.monsters) do
                    if m~=a and m~=b then table.insert(result.monsters,m) end
                end
                assert(journal:event(1,'submitted',child.id))
                job.lastBornId,job.index=child.id,2
                job.identities[id],job.expected[id]=child.pairIdentity,B.fingerprint(child)
                row.reworkToken=parentToken
                local state=policy.builds[1]
                state.rework,state.reworkBest,state.reworkChild,state.reworkMiss,state.redo=nil,nil,nil,nil,nil
                R.clearBridge(state)
            end
            function launch()
                raw=source({body,strong,fresh,speciesTrip.via and weak or nil})
                assert(store:bind(raw))
                stage(body,strong,'abc','Q',8,speciesTrip)
            end
            function transfer()
                assert(journal:event(1,'born',child.id,child))
                return R.transfer(result,job,store,prefs,settings,db)
            end
            function checkCarrier()
                prefs=prefsModule.open(root..'prefs')
                -- Reconstruct the old receipt in this fixture only.
                prefs.read=prefs.readLegacy
                settings=assert(prefs:readLegacy())
                p.builds=roster.copy(settings.builds)
                local receipt=restart()
                local b=settings.builds[1]
                assert(not next(receipt.rebuilds))
                assert(b.species=='D' and b.focus==6 and b.secondary==2)
                assert(b.bridgeKind=='Q' and b.bridgeKey==speciesTrip.key and b.bridgeReturn==fresh.id)
                assert(b.reworkChild and b.reworkBest==142 and b.rework==child.completionToken)
                assert(not child.archivedBuild and store:bridgeReceipt(result,child,body.completionToken))
                assert(R.matches(b,child) and not R.matches(b,fresh))
                local finished=S.bindBuilds(p,result.monsters,result)
                assert(not finished[1] and p.buildAnchors[child.id]==1 and p.buildBodies[1]==child)
                assert(not require('build_peak').check(p,1,child).met)
                assert(not R.finished(b,row,child))
            end
            function back()
                local carrier=child
                carrier.level=100
                raw=source(result.monsters)
                assert(store:bind(raw))
                stage(carrier,fresh,'def','D',7)
            end
        """)

    def test_migration_protects_the_verified_carrier_but_releases_both_route_ingredients(self):
        self.vm.execute("""
            speciesTrip.via,speciesTrip.viaKind=weak.id,weak.kind
            launch()
            p.builds=prefsModule.open(prefs.path):read().builds
            assert(not p.builds[1].bridgeKind and not p.builds[1].rework)
            local h=restart()
            assert(not next(h.rebuilds) and not next(h.pairs))
            assert(h.held[child.id] and not h.held[fresh.id] and not h.held[weak.id])
            child.plus=child.plus-1
            assert(not restart().held[child.id])
        """)

    def test_migration_protects_a_return_from_a_consumed_carrier_without_keeping_its_slot(self):
        self.vm.execute("""
            launch()
            assert(transfer())
            checkCarrier()
            back()
            p.builds=prefsModule.open(prefs.path):read().builds
            local h=restart()
            assert(h.held[child.id] and not next(h.rebuilds) and not next(h.pairs))
            assert(not child.completed and not p.builds[1].bridgeKind and not p.builds[1].rework)
        """)

    def test_low_rank_receipt_recovers_an_interrupted_birth_and_checks_the_live_rank(self):
        self.vm.execute("""
            db.species.Q.rank,speciesTrip.rank='G',1
            raw=source({body,strong,fresh})
            assert(store:bind(raw))
            stage(body,strong,'abc','Q',1,speciesTrip)
            local found=assert(restart().rebuilds[1])
            assert(found.bridge.rank==1 and found.bridge.kind=='Q' and child.plus==3)
            db.species.Q.rank='A'
            assert(not repair(found))
            db.species.Q.rank='G'
            assert(repair(found))
            checkCarrier()
        """)

    def test_exact_round_trip_preserves_choice_and_spare_and_does_not_graduate_carrier(self):
        self.vm.execute("""
            launch()
            assert(transfer())
            checkCarrier()
            assert(store:choose(child,'other'))
            checkCarrier()
            back()
            assert(transfer())
            local b=prefs:readLegacy().builds[1]
            assert(not b.rework and not b.redo and not b.bridgeKind and not b.bridgeTried)
            assert(child.archivedBuild.species=='D' and store.records[child.id].choice=='custom')
            assert(R.finished(b,row,child))
        """)

    def test_one_optional_generation_keeps_same_high_parent_line_and_locks_both_mates(self):
        self.vm.execute("""
            weak.kind='D'
            speciesTrip.via,speciesTrip.viaKind=weak.id,weak.kind
            launch()
            local first=restart()
            assert(first.held[weak.id] and first.held[fresh.id] and first.held[child.id])
            first.rebuilds[1].bridge.via='f12'
            assert(not repair(first.rebuilds[1]) and not child.completed)
            first=restart()
            assert(repair(first.rebuilds[1]))
            checkCarrier()
            local b=settings.builds[1]
            assert(b.bridgeVia==weak.id and b.bridgeViaKind==weak.kind and not b.bridgeTried)
            -- Relaxing the policy between crosses allows the verified
            -- repair to come home even if the estimate now costs more.
            p.buildSeedMode='ignore'
            local mid={kind='Q',uid=fresh.id,key='23abcdef23456789',before=142,after=173,rank=8,mateKind=weak.kind}
            local carrier=child
            -- A refreshed F9 pin can choose a better eligible return body.
            local original=fresh
            fresh={}
            for k,v in pairs(original) do fresh[k]=v end
            fresh.id,fresh.pairIdentity='08','uid-08'
            mid.uid=fresh.id
            local candidate={species='Q',a=carrier.id,b=weak.id,bridge=mid}
            assert(R.validBridge(b,candidate))
            mid.after=100000
            assert(not R.validBridge(b,candidate))
            mid.after=173
            mid.kind,candidate.species='P','P'
            assert(not R.validBridge(b,candidate))
            mid.kind,candidate.species='Q','Q'
            candidate.b=fresh.id
            assert(not R.validBridge(b,candidate))
            candidate.b=weak.id
            mid.via,mid.viaKind=strong.id,strong.kind
            assert(not R.validBridge(b,candidate))
            mid.via,mid.viaKind=nil,nil
            raw=source({carrier,weak,fresh,original})
            carrier.level=100
            assert(store:bind(raw))
            stage(carrier,weak,'abd','Q',8,mid)
            local second=restart()
            assert(second.held[fresh.id] and not second.held[weak.id])
            assert(second.rebuilds[1].bridge.after==173)
            assert(second.rebuilds[1].bridge.mateKind==weak.kind and repair(second.rebuilds[1]))
            settings=assert(prefs:readLegacy())
            b=settings.builds[1]
            assert(b.bridgeKind=='Q' and b.bridgeKey==mid.key and b.bridgeTried==speciesTrip.key)
            assert(not b.bridgeVia and not b.bridgeViaKind and b.bridgeReturn==fresh.id and b.bridgeReturn~=speciesTrip.uid)
            assert(not R.validBridge(b,candidate))
            back()
            assert(transfer())
            local home=prefs:readLegacy().builds[1]
            assert(not home.bridgeKind and not home.bridgeTried and not home.bridgeVia and not home.rework)
            assert(child.archivedBuild.species=='D' and store.records[child.id].choice=='custom')
        """)

    def test_nonfinal_return_with_interrupted_prefs_cannot_auto_train(self):
        self.vm.execute("""
            launch()
            assert(transfer())
            checkCarrier()
            back()
            child.baseStats={1,1,1,1,1,1}
            local prior=prefs.setBuilds
            prefs.setBuilds=function()return nil,'full' end
            assert(not transfer())
            prefs.setBuilds=prior
            assert(child.completed and not child.archivedBuild)
            child.favorite,child.unspent=true,99
            local ok,n=require('completed_points').apply(result,store,db,nil,nil,settings.builds)
            assert(ok and n==0)
            local proof=assert(restart().rebuilds[1])
            assert(proof.archived and repair(proof))
            local b=prefs:readLegacy().builds[1]
            assert(b.rework==child.completionToken and b.bridgeTried==speciesTrip.key and not b.bridgeKind)
        """)

    def test_pause_copy_edit_move_and_scan_preserve_only_authorized_links(self):
        self.vm.execute("""
            speciesTrip.via,speciesTrip.viaKind=weak.id,weak.kind
            launch()
            assert(transfer())
            checkCarrier()
            local paused=assert(prefs:setMonsterConsent(false,settings.generation))
            assert(not next(paused.builds) and prefs:readLegacy().pausedBuilds[1].bridgeVia==weak.id)
            settings=assert(prefs:setMonsterConsent(true,paused.generation))
            local view=require('build_view')
            local builds=settings.builds
            local _,copy=view.action({},'buildCopy',1,{},builds,db)
            assert(not copy[2].rework and not copy[2].bridgeKind and not copy[2].bridgeVia)
            local state={}
            assert(view.action(state,'buildEdit',1,{},builds,db))
            assert(not state.draft.rework and not state.draft.bridgeVia and not state.draft.bridgeReturn)
            local _,move=view.action({},'buildSwap',{from=1,slot=3},{},builds,db)
            assert(prefs:setBuilds(move,settings.generation,db))
            local moved=prefs:readLegacy().builds
            assert(not moved[1] and moved[3].bridgeVia==weak.id and R.slot(moved,child)==3)
            p.builds,p.reworkItems=moved,{}
            require('rework_history').scan(prefs,p,result)
            local ledger=assert(io.open(prefs.path..'.rework.tsv','rb'))
            local data=ledger:read('*a')
            assert(ledger:close())
            assert(data:find('bridge-birth',1,true) and data:find('bridge-scan',1,true))
        """)

    def test_restart_before_or_after_archive_publish_needs_exact_receipt(self):
        self.vm.execute("""
            launch()
            local found=assert(restart().rebuilds[1])
            assert(found.bridge.kind=='Q' and found.bridge.rank==8 and not found.archived)
            local before=child.plus
            child.plus=70
            assert(not restart().rebuilds[1])
            child.plus=before
            local prior=prefs.setBuilds
            prefs.setBuilds=function() return nil,'disk full' end
            assert(not repair(found))
            prefs.setBuilds=prior
            assert(not repair(found))
            local restored=assert(restart().rebuilds[1])
            assert(restored.archived and repair(restored))
            checkCarrier()
            back()
            local home=assert(restart().rebuilds[1])
            assert(not home.bridge and repair(home))
            assert(not prefs:readLegacy().builds[1].rework)
        """)

    def test_missed_return_keeps_goal_and_blocks_repeating_same_experiment(self):
        self.vm.execute("""
            launch()
            assert(transfer())
            checkCarrier()
            back()
            child.baseStats={1,1,1,1,1,1}
            row.reworkProgress={before=142,after=0}
            assert(transfer())
            local b=assert(prefs:readLegacy()).builds[1]
            assert(b.rework==child.completionToken and b.reworkChild)
            assert(not b.reworkMiss)
            assert(not b.bridgeKind and not b.bridgeKey and not b.bridgeReturn)
            assert(b.bridgeTried==speciesTrip.key and b.reworkBest<=142)
            assert(not R.validBridge(b,{species='Q',bridge=speciesTrip}))
        """)

    def test_legacy_carrier_cannot_be_substituted_or_promoted_by_migration(self):
        self.vm.execute("""
            launch()
            assert(transfer())
            checkCarrier()
            local b=settings.builds[1]
            local fake=setmetatable({completionToken='1234567890abcdef'},{__index=child})
            assert(not R.matches(b,fake) and not roster.match({b},{fake})[1])
            child.completionUnverified=true
            assert(not R.matches(b,child))
            child.completionUnverified=nil
            local goals=prefsModule.open(prefs.path):read().builds
            assert(goals[1].fresh==child.completionToken and goals[1].redo[child.completionToken])
            assert(not goals[1].rework and not goals[1].bridgeKind and not goals[1].bridgeReturn)
            assert(prefs:setBuilds(goals,settings.generation,db))
            child.favorite,child.unspent=true,99
            local ok,n=require('completed_points').apply(result,store,db,nil,nil,goals)
            assert(ok and n==0 and not child.archivedBuild and child.completed)
        """)

    def test_tampered_or_incomplete_handoffs_stop_before_archiving(self):
        self.vm.execute("""
            launch()
            local function denied()
                assert(not R.transfer(result,job,store,prefs,settings,db))
                assert(not child.completed and not store.rows[child.id])
            end
            speciesTrip.uid=body.id
            denied()
            speciesTrip.uid=fresh.id
            speciesTrip.kind='P'
            denied()
            speciesTrip.kind='Q'
            child.skills[2].id='plain'
            job.expected[child.id]=B.fingerprint(child)
            denied()
            child.skills[2].id='b'
            job.expected[child.id]=B.fingerprint(child)
            speciesTrip.after=speciesTrip.before
            denied()
            speciesTrip.after=69
            assert(transfer())
            checkCarrier()
            local b=settings.builds[1]
            b.bridgeReturn=nil
            assert(not roster.copy({b}))
            assert(not prefs:quota('@settings.roundTrip.1.'..b.rework..'.2.123',1,{},settings.generation))
        """)
