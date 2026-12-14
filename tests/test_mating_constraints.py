"""Forecast recipe gates and apply parent protection to each live roster."""
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class MatingConstraintTests(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            G=require('species_route_graph')
            P=require('pair_search')
            local data=require('species_recipes').species
            function name(i) return data[i][1] end
            function catalogue(ids)
                local db={species={},skills={}}
                for _,i in ipairs(ids) do
                    local s=data[i]
                    db.species[s[1]]={name=s[1],rank=s[3]}
                end
                return db
            end
            function parent(uid,i,plus,level)
                return {id=uid,kind=name(i),nickname='',level=level or 10,plus=plus or 0,
                    protected=false,unspent=0,skills={{id='t',points=0},{id='u',points=0}}}
            end
            function search(db,target,stock,offers,settings,ancestry,registered,recovery)
                local raw={monsters=stock,registered=registered or {},pedigree=ancestry or {},saveKey='same-slot'}
                for _,m in ipairs(stock) do raw.registered[m.kind]=true end
                settings=settings or {}
                settings.maxPlus=settings.maxPlus or 100
                settings.wantedEnabled,settings.wantedSpecies=true,{name(target)}
                settings.overrides,settings.quotasPaused={},true
                settings.priorities={'rank','discovery','enhancement','talents','diversity'}
                local policy=assert(require('synthesis_settings').policy(settings,db,{}))
                local context=assert(P.prepare(raw,policy))
                local function choices(a,b)
                    if recovery then
                        assert((a==recovery.a and b==recovery.b) or (a==recovery.b and b==recovery.a))
                    end
                    for _,id in ipairs({a,b}) do
                        local m=context.byId[id]
                        assert(settings.protectFavorite==false or not m.favorite,'queried favourite '..id)
                    end
                    return offers[a..b] or offers[b..a] or {}
                end
                local function skills() return {slots=2,skills={{id='t',points=0},{id='u',points=0}}} end
                local s=assert(P.begin(raw,db,nil,choices,skills,nil,context))
                if recovery then
                    assert(P.restrict(s,{recovery}))
                    s.resume=true
                end
                for _=1,100 do
                    local done,rows=P.step(s,100,0.10)
                    assert(done~=nil,tostring(rows))
                    if done then return s.wantedRoute and s.wantedRoute.goals[name(target)],s.wantedRoute,rows end
                end
                error('search stalled')
            end
            function quad(plus)
                -- Estark needs these four grandparents. The game's two
                -- current offers are stubbed independently of the grammar.
                local db=catalogue({432,494,515,509,314,576,120,384})
                local stock={parent('a',494,plus,100),parent('b',515,plus,100),
                             parent('c',509,plus,100),parent('d',314,plus,100)}
                return db,stock
            end
        """)

    def test_mating_bonus_level_boundaries_and_newborn_grade_caps(self):
        self.vm.execute("""
            for _,case in ipairs({{10,10,1},{10,19,1},{10,20,2},{49,50,8},
                    {50,50,10},{59,60,10},{60,60,12},{99,100,18},{100,100,20}}) do
                local a,b={level=case[1],plus=7},{level=case[2],plus=11}
                assert(G.plus(a,b,10)==11+case[3] and G.plus(b,a,10)==11+case[3])
            end
            local young={level=1,plus=5}
            assert(G.plus(young,young,50)==15 and young.level==1 and young.plus==5)
            assert(G.plus({level=100,plus=85},{level=100,plus=85},10)==100)
            local g={rank={}}
            for rank,cap in ipairs({3,5,10,20,35,50,70,85,100}) do
                g.rank.child=rank
                assert(G.birth(g,'child',100)==cap and G.birth(g,'child',cap-1)==cap-1)
            end
        """)

    def test_identical_kind_gates_do_not_block_a_different_fixed_recipe(self):
        self.vm.execute("""
            local g=G.build(catalogue({294,4,327,15,355,3,363,40,317,29,316}))
            for _,r in ipairs({{294,4,2},{327,15,5},{355,3,3},{363,40,5},{317,29,20}}) do
                local out,a,minimum=name(r[1]),name(r[2]),r[3]
                assert(not G.permits(g,out,a,a,minimum-1) and G.permits(g,out,a,a,minimum),out)
            end
            assert(G.permits(g,name(317),name(29),name(316),1))
            assert(G.permits(g,name(317),name(316),name(29),1))
        """)

    def test_train_a_future_killing_machine_then_require_the_live_offer(self):
        self.vm.execute("""
            local db=catalogue({29,132,208,307,317,120})
            local settings={minLevel=30,protectMaxPlus=true}
            local original=parent('a',29,0,50)
            local rex=parent('r',307,0,50)
            local x,y=parent('x',132,0,50),parent('y',208,0,50)
            local goal,plan,rows=search(db,120,{original,rex,x,y},{xy={name(29)}},settings)
            assert(not goal.manual and goal.missing==0 and goal.gateTraining[name(29)]==50)
            assert(#rows==1 and rows[1].species==name(29) and plan.held.a and plan.held.r)
            local step
            for _,r in ipairs(goal.branches) do if r.out==name(317) then step=r end end
            assert(step.gateKind==name(29) and step.gateLevel==50 and not goal.gateTrainingById)
            local newborn=parent('n',29,10,40)
            goal,plan,rows=search(db,120,{original,rex,newborn},{},settings)
            assert(goal.manual and goal.blockers.training and #rows==0)
            assert(goal.gateTrainingById.n==50 and not goal.gateTrainingById.a)
            assert(plan.held.a and plan.held.n and plan.held.r and goal.minLevel==30)
            newborn.level=50
            goal,plan,rows=search(db,120,{original,rex,newborn},{},settings)
            assert(#rows==0 and not goal.gateTrainingById)
            goal,plan,rows=search(db,120,{original,rex,newborn},{an={name(317)}},settings)
            assert(#rows==1 and rows[1].species==name(317) and not goal.gateTraining)
            goal,plan,rows=search(db,120,{rex,parent('b',317,20,50)},{rb={name(120)}},settings)
            assert(#rows==1 and rows[1].wantedFinal)
        """)

    def test_recover_a_gated_route_only_with_the_confirmed_pair_and_child(self):
        self.vm.execute("""
            local db=catalogue({29,132,208,307,317,120})
            local pair={a='x',b='y',species=name(29),wantedTarget=name(120)}
            local stock={parent('a',29,0,50),parent('r',307,0,50),parent('x',132,0,50),
                parent('y',208,0,50),parent('z',208,0,50)}
            local function recover(offers)
                local goal,_,rows=search(db,120,stock,offers,{minLevel=30},nil,nil,pair)
                return rows,goal
            end
            local rows,goal=recover({xy={name(208),name(29)},xz={name(29)}})
            assert(#rows==1 and rows[1].a=='x' and rows[1].b=='y')
            assert(rows[1].species==name(29) and rows[1].wantedTarget==name(120))
            assert(goal.gateTraining[name(29)]==50)
            rows=recover({xy={name(208)},xz={name(29)}})
            assert(#rows==0)
            table.remove(stock,4)
            rows=recover({xz={name(29)}})
            assert(#rows==0)
        """)

    def test_a_s_x_fill_b_family_slots_in_both_orders_without_promotion(self):
        self.vm.execute("""
            local g=G.build(catalogue({10,11,307,317,120,576}))
            local out,dragon=name(307),name(10)
            for _,i in ipairs({317,120,576}) do
                local material=name(i)
                assert(G.permits(g,out,dragon,material,1) and G.permits(g,out,material,dragon,1))
            end
            assert(not G.permits(g,out,dragon,name(11),35))
            assert(G.permits(g,out,dragon,name(11),36))
        """)

    def test_high_rank_material_satisfies_b_slot_on_a_future_dragon_family_step(self):
        self.vm.execute("""
            -- A new G dragon and the material parent must make Battle
            -- Rex (307), leaving Killing Machine 2 for the final birth.
            for _,i in ipairs({217,536,576,11}) do
                local db=catalogue({10,14,15,317,307,120,i})
                local stock={parent('a',14),parent('b',15),parent('p',i),parent('k',317)}
                local goal,plan,rows=search(db,120,stock,{ab={name(10)}})
                if i==11 then
                    assert(goal.missing>0,'two low-rank parents cannot reach B at +2')
                else
                    assert(goal.missing==0 and goal.remaining==3 and goal.ready==1,name(i))
                    assert(plan.held.p and plan.held.k and #rows==1 and rows[1].wantedTarget==name(120))
                end
            end
        """)

    def test_machine_route_checks_future_plus_19_20_and_alternate_fixed_parents(self):
        self.vm.execute("""
            -- Two Proto Killers give one new Killing Machine at +1. At
            -- level 10 its next mating adds one to the higher parent's plus.
            local function trial(partner,plus,complete)
                local db=catalogue({271,29,316,317,307,120})
                local stock={parent('a',271),parent('b',271),parent('p',partner,plus),parent('r',307)}
                local goal,route,rows=search(db,120,stock,{ab={name(29)}})
                assert(goal.missing==0 and goal.remaining==3 and goal.ready==1)
                assert(#rows==1 and rows[1].wantedTarget==name(120) and rows[1].species==name(29))
                assert(route.held.p and route.held.r)
                if complete then assert(not goal.gateTraining)
                else assert(goal.gateTraining[name(29)]==20,'+19 at level 10 needs additional training') end
            end
            trial(29,18,false)
            trial(29,19,true)
            trial(316,0,true)
        """)

    def test_four_grandparents_choose_usable_plus_85_carriers_unless_rare_limits_are_waived(self):
        self.vm.execute("""
            local db,stock=quad(85)
            local options={name(576),name(120)}
            local g=G.build(db)
            local plus=G.plus(stock[1],stock[2],10)
            assert(G.birth(g,name(576),plus)==100 and G.birth(g,name(120),plus)==85)
            local goal,plan,rows=search(db,432,stock,{ab=options,cd=options},{protectMaxPlus=true})
            assert(goal.missing==0 and goal.remaining==3 and goal.ready==2 and #rows==2)
            for _,row in ipairs(rows) do
                assert(row.species==name(120) and row.wantedTarget==name(432))
                assert(plan.pedigreePins[row.a] and plan.pedigreePins[row.b])
            end
            require('species_routes').forgetRoutes(db)
            goal,plan,rows=search(db,432,stock,{ab=options,cd=options},{protectMaxPlus=true,wantedIgnoreLimits=true})
            assert(goal.ready==2 and #rows==2)
            for _,row in ipairs(rows) do
                assert(row.species==name(576) and row.wantedTarget==name(432))
                assert(plan.pedigreePins[row.a] and plan.pedigreePins[row.b])
            end
        """)

    def test_no_penalty_for_possible_plus_100_in_a_later_generation(self):
        self.vm.execute("""
            local db,stock=quad(70)
            local options={name(576),name(120)}
            local goal,plan,rows=search(db,432,stock,{ab=options,cd=options},{protectMaxPlus=true})
            assert(G.plus(stock[1],stock[2],10)==90)
            assert(goal.ready==2 and #rows==2)
            for _,row in ipairs(rows) do assert(row.species==name(576)) end
            local ancestry={x={name(494),name(515)},y={name(509),name(314)}}
            local nextStock={parent('x',576,90,50),parent('y',576,90,50)}
            assert(G.plus(nextStock[1],nextStock[2],10)==100)
            goal,plan,rows=search(db,432,nextStock,{xy={name(432)}},{protectMaxPlus=true},ancestry)
            assert(#rows==1 and rows[1].wantedFinal and rows[1].species==name(432))
        """)

    def test_actual_plus_100_replans_from_spare_grandparents_then_allows_explicit_opt_out(self):
        self.vm.execute("""
            local db,stock=quad(85)
            local goal,plan,rows=search(db,432,stock,{ab={name(576)},cd={name(120)}},{protectMaxPlus=true})
            assert(goal.manual and goal.blockers.maxed and goal.ready==0 and #rows==0)
            for _,m in ipairs(stock) do assert(plan.held[m.id]) end
            -- A manually bred +100 carrier can be replaced by another
            -- eligible carrier with the same pedigree on the next scan.
            local x,y=parent('x',576,100,50),parent('y',120,85,50)
            local ancestry={x={name(494),name(515)},y={name(509),name(314)}}
            local offers={xy={name(432)},lr={name(120)}}
            local spare={x,y,parent('l',494,10,50),parent('r',515,10,50)}
            goal,plan,rows=search(db,432,spare,offers,{protectMaxPlus=true},ancestry)
            assert(goal.missing==0 and goal.remaining==2 and goal.ready==1 and plan.held.y)
            assert(#rows==1 and rows[1].species==name(120) and rows[1].wantedTarget==name(432))
            assert(plan.pedigreePins.l and plan.pedigreePins.r and not plan.held.x)
            goal,plan,rows=search(db,432,{x,y},offers,{protectMaxPlus=true},ancestry)
            assert(goal.manual and goal.blockers.maxed and goal.ready==0 and #rows==0)
            assert(plan.held.x and plan.held.y)
            goal,plan,rows=search(db,432,{x,y},offers,{protectMaxPlus=false},ancestry)
            assert(#rows==1 and rows[1].wantedFinal and rows[1].species==name(432))
        """)

    def test_x_and_s_parents_are_eligible_but_favourites_are_rechecked_each_search(self):
        self.vm.execute("""
            local db=quad(0)
            local ancestry={x={name(494),name(515)},s={name(509),name(314)}}
            local stock={parent('x',576,20,50),parent('s',120,20,50)}
            local offers={xs={name(432)}}
            local goal,plan,rows=search(db,432,stock,offers,{protectFavorite=true},ancestry)
            assert(#rows==1 and rows[1].wantedFinal)
            for _,m in ipairs(stock) do
                m.favorite,m.protected=true,true
                goal,plan,rows=search(db,432,stock,offers,{protectFavorite=true},ancestry)
                assert(goal.missing>0 and goal.ready==0 and #rows==0,m.kind)
                goal,plan,rows=search(db,432,stock,offers,{protectFavorite=false},ancestry)
                assert(#rows==1 and rows[1].wantedFinal,m.kind)
                m.favorite,m.protected=false,false
            end
        """)

    def test_registered_target_releases_its_pin_even_without_a_living_copy(self):
        self.vm.execute("""
            local db=quad(0)
            local ancestry={x={name(494),name(515)},s={name(509),name(314)}}
            local stock={parent('x',576,20,50),parent('s',120,20,50)}
            local offers={xs={name(432),name(384)}}
            local registered={}
            local goal,plan,rows=search(db,432,stock,offers,{},ancestry,registered)
            assert(#rows==1 and rows[1].wantedFinal and rows[1].species==name(432))
            -- Another pair registered the species, leaving these parents
            -- available. Their alternative discovery now has priority.
            registered[name(432)]=true
            goal,plan,rows=search(db,432,stock,offers,{},ancestry,registered)
            assert(not goal and not plan and #rows==1 and not rows[1].wantedTarget)
            assert(rows[1].species==name(384))
        """)
