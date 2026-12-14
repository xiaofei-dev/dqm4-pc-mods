"""Acquisition advice must remain sound when recipe search itself gives up."""
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class RecruitmentTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            function setup(data)
                if data then package.loaded.species_recipes=data end
                facts=require('species_recipes')
                db={species={}}
                for _,s in pairs(facts.species) do db.species[s[1]]={rank=s[3]} end
                annotate=require('species_recruit').annotate
            end
            function fixture(parents,target,needs,pedigree)
                local plan={manual=true,missing=1,needs=needs}
                local raw={monsters={},pedigree=pedigree or {},registered={}}
                for i,kind in ipairs(parents) do raw.monsters[i]={id='u'..i,kind=kind} end
                return {wantedRoute={goals={[target]=plan}},raw=raw,db=db,input={pairs={}}},plan
            end
            function verifyOption(m,text)
                for _,pkg in ipairs(m.options) do
                    local parts={}
                    for _,x in ipairs(pkg) do parts[#parts+1]=x.id..'='..x.count end
                    if table.concat(parts,' ')==text then return true end
                end
                return false
            end
            function mini(recipes,targetRank)
                local s={}
                for _,id in ipairs({'A','B','C','D','E','F','G','H','J','T','U','V'}) do
                    s[#s+1]={id,id:lower(),'G'}
                end
                if targetRank then s[10][3]=targetRank end
                setup({species=s,recipes=recipes})
            end
            function allow(s)
                local p=assert(require('parent_policy').copy({minLevel=10,maxPlus=99}))
                s.input.parentContext={policy=p,quota={},blocked={}}
                for i,m in ipairs(s.raw.monsters) do
                    m.protected=false;m.plus=0;m.unspent=0;m.level=20;m.skills={{id='tree',points=0}}
                    for j=1,i-1 do s.input.pairs[#s.input.pairs+1]={
                        a=s.raw.monsters[j].id,b=m.id,children={{species='G'}}} end
                end
                s.wantedRoute.rows={};s.wantedRoute.held={}
            end
            function counts(parts)
                local t={}
                for _,x in ipairs(parts) do t[x.id]=x.count end
                return t
            end
            function views(s)
                for id,row in pairs(db.species) do row.name=id end
                local opts={wantedEnabled=true,wantedSpecies={'T'}}
                local view=require('wanted_view')
                local reserve=view.reserves(s.raw,db,opts,s.wantedRoute)
                local detail=view.model(s.raw,db,opts,s.wantedRoute).rows[1]
                return reserve.rows,detail.sections
            end
        """)

    def test_actual_71684_metals_and_duplicate_quantities(self):
        self.lua.execute("setup()")
        facts = self.lua.globals().facts.species
        not_x = sorted(i for i, s in facts.items() if s[3] != "X")
        initial = random.Random(71684 + 100000).choices(not_x, k=200)
        self.lua.globals().pool = self.lua.table_from([facts[i][1] for i in initial])
        self.lua.execute("""
            local king,liquid,metal,dragon=facts.species[106][1],facts.species[23][1],
                facts.species[63][1],facts.species[534][1]
            for n=1,2 do
                local scan,plan=fixture(pool,dragon,{[king]=n})
                annotate(scan)
                local m=assert(plan.recruit).materials[1]
                assert(m.id==king and m.count==n and #m.options==3)
                assert(verifyOption(m,king..'='..n))
                assert(verifyOption(m,liquid..'='..(2*n)))
                assert(verifyOption(m,metal..'='..(4*n)))
                assert(not plan.recruit.targetMissing,'unknown pedigrees may directly supply the dragon')
            end
        """)

    def test_mixed_bundles_sum_shared_leaves_and_preserve_alternatives(self):
        self.lua.execute("""
            -- F <- C+D, C <- A+A, D <- A+B. A different source is E+E.
            mini({{6,false,3,4},{6,false,5,5},{3,false,1,1},{4,false,1,2},
                {1,false,6,5},{10,false,6,8}})
            local s,p=fixture({'H'},'T',{F=2})
            annotate(s)
            local m=p.recruit.materials[1]
            assert(p.recruit.targetMissing and m.count==2)
            assert(verifyOption(m,'F=2') and verifyOption(m,'E=4'))
            -- Limited lists may omit one equivalent route; verify any
            -- displayed bundle can actually build the stated number of F.
            for _,pkg in ipairs(m.options) do
                local q={}
                for _,x in ipairs(pkg) do q[x.id]=x.count end
                if not q.F and not q.E then
                    local c=math.max(0,2-(q.C or 0))
                    local d=math.max(0,2-(q.D or 0))
                    assert((q.A or 0)>=2*c+d and (q.B or 0)>=d)
                end
            end
        """)

    def test_unknown_pedigree_can_mate_with_future_carrier(self):
        self.lua.execute("""
            mini({{10,false,1,2,3,4},{8,false,5,6}})
            local s,p=fixture({'E','C','D'},'T',{H=1})
            annotate(s)
            assert(not p.recruit.targetMissing)
            -- Documented, unrelated parents remove that optimistic shortcut.
            local known={u1={'C','D'},u2={'C','D'},u3={'C','D'}}
            s,p=fixture({'E','C','D'},'T',{H=1},known)
            annotate(s)
            assert(p.recruit.targetMissing)
            -- A documented A+B carrier can pair with a future C+D carrier.
            known.u1={'A','B'}
            s,p=fixture({'E','C','D'},'T',{H=1},known)
            annotate(s)
            assert(not p.recruit.targetMissing)
        """)

    def test_rank_family_and_live_offers_are_optimistic_inputs(self):
        self.lua.execute("""
            mini({{3,'S','a','b'},{4,false,3,'b'},{10,false,4,4}})
            local s,p=fixture({'A','B'},'T',{D=2})
            s.raw.monsters[1].protected=true
            annotate(s)
            assert(not p.recruit,'even a protected, below-rank source precludes a hard shortage')
            s,p=fixture({'A'},'T',{D=2})
            s.input.pairs={{children={{species='D'}}}}
            annotate(s)
            assert(not p.recruit,'real offspring overrides a catalogue shortage')
            s,p=fixture({'A'},'T',{D=2})
            s.species={D={species='D'}}
            annotate(s)
            assert(not p.recruit,'native evidence survives removal of its pair from the shortlist')
            s,p=fixture({'A'},'T',{D=2})
            s.raw.registered.D=true
            annotate(s)
            assert(p.recruit.targetMissing,'an old book entry is not living stock')
        """)

    def test_quad_credits_only_available_individuals_and_rescans_after_manual_changes(self):
        self.lua.execute("""
            mini({{7,false,1,2,3,4},{10,false,7,8}})
            local s,p=fixture({'A','B','C','D','B'},'T',{G=1},
                {u1={'C','D'}})
            allow(s)
            -- A has two uses: it can supply the A slot or the C+D carrier.
            -- Current B is free; C is a favourite and D belongs to another route.
            s.raw.monsters[3].favorite=true
            s.wantedRoute.held.u4=true
            s.wantedRoute.rows={{a='u5',b='u4'}}
            annotate(s)
            local m=p.recruit.materials[1]
            local q=m.pedigree
            assert(#q.missing==1 and counts(q.missing).A==1)
            assert(counts(q.stock).A==1 and counts(q.stock).B==1)
            assert(s.wantedRoute.held.u1 and s.wantedRoute.held.u2 and not s.wantedRoute.held.u3)
            local newer,p2=fixture({'A','B','G'},'T',{G=1},{u3={'C','D'}})
            allow(newer)
            annotate(newer)
            assert(#p2.recruit.materials[1].pedigree.missing==0)
        """)

    def test_quad_counts_duplicates_across_copies_and_excludes_other_branch_reserves(self):
        self.lua.execute("""
            -- G needs A,A,B,B. Get two G, each from A+B offspring.
            mini({{7,false,1,1,2,2},{10,false,7,8}})
            local s,p=fixture({'E','A','B','A','B','F','B'},'T',{G=2},
                {u1={'B','A'},u6={'A','B'}})
            allow(s)
            p.supplyHolds={G={u1=true}};s.wantedRoute.held={u1=true,u6=true}
            s.input.parentContext.blocked.u4=true
            s.raw.monsters[5].party=true
            s.raw.monsters[7].skills={{id='rare',points=0}}
            s.input.parentContext.quota.rare=0
            annotate(s)
            local q=p.recruit.materials[1].pedigree
            local need=counts(q.missing)
            assert(need.A==2 and need.B==2 and #q.missing==2)
            local held=counts(q.stock)
            assert(held.A==1 and held.B==1 and held.E==1 and #q.stock==3)
        """)

    def test_quad_holds_are_visible_for_the_right_goal_and_ingredient(self):
        self.lua.execute("""
            mini({{7,false,1,2,3,4},{10,false,7,8}},'X')
            local s,p=fixture({'A','B','F','C'},'T',{G=1},{u3={'C','D'}})
            allow(s)
            p.supplyHolds={G={u1=true}}
            p.held={u1='G'}
            s.wantedRoute.held={u1=true,u4=true}
            for pass=1,2 do
                annotate(s)
                local rows=views(s)
                assert(#rows==3 and not p.held.u4)
                for i,row in ipairs(rows) do
                    assert(row.id=='u'..i and s.wantedRoute.held[row.id])
                    assert(p.held[row.id]=='G' and p.supplyHolds.G[row.id])
                    assert(row.cells[1].text=='T' and row.sections[3].text=='G')
                end
            end
        """)

    def test_proved_shortage_cannot_reserve_speculative_quad_materials(self):
        self.lua.execute("""
            mini({{10,false,1,2,3,4}},'X')
            local s,p=fixture({'A','B'},'T',{})
            allow(s)
            p.unresolved=true
            p.feasibility={impossible=true,minimumParents=4,availableParents=2}
            annotate(s)
            assert(not p.recruit and not next(s.wantedRoute.held))
            local rows,sections=views(s)
            assert(#rows==0 and sections[1].text:find('at least 4',1,true))
            p.feasibility={impossible=true,sourceMissing=true}
            p.held={u1='T'}
            p.supplyHolds={T={u1=true}}
            s.wantedRoute.held.u1=true
            annotate(s)
            local q=p.recruit.materials[1].pedigree
            assert(q.adviceOnly and #q.stock==2 and #q.missing==2)
            assert(not p.held.u2 and not s.wantedRoute.held.u2)
            rows,sections=views(s)
            assert(#rows==1 and rows[1].id=='u1')
            assert(sections[1].nextStep and sections[1].text:find('No known recipe chain',1,true))
            for _,part in ipairs(sections) do assert(not part.scoutGuide) end
            assert(sections[2].text:find('Current stock counted',1,true))
            assert(not sections[2].text:find('Reserved for this recipe',1,true))
            local locale=require('synth_locale')
            local seen={}
            for _,code in ipairs(locale.option('').values) do
                locale.set(code)
                local _,localized=views(s)
                local label=localized[2].text:match('([^\\n]+)A × 1')
                assert(label and not seen[label],code)
                seen[label]=true
            end
        """)

    def test_proved_missing_source_can_suggest_fixed_parents_without_planning(self):
        self.lua.execute("""
            mini({{10,false,7,7},{7,false,1,2}},'X')
            local s,p=fixture({'H'},'T',{})
            allow(s)
            p.unresolved=true
            p.feasibility={impossible=true,sourceMissing=true}
            annotate(s)
            local m=p.recruit.materials[1]
            assert(m.id=='G' and m.count==2 and verifyOption(m,'G=2') and verifyOption(m,'A=2 B=2'))
            assert(not next(p.needs) and not next(s.wantedRoute.held))
            local rows,sections=views(s)
            assert(#rows==0 and sections[1].nextStep and sections[1].text:find('No known recipe chain',1,true))
            for _,part in ipairs(sections) do assert(not part.scoutGuide) end
            assert(sections[2].text:find('G × 2',1,true) and sections[2].text:find('A × 2 + B × 2',1,true))
        """)

    def test_quad_existing_carriers_still_follow_pair_limits(self):
        self.lua.execute("""
            mini({{7,false,1,2,3,4},{10,false,7,8}})
            local s,p=fixture({'E','F'},'T',{G=1},{u1={'A','B'},u2={'C','D'}})
            allow(s)
            s.input.parentContext.policy.maxPointGap=20
            s.raw.monsters[2].unspent=100
            annotate(s)
            assert(#p.recruit.materials[1].pedigree.missing==2)
            assert(not (s.wantedRoute.held.u1 and s.wantedRoute.held.u2))
            s,p=fixture({'E','F'},'T',{G=1},{u1={'A','B'},u2={'C','D'}})
            allow(s)
            s.input.parentContext.policy.maxPointGap=20
            s.input.parentContext.policy.wantedIgnoreLimits=true
            s.raw.monsters[2].unspent=100
            annotate(s)
            assert(#p.recruit.materials[1].pedigree.missing==0)
            s,p=fixture({'E','F'},'T',{G=1},{u1={'A','B'},u2={'C','D'}})
            allow(s)
            s.input.pairs[1].children={{species='H'}}
            annotate(s)
            assert(#p.recruit.materials[1].pedigree.missing==2,
                'two recorded carriers offered no native G and cannot both be credited')
        """)

    def test_two_goals_cannot_credit_the_same_grandparent(self):
        self.lua.execute("""
            mini({{7,false,1,2,3,4},{10,false,7,5},{11,false,7,6}})
            local s,p=fixture({'A'},'T',{G=1})
            local other={manual=true,missing=1,needs={G=1}}
            s.wantedRoute.goals.U=other
            allow(s)
            annotate(s)
            local a=p.recruit.materials[1].pedigree
            local b=other.recruit.materials[1].pedigree
            assert(#a.stock+#b.stock==1 and #a.missing+#b.missing==7 and s.wantedRoute.held.u1)
        """)

    def test_purchase_advice_skips_stock_reserved_by_a_later_goal(self):
        self.lua.execute("""
            mini({{7,false,1,2,3,4},{10,false,7,5},{11,false,7,6}})
            local s,p=fixture({'A'},'T',{G=1})
            p.feasibility={impossible=true,sourceMissing=true}
            local other={manual=true,missing=1,needs={G=1}}
            s.wantedRoute.goals.U=other
            allow(s)
            annotate(s)
            local a=p.recruit.materials[1].pedigree
            local b=other.recruit.materials[1].pedigree
            assert(#a.stock==0 and #b.stock==1 and other.held.u1=='G' and not p.held)
        """)

    def test_gated_recipe_and_available_parents_not_promised_as_free(self):
        self.lua.execute("""
            mini({{5,false,1,1},{6,false,5,2},{10,false,6,2}})
            db.wantedGraph={gates={E={'A',20}}}
            local s,p=fixture({'B'},'T',{E=1,F=1})
            annotate(s)
            for _,m in ipairs(p.recruit.materials) do
                assert(#m.options==1)
                assert(verifyOption(m,m.id..'=1'))
            end
        """)

    def test_aliases_and_partial_or_incomplete_scans(self):
        self.lua.execute("""
            mini({{5,false,1,1},{10,false,5,2}})
            db.species.A=nil
            db.species.localA={rank='G',catalogId='A'}
            local s,p=fixture({'B'},'T',{E=1})
            s.onlyPairs=true
            annotate(s)
            assert(not p.recruit)
            s.onlyPairs=nil;s.resume={}
            annotate(s)
            assert(not p.recruit)
            s.resume=nil
            annotate(s)
            assert(verifyOption(p.recruit.materials[1],'localA=2'))
            s,p=fixture({'unknown kind'},'T',{E=1})
            annotate(s)
            assert(not p.recruit)
            s,p=fixture({},'T',{E=1})
            s.db=nil
            annotate(s)
            assert(not p.recruit)
            s,p=fixture({},'T',{E=1})
            p.manual=false
            annotate(s)
            assert(not p.recruit)
        """)


if __name__ == '__main__':
    unittest.main()
