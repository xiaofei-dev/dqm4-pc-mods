"""Live training tasks use individual IDs, not species or registration totals."""
import unittest

import test_species_routes


class ScoutTrainingTests(unittest.TestCase):
    def setUp(self):
        test_species_routes.SpeciesRouteTests.setUp(self)
        self.vm.execute("""
            training=require('scout_training')
            function context(stock)
                return {monsters=stock,settings={minLevel=20,maxPlus=10},blocked={},
                    ledger={used={},held={},own={}}}
            end
        """)

    def test_closest_usable_individuals_are_claimed_once(self):
        self.vm.execute("""
            local c=context({mon('1','X',7),mon('2','A',18),mon('3','A',18),
                mon('4','A',17),mon('5','A',19),mon('6','A',20)})
            local plan={minLevel=19}
            local a=training.eligible(c,plan,'A',1)
            assert(#a==1 and a[1].uid=='2' and a[1].kind=='A')
            assert(a[1].level==18 and a[1].threshold==19 and c.ledger.used['2'])
            local b=training.eligible(c,plan,'A',5)
            assert(#b==2 and b[1].uid=='3' and b[2].uid=='4')
            assert(not next(training.eligible(c,plan,'A',1)))
            assert(c.monsters[2].level==18 and c.settings.minLevel==20)
        """)

    def test_training_never_bypasses_locks_invalid_data_or_plus_rules(self):
        self.vm.execute("""
            local team,reserve=mon('a','A',9),mon('b','A',8)
            team.party,team.protected=true,true
            reserve.reserve,reserve.protected=true,true
            local cap,unknown,bad=mon('f','A',9),mon('g','A',9),mon('h','A',9)
            cap.plus,unknown.level,bad.skills=100,nil,{}
            local c=context({team,reserve,mon('c','A',9,true),mon('d','A',9),
                mon('e','A',9),cap,unknown,bad,mon('i','A',9)})
            c.blocked.d,c.ledger.held.e,c.ledger.used.i=true,true,true
            assert(#training.eligible(c,{},'A',10)==0)
            c.settings.wantedIgnoreLimits=true
            local rows=training.eligible(c,{},'A',10)
            assert(#rows==1 and rows[1].uid=='f' and rows[1].threshold==20)
            c.ledger.own.e=true
            rows=training.eligible(c,{},'A',10)
            assert(#rows==1 and rows[1].uid=='e')
        """)

    def test_real_route_reports_a_training_task_without_a_capture(self):
        self.vm.execute("""
            local s=source({mon('1','A',3),mon('2','B')},{T={{'A','B'}}},{},{'T'})
            run(s)
            local plan=s.wantedRoute.goals.T
            assert(plan.missing==0 and plan.training.A==1)
            local c=context(s.raw.monsters)
            c.ledger.held=s.wantedRoute.held
            local rows=training.pending(c,plan)
            assert(#rows==1 and rows[1].uid=='1' and rows[1].threshold==10)
            assert(#training.pending(c,plan)==0)
            local prefs={wantedEnabled=true,wantedSpecies={'T'}}
            local guides=require('wanted_view').scouting(s.raw,s.db,prefs,s.wantedRoute)
            assert(#guides==1 and #guides[1].advice.items==1)
            local item=guides[1].advice.items[1]
            assert(item.mode=='training' and item.uid=='1' and item.threshold==10)
        """)

    def test_mixed_capture_and_training_excludes_bypassed_and_committed_parents(self):
        self.vm.execute("""
            local s=source({mon('1','A',3),mon('2','B',4)},
                {T={{'A','R'}},R={{'B','C'}}},{},{'T'})
            run(s)
            local plan=s.wantedRoute.goals.T
            assert(plan.singleReserve and plan.missing==1 and plan.training.A==1 and plan.training.B==1)
            local opts={wantedEnabled=true,wantedSpecies={'T'}}
            local function guide(rows)
                local g=require('wanted_view').scouting(s.raw,s.db,opts,s.wantedRoute,rows)
                assert(#g==1 and g[1].advice.complete)
                return g[1].advice.items
            end
            s.db.species.C.catalogId='いっかくうさぎ'
            local items=guide()
            assert(#items==3 and items[1].kind=='C' and items[1].mode=='required')
            assert(items[2].mode=='training' and items[3].mode=='training')
            assert(items[2].uid~=items[3].uid)
            items=guide({{a='2',b='3',species='Z'}})
            assert(#items==2 and items[2].uid=='1')
            -- A shortcut replaces all of B+C. Keep only A's training task.
            s.db.species.R.catalogId='いっかくうさぎ'
            items=guide()
            assert(#items==2 and items[1].kind=='R' and items[2].uid=='1')
            assert(items[2].mode=='training' and items[2].threshold==10)
        """)

    def test_gate_targets_the_exact_parent_and_never_a_future_birth(self):
        self.vm.execute("""
            local c=context({mon('a','A',9),mon('b','A',18),mon('c','A',21),
                mon('d','A',60),mon('e','A',7)})
            local p={missing=0,training={A=2},held={a='T',c='T',d='T',e='T'},
                gateTrainingById={a=45,c=45,d=45},gateTraining={A=45}}
            local rows=training.pending(c,p)
            local result={}
            for _,r in ipairs(rows) do result[r.uid]=r.threshold end
            assert(#rows==3 and result.a==45 and result.c==45 and result.e==20)
            assert(not c.ledger.used.b and not c.ledger.used.d)
            c.ledger.used={}
            assert(#training.pending(c,{gateTraining={A=70}})==0)
            p.missing=1
            assert(#training.pending(c,p)==0)
            p.missing,p.blockers=0,{missing=true}
            assert(#training.pending(c,p)==0)
        """)

    def test_field_refresh_reads_only_the_trainee_and_requires_its_actual_level(self):
        self.vm.execute(r"""
            local s=source({mon('1','A',3),mon('2','B')},{T={{'A','B'}}},{},{'T'})
            run(s)
            s.raw.pairSession='a'
            local prefs={wantedEnabled=true,wantedSpecies={'T'}}
            local guides=require('wanted_view').scouting(s.raw,s.db,prefs,s.wantedRoute)
            local p={search={wantedRoute=s.wantedRoute,wanted={'T'},db=s.db,raw=s.raw,policy=prefs},rows={}}
            local notice={scouting=true,sections={{portraitKind='T',members=guides[1].advice.items}}}
            local tracker=require('scout_tracker')
            tracker.remember(p,{routeNotice=notice},true)
            local sampled,shown,level,now=0,nil,'-',100
            os.time=function() return now end
            package.loaded.UEHelpers={GetPlayerController=function()
                return {IsValid=function() return true end}
            end}
            package.loaded.game_language={inField=function() return true end}
            package.loaded.scout_overlay={
                show=function(_,model) shown=model.items;return true end,
                close=function() shown=nil end}
            package.loadlib=function(_,symbol)
                assert(symbol=='roster_scout_snapshot')
                return function(ids)
                    assert(ids=='1')
                    sampled=sampled+1
                    -- A newly recruited duplicate cannot complete the original's task.
                    return "SCOUT2\nM\t1\t41\t"..level.."\nM\t2\t42\t-\nM\t3\t41\t-\nK\t41\nK\t42\nS\ta\n"
                end
            end
            local function update(value,dlc)
                now,level=now+1,value
                tracker.tick(true,dlc,function() return false end,error)
            end
            update('-',true)
            assert(#shown==1 and shown[1].uid=='1' and shown[1].threshold==10)
            update('9',false)
            assert(#shown==1 and shown[1].reason=='Lv.9')
            update('10',false)
            assert(not shown and sampled==3)
            update('10',true)
            assert(not shown and sampled==3)
        """)
