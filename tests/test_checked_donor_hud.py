"""A rejected preparation must not come back as an unverified field instruction."""
import unittest

import test_fresh_donor_chain


class CheckedDonorHud(unittest.TestCase):
    def setUp(self):
        test_fresh_donor_chain.NewCopyDonor.setUp(self)
        self.vm.execute("""
            f=tasks.forecast(raw,db,settings,{})
            f.policy,f.wantedRoute.buildPolicy,f.prefsGeneration=policy,policy,settings.generation
            function show(report)
                local claims,sections={},{}
                require("scout_builds").append(raw,db,policy,{}, {},claims,sections,true,{[3]=report})
                tracker.remember({search=f,rows={}},
                    {scoutClaims=claims,routeNotice={scouting=true,sections=sections}},true)
                return claims
            end
            function blocked()
                local m=only(tracker.remaining(raw,true,true))
                assert(m.uid==body.id and m.mateUid==mate.id and not m.replacement and not m.nextPair)
                assert(m.action:find(require("build_seed_mode").blocked(),1,true))
                assert(m.name==db.species[body.kind].name and m.portraitKind==body.kind)
            end
        """)

    def test_rejected_workshop_recipe_stays_rejected_during_relabel_without_holding_donors(self):
        self.vm.execute("""
            for _,options in ipairs({{loss=true},{reject=true},{edges={}}}) do
                local report,info=stage(options)
                assert(#info.rows==0 and report.guide.incompatible)
                local claims=show(report)
                local checked=claims.checkedBuilds[3]
                assert(checked.rejectedGuide and not checked.guide)
                assert(not claims.owners[x.id] and not claims.owners[y.id])
                blocked()
                locale.set("en")
                blocked()
                locale.set("zh")
            end
        """)

    def test_verified_result_replaces_advice_and_next_valid_pair_replaces_rejection(self):
        self.vm.execute("""
            show({body=body.id,condition=failed.condition})
            local before=only(tracker.remaining(raw,true,true))
            assert(before.replacement and before.portraitKind==x.kind)
            local rejected=stage({loss=true})
            assert(sync(rejected))
            blocked()
            local accepted=stage()
            assert(sync(accepted))
            local nextRow=only(tracker.remaining(raw,true,true))
            assert(nextRow.nextPair and nextRow.uid==x.id and nextRow.mateUid==y.id)
        """)


if __name__ == "__main__":
    unittest.main()
