"""Read the decisions made by the live checks without issuing extra requests."""

import unittest

import test_material_training
import test_recruited_parent_training


CAPTURE = r"""
    decisions=require("decision_log")
    events={}
    decisions.bind(function(line)
        local record={}
        for key,value in line:gmatch("([%w_]+)=([^\t]+)") do record[key]=value end
        events[#events+1]=record
    end)
    function find(event,reason,id)
        for _,v in ipairs(events) do
            if v.event==event and v.reason==reason and v.uid==id then return v end
        end
        error("Missing "..event.." "..reason.." for "..id)
    end
"""


class ItemDiagnostics(unittest.TestCase):
    def setUp(self):
        test_recruited_parent_training.RecruitedParentTraining.setUp(self)
        self.vm.execute(CAPTURE)

    def test_verification_uses_existing_reads_and_the_same_uid(self):
        self.vm.execute("""
            local items,readBag,readRoster=R.items,0,0
            R.items=function(...)
                readBag=readBag+1
                return items(...)
            end
            onRead=function() readRoster=readRoster+1 end
            local raw,changed=apply()
            assert(raw and changed and readRoster==3 and readBag==4 and #calls==2)
            assert(#events==2)
            for i,v in ipairs(events) do
                assert(v.uid=='a1' and v.kind=='A' and v.slot=='2' and v.stage=='parent')
                assert(v.item==(i==1 and 'L' or '積極的') and v.result=='used')
                assert(v.stock=='3' and v.remaining=='2')
            end
            apply(raw)
            assert(find('item','already_matches','a1').result=='skip')
            assert(#calls==2 and readRoster==3 and readBag==4)
            -- Passive task decoration must never emit or retry the write.
            for _=1,50 do hint() end
            assert(#events==3 and #calls==2)
        """)

    def test_reasons_distinguish_stock_order_disabled_and_native_refusal(self):
        self.vm.execute("""
            require("build_growth").itemOrder=function() return "L" end
            stock[70]=0
            apply()
            assert(find('item','out_of_stock','a1').stock=='0')
            assert(find('item','required_first','a1').first=='L' and #calls==0)
            setup()
            settings.buildAutoNature=false
            failUse='preset'
            apply()
            assert(find('item','nature_disabled','a1').item=='積極的')
            local v=find('item','preset','a1')
            assert(v.result=='rejected' and v.stock=='3' and v.item=='L')
            assert(#calls==1 and stock[70]==3)
            setup()
            failBag=true
            apply()
            assert(find('item','inventory_unavailable','a1').code=='unavailable' and #calls==0)
            setup()
            favorite=1
            apply()
            assert(find('item','favorite_protected','a1').result=='skip' and #calls==0)
        """)

    def test_uncertain_debit_is_never_logged_as_a_verified_write(self):
        self.vm.execute("""
            local raw=read()
            onRead=function() stock[70]=3 end
            local live,why=apply(raw)
            local v=find('item','inventory_mismatch','a1')
            assert(v.stock=='3' and v.remaining=='3' and v.result=='unconfirmed')
            assert(not live and why=='uncertain' and #events==1 and #calls==1)
        """)

    def test_arrival_selection_and_authority_failures_are_distinct(self):
        self.vm.execute("""
            local materials=require('material_training')
            settings.generation=7
            settings.builds[2].skills={'a','b','c'}
            local search={raw=read(),policy=settings,prefsGeneration=7,preparedScope={base={}},
                buildReport={[2]={seedTask=task,held={a1=true}}}}
            assert(#materials.jobs(search,{b1=true})==0)
            assert(find('material','no_item_training_profile','b1').result=='skip')
            assert(find('material','not_new','a1').result=='skip')
            search.buildReport[3]={held={a1=true}}
            assert(#materials.jobs(search,{a1=true})==0)
            assert(find('material','shared_hold','a1').slot=='2')
            search.buildReport[3]=nil
            local jobs=materials.jobs(search,{a1=true})
            assert(#jobs==1 and find('material','exclusive_hold','a1').result=='selected')
            local function yes() return true end
            local function run()
                return materials.apply(search,jobs,ledger,db,read,{read=function() return settings end},
                    function() return {a1=true} end,yes,yes,function() end)
            end
            settings.buildAutoNature,settings.buildAutoSize=false,false
            run()
            assert(find('material','items_disabled','a1').slot=='2')
            settings.buildAutoSize=true
            run()
            assert(find('item','reserved','a1').item=='L')
            settings.generation=8
            run()
            assert(find('material','settings_changed','a1').slot=='2' and #calls==0)
        """)

    def test_sink_failure_cannot_interrupt_an_authorized_write(self):
        self.vm.execute("""
            decisions.bind(function() error('broken sink') end)
            local raw,changed=apply()
            assert(raw and changed and #calls==2 and stock[61]==2 and stock[70]==2)
        """)


class BirthDiagnostics(unittest.TestCase):
    def test_material_reserve_is_reported_without_charging_the_last_book(self):
        test_material_training.MaterialTraining.setUp(self)
        self.vm.execute(CAPTURE)
        self.vm.execute("""
            birth('held')
            bag['冷静']=1
            assert(apply()==raw and #calls==1)
            local v=find('item','reserved',body.id)
            assert(v.stage=='material' and v.slot=='1' and v.item=='冷静' and v.result=='skip')
            assert(v.stock=='1' and v.held=='1' and bag['冷静']==1)
            assert(find('item','verified',body.id).item=='L')
        """)
