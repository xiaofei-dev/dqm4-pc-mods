"""Replay the MP and special-recipe endgame routes through F6 and F9."""
import unittest

import test_build_peak


class GraduationRoutes(unittest.TestCase):
    def setUp(self):
        test_build_peak.PeakTests.setUp(self)
        self.vm.execute("""
            function checkBatch(rows,s)
                local job=assert(B.prepare(rows,raw,'room',s.policy))
                assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            end
            function mpBuild()
                db.species.D.catalogId='ロックちょう'
                db.species.D.rank='B'
                db.species.P.catalogId='ドラゴン'
                db.species.Q.catalogId='ももんじゃ'
                db.species.Z.catalogId='くさった死体'
                goalD.focus=2
                body.plus=50
                return goldPolicy()
            end
            function independent(goal,rank,stat,first,second)
                db.species.D.catalogId=goal
                db.species.D.rank=rank
                db.species.Q.catalogId=first
                db.species.Z.catalogId=second
                goalD.focus=stat
                matter.skills[2].id='a'
                local p=goldPolicy()
                body.plus=p.buildCaps[1].cap
                p.maxPlus=80
                return p
            end
        """)

    def test_waiting_reports_only_unavailable_noninnate_talents(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.skills={{id='a'},{id='extra'}}
            body.plus=10
            for _,flag in ipairs({'favorite','party','reserve','frozen'}) do
                if flag=='frozen' then p.blockedParents={[matter.id]=true} else matter[flag]=true end
                local rows,s=scan({body,matter},p.builds,p)
                local r=s.buildReport[1]
                assert(#rows==0 and r.held[body.id] and not r.held[matter.id])
                assert(r.detail:find('Talents needed: b',1,true) and not r.detail:find(' / c',1,true))
                matter[flag]=false
            end
        """)

    def test_four_partial_bodies_are_distinct_before_and_after_scan(self):
        self.vm.execute("""
            local p,list=goldPolicy(),{}
            for i=1,4 do
                p.builds[i]=goalD
                local m=known(mon('p'..i,'D','a','extra'))
                m.level=2
                list[#list+1]=m
            end
            local function check(n)
                local rows,s=scan(list,p.builds,p)
                local before,bound=bp.report(p.builds,raw,db,nil,p)
                local seen,assigned={},0
                for slot,r in pairs(s.buildReport) do
                    if r.body then
                        assert(not seen[r.body] and r.held[r.body])
                        assert(before[slot].body==r.body and before[slot].needsScan)
                        assert(bound.buildUnavailable[r.body]==slot)
                        seen[r.body],assigned=true,assigned+1
                    end
                end
                assert(assigned==n and #rows==0)
            end
            check(4)
            list[2].favorite=true
            check(3)
            p.blockedParents={p1=true}
            check(2)
        """)

    def test_young_founder_protects_all_three_distinct_families_until_training(self):
        self.vm.execute("""
            local p=goldPolicy()
            body.level,p.minLevel=17,24
            local list={body,nature,matter,mystery}
            local rows,s=scan(list,p.builds,p)
            local report=s.buildReport[1]
            assert(#rows==0 and report.note:find('24'))
            for _,m in ipairs({nature,matter,mystery}) do assert(report.held[m.id]) end
            body.level=24
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and rows[1].buildSlot==1)
            checkBatch(rows,s)
        """)

    def test_do_not_sacrifice_a_prepared_branch_while_its_complement_is_young(self):
        self.vm.execute("""
            local p=goldPolicy()
            matter.parents={'Q','Z'}
            nature.level=4
            for _,list in ipairs({{body,matter,nature},{body,nature,matter,mystery}}) do
                local rows,s=scan(list,p.builds,p)
                local report=s.buildReport[1]
                assert(#rows==0 and report.held[matter.id] and report.held[nature.id])
                local reports,bound=bp.report(p.builds,raw,db,s,p)
                local t=require('build_tree').project(raw,db,index,goalD,1,reports[1],bound)
                assert(t.remaining==2,t.text)
            end
            local kept,missing,_,families=P.sources(goalD,body,p.buildFamilies,{matter},p,1)
            assert(kept[1]==matter and #missing==1 and families[1]=='nature')
            nature.level=10
            local rows,s=scan({body,matter,nature},p.builds,p)
            assert(#rows==1 and s.buildReport[1].held[matter.id])
            checkBatch(rows,s)
        """)

    def test_magic_burst_roc_retains_species_and_reaches_seven_in_three_births(self):
        self.vm.execute("""
            local p=mpBuild()
            assert(P.catalogKey('D',p.buildFamilies)=='ロックちょう')
            assert(P.goalScore(goalD,p.buildFamilies)==7 and P.title(goalD,db):find('628'))
            offer=function(x,y)
                if lookup[x].kind=='D' or lookup[y].kind=='D' then return {'D'} end
                return {'Q'}
            end
            local rows,s=scan({body,nature,matter,mystery},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==2 and rows[1].species=='D')
            assert(s.buildReport[1].held[matter.id] and s.buildReport[1].held[mystery.id])
            local function remaining(s)
                local reports,bound=bp.report(p.builds,raw,db,s,p)
                return require('build_tree').project(raw,db,index,goalD,1,reports[1],bound).remaining
            end
            assert(remaining(s)==3)
            checkBatch(rows,s)
            body.parents={'D','P'}
            rows,s=scan({body,matter,mystery},p.builds,p)
            assert(#rows==1 and rows[1].buildSlot==1 and not rows[1].buildFinal)
            assert(remaining(s)==2)
            checkBatch(rows,s)
            matter.parents={'Q','Z'}
            rows,s=scan({body,matter},p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==7 and rows[1].buildFinal)
            assert(s.buildReport[1].detail:find('7/7'))
            assert(remaining(s)==1)
            checkBatch(rows,s)
            body.parents,body.grandparents={'D','Q'},{'D','P','Q','Z'}
            body.level,body.personality,body.size=1,'普通','L'
            rows,s=scan({body},p.builds,p)
            assert(#rows==0 and s.policy.buildLocks[body.id] and s.policy.buildAdjustments[body.id])
            assert(remaining(s)==0)
            body.personality,body.size=P.targetNature(2),'S'
            body.baseStats[2]=1
            local c=P.check(p,1,body)
            assert(c.strict and c.met and not c.breed and c.score==7)
            body.grandparents[4]='Q'
            assert(not P.check(p,1,body).met)
        """)

    def test_seven_points_permit_any_two_remaining_eligible_families(self):
        self.vm.execute("""
            local p=mpBuild()
            body.parents={'D','P'}
            for _,pair in ipairs({{'Q','Z'},{'Q','ドラキー'},{'ドラキー','Z'}}) do
                matter.parents=pair
                local rows,s=scan({body,matter},p.builds,p)
                assert(#rows==1 and rows[1].buildPeakScore==7)
                checkBatch(rows,s)
            end
            matter.parents={'Q','P'}
            local rows=scan({body,matter},p.builds,p)
            assert(#rows==0)
        """)

    def test_special_eight_points_need_two_independent_parents_and_training(self):
        self.vm.execute("""
            local p=independent('ギュメイ将軍','A',5,'シャドウパンサー','心眼たぬき')
            matter.plus,matter.parents,mystery.parents=50,{'Q','スライム'},{'Z','スライム'}
            local list={body,matter,mystery}
            local rows,s=scan(list,p.builds,p)
            local r=s.buildReport[1]
            assert(#rows==0 and r.replacement and r.held[matter.id] and r.held[mystery.id])
            assert(r.training[matter.id]==100 and r.training[mystery.id]==100)
            matter.level,mystery.level=100,100
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==8 and rows[1].buildFinal)
            assert(rows[1].a~=body.id and rows[1].b~=body.id)
            checkBatch(rows,s)
            matter.level=99
            assert(not B.prepare(rows,raw,'room',s.policy))
        """)

    def test_special_nine_points_must_still_reach_rank_cap(self):
        self.vm.execute("""
            local p=independent('ランディオル大帝','S',2,'エビルプリースト','キングレオ')
            matter.plus,matter.parents,mystery.parents=65,{'Q','ドラゴン'},{'Z','ダークドレアム'}
            local list={body,matter,mystery}
            local rows,s=scan(list,p.builds,p)
            assert(#rows==0 and s.buildReport[1].training[matter.id]==100)
            matter.level,mystery.level=100,100
            rows,s=scan(list,p.builds,p)
            assert(#rows==1 and rows[1].buildPeakScore==9 and rows[1].buildFinal)
            checkBatch(rows,s)
            body.parents={'Q','Z'}
            body.grandparents={'Q','ドラゴン','Z','ダークドレアム'}
            assert(P.check(p,1,body).met)
        """)

    def test_paused_improvement_does_not_consume_the_body_or_fake_a_lock(self):
        self.vm.execute("""
            local p=mpBuild()
            body.parents={'D','P'}
            matter.parents={'Q','Z'}
            p.buildMaxPlus=false
            local rows,s=scan({body,matter},p.builds,p)
            assert(#rows==0 and s.policy.buildAnchors[body.id] and not s.policy.buildLocks[body.id])
            p.buildMaxPlus=true
            rows,s=scan({body,matter},p.builds,p)
            assert(count(rows)==1 and rows[1].buildPeakScore==7)
        """)
