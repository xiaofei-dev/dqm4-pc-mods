"""Checked recruitment plans cross into main.lua only with fresh authority."""
import unittest

import test_batch_review_entry
import test_idle_planner
import test_field_planner


SETUP = r"""
    local db=require('catalog').load()
    local store=require("synthesis_settings").open()
    local kind="イエティ"
    db.species[kind]={name=kind,rank="F",catalogId=kind}
    local goal={species=kind,size="L",focus=3,secondary=1,skills={"hp1","hp2","hp3"}}
    saved=assert(store:setBuilds({goal},store:read().generation,db))
    assert(saved.monsterConsent and saved.buildAutoSize~=false and saved.buildAutoNature~=false)
    local provider=require("roster")
    local ledger=require("completed_view").store
    local function wrap(fn)
        if not fn then return end
        return function(preview,...)
            local v=fn(preview,...)
            if v then
                if not v.nativeRoster then v.itemRoster=true end
                assert(ledger:bind(v,preview==true))
            end
            return v
        end
    end
    provider.taskSnapshot=wrap(provider.taskSnapshot)
    provider.snapshot=wrap(provider.snapshot)
    recruit={id="e",kind="p",level=15,plus=0,baseStats={10,10,10,10,10,10},
        protected=false,size="S",personality="普通",unspent=0,skills={{id="hp1",points=0}},
        buildIdentity="new",pairIdentity="catch"}
    local current=farm or provider.snapshot()
    if not delayCatch then current.monsters[#current.monsters+1]=recruit end
    local bag={L=3,["積極的"]=3}
    writes,checks,plans=0,0,0
    provider.items=function() return bag end
    provider.useItem=function(raw,m,key)
        assert(m.id==recruit.id and not m.completed and bag[key]>0 and started==0)
        writes=writes+1
        bag[key]=bag[key]-1
        if key=="L" then recruit.size=key else assert(key=="積極的");recruit.personality=key end
        recruit.pairIdentity="stage"..writes
        return true
    end
    -- Isolate the entry points from route generation. The full planner is
    -- exercised separately with and without a final shortcut.
    local search=require('pair_search')
    local step=search.step
    search.step=function(s,...)
        local ok,rows=step(s,...)
        if ok then
            plans=plans+1
            local t={kind='p',name='P',mode='training',uid=recruit.id,seedRoute=true,seedSlot=1,
                threshold=100,seedSize="L",seedNature="積極的",count=1,action="Prepare",text="Prepare",brief="Prepare"}
            s.buildReport={{status=t.action,short=t.action,detail=t.text,held={[recruit.id]=true},seedRoute=true,seedTask=t,training={[recruit.id]=100}}}
        end
        return ok,rows
    end
    local train=require("training_items")
    local prepare=train.prepareParent
    function train.prepareParent(...)
        checks=checks+1
        return prepare(...)
    end
    require('build_growth').itemOrder=function() return "L" end
    function summary()
        return "plans="..plans.." attempts="..checks.." writes="..writes.." / "..(trace and trace() or tostring(text))
    end
"""


class MaterialEntry(unittest.TestCase):
    def field_vm(self):
        case = test_field_planner.FieldPlannerTests()
        self.addCleanup(case.doCleanups)
        return case.workspace(True)

    def test_native_refusal_replans_once_without_spending_again(self):
        for entry in ("workshop", "field", "arrival"):
            with self.subTest(entry=entry):
                if entry == "workshop":
                    vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
                    vm.execute("keys[8](); identifyPreview()")
                    invoke = "keys[6](); for i=1,1000 do tick(); if ui then break end end"
                elif entry == "field":
                    vm = self.field_vm()
                    vm.execute("require('game_language').inField=function() return true end")
                    invoke = "keys[6](); advance(); advance()"
                else:
                    vm = test_idle_planner.IdlePlannerTests().setup_field(False)
                    vm.execute("""
                        require("UEHelpers").GetGameplayStatics=function()
                            return {IsValid=function() return true end,IsGamePaused=function() return false end}
                        end
                    """)
                    invoke = "wait(5,128); wait(5,128); wait(5,128)"
                vm.execute(SETUP)
                vm.execute("""
                    recruit.personality="積極的"
                    require('roster').useItem=function(raw,m,key)
                        writes=writes+1
                        assert(key=='L' and m.id==recruit.id)
                        return nil,'preset'
                    end
                """)
                vm.execute(invoke)
                vm.execute("assert(writes==1 and checks==1 and plans==2 and started==0,summary())")

    def test_first_workshop_scan_restarts_on_fresh_roster_without_synthesis(self):
        vm = test_batch_review_entry.BatchReviewEntryTests.fixture(self, mouse=True)
        vm.execute("keys[8]();identifyPreview()")
        vm.execute(SETUP)
        vm.execute("""
            keys[6]()
            for i=1,1000 do tick();if ui then break end end
            assert(writes==2 and checks==1 and plans==2,summary())
            assert(ui and ui.model.screen=="preview" and not ui.confirm and started==0,summary())
        """)

    def test_explicit_field_scan_rechecks_after_training(self):
        vm = self.field_vm()
        vm.execute("require('game_language').inField=function() return true end")
        vm.execute(SETUP)
        vm.execute("""
            keys[6]()
            advance();advance()
            assert(writes==2 and checks==1 and plans==2,summary())
            assert(ui.model.screen=="builds" and started==0,summary())
        """)

    def test_arrival_prepares_the_recruit_without_entering_a_menu_or_starting_a_batch(self):
        vm = test_idle_planner.IdlePlannerTests().setup_field(False)
        vm.execute("""
            require("UEHelpers").GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return false end}
            end
        """)
        vm.execute(SETUP)
        vm.execute("""
            wait(5,128)
            assert(writes==2 and checks==1 and started==0 and not ui,summary())
            wait(5,128)
            assert(writes==2 and checks==1 and started==0 and not ui,summary())
        """)

    def test_idle_index_without_new_uid_does_not_spend(self):
        vm = test_idle_planner.IdlePlannerTests().setup_field(False)
        vm.execute("""
            require("UEHelpers").GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return false end}
            end
        """)
        vm.execute(SETUP)
        vm.execute("""
            -- Replace a parent while preserving the roster count. A changed
            -- fingerprint alone is not evidence that a recruit just arrived.
            table.remove(farm.monsters,1)
            wait(5,128)
            assert(plans>0 and writes==0 and checks==0 and started==0,summary())
        """)

    def test_progress_only_after_both_traits_and_no_other_parent_suppressed(self):
        vm = self.field_vm()
        vm.execute("""
            local g=require("material_guidance")
            local m={id='1',kind='A',size='S',personality='普通',level=40}
            local raw={monsters={m},itemRoster=true}
            local t={uid='1',seedSize='L',seedNature='積極的',threshold=100,mode="training",kind="A",name="A"}
            require("roster").items=function() return {L=1,["積極的"]=0} end
            local planner=require("field_planner")
            require('synth_locale').set('zh-Hans')
            local function status()
                local rows={t,{mode="training",kind="B",name="B",reason="Lv.35",threshold=60}}
                g.decorate(raw,rows,{}, {})
                local sections=planner.status({items=rows}).sections
                assert(sections[2].text=="当前 Lv.35 → 目标 Lv.60")
                assert(t.mode=="training" and not t.adjustment)
                return sections[1].text
            end
            local missing=status()
            assert(missing:match("^去买 · 积极之书") and missing:find("未持有 · 积极之书",1,true),missing)
            assert(missing:find("道具店",1,true) and not missing:find("Lv.",1,true),missing)
            m.size="L"
            assert(status()==missing)
            m.personality="積極的"
            assert(status()=="当前 Lv.40 → 目标 Lv.100",status())
            m.level=85
            assert(status()=="当前 Lv.85 → 目标 Lv.100")
        """)

    def test_paused_field_then_two_catches_before_next_idle_pass(self):
        vm = test_idle_planner.IdlePlannerTests().setup_field(False)
        vm.execute("""
            paused=true
            require("UEHelpers").GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return paused end}
            end
        """)
        vm.execute(SETUP)
        vm.execute("""
            wait(5,128)
            assert(writes==0 and checks==0,summary())
            paused=false
            wait(5,128)
            assert(writes==2 and checks==1,summary())
            unload()
            local second={}
            for k,v in pairs(recruit) do second[k]=v end
            second.id,second.pairIdentity="f","second"
            second.size,second.personality="S","普通"
            farm.monsters[#farm.monsters+1]=second
            recruit=second
            wait(1);wait(5,128)
            assert(writes==4 and checks==2 and started==0,summary())
            wait(5,128)
            assert(writes==4 and checks==2 and started==0,summary())
        """)

    def test_early_field_close_then_arrival(self):
        vm = test_idle_planner.IdlePlannerTests().setup_field(False)
        vm.execute("""
            require("UEHelpers").GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return false end}
            end
        """)
        vm.execute(SETUP)
        vm.execute("""
            keys[6]()
            for i=1,96 do
                tick()
                if writes>0 then break end
            end
            assert(writes==2 and started==0,summary())
            keys[8]()
            local second={}
            for k,v in pairs(recruit) do second[k]=v end
            second.id,second.pairIdentity="f","second"
            second.size,second.personality="S","普通"
            farm.monsters[#farm.monsters+1]=second
            recruit=second
            wait(1);wait(5,128)
            assert(writes==4 and checks==2 and started==0,summary())
        """)

    def test_cold_field_only_loads_rules_after_an_arrival(self):
        vm = self.field_vm()
        vm.execute("""
            delayCatch=true
            require("UEHelpers").GetGameplayStatics=function()
                return {IsValid=function() return true end,IsGamePaused=function() return false end}
            end
            require("game_language").inField=function() return true end
            local clock=100
            os.time=function() return clock end
            farm=r.snapshot()
            function r.scoutSnapshot() return farm end
            function wait(n)
                for i=1,n do clock=clock+1;advance() end
            end
        """)
        vm.execute(SETUP)
        vm.execute("""
            wait(8)
            assert(writes==0 and plans==0 and calls==0,summary())
            farm.monsters[#farm.monsters+1]=recruit
            wait(14)
            assert(writes==2 and checks==1 and started==0 and not ui,summary())
            wait(10)
            assert(writes==2 and checks==1 and started==0,summary())
        """)
