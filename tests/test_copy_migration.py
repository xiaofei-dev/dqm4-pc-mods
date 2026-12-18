"""Old workshop requests become ordinary new copies without touching the archive."""
import unittest

import test_build_settings


class CopyMigration(unittest.TestCase):
    def setUp(self):
        test_build_settings.BuildSettingsTests.setUp(self)
        self.vm.execute(r"""
            token="00000000000000aa"
            other="00000000000000bb"
            source="00000000000000cc"
            function file(generation)
                return store.path.."."..(generation%2)
            end
            function bytes(generation)
                local f=assert(io.open(file(generation),"rb"))
                local text=f:read("*a")
                f:close()
                return text
            end
            function write(keys)
                local text="DQMSET1 27 99 * 1 1\n"
                for _,key in ipairs(keys) do text=text.."1\t@settings."..key.."\n" end
                local n=2166136261
                for i=1,#text do n=((n~text:byte(i))*16777619)&0xffffffff end
                local f=assert(io.open(file(27),"wb"))
                assert(f:write(text..("%08x\n"):format(n)))
                assert(f:close())
            end
            function check(b,key)
                assert(b.species=="Slime" and b.skills[1]=="a")
                assert(b.fresh==key and b.redo[key])
                for _,name in ipairs({"rework","reworkChild","reworkBest","reworkMiss",
                    "bridgeKind","bridgeReturn","bridgeVia","bridgeViaKind","bridgeTried",
                    "bridgeKey","legacySecondary"}) do assert(b[name]==nil,name) end
            end
            function clean(generation)
                local text=bytes(generation)
                for _,name in ipairs({"rework.","reworkChild.","best.","reworkMiss.","roundTrip."}) do
                    assert(not text:find("@settings."..name,1,true),name)
                end
            end
        """)

    def test_old_exclusions_and_missing_exclusion_markers_survive_without_a_roster(self):
        self.vm.execute(r"""
            write({"build.1.0.Slime","build.1.1.a","rework.1."..token,
                "build.2.0.Slime","build.2.1.a","optimize.2."..other,"optimize.2."..token,
                "build.3.0.Slime","build.3.1.a","fresh.3."..other,
                "copyCost.3."..other.."."..source..".34",
                "rework.4."..other,"optimize.4."..other})
            local before=bytes(27)
            local function verify(s)
                check(s.builds[1],token)
                check(s.builds[2],token)
                assert(s.builds[2].redo[other])
                check(s.builds[3],other)
                assert(s.builds[3].copyCost==34 and s.builds[3].copySource==source)
                assert(not s.builds[4])
            end
            for i=1,3 do verify(assert(store:read())) end
            assert(bytes(27)==before and not io.open(file(28),"rb"))
            local nextSettings=assert(store:quota("a",7,nil,27))
            assert(nextSettings.generation==28 and nextSettings.overrides.a==7)
            verify(nextSettings)
            verify(assert(store:read()))
            clean(28)
            assert(bytes(27)==before)
            -- Only the new reader can open the original incomplete record.
            assert(store:quota("a",8,nil,28))
            clean(29)
            verify(assert(store:readLegacy()))
        """)

    def test_hidden_bridge_releases_route_but_never_unlocks_an_archive(self):
        self.vm.execute(r"""
            local b=goal("a")
            b.focus,b.secondary,b.size=2,5,"S"
            b.rework,b.reworkChild,b.reworkBest,b.reworkMiss=token,true,47,9
            b.redo={[token]=true,[other]=true}
            b.bridgeKind,b.bridgeReturn,b.bridgeKey,b.bridgeTried="Dragon","B","out","back"
            b.bridgeVia,b.bridgeViaKind="C","Slime"
            local current=store.read
            store.read=store.readLegacy
            assert(store:setBuilds({[4]=b},0,db))
            assert(store:setMonsterConsent(false,1))
            assert(store:read().pausedBuilds[4].bridgeReturn=="B")
            store.read=current
            local s=assert(store:read())
            assert(not next(s.builds) and not s.monsterConsent)
            check(s.pausedBuilds[4],token)
            assert(s.pausedBuilds[4].redo[other])
            local active=assert(store:setMonsterConsent(true,2,"builds"))
            clean(3)
            local slot=active.builds[4]
            check(slot,token)
            assert(slot.secondary==5 and slot.focus==2 and slot.size=="S")
            local policyNow=prefs.policy(active,db,{},raw.registered)
            local carrier=raw.monsters[1]
            carrier.kind,carrier.completed,carrier.completionToken="Dragon",true,token
            policy.bindBuilds(policyNow,raw.monsters,raw)
            assert(not policyNow.bridgeHolds and not policy.flags(carrier,policyNow))
            assert(policy.flags(raw.monsters[2],policyNow) and policy.flags(raw.monsters[3],policyNow))
        """)

    def test_old_draft_is_normalized_before_saving_and_does_not_mutate_its_owner(self):
        self.vm.execute(r"""
            local b=goal("a")
            b.rework,b.redo,b.reworkBest=token,{[token]=true},71
            local s=assert(store:setBuilds({[3]=b},0,db))
            check(s.builds[3],token)
            check(store:readLegacy().builds[3],token)
            clean(1)
            assert(b.rework==token and b.reworkBest==71 and not b.fresh)
            assert(not store:setBuilds({[3]=b},0,db))
        """)

    def test_unfinished_parent_is_excluded_from_matching_only_and_an_empty_slot_can_restart(self):
        self.vm.execute(r"""
            local m=raw.monsters[1]
            raw.saveKey="first"
            m.buildSaveKey=raw.saveKey
            local key=assert(require("completed_store").identityToken(raw,m))
            write({"build.2.0.Slime","build.2.1.a","rework.2."..key,"optimize.2."..key})
            local s=assert(store:read())
            check(s.builds[2],key)
            assert(not builds.match(s.builds,{m})[2])
            assert(not m.completed and policy.flags(m,prefs.policy(s,db,{},raw.registered)))
            local status,goals=require("build_view").optimize({},"freshBuild",2,s.builds,
                {monsters={}},nil,nil,db)
            assert(status=="save")
            check(assert(store:setBuilds(goals,27,db)).builds[2],key)
            clean(28)
        """)

    def test_bad_checksum_and_conflicting_requests_do_not_grant_permission(self):
        self.vm.execute(r"""
            write({"build.1.0.Slime","build.1.1.a","fresh.1."..token,"rework.1."..other})
            assert(not store:read())
            write({"build.1.0.Slime","build.1.1.a","rework.1."..token})
            local f=assert(io.open(file(27),"ab"))
            f:write("x")
            f:close()
            assert(not store:read() and not store:setBuilds({},27,db))
        """)
