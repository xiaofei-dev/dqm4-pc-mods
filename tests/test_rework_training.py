"""An active rebuild trains without items. Check receipts again for a verified final birth."""
import unittest

import test_graduation_training
import test_seed_guidance


class ReworkTraining(unittest.TestCase):
    def setUp(self):
        test_graduation_training.GraduationTraining.setup_training(self)
        self.vm.execute("""
            body.level,body.buildIdentity=1,"newborn"
            archive()
            goal=R.copy(p.builds)[1]
            goal.rework,goal.redo,goal.reworkChild=body.completionToken,{[body.completionToken]=true},true
            options.builds,options.buildMaxPlus={[3]=goal},true
            function authorize(now,slot,m)
                assert(now==raw and m==body and slot==3)
                return not held
            end
            function finish()
                local token=goal.rework
                goal.rework,goal.redo,goal.reworkChild=nil,nil,nil
                handoff={index=2,lastBornId=body.id,rows={{buildSlot=3,reworkToken="previous",
                    rebuiltToken=token}},pairSession=raw.pairSession,saveKey=raw.saveKey,
                    expected={[body.id]=B.fingerprint(body)},identities={[body.id]=body.pairIdentity}}
            end
            function adjust(id,read)
                return T.train(raw,ledger,db,options,log,id or (handoff and body.id),read or function() return raw end,authorize,handoff)
            end
        """)

    def test_batch_updates_fingerprint_and_rescan_spends_nothing_more(self):
        self.vm.execute("""
            local id=body.id
            finish()
            options.buildAutoPoints=false
            local job=handoff
            local live=assert(B.trainNewborn(job,raw,ledger,function(snapshot,only)
                assert(only==id and snapshot==raw)
                return adjust(only)
            end))
            assert(live==raw and job.expected[id]==B.fingerprint(body))
            assert(job.identities[id]==body.pairIdentity and ledger:verified(body))
            assert(#calls==2 and calls[1]=='S' and calls[2]=='冷静')
            assert(bag.S==2 and bag['冷静']==0 and #requests==0 and body.unspent==130)
            assert(bag.seed2==9 and bag.super5==12 and bag.skill==13)
            assert(not T.hint(raw,body,goal))
            assert(train()==raw and #calls==2 and #requests==0)
        """)

    def test_make_another_never_spends_on_the_excluded_original(self):
        self.vm.execute("""
            goal.fresh,goal.rework,goal.reworkChild=goal.rework,nil,nil
            assert(adjust()==raw and #calls==0 and #requests==0)
            assert(not T.hint(raw,body,goal))
            goal.fresh="1234567890abcdef"
            goal.redo={[goal.fresh]=true}
            assert(adjust()==raw and #calls==2 and #requests==1)
        """)

    def test_no_original_incomplete_stale_blocked_or_other_goal_can_spend(self):
        for edit in (
            "goal.reworkChild=nil", "goal.focus=2", "goal.secondary=3", "goal.size='L'",
            "goal.skills[1],goal.skills[2]=goal.skills[2],goal.skills[1]",
            "goal.redo=nil", "options.monsterConsent=false", "options.buildMaxPlus=false",
            "options.onlyTwoSkills=true", "options.buildsEnabled=false", "held=true",
            "body.level=2", "body.level=100", "body.pairIdentity=nil", "body.buildIdentity=nil",
            "body.parents={}", "body.favorite=false", "body.plus=69", "body.skills[1].id='other'",
            "raw.nativeRoster=false", "body.party,body.reserve=true,true",
        ):
            with self.subTest(edit=edit):
                self.vm.execute("""
                    local function copy(t)
                        local result={}
                        for k,v in pairs(t) do result[k]=type(v)=='table' and copy(v) or v end
                        return result
                    end
                    local opts,original=copy(options),copy(body)
                    """ + edit + """
                    adjust()
                    assert(#calls==0 and #requests==0)
                    options,goal,held=opts,opts.builds[3],nil
                    body=original
                    raw.nativeRoster,raw.monsters=true,{body,nature}
                    assert(ledger:bind(raw))
                """)
        self.vm.execute("""
            assert(adjust(nature.id)==raw and #calls==0)
            assert(train()==raw and #calls==0)
            assert(adjust()==raw and #calls==0)
        """)

    def test_final_handoff_still_needs_a_live_authorized_identity(self):
        for edit in ("held=true", "body.level=2", "body.buildIdentity=nil", "goal.secondary=3",
                     "options.monsterConsent=false", "goal.size='L'", "body.party,body.reserve=true,true",
                     "handoff.lastBornId='other'", "handoff.rows[1].rebuiltToken='other'"):
            with self.subTest(edit=edit):
                self.setUp()
                self.vm.execute("finish(); options.buildAutoPoints=false; " + edit +
                                "; assert(adjust()==raw and #calls==0 and #requests==0)")

    def test_in_party_only_the_final_book_can_be_used(self):
        self.vm.execute("""
            finish()
            options.buildAutoPoints=false
            body.party=true
            assert(adjust()==raw and #calls==1 and calls[1]=='冷静' and body.size=='L')
            assert(T.hint(raw,body,goal):find("牧场"))
            body.party=false
            assert(adjust()==raw and #calls==2 and calls[2]=='S')
        """)

    def test_no_shopping_for_original_or_intermediate_even_after_rescan(self):
        self.vm.execute("""
            goal.reworkChild=nil
            assert(adjust()==raw and #calls==0)
            goal.reworkChild=true
            options.buildAutoNature=false
            bag.S=0
            body.trainingNotice='stale'
            assert(not T.hint(raw,body,goal))
            assert(adjust()==raw and #calls==0 and #requests==0 and not body.trainingNotice)
            options.buildAutoNature=true
            bag.S=1
            assert(train()==raw and #calls==0 and #requests==0 and bag.S==1 and bag['冷静']==1)
            finish()
            options.buildAutoPoints=false
            assert(adjust()==raw and #calls==2 and not body.trainingNotice)
        """)

    def test_active_comparison_shows_native_stats_without_final_item_prompts(self):
        self.vm.execute("""
            local locale=require("synth_locale")
            local view=require("completed_view")
            local function inspect(rebuilding)
                local model=view.model(raw,ledger.records,db,options.builds)
                for _,row in ipairs(model.rows) do
                    if row.member.id==body.id then
                        model.ensureDetails(row)
                        local book=require('build_peak').book(goal.focus)
                        local found,growth=false,false
                        for _,part in ipairs(row.sections) do
                            if ((part.text or '')..(part.caption or '')):find(book,1,true) then found=true end
                            if part.growth then
                                growth=true
                                assert((not part.growth.target)==rebuilding)
                            end
                        end
                        assert(growth and found~=rebuilding)
                        return
                    end
                end
                error('no archived row')
            end
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                inspect(true)
            end
            finish()
            inspect(false)
            assert(#calls==0 and #requests==0)
        """)

    def test_lost_proof_or_wrong_debit_cannot_chain_the_next_item(self):
        for edit in ("body.level=2", "raw.saveKey='other'", "bag.S=3", "held=true",
                     "body.personality='勇敢'", "body.parents=nil", "body.buildIdentity=nil"):
            with self.subTest(edit=edit):
                self.setUp()
                self.vm.execute("""
                    finish()
                    options.buildAutoPoints=false
                    local live,why=adjust(body.id,function()
                        """ + edit + """
                        return raw
                    end)
                    assert(not live and (why=='uncertain' or why=='stale'))
                    assert(#calls==1 and bag['冷静']==1 and #requests==0)
                """)


class ReworkTasks(unittest.TestCase):
    def test_both_level_tasks_and_reservations_survive_a_stale_item_notice(self):
        test_seed_guidance.SeedGuidanceTests.setUp(self)
        self.vm.execute("""
            locale.set("zh-Hans")
            body.level,body.personality,body.trainingNotice=1,'普通','未持有 · 热情之书'
            local search=tasks.forecast(raw,db,settings,{})
            local claims,sections={},{}
            local report={[3]={body=body.id,condition={a=body.id,b=mate.id},
                    training={[body.id]=60,[mate.id]=70}}}
            local scout=require("scout_builds")
            scout.append(raw,db,search.policy,{}, {},claims,sections,true,report)
            local t=sections[1].members
            assert(#t==2 and t[1].mode=="training" and t[1].uid==body.id)
            assert(t[1].threshold==60 and not (t[1].text or ''):find('热情之书'))
            assert(t[2].uid==mate.id and t[2].threshold==70)
            assert(claims.owners[mate.id] and claims.owners[body.id])
            body.personality='情熱家'
            sections={}
            scout.append(raw,db,search.policy,{}, {},{},sections,true,report)
            assert(sections[1].members[1].threshold==60)
        """)
