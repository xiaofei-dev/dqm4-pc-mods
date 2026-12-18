"""Exercise the passive birth report, fresh planning and explicit next confirmation."""
import unittest

import test_synthesis_handoff


class PostBatchRefreshTests(unittest.TestCase):
    def fixture(self, fast=False, resume=False):
        runner = test_synthesis_handoff.SynthesisHandoffTests()
        self.addCleanup(runner.doCleanups)
        if resume:
            original = runner.fixture

            def resumed():
                vm = original()
                vm.execute("recoveryEnabled=true; keys[5](); keys[6](); retrieve(); recoveryEnabled=false")
                return vm

            runner.fixture = resumed
        vm = runner.birth_fixture(fast=fast, workshop=True)
        vm.globals().expected = 1 if resume else 2
        vm.execute(r"""
            local roster=require('roster')
            local search=require('pair_search')
            local snapshot,begin=roster.snapshot,search.begin
            local function adult(id,tree)
                return {id=id,kind='p',nickname='',level=50,plus=0,unspent=0,protected=false,
                    skills={{id=tree,points=0}}}
            end
            scans,reads,autoTraining=0,0,0
            local prefs=require('synthesis_settings').open()
            assert(prefs:setMonsterConsent(true,prefs:read().generation).monsterConsent)
            local items=require('training_items')
            local train=items.train
            items.train=function(...)
                if not select(6,...) then autoTraining=autoTraining+1 end
                return train(...)
            end
            roster.snapshot=function()
                local live=snapshot()
                if births==expected then
                    reads=reads+1
                    if busy then return nil,"loading" end
                    if stale then return {registered=live.registered,monsters={live.monsters[1]}} end
                    if otherSave then
                        return {registered=live.registered,monsters=live.monsters,pairSession="changed"}
                    end
                    if #live.monsters==2 then
                        live.monsters[3],live.monsters[4]=adult('e','hp2'),adult('f','hp1')
                    end
                end
                return live
            end
            local a,b='e','f'
            if expected==1 then a,b='a','b' end
            search.begin=function(...)
                scans=scans+1
                local s=begin(...)
                assert(s.byId['9'] and s.byId[a] and s.byId[b] and not s.byId.c)
                if expected==2 then assert(s.byId['10'] and not s.byId.a) end
                return s
            end
            search.step=function(s)
                assert(not s.resume and not s.restricted and not s.buildOnly and not s.lineagePreview)
                if changeDuringSearch then otherSave=true end
                return true,{{a=a,b=b,name='史莱姆',species='p',rank=1,skills={'hp1'},skillPoints={0}}}
            end
            search.reuse=function(s,cache)
                assert(not cache.variants and not cache.warm and not cache.last)
                return false
            end
            function assertFresh()
                assert(ui and ui.model.screen=='preview' and not ui.confirm,text)
                local rows=action('all').reviewRows
                assert(#rows==1 and rows[1].a==a and rows[1].b==b)
                assert(ui.model.metrics[1].report.sections[1].text:find(expected..' 对合成',1,true))
                assert(scans==1 and started==1 and births==expected and commits==expected and #wires==3*expected)
                assert(autoTraining==0)
            end
        """)
        return vm

    def test_same_id_old_generation_cannot_open_a_preview(self):
        self.fixture(True).execute(r"""
            local view=require("search_view")
            view.canAutoOpen=function() return false end
            for t=2,10 do advance(t) end
            assert(births==expected)
            local roster=require("roster")
            local read=roster.snapshot
            roster.snapshot=function()
                local raw=read()
                local live=setmetatable({monsters={table.unpack(raw.monsters)}},{__index=raw})
                for i,m in ipairs(live.monsters) do
                    if m.id=="10" then
                        live.monsters[i]=setmetatable({pairIdentity="reused"},{__index=m})
                    end
                end
                return live
            end
            view.canAutoOpen=function() return true end
            for t=11,26 do advance(t) end
            assert(reads>0 and scans==0 and autoTraining==0)
            roster.snapshot=read
            for t=27,48 do advance(t) end
            assertFresh()
        """)

    def test_success_replans_once_and_requires_new_approval(self):
        for fast in (False, True):
            with self.subTest(fast=fast):
                self.fixture(fast).execute(r"""
                    for t=2,26 do advance(t) end
                    assertFresh()
                    keys[13](); advance(27); assertFresh()
                    keys[9](); assert(ui.confirm and started==1)
                """)

    def test_resume_returns_to_an_unrestricted_preview(self):
        self.fixture(resume=True).execute(r"""
            for t=2,26 do advance(t) end
            assert(resumed); assertFresh()
        """)

    def test_report_expiry_cannot_drop_return_or_bypass_foreground(self):
        for fast, resume in ((True, False), (False, False), (True, True)):
            with self.subTest(fast=fast, resume=resume):
                self.fixture(fast, resume).execute(r"""
                    local clock=os.time
                    local start=clock()
                    os.time=function() return start+now end
                    local view=require('search_view')
                    view.canAutoOpen=function() return foreground end
                    for t=2,28 do advance(t) end
                    assert(not ui and reads==0 and scans==0 and births==expected)
                    foreground=true
                    for t=29,40 do advance(t) end
                    assertFresh()
                """)

    def test_native_parent_page_and_paddock_can_each_arrive_late(self):
        self.fixture(True).execute(r"""
            local start=os.time()
            os.time=function() return start+now end
            local view=require('search_view')
            view.canAutoOpen=function() return false end
            for t=2,10 do advance(t) end
            assert(births==expected)
            outside=true
            view.canAutoOpen=function() return true end
            for t=11,27 do advance(t) end
            assert(scans==0 and reads==0)
            outside,busy=false,true
            for t=28,34 do advance(t) end
            assert(reads>0 and scans==0)
            busy,stale=false,true
            for t=35,40 do advance(t) end
            assert(scans==0)
            stale=false
            for t=41,52 do advance(t) end
            assertFresh()
        """)

    def test_replaced_controller_during_last_receipt_rebinds_only_for_fresh_preview(self):
        self.fixture(True).execute(r"""
            local helpers=require('UEHelpers')
            local owner=helpers.GetPlayerController()
            local nextOwner={IsValid=function() return true end, GetWorld=owner.GetWorld}
            local backup=require('resume_journal').open()
            local event=backup.event
            backup.event=function(...)
                local ok=event(...)
                if births==expected then
                    owner.IsValid=function() return false end
                    helpers.GetPlayerController=function() return nextOwner end
                end
                return ok
            end
            for t=2,28 do advance(t) end
            assert(not owner:IsValid())
            assertFresh()
        """)

    def test_cancel_after_report_expires_or_leave_never_opens_later(self):
        for cancel in ("keys[8]()", "unload()", "setFast(true,false,false); setFast(true)"):
            with self.subTest(cancel=cancel):
                vm = self.fixture(True)
                vm.execute(r"""
                    local start=os.time()
                    os.time=function() return start+now end
                    local view=require('search_view')
                    view.canAutoOpen=function() return foreground end
                    for t=2,28 do advance(t) end
                    assert(not ui and scans==0 and births==expected)
                """)
                vm.execute(cancel)
                vm.execute(r"""
                    foreground=true
                    for t=29,50 do advance(t) end
                    assert(not ui and scans==0 and reads==0 and started==1)
                """)

    def test_persistent_missing_room_or_stale_paddock_backs_off_then_stops(self):
        for reason in ("outside", "busy", "stale"):
            with self.subTest(reason=reason):
                vm = self.fixture(True)
                vm.globals().reason = reason
                vm.execute(r"""
                    local start=os.time()
                    os.time=function() return start+now end
                    local view=require('search_view')
                    view.canAutoOpen=function() return foreground end
                    for t=2,10 do advance(t) end
                    assert(births==expected)
                    foreground=true
                    _G[reason]=true
                    for t=11,85 do advance(t) end
                    assert(not ui and scans==0 and reads<40)
                    local before=reads
                    _G[reason]=false
                    for t=86,110 do advance(t) end
                    assert(reads==before and scans==0 and not ui)
                """)

    def test_transient_or_pre_birth_snapshot_never_enters_search(self):
        self.fixture().execute(r"""
            busy=true
            for t=2,20 do advance(t) end
            assert(scans==0 and reads>1 and births==2)
            local count=reads
            busy,stale=false,true
            for t=21,26 do advance(t) end
            assert(scans==0 and reads>count)
            stale=false
            for t=27,34 do advance(t) end
            assertFresh()
        """)

    def test_other_game_session_cancels_return(self):
        self.fixture().execute(r"""
            otherSave=true
            for t=2,20 do advance(t) end
            otherSave=false
            for t=21,26 do advance(t) end
            assert(not ui and reads==1 and scans==0 and births==2)
        """)

    def test_f8_during_deferred_return_prevents_later_open(self):
        self.fixture().execute(r"""
            local view=require('search_view')
            view.canAutoOpen=function() return false end
            for t=2,20 do advance(t) end
            assert(not ui and births==2 and scans==0)
            keys[8]()
            view.canAutoOpen=function() return true end
            for t=21,26 do advance(t) end
            assert(not ui and reads==0 and scans==0)
        """)

    def test_live_recheck_rejects_changed_roster_after_search(self):
        self.fixture().execute(r"""
            changeDuringSearch=true
            for t=2,26 do advance(t) end
            assert(scans==1 and reads>=2 and not ui and births==2 and started==1,text)
        """)
