"""Co-op reserves remain in force during an X route, including F9 review."""
import unittest

import test_x_goal_priority


class CoopXFloorTests(unittest.TestCase):
    def setUp(self):
        test_x_goal_priority.XGoalPriorityTests.setUp(self)
        self.vm.execute("""
            -- Synthetic IDs exercise the policy supplied by the catalogue,
            -- without relying on names, sorting or a hard-coded floor of 99.
            function coopScan(mons,thresholds,opts)
                opts=opts or {}
                local wanted=opts.ordinary and {} or {'ZX'}
                local rules=opts.intermediate and {ZX={{'Mid','C'}},Mid={{'A','B'}}} or {ZX={{'A','B'}}}
                local offers=opts.offers or {ab={opts.intermediate and 'Mid' or 'ZX'}}
                local fixture,raw=race(mons,rules,offers,wanted,nil,thresholds)
                local db,index=fixture.db
                if not opts.basic then
                    db.evolutions,db.recipeGroups,db.maxPoints={},{},{}
                    for _,m in ipairs(mons) do
                        for _,skill in ipairs(m.skills) do
                            db.skills[skill.id],db.maxPoints[skill.id]={name=skill.id},100
                        end
                    end
                    db.skills.free,db.maxPoints.free={name='free'},100
                    for _,sp in pairs(db.species) do sp.innate='free' end
                    index=assert(require('upgrade_plan').new(db))
                end
                local policy={wantedSpecies=wanted,thresholds=thresholds,
                    coopRare={r1=true,r2=true,r3=true,r4=true},maxPlus=3}
                local filter=assert(P.prepare(raw,policy))
                local s=nativeTalents(assert(P.begin(raw,db,index,fixture.children,fixture.readSkills,nil,filter)))
                assert((not not s.input.smart)==(not opts.basic))
                return s
            end
            function reviewed(s,minimum)
                local rows=run(s)
                assert(#rows==1 and rows[1].species=='ZX' and rows[1].wantedFinal,'expected one X unlock')
                verifyStock(s,rows,minimum)
                local checked=assert(P.subset(s,rows))
                assert(#checked==1 and checked[1].species=='ZX' and checked[1].wantedFinal)
                verifyStock(s,checked,minimum)
                return checked[1]
            end
        """)

    def test_four_protected_skills_block_final_and_intermediate_x_steps(self):
        self.vm.execute("""
            for _,basic in ipairs({false,true}) do
                for _,mid in ipairs({false,true}) do
                    local mons={carrier('a','A',{'r1','r2'}),carrier('b','B',{'r3','r4'})}
                    if mid then mons[3]=carrier('c','C',{'free'}) end
                    local s=coopScan(mons,{r1=99,r2=99,r3=99,r4=99},{basic=basic,intermediate=mid})
                    assert(#run(s)==0,'X route sacrificed a protected co-op talent')
                end
            end
        """)

    def test_three_coop_talents_take_the_slots_before_ordinary_minimums(self):
        self.vm.execute("""
            for _,basic in ipairs({false,true}) do
                local s=coopScan({carrier('a','A',{'A1','A2','A3'}),carrier('b','B',{'r1','r2','r3'})},
                    {A1=1,A2=1,A3=1,r1=99,r2=3,r3=1},{basic=basic})
                local r=reviewed(s,{r1=1,r2=1,r3=1})
                assert(#r.skills==3 and r.xReserveLoss.A1==1 and r.xReserveLoss.A2==1 and r.xReserveLoss.A3==1)
                assert(not r.xReserveLoss.r1 and not r.xReserveLoss.r2 and not r.xReserveLoss.r3)
            end
        """)

    def test_duplicate_is_blocked_until_surplus_or_manual_override_permits_it(self):
        self.vm.execute("""
            for _,floor in ipairs({99,2,1,0}) do
                local s=coopScan({carrier('a','A',{'r1','A1'}),carrier('b','B',{'r1','A2'})},{r1=floor})
                if floor>=2 then
                    assert(#run(s)==0,'two protected copies cannot fit on one offspring')
                else
                    local row=reviewed(s,floor==1 and {r1=1} or {})
                    assert(not row.xReserveLoss)
                end
            end
        """)

    def test_alternative_parent_preserves_a_duplicate_on_the_original(self):
        self.vm.execute("""
            for _,swap in ipairs({false,true}) do
                local mons={carrier('a','A',{'r1','A1'}),carrier('b','B',{'r1','A2'}),
                    carrier('c','B',{'r2','A3'})}
                if swap then mons[2],mons[3]=mons[3],mons[2] end
                local s=coopScan(mons,{r1=99,r2=99,A1=1,A2=1,A3=1},{offers={ab={'ZX'},ac={'ZX'}}})
                local row=reviewed(s,{r1=2,r2=1})
                assert(row.a~='b' and row.b~='b' and row.xReserveLoss)
            end
        """)

    def test_native_preview_missing_a_protected_skill_is_never_approved(self):
        self.vm.execute("""
            local s=coopScan({carrier('a','A',{'r1','A1'}),carrier('b','B',{'r2','A2'})},{r1=99,r2=99})
            function s.readSkills()
                return {slots=3,skills={{id='r1',points=0},{id='A1',points=0},{id='A2',points=0}}}
            end
            assert(#run(s)==0)
        """)

    def test_ordinary_pairing_does_not_gain_the_x_exception(self):
        self.vm.execute("""
            local function stock()
                return {carrier('a','A',{'A1','A2'}),carrier('b','B',{'r1','r2'})}
            end
            local floors={r1=99,r2=99,A1=1,A2=1}
            assert(#run(coopScan(stock(),floors,{ordinary=true}))==0)
            local row=reviewed(coopScan(stock(),floors),{r1=1,r2=1})
            assert(row.xReserveLoss and (row.xReserveLoss.A1 or row.xReserveLoss.A2))
            local relaxed=reviewed(coopScan(stock(),{}),{})
            assert(not relaxed.xReserveLoss)
        """)
