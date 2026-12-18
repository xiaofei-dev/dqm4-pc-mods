"""Compare builds without changing the live roster or training instructions."""
import unittest

import test_completed_compare
import test_graduation_training
import test_progressive_rework


class YoungReworkTests(unittest.TestCase):
    def setUp(self):
        test_progressive_rework.Progressive.setUp(self)
        self.vm.execute("""
            -- After the +70 birth bonus the adult needs 43 seeds,
            -- above the previous best of 40. Young donors can beat it.
            body.baseStats=stats(1250)
            body.baseStats[6]=970
            p.builds[1].reworkBest=40
        """)

    def test_direct_finish_after_training_beats_an_extra_generation(self):
        self.vm.execute("""
            local adult,final={},{}
            for k,v in pairs(matter) do adult[k],final[k]=v,v end
            adult.id,adult.level,adult.baseStats='04',100,stats(150)
            matter.level,matter.baseStats=8,stats(90)
            final.id,final.level,final.baseStats='05',5,stats(305)
            local step=cond.assess(p,1,body,matter,db)
            local finish=cond.assess(p,1,body,final,db)
            assert(step.condition.improving and step.training[matter.id]==99)
            assert(not finish.condition.improving and finish.training[final.id]==59)
            for _,list in ipairs({{body,matter,final,adult},{body,adult,final,matter}}) do
                local rows,s=scan(list,p.builds,p)
                local r=s.buildReport[1]
                assert(not r.pair and r.held[final.id] and not r.held[matter.id],r.detail)
                assert(r.training[final.id]==59 and not r.training[matter.id])
                raw.pairSession='11'
                local sections={}
                require('scout_builds').append(raw,db,s.policy,{},rows,{},sections,false,s.buildReport)
                local items=sections[1].members
                assert(#items==1 and items[1].uid==final.id and items[1].threshold==59)
            end
        """)

    def test_unhelpful_mature_donor_cannot_hide_a_progressive_training_task(self):
        self.vm.execute("""
            local adult={}
            for k,v in pairs(matter) do adult[k]=v end
            adult.id,adult.level,adult.baseStats='04',100,stats(150)
            matter.baseStats,matter.level=stats(86),5
            assert(cond.assess(p,1,body,adult,db).condition.blocked)
            local target=cond.assess(p,1,body,matter,db)
            assert(target.condition.improving and target.training[matter.id]==100)
            for _,list in ipairs({{body,matter},{body,matter,adult},{body,adult,matter}}) do
                local rows,s=scan(list,p.builds,p)
                local r=s.buildReport[1]
                assert(not r.pair and not r.condition and r.held[matter.id] and not r.held[adult.id],r.detail)
                assert(r.training[matter.id]==100 and r.estimatedLevels[matter.id])
                raw.pairSession='11'
                local sections={}
                require('scout_builds').append(raw,db,s.policy,{},rows,{},sections,false,s.buildReport)
                local items=sections[1].members
                assert(#items==1 and items[1].uid==matter.id and items[1].threshold==100)
                assert(items[1].estimated and items[1].mode=='training')
            end
            -- A proven improvement now is still preferred over another
            -- intermediate that would require training the young donor first.
            adult.baseStats=stats(250)
            local rows,s=scan({body,matter,adult},p.builds,p)
            local r=s.buildReport[1]
            assert(r.pair and (r.pair.a==adult.id or r.pair.b==adult.id) and not r.training)
        """)


class CompletedSupplyTests(unittest.TestCase):
    def setUp(self):
        test_completed_compare.CompletedCompareTests.setUp(self)
        self.vm.execute("""
            view=require('completed_view')
            m.completed,m.completionToken=true,'aaaabbbbccccdddd'
            saved={species=m.kind,skills={'インテリ','mp3','ＭＰアップ４'},focus=2,size='S'}
            records={[m.id]={build=saved}}
            raw={monsters={m},nativeRoster=true}
            builds={}
            reads=0
            require('roster').items=function(_,target)
                assert(target==m)
                reads=reads+1
                return {postgame=true}
            end
            function inspect(fresh)
                local model=view.model(raw,records,db,builds)
                model.checkSupplies=fresh
                local row=model.rows[1]
                model.ensureDetails(row)
                return row
            end
        """)

    def test_rebuild_suspends_supply_advice_and_preserves_cancel(self):
        self.vm.execute("""
            builds[3]={species=m.kind,focus=2,size='S',skills=saved.skills,rework=m.completionToken}
            local busy=inspect(true)
            assert(busy.reworkSlot==3 and busy.detailActions[1].disabled)
            assert(reads==0,'a rebuild must not fetch the archived shopping list')
            m.trainingNotice='stale training notice'
            for _,s in ipairs(inspect(false).sections) do assert(s.text~=m.trainingNotice) end
            m.trainingNotice=nil
            builds[3].rework=nil
            assert(inspect(true).sections[1].text:find('热情之书') and reads==1)
        """)

    def test_switching_presets_retains_the_hint_without_mutating_the_guide(self):
        self.vm.execute("""
            local notice=inspect(true).sections[1].text
            assert(not m.trainingNotice,'opening Completed changed the shared roster')
            assert(notice:find('热情之书') and reads==1)
            records[m.id].choice='custom'
            local custom=inspect(false)
            local final=custom.sections[#custom.sections]
            assert(final.label:find('归档方案') and final.text==notice and reads==1)
            assert(not m.trainingNotice)
            local nextMember={}
            for k,v in pairs(m) do nextMember[k]=v end
            raw.monsters[1]=nextMember
            for _,s in ipairs(inspect(false).sections) do assert(s.text~=notice) end
        """)


class AutoTrainingIsolationTests(unittest.TestCase):
    def test_rebound_ledger_does_not_authorize_an_old_queue(self):
        test_graduation_training.GraduationTraining.setup_training(self)
        self.vm.execute("""
            archive()
            local fresh={}
            for k,v in pairs(body) do fresh[k]=v end
            fresh.pairIdentity='23'
            assert(ledger:bind({nativeRoster=true,pairSession=raw.pairSession,monsters={fresh,nature}}))
            assert(ledger:verified(fresh))
            bridge.items=function() return bag end
            bridge.useItem=function() error('attempted to spend on a rebound target') end
            local live,why=train()
            assert(not live and why=='stale' and #requests==0)
        """)

    def test_different_save_after_size_stops_before_book_or_rebind(self):
        test_graduation_training.GraduationTraining.setup_training(self)
        self.vm.execute("""
            archive()
            local first=raw
            local use=bridge.useItem
            bridge.useItem=function(...)
                local ok,code=use(...)
                raw.saveKey='other'
                return ok,code
            end
            local live,why=train()
            assert(not live and why=='stale' and #calls==1 and calls[1]=='S')
            assert(ledger.raw==first and bag['冷静']==1)
        """)

    def test_settings_are_independent_even_with_a_custom_reference(self):
        for mask in range(8):
            with self.subTest(mask=mask):
                test_graduation_training.GraduationTraining.setup_training(self)
                self.vm.globals().mask=mask
                self.vm.execute("""
                    archive()
                    assert(ledger:choose(body,'custom'))
                    options.buildAutoPoints=mask & 1 ~=0
                    options.buildAutoSize=mask & 2 ~=0
                    options.buildAutoNature=mask & 4 ~=0
                    assert(train())
                    assert((body.unspent==0)==options.buildAutoPoints)
                    assert((body.size=='S')==options.buildAutoSize)
                    assert((body.personality=='冷静')==options.buildAutoNature)
                    local spent=#calls
                    assert(train() and #calls==spent)
                    assert(ledger.records[body.id].choice=='custom')
                    assert(bag.seed2==9 and bag.super5==12 and bag.skill==13)
                """)
