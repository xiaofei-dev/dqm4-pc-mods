"""Keep task identities and quantities aligned with physical build claims."""
import unittest

import test_build_fallback
import test_scout_builds
import test_seed_carrier


class TaskOwnership(unittest.TestCase):
    def setUp(self):
        case = test_seed_carrier.SeedCarrier()
        case.setUp()
        self.vm = case.vm
        self.vm.execute("""
            tracker=require("scout_tracker")
            db.species[target].name,db.species[mate].name="时间至尊","钢铁甲龟"
            function double()
                p.builds[2]=goal(target,"a","b","c")
                p.builds[2].focus,p.builds[2].secondary,p.builds[2].size=2,5,"S"
                p.buildCaps[2],p.reworkItems[2]=p.buildCaps[1],p.reworkItems[1]
                return trained("005",target,"S","普通","a","b","c")
            end
            function plan(...)
                raw={nativeRoster=true,pairSession="live",saveKey="replay",registered={},monsters={body,...}}
                local ctx=assert(Search.prepare(raw,p))
                local s={wantedRoute={goals={},rows={},held={}},wanted={},db=db,raw=raw,policy=ctx.policy}
                tracker.remember({search=s,rows={}},{scoutClaims={},routeNotice={sections={},scouting=true}},false)
            end
            function ledger(full)
                local result=assert(tracker.remaining(raw,false,full))
                local r={}
                for _,m in ipairs(result.items) do
                    if m.uid then
                        assert(not r[m.uid] and m.count==1 and m.subjectName)
                        r[m.uid]=m
                    else
                        assert(not r.capture and m.mode=="required")
                        r.capture=m
                    end
                end
                return r
            end
        """)

    def test_capture_balances_and_live_debit_do_not_mutate_the_scan(self):
        self.vm.execute("""
            local second=double()
            plan(second)
            for _,full in ipairs({false,true}) do
                local c=ledger(full).capture
                assert(c.count==2 and c.slotCounts[1]==1 and c.slotCounts[2]==1)
                assert(c.slotNames[1]=="时间至尊" and c.slotNames[2]=="时间至尊")
                assert(c.location~="" and not c.location:find("×",1,true))
            end
            weak.level=35
            weak.party,weak.favorite=false,false
            table.insert(raw.monsters,weak)
            for _,full in ipairs({false,true,false}) do
                local r=ledger(full)
                assert(r.capture.count==1 and r.capture.seedSlot==2 and not r.capture.slotCounts[1])
                assert(r.capture.slotCounts[2]==1 and r.capture.slotNames[2]=="时间至尊")
                assert(r["003"].slotCounts[1]==1 and r["003"].threshold==100)
            end
            table.remove(raw.monsters)
            assert(ledger(true).capture.count==2)
            weak.level,strong.level,strong.personality=74,79,"積極的"
            weak.party,strong.party=false,false
            table.insert(raw.monsters,strong)
            table.insert(raw.monsters,weak)
            local r=ledger(true)
            assert(not r.capture and r["003"].slotCounts[1] and r["004"].slotCounts[2])
        """)

    def test_checked_and_provisional_pairs_are_distinct(self):
        self.vm.execute("""
            local second=double()
            weak.level,strong.level,strong.personality=35,15,"積極的"
            plan(second,weak,strong)
            local r=ledger(false)
            assert(not r.capture and r["003"].slotCounts[1] and r["004"].slotCounts[2])
            weak.level,strong.level=100,100
            plan(second,weak,strong)
            r=ledger(true)
            assert(not r.capture and r["001"].slotCounts and r["005"].slotCounts)
            assert(next(r["001"].slotCounts)~=next(r["005"].slotCounts))
            assert(r["001"].mateUid~=r["005"].mateUid and not r["001"].verifiedPair and not r["005"].verifiedPair)
        """)
        gold = test_build_fallback.BuildFallbackTests()
        self.addCleanup(gold.doCleanups)
        gold.setUp()
        gold.vm.execute("""
            local tracker=require('scout_tracker')
            function offer(x,y)
                local k=x<y and x..y or y..x
                if k=='13' then return {gold} end
                return {}
            end
            party[3].level=100
            local rows,s=scan(party,{b},p)
            local view={search=s,rows=rows,scope=s.preparedScope,actionable=true,autoBackup=true}
            tracker.remember(view,ui.preview(view,"Tab",false),false)
            local item=assert(tracker.remaining(s.raw,false,true)).items[1]
            assert(item.verifiedPair and item.uid=='3' and item.mateUid=='1' and item.slotCounts[1])
            assert(item.recipe and #item.inherited==3 and item.action:find('#3',1,true))
            view.rows={}
            tracker.remember(view,{scoutClaims={},routeNotice={sections={},scouting=true}},false)
            local fresh=tracker.remaining(s.raw,false,true)
            for _,m in ipairs(fresh and fresh.items or {}) do assert(not m.verifiedPair) end
        """)

    def test_protection_is_additive_and_clears_when_the_copy_becomes_available(self):
        self.vm.execute("""
            body.party,body.reserve,body.favorite=false,false,false
            strong.party,strong.reserve,strong.favorite=true,false,true
            for _,flags in ipairs({{true,true},{false,true},{true,false},{false,false}}) do
                p.protectTeam,p.protectFavorite=table.unpack(flags)
                plan(strong)
                local row=ledger(true).capture
                if flags[1] or flags[2] then
                    assert(row.count==1 and row.protection and row.action:find("L",1,true))
                    assert(row.seedNature=="積極的" and row.location~="" and row.slotCounts[1]==1)
                else assert(not row) end
            end
        """)

    def test_duplicate_level_training_stays_bound_after_reordering(self):
        builds = test_scout_builds.BuildScouting()
        self.addCleanup(builds.doCleanups)
        builds.setUp()
        builds.vm.execute("""
            raw.monsters={}
            attackBuild(1,"t");attackBuild(2,"t");settings.buildMaxPlus=true
            local a=attackBody(add("32cc9",d,38))
            local b=attackBody(add("32cd0",d,38))
            for _,m in ipairs({a,b}) do m.baseStats={100,100,100,100,100,100} end
            local slots={}
            local function check(hud)
                assert(#hud.items==2)
                for _,row in ipairs(hud.items) do
                    local slot=assert(next(row.slotCounts))
                    assert(not slots[row.uid] or slots[row.uid]==slot)
                    slots[row.uid]=slot
                    assert(row.reason=="Lv."..(row.uid==a.id and a.level or b.level))
                end
                assert(slots[a.id]~=slots[b.id])
            end
            check(refresh())
            raw.monsters={b,a}
            check(refresh())
            a.level=45
            check(tracker.remaining(raw,true))
        """)
