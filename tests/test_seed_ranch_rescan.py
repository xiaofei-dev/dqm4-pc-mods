"""An accepted seed range must survive rescans of unrelated ranch stock."""
import json
from pathlib import Path
import unittest

import test_monster_builds


class SeedRanchRescan(unittest.TestCase):
    def setUp(self):
        test_monster_builds.MonsterBuildTests.setUp(self)
        self.check = self.vm.execute("""
            local band=require("build_seed_band")
            local replay=require("build_seed_replay")
            local roster=require("build_roster")
            local growth=require("build_growth")
            local policy=require("parent_policy")
            local planner=require("build_planner")
            local random=math.random
            local function shuffle(t)
                for i=#t,2,-1 do
                    local j=random(i)
                    t[i],t[j]=t[j],t[i]
                end
            end
            local function other(i)
                local species={"P","D","Q","Z"}
                local m=mon(tostring(i),species[random(4)],"extra","other")
                m.level,m.plus,m.unspent=random(1,100),random(0,10),random(0,120)
                local flags={"favorite","party","reserve","completed","protected"}
                local flag=flags[random(8)]
                if flag then m[flag]=true end
                return m
            end
            return function(seed,kind,size,focus,secondary,checkField)
                math.randomseed(seed)
                local rank=require("build_limits").rank(kind)
                db.species[kind]={name=kind,rank=("GFEDCBASX"):sub(rank,rank),innate="c"}
                local b=goal(kind,"a","b","c")
                b.size,b.focus,b.secondary=size,focus,secondary
                local p={builds={b},buildMaxPlus=true,buildSeedMode="best",
                    minLevel=random(10,55),maxPlus=99,protectTeam=true,protectFavorite=true,
                    reworkItems={{nature=true,size=true,observed=true}}}
                roster.setCaps(p,db)
                local query={input={parentContext={policy=p}},raw={nativeRoster=true,pairSession="qa"}}
                assert(band.prepare(query,math.huge))
                local ref,key=band.reference(p,1)
                assert(ref and ref.low>=0 and ref.high>=ref.low)
                local tree={}
                local low,high=replay.range(key,ref,nil,tree)
                assert(low==ref.low and high==ref.high)
                local last=tree.nodes[#ref.steps]
                -- Synthesize endpoint observations from this pedigree. Test
                -- the decision boundary separately from birth reachability.
                local function result(id,cost)
                    local x=mon(id,kind,"a","b","c")
                    x.level,x.plus=100,last.m.plus
                    x.size,x.personality=size,ref.steps[#ref.steps].nature
                    x.parents={last.a.kind,last.b.kind}
                    x.grandparents={last.a.parents[1],last.a.parents[2],last.b.parents[1],last.b.parents[2]}
                    x.baseStats={table.unpack(last.m.caps)}
                    x.baseStats[focus]=x.baseStats[focus]-3*cost
                    assert(growth.trainingCost(x,p,1)==cost)
                    return x
                end
                local expensive=result("too-expensive",ref.high+1)
                if checkField then return checkField(p,ref,result,expensive) end
                -- A missing original cannot make a worse cohort qualify.
                policy.bindBuilds(p,{expensive})
                assert(not p.buildLocks[expensive.id])
                for _=1,8 do
                    local finished=result("keeper",ref.high)
                    local changed=mon("new-favorite","D","extra","other")
                    changed.level=100
                    local ranch={finished,result("too-expensive",ref.high+1),changed}
                    local serial=0
                    local function add()
                        serial=serial+1
                        ranch[#ranch+1]=other(serial)
                    end
                    for i=1,random(4,15) do add() end
                    -- Leave enough legal stock to make unrelated cleanup possible.
                    for i=1,2 do
                        local m=mon("spare"..i,"P","plain","extra")
                        m.level=100
                        ranch[#ranch+1]=m
                    end
                    for pass=1,4 do
                        if pass==3 then
                            changed.favorite=true
                            add()
                        end
                        if pass==4 then finished.completed,finished.favorite=true,true end
                        shuffle(ranch)
                        local rows,s=scan(ranch,{b},p)
                        local live=s.policy
                        assert(band.ceiling(live,1)==ref.high)
                        assert(live.buildLocks[finished.id]==1 and not live.buildLocks["too-expensive"])
                        local report=planner.report({b},raw,db,s,p)[1]
                        assert(report.finished and report.body==finished.id and not report.seedTask)
                        assert(#rows>0 and count(rows)==0 and not policy.eligible(finished,live))
                        for _,r in ipairs(rows) do
                            for _,id in ipairs({assert(r.a),assert(r.b)}) do
                                local x=assert(lookup[id])
                                assert(id~=finished.id and not (x.favorite or x.party or x.reserve or x.completed or x.protected))
                                assert(x.level>=p.minLevel)
                            end
                        end
                    end
                end
            end
        """)

    def test_finished_field_slot_cannot_restart_from_a_matching_spare(self):
        check_field = self.vm.eval("""
            function(p,ref,result,spare)
                local field=require("scout_tasks")
                local kind=p.builds[1].species
                for _,step in ipairs(ref.steps) do
                    for _,k in ipairs({step.kind,step.left,step.right}) do
                        if type(k)=="string" and not db.species[k] then
                            local rank=require("build_limits").rank(k)
                            db.species[k]={name=k,rank=("GFEDCBASX"):sub(rank,rank),innate="c"}
                        end
                    end
                end
                for cost=ref.low,ref.high do
                    local keeper=result("keeper",cost)
                    local raw={nativeRoster=true,pairSession="qa",registered={[kind]=true},pedigree={},
                        monsters={keeper,spare}}
                    local function tasks(checked)
                        local s=field.forecast(raw,db,p,{})
                        assert(s.policy.buildLocks[keeper.id]==1 and not s.policy.buildLocks[spare.id])
                        s.wantedRoute.checkedBuilds=checked
                        local claims={}
                        local sections=field.sections(raw,db,s.wanted,s.wantedRoute,false,claims)
                        local n=0
                        for _,section in ipairs(sections) do
                            for _,item in ipairs(section.members) do
                                assert(item.uid==keeper.id and item.adjustment and not item.seedRoute)
                                n=n+1
                            end
                        end
                        assert(n==(cost>0 and 1 or 0))
                        assert(not claims.owners[spare.id])
                        assert(not (claims.checkedBuilds and claims.checkedBuilds[1]))
                    end
                    tasks()
                    keeper.favorite,keeper.completed=true,true
                    tasks({{seedTask={seedInput=kind,seedRoute=true},held={[spare.id]=true}}})
                end
                -- A second job can still claim the spare as its skill donor.
                p.builds[2]=goal("P","a","b","c")
                local other=mon("other","P","plain","extra")
                other.level=1
                local raw={nativeRoster=true,pairSession="qa",registered={[kind]=true,P=true},pedigree={},
                    monsters={result("keeper",ref.high),spare,other}}
                local s=field.forecast(raw,db,p,{})
                local claims={}
                local sections=field.sections(raw,db,s.wanted,s.wantedRoute,false,claims)
                assert(s.policy.buildLocks.keeper==1 and claims.owners[spare.id])
                local training=false
                for _,section in ipairs(sections) do
                    for _,item in ipairs(section.members) do
                        assert(not item.seedRoute)
                        if item.uid=="other" and item.mode=="training" then training=true end
                    end
                end
                assert(training)
            end
        """)
        for profile in (("ダックカイト", "L", 5, 6), ("ウィングスネーク", "L", 2, 1),
                        ("メタルスライム", "S", 2, 5)):
            with self.subTest(profile=profile):
                self.check(3342, *profile, check_field)

    def test_upper_endpoint_stops_the_slot_for_each_recovered_profile(self):
        samples = json.loads(Path(__file__).with_name("seed_gap_cases.json").read_text("utf8"))
        self.assertTrue(samples)
        for number, sample in samples.items():
            with self.subTest(profile=number):
                kind, size, primary, secondary, seed, _ = sample
                self.check(seed, kind, size, primary, secondary or None)
