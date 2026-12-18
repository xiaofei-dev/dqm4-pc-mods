"""Keep the live six-stat budget independent of breeding and archive locks."""
import unittest

import test_build_peak
import test_seed_band_flow


class AssessmentTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            F=require('build_favorites')
            G=require('build_growth')
            function policy(mode,copy)
                local b=R.copy({goalD})[1]
                if copy then b.fresh='0123456789abcdef'; b.redo={[b.fresh]=true} end
                local settings={buildMaxPlus=true,buildTrain=true,buildSeedMode=mode,maxPlus=99,minLevel=10,
                    monsterConsent=true,builds={b},buildsEnabled=true,protectFavorite=true,protectTeam=true,
                    overrides={},treeLocks={},wantedSpecies={},generation=1}
                return require('synthesis_settings').policy(settings,db,index,{}),settings
            end
            perfect()
            body.level,body.favorite=100,true
            sample={monsters={body},pedigree={}}
            adds={}
            store={bind=function() return {} end,add=function(_,m,b)
                adds[#adds+1]={id=m.id,build=b}
                return true
            end}
            function refresh(p)
                adds={}
                assert(F.refresh(sample,p,db,nil,store))
                return S.bindBuilds(p,sample.monsters,sample)
            end
        """)

    def test_equal_inventory_and_unrelated_exclusion_preserve_quote_and_verdict(self):
        self.vm.execute("""
            local a,b=mon('a','D','a','b'),mon('b','Q','a','b')
            a.plus,a.size,b.size=70,'S','S'
            a.personality,b.personality=require('build_birth').natures[1],body.personality
            a.parents,b.parents,a.grandparents,b.grandparents={'D','P'},{'Q','Z'},{},{}
            a.pairIdentity,b.pairIdentity='a1','b2'
            local raw={nativeRoster=true,pairSession='live',monsters={a,b}}
            local function quote(copy,auto,stock,low)
                local p,s=policy('strict',copy)
                s.buildAutoNature,s.buildAutoSize=auto,auto
                require('roster').items=function()
                    if not stock then error('no inventory') end
                    return {[body.personality]=stock,S=stock}
                end
                require('rework_inventory').scan(p,s,raw)
                if low then
                    a.level,b.level=30,30
                    a.baseStats,b.baseStats={100,100,100,100,100,700},{100,100,100,100,100,501}
                else
                    a.level,b.level=100,100
                    a.baseStats,b.baseStats={260,660,490,1233,1108,1077},{1150,490,450,620,570,850}
                end
                local projected=require('build_inheritance').project(p.builds[1],a,b,p,1)
                local rows,t=scan({a,b},p.builds,p)
                return projected.seedTotal,projected.adjustmentPending,#rows,(rows[1] or {}).buildFinal,
                    t.buildReport[1].status
            end
            for _,v in ipairs({{false,0,false,67},{true,0,false,67},{true,1,false,0},
                    {true,false,false,67},{false,0,true,309}}) do
                local status
                for _,copy in ipairs({false,true}) do
                    local total,pending,n,final,message=quote(copy,v[1],v[2],v[3])
                    assert(total==v[4] and pending==(total>0),tostring(total))
                    assert(n==(total==0 and 1 or 0) and (total~=0 or final))
                    assert(not status or status==message)
                    status=message
                end
            end
        """)

    def test_unknown_then_known_budget_and_ignore(self):
        self.vm.execute("""
            local poor=body.baseStats
            for _,copy in ipairs({false,true}) do
                for _,mode in ipairs({'strict','best'}) do
                    local p=policy(mode,copy)
                    body.baseStats=poor
                    assert(G.reworkTarget(body,p,1).seedTotal==1363)
                    assert(not refresh(p)[1] and #adds==0)
                    for _,stats in ipairs({false,{100,100,100,100,100}}) do
                        body.baseStats=stats or nil
                        assert(not refresh(p)[1] and #adds==0 and not p.buildLocks[body.id])
                        assert(p.buildAnchors[body.id]==1 and not S.anchorEligible(body,p))
                        assert(not S.eligible(body,p) and not body.completed)
                        local report=bp.report(p.builds,sample,db,nil,p)[1]
                        assert(report.budgetPending and not report.finished and report.body==body.id)
                    end
                    body.baseStats={9999,9999,9999,9999,9999,9999}
                    assert(refresh(p)[1]==body.id and #adds==1 and not p.buildAnchors)
                end
                body.baseStats=nil
                assert(refresh(policy('ignore',copy))[1]==body.id and #adds==1)
            end
        """)

    def test_pending_does_not_rebreed_or_send_training_instructions(self):
        self.vm.execute("""
            local p=policy('strict')
            body.baseStats,body.favorite,body.personality=nil,false,require('build_birth').natures[1]
            local rows,s=scan({body},p.builds,p)
            local report=assert(s.buildReport[1])
            local note=require('build_seed_mode').words()[8]
            assert(#rows==0 and report.budgetPending and report.detail:find(note,1,true))
            assert(not report.pair and not report.training and not report.finished)
            local tree=require('build_tree').project(raw,db,index,p.builds[1],1,report,s.policy)
            assert(not tree.remaining and tree.waiting==report and tree.text==report.status)
            local view=require('build_view').projectSlots(raw,db,index,p.builds,s.buildReport,s.policy)
            assert(view[1].estimate==report.status and view[1].overview.text==report.detail)
            local copied=assert(S.copy(s.policy))
            assert(copied.buildPending[1]==body.id and not S.forScan(copied).buildPending)
            assert(not S.flags(body,setmetatable({buildAnchor=body.id},{__index=copied})))
            assert(not S.validBuildGain(copied,{buildSlot=1,a='02',b='03'},nature,matter))
            local tasks={}
            raw.pairSession='replay'
            require('scout_builds').append(raw,db,s.policy,{},rows,{},tasks,true,s.buildReport,index)
            local items=tasks[1].members
            assert(#items==1 and items[1].uid==body.id and items[1].text:find(note,1,true))
            assert(not items[1].adjustment and not items[1].threshold)
        """)

    def test_known_immediate_adjustment_at_birth_only_for_both_requests(self):
        self.vm.execute("""
            local poor=body.baseStats
            body.personality=require('build_birth').natures[1]
            for _,mode in ipairs({'strict','best'}) do
                for _,copy in ipairs({false,true}) do
                    local p=policy(mode,copy)
                    body.level=1
                    body.baseStats=poor
                    assert(G.reworkTarget(body,p,1).immediateSeedTotal>0)
                    assert(not refresh(p)[1] and #adds==0)
                    body.baseStats={9999,9999,9999,9999,9999,9999}
                    local t=G.reworkTarget(body,p,1)
                    assert(t.seedTotal==67 and t.immediateSeedTotal==0)
                    assert(refresh(p)[1]==body.id and #adds==1 and p.buildAdjustments[body.id]==1)
                    body.level=2
                    assert(not refresh(p)[1] and #adds==0)
                end
            end
        """)

    def test_facts_keep_breeding_training_archive_and_seed_price_separate(self):
        self.vm.execute("""
            local a=require('build_assessment')
            local p=policy('strict')
            local f=a.facts(p,1,body)
            assert(f.breedingMatch and f.primaryMet and f.secondaryMet==nil and f.traitsMatch)
            assert(f.enhancementMet and f.budgetKnown and not f.budgetMet and f.seedTotal==1363)
            assert(f.trainingRemaining and not f.currentFull and not f.archived)
            assert(a.admission(p,1,body,f)=='over')
            body.baseStats=nil
            f=a.facts(p,1,body)
            assert(f.breedingMatch and not f.budgetKnown and f.budgetMet==nil)
            assert(not f.seedTotal and f.trainingRemaining==nil and f.currentFull==nil)
            assert(a.admission(p,1,body,f)=='pending')
            body.level=1
            body.baseStats={9999,9999,9999,9999,9999,9999}
            f=a.facts(p,1,body)
            assert(f.trainingRemaining and f.budgetMet and f.seedTotal==0)
            body.level,body.completed=100,true
            f=a.facts(p,1,body)
            assert(f.archived and f.currentFull and not f.trainingRemaining)
            assert(a.admission(p,1,body,f)=='archived')
            p.builds[1].secondary=5
            f=a.facts(p,1,body)
            assert(f.archived and f.primaryMet and not f.secondaryMet and not f.breedingMatch and f.currentFull)
        """)

    def test_archived_manual_and_already_verified_copies_keep_protection(self):
        self.vm.execute("""
            local p=policy('strict')
            body.baseStats=nil
            assert(F.manual(sample,body,nil,store) and #adds==1 and not adds[1].build)
            body.completed,body.completionToken=true,'aaaaaaaaaaaaaaaa'
            body.archivedBuild=goalD
            assert(refresh(p)[1]==body.id and #adds==0 and body.completed)
            body.baseStats={100,100,100,100,100,500}
            assert(refresh(p)[1]==body.id and #adds==0 and not S.eligible(body,p))
            p.builds[1].redo={[body.completionToken]=true}
            p.builds[1].fresh=body.completionToken
            assert(not refresh(p)[1] and #adds==0 and body.completed and not S.eligible(body,p))
        """)

    def test_newborn_with_stale_assignment_still_needs_live_evidence(self):
        self.vm.execute("""
            local p=policy('strict')
            body.level=1
            body.baseStats={9999,9999,9999,9999,9999,9999}
            assert(S.bindBuilds(p,{body})[1]==body.id)
            sample.nativeRoster,sample.pairSession=true,'replay'
            body.baseStats=nil
            local job={policy=p,lastBornId=body.id,pairSession='replay',expected={[body.id]=B.fingerprint(body)}}
            assert(F.newborn(sample,job,db,nil,store) and #adds==0)
        """)

    def test_known_match_wins_over_unverified_favorite(self):
        self.vm.execute("""
            local p=policy('strict')
            local other=known(mon('08','D','a','b','c'),body.parents,body.grandparents)
            other.plus,other.level=70,1
            other.baseStats={9999,9999,9999,9999,9999,9999}
            body.baseStats=nil
            for _,list in ipairs({{body,other},{other,body}}) do
                sample.monsters=list
                assert(refresh(p)[1]==other.id and #adds==1 and adds[1].id==other.id)
            end
        """)


class AssessmentBandTests(unittest.TestCase):
    def test_dynamic_range_permits_training_before_all_six_stats_are_full(self):
        test_seed_band_flow.SeedBandFlowTests.setUp(self)
        self.vm.execute("""
            local m=child('03',1,{240,381,237,489,472,355})
            local adds=0
            local store={bind=function()return {} end,add=function() adds=adds+1; return true end}
            assert(require('build_favorites').refresh({monsters={m}},p,db,nil,store))
            assert(adds==1 and rescan(m)[m.id]==1 and read(m).seedTotal==16)
            m.baseStats=nil
            assert(require('build_favorites').refresh({monsters={m}},p,db,nil,store))
            local locks,s,rows=rescan(m)
            assert(not locks[m.id] and #rows==0 and s.buildReport[1].budgetPending and adds==1)
        """)


if __name__ == "__main__":
    unittest.main()
