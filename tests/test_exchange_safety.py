"""Regression tests for alternating paths after the full reserve check."""
import unittest

import test_batch_combinations


class ExchangeSafetyTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            exchange=require('pair_exchange')
            improve=exchange.improve
            function simulate()
                local roster,edges,policy={},{},{thresholds={}}
                local function add(id,...)
                    local skills={}
                    for _,t in ipairs({...}) do
                        db.skills[t]={name=t}
                        db.maxPoints[t]=100
                        skills[#skills+1]={t,0}
                    end
                    roster[#roster+1]=mon(id,0,skills)
                end
                for _,prefix in ipairs({'a','b'}) do
                    local t,u=prefix..'T',prefix..'U'
                    policy.thresholds[t],policy.thresholds[u]=3,3
                    for _,id in ipairs({'A','B'}) do add(prefix..id,t,u) end
                    for _,id in ipairs({'C','D'}) do add(prefix..id,t) end
                    for _,id in ipairs({'E','F'}) do add(prefix..id,'Plain') end
                    for _,id in ipairs({'G','H'}) do add(prefix..id,u) end
                    for edge in ('AB CD EF GH CG DE FH'):gmatch('%S+') do
                        edges[prefix..edge:sub(1,1)..prefix..edge:sub(2)]=true
                    end
                end
                for i=1,11 do
                    local p='h'..i
                    add(p..'A','Plain')
                    for j=1,(i<=8 and 3 or 1) do
                        add(p..j,'Plain')
                        edges[p..j..p..'A']=true
                        edges[p..'A'..p..j]=true
                    end
                end
                for i=#roster+1,73 do add('z'..i,'Plain') end
                local scan,rows=search(roster,function(a,b) return edges[a..b] and {'rare'} or {} end,policy)
                return scan,rows,edges
            end
        """)

    def test_trial_assignment_tracks_ordered_holders_and_fixed_births(self):
        self.vm.execute("""
            local mix=require('species_mix')
            local policy=require('synthesis_priorities')
            local known,stock={common=true},{common=3}
            local prefs=policy.normalize(nil)
            local layout=policy.layout(prefs,false)
            local trial=mix.exchangeAssigner(known,stock,nil,prefs,layout)
            local function edge(id,species)
                local e={a=id..'1',b=id..'2',children={}}
                for i,s in ipairs(species) do
                    e.children[i]={species=s,rank=2,score={coverage=i,retainedPlus=-i}}
                end
                return e
            end
            local a=edge('a',{'rare','common'})
            local b=edge('b',{'rare','third'})
            local c=edge('c',{'third','common'})
            local d=edge('d',{'rare','common'})
            local function check(edges,fixed)
                local original,counts=mix.assignBirths(edges,known,stock,fixed,nil,prefs,layout)
                local warm,totals=trial(edges,fixed)
                for _,e in ipairs(edges) do assert(original[e]==warm[e]) end
                for s,n in pairs(counts) do assert(totals[s]==n) end
                for s,n in pairs(totals) do assert(counts[s]==n) end
                return warm
            end
            local first=check({a,b,c},{})
            local preserved={first[a],first[b],first[c]}
            check({a,b,c},{})
            check({d,b,c},{})
            check({b,a,c},{})
            check({b,c},{rare=1})
            check({a,b,c},{third=1})
            check({a,b,c},{})
            assert(first[a]==preserved[1] and first[b]==preserved[2] and first[c]==preserved[3])
            -- Exhaust the same cache mid-trial and check both the current
            -- assignment and subsequent cold trials against a fresh solve.
            local budget
            for i=1,16 do
                local name,value=debug.getupvalue(trial,i)
                if name=='memo' then budget=value; break end
            end
            assert(budget.records[a])
            budget.remaining=1
            check({a,b,c},{rare=2})
            assert(budget.records==nil)
            check({d,b,c},{})
        """)

    def test_simulated_73_parents_with_20_occupied_partners(self):
        # Two repairable groups, eight stars with only one possible hub,
        # three isolated pairs and nineteen parents without any offer.
        self.vm.execute("""
            exchange.improve=function(s,rows) return rows,{added=0} end
            local original,old=simulate()
            assert(#old==17 and original.filterCounts.pairStats.unmatched.busy==20)
            exchange.improve=improve
            local scan,rows,edges=simulate()
            assert(#scan.eligible==73 and #rows==19 and scan.exchange.added==2)
            local stats=scan.filterCounts.pairStats
            assert(stats.planned==19 and stats.unmatched.busy==16 and stats.unmatched.total==35)
            local seen={}
            for _,r in ipairs(rows) do
                assert(edges[r.a..r.b] and not seen[r.a] and not seen[r.b])
                seen[r.a],seen[r.b]=true,true
            end
            local batch=require('batch')
            local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
            assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
        """)

    def test_unverified_replacements_do_not_leak_previews_or_rows(self):
        self.vm.execute("""
            for _,failure in ipairs({'missing','partial','different','duplicate'}) do
                exchange.improve=function(s,rows,ids,edges,routed,review)
                    local original=s.projections[rows[1].a]
                    local function rejected(scan,plan)
                        assert(scan.projections[rows[1].a]==original)
                        local checked=assert(review(scan,plan))
                        if failure=='missing' then return nil,'preview unavailable' end
                        if failure=='partial' then table.remove(checked)
                        elseif failure=='different' then checked[1].species='child'
                        else checked[2]=checked[1] end
                        return checked
                    end
                    local result,x=improve(s,rows,ids,edges,routed,rejected)
                    assert(x.reviews>0 and x.reviews<=12 and result==rows)
                    assert(s.projections[rows[1].a]==original)
                    return result,x
                end
                local scan,rows=simulate()
                assert(#rows==17 and #assert(Search.subset(scan,rows))==17)
            end
        """)

    def test_preserves_a_pinned_pair_and_a_held_individual(self):
        self.vm.execute("""
            exchange.improve=function(s,rows,ids,edges,routed,review)
                for _,r in ipairs(rows) do
                    if r.a=='aE' then
                        assert(r.b=='aF')
                        r.wantedTarget='rare'
                        routed[r.a],routed[r.b]=true,true
                    end
                end
                routed.bD=true
                return improve(s,rows,ids,edges,routed,review)
            end
            local scan,rows=simulate()
            assert(#rows==17 and scan.exchange.added==0)
            for _,r in ipairs(rows) do
                assert(r.a~='bD' and r.b~='bD')
                if r.a=='aE' then assert(r.b=='aF' and r.wantedTarget=='rare') end
            end
        """)

    def test_rank_first_and_enhancement_loss_both_block_a_trade(self):
        self.vm.execute("""
            for _,kind in ipairs({'rank','enhancement'}) do
                exchange.improve=function(s,rows,ids,edges,routed,review)
                    if kind=='rank' then
                        s.input.priorities={'rank','discovery','enhancement','diversity','talents'}
                    end
                    for _,e in ipairs(edges) do
                        if ids[e.a]:sub(2)=='D' or ids[e.a]:sub(2)=='F' then
                            local c=e.children[1]
                            if kind=='rank' then
                                e.children={{species='child',name='Low',rank=1,score=c.score}}
                            else
                                e.children={{species=c.species,name=c.name,rank=c.rank,
                                    score={retainedPlus=-1,usablePlus=0}}}
                            end
                        end
                    end
                    return improve(s,rows,ids,edges,routed,review)
                end
                local scan,rows=simulate()
                assert(#rows==17 and scan.exchange.added==0,kind)
            end
        """)

    def test_real_route_and_unmatched_parents_share_one_batch(self):
        self.vm.execute("""
            db.species.wish={name='Wish',rank='X',innate='Plain',catalogId='ケイローン'}
            local mons={}
            for i=1,6 do mons[i]=mon(tostring(i),0,{{'Plain',0}}) end
            local offers={['12']={'wish'},['34']={'rare'}}
            local scan,rows=search(mons,function(a,b) return offers[a..b] or {} end,{wantedSpecies={'wish'}})
            assert(#rows==2 and rows[1].wantedTarget=='wish' and rows[1].wantedFinal)
            assert(scan.filterCounts.pairStats.unmatched.total==2)
            assert(#assert(Search.subset(scan,rows))==2)
        """)

    def test_move_a_discovery_between_unchanged_pairs_to_free_a_partner(self):
        self.vm.execute("""
            local roster={}
            for _,id in ipairs({'T','U'}) do db.skills[id]={name=id}; db.maxPoints[id]=100 end
            for _,id in ipairs({'NewA','NewB','NewC'}) do
                db.species[id]={name=id,rank='X',innate='Plain'}
            end
            local trees={{'T','U'},{'T','U'},{'T'},{'T'},{'Plain'},{'Plain'},{'U'},{'U'},{'Plain'},{'Plain'}}
            for i,ids in ipairs(trees) do
                local skills={}
                for _,id in ipairs(ids) do skills[#skills+1]={id,0} end
                roster[i]=mon(string.char(64+i),0,skills)
            end
            local edges={AB={'NewA','rare'},CD={'NewA','NewC'},EF={'NewB'},GH={'NewA','NewB'},
                CG={'rare','NewC'},DE={'NewB'},FI={'NewB'},HJ={'NewA'},IJ={'NewA','NewC'}}
            local scan,rows=search(roster,function(a,b) return edges[a..b] or {} end,{thresholds={T=3,U=3}})
            assert(#rows==5 and scan.exchange.reassigned>0)
            local kinds={}
            for _,r in ipairs(rows) do
                local offered=false
                for _,id in ipairs(edges[r.a..r.b]) do if id==r.species then offered=true end end
                assert(offered)
                kinds[r.species]=true
            end
            assert(kinds.NewA and kinds.NewB and kinds.NewC and kinds.rare)
            local batch=require('batch')
            local job=assert(batch.prepare(rows,scan.raw,'room',scan.input.parentContext.policy))
            assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
        """)
