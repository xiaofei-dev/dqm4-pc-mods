"""The planned item budget must belong to the same reviewed rebuild."""
import unittest

import test_rebuild_forecast
import test_rebuild_lifecycle


class LiveInventory(unittest.TestCase):
    def setUp(self):
        test_rebuild_lifecycle.Lifecycle.setUp(self)
        self.vm.execute("""
            I=require("rework_inventory")
            Stock={S=1,L=2}
            key=require('build_peak').targetNature(p.builds[1].focus)
            Stock[key]=1
            reads=0
            require("roster").items=function(snapshot,m)
                reads=reads+1
                assert(snapshot and m.pairIdentity)
                return Stock
            end
        """)

    def test_slot_order_limits_a_single_book_and_missing_stock_is_conservative(self):
        self.vm.execute("""
            local config={monsterConsent=true,buildAutoSize=false}
            local sample={nativeRoster=true,monsters=list,pairSession='live'}
            p.builds[2]=p.builds[1]
            p.reworkItems={}
            I.scan(p,config,sample)
            local old=p.reworkItems
            assert(reads==1 and old[1].nature and not old[2].nature and not old[1].size)
            assert(old[1].observed and not I.atBirth(p,1,body)[1].observed)
            config.monsterConsent=false
            I.scan(p,config,sample)
            assert(reads==1 and not p.reworkItems[1].nature and not I.same(old,p.reworkItems))
            config.monsterConsent=true
            require("roster").items=function() error("unavailable") end
            I.scan(p,config,sample)
            assert(not p.reworkItems[1].nature)
            p.reworkItems=nil
            I.scan(p,config,sample)
            assert(p.reworkItems==nil)
        """)

    def test_spent_after_review_must_never_dispatch_a_birth(self):
        self.vm.execute("""
            weak.baseStats=body.baseStats
            local r,s,rows=report()
            I.scan({builds=p.builds},settings,raw)
            assert(reads==0)
            s.policy.reworkItems={}
            I.scan(s.policy,{monsterConsent=true},raw)
            assert(s.policy.reworkItems[1].nature)
            job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(job.policy.reworkItems[1].nature)
            assert(B.confirm(job,raw,'room'))
            Stock[key]=0
            assert(not B.recheck(job,raw))
            local submitted=false
            local ok=B.advance(job,raw,'room',0,function() submitted=true end)
            assert(not ok and not submitted)
            Stock[key]=1
            job=assert(B.prepare(rows,raw,'room',s.policy))
            Stock[key]=0
            assert(not B.confirm(job,raw,'room'))
        """)

    def test_transfer_marker_survives_reload_but_cannot_follow_a_new_owner(self):
        self.vm.execute("""
            start(false)
            child.baseStats={90,90,90,90,90,90}
            place()
            assert(R.transfer(result,job,store,prefs,settings,db))
            local saved=prefs:readLegacy()
            local goal=saved.builds[1]
            assert(goal.reworkChild==true and goal.rework==child.completionToken)
            assert(goal.reworkBest)
            local builds=require("synthesis_settings").open(prefs.path):read().builds
            assert(not builds[1].reworkChild and not builds[1].rework)
            assert(builds[1].fresh==child.completionToken)
            assert(prefs:setBuilds(builds,saved.generation,db))
            assert(not prefs:readLegacy().builds[1].reworkChild)
            assert(not store.records[child.id].build.reworkChild)
        """)


class History(unittest.TestCase):
    def test_forecast_and_measurement_are_distinct_and_deduplicated(self):
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as folder:
            test_rebuild_forecast.RebuildForecast.setUp(self)
            self.vm.globals().folder = folder.replace("\\", "/")
            self.vm.execute("""
                local H=require("rework_history")
                local path=folder.."/prefs"
                local prefs={path=path}
                local raw={pairSession="room",monsters={child}}
                p.reworkItems={{nature=true,size=false,observed=true}}
                H.birth(prefs,p,1,child,{reworkToken="fedcba9876543210",reworkProgress={before=101,after=79}})
                for i=1,4 do H.scan(prefs,p,raw) end
                child.level=100
                child.baseStats={999,709,999,9999,9999,9999}
                H.scan(prefs,p,raw)
                child.completionUnverified=true
                child.baseStats[2]=714
                H.scan(prefs,p,raw)
                local file=assert(io.open(path..".rework.tsv","rb"))
                local rows={}
                for line in file:lines() do rows[#rows+1]=line end
                file:close()
                assert(#rows==4 and rows[2]:find("birth",1,true) and rows[2]:match("101%s79$"))
                assert(rows[3]:find("180,321,",1,true) and rows[4]:find("999,709,",1,true))
                assert(rows[4]:find("\\t67\\t",1,true))
                child.completionUnverified=nil
                io.open=function()error("read only")end
                H.scan(prefs,p,raw)
            """)
