"""Replay historical exact-body receipts through planner, review and birth checks."""
import unittest
import test_build_peak


class ReworkTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            perfect()
            matter.parents={'P','Z'}
            body.favorite,body.completed,body.protected=true,true,true
            body.completionToken='0123456789abcdef'
            -- Pre-migration wire shape, unavailable from the current editor.
            local builds=assert(require('build_roster').copy({goalD}))
            builds[1].rework,builds[1].redo=body.completionToken,{[body.completionToken]=true}
            p=goldPolicy()
            p.builds=builds
            p.protectFavorite=true
            function plan()
                local rows,s=scan({body,matter,extra},p.builds,p)
                assert(count(rows)==1,'expected one verified pair: '..tostring(s.buildReport[1].detail))
                assert(s.policy.buildAnchors[body.id]==1)
                assert(not S.flags(body,s.policy) and not S.flags(body,S.routePolicy(s.policy)))
                assert(S.anchorEligible(body,s.policy))
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(job.rows[1].reworkParent==body.id and job.favorites[1])
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                return job
            end
        """)

    def test_session_changes_block_allocation_submit_and_placement(self):
        self.vm.execute("""
            for _,field in ipairs({'pairSession','saveKey'}) do
                for _,waiting in ipairs({false,true}) do
                    local job=plan()
                    job.pairSession,raw.pairSession='live','live'
                    local submitted=0
                    local function send() submitted=submitted+1; return true end
                    if waiting then assert(B.advance(job,raw,'room',0,send)) end
                    raw[field]='changed'
                    job.rows[1].after={}
                    assert(not B.recheck(job,raw) and not B.acceptAllocation(job,raw))
                    assert(not B.advance(job,raw,'room',1,send))
                    assert(submitted==(waiting and 1 or 0))
                end
            end
        """)

    def test_legacy_exclusion_never_grants_rework_permission(self):
        from tempfile import TemporaryDirectory
        from pathlib import Path
        with TemporaryDirectory() as folder:
            self.vm.globals().root=(Path(folder) / 'slot').as_posix()
            self.vm.execute("""
                local prefs=require('synthesis_settings').open(root)
                p.builds[1].rework=nil
                prefs.read=prefs.readLegacy  -- write the historical exclusion-only shape
                assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
                local restored=prefs:readLegacy()
                local b=restored.builds[1]
                assert(b and not b.rework and not b.redo)
                local current=assert(require('synthesis_settings').open(root):read())
                local goal=current.builds[1]
                assert(goal.fresh==body.completionToken and goal.redo[goal.fresh] and not goal.rework)
                local _,s=scan({body,matter},current.builds,p)
                assert(not S.anchorEligible(body,s.policy))
            """)

    def test_only_reviewed_favorite_gets_native_consent(self):
        self.vm.execute(r"""
            local job=plan()
            local row=job.rows[1]
            local root={GetFullName=function() return 'Fixture' end}
            local wire
            package.loaded.room_view={stageForRoot=function() return 'parents_and_child' end}
            package.loaded.mating_controller=nil
            package.loadlib=function(_,symbol)
                return function(value) wire=value:match('\n(.*)$');return 'submitted' end
            end
            local C=require('mating_controller')
            local ok,msg=C.parents(root,row)
            assert(ok,msg)
            local mask=row.a==body.id and "10" or "01"
            assert(wire:match('^@%d+:100'..mask..'/'),wire)
            assert(row.policy.protectFavorite)
            row.reworkParent=nil
            assert(not C.parents(root,row))
        """)

    def test_exact_slot_with_reread_before_confirm_and_submit(self):
        self.vm.execute("""
            local job=plan()
            assert(job.rows[1].approvedFavoriteA==body.id or job.rows[1].approvedFavoriteB==body.id)
            body.completionToken='fedcba9876543210'
            assert(not B.recheck(job,raw))
            body.completionToken='0123456789abcdef'
            body.completionUnverified=true
            assert(not B.recheck(job,raw))
            body.completionUnverified=nil
            assert(B.recheck(job,raw))
            job.rows[1].buildSlot=2
            assert(not B.recheck(job,raw))
        """)

    def test_unrelated_parent_and_other_save_are_never_used(self):
        self.vm.execute("""
            matter.favorite,matter.protected=true,true
            assert(count(scan({body,matter},p.builds,p))==0)
            matter.favorite,matter.protected=false,false
            body.party=true
            assert(count(scan({body,matter},p.builds,p))==0)
            body.party=false
            body.completionToken='fedcba9876543210'
            local spare=known(mon('06','D','a','b','c'),{'D','Q'})
            spare.plus=70
            assert(count(scan({body,matter,spare},p.builds,p))==0)
            p.builds[1].rework=nil
            body.completionToken='0123456789abcdef'
            local _,s=scan({body,matter},p.builds,p)
            assert(not S.anchorEligible(body,s.policy))
        """)

    def test_verified_birth_inherits_comparison_and_stops_at_full_lineage(self):
        self.replay_birth(True)

    def test_partial_branch_remains_the_same_protected_slot(self):
        self.replay_birth(False)

    def test_rebuilt_favorite_follows_the_child_even_with_a_completed_duplicate(self):
        self.replay_birth(True, True)

    def replay_birth(self, final, duplicate=False):
        from tempfile import TemporaryDirectory
        from pathlib import Path
        with TemporaryDirectory() as folder:
            self.vm.globals().root = (Path(folder) / "slot").as_posix()
            self.vm.globals().final = final
            self.vm.globals().duplicate = duplicate
            self.vm.execute("""
                local archive=require("completed_store")
                local store=assert(archive.open(root))
                local live={monsters={body,matter},saveKey='replay'}
                if duplicate then
                    extra=known(mon('05','D','a','b','c'),{'D','Q'},{'D','Q','P','Z'})
                    extra.plus,extra.protected,extra.favorite=70,true,true
                    table.insert(live.monsters,extra)
                end
                assert(store:bind(live))
                if duplicate then assert(store:add(extra,goalD)) end
                assert(store:add(body,goalD))
                assert(store:choose(body,'custom'))
                local build=p.builds[1]
                build.rework,build.redo=body.completionToken,{[body.completionToken]=true}
                if not final then
                    -- A perfect pedigree with two parents from the same family
                    -- needs to rebuild one branch before the last cross.
                    body.parents={'D','D'}
                    extra=known(mon('05','Q','b','other'))
                    local alt=assert(archive.open(root..'alt'))
                    assert(alt:bind(live))
                    assert(alt:add(body,goalD))
                    assert(alt:choose(body,'custom'))
                    store=alt
                    build.rework,build.redo=body.completionToken,{[body.completionToken]=true}
                end
                local job=plan()
                job.pairSession,raw.pairSession='live','live'
                local prefs=require('synthesis_settings').open(root..'prefs')
                -- Reconstruct the old receipt in this fixture only.
                prefs.read=prefs.readLegacy
                local settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
                local child=known(mon("ab","D","a","b","c"),{"D","Q"},
                    final and {"D","Q","P","Z"} or {"D","D"})
                child.plus=70
                local row=job.rows[1]
                child.skills={}
                for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
                assert(B.advance(job,raw,"room",0,function() return true,nil,"ab" end))
                local result={nativeRoster=true,pairSession='live',saveKey='replay',monsters={child}}
                if duplicate then
                    table.insert(result.monsters,extra)
                elseif extra then
                    assert(row.a==extra.id or row.b==extra.id)
                    table.insert(result.monsters,matter)
                end
                assert(B.advance(job,result,"room",1,function() error("unexpected second submit") end))
                assert(job.state=="done" and row.reworkToken==body.completionToken)
                local r=require("build_rework")
                local ok,saved=r.transfer(result,job,store,prefs,settings,db)
                assert(ok,saved)
                local bound=prefs:readLegacy()
                assert(child.completed and child.completionToken~=body.completionToken)
                assert(store.records[child.id].choice=="custom")
                assert(not S.flags(child,job.policy))
                if final then
                    assert(not bound.builds[1].rework and not bound.builds[1].redo)
                    if not duplicate then assert(job.policy.buildLocks[child.id]==1) end
                else
                    assert(bound.builds[1].rework==child.completionToken)
                    assert(r.slot(bound.builds,child)==1 and job.policy.buildAnchors[child.id]==1)
                end
                local called=0
                require('roster').favoriteBuild=function(snapshot,target)
                    assert(target==child and snapshot==result)
                    called=called+1
                    return true
                end
                assert(require('build_favorites').newborn(result,job,db,nil,store))
                assert(child.favorite and called==1 and job.expected[child.id]==B.fingerprint(child))
                assert(not r.transfer(result,job,store,prefs,saved,db))
            """)
