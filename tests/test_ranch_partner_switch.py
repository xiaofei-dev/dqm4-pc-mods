"""Replay ranch partner changes through F6, protected builds and F9."""

import unittest

import test_progressive_rework


class RanchPartnerSwitch(unittest.TestCase):
    def setUp(self):
        test_progressive_rework.Progressive.setUp(self)

    def metal_slime(self):
        # Replay the Lv.1 #3337f snapshot with simulated additional partners.
        self.vm.execute("""
            db.species.D.rank='E'
            db.species.D.catalogId='メタルスライム'
            db.species.Q.catalogId='ほうらい大王'
            db.species.Z.catalogId='ジャミ'
            db.species.P.catalogId='アンドレアル'
            local g=p.builds[1]
            g.focus,g.secondary,g.size=2,5,'S'
            p.minLevel,p.maxPlus=60,99
            body.kind,body.id,body.level,body.plus,body.personality='D','3337f',1,10,'勇敢'
            body.parents={'P','D'}
            body.grandparents={'ギガデーモン','P','ジャミ','D'}
            body.baseStats={422,321,306,410,419,358}
            local dual=require('build_dual')
            db.species.W={name='W',innate='plain',rank='A',catalogId='ミリエラ'}
            db.species.Z.rank='A'
            db=setmetatable({}, {__index=db})
            R.setCaps(p,db)
            local function sibling(id,kind,v)
                local m=known(mon(id,kind,'b','other'),{'ジャミ','ゴースト'},{'D','ドラゴン','ジャミ','ゴースト'})
                m.plus,m.level,m.personality,m.baseStats=70,100,'情熱家',v
                return m
            end
            weak=sibling('aa','Z',stats(240))
            strong=sibling('bb','W',{1416,695,400,456,754,604})
            wrong=sibling('cc','Q',stats(1350))
            function trial(list)
                local rows,s=scan(list,p.builds,p)
                return s.buildReport[1],rows,s
            end
            assert(P.goalScore(g,p.buildFamilies)==7 and dual.target(g,p.buildFamilies)==9)
            assert(P.score(2,body.parents,body.grandparents,p.buildFamilies)==7)
            assert(dual.score(g,body,p.buildFamilies)==6)
            assert(dual.predict(g,body,wrong,p.buildFamilies)==7)
            assert(dual.predict(g,body,strong,p.buildFamilies)==9)
            function offer(x,y)
                if x==body.id or y==body.id then return {'D'} end
                return {}
            end
            cache={}
        """)

    def test_dual_rework_replaces_blocked_advice_with_single_real_checkpoint(self):
        self.metal_slime()
        self.vm.execute("""
            local r,rows=trial({body,wrong,weak})
            assert(#rows==0 and r.body=='3337f' and r.condition.blocked and r.blockedSummary)
            assert(r.detail:find('3337f',1,true) and r.detail:find('9/9',1,true))
            assert(not next(r.training) and not r.held[wrong.id])
            local saved=body.completionToken
            for _,list in ipairs({{weak,body,wrong,strong},{strong,wrong,body,weak}}) do
                cache={}
                for i=1,2 do
                    local nextReport,nextRows,s=trial(list)
                    assert(hit==(i==2) and #nextRows==0 and not nextReport.condition)
                    assert(nextReport.body==body.id and s.policy.buildAnchors[body.id]==1)
                    assert(nextReport.held[strong.id] and not nextReport.held[weak.id] and not nextReport.held[wrong.id])
                    assert(nextReport.training[body.id]==100 and nextReport.estimatedLevels[body.id])
                    assert(not nextReport.detail:find('Train to level 60',1,true))
                    assert(body.completed and body.favorite and body.completionToken==saved)
                end
            end
            strong.baseStats[2]=120
            local stale=trial({strong,wrong,body,weak})
            assert(not hit and stale.condition.blocked)
        """)

    def test_prepared_branch_obeys_filters_and_live_locks(self):
        self.metal_slime()
        self.vm.execute("""
            p.maxPointGap,p.protectFavorite,p.protectTeam=0,true,true
            local original=strong
            for _,change in ipairs({{completed=true},{favorite=true,protected=true},
                {party=true,protected=true},{reserve=true,protected=true},
                {plus=100},{unspent=20},{parents={'D','D'}}}) do
                local candidate={}
                for k,v in pairs(original) do candidate[k]=v end
                for k,v in pairs(change) do candidate[k]=v end
                local r,rows=trial({candidate,weak,body})
                assert(#rows==0 and r.condition.blocked and not r.held[candidate.id])
            end
            p.blockedParents={[strong.id]=true}
            local r=trial({strong,weak,body})
            assert(r.condition.blocked and not r.held[strong.id])
            p.blockedParents=nil
            assert(trial({strong,weak,body}).held[strong.id])
        """)

    def test_unregistered_x_target_retains_its_unique_partner(self):
        self.metal_slime()
        self.vm.execute("""
            db.species.X={name='X',rank='X',catalogId='しんりゅう',innate='plain'}
            db.wantedGraph={rules={X={{'P','W'}}},rank={P=1,W=7,X=9},carriers={},outputs={'X'},group={},lineage={},special={},gates={}}
            p.wantedSpecies={'X'}
            local other=known(mon('tt','P','a','extra'))
            other.level=100
            function offer(a,b)
                if a==strong.id and b==other.id or b==strong.id and a==other.id then return {'X'} end
                return {}
            end
            local r,rows,s=trial({body,weak,strong,other})
            assert(#rows==1 and rows[1].wantedTarget=='X' and not rows[1].buildSlot)
            assert(r.condition.blocked and not r.held[strong.id])
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
        """)

    def test_max_level_native_rejections_do_not_hide_a_late_improving_pair(self):
        self.vm.execute("""
            local list={body}
            for i=1,43 do
                local m=known(mon(tostring(100+i),'Q','b','other'),matter.parents)
                m.level,m.baseStats=100,stats(i==43 and 520 or 610)
                list[#list+1]=m
            end
            function offer(x,y)
                if x==body.id or y==body.id then return {'D'} end
                return {}
            end
            local read,bad=native,0
            function native(x,y,k)
                local n=read(x,y,k)
                if x~='143' and y~='143' then n.slots=2;bad=bad+1 end
                return n
            end
            local rows,s=scan(list,p.builds,p)
            local r=s.buildReport[1]
            assert(bad==42 and count(rows)==1 and r.progress.after==59)
            assert(r.pair.a=='143' or r.pair.b=='143')
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            list[#list].completed=true
            assert(not B.recheck(job,raw))
        """)

    def test_impossible_cross_cannot_monopolize_a_second_slots_only_valid_partner(self):
        self.vm.execute("""
            local twin=known(mon('06','D','a','b','c'),body.parents,body.grandparents)
            twin.completed,twin.favorite,twin.protected=true,true,true
            twin.completionToken='abcdef0123456789'
            twin.level,twin.plus,twin.baseStats=100,body.plus,body.baseStats
            p.builds[1].reworkBest=80
            p.builds[2]={species='D',skills={'a','b','c'},focus=6,size='S',rework=twin.completionToken,redo={[twin.completionToken]=true},reworkBest=100}
            R.setCaps(p,db)
            local rows,s=scan({body,twin,matter},p.builds,p)
            local first,second=s.buildReport[1],s.buildReport[2]
            assert(first.condition.blocked and first.held[body.id] and not first.held[matter.id])
            assert(count(rows)==1 and rows[1].buildSlot==2 and second.progress.after==87)
            assert(second.pair.a==matter.id or second.pair.b==matter.id)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            assert(job.rows[1].reworkParent==twin.id)
            assert(body.completed and twin.completed)
        """)

    def test_intermediate_training_compares_actual_checkpoint_estimates(self):
        self.vm.execute("""
            -- Both young donors improve on 125 seeds. The adult at
            -- 164 must not take precedence over their training tasks.
            p.minLevel,p.builds[1].reworkBest=60,125
            matter.baseStats=stats(100)
            assert(cond.assess(p,1,body,matter,db).condition.blocked)
            local old=known(mon('04','Q','b','other'),matter.parents)
            old.level,old.baseStats=59,stats(250)
            local good=known(mon('05','Q','b','other'),matter.parents)
            good.level,good.baseStats=5,stats(300)
            local first,after=cond.trainingStage(p,1,body,old,db)
            local second,better=cond.trainingStage(p,1,body,good,db)
            assert(first==1 and second==1 and after==89 and better==32)
            for _,level in ipairs({5,60}) do
                good.level=level
                for _,list in ipairs({{body,matter,old,good},{good,old,body,matter}}) do
                    local rows,s=scan(list,p.builds,p)
                    local r=s.buildReport[1]
                    assert(count(rows)==0 and r.held[good.id] and not r.held[old.id])
                    assert(r.training[good.id]>level and not r.training[old.id])
                end
            end
        """)

    def test_low_level_body_can_claim_partner_rejected_by_previous_slot(self):
        self.metal_slime()
        self.vm.execute("""
            local twin={}
            for k,v in pairs(body) do twin[k]=v end
            twin.id,twin.completionToken='33380','abcdef0123456789'
            p.builds[1].reworkBest=100
            p.builds[2]={species='D',skills={'a','b','c'},focus=2,secondary=5,size='S',
                rework=twin.completionToken,redo={[twin.completionToken]=true}}
            R.setCaps(p,db)
            local first,rows,s=trial({body,strong,twin})
            local second=s.buildReport[2]
            assert(#rows==0 and first.condition.blocked and not (first.held or {})[strong.id])
            assert(second.held[strong.id] and second.training[twin.id]==100 and not second.condition)
            assert(s.policy.buildAnchors[body.id]==1 and s.policy.buildAnchors[twin.id]==2)
        """)

    def test_mixed_ranch_always_revalidates_only_eligible_improvement(self):
        self.vm.execute("""
            math.randomseed(33379)
            p.builds[1].reworkBest=100
            p.protectTeam,p.protectFavorite=true,true
            function offer(x,y)
                if x==body.id or y==body.id then return {'D'} end
                return {}
            end
            for i=1,40 do
                local list={body,matter}
                local chosen=tostring(200+i)
                matter.baseStats=stats(math.random(100,420))
                for n=1,math.random(4,11) do
                    local m=known(mon(tostring(300+n),'Q','b','other'),matter.parents)
                    m.level,m.baseStats=100,stats(950)
                    if n%4==0 then m.completed=true
                    elseif n%4==1 then m.favorite,m.protected=true,true
                    elseif n%4==2 then m.parents={'D','D'}
                    else m.reserve,m.protected=true,true end
                    table.insert(list,math.random(#list+1),m)
                end
                local mate=known(mon(chosen,'Q','b','other'),matter.parents)
                mate.level,mate.baseStats=100,stats(math.random(600,700))
                table.insert(list,math.random(#list+1),mate)
                local rows,s=scan(list,p.builds,p)
                local r=s.buildReport[1]
                assert(count(rows)==1 and r.progress.after<100 and (r.pair.a==chosen or r.pair.b==chosen))
                assert(B.prepare(rows,raw,'room',s.policy))
            end
        """)
