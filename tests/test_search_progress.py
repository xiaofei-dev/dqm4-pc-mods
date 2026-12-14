"""Exercise frame-budgeted pair matching and the cancellable search screen."""
import unittest

from lupa.lua54 import LuaRuntime

import test_batch_review_entry
from mod_paths import SYNTH_SCRIPTS


class SearchProgressTests(unittest.TestCase):
    def test_search_and_inheritance_yield_without_changing_the_plan(self):
        vm = LuaRuntime()
        vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            local search=require('pair_search')
            local scope=require('selection_scope')
            local db={species={},skills={a={name='A'}},maxPoints={a=100},evolutions={},recipeGroups={}}
            for id,rank in pairs({p='G',q='A',r='F'}) do
                db.species[id]={name=id,rank=rank,innate='a'}
            end
            local raw={monsters={},registered={p=true,r=true}}
            for i=1,20 do
                raw.monsters[i]={id=tostring(i),kind='p',nickname='',level=30,plus=0,unspent=0,
                    protected=false,skills={{id='a',points=0}}}
            end
            local function choices(a,b) return {(a=='1' or b=='1') and 'q' or 'r'} end
            local function skills() return {slots=1,skills={{id='a',points=0}}} end
            local function run(budget)
                local s=assert(search.begin(raw,db,assert(require('upgrade_plan').new(db)),choices,skills))
                s.preparePreview=scope.new
                local done,rows,seen=false,nil,{}
                repeat
                    done,rows=search.step(s,256,budget)
                    assert(done~=nil,rows)
                    if not done and s.phase then
                        assert(s.checked==190 and s.phaseDone>=0 and s.phaseDone<=s.phaseTotal)
                        seen[s.phase]=math.max(seen[s.phase] or 0,s.phaseDone)
                    end
                until done
                assert(#rows==10 and s.preparedScope.rows==rows and not s.input.pulse and not s.finisher)
                local plan={}
                for i,r in ipairs(rows) do
                    plan[i]=table.concat({r.a,r.b,r.species,table.concat(r.skills,',')},':')
                end
                return table.concat(plan,'|'),seen
            end
            local plan,seen=run(0)
            assert(plan==run(5))
            for _,phase in ipairs({'score','sort','match','options','inherit','points','review'}) do
                assert(seen[phase] and (phase=='review' or seen[phase]>0),phase)
            end
        """)

    def test_route_retry_replaces_old_inheritance_count_and_remains_cancellable(self):
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        self.addCleanup(fixture.doCleanups)
        vm = fixture.fixture(mouse=True)
        vm.execute("""
            keys[8]()
            local calls=0
            package.loaded.pair_search.step=function(s)
                calls=calls+1
                s.phase=calls==1 and 'inherit' or 'routes'
                s.phaseDone,s.phaseTotal=5,6
                s.routePass,s.routeChecks=2,1580000
                return false
            end
            keys[6](); tick()
            assert(meter.count=='5 / 6' and not meter.indeterminate)
            tick()
            assert(meter.heading:find('规划怪物路线',1,true) and meter.indeterminate)
            assert(meter.count=='第 2 轮 · 累计检查 1580000 次',meter.count)
            assert(meter.cancel:find('F8'))
            keys[8](); tick()
            assert(not ui and calls==2 and started==0 and backupGates==0)
        """)

    def test_late_steps_are_visible_and_f8_stops_without_starting_a_batch(self):
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        self.addCleanup(fixture.doCleanups)
        vm = fixture.fixture(mouse=True)
        vm.execute("""
            keys[8]()
            local calls=0
            package.loaded.pair_search.step=function(s)
                calls=calls+1
                s.phase=calls==1 and 'match' or 'points'
                s.matchPass,s.phaseDone,s.phaseTotal=2,1,2
                s.finalizing=calls>1
                return false
            end
            keys[6]()
            assert(not ui and meter.heading:find('1 / 3',1,true))
            tick()
            local m=meter
            assert(m.heading:find('2 / 3',1,true) and m.fraction==.5 and m.count:find('2'))
            assert(m.summary:find('6 / 6',1,true) and m.clock:find('%d%d:%d%d') and m.cancel:find('F8'))
            tick()
            assert(meter.heading:find('3 / 3',1,true) and meter.count=='1 / 2')
            keys[8](); tick()
            assert(not ui and calls==2 and started==0 and backupGates==0)
        """)

    def test_background_search_never_owns_actions_and_rechecks_ready_result(self):
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        self.addCleanup(fixture.doCleanups)
        vm = fixture.fixture(mouse=True)
        vm.execute("""
            local room,view,search=require('room_view'),require('search_view'),require('pair_search')
            local native,stage,shown={},'parents_and_child',true
            room.searchVisible=function() return shown end
            room.observe=function() return {stage=stage,details={}} end
            require('mating_controller').current=function()
                return {screen=stage,ready=true,parentA=native.selected}
            end
            local count,hold=0,true
            local step=search.step
            search.step=function(s,...)
                count=count+1
                if hold then return false end
                return step(s,...)
            end
            local prior=ui
            keys[6]()
            assert(not ui and meter)
            for _,k in ipairs({2,3,5,7,9,13,35,36,45}) do keys[k]() end
            prior.dispatch('all',nil,nil,prior.model.rows)
            prior.dispatch('close')
            assert(not ui and meter and started==0)
            native.selected='a'
            tick()
            stage='search_child'
            tick()
            shown=false
            tick()
            assert(count==2 and not ui)
            shown=true
            stage='skills'
            hold=false
            tick()
            assert(count==3 and text:find('查看配对',1,true) and not ui)
            keys[6](); keys[9](); keys[13]()
            assert(not ui and #backupCalls==0 and count==3)
            stage='parents_and_child'
            keys[6]()
            assert(not ui and count==3)
            native.selected=nil
            changeRanch()
            keys[6]()
            assert(not ui and text:find('牧场已变化',1,true) and #backupCalls==0)
            restoreRanch()
            keys[6](); retrieve()
            assert(ui.model.screen=='preview' and count==4 and started==0)
            keys[6](); native.selected='a'; tick()
            local changed=require('synthesis_settings').open()
            assert(changed:quota('hp3',1))
            native.selected=nil
            for i=1,10 do tick() end
            assert(not ui and text:find('重新搜索',1,true) and #backupCalls==0)
        """)

    def test_completed_preview_waits_for_a_quiet_parent_page_and_never_starts_a_batch(self):
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        self.addCleanup(fixture.doCleanups)
        vm = fixture.fixture(mouse=True)
        vm.execute("""
            local room,view=require('room_view'),require('search_view')
            local stage,hub,quiet='parents_and_child',false,true
            room.hubVisible=function() return hub end
            room.observe=function() return {stage=stage,details={}} end
            view.canAutoOpen=function() return quiet end
            keys[6]()
            local n=snapshots
            local function wait() for i=1,10 do tick() end end
            stage='skills'; wait()
            assert(not ui and text:find('查看配对',1,true) and snapshots==n)
            stage='parents_and_child'; hub=true; wait()
            assert(not ui and snapshots==n)
            hub=false; quiet=false; wait()
            assert(not ui and snapshots==n)
            quiet=true; wait()
            assert(ui and ui.model.screen=='preview' and not ui.confirm and snapshots==n+1)
            wait()
            assert(snapshots==n+1 and started==0 and backupGates==0)
            keys[6](); quiet=false; wait(); keys[8](); quiet=true; wait()
            assert(not ui and started==0 and backupGates==0)
        """)

    def test_hiding_or_replacing_room_stops_work_before_another_query(self):
        fixture = test_batch_review_entry.BatchReviewEntryTests()
        self.addCleanup(fixture.doCleanups)
        vm = fixture.fixture(mouse=True)
        vm.execute("""
            local room,search=require('room_view'),require('pair_search')
            local now,visible,count,key=10,true,0,'room'
            os.clock=function() return now end
            room.searchVisible=function() return visible end
            room.identity=function() return key end
            local step=search.step
            search.step=function() count=count+1; return false end
            keys[6](); tick()
            assert(count==1)
            visible=false
            tick(); now=11; tick()
            assert(not meter and text=='' and count==1)
            visible=true
            keys[6](); key='replacement'; tick()
            assert(not meter and text=='' and count==1)
            keys[6](); visible=nil; tick()
            assert(not meter and text=='' and count==1)
            visible=true
            search.step=step
            require('search_view').canAutoOpen=function() return false end
            keys[6](); tick()
            assert(text:find('查看配对',1,true))
            visible=nil; tick()
            assert(text=='' and not ui and backupGates==0)
        """)
