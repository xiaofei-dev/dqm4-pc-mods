"""Exercise real slot allocation with simulated, already validated parent offers."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class ReserveGrowthTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local planner=require('planner')
            local safety=require('parent_policy')
            function run(offers,minimum,locked,forced)
                local context={policy=assert(safety.copy({thresholds=minimum,maxPlus=100})),
                    stock={},originalById={}}
                local snapshot={smart=true,roster={},pairs={},ownedSpecies={},parentContext=context}
                local function add(id,talent,plus)
                    local m={id=id,level=100,plus=plus,kind='p',protected=false,skills={{id=talent,points=0}}}
                    context.originalById[id]=m
                    context.stock[talent]=(context.stock[talent] or 0)+1
                    snapshot.roster[#snapshot.roster+1]={id=id,species='p',level=100,plus=plus,
                        protected=false,skills={talent},allowed=plus<100}
                end
                for i,talent in ipairs(locked) do add(100+i,talent,100) end
                for i,options in ipairs(offers) do
                    add(2*i-1,'base',0)
                    add(2*i,'other',0)
                    snapshot.pairs[i]={a=2*i-1,b=2*i,children={{species=i,name='Child',rank=5}}}
                end
                function snapshot.resolveSkills(a,b,i)
                    local result={slots=1,skills={},profile={group={},preference={},targets={}}}
                    for j,id in ipairs(offers[i]) do
                        result.skills[j]={id=id,points=0,upgradeable=true}
                        result.profile.group[id]=3
                        result.profile.preference[id]=100-j
                    end
                    if forced and forced[i] then result.profile.required={[forced[i]]=true} end
                    return result
                end
                local rows,err=planner.plan(snapshot)
                assert(rows and #rows==#offers,err or 'missing eligible pair')
                local made={}
                for _,row in ipairs(rows) do
                    assert(#row.skills==1)
                    local id=row.skills[1]
                    made[id]=(made[id] or 0)+1
                end
                return made
            end
        """)

    def test_reassign_flexible_slots_and_count_protected_holders(self):
        self.lua.execute("""
            local offers={{'A','B'},{'A','C'},{'A','B'}}
            local held={'A','A','A','B','B','B','C'}
            local made=run(offers,{A=4,B=4,C=2},held)
            assert(made.A==1 and made.B==1 and made.C==1)
            -- The fourth A is already protected. Do not give it another
            -- slot at the expense of B, including across multiple passes.
            held[#held+1]='A'
            made=run(offers,{A=4,B=5,C=2},held)
            assert(not made.A and made.B==2 and made.C==1)
        """)

    def test_forced_copy_already_counts_and_paused_reserves_keep_original_choice(self):
        self.lua.execute("""
            local offers={{'A','B'},{'A','B'}}
            local held={'A','B'}
            local made=run(offers,{A=2,B=2},held,{'A'})
            assert(made.B==1 and made.A==1)
            made=run(offers,{},held)
            assert(made.A==2 and not made.B)
        """)

    def test_filter_finds_empty_final_tier_even_with_ingredients(self):
        self.lua.execute("""
            local items={{id='x',name='MP Booster III'},{id='y',name='MP Booster IV'}}
            local index={recipes={nextSkills={x={'y'}}}}
            local raw={monsters={{skills={{id='x'}}}}}
            local row=require('reserve_view').list(items,raw,{thresholds={y=8}},index).rows[1]
            assert(row.id=='y' and row.facets.owned and row.facets.missing and row.held==0)
        """)
