"""Check the local event stream independently of UI and native inventory."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from lupa.lua54 import LuaRuntime
from mod_paths import SYNTH_SCRIPTS


class DecisionLog(unittest.TestCase):
    def setUp(self):
        root = TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.path = Path(root.name) / "SynthesisAssist-decisions.log"
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.globals().settings = (self.path.parent / "SynthesisAssist-settings").as_posix()
        self.vm.execute("""
            package.path=scripts..'/?.lua;'..package.path
            log=require('decision_log')
            plan=require('plan_diagnostics')
            writes=0
            local open=io.open
            io.open=function(...) writes=writes+1; return open(...) end
            warnings=0
            function warn() warnings=warnings+1 end
            log.open(settings, "test", warn)
        """)

    def records(self):
        rows = []
        for line in self.path.read_text(encoding="utf8").splitlines():
            cells = line.split("\t")[1:]
            row = dict(c.split("=", 1) for c in cells)
            self.assertEqual(len(cells), len(row))
            rows.append(row)
        return rows

    def test_actions_share_one_write_and_idle_frames_open_nothing(self):
        self.vm.execute(r"""
            log.emit('task','text','a\tb\n'..string.rep('宝', 129))
            log.emit('batch','index',1,'absent',nil,'flag',false)
            assert(writes==0)
            log.flush()
            for n=1,60000 do log.flush() end
            assert(writes==1 and not log.pending)
        """)
        session, task, batch = self.records()
        self.assertEqual(session["event"], "session")
        self.assertEqual(task["text"], "a b " + "宝"*126 + "...")
        self.assertEqual(batch, dict(seq="3", event="batch", index="1", absent="-", flag="false"))

    def test_rotation_keeps_one_previous_and_continues_session(self):
        old = self.path.with_suffix(".previous.log")
        old.write_bytes(b"earlier file")
        self.path.write_bytes(b"x" * (2 * 1024 * 1024 - 1))
        self.vm.execute("log.emit('pair','a',123); log.flush()")
        self.assertEqual(old.stat().st_size, 2 * 1024 * 1024 - 1)
        self.assertEqual([r["event"] for r in self.records()], ["continue", "session", "pair"])
        self.assertEqual(len(list(self.path.parent.iterdir())), 2)

    def test_unavailable_sink_cannot_stop_the_caller_or_retry_each_tick(self):
        self.vm.execute("""
            io.open=function() error('access denied') end
            log.flush()
            for i=1,1000 do log.emit('route'); log.flush() end
            assert(warnings==1 and not log.pending and not log.enabled())
            log.bind(function() error('no storage') end)
            log.emit('task')
            assert(not log.enabled())
            log.open('unrelated', 'test', warn)
            assert(not log.enabled())
        """)
        self.assertFalse(self.path.exists())

    def test_claimed_material_priority_is_logged_only_on_change(self):
        self.vm.execute("""
            local p={builds={[1]={species=1}},buildFallback={{held={abc=true}}}}
            local s={policy=p,raw={},db={species={{name='target'}},skills={high={name='High'}}},
                claims={abc={items={{id='low',path={'high'}}}}},
                buildReport={{seedTask={mode='training',uid='abc',threshold=100}}}}
            for i=1,50 do plan.publish('background',s,{}) end
            log.flush()
        """)
        rows = self.records()
        info = [r for r in rows if r["event"] == "priority"]
        self.assertEqual(len(info), 1)
        self.assertEqual([info[0][k] for k in ("slot","uid","role","tree","reserve")],
                         ["1","abc","training","low","High"])
        self.assertEqual([r["reason"] for r in rows if r["event"] == "route"], ["material_training"])

    def test_replaced_pair_selection_and_execution_are_distinct(self):
        self.vm.execute("""
            local row={a='abc',b='def',buildSlot=2,buildFinal=true,species=3}
            local p={builds={[2]={species=3}},buildFallback={}}
            local s={policy=p,raw={pairSession=1,saveKey='private'},
                 db={species={{name='one'},{name='two'},{name='child'}}},
                 byId={abc={kind=1,level=76},def={kind=2,level=98}},
                 buildReport={[2]={pair={final=true}}}}
            local id=plan.publish('background',s,{row})
            for i=1,64 do plan.publish('background',s,{row}) end
            p.buildFallback[2]={a='abc',b='def',species=3,held={hi=true}}
            plan.compared(s,2,{edge={a='prev',b='alt'},stage=2},
                {edge=row,quality=0})
            assert(id==plan.publish('preview',s,{row}))
            plan.publish('selection',s,{},{base={row},byParent={},excluded={abc=true}})
            plan.publish('confirmed',s,{row})
            log.flush()
        """)
        rows = self.records()
        self.assertFalse(any(r["event"] in ("diagnostic", "birth", "submit") for r in rows))
        pairs = [r for r in rows if r["event"] == "pair"]
        self.assertEqual([r["phase"] for r in pairs], ["background", "preview", "confirmed"])
        for r in pairs:
            self.assertEqual([r[k] for k in ("plan","slot","a","a_name","a_lv","b","b_name","b_lv")],
                             ["1","2","abc","one","76","def","two","98"])
        changed = [r for r in rows if r["event"] == "route"]
        self.assertEqual(changed[1]["preferred_for"], "within_band")
        self.assertEqual(changed[1]["over_a"], "prev")
        self.assertEqual(changed[1]["prev_reason"], "target_pair")
        self.assertEqual(changed[2]["prev_a"], "abc")
        self.assertEqual(changed[2]["preferred_for"], "-")
        self.assertEqual([r["result"] for r in rows if r["event"]=="hold"],
                         ["conditional_release", "protect"])
        self.assertEqual([r["reason"] for r in rows if r["event"]=="excluded"], ["user"])
        self.assertNotIn("private", self.path.read_text(encoding="utf8"))

    def test_replan_crossing_save_boundary_forgets_previous_parents(self):
        self.vm.execute("""
            local s={policy={builds={{species=2}}},raw={saveKey='first'}}
            plan.publish('preview',s,{{buildSlot=1,a='one',b='two'}})
            s.raw.saveKey='second'
            plan.publish('preview',s,{{buildSlot=1,a='three',b='four'}})
            log.flush()
        """)
        self.assertEqual([r["prev_a"] for r in self.records() if r["event"]=="route"], ["-", "-"])

    def test_a_single_toggle_in_a_large_batch_only_logs_the_difference(self):
        self.vm.execute("""
            local s={raw={}}
            local scope={base={},byParent={},excluded={}}
            for i=1,100 do
                local row={a=i,b=i+100,species=i}
                scope.base[i],scope.byParent[i]=row,row
            end
            plan.publish('preview',s,scope.base,scope)
            log.flush()
            local delta={table.unpack(scope.base,2)}
            scope.byParent[1],scope.excluded[1]=nil,true
            plan.publish('selection',s,delta,scope,'toggle')
            scope.byParent[1],scope.excluded[1]=scope.base[1],nil
            plan.publish('selection',s,scope.base,scope,'toggle')
            log.flush()
        """)
        rows = self.records()
        self.assertEqual([r["a"] for r in rows if r.get("phase") == "selection"], ["1"])
        self.assertEqual([r["a"] for r in rows if r["event"] == "excluded"], ["1"])

    def test_manual_use_needs_verified_stock_and_trait_readback(self):
        import test_graduation_training
        for mode in ("confirmed", "unchanged", "readOnly", "refused"):
            with self.subTest(mode=mode):
                vm = test_graduation_training.GraduationTraining().plan()
                vm.globals().mode = mode
                vm.execute("""
                    local events={}
                    require('decision_log').bind(function(line)
                        if line:find('stage=manual',1,true) then events[#events+1]=line end
                    end)
                    require('game_language').inField=function() return true end
                    open()
                    if mode=='unchanged' then r.useItem=function() return true,'ok' end end
                    if mode=='readOnly' then require('game_language').inField=function() return false end end
                    if mode=='refused' then r.useItem=function() return nil,'unsafe' end end
                    fire('itemUse','super2')
                    assert(#events==1 and events[1]:find('uid='..first.id,1,true))
                    local line=events[1]
                    assert(line:find('item=super2',1,true) and line:find('stock=1',1,true))
                    if mode=='confirmed' then
                        assert(line:find('result=used',1,true) and line:find('after=0',1,true))
                        assert(line:find('reason=verified',1,true))
                    elseif mode=='unchanged' then
                        assert(line:find('result=uncertain',1,true) and line:find('reason=receipt',1,true))
                    else
                        assert(line:find('result=skip',1,true))
                        assert(line:find(mode=='readOnly' and 'reason=readOnly' or 'reason=unsafe',1,true))
                    end
                """)

    def test_confirmation_and_submit_only_become_birth_after_real_driver_readback(self):
        import test_synthesis_handoff
        case = test_synthesis_handoff.SynthesisHandoffTests()
        self.addCleanup(case.doCleanups)
        original = case.fixture

        def capture():
            vm = original()
            vm.execute("""
                events={}
                require('decision_log').bind(function(line)
                    local row={}
                    for k,v in line:gmatch('([%w_]+)=([^\\t]+)') do row[k]=v end
                    if row.event~='item' then events[#events+1]=row end
                end)
            """)
            return vm

        case.fixture = capture
        vm = case.birth_fixture(fast=True)
        vm.execute("""
            assert(#events==4 and events[1].source=='confirmed')
            assert(events[4].event=='submit' and births==0)
            for i=2,28 do advance(i) end
            assert(births==2 and #events==8 and events[8].result=='done')
            for i=1,2 do
                local row,submit,birth=events[i+1],events[2*i+2],events[2*i+3]
                assert(row.phase=='confirmed' and submit.event=='submit' and birth.event=='birth')
                assert(row.plan==submit.plan and submit.plan==birth.plan)
                assert(row.index==submit.index and submit.index==birth.index)
                assert(row.a==birth.a and row.b==birth.b and birth.uid==tostring(i+8))
            end
        """)
