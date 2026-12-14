"""Scout only the still-uncovered slots and keep per-copy exclusions separate."""
import unittest

import test_scout_tracker
import test_species_routes


class ScoutShortages(unittest.TestCase):
    def test_catching_ancestor_covers_even_protected_descendant(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            local s=source({mon('1','A',30,true),mon('2','B',22),mon('3','D',22),mon('4','E',22)},
                {T={{'R','B'}},R={{'AA','CC'}},AA={{'A','D'}},CC={{'C','E'}}},{},{'T'})
            run(s)
            local plan=s.wantedRoute.goals.T
            assert(plan.needs.A==1 and plan.needs.C==1 and plan.reasons.A.counts.protected==1)
            for _,id in ipairs({'A','C','R'}) do s.db.species[id].catalogId='いっかくうさぎ' end
            local function guide()
                local g=require('wanted_view').scouting(s.raw,s.db,
                    {wantedEnabled=true,wantedSpecies={'T'}},s.wantedRoute)
                local counts={}
                for _,m in ipairs(g[1].advice.items) do
                    counts[m.kind]=(counts[m.kind] or 0)+m.count
                end
                return counts
            end
            local all=guide()
            assert(all.R==1 and not all.C and not all.A)
            -- Only the covered copy disappears if additional slots need A.
            plan.needs.A=3
            all=guide()
            assert(all.R==1 and not all.C and all.A==2)
        """)

    def test_party_member_does_not_override_optional_reason(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute("""
            raw.monsters={{id='1',kind=k,party=true,protected=true},{id='2',kind=k}}
            need(first,k,1)
            local p=route.goals[first]
            p.reasons={[k]={reserve=true}}
            p.unavailable={[k]=1}
            local function guide()
                local g=view.scouting(raw,db,settings,route)
                return g[1].advice.items
            end
            local items=guide()
            assert(#items==1 and items[1].mode=='optional' and items[1].count==1)
            p.reasons[k]={reserve=true,protected=true,counts={reserve=1,protected=1}}
            items=guide()
            assert(#items==1 and items[1].mode=='optional' and items[1].count==1)
            p.needs[k],p.unavailable[k]=2,2
            items=guide()
            assert(#items==2 and items[1].mode=='required' and items[1].count==1)
            assert(items[2].mode=='optional' and items[2].count==1)
            assert(raw.monsters[1].party and raw.monsters[1].protected)
        """)

    def test_standalone_view_does_not_spend_a_protected_subingredient(self):
        test_scout_tracker.ScoutTrackerTests.setUp(self)
        self.vm.execute("""
            local child,parent='キラーマシン','ヘルクラッシャー'
            local c={db=db,stock={[child]=1,[parent]=1},graph=require('species_route_graph').build(db),
                kindByUid={a=child,b=parent},monsters={{kind=child,id='a'},{kind=parent,id='b'}},
                registered={[child]=true},familyName=function() return 'family' end}
            need(first,k,1)
            local function guide()
                local answer=require('route_advice').next(c,route.goals[first],first)
                assert(not c.ledger)
                return answer
            end
            assert(guide().stockReady)
            for _,key in ipairs({'party','favorite','reserve','locked'}) do
                if key=='locked' then c.blocked={a=true} else c.monsters[1][key]=true end
                local a=guide()
                assert(a.items and #a.items==1 and a.items[1].kind==child and a.items[1].count==1)
                c.monsters[1][key],c.blocked=nil,nil
            end
            assert(guide().stockReady)
        """)
