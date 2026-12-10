"""Cleanup can gain a pair without lowering either reserve or sacrificing a discovery."""
import unittest

import test_batch_combinations


class CleanupExchangeTests(unittest.TestCase):
    def setUp(self):
        test_batch_combinations.CombinationPairingTests.setUp(self)
        self.vm.execute("""
            for _,id in ipairs({'T','U'}) do
                db.skills[id]={name=id}
                db.maxPoints[id]=100
            end
            db.species.special={name='Unique',rank='X',innate='Plain'}

            function check(trees,links,expected,discovery,policy)
                local mons,allowed,required,before={},{},{},{}
                policy=policy or {thresholds={T=3}}
                for i,tree in ipairs(trees) do
                    local skills={}
                    for _,id in ipairs(tree) do
                        skills[#skills+1]={id,0}
                        before[id]=(before[id] or 0)+1
                        if id=='U' then policy.thresholds.U=3 end
                    end
                    mons[i]=mon(string.char(64+i),0,skills)
                end
                for edge in links:gmatch('%S+') do allowed[edge]=true end
                local exact=type(expected)=='string'
                if exact then
                    for edge in expected:gmatch('%S+') do required[edge]=true end
                end
                local function choices(a,b)
                    local edge=a..b
                    if not allowed[edge] then return {} end
                    return {edge==discovery and 'special' or 'rare'}
                end
                local scan,rows=search(mons,choices,policy)
                local stats=scan.filterCounts.pairStats
                assert(stats.planned==#rows and stats.unmatched.total==#mons-2*#rows)
                if not exact then assert(#rows==expected,'expected '..expected..' pairs, got '..#rows) end
                local reviewed=assert(Search.subset(scan,rows))
                assert(#reviewed==#rows)
                local used,stock={},{}
                for _,r in ipairs(reviewed) do
                    assert(not used[r.a] and not used[r.b])
                    used[r.a],used[r.b]=true,true
                    local edge=r.a..r.b
                    assert(allowed[edge] and (not exact or required[edge]), 'unexpected pair '..edge..' for '..expected)
                    required[edge]=nil
                    assert(r.species==choices(r.a,r.b)[1])
                    for _,id in ipairs(r.skills) do stock[id]=(stock[id] or 0)+1 end
                end
                assert(not next(required), 'incomplete plan for '..expected)
                for _,m in ipairs(mons) do
                    if not used[m.id] then
                        for _,s in ipairs(m.skills) do stock[s.id]=(stock[s.id] or 0)+1 end
                    end
                end
                for id,floor in pairs(policy.thresholds) do
                    assert((stock[id] or 0)>=math.min(floor,before[id] or 0),id)
                end
                local batch=require('batch')
                local job=assert(batch.prepare(reviewed,scan.raw,'room',scan.input.parentContext.policy))
                assert(batch.confirm(job,scan.raw,'room') and batch.recheck(job,scan.raw))
                if exact and not discovery then assert(stats.unmatched.total==0 and stats.withheld==0) end
            end
            function checkMulti(digits,links,count)
                local trees,policy={},{thresholds={}}
                for i=1,9 do
                    local id='T'..i
                    db.skills[id]={name=id}
                    db.maxPoints[id]=100
                    policy.thresholds[id]=2
                end
                for i,ids in ipairs(digits) do
                    trees[i]={}
                    for d in ids:gmatch('.') do table.insert(trees[i],'T'..d) end
                end
                check(trees,links,count,nil,policy)
            end
            function roster()
                return {{'T','U'},{'T','U'},{'T'},{'T'},{'Plain'},{'Plain'},{'U'},{'U'}}
            end
        """)

    def test_shared_floor_leaves_two_free_parents_with_an_unaffordable_direct_pair(self):
        # CD still appears individually viable, but AB spends the only spare T.
        self.vm.execute("""
            check({{'T'},{'T'},{'T'},{'T'},{'Plain'},{'Plain'}},
                  'AB CD EF CE DF','AB CE DF')
        """)

    def test_busy_partners_can_split_one_committed_pair(self):
        # After AB and CG, neither D nor H can pair without releasing EF.
        self.vm.execute("check(roster(),'AB CD EF GH CG DE FH','AB CG DE FH')")

    def test_busy_partners_can_split_two_committed_pairs(self):
        # The only feasible full matching needs the path D-E-F-I-J-H.
        self.vm.execute("""
            local mons=roster()
            mons[9],mons[10]={'Plain'},{'Plain'}
            check(mons,'AB CD EF GH CG DE FI HJ IJ','AB CG DE FI HJ')
        """)

    def test_more_pairs_must_not_replace_the_only_discovery(self):
        # The four-pair exchange is possible but loses the only new species.
        self.vm.execute("check(roster(),'AB CD EF GH CG DE FH','AB CG EF','EF')")

    def test_seven_parents_with_overlapping_talent_floors(self):
        # AB CD can become AB CG DF, but any legal three pairs are fine.
        self.vm.execute("""
            checkMulti({'42','126','125','613','145','72','41'},
                       'AB AE AG BC BD BE CD CE CG DE DF EG',3)
        """)

    def test_nine_parents_with_overlapping_talent_floors(self):
        # BE AC DI can become BE AI DH CG with one parent still unused.
        self.vm.execute("""
            checkMulti({'12','76','92','94','16','846','51','928','17'},
                       'AC AI BD BE BF CD CG DH DI EG FG GI',4)
        """)
