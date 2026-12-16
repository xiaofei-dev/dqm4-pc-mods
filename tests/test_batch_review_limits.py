"""Cross the actual Lua-to-native boundary with a reviewed +70 rework body."""
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import FIXTURES, MODS
import test_build_rework
import test_resume_journal


class ApprovedPlanTests(unittest.TestCase):
    def setUp(self):
        test_resume_journal.ResumeJournalTests.setUp(self)

    def test_estimated_points_match_allocation_and_native_range(self):
        self.vm.execute("""
            local r=spend()
            r.spend=1
            assert(not B.prepare({r},raw,'room'))
            r.spend=4
            assert(B.prepare({r},raw,'room'))
            r.allocation=nil
            assert(not B.prepare({r},raw,'room'))
            r=row(a,b)
            for _,bad in ipairs({1000,-1,2.5,'2'}) do
                r.skillPoints[1]=bad
                assert(not B.prepare({r},raw,'room'))
            end
            r=spend()
            r.allocation[a.id].skills[1].add=math.maxinteger
            assert(not B.prepare({r},raw,'room'))
            r.allocation[a.id].skills[1]={add=2,points=20}
            assert(not B.prepare({r},raw,'room'))
        """)

    def test_incomplete_monsterpedia_snapshot_stops_before_spend(self):
        self.vm.execute("""
            local job=assert(B.prepare({spend()},raw,'room'))
            raw.registered=nil
            assert(not B.prepare({spend()},raw,'room'))
            assert(not D.start(job,raw,'room',0,j,{}))
            assert(job.state=='stopped' and not j:load())
            assert(a.unspent==10 and b.unspent==10)
        """)

    def test_native_session_requires_generations_only_for_selected_parents(self):
        self.vm.execute(r"""
            local roster=require('roster')
            local base='ROSTER2\n'
            for _,id in ipairs({'1','2','3'}) do
                base=base..'M\t'..id..'\t70\t0\t0\t0\t0\t0\t0\t\t40\t78:20\t79:40\n'
            end
            local wire=base
            package.loadlib=function(_,name)
                assert(name=='roster_snapshot')
                return function() return wire end
            end
            local function plan()
                return B.prepare({row(a,b)},assert(roster.snapshot()),'room')
            end
            assert(plan()) -- A legacy ROSTER2 has no session or generation records.
            base=base..'S\t10\n'
            for _,suffix in ipairs({'','I\t1\t11\n','I\t2\t12\n'}) do
                wire=base..suffix
                assert(not plan(),'accepted a native parent without identity')
            end
            wire=base..'I\t1\t11\nI\t2\t12\n'
            local job=assert(plan()) -- The unselected third individual has no I line.
            assert(B.confirm(job,roster.snapshot(),'room') and B.recheck(job,roster.snapshot()))
            wire=base..'I\t1\t11\n'
            assert(not B.recheck(job,roster.snapshot()))
        """)

    def test_newborn_generation_must_survive_deferred_placement(self):
        self.vm.execute("""
            raw.nativeRoster,raw.pairSession=true,'s'
            a.pairIdentity,b.pairIdentity='1','2'
            for _,replacement in ipairs({'changed',false,'same','missing'}) do
                local job=assert(B.prepare({row(a,b)},raw,'room'))
                local run=assert(D.start(job,raw,'room',0))
                run.nextScreen='final_confirm'
                local child=mon('9','birth')
                if replacement~='missing' then child.pairIdentity='same' end
                local live={nativeRoster=true,pairSession='s',saveKey=raw.saveKey,registered=raw.registered,
                    monsters={c,d,e,child}}
                api.snapshot=function() return raw end
                assert(D.tick(run,api,1,'room','final_confirm',1)=='submitted')
                api.snapshot=function() return live end
                local calls=0
                api.postBirth=function()
                    calls=calls+1
                    child.pairIdentity=replacement or nil
                    child.party=true
                    return 'birth_finished_party'
                end
                local result=D.tick(run,api,1,'room','outside',2)
                assert(calls==(replacement=='missing' and 0 or 1))
                if replacement=='same' then
                    assert(result=='done' and job.lastBornDestination=='party')
                else
                    assert(result=='stopped' and job.index==1 and not job.lastBornId and not run.verifiedRoster)
                end
            end
        """)

    def test_ordinary_approval_cannot_be_reused_for_another_pair_or_spend(self):
        self.vm.execute("""
            for _,mutate in ipairs({
                function(r) r.b=c.id end,
                function(r) r.species='other' end,
                function(r) r.skills[1]='other' end,
                function(r) r.skillPoints[1]=23 end,
                function(r) r.cost=3 end,
                function(r) r.allocation[a.id].skills[1].add=3 end,
                function(r) r.allocation[b.id]=nil end,
                function(r) r.wantedTarget='other' end,
            }) do
                local function plan() return assert(B.prepare({spend()},raw,'room')) end
                local job=plan()
                mutate(job.rows[1])
                assert(not B.confirm(job,raw,'room'))
                local d=assert(D.start(plan(),raw,'room',0))
                mutate(d.job.rows[1])
                assert(D.tick(d,api,{},'room','parents_and_child',1)=='stopped')
                assert(a.unspent==10 and b.unspent==10)
            end
            local job=assert(B.prepare({row(a,b),row(c,d)},raw,'room'))
            job.rows[2]=nil
            assert(not B.confirm(job,raw,'room'))
        """)

    def test_resume_keeps_the_original_non_x_route_and_child(self):
        self.vm.execute("""
            local policy={wantedSpecies={'goal','other'},wantedIgnoreLimits=true,maxPlus=20}
            a.plus=70
            local function prepare(target,child)
                local r=row(a,b)
                r.wantedTarget,r.species=target,child
                return assert(B.prepare({r},raw,'room',policy))
            end
            assert(D.start(prepare('goal','birth'),raw,'room',0,j,{}))
            local function resume(target,child)
                return D.start(prepare(target,child),raw,'room',1,J.open(file),{resuming=true})
            end
            assert(not resume('other','birth'))
            assert(not resume('goal','different'))
            assert(resume('goal','birth'))
        """)


class BodyLimitTests(unittest.TestCase):
    def setUp(self):
        test_build_rework.ReworkTests.setUp(self)
        self.vm.execute(r"""
            body.id,matter.id='b','c'
            job=plan()
            row=job.rows[1]
            root={GetFullName=function() return 'Fixture' end}
            stage='parents_and_child'
            wire={}
            package.loaded.room_view={stageForRoot=function() return stage end}
            package.loaded.mating_controller=nil
            package.loadlib=function(_,symbol)
                return function(value)
                    wire[symbol]=value:match('\n(.*)$')
                    return 'submitted'
                end
            end
            C=require('mating_controller')
            assert(C.parents(root,row))
        """)

    def test_same_cap_and_exact_body_through_birth(self):
        self.vm.execute("""
            assert(wire.mating_parents:match('^@50:10001/!1:b:70/c,b,'))
            assert(row.policy.maxPlus==50)
            stage='skills'
            assert(C.skills(root,row))
            stage='final_confirm'
            assert(C.confirm(root,row))
            assert(C.postBirth(nil,row,'d',true))
            for _,value in pairs(wire) do assert(value==wire.mating_parents) end
        """)

    def test_reject_changed_slot_talents_or_body_before_calling_native(self):
        self.vm.execute("""
            wire={}
            row.buildSlot=2
            assert(not C.parents(root,row))
            row.buildSlot=1
            row.policy.buildAnchors.b=2
            assert(not C.parents(root,row))
            row.policy.buildAnchors.b=1
            row.buildRequired.a=nil
            assert(not C.parents(root,row))
            row.buildRequired.a=true
            row.policy.buildBodies[1]=matter
            assert(not C.parents(root,row))
            assert(not next(wire))
        """)

    def test_in_limit_body_uses_unmodified_protocol(self):
        self.vm.execute("""
            p.maxPlus=70
            assert(C.parents(root,plan().rows[1]))
            assert(wire.mating_parents:match('^@70:10001/c,b,'))
        """)

    def test_approved_x_lineage_at_maximum_still_protects_ordinary_parents(self):
        self.vm.execute("""
            db.species.D.rank='X'
            db.species.D.catalogId='ダークドレアム'
            db.species.Z.catalogId='スライム'
            body.favorite,body.completed,body.protected=false,false,false
            body.completionToken=nil
            local p=goldPolicy()
            body.plus,body.parents,body.grandparents=100,{'D','P'},{}
            matter.parents={'Q','Z'}
            local rows,s=scan({body,matter},p.builds,p)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            assert(C.parents(root,job.rows[1]))
            assert(wire.mating_parents:match('^@50:110/!1:b:100/c,b,'))
            assert(not S.eligible(body,s.policy))
            matter.plus=100
            assert(not B.recheck(job,raw))
        """)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires x64 MSVC")
    def test_parser_roster_and_display_only_exempt_same_reviewed_body(self):
        native = MODS.parent / "native/SynthesisAssist"
        # Reuse the existing fake game state, then use the production action
        # parser without loading UE4SS or accessing a save.
        cpp = (FIXTURES / "favorite_parent.cpp").read_text("utf8").split("int main()")[0]
        controller = (native / "controller.cpp").read_text("utf8")
        cpp += "\nnamespace {\n"
        cpp += controller[controller.index("struct ActionRow {"):controller.index("#if defined(SYNTHESIS_UI_ACTIONS)")]
        cpp += controller[controller.index("bool wireKey("):controller.index("int finish(")]
        cpp += "\n}\n"
        cpp += r"""
            const char* getSpecies(const int* value) {return *value==0?"D":"P";}
            int main() {
                init();
                members[0][0xc8]=1;
                members[0][0xc0]=70;
                members[1][0xc0]=50;
                vectorAt(model,0xe8,candidates,32,sizeof(candidates));
                ActionRow r;
                assert(parseAction(LUA_WIRE,r));
                auto valid=[&](const FinalChoice& ch) {
                    return checkFinalParents(base,ptr(save),ptr(model)+0xe8,ch,getSpecies)==nullptr;
                };
                assert(valid(r.choice));
                assert(!r.choice.enhancement.permits(12,51));
                members[1][0xc0]=51; assert(!valid(r.choice)); members[1][0xc0]=50;
                members[0][0xc0]=69; assert(!valid(r.choice)); members[0][0xc0]=70;
                members[0][0x50]=1; assert(!valid(r.choice)); members[0][0x50]=0;
                members[0][0xc8]=0; assert(!valid(r.choice)); members[0][0xc8]=1;
                Byte stale[0x120]{};
                std::memcpy(stale,members[0],sizeof(stale));
                stale[0xc0]=69;
                candidates[0]=ptr(stale); assert(!valid(r.choice)); candidates[0]=ptr(members[0]);
                ActionRow legacy,reverse,peak;
                assert(parseAction("@50:10001/c,b,44,61:0",legacy) && !valid(legacy.choice));
                U64 old{};
                assert(!parseId("!1:b:70/c",old));
                assert(parseAction("@50:10010/!1:b:70/b,c,44,61:0",reverse) && valid(reverse.choice));
                assert(parseAction("@50:10001/!4:b:100/c,b,44,61:0",peak) && !valid(peak.choice));
                members[0][0xc0]=100; assert(valid(peak.choice));
                members[1][0xc0]=100; assert(!valid(peak.choice));
                for (auto spec:{"0:b:70","5:b:70","1:b:101","1:d:70","1:b:50","1:b:0","1::70",""}) {
                    ActionRow bad;
                    assert(!parseAction(std::string("@50:10001/!")+spec+"/c,b,44,61:0",bad));
                }
            }
        """.replace("LUA_WIRE", json.dumps(self.vm.eval("wire.mating_parents")))
        with TemporaryDirectory() as temp:
            src, exe = Path(temp) / "body.cpp", Path(temp) / "body.exe"
            src.write_text(cpp, encoding="utf8")
            subprocess.run(["cl", "/nologo", "/W4", "/O2", "/EHsc", "/utf-8", "/std:c++latest",
                            "/UNDEBUG", "/I" + str(native), str(src), "/Fe:" + str(exe)], cwd=temp, check=True)
            subprocess.run([exe], cwd=temp, check=True, timeout=20)
