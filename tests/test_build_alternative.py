"""Compare a fresh birth without authorizing it for the selected rebuild."""
import unittest

import test_build_seed_pairs


class FreshBirthTests(unittest.TestCase):
    def setUp(self):
        test_build_seed_pairs.SeedPairTests.setUp(self)
        self.vm.execute("""
            p.buildSeedMode,p.maxPlus='strict',99
            body.baseStats={9999,9999,9999,9999,9999,9999}
            weak.baseStats={9999,9999,9999,9999,9999,100}
            body.completed,body.favorite,body.protected=true,true,true
            body.completionToken='0123456789abcdef'
            p.builds[1].rework=body.completionToken
            p.builds[1].redo={[body.completionToken]=true}
            fresh=known(mon('07','D','a','extra'),{'D','P'})
            fresh.plus,fresh.level,fresh.baseStats=70,100,body.baseStats
            strong.plus,strong.level,strong.baseStats=70,100,body.baseStats
            function offer(x,y)
                if (x==body.id and y==weak.id or x==weak.id and y==body.id) or
                    (x==fresh.id and y==strong.id or x==strong.id and y==fresh.id) then
                    return {'D'}
                end
                return {}
            end
            list={body,weak,fresh,strong}
            function report()
                local rows,s=scan(list,p.builds,p)
                return s.buildReport[1],s,rows
            end
        """)

    def test_cache_and_f9_keep_original_authority_until_new_scan(self):
        self.vm.execute("""
            cache={}
            local r,s,rows=report()
            assert(not hit and r.condition.blocked and count(rows)==0)
            local alt=assert(r.freshAlternative)
            assert(uses(alt,fresh) and uses(alt,strong) and not s.buildPins[1])
            local token=body.completionToken
            assert(s.policy.builds[1].rework==token and p.builds[1].rework==token)
            assert(s.policy.buildAnchors[body.id]==1 and s.policy.buildBodies[1].id==body.id)
            assert(report().freshAlternative and hit)
            p.builds[1].fresh,p.builds[1].rework=token,nil
            local updated,nextScan,final=report()
            assert(not hit and not updated.freshAlternative and count(final)==1)
            assert(uses(updated.pair,fresh) and uses(updated.pair,strong))
            assert(nextScan.policy.builds[1].redo[token] and body.completed and body.favorite)
            assert(#assert(Search.subset(s,final))==0 and not B.prepare(final,raw,'room',s.policy))
            assert(B.prepare(final,raw,'room',nextScan.policy))
        """)

    def test_existing_ready_rebuild_and_unverified_body_never_suggest_replacement(self):
        self.vm.execute("""
            weak.baseStats=body.baseStats
            local r=report()
            assert(r.pair and uses(r.pair,body) and not r.progress and not r.freshAlternative)
            body.completionUnverified=true
            local unverified=report()
            assert(not unverified or not unverified.freshAlternative)
            table.remove(list,1)
            local missing=report()
            assert(not missing or not missing.freshAlternative)
        """)

    def test_no_native_match_on_original_compares_only_donors_free_after_holds(self):
        self.vm.execute("""
            local regular=offer
            function offer(x,y)
                if x==body.id or y==body.id then return {} end
                return regular(x,y)
            end
            local held=report()
            assert(held.held[strong.id] and not held.freshAlternative)
            weak.plus,weak.baseStats,strong.plus=70,body.baseStats,0
            local r=report()
            assert(not r.pair and r.held[weak.id] and uses(r.freshAlternative,strong))
        """)

    def test_native_species_talents_and_slot_limit_required(self):
        self.vm.execute("""
            local real,checked=native,0
            function native(x,y,k)
                local row=real(x,y,k)
                if x==fresh.id or y==fresh.id then
                    row.slots=2
                    checked=checked+1
                end
                return row
            end
            assert(not report().freshAlternative and checked>0)
            native=real
            fresh.skills[1].id='plain'
            assert(not report().freshAlternative)
            fresh.skills[1].id='a'
            local regular=offer
            function offer(x,y)
                if x==fresh.id or y==fresh.id then return {'P'} end
                return regular(x,y)
            end
            assert(not report().freshAlternative)
        """)

    def test_native_evolution_can_supply_the_final_talent(self):
        self.vm.execute("""
            body.skills[2].id,p.builds[1].skills[2]='high','high'
            strong.skills[1].id,strong.skills[1].points='low',100
            local r=report()
            assert(uses(r.freshAlternative,strong) and uses(r.freshAlternative,fresh))
        """)

    def test_strict_best_pedigree_and_enhancement(self):
        self.vm.execute("""
            strong.baseStats={9999,9999,9999,9999,9999,150}
            assert(seedCost(fresh,strong)==9 and not report().freshAlternative)
            p.buildSeedMode='best'
            assert(not report().freshAlternative)
            strong.baseStats=weak.baseStats
            assert(not report().freshAlternative)
            strong.baseStats=body.baseStats
            assert(report().freshAlternative)
            fresh.parents={'D','Z'}
            assert(not report().freshAlternative)
            fresh.parents={'D','P'}
            fresh.plus,strong.plus,fresh.level,strong.level=0,0,10,10
            assert(not report().freshAlternative)
        """)

    def test_no_theft_from_other_build_reserve_or_protected_monster(self):
        self.vm.execute("""
            p.thresholds={other=2}
            assert(not report().freshAlternative)
            p.thresholds=nil
            p.builds[2]=goal('D','a','b','c')
            local r,s=report()
            assert(not r.freshAlternative and uses(s.buildReport[2].pair,fresh))
            p.builds[2]=nil
            strong.completed=true
            assert(not report().freshAlternative)
        """)

    def test_progress_label_and_trainable_final_outrank_intermediate(self):
        self.vm.execute("""
            body.grandparents={'D','P','Q','Z'}
            body.baseStats={9999,9999,9999,9999,9999,1150}
            weak.baseStats[6]=76
            local r=report()
            assert(r.progress.before==71 and r.progress.after==25 and r.freshAlternative)
            local strategy=require('build_strategy')
            assert(r.short==strategy.words()[1] and r.status==r.short)
            assert(r.detail:find(strategy.step(r.progress),1,true))
            local trainee=known(mon('08','Q','b','other'),{'Q','Z'})
            trainee.baseStats={9999,9999,9999,9999,9999,71}
            local regular=offer
            function offer(x,y)
                if x==trainee.id and y==body.id or x==body.id and y==trainee.id then return {'D'} end
                return regular(x,y)
            end
            list[#list+1]=trainee
            local trained=report()
            assert(not trained.pair and not trained.progress and trained.training[trainee.id]==96)
            assert(not trained.condition.improving and trained.freshAlternative)
            -- Even when the only trainable final is the 41st donor.
            local original=offer
            function offer(x,y)
                if x==body.id and y:sub(1,1)=='1' or y==body.id and x:sub(1,1)=='1' then return {'D'} end
                return original(x,y)
            end
            for i=1,39 do
                local m=known(mon(tostring(100+i),'Q','b','other'),{'Q','Z'})
                m.level,m.baseStats=100,weak.baseStats
                table.insert(list,3,m)
            end
            local crowded=report()
            assert(not crowded.progress and crowded.training[trainee.id]==96 and crowded.freshAlternative)
        """)
