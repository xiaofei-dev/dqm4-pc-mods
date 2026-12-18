"""Check one build-only batch followed by a full preview.

Use the shipping build editor, scope selector, batch driver, birth adapter and
post-batch transition. The search result and native game calls are simulated.
"""
import unittest
from unittest.mock import patch

import test_post_batch_refresh
import test_synthesis_handoff


PREPARE_BUILDS = r"""
local engine=require('pair_search')
local step=engine.step
initialBegin=engine.begin
local roster=require('roster').snapshot()
local function adultId(i) return i<=6 and string.char(96+i) or string.format('%x',256+i) end
for i=5,24 do
    roster.monsters[i]={id=adultId(i),kind='p',nickname='',level=50,plus=0,
        unspent=0,protected=false,skills={{id=(i%2==0 and 'hp1' or 'hp2'),points=0}}}
end
function ordinary(pair)
    return {a=adultId(2*pair-1),b=adultId(2*pair),name='Slime',
        species='p',rank=1,skills={'hp1'},skillPoints={0}}
end
engine.step=function(scan)
    assert(scan.buildOnly and not scan.resume)
    local ok,rows=step(scan)
    assert(ok and #rows==2)
    rows[1].buildSlot,rows[1].buildTarget,rows[1].buildFinal,rows[1].species=1,'done',true,'done'
    rows[2].buildSlot,rows[2].buildTarget,rows[2].buildFinal=2,'done',false
    rows[1].buildRequired,rows[2].buildRequired={hp1=true},{hp2=true}
    for pair=3,12 do rows[pair]=ordinary(pair) end
    return ok,rows
end
ui.dispatch('builds')
assert(ui.confirm and ui.confirm.action.id=='allowMonsters')
P.confirm(ui,true)
for slot,talent in ipairs({'hp1','hp2'}) do
    ui.dispatch('buildEdit',slot)
    ui.dispatch('buildPick','done')
    ui.dispatch('buildAdd',talent)
    P.action(ui,action('buildSave'))
end
P.action(ui,action('buildSearch'))
retrieve()
assert(#ui.model.rows==12,'expected twelve planned pairs')
for i,row in ipairs(ui.model.rows) do assert((not not row.selected)==(i<=2)) end
local selected=action('all').reviewRows
assert(#selected==2 and selected[1].buildSlot==1 and selected[2].buildSlot==2)
assert(started==0 and not ui.confirm)
"""

POST_BIRTH = r"""
assert(not resumed and started==1 and #consumed==2 and consumed[1].buildSlot==1 and consumed[2].buildSlot==2)
-- Exercise a reserve placement followed by a ranch placement.
local live=require('roster').snapshot().monsters
local first=live[#live]
assert(first.id=='9')
first.reserve,first.protected=true,true
placements={'birth_finished_reserve','birth_finished'}
local engine=require('pair_search')
local afterStep=engine.step
engine.step=function(scan)
    local ok,rows=afterStep(scan)
    assert(ok and #rows==1 and rows[1].a=='e' and rows[1].b=='f')
    assert(#scan.raw.monsters==22 and scan.byId['9'] and scan.byId['10'])
    assert(scan.byId['9'].reserve and not scan.byId['10'].reserve)
    for pair=4,12 do
        local row=ordinary(pair)
        assert(scan.byId[row.a] and scan.byId[row.b])
        rows[#rows+1]=row
    end
    return ok,rows
end
function checkCombined()
    assert(ui and ui.model.screen=='preview' and not ui.confirm,text)
    local rows=action('all').reviewRows
    assert(#rows==10 and #ui.model.rows==10)
    for i,row in ipairs(rows) do
        local expected=ordinary(i+2)
        assert(ui.model.rows[i].selected and not row.buildSlot)
        assert(row.a==expected.a and row.b==expected.b)
    end
    assert(ui.model.metrics[1].report.sections[1].text:find('2 对合成',1,true))
    assert(scans==1 and started==1 and births==2 and commits==2 and #wires==6 and autoTraining==0)
    assert(wires[4]:sub(1,5)=='1,10\n' and wires[5]==wires[4] and wires[6]==wires[4])
end
"""


class BuildReturnQA(unittest.TestCase):
    def build_batch(self, fast):
        handoff = test_synthesis_handoff.SynthesisHandoffTests
        base_fixture = handoff.fixture

        def select_builds(runner):
            vm = base_fixture(runner)
            vm.execute(PREPARE_BUILDS)
            return vm

        runner = test_post_batch_refresh.PostBatchRefreshTests()
        self.addCleanup(runner.doCleanups)
        with patch.object(handoff, "fixture", select_builds):
            vm = runner.fixture(fast=fast)
        vm.execute(POST_BIRTH)
        return vm

    def check_return(self, fast):
        vm = self.build_batch(fast)
        vm.execute(r"""
            for t=2,28 do advance(t) end
            checkCombined()
            keys[13]()
            for t=29,44 do advance(t) end
            checkCombined()
            keys[9]()
            assert(ui.confirm and started==1 and births==2 and commits==2)
            -- Only now approve the next ten. The fixture IDs and counters are
            -- cumulative, whereas journal row indexes restart for each batch.
            expected=12
            local journal=require('resume_journal').open()
            local event=journal.event
            journal.event=function(self,index,...) return event(self,index+2,...) end
            local engine=require('pair_search')
            engine.begin=function(...)
                scans=scans+1
                local s=initialBegin(...)
                assert(#s.raw.monsters==12 and #s.eligible==0)
                for i=9,20 do assert(s.byId[tostring(i)]) end
                return s
            end
            engine.step=function(s)
                assert(not s.resume and not s.buildOnly and not s.restricted and not s.lineagePreview)
                return true,{}
            end
            P.confirm(ui,true)
            assert(started==2 and #consumed==10,text)
            for t=45,130 do advance(t) end
            assert(ui and ui.model.screen=='preview' and not ui.confirm and #ui.model.rows==0,text)
            assert(ui.model.metrics[1].report.sections[1].text:find('10 对合成',1,true))
            assert(scans==2 and started==2 and commits==12 and births==12 and #wires==36 and autoTraining==0)
        """)

    def test_normal_pace_build_preview_12_select_2_return_10(self):
        self.check_return(False)

    def test_fast_pace_build_preview_12_select_2_return_10(self):
        self.check_return(True)

    def test_delayed_build_return_outlives_notice_without_stealing_input(self):
        for fast in (False, True):
            for gate in ("focus", "room", "hub", "selected"):
                with self.subTest(fast=fast, gate=gate):
                    vm = self.build_batch(fast)
                    vm.globals().gate = gate
                    vm.execute(r"""
                        local view,room=require('search_view'),require('room_view')
                        local current,resolve=boundController.current,room.resolveOpen
                        local blocked=true
                        os.time=function() return math.floor(now) end
                        view.canAutoOpen=function() return not (gate=='focus' and blocked) end
                        room.hubVisible=function() return gate=='hub' and blocked end
                        room.resolveOpen=function(...)
                            if not (gate=='room' and blocked) then return resolve(...) end
                        end
                        boundController.current=function(...)
                            local result=current(...)
                            if gate=='selected' and blocked and births==2 then result.parentA='pressed' end
                            return result
                        end
                        while births<2 and now<16 do advance(now+1) end
                        assert(births==2 and started==1 and not ui)
                        for i=1,16 do advance(now+1) end
                        assert(not ui and started==1 and scans==0 and commits==2)
                        blocked=false
                        for i=1,12 do advance(now+1) end
                        checkCombined()
                    """)


if __name__ == "__main__":
    unittest.main(verbosity=2)
