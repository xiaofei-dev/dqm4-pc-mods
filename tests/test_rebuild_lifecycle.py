"""Interrupted native rebuild, release after matching the exact live receipt."""
import unittest

from mod_paths import SYNTH_SCRIPTS
import test_auto_rebuild


class Lifecycle(unittest.TestCase):
    def setUp(self):
        test_auto_rebuild.NativeChoice.setUp(self)
        self.vm.execute("""
            J=require('resume_journal')
            R=require('build_rework')
            Store=require('completed_store')
            prefs=require('synthesis_settings').open(root..'prefs')
            -- Reconstruct the old receipt in this fixture only.
            prefs.read=prefs.readLegacy
            local function identity(m)
                local fields={'S','0','6'}
                local function hex(s)
                    return ((s or ""):gsub(".",function(c) return ("%02x"):format(c:byte()) end))
                end
                for i=1,2 do fields[#fields+1]=hex(m.parents[i]) end
                for i=1,4 do fields[#fields+1]=hex(m.grandparents[i]) end
                m.buildIdentity=table.concat(fields,"\\t")
            end
            for _,m in ipairs(list) do identity(m) end
            store=assert(Store.open(root))
            assert(store:bind({monsters=list,saveKey='replay'}))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            local goal=p.builds[1]
            goal.rework,goal.redo=body.completionToken,{[body.completionToken]=true}
            goal.secondary=2
            settings=assert(prefs:setBuilds(p.builds,prefs:readLegacy().generation,db))
            function start(alternative)
                if not alternative then weak.baseStats=body.baseStats end
                local report,s,rows=report()
                assert((report.autoFresh==true)==alternative)
                job=assert(B.prepare(rows,raw,'room',s.policy))
                row=job.rows[1]
                assert(B.confirm(job,raw,'room'))
                journal=J.open(root)
                journal.store=store
                assert(journal:begin(job,raw))
                assert(journal:event(1,'submitting'))
                child=known(mon('abc','D','a','b','c'),{'D','Q'},{'D','P','Q','Z'})
                child.plus,child.level,child.pairIdentity=70,1,'uid-abc'
                child.baseStats={9999,9999,9999,9999,9999,9999}
                child.skills={}
                for i,id in ipairs(row.skills) do child.skills[i]={id=id,points=row.skillPoints[i]} end
                identity(child)
                assert(B.advance(job,raw,'room',0,function()return true,nil,child.id end))
                assert(journal:event(1,'submitted',child.id))
                result={nativeRoster=true,pairSession='live',saveKey='replay',
                        monsters=alternative and {child,body,weak} or {child,fresh,strong},registered=raw.registered}
            end
            function place()
                assert(B.advance(job,result,'room',1,function()error('duplicate') end))
                assert(journal:event(1,'born',child.id,child))
            end
            function restart()
                store=assert(Store.open(root))
                journal=J.open(root)
                journal.store=store
                result.pairSession='restarted'
                assert(store:bind(result))
                return assert(journal:inspect(result,p))
            end
            function repair(proof)
                return R.recover(1,proof,result,p,journal,store,prefs,settings,db)
            end
            function verify(fresh)
                local saved=prefs:readLegacy().builds[1]
                assert(not saved.rework and not saved.reworkBest and saved.secondary==2)
                assert(saved.fresh==(fresh and body.completionToken or nil))
                assert(child.completed and store.records[child.id].choice=='custom')
                assert((store.live[body.id]~=nil)==fresh)
                if fresh then assert(body.completed and body.completionToken~=child.completionToken) end
                assert(not restart().rebuilds[1])
            end
        """)

    def load_training_callback(self):
        main = (SYNTH_SCRIPTS / "main.lua").read_text(encoding="utf-8")
        callback = main[main.index("function completed.train("):main.index("local function search(")]
        self.vm.execute("completed={store=store}\n" + callback)

    def test_intermediate_replacement_preserves_both_bodies_on_rescan(self):
        self.load_training_callback()
        self.vm.execute("""
            -- Both individuals meet the bloodline target, but the replacement
            -- falls short of the reviewed seed budget. Both lack the book.
            body.parents,body.grandparents={'D','Q'},{'D','P','Q','Z'}
            body.personality='普通'
            body.buildIdentity=table.concat({'S','0','0','44','51','44','50','51','5a'},string.char(9))
            assert(store:bind({monsters=list,saveKey='replay'}))
            assert(store:add(body,goalD))
            local original=body.completionToken
            p.builds[1].rework,p.builds[1].redo=original,{[original]=true}
            settings=assert(prefs:setBuilds(p.builds,settings.generation,db))
            settings=assert(prefs:setSeedMode('best',settings.generation))
            start(true)
            child.personality,child.buildIdentity='普通',body.buildIdentity
            child.baseStats={320,320,320,320,320,320}
            place()
            local ok,saved=R.transfer(result,job,store,prefs,settings,db)
            assert(ok,saved)
            roster=require('roster')
            roster.favoriteBuild=function(r,m) assert(r==result and m==child) return true end
            assert(require('build_favorites').newborn(result,job,db,nil,store))
            settings=assert(prefs:readLegacy())
            assert(settings.builds[1].rework==child.completionToken and child.completionToken~=original)
            assert(store:verified(body) and store:verified(child) and child.favorite and body.favorite)
            local used=0
            roster.items=function() return {['冷静']=2} end
            roster.useItem=function() used=used+1 return false,'unexpected' end
            assert(completed.train(result)==result and used==0)
            assert(require('completed_points').keptOriginal(settings.builds,body))
        """)

    def test_verified_auto_replacement_trains_immediately_once_and_keeps_original(self):
        self.load_training_callback()
        self.vm.execute("""
            local original,identity=body.completionToken,body.pairIdentity
            start(true)
            child.personality,child.size='普通','L'
            child.buildIdentity=table.concat({'L','0','0','44','51','44','50','51','5a'},string.char(9))
            place()
            run={job=job}
            tracker={invalidate=function()end}
            reserve=require('goal_reserve').open(root..'reserve')
            local ok,saved=R.transfer(result,job,store,prefs,settings,db)
            assert(ok,saved)
            settings=saved
            assert(not saved.builds[1].rework and saved.builds[1].fresh==original)
            assert(row.reworkFresh==body.id and row.rebuiltToken==child.completionToken)
            roster=require('roster')
            roster.favoriteBuild=function(r,m) assert(r==result and m==child) return true end
            assert(require('build_favorites').newborn(result,job,db,nil,store))
            local bag={S=2,['冷静']=2}
            roster.items=function() return {S=bag.S,['冷静']=bag['冷静']} end
            roster.snapshot=function() return result end
            roster.useItem=function(r,m,key)
                assert(r==result and m==child and m.completionToken~=original and bag[key]==2)
                bag[key]=bag[key]-1
                child={}
                for k,v in pairs(m) do child[k]=v end
                if key=='S' then child.size='S' else child.personality=key end
                child.pairIdentity='changed-'..key
                child.buildIdentity=table.concat({child.size,'0',child.personality=='普通' and '0' or '6',
                    '44','51','44','50','51','5a'},string.char(9))
                result={nativeRoster=true,pairSession='live',saveKey='replay',
                        monsters={child,body,weak},registered=raw.registered}
                return true,'ok'
            end
            -- Both items must be used before a rescan. Leave one of each
            -- available so a duplicate debit could not hide behind zero stock.
            for _=1,2 do
                assert(B.trainNewborn(job,result,store,completed.train)==result)
                assert(bag.S==1 and bag['冷静']==1 and child.size=='S' and child.personality=='冷静')
                assert(job.identities[child.id]==child.pairIdentity and store:verified(child))
            end
            run=nil
            assert(completed.train(result)==result and bag.S==1 and bag['冷静']==1)
            assert(body.completionToken==original and body.pairIdentity==identity and store:verified(body))
            assert(require('completed_points').keptOriginal(settings.builds,body))
        """)

    def test_migrated_fresh_receipt_is_child_only_and_cannot_be_relinked(self):
        self.vm.execute("""
            start(true)
            local proof=assert(restart().rebuilds[1])
            local current=require('synthesis_settings').open(prefs.path)
            local migrated=current:read()
            p.builds=migrated.builds
            local h=restart()
            assert(h.held[child.id] and not h.held[body.id] and not h.held[weak.id])
            assert(not next(h.rebuilds) and not next(h.pairs) and not h.enabled)
            assert(not R.recover(1,proof,result,p,journal,store,current,migrated,db))
            assert(store:verified(body) and not child.completed)
            assert(not current:read().builds[1].rework)
        """)

    def test_interruption_at_submit_preserves_both_newborn_and_original(self):
        self.vm.execute("""
            start(true)
            local h=restart()
            local proof=assert(h.rebuilds[1])
            assert(proof.fresh and not proof.archived and proof.parent==body.id)
            assert(h.held[child.id] and h.held[body.id] and not h.held[weak.id])
            assert(not child.completed and body.completed)
            assert(repair(proof))
            verify(true)
            assert(not repair(proof))
        """)

    def test_interruption_after_verified_placement_retains_exact_proof(self):
        self.vm.execute("""
            start(true)
            place()
            local h=restart()
            local proof=assert(h.rebuilds[1])
            assert(proof.fresh and h.held[child.id] and h.held[body.id])
            result.saveKey='other'
            assert(not restart().rebuilds[1] and not repair(proof))
            result.saveKey='replay'
            child.grandparents[1]='Z'
            assert(not restart().rebuilds[1] and not repair(proof))
            child.grandparents[1]='D'
            local old=body.pairIdentity
            body.pairIdentity=nil
            assert(not restart().rebuilds[1] and not repair(proof))
            body.pairIdentity=old
            assert(repair(proof))
            verify(true)
        """)

    def test_native_birth_with_same_talents_and_wrong_branch_is_not_adopted(self):
        self.vm.execute("""
            start(true)
            child.grandparents[1],child.grandparents[3]='Q','D'
            assert(not B.advance(job,result,'room',1,function()error('duplicate') end))
            assert(not job.lastBornId and not child.completed and body.completed)
            local history=restart()
            assert(not history.rebuilds[1] and #history.pairs==0)
        """)

    def test_reject_reused_child_and_original_generation_before_transfer(self):
        self.vm.execute("""
            start(true)
            place()
            for _,m in ipairs({child,body}) do
                local old=m.pairIdentity
                m.pairIdentity='different'
                assert(not R.transfer(result,job,store,prefs,settings,db))
                assert(not child.completed)
                m.pairIdentity=old
            end
            local saved=assert(prefs:setBuilds({},settings.generation,db))
            assert(not R.transfer(result,job,store,prefs,settings,db))
            assert(not child.completed)
        """)

    def check_failed_settings(self, alternative):
        self.vm.globals().alternative = alternative
        self.vm.execute("""
            start(alternative)
            place()
            local broken=setmetatable({setBuilds=function()return nil,'test failure' end},{__index=prefs})
            assert(not R.transfer(result,job,store,broken,settings,db))
            local stamp=store.generation
            assert(child.completed and prefs:readLegacy().builds[1].rework)
            local proof=assert(restart().rebuilds[1])
            assert(proof.archived and (proof.fresh==true)==alternative)
            assert(repair(proof))
            assert(stamp==store.generation)
            verify(alternative)
        """)

    def test_settings_failure_after_replacement_relinks_without_rewriting_lock(self):
        self.check_failed_settings(True)

    def test_settings_failure_after_direct_cross_relinks_without_rewriting_lock(self):
        self.check_failed_settings(False)

    def test_read_only_session_protects_original_and_child_without_changing_store(self):
        self.vm.execute("""
            start(true)
            local initial=restart()
            local function clone(m)
                local n={}
                for k,v in pairs(m) do n[k]=v end
                return n
            end
            local preview=clone(result)
            preview.monsters={clone(child),clone(body),clone(weak)}
            assert(store:bind(preview,true))
            local checked=assert(journal:inspect(preview,p))
            assert(initial.rebuilds[1] and checked.rebuilds[1])
            assert(checked.held[child.id] and checked.held[body.id])
            assert(store.raw==result and store.live[body.id]==body)
            assert(not journal:begin(job,result))
        """)

    def test_repeated_receipt_checks_reject_one_mismatch_at_a_time(self):
        self.vm.execute("""
            start(true)
            local proof=assert(restart().rebuilds[1])
            local changes={
                {child,'plus',69}, {child,'id','ff'}, {child,'pairIdentity',nil},
                {child.skills[1],'points',999}, {child.skills[1],'id','missing'},
                {child.parents,1,'Q'}, {child.grandparents,3,'P'},
                {body,'pairIdentity',nil}, {body,'plus',33},
                {result,'saveKey','other save'}, {result,'nativeRoster',false},
                {p.builds[1],'secondary',5}, {p.builds[1],'size','L'},
            }
            math.randomseed(335071)
            for _=1,4 do
                for i=#changes,2,-1 do
                    local j=math.random(i)
                    changes[i],changes[j]=changes[j],changes[i]
                end
                for _,change in ipairs(changes) do
                    local target,k,value=table.unpack(change)
                    local old=target[k]
                    target[k]=value
                    assert(not restart().rebuilds[1] and not repair(proof),tostring(k))
                    target[k]=old
                    local report=restart()
                    assert(report.held[body.id] and report.held[child.id] and not child.completed)
                end
            end
            assert(repair(proof))
            verify(true)
        """)
