"""Contracts shared across planners, field publication and the passive workshop."""
import unittest

from lupa.lua54 import LuaRuntime

from mod_paths import SYNTH_SCRIPTS


class SynthesisBoundaries(unittest.TestCase):
    def setUp(self):
        self.vm = LuaRuntime()
        self.vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
        self.vm.execute("package.path=scripts..'/?.lua;'..package.path")

    def test_blocked_first_item_does_not_sacrifice_inherited_stats(self):
        import test_random_builds

        cases = test_random_builds.RandomBuildTests()
        for seed, gate in ((219, "wait_for_size"), (262, "wait_for_book"), (299, "wait_for_size")):
            with self.subTest(seed=seed):
                result = cases.scenario(seed)
                self.assertEqual(result.get(gate), 1)
                self.assertEqual(result["automatic_items"], 0)

    def test_decisions_load_without_live_adapters(self):
        for name in ("build_assignment", "build_intent", "build_recipe", "roster_order",
                     "route_claim_policy", "species_order", "workshop_return", "workshop_search",
                     "build_assessment", "build_receipts", "training_authority"):
            with self.subTest(module=name):
                vm = LuaRuntime()
                vm.globals().scripts = SYNTH_SCRIPTS.as_posix()
                vm.globals().name = name
                vm.execute("""
                    package.path=scripts..'/?.lua;'..package.path
                    assert(require(name))
                    for _,adapter in ipairs({"main","search_view","scout_tracker","mating_controller",
                                             "batch_driver","resume_journal","training_items","completed_points"}) do
                        assert(not package.loaded[adapter], adapter)
                    end
                """)

    def test_order_and_repriced_incumbents_are_different_comparisons(self):
        self.vm.execute("""
            local o=require("species_order")
            local function route(key,missing,ready,cost,steps)
                return {node={},key=key,missing=missing,ready=ready,cost=cost,steps=steps}
            end
            local a,b=route("a",1,0,1,2),route("b",1,1,10,2)
            local c,d=route("c",0,1,11,2),route("d",0,1,11,2)
            local list={}
            assert(o.insert(list,a,3) and o.insert(list,b,3) and o.insert(list,c,3))
            assert(list[1]==c and list[2]==b and list[3]==a)
            assert(o.insert(list,d,3) and list[1]==c and list[2]==d and list[3]==b)
            assert(not o.insert(list,route("c",0,1,11,2),3))
            local cheaper=route("c",0,1,8,3)
            assert(o.insert(list,cheaper,3) and list[1]==cheaper and #list==3)
            assert(o.preferContinuation(c,d) and o.preferContinuation(c,cheaper))
            assert(not o.preferContinuation(cheaper,c))
            local goals={{id="a",plan=c},{id="z",plan=d,continued=true},{id="x",plan=a}}
            o.sortGoals(goals,{x=true})
            assert(goals[1].id=="x" and goals[2].id=="z" and goals[3].id=="a")
            assert(o.disjoint({a=true},{b=true}) and not o.disjoint({a=true},{a=true}))
        """)

    def test_joint_assignment_has_no_view_or_planner_dependency(self):
        self.vm.execute("""
            local a=require("build_assignment")
            local jobs={{kind="k",skills={"a"},owned={}},{kind="k",skills={"b"},owned={}}}
            local single={kind="k",skills={{id="a"}},level=40}
            local both={kind="k",skills={"b","a"},level=100}
            local held={kind="k",skills={"b"},level=100,completed=true}
            for _,pool in ipairs({{held,both,single},{single,both,held}}) do
                local m=a.assignBodies(jobs,pool)
                assert(m[1]==single and m[2]==both)
            end
            jobs[2].pending=true
            assert(a.assignBodies(jobs,{single,both})[2]==nil)
            assert(not package.loaded.scout_builds and not package.loaded.build_planner)
        """)

    def test_late_mismatch_rejects_entire_field_publication(self):
        self.vm.execute("""
            local r=require("build_receipts")
            local function b(second,skills)
                return {species="k",focus=1,secondary=second,size="S",fresh="copy",skills=skills or {"a","b"}}
            end
            local policy={builds={b(2),b(2)}}
            local old={body="old"}
            local route={buildPolicy=policy,checkedBuilds={old}}
            local report={body="new",request="copy",progress={after=1,before=2},pair={a="a",b="b",native={}}}
            local s={buildReport={report,report},policy={builds={b(2),b(3)}}}
            assert(not r.checkedBuilds(s,route,{}) and route.checkedBuilds[1]==old)
            s.policy.builds[2]=b(2,{"b","a"})
            assert(not r.checkedBuilds(s,route,{}))
            s.policy.builds[2]=b(2)
            local committed=assert(r.checkedBuilds(s,route,{}))
            assert(committed[1].body=="new" and not committed[2].pair.native)
            assert(route.checkedBuilds[1]==old and not route.checkedBuilds[2])
            assert(not package.loaded.scout_tracker and not package.loaded.build_planner)
        """)

    def test_only_interactive_searches_allow_completed_training(self):
        self.vm.execute("""
            local mode=require("workshop_search").mode
            assert(mode("manual").train and mode("build").train)
            assert(not mode("plan").train and not mode("resume").train)
            assert(not mode("lineage",{id="1",raw={}}).train)
            local passive=mode("passive",{raw={},report="ok"})
            assert(not (passive.archive or passive.train or passive.resume or passive.buildOnly))
            assert(not pcall(mode,"passive"))
            assert(not pcall(mode,"new mode") and not pcall(mode,"manual",{}))
        """)

    def test_only_verified_generation_can_return_no_approval_survives(self):
        self.vm.execute("""
            local f=require("workshop_return")
            local batch=require("batch")
            local m={id="9",kind="species",plus=1,pairIdentity="after book",skills={{id="tree",points=1}}}
            local raw={saveKey="A",pairSession=1,monsters={m}}
            local job={saveKey="A",pairSession=1,state="done",rows={{}},index=2,lastBornId="9",
                expected={["9"]=batch.fingerprint(m)},identities={["9"]=m.pairIdentity}}
            local run={job=job,returnToWorkshop=true}
            assert(not f.receipt("stopped",run,""))
            run.stopAfter=true
            assert(not f.receipt("done",run,""))
            run.stopAfter=nil
            job.index=1
            assert(not f.receipt("done",run,""))
            job.index=2
            local receipt=assert(f.receipt("done",run,"ok"))
            for _,v in pairs(receipt) do assert(type(v)~="table" and type(v)~="function") end
            local function check() return f.verify(receipt,raw,batch.fingerprint) end
            assert(check()=="refresh")
            m.pairIdentity="earlier generation"
            assert(check()=="wait")
            m.pairIdentity="after book"
            m.skills[1].points=2
            assert(check()=="wait")
            m.skills[1].points=1
            assert(check()=="refresh")
            raw.monsters[2]=m
            assert(check()=="wait")
            raw.pairSession=2
            assert(check()=="cancel")
        """)
