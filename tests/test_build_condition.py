"""Hold a useful, checked build cross only while training could materially help."""
import unittest

import test_build_peak
import test_build_settings


class ConditioningTests(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            conditioning=require('build_condition')
            function ready()
                p=goldPolicy()
                p.buildTrain=true
                body.parents={'D','P'}
                matter.parents={'Q','Z'}
                list={body,matter}
                cache={}
            end
        """)

    def test_metal_slime_large_gaps_train_only_useful_parent_and_recheck(self):
        self.vm.execute("""
            db.species.D.catalogId='メタルスライム'
            db.species.D.rank='E'
            db.species.P.catalogId='ドラゴン'
            db.species.Q.catalogId='ももんじゃ'
            db.species.T={catalogId='ベビーサタン',rank='G',name='T',innate='plain'}
            goalD.focus=2
            body.level,body.plus,body.personality=100,10,'猪突猛進'
            body.baseStats={239,455,587,843,883,664}
            -- A family combination reproducing all six scores in the report.
            body.parents={'D','Z'}
            body.grandparents={'P','Z'}
            p=goldPolicy()
            p.buildTrain=true
            local t=known(mon('05','T','c','extra'))
            local list={body,nature,matter,t}
            local section=require('build_growth').section(body,db,goalD)
            assert(section.growth.capped==1 and section.growth.seedTotal==336)
            assert(section.caption:find('336') and section.growth.rows[5].gap==431)
            local rows,s=scan(list,p.builds,p)
            local r=assert(s.buildReport[1])
            assert(#rows==0 and r.condition and not r.pair and r.body==body.id)
            assert(r.training[nature.id]>nature.level and r.training[nature.id]<=100 and not r.training[body.id])
            assert(r.condition.score==2 and r.condition.saving>20)
            for _,m in ipairs(list) do assert(r.held[m.id]) end
            raw.pairSession=true
            local claims,sections={},{}
            local tasks=require("scout_builds")
            tasks.append(raw,db,s.policy,{},rows,claims,sections,true,s.buildReport,index)
            assert(#sections==1 and #sections[1].members==1 and claims.peakTasks)
            local item=sections[1].members[1]
            assert(item.uid==nature.id and item.threshold==r.training[nature.id] and item.action:find("≈"))
            assert(claims.owners[body.id] and claims.owners[nature.id])
            local refreshed={}
            tasks.append(raw,db,s.policy,{},rows,{},refreshed,true,claims.checkedBuilds,index)
            assert(refreshed[1].members[1].uid==nature.id)
            nature.level=100
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==2)
            assert(s.buildReport[1].held[t.id] and s.buildReport[1].held[matter.id])
            assert(B.prepare(rows,raw,'room',s.policy))
        """)

    def test_reserve_each_generation_then_lock_and_only_use_a_book(self):
        self.vm.execute("""
            local p=goldPolicy()
            p.buildTrain=true
            local rows,s=scan({body,nature,matter,mystery},p.builds,p)
            local r=s.buildReport[1]
            assert(#rows==0 and r.condition and r.training[body.id] and r.training[nature.id])
            assert(r.held[matter.id] and r.held[mystery.id])
            local t=require('build_tree').project(raw,db,index,goalD,1,r,s.policy)
            assert(t.remaining==3)
            body.level,nature.level=100,100
            rows,s=scan({body,nature,matter,mystery},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==4)
            body=known(mon('06','D','a','b','c'),{'D','P'})
            body.plus=70
            local sibling=known(mon('07','Q','a','b'),{'Q','Z'})
            local list={body,sibling}
            rows,s=scan(list,p.builds,p)
            r=s.buildReport[1]
            assert(#rows==0 and r.condition.score==10 and r.training[body.id] and r.training[sibling.id])
            body.level,sibling.level=100,100
            rows,s=scan(list,p.builds,p)
            assert(#rows==0 and s.buildReport[1].condition.blocked)
            assert(not next(s.buildReport[1].training))
            body.baseStats,sibling.baseStats={9999,9999,9999,9999,9999,9999},{9999,9999,9999,9999,9999,9999}
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==10)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            perfect()
            body.personality='気まぐれ'
            rows,s=scan(list,p.builds,p)
            assert(count(rows)==0 and s.policy.buildLocks[body.id]==1)
            local result=bp.report(p.builds,raw,db,s,p)[1]
            assert(result.finished and result.adjust and not result.condition)
            assert(not conditioning.warning(require('build_growth').project(body,db,goalD)))
        """)

    def test_same_roster_reuses_holds_and_policy_or_stat_changes_release_them(self):
        self.vm.execute("""
            ready()
            local rows,s=scan(list,p.builds,p)
            assert(not hit and #rows==0 and s.buildReport[1].condition)
            rows,s=scan(list,p.builds,p)
            assert(hit and #rows==0 and s.buildReport[1].condition)
            p.buildTrain=false
            rows,s=scan(list,p.builds,p)
            assert(not hit and count(rows)==1)
            p.buildTrain=true
            body.baseStats,matter.baseStats={9999,9999,9999,9999,9999,9999},{9999,9999,9999,9999,9999,9999}
            rows,s=scan(list,p.builds,p)
            assert(not hit and count(rows)==1)
            body.baseStats=nil
            assert(not conditioning.assess(p,1,body,matter,db))
        """)

    def test_one_gap_over_nine_also_triggers_training(self):
        self.vm.execute("""
            ready()
            body.baseStats,matter.baseStats={9999,9999,9999,9999,9999,10},{9999,9999,9999,9999,9999,10}
            assert(conditioning.assess(p,1,body,matter,db))
            local locale=require("synth_locale")
            body.baseStats,matter.baseStats={100,100,100,100,100,500},{100,100,100,100,100,500}
            for _,lang in ipairs({'zh-Hans','zh-Hant','en','ja','ko','fr','de','it','es'}) do
                locale.set(lang)
                local r=assert(conditioning.assess(p,1,body,matter,db))
                assert(r.detail:find('10/10') and r.detail:find(tostring(r.condition.saving)))
            end
        """)


    def test_limits_use_rounded_total_and_the_actual_level_gate(self):
        self.vm.execute("""
            ready()
            local budget=require('build_seed_mode')
            local function fits(mode,ceiling,...)
                local gaps={...}
                local rows={}
                for i=1,6 do rows[i]={seeds=((gaps[i] or 0)+2)//3} end
                local count,largest,total=budget.count(rows)
                return budget.accepts(mode,count,largest,total,ceiling)
            end
            assert(fits('best',16,0,46) and fits('best',16,21,21,6))
            assert(not fits('best',16,49) and not fits('best',16,21,21,1,1,1))
            assert(fits('strict') and not fits('strict',16,1))
            assert(fits('ignore',nil,430,280,160))
            assert(not budget.accepts('strict',budget.count({})))
            -- Wisdom threshold 436. (900+528)/4 plus 54 is 411 and
            -- needs nine ordinary seeds. One less than 409 needs ten.
            body.baseStats={9999,9999,9999,9999,9999,900}
            matter.baseStats={9999,9999,9999,9999,9999,528}
            assert(require('build_inheritance').project(goalD,body,matter,p,1).rows[6].bonus==54)
            p.buildSeedMode='best'
            local rows,s=scan(list,p.builds,p)
            assert(#rows==0 and s.buildReport[1].condition.cost>0)
            p.buildTrain=false
            p.buildSeedMode='strict'
            rows,s=scan(list,p.builds,p)
            local r=s.buildReport[1]
            assert(#rows==0 and not hit and r.condition.cost==9 and not r.condition.blocked)
            local x,y=r.training[body.id],r.training[matter.id]
            assert(x and x>30 and x<100 and r.detail:find("≈"))
            body.level,matter.level=x,y or matter.level
            rows,s=scan(list,p.builds,p)
            assert(#rows==0 and not hit and s.buildReport[1].training[body.id]>x)
            body.baseStats[6]=1000
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and not hit)
            body.baseStats[6]=888
            p.buildSeedMode='best'
            rows,s=scan(list,p.builds,p)
            assert(#rows==0 and s.buildReport[1].condition.cost==10)
            p.buildSeedMode='ignore'
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and not hit)
        """)

    def test_resume_and_batch_cannot_bypass_a_new_strict_budget(self):
        self.vm.execute("""
            ready()
            p.buildSeedMode='ignore'
            local rows,s=scan(list,p.builds,p)
            assert(#rows==1)
            local selected=assert(Search.subset(s,rows))
            p.buildSeedMode='strict'
            assert(not B.prepare(selected,raw,'room',p))
            resume=rows
            rows,s=scan(list,p.builds,p)
            assert(#rows==0 and s.buildReport[1].condition)
            assert(s.buildReport[1].held[body.id] and s.buildReport[1].held[matter.id])
            local before=body.baseStats
            body.baseStats=nil
            local r=assert(conditioning.assess(p,1,body,matter,db))
            assert(r.condition.blocked and not r.condition.cost and not next(r.training))
            body.baseStats=before
            perfect()
            resume=nil
            rows,s=scan(list,p.builds,p)
            assert(s.policy.buildLocks[body.id]==1 and #rows==0)
        """)


class ConditioningSettingsTests(unittest.TestCase):
    def setUp(self):
        test_build_settings.BuildSettingsTests.setUp(self)

    def test_default_on_persisted_and_generation_checked(self):
        self.vm.execute("""
            local s=assert(store:read())
            assert(s.buildTrain and prefs.policy(s,db,{},{}).buildTrain)
            assert(not store:quota('@settings.buildTrain',1))
            assert(not store:setBuildTrain(false,s.generation-1))
            s=assert(store:setBuildTrain(false,s.generation))
            assert(not s.buildTrain and not store:read().buildTrain)
            assert(not prefs.policy(s,db,{},{}).buildTrain)
            assert(store:setBuildTrain(true,s.generation))
            assert(store:read().buildTrain and store:read().buildMaxPlus)
        """)
