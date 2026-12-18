"""Competing same-species rebuilds through F6, F9 and verified adoption."""
import unittest

import test_bridge_flow
import test_rebuild_lifecycle


class NewRebuildOption(unittest.TestCase):
    def setUp(self):
        test_rebuild_lifecycle.Lifecycle.setUp(self)
        self.vm.execute("""
            -- Both offers meet the talent, dual lineage and enhancement goals.
            -- The archive needs 71 seeds. Keeping it as a parent costs 25,
            -- while a separate birth from two free donors costs 9.
            body.grandparents={'D','P','Q','Z'}
            body.buildIdentity=table.concat({'S','0','6','44','50','44','50','51','5a'},string.char(9))
            body.baseStats={9999,9999,9999,9999,9999,1150}
            -- The two lineages grant 56 and 55 Wisdom at birth. Keep
            -- the same 25 vs 9 seed comparison after those bonuses.
            weak.baseStats[6]=76
            fresh.baseStats={9999,9999,9999,9999,9999,1057}
            strong.baseStats={9999,9999,9999,9999,9999,370}
            assert(store:bind({monsters=list,saveKey='replay'}))
            assert(store:add(body,goalD))
            assert(store:choose(body,'custom'))
            original=body.completionToken
            goal=p.builds[1]
            goal.rework,goal.redo=original,{[original]=true}
            settings=assert(prefs:setBuilds(p.builds,settings.generation,db))
            settings=assert(prefs:setSeedMode('best',settings.generation))
            assert(R.lineageFits(p,1,body,weak) and R.lineageFits(p,1,fresh,strong))
            assert(I.project(goal,body,weak,p,1).rows[6].bonus==56)
            assert(I.project(goal,fresh,strong,p,1).rows[6].bonus==55)
            assert(seedCost(body,weak)==25 and seedCost(fresh,strong)==9)
        """)

    def test_ready_rebuild_spares_surplus_across_stats_in_either_ranch_order(self):
        self.vm.execute("""
            -- A smaller donor can still meet every threshold. Test a
            -- non-focus stat and an exact boundary on the focus stat.
            local sibling=known(mon('02','Q','b','other'),{'Q','Z'})
            sibling.level,sibling.plus,sibling.pairIdentity=100,70,'uid-02'
            local old=offer
            function offer(x,y)
                if x==sibling.id or y==sibling.id then
                    if x==body.id or y==body.id then return {'D'} end
                    return {}
                end
                return old(x,y)
            end
            list[#list+1]=sibling
            weak.plus=70
            sibling.baseStats={9999,9999,9999,9999,9999,9999}
            for _,index in ipairs({6,2}) do
                weak.baseStats={9999,9999,9999,9999,9999,9999}
                local row=assert(I.project(goal,body,weak,p,1)).rows[index]
                local need=math.max(1,4*(row.minimum-row.bonus)-I.base(body,p.buildFamilies)[index])
                weak.baseStats[index]=need
                assert(seedCost(body,weak)==0 and seedCost(body,sibling)==0)
                for pass=1,2 do
                    local r,s,rows=report()
                    assert(uses(r.pair,weak) and uses(r.pair,body) and not r.progress)
                    local job=assert(B.prepare(rows,raw,'room',s.policy))
                    assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                    if pass==1 then table.insert(list,1,table.remove(list))
                    else table.insert(list,table.remove(list,1)) end
                end
                if need>1 then
                    weak.baseStats[index]=need-1
                    assert(seedCost(body,weak)>0 and uses(report().pair,sibling))
                end
            end
        """)

    def test_ready_separate_birth_saves_surplus_and_falls_back_after_native_rejection(self):
        self.vm.execute("""
            local sibling=known(mon('02','Q','b','other'),{'Q','Z'})
            sibling.level,sibling.plus,sibling.pairIdentity=100,70,'uid-02'
            sibling.baseStats={9999,9999,9999,9999,9999,9999}
            strong.baseStats[6]=500
            local old,base=offer,native
            function offer(x,y)
                if x==sibling.id and y==fresh.id or y==sibling.id and x==fresh.id then return {'D'} end
                return old(x,y)
            end
            table.insert(list,1,sibling)
            assert(seedCost(fresh,strong)==0 and seedCost(fresh,sibling)==0)
            for pass=1,2 do
                local r,s,rows=report()
                assert(r.autoFresh and uses(r.pair,strong))
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                table.insert(list,table.remove(list,1))
            end
            function native(x,y,k)
                local r=base(x,y,k)
                if x==strong.id or y==strong.id then r.slots=1 end
                return r
            end
            local r=report()
            assert(r.autoFresh and uses(r.pair,sibling))
        """)

    def test_better_separate_intermediate_survives_review_and_cache(self):
        self.vm.execute("""
            cache={}
            for pass=1,2 do
                local r,s,rows=report()
                assert((not hit)==(pass==1) and r.autoFresh and count(rows)==1)
                assert(uses(r.pair,fresh) and uses(r.pair,strong))
                assert(r.progress.before==71 and r.progress.after==9)
                assert(s.policy.buildAnchors[body.id]==1 and body.completionToken==original)
                for _,row in ipairs(rows) do assert(not uses(row,body)) end
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                local row=job.rows[1]
                assert(row.reworkFresh==body.id and not row.reworkParent and row.intermediate)
                assert(row.reworkProgress.before==71 and row.reworkProgress.after==9)
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
        """)

    def test_tie_worse_sibling_and_ready_direct_birth_keep_the_original_route(self):
        self.vm.execute("""
            cache={}
            for _,n in ipairs({170,120}) do
                strong.baseStats[6]=n
                local r,s=report()
                assert(seedCost(fresh,strong)==(n==170 and 25 or 29))
                assert(not r.autoFresh and not s.policy.autoFresh and uses(r.pair,body))
                assert(r.progress.after==25)
            end
            weak.baseStats=body.baseStats
            strong.baseStats[6]=500
            assert(seedCost(body,weak)==0 and seedCost(fresh,strong)==0)
            local r,s,rows=report()
            assert(not r.autoFresh and not r.progress and uses(r.pair,body))
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(job.rows[1].reworkParent==body.id and not job.rows[1].intermediate)
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
        """)

    def test_must_beat_best_observation_and_prior_failed_prediction(self):
        self.vm.execute("""
            cache={}
            for _,floor in ipairs({9,8}) do
                goal.reworkBest=floor
                local r,s,rows=report()
                assert(not r.autoFresh and not s.policy.autoFresh and count(rows)==0)
            end
            goal.reworkBest,goal.reworkMiss,goal.reworkChild=14,9,true
            local r,s,rows=report()
            assert(not r.autoFresh and not s.policy.autoFresh and count(rows)==0)
            strong.baseStats[6]=380
            local improved=report()
            assert(improved.autoFresh and improved.progress.before==14 and improved.progress.after==8)
        """)

    def test_better_sibling_and_final_birth_win_in_either_ranch_order(self):
        self.vm.execute("""
            local sibling=known(mon('02','Q','b','other'),{'Q','Z'})
            sibling.level,sibling.plus,sibling.pairIdentity=100,70,'uid-02'
            sibling.baseStats={9999,9999,9999,9999,9999,400}
            local prior=offer
            function offer(x,y)
                if x==sibling.id and y==fresh.id or y==sibling.id and x==fresh.id then return {'D'} end
                return prior(x,y)
            end
            list[#list+1]=sibling
            for _,n in ipairs({400,500}) do
                sibling.baseStats[6]=n
                for pass=1,2 do
                    local r,s,rows=report()
                    assert(r.autoFresh and uses(r.pair,sibling) and uses(r.pair,fresh))
                    if n==400 then assert(r.progress.after==6) else assert(not r.progress) end
                    local job=assert(B.prepare(rows,raw,'room',s.policy))
                    assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                    if pass==1 then table.insert(list,1,table.remove(list))
                    else table.insert(list,table.remove(list,1)) end
                end
            end
        """)

    def test_exact_consent_and_live_pins_required_before_submission(self):
        self.vm.execute("""
            cache={}
            local r,s,rows=report()
            assert(r.autoFresh)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            local pin=job.policy.autoFresh[1]
            for _,key in ipairs({'original','anchor','token','first','second','a','b',
                'before','after','session','improving'}) do
                local saved=pin[key]
                pin[key]='changed'
                assert(not B.recheck(job,raw),key)
                pin[key]=saved
            end
            for _,key in ipairs({'before','after'}) do
                local step=job.rows[1].reworkProgress
                local saved=step[key]
                step[key]=700
                assert(not B.recheck(job,raw),key)
                step[key]=saved
            end
            assert(B.recheck(job,raw))
            job.rows[1].intermediate=false
            assert(not B.recheck(job,raw))
            for _,m in ipairs({body,strong,fresh}) do
                local id=m.pairIdentity
                m.pairIdentity='changed'
                assert(not B.prepare(rows,raw,'room',s.policy))
                m.pairIdentity=id
            end
            body.completionUnverified=true
            local invalid,unverified,other=report()
            assert(not (invalid and invalid.autoFresh) and not unverified.policy.autoFresh and count(other)==0)
            body.completionUnverified=nil
            goal.rework,goal.redo=nil,nil
            local inactive,checked,ordinary=report()
            assert(not (inactive and inactive.autoFresh) and not checked.policy.autoFresh and count(ordinary)==0)
            for _,row in ipairs(ordinary) do assert(not uses(row,body)) end
        """)

    def test_a_stale_direct_offer_cannot_spend_the_preserved_original(self):
        self.vm.execute("""
            strong.baseStats[6]=170
            local direct,prior,rows=report()
            assert(uses(direct.pair,body) and not direct.autoFresh)
            local selected={}
            for _,row in ipairs(rows) do if row.buildSlot then selected[1]=row end end
            assert(B.prepare(selected,raw,'room',prior.policy))
            strong.baseStats[6]=370
            local replacement,current=report()
            assert(replacement.autoFresh and current.policy.autoFresh[1].original==body.id)
            assert(not B.prepare(selected,raw,'room',current.policy))
        """)

    def test_subsequent_native_read_must_revalidate_the_archived_reference(self):
        self.vm.execute("""
            local r,s,rows=report()
            assert(r.autoFresh)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room'))
            -- A new snapshot can contain a new Lua object for the same UID.
            local live={}
            for k,v in pairs(body) do live[k]=v end
            raw.monsters[1]=live
            assert(B.recheck(job,raw))
            live.completionUnverified=true
            assert(not B.recheck(job,raw))
            live.completionUnverified=nil
            live.completionToken='9999999999999999'
            assert(not B.recheck(job,raw))
            live.completionToken=original
            live.baseStats={9999,9999,9999,9999,9999,2000}
            assert(not B.recheck(job,raw))
        """)

    def test_intermediate_keeps_both_locks_without_a_book_or_size_item(self):
        test_rebuild_lifecycle.Lifecycle.load_training_callback(self)
        self.vm.execute("""
            roster=require('roster')
            roster.items=function() return {S=2,['冷静']=2} end
            p.reworkItems={{observed=true,nature=true,size=true}}
            p.monsterConsent,p.buildAutoNature,p.buildAutoSize=true,true,true
            start(true)
            assert(row.intermediate and row.reworkFresh==body.id)
            child.personality,child.size='普通','L'
            child.buildIdentity=table.concat({'L','0','0','44','51','44','50','51','5a'},string.char(9))
            child.baseStats={320,320,320,320,320,320}
            place()
            run={job=job}
            tracker={invalidate=function()end}
            reserve=require('goal_reserve').open(root..'reserve')
            local ok,saved=R.transfer(result,job,store,prefs,settings,db)
            assert(ok,saved)
            settings=prefs:readLegacy()
            local b=settings.builds[1]
            assert(b.rework==child.completionToken and b.reworkChild and b.redo[original] and b.redo[b.rework])
            assert(b.reworkBest==71 and b.reworkMiss==9)
            assert(store:verified(body) and store:verified(child) and body.completionToken==original)
            assert(require('completed_points').keptOriginal(settings.builds,body))
            roster.favoriteBuild=function(r,m) assert(r==result and m==child) return true end
            assert(require('build_favorites').newborn(result,job,db,nil,store))
            local used=0
            roster.snapshot=function() return result end
            roster.useItem=function() used=used+1 return false,'unexpected' end
            assert(settings.monsterConsent and settings.buildTrain and settings.buildAutoNature and settings.buildAutoSize)
            assert(B.trainNewborn(job,result,store,completed.train)==result and used==0)
            run=nil
            assert(completed.train(result)==result and used==0)
        """)


class FreshOrBridge(unittest.TestCase):
    def test_use_the_cheaper_verified_path_when_both_require_the_same_spare(self):
        test_bridge_flow.BridgeFlow.setUp(self)
        self.vm.execute("""
            -- Metal Slime can either return via the S-rank parent or be
            -- born separately from the same spare. Never schedule both.
            local other=known(mon('dd','Z','a','b'),{'D','Z'},{'D','P','Q','Z'})
            other.plus,other.level,other.personality=85,100,'情熱家'
            roster={body,high,spare,other}
            function defaultChoices(x,y)
                if x==body.id and y==high.id or x==high.id and y==body.id then return {'Z'} end
                if x==spare.id and y==other.id or x==other.id and y==spare.id then return {'D'} end
                return {}
            end
            cache={}
            for _,n in ipairs({200,300,200}) do
                other.baseStats=stats(n)
                local r,rows,s=checkScan()
                assert(#rows==1)
                if n==200 then
                    assert(r.cross and r.cross.after==172 and r.held[spare.id] and not r.autoFresh)
                    assert(not (s.policy.autoFresh and s.policy.autoFresh[1]))
                else
                    assert(r.autoFresh and r.progress.after==152 and not r.cross)
                    assert(not (s.policy.bridgeHolds and s.policy.bridgeHolds[spare.id]))
                end
                local job=assert(B.prepare(assert(Search.subset(s,rows)),raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
                assert((job.rows[1].reworkFresh==body.id)==(n==300))
                assert((job.rows[1].reworkParent==body.id)==(n==200))
            end
        """)
