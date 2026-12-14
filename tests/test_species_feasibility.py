"""Ranch-wide bounds must be safe even when the executable search is cut short."""
import random
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class FeasibilityTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.lua.execute("""
            package.path=scripts..'/?.lua;'..package.path
            facts=require('species_recipes').species
            graph=require('species_route_graph')
            analyze=require('species_feasibility').analyze
            db={species={}}
            for _,s in pairs(facts) do db.species[s[1]]={rank=s[3]} end
            function name(i) return facts[i][1] end
            function ranch(pool,lv)
                local c={g=graph.build(db),level=30,cap=50,scan={db=db},live={},ancestry={},owned={}}
                for j,i in ipairs(pool) do
                    c.live[j]={id=j,kind=name(i),level=lv or 50,plus=0}
                end
                c.pulses=0
                c.pulse=function() c.pulses=c.pulses+1 end
                return c
            end
            function goal(c,i) return analyze(c,{name(i)})[name(i)] end
        """)

    def campaign(self, seed, size, targets, level=50):
        data = self.lua.globals().facts
        pool = random.Random(seed + 100000).choices(
            sorted(i for i, entry in data.items() if entry[3] != "X"), k=size
        )
        c = self.lua.globals().ranch(self.lua.table_from(pool), level)
        result = self.lua.globals().analyze(c, self.lua.table_from([data[i][1] for i in targets]))
        self.assertGreater(c.pulses, 10)
        return {i: result[data[i][1]] for i in targets}

    def test_total_deficit_does_not_disqualify_the_other_three_goals(self):
        group = self.campaign(1162482, 200, [526, 395, 384, 575])
        self.assertEqual([s.minimumParents for s in group.values()], [16, 40, 57, 262])
        self.assertEqual([k for k, s in group.items() if s.impossible], [575])
        self.assertEqual(group[575].availableParents, 200)

    def test_scarce_metal_chain_and_secondary_shortage(self):
        group = self.campaign(7252658, 200, [534, 380, 575, 432])
        self.assertEqual(group[575].minimumParents, 231)
        for target, source in ((534, 23), (380, 23), (575, 23), (432, 36)):
            info = group[target]
            self.assertTrue(info.impossible)
            self.assertEqual(info.shortageKind, self.lua.globals().name(source))
            self.assertEqual((info.shortageNeed, info.shortageHave), (2, 1))

    def test_existing_carriers_remove_only_the_shortage_they_bypass(self):
        data = self.lua.globals().facts
        choices = sorted(i for i, entry in data.items() if entry[3] != "X")
        pool = random.Random(7252658 + 100000).choices(choices, k=200)
        self.lua.globals().initial = self.lua.table_from(pool)
        self.lua.execute("""
            local c=ranch(initial)
            local function addCarrier(a,b)
                c.live[201]={id=201,kind=name(a),plus=10,level=50}
                c.ancestry[201]={name(a),name(b)}
            end
            -- The scarce metal chain belongs to #551. Simply inheriting
            -- #533 doesn't bypass it, but a known #533 x #551 parent does.
            addCarrier(533,519)
            assert(goal(c,534).impossible)
            addCarrier(533,551)
            assert(not goal(c,534).impossible)
            addCarrier(494,515)
            assert(not goal(c,432).impossible)
            addCarrier(432,380)
            assert(not goal(c,575).impossible)
            c.live[201],c.ancestry[201]=nil,nil
            assert(goal(c,575).impossible)
        """)

    def test_stalled_chiron_protects_only_required_stock_and_releases_superseded_inputs(self):
        self.lua.execute("""
            local guard=require('species_feasibility').protectStock
            local id=name(576)
            local function stalled(pool)
                local c,proof=ranch(pool),{}
                for _,m in ipairs(c.live) do
                    local list=c.owned[m.kind] or {}
                    list[#list+1]=m
                    c.owned[m.kind]=list
                end
                local f=analyze(c,{id},proof)[id]
                assert(not f.impossible)
                local d={manual=true,missing=1,feasibility=f,held={}}
                local info={held={},goals={[id]=d},rows={}}
                guard(c,info,{id},proof.minimumStock,function(r,k,u,s)
                    r.held[u],r.goals[k].held[u]=true,s
                end)
                return info
            end
            -- A paused branch with a spare copy of one final ingredient.
            local info=stalled({29,316,307,217,217})
            assert(info.held[1] and info.held[3] and info.held[4] and not info.held[5])
            assert(info.goals[id].held[4]==id)
            local seen=false
            require('species_routes').apply({pairs={{a=4,b=2},{a=2,b=4},{a=5,b=2}}},info,{
                plan=function(snapshot)
                    assert(#snapshot.pairs==1 and snapshot.pairs[1].a==5)
                    seen=true
                    return {}
                end,
                subset=function(_,rows) return rows,0 end
            })
            assert(seen)
            -- After manual breeding, the existing advanced ingredient
            -- removes the need to lock its earlier inputs again.
            info=stalled({29,316,307,217,217,120})
            assert(not info.held[1] and not info.held[3] and info.held[4] and not info.held[5])
        """)

    def test_required_stock_credits_existing_holds_and_never_steals_goal_pairs(self):
        self.lua.execute("""
            local c=ranch({29,29,29,29,29})
            local k=name(29)
            c.owned[k]={c.live[1],c.live[2],c.live[3],c.live[4]}
            local info={held={[5]=true},goals={},rows={{a=1,b=2,wantedTarget='a'}}}
            local minimum={}
            for _,id in ipairs({'a','b','c','d'}) do
                info.goals[id]={manual=true,missing=1,feasibility={},held={}}
                minimum[id]={[k]=1}
            end
            local function protect()
                require('species_feasibility').protectStock(c,info,{'a','b','c','d'},minimum,function(r,id,u,s)
                    assert(not r.held[u])
                    r.held[u],r.goals[id].held[u]=true,s
                end)
            end
            protect()
            assert(not info.held[3] and not info.held[4])
            minimum.b[k]=2
            protect()
            protect()
            assert(info.goals.b.held[3]=='b' and not info.held[4])
            assert(not info.held[1] and not info.held[2] and info.held[5])
            info.goals.c.feasibility.impossible=true
            info.goals.d.manual=false
            minimum.c[k],minimum.d[k]=3,3
            protect()
            assert(not info.held[4])
        """)

    def test_partial_is_limited_to_a_single_fixed_pair_with_one_available_side(self):
        self.lua.execute("""
            local c=ranch({29,316,307})
            local s=goal(c,576)
            assert(s.impossible and s.sourceMissing and s.partial)
            assert(not goal(c,575).partial)
            c=ranch({23})
            assert(not goal(c,576).partial)
            c=ranch({29,316,307,217})
            assert(not goal(c,576).impossible and not goal(c,576).partial)
        """)

    def test_rescan_after_three_batches_does_not_revive_an_unreachable_goal(self):
        self.lua.execute("""
            -- Seed 1162482, fourth scan. The first scan's numeric lower
            -- bound no longer exists because an entire branch has vanished.
            local c=ranch({410,484,573,531,548,566,560,326})
            for _,m in ipairs({
                {423,30,34,107},{551,30,34,397},{62,30,381,49},{429,30,270,429},
                {569,30,75,188},{561,30,335,568},{331,30,321,86},{469,30,366,469},
                {119,30,173,199},{553,30,554,59},{569,30,188,75},{562,30,460,555},
                {576,30,120,217},{532,10,524,532},{463,30,31,465},{152,30,506,422},
                {130,10,254,74},{488,30,479,129},{328,20,504,475},{449,10,439,365},
                {391,10,117,17},{355,10,325,234},{37,30,167,37},{604,30,565,604},
                {409,30,352,409},{435,30,166,435},{501,30,153,501},{30,30,30,558},
                {462,30,169,345},{425,20,18,327},{18,20,18,187},{481,20,533,499},
                {29,10,208,132},{364,10,175,495},{371,10,240,170}
            }) do
                local j=#c.live+1
                c.live[j]={id=j,kind=name(m[1]),plus=m[2],level=50}
                c.ancestry[j]={name(m[3]),name(m[4])}
            end
            local results=analyze(c,{name(526),name(395),name(384),name(575)})
            local s=results[name(575)]
            assert(s.impossible and s.sourceMissing and s.availableParents==43 and not s.minimumParents)
            for _,id in ipairs({526,395,384}) do assert(not results[name(id)].impossible) end
            c.scan.species={[name(575)]={}}
            assert(not goal(c,575).impossible,'a new native offer must invalidate old proof')
        """)

    def test_cap_forecast_tracks_training_and_never_proves_impossibility(self):
        group = self.campaign(5843286, 500, [380, 526, 486, 432])
        self.assertTrue(all(not s.impossible and s.minimumCap <= 50 for s in group.values()))
        group = self.campaign(4703459, 1000, [575, 526, 576, 534])
        self.assertFalse(any(s.impossible for s in group.values()))
        s = group[575]
        self.assertEqual((s.minimumCap, s.configuredCap, s.forecastLevel), (70, 50, 50))
        s = self.campaign(4703459, 1000, [575], 30)[575]
        self.assertEqual((s.minimumCap, s.forecastLevel), (35, 30))
        self.assertFalse(s.impossible)

    def test_four_grandparent_forecast_excludes_below_tier_family_births(self):
        # This independent 500-member pool has a verified path to #523 at
        # +60, but none at +59 when all offspring breed at level 50. Letting
        # A/S parents pick a G family birth incorrectly gave a +40 estimate.
        group = self.campaign(74229633, 500, [526, 523, 384, 380])
        focus = group[523]
        self.assertEqual((focus.forecastLevel, focus.configuredCap, focus.minimumCap), (50, 50, 60))
        self.assertEqual(focus.minimumParents, 17)
        self.assertFalse(any(s.impossible for s in group.values()))
        self.assertEqual(group[526].minimumCap, 30)
        self.assertEqual(group[384].minimumCap, 70)

    def test_credit_all_three_pedigree_splits_and_charge_same_individual_twice(self):
        self.lua.execute("""
            local c,checked=nil,0
            local function split(out,a,b,x,y)
                c=ranch({a,x,y})
                c.live[1].plus=10
                c.ancestry={{name(b),name(a)}}
                local s=goal(c,out)
                assert(not s.impossible and s.minimumParents<=3)
                c.live[3]=nil
                c.live[2].plus=10
                c.ancestry[2]={name(x),name(y)}
                s=goal(c,out)
                assert(not s.impossible and s.minimumParents<=2)
                checked=checked+1
            end
            for _,r in ipairs(require('species_recipes').recipes) do
                if r[5] then
                    split(r[1],r[3],r[4],r[5],r[6])
                    split(r[1],r[3],r[5],r[4],r[6])
                    split(r[1],r[3],r[6],r[4],r[5])
                end
            end
            assert(checked==66)
            assert(goal(ranch({494,515,509,314}),432).minimumParents==4)
            -- One individual is needed both as an existing carrier and to
            -- breed a second carrier. Only a distinct copy is a solution.
            c=ranch({509,314,3})
            c.ancestry[1]={name(494),name(515)}
            local s=goal(c,432)
            assert(s.impossible and s.shortageKind==name(509) and s.shortageNeed==2)
            c.live[3].kind=name(509)
            assert(not goal(c,432).impossible)
            -- Undocumented births may also already have the right parents.
            c.ancestry={}
            c.live[1].plus=1
            assert(not goal(c,432).impossible)
        """)

    def test_real_offers_protection_and_incomplete_data(self):
        self.lua.execute("""
            local c=ranch({23,3,4})
            c.scan.species={[name(23)]={}}
            assert(goal(c,106).impossible,'inheritance alone does not clone a parent')
            c.live[2].kind=name(23)
            c.live[2].protected=true
            c.live[2].level=1
            assert(not goal(c,106).impossible,'use the whole ranch, not eligible parents')
            c.live[2].kind=name(3)
            c.direct={[name(23)]={{a=2,b=3}}}
            assert(not goal(c,106).impossible,'an independent native recipe may add stock')
            c.direct=nil
            c.scan.species={[name(106)]={}}
            assert(not goal(c,106).impossible,'credit native evidence even after pruning')
            c.scan.species=nil
            c.scan.input={pairs={{a=2,b=3,children={{species=name(106)}}}}}
            assert(not goal(c,106).impossible)
            c.scan.input={}
            c.ancestry[1]={name(23),'unrecognized'}
            assert(not goal(c,106))
            c.ancestry={}
            c.live[1].kind='unrecognized'
            assert(not goal(c,106))
            c.live[1].kind=name(23)
            db.wantedGraph=c.g
            assert(not goal(c,106),'custom rules cannot be disproved using the catalogue')
        """)

    def test_forecast_applies_rank_ceiling_and_minimum_training_level(self):
        self.lua.execute("""
            -- Two +10 E parents can produce +30 C. That C offspring becomes
            -- a parent for the next step; the final child's plus is irrelevant.
            local c=ranch({63,63,63,63},100)
            for _,m in pairs(c.live) do m.plus=10 end
            assert(goal(c,106).minimumCap==30)
            -- B is capped at +50 even when the theoretical bonus is higher.
            -- Its grade ceiling must carry forward to the following step.
            c=ranch({23,23,144},100)
            for j=1,2 do c.live[j].plus=35 end
            assert(goal(c,33).minimumCap==50)
            c=ranch({63,63,63,63},1)
            local s=goal(c,106)
            assert(s.forecastLevel==30 and s.minimumCap==5)
            assert(c.live[1].level==1 and c.live[1].plus==0)
        """)
