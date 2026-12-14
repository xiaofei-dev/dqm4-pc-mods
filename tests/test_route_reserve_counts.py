"""The route inventory spans the ranch, while unmatched counts span eligible adults."""
import unittest

import test_species_routes


class RouteReserveCountTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)

    def test_reserved_talents_block_every_remaining_partner(self):
        self.vm.execute("""
            -- B and F are reserved for routes with underlevel partners. Every
            -- spare has an offer with B. Two private talents on each spare
            -- would require four inheritance slots if paired with each other.
            for _,n in ipairs({1,2,30,65}) do
                local monsters={mon('a','A',5),mon('b','B'),mon('e','E',5)}
                local offers,minimum={},{}
                for i=0,n do
                    local id='p'..i
                    local m=mon(id,i==0 and 'F' or 'Spare')
                    m.skills={{id='t'..i,points=0},{id='u'..i,points=0}}
                    minimum['t'..i],minimum['u'..i]=1,1
                    monsters[#monsters+1]=m
                    offers['b'..id]={'Extra'}
                end
                local rules={X={{'A','B'}},Y={{'E','F'}}}
                local scan=source(monsters,rules,offers,{'X','Y'},nil,nil,nil,minimum)
                scan.filterCounts={}
                local rows=run(scan)
                local stats=scan.filterCounts.pairStats
                local u=stats.unmatched
                assert(#rows==0 and u.route==2 and u.total==n+2)
                assert(stats.reserve==n*(n+1)//2 and scan.reserveBlocks==nil)
                if n==1 then assert(u.busy==1 and u.loss==0)
                else assert(u.loss==n and u.busy==0) end
            end
        """)

    def test_one_compatible_partner_without_an_offer_is_not_a_proven_talent_loss(self):
        self.vm.execute("""
            local stock,minimum={},{}
            for i=1,65 do
                local m=mon('id'..i,'Spare')
                if i<65 then
                    m.skills={{id='t'..i,points=0},{id='u'..i,points=0}}
                    minimum['t'..i],minimum['u'..i]=1,1
                end
                stock[i]=m
            end
            local scan=source(stock,{},{},{},nil,nil,nil,minimum)
            scan.filterCounts={}
            assert(#run(scan)==0)
            local u=scan.filterCounts.pairStats.unmatched
            assert(u.none==65 and u.loss==0)
        """)

    def test_only_reserved_adults_are_withheld_from_cleanup(self):
        self.vm.execute("""
            local view=require('wanted_view')
            local wanted={'T1','T2','T3','T4'}
            for spare=0,2 do
                local monsters,rules,offers={},{},{}
                -- Four independent chains need 22 + 22 + 22 + 21 unique parents.
                -- Their first crosses require training. Trade one adult for a
                -- juvenile each time we add a spare, keeping 59 eligible adults.
                for j,target in ipairs(wanted) do
                    local n=j==4 and 21 or 22
                    local previous
                    for i=1,n do
                        local kind=target..'-'..i
                        local young=i<=7 or (i==8 and j<=spare)
                        monsters[#monsters+1]=mon(kind,kind,young and 5 or 40)
                        if i==1 then previous=kind
                        else
                            local out=i==n and target or 'step'..kind
                            rules[out]={{previous,kind}}
                            previous=out
                        end
                    end
                end
                -- Duplicate individuals of a required species can still be
                -- used in ordinary pairings once its single slot is filled.
                for i=1,spare do monsters[#monsters+1]=mon('idle'..i,'T1-22',40) end
                for i,a in ipairs(monsters) do
                    for j=i+1,#monsters do offers[a.id..monsters[j].id]={'Extra'} end
                end
                local scan=source(monsters,rules,offers,wanted)
                scan.filterCounts={}
                local rows=run(scan)
                local groups,total=view.reserveGroups(scan.raw,scan.db,wanted,scan.wantedRoute)
                local u=scan.filterCounts.pairStats.unmatched
                assert(#scan.eligible==59 and total==87 and #groups==4)
                for _,g in ipairs(groups) do assert(#g.members==(g.id=='T4' and 21 or 22)) end
                assert(u.route==59-spare and u.busy==spare%2)
                assert(#rows==spare//2 and u.total+2*#rows==59)
                for _,row in ipairs(rows) do
                    assert(not scan.wantedRoute.held[row.a] and not scan.wantedRoute.held[row.b])
                    assert(scan.byId[row.a].kind=='T1-22' and scan.byId[row.b].kind=='T1-22')
                end
            end
        """)
