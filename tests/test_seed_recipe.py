"""An exact pedigree must remain possible after each live substitution."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS
import test_seed_carrier


class SeedRecipeTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().src = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().tools = (SYNTH_SCRIPTS.parents[2] / "tools").as_posix()
        self.vm.execute("""
            package.path=tools..'/?.lua;'..src..'/?.lua;'..package.path
            recipe=require('build_seed_recipe')
            function reference(k,size,f,s)
                local goal={species=k,size=size,focus=f,secondary=s}
                local route=assert(require('build_seed_custom').solve(k,size,f,s))
                assert(route.low==0 and route.high==0)
                require('seed_routes').check(goal,route)
                return route
            end
        """)

    def test_four_grandparents_before_retaining_the_finished_species(self):
        self.vm.execute("""
            for _,entry in ipairs({{'大魔王ウルノーガ',85},{'邪神ニズゼルファ',100}}) do
                local k,cap=table.unpack(entry)
                local r=reference(k,'L',4,5)
                assert(r.primary==8 and r.secondary==6 and r.cap==cap)
                local fixed=0
                for _,s in ipairs(r.steps) do
                    if s.recipeParents then
                        fixed=fixed+1
                        local a,b=table.unpack(s.recipeParents)
                        assert(recipe.matches(s,{parents={b,a}}))
                        assert(not recipe.matches(s,{parents={}}))
                        assert(not recipe.matches(s,{parents={a,k}}))
                    end
                end
                assert(fixed==2)
            end
        """)

    def test_direct_recipe_and_final_four_ancestor_birth(self):
        self.vm.execute("""
            local direct=reference('ゴレオン将軍','S',5,2)
            local steps=direct.steps
            local last=steps[#steps]
            assert(steps[last.left].kind~=last.kind and steps[last.right].kind~=last.kind)
            local four=reference('グルゴーマ','S',5,4)
            steps=four.steps
            last=steps[#steps]
            assert(steps[last.left].recipeParents and steps[last.right].recipeParents)
            assert(four.primary==9 and four.secondary==9 and four.cap==70)
        """)

    def test_independent_ancestor_training_for_zero_shortfalls(self):
        self.vm.execute("""
            for _,target in ipairs({
                {'ほねリーダー','L',4,1},{'ガルーダ','L',2,6},
                {'インプ','S',5,6},{'ドラムゴート','S',2,5}
            }) do reference(table.unpack(target)) end
        """)

    def test_nested_mate_recipe_preserves_a_conditional_zero(self):
        self.vm.execute("""
            local goal={species='ふゆうじゅ',size='L',focus=4,secondary=1}
            local r=assert(require('build_seed_custom').solve(goal.species,'L',4,1))
            assert(r.low==0 and r.high<=3 and (r.high==0 or r.conditional))
            assert(r.primary==7 and r.secondary==5 and r.cap==5)
            require('seed_routes').check(goal,r)
        """)


class SeedCarrierClaimTests(unittest.TestCase):
    def test_valid_material_claim_never_hides_a_training_partner(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute("""
            local completed
            local function requested(claims,...)
                local ctx=snapshot(...)
                body.completed=completed
                ctx.policy.materialClaims=claims
                local s={raw=raw,db=db,claims=claims,buildReport={},byId=ctx.byId,
                    input={parentContext=ctx,pulse=function() end}}
                local ok=steps.apply(s,1,{rows={},held={}},{})
                assert(ctx.policy.materialClaims==claims and s.claims==claims)
                local task=ok and s.buildReport[1].seedTask
                return task and (task.seedInput or task.uid)
            end
            local held={[body.id]={trees={a=true,c=true}}}
            assert(requested(held)==mate)
            held[body.id].trees.other=true
            assert(not requested(held))
            strong.level=60
            assert(requested({[strong.id]={trees={other=true}}},strong)==strong.id)
            assert(requested({[strong.id]={trees={missing=true}}},strong)==mate)
            completed=true
            assert(not requested({[body.id]={trees={a=true}}}))
        """)

    def test_two_talent_target_keeps_the_held_third_reserve_on_transfer(self):
        test_seed_carrier.SeedCarrier.setUp(self)
        self.vm.execute("""
            b.skills={'a','b'}
            local ctx=snapshot(strong)
            local claims={[body.id]={trees={c=true}}}
            ctx.policy.materialClaims=claims
            local edge={a=body.id,b=strong.id,children={{species=target,rank='C',name='Time'}}}
            local s={raw=raw,db=db,claims=claims,buildReport={},byId=ctx.byId,
                input={parentContext=ctx,pairs={edge},pulse=function() end,
                       savePreviews=function() return function() end end}}
            local added
            local function verify(_,rows)
                local r=rows[1]
                assert(r.buildRequired.a and r.buildRequired.b and r.buildRequired.c)
                return rows
            end
            local function add(row) added=row end
            local function report() return {detail=''} end
            assert(steps.apply(s,1,{rows={},held={}}, {},verify,add,report))
            assert(added and added.seedStep==1 and added.buildRequired.c)
            assert(s.claims==claims and ctx.policy.materialClaims==claims)
        """)
