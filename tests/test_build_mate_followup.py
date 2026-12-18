"""A viable replacement donor is a material step, including on ordinary builds."""
import unittest

import test_guidance_stock
import test_ranch_partner_switch


class MateFollowup(unittest.TestCase):
    def setUp(self):
        test_guidance_stock.ReplacementStock.setUp(self)
        self.vm.execute("""
            local materials=require("build_materials")
            local inherit=require("build_inheritance")
            local growth=require("build_growth")
            -- A normal Crystal Slime, with no authority to consume an archive.
            goal.rework,goal.redo,goal.fresh=nil,nil,nil
            body.completed,body.completionToken,body.favorite,body.protected=nil,nil,false,false
            body.kind="クリスタルスライム"
            goal.species,body.parents[2],body.grandparents[4]=body.kind,body.kind,body.kind
            raw.nativeRoster,raw.pairSession=true,"workshop"
            raw.registered[body.kind]=true
            policy.minLevel,policy.maxPlus=60,99
            policy.buildAnchors,policy.buildBodies,policy.buildLocks={[body.id]=3},{[3]=body},{}
            require("build_roster").setCaps(policy,db)
            body.plus=policy.buildCaps[3].cap
            function caps(m)
                m.baseStats={9999,9999,9999,9999,9999,9999}
                m.baseStats=assert(inherit.base(m,policy.buildFamilies))
            end
            caps(body)
            failed=assert(cond.assess(policy,3,body,mate,db))
            assert(policy.buildSeedMode=="strict" and failed.condition.blocked and failed.condition.cost>0)
            x=add("king",king,100)
            local needed=assert(lookup({x}).kind)
            y=add("branch",needed,100)
            for _,m in ipairs({x,y}) do
                m.size,m.personality,m.parents,m.grandparents="L",peak.targetNature(1),{},{}
                caps(m)
            end
            local rank=require("species_route_graph").grade(db.species[king].rank)
            native={a=x.id,b=y.id,children={{species=king,name="King",rank=rank}}}
            function spareOffer()
                local spare=add("spare",king,100)
                spare.pairIdentity="live-spare"
                spare.size,spare.personality,spare.parents,spare.grandparents=x.size,x.personality,{},{}
                caps(spare)
                return {a=spare.id,b=y.id,children=native.children}
            end
            -- Compute a concrete Lv.100 reference from the two actual parents.
            -- The guidance itself uses an ideal cap, which can be unreachable.
            function forecast(size,nature)
                local _,_,plus=require("synthesis_priorities").enhancement(x,y,rank)
                local child={id="hypothetical",kind=king,plus=plus,level=100,size=size,
                    personality=nature,parents={x.kind,y.kind},grandparents={}}
                caps(child)
                local v={}
                local map=policy.buildFamilies
                local lc,rc=inherit.caps(x,map),inherit.caps(y,map)
                local key=peak.catalogKey(king,map)
                for i,cap in ipairs(child.baseStats) do
                    local score=peak.score(i,child.parents,child.grandparents,map)
                    local top=math.max(peak.limit(key,i,"S",plus,score,peak.targetNature(i)),
                        peak.limit(key,i,"L",plus,score,peak.targetNature(i)))
                    local born=math.max(10,(x.baseStats[i]+y.baseStats[i])//4)+plus*(lc[i]+rc[i])//(2*top)
                    v[i]=growth.forecast(born,cap,i,rank,1)
                end
                child.baseStats=v
                return assert(inherit.cost(goal,body,child,policy,3))
            end
            for _,m in ipairs(raw.monsters) do m.pairIdentity="live-"..m.id end
            function stage(o)
                o=o or {}
                local c={policy=policy,blocked=o.blocked,quota={}}
                local saved=0
                local input={parentContext=c,pairs=o.edges or {native},pulse=function() end,
                    savePreviews=function()
                        saved=saved+1
                        return function() saved=saved-1 end
                    end}
                local report={body=body.id,condition=failed.condition,detail=failed.detail,training={}}
                local s={db=db,raw=raw,moleDlc=true,byId={},input=input,buildReport={[3]=report},
                    buildExtras=o.extras,claims=o.claims,onlyPairs=o.onlyPairs,resume=o.resume}
                for _,m in ipairs(raw.monsters) do s.byId[m.id]=m end
                local info={rows=o.rows or {},held={}}
                local busy={[mate.id]=true}
                for _,row in ipairs(info.rows) do busy[row.a],busy[row.b]=true,true end
                local function verify(_,trial)
                    if o.reject then return end
                    if o.loss then trial[#trial].buildReserveLoss=true end
                    return trial
                end
                materials.apply(s,3,info,busy,verify,
                    function(row) info.rows[#info.rows+1]=row end,
                    function(_,row) return {pair=row,detail="ready"} end)
                assert(saved==0)
                return s.buildReport[3],info
            end
            function expectDonor(report,info)
                local g=lookup({x,y})
                assert(g.stage==0 and g.nextUids and g.nextKind==king and g.estimate==0)
                assert(#info.rows==1,"a verified stage-0 material must advance")
                local row=info.rows[1]
                assert(row.buildSlot==3 and row.species==king and not row.buildFinal)
                assert(row.buildTarget==goal.species and not row.bridge)
                assert(row.a==x.id and row.b==y.id or row.b==x.id and row.a==y.id)
                assert(report.body==body.id and not info.held[x.id] and not info.held[y.id])
                assert(not body.completed and not goal.rework)
            end
            function noStep(opts)
                local r,info=stage(opts)
                assert(not r.pair and #info.rows==0)
                return r,info
            end
        """)

    def test_ordinary_and_new_copy_prepare_only_the_donor(self):
        self.vm.execute("""
            assert(forecast(x.size,x.personality)==0)
            expectDonor(stage())
            local old=add("archive",body.kind,100)
            old.completed,old.completionToken=true,"abcd1234abcd1234"
            require("build_rework").restart(goal,old,raw,db)
            assert(goal.fresh==old.completionToken and not goal.rework)
            native.a,native.b=native.b,native.a
            expectDonor(stage({edges={},extras={native}}))
            assert(old.completed and old.completionToken=="abcd1234abcd1234")
        """)

    def test_ideal_species_cap_cannot_substitute_for_actual_weak_inputs(self):
        self.vm.execute("""
            x.baseStats,y.baseStats={26,26,26,26,26,26},{26,26,26,26,26,26}
            for _,size in ipairs({"S","L"}) do
                for stat=0,6 do assert(forecast(size,peak.targetNature(stat) or "普通")>0) end
            end
            assert(lookup({x,y}).stage==0)
            local r,info=noStep()
            assert(r.guide.incompatible and not r.guide.nextUids)
            assert(not next(r.guide.held) and not info.held[x.id] and not info.held[y.id])
        """)

    def test_a_dead_end_in_the_first_offer_does_not_hide_another_copy(self):
        self.vm.execute("""
            local alternative=spareOffer()
            local function check()
                for _,edges in ipairs({{native,alternative},{alternative,native}}) do
                    local _,info=stage({edges=edges})
                    local row=assert(info.rows[1],"must check the other king")
                    assert(#info.rows==1 and row.a==alternative.a and row.b==y.id)
                    assert(not info.held[x.id] and not info.held[y.id] and not info.held[alternative.a])
                    assert(not row.buildFinal and row.buildSlot==3)
                end
            end
            x.parents={king,y.kind}
            check()
            x.parents={}
            -- At full stats the branch alone now clears the threshold.
            -- Halve it so only the better king can carry this branch.
            local half={}
            for i,v in ipairs(y.baseStats) do half[i]=v//2 end
            y.baseStats=half
            assert(forecast(x.size,x.personality)==0)
            x.baseStats={26,26,26,26,26,26}
            assert(forecast(x.size,x.personality)>0)
            check()
        """)

    def test_unavailable_or_protected_material_is_never_consumed(self):
        self.vm.execute("""
            for _,key in ipairs({"completed","protected","favorite","party","reserve"}) do
                y[key]=true
                local _,info=noStep()
                assert(not info.held[y.id],key)
                y[key]=false
            end
            noStep({blocked={[body.id]=true}})
            noStep({blocked={[y.id]=true}})
            noStep({claims={[x.id]=true}})
            policy.buildLocks[y.id]=1
            noStep()
            policy.buildLocks[y.id]=nil
            local existing={a=x.id,b="other",buildSlot=2}
            local _,i=stage({rows={existing}})
            assert(#i.rows==1 and i.rows[1]==existing)
            local same={a="a",b="b",buildSlot=3}
            local _,j=stage({rows={same}})
            assert(#j.rows==1 and j.rows[1]==same)
        """)

    def test_requires_live_native_offer_and_successful_reserve_recheck(self):
        self.vm.execute("""
            assert(noStep({edges={}}).guide.incompatible)
            noStep({reject=true})
            noStep({loss=true})
            noStep({resume=true})
            noStep({onlyPairs=true})
            native.routeOnly=true
            noStep()
            native.routeOnly=nil
            native.buildSlot=2
            noStep()
            native.buildSlot=nil
            native.children[1].species=body.kind
            noStep()
            native.children[1].species=king
            y.pairIdentity=nil
            noStep()
            y.pairIdentity="live"
            raw.pairSession=nil
            noStep()
        """)

    def test_wait_for_level_and_do_not_repeat_a_completed_branch(self):
        self.vm.execute("""
            y.level=59
            local _,held=noStep({edges={}})
            assert(held.held[x.id] and held.held[y.id])
            y.level=100
            x.parents={king,y.kind}
            assert(dual.canPair(goal,body,x,policy.buildFamilies))
            assert(peak.predict(goal,body,x,policy.buildFamilies)==peak.goalScore(goal,policy.buildFamilies))
            noStep()
        """)


class MateFollowupBatch(unittest.TestCase):
    def test_material_survives_real_planner_and_review_then_stops_on_a_new_lock(self):
        test_ranch_partner_switch.RanchPartnerSwitch.setUp(self)
        test_ranch_partner_switch.RanchPartnerSwitch.metal_slime(self)
        self.vm.execute("""
            db.species.D.rank,db.species.D.catalogId='B','クリスタルスライム'
            db.species.W.catalogId,db.species.W.rank='ワイトキング','B'
            db.species.Q.catalogId,db.species.Q.rank='いたずらもぐら','G'
            local g=p.builds[1]
            g.redo,g.rework=nil,nil
            body.completed,body.favorite,body.protected,body.completionToken=nil,false,false,nil
            body.level,body.plus=100,50
            db=setmetatable({}, {__index=db})
            R.setCaps(p,db)
            strong.parents,strong.grandparents={},{}
            local other=known(mon('other','Q','b','other'),{},{})
            local function cap(m)
                m.baseStats=stats(9999)
                m.baseStats=assert(require('build_inheritance').base(m,p.buildFamilies))
            end
            cap(body)
            for _,m in ipairs({other,strong}) do
                m.size,m.personality,m.level,m.plus='L',P.targetNature(1),100,0
                cap(m)
            end
            local list={strong,body,weak,other}
            for _,m in ipairs(list) do m.pairIdentity='uid-'..m.id end
            local original=Search.prepare
            function Search.prepare(raw,...)
                raw.pairSession,raw.nativeRoster='live',true
                return original(raw,...)
            end
            function offer(x,y)
                if x==body.id or y==body.id then
                    if x==weak.id or y==weak.id then return {'D'} end
                    return {}
                end
                if x~=weak.id and y~=weak.id then return {'W'} end
                return {}
            end
            local r,rows,s=trial(list)
            assert(#rows==1 and r.body==body.id and r.pair and not r.pair.final)
            local row=rows[1]
            assert(row.buildSlot==1 and row.species=='W' and not row.buildFinal)
            assert(row.a==strong.id and row.b==other.id or row.b==strong.id and row.a==other.id)
            local job=assert(B.prepare(rows,raw,'room',s.policy))
            assert(B.confirm(job,raw,'room') and B.recheck(job,raw))
            other.completed=true
            assert(not B.recheck(job,raw))
        """)
