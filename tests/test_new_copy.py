"""Regular production after a release or a new-copy request, including the actual F9 gates."""
import unittest

import test_bridge_flow
import test_completed_store
import test_completed_view
import test_progressive_rework


class NewCopyTests(unittest.TestCase):
    def test_remove_current_copy_auto_replans_and_does_not_spend(self):
        test_completed_view.CompletedViewTests.room(self).execute("""
            local db=require('catalog').load()
            db.species.p.catalogId,db.species.p.rank='ゴールデンスライム','A'
            db.species.n={catalogId='ピッキー',rank='G',name='N'}
            db.species.q={catalogId='おどるほうせき',rank='G',name='Q'}
            db.species.z={catalogId='ダークドレアム',rank='S',name='Z'}
            first.level,first.plus,first.size,first.personality=100,70,'S','冷静'
            first.parents,first.grandparents={'p','q'},{'p','n','q','z'}
            first.baseStats={10,10,10,10,10,10}
            local prefs=require('synthesis_settings').open()
            local build={species='p',skills={'hp2'},focus=6,size='S'}
            assert(prefs:setBuilds({[3]=build},prefs:read().generation,db))
            archiveWeakBody(prefs)
            local token=assert(first.completionToken)
            ui.dispatch('completed')
            assert(#P.page(ui)==1 and ui.selected==first.id)
            press()
            assert(ui.confirm and ui.confirm.action.id=='completedRemove')
            P.confirm(ui,true)
            retrieve()
            local goals=prefs:read().builds
            assert(goals[3].fresh==token and not goals[1] and not goals[3].rework)
            assert(not first.completed and first.favorite and first.completionRemoved)
            assert(started==0)
        """)

    def loose(self, bridge=False):
        (test_bridge_flow.BridgeFlow if bridge else test_progressive_rework.Progressive).setUp(self)
        self.vm.execute("""
            restart=require("build_rework").restart
            oldToken=body.completionToken
            p.builds[1]=restart(p.builds[1],body,{monsters=roster,saveKey="replay"},db)
            assert(not p.builds[1].rework and p.builds[1].redo[oldToken])
            p.maxPlus=99
            function release()
                body.completed,body.completionToken,body.completionRemoved=nil,nil,true
                body.favorite,body.protected=false,false
            end
        """)

    def test_released_full_skills_can_improve_and_relock_invalidates_preview(self):
        self.loose()
        self.vm.execute("""
            release()
            local rows,s=scan({body,matter},p.builds,p)
            local r=s.buildReport[1]
            assert(r.body==body.id and not r.finished and r.progress.after==87)
            assert(rows[1].buildProgress.after==87 and not rows[1].reworkParent)
            local job=assert(B.prepare(rows,raw,"room",s.policy))
            assert(job.rows[1].intermediate and not job.rows[1].reworkToken)
            assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
            body.completed,body.completionToken,body.completionRemoved=true,oldToken,nil
            assert(not B.recheck(job,raw))
            assert(not B.prepare(rows,raw,"room",s.policy))
            local locked,t=scan({body,matter},p.builds,p)
            assert(#locked==0 and not t.buildReport[1].finished)
        """)

    def test_no_level_or_breed_loop_when_unchanged_or_worse(self):
        self.loose()
        self.vm.execute("""
            release()
            body.baseStats,matter.baseStats=stats(1300),stats(50)
            local rows,s=scan({body,matter},p.builds,p)
            assert(not s.buildReport[1].progress and not s.buildReport[1].finished)
            for _,r in ipairs(rows) do assert(not r.buildFinal) end
            assert(not cond.progress(p,1,body,matter))
        """)

    def test_normal_two_generation_detour_and_return(self):
        self.loose(True)
        self.vm.execute("""
            -- Isolate the detour mechanics on this synthetic species map.
            -- The real Metal Slime profile has its own feasibility tests.
            package.loaded.seed_certificates={}
            assert(p.buildSeedMode=="strict")
            release()
            for rank,name in ipairs({"G","F","E","D","C","B","A","S","X"}) do
                db.species.Z.rank=name
                high.plus=math.min(40,require("synthesis_priorities").cap(rank))
                local r,rows,s=checkScan()
                assert(r.cross and r.cross.uid==spare.id and r.cross.after<r.cross.before,name)
                assert(#rows==1 and rows[1].species=="Z" and not rows[1].buildFinal)
                assert(not rows[1].bridge and not rows[1].reworkParent)
                local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,"room",s.policy))
                assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
                assert(not job.rows[1].reworkToken and not job.policy.bridgeHolds)
            end
            local prefs=require("synthesis_settings").open(root)
            local settings=assert(prefs:setBuilds(p.builds,prefs:read().generation,db))
            local _,out,q=checkScan()
            local trip=assert(B.prepare(assert(Search.subset(q,out)),raw,"room",q.policy))
            assert(trip.rows[1].copyBefore and B.confirm(trip,raw,"room"))
            assert(B.advance(trip,raw,"room",0,function() return true,nil,"next" end))
            local carrier=known(mon("next","Z","a","b","c"),{"Z","D"},{"ジャミ","ゴースト","P","D"})
            carrier.level,carrier.plus,carrier.baseStats=1,85,stats(150)
            carrier.pairIdentity="key-next"
            raw.monsters={carrier,spare}
            assert(B.advance(trip,raw,"room",1,nil))
            assert(B.trainNewborn(trip,raw,{live={next=carrier}},function() error("used items on a donor") end)==raw)
            local keep=require("build_rework").rememberCost
            local previous=carrier.pairIdentity
            carrier.pairIdentity="wrong"
            assert(not keep(raw,trip,prefs,settings,db))
            carrier.pairIdentity=previous
            assert(keep(raw,trip,prefs,settings,db))
            p.builds=prefs:read().builds
            assert(p.builds[1].copyCost==trip.rows[1].copyBefore)
            local ledger=assert(require("completed_store").open(root))
            carrier.level,carrier.baseStats=100,stats(1800)
            assert(ledger:bind(raw))
            local r,rows,s=checkScan({carrier,spare},{"D"})
            assert(rows[1] and rows[1].buildFinal and rows[1].species=="D",r.detail)
            assert(r.progress and r.progress.before==trip.rows[1].copyBefore and r.progress.after<r.progress.before)
            assert(not carrier.completed and not s.policy.bridgeHolds)
            local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,"room",s.policy))
            assert(B.confirm(job,raw,"room") and B.recheck(job,raw))
        """)

    def test_no_detour_using_locked_material_or_without_native_recipe(self):
        self.loose(True)
        self.vm.execute("""
            local r,rows=checkScan()
            assert(not r.cross)
            for _,x in ipairs(rows) do assert(x.a~=body.id and x.b~=body.id) end
            release()
            for _,m in ipairs({body,high,spare}) do
                for _,flag in ipairs({"completed","favorite","party","reserve"}) do
                    p.protectTeam,p.protectFavorite=true,true
                    local was=m[flag]
                    m[flag]=true
                    r,rows=checkScan()
                    assert(not r.cross,flag..m.id)
                    for _,x in ipairs(rows) do assert(x.a~=m.id and x.b~=m.id) end
                    m[flag]=was
                end
            end
            r,rows=checkScan(roster,{"D"})
            assert(not r.cross)
        """)

    def test_archive_release_is_durable_and_does_not_automatically_star_again(self):
        test_completed_store.CompletedStoreTests.setUp(self)
        self.vm.execute("""
            perfect()
            p.maxPlus=99
            assert(ledger:bind(raw) and ledger:add(body))
            local id=body.completionToken
            assert(id==Store.identityToken(raw,body))
            assert(ledger:remove(body))
            assert(F.refresh(raw,p,db,log,assert(Store.open(path))))
            S.bindBuilds(p,raw.monsters,raw)
            assert(body.completionRemoved and not body.completed and not p.buildLocks[body.id])
            assert(S.flags(body,p))
            body.favorite,p.protectFavorite=true,true
            assert(not S.flags(body,p))
            p.protectFavorite=false
            assert(S.flags(body,p))
            assert(ledger:bind(raw) and ledger:add(body))
            assert(body.completed and not body.completionRemoved and not S.flags(body,p))
        """)

    def test_partial_body_exclusion_is_save_scoped_and_never_an_extra_lock(self):
        test_completed_store.CompletedStoreTests.setUp(self)
        self.vm.execute("""
            perfect()
            raw.saveKey="A"
            assert(ledger:bind(raw))
            local b=require("build_rework").restart(goalD,body,raw,db)
            assert(not b.rework and b.fresh and not R.match({b},{body})[1])
            assert(S.flags(body,p))
            body.level=100
            assert(not R.match({b},{body})[1])
            raw.saveKey="B"
            assert(ledger:bind(raw) and R.match({b},{body})[1]==body.id)
        """)
