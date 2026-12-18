"""Replacement guidance must describe a useful offer without authorizing one."""
import unittest

import test_seed_guidance


class ParentGuidance(unittest.TestCase):
    def setUp(self):
        test_seed_guidance.SeedGuidanceTests.setUp(self)
        self.vm.execute("""
            guide=require("build_guidance")
            peak=require("build_peak")
            dual=require("build_dual")
            policy=tasks.forecast(raw,db,settings,{}).policy
            goal=policy.builds[3]
            function read(c,available)
                return guide.replacement(policy,3,db,raw,false,body,mate,c,available)
            end
            function dualExample()
                goal.secondary=5
                body.id,body.level,body.personality="example",1,"勇敢"
                body.parents={"アンドレアル",body.kind}
                body.grandparents={"ギガデーモン","アンドレアル","ジャミ",body.kind}
                body.baseStats={422,321,306,410,419,358}
                mate.kind,mate.level,mate.plus,mate.personality="ジャミ",100,70,"情熱家"
                mate.parents={"ジャミ","ゴースト"}
                mate.baseStats={240,240,240,240,240,240}
                policy.reworkItems={[3]={observed=true,nature=true,size=true}}
                policy.minLevel=60
                local report=assert(cond.assess(policy,3,body,mate,db))
                assert(report.condition.blocked and report.condition.original==169)
                return report
            end
        """)

    def test_replaying_displayed_benchmarks_preserves_progress_and_both_lineages(self):
        self.vm.execute("""
            local r=dualExample()
            local g=assert(read(r.condition))
            assert(g.stage==1 and g.estimate<r.condition.original and g.estimate>0)
            assert(g.kind and g.location~="" and g.text:find(g.location,1,true))
            assert(g.nextParents and g.nextKind and g.text:find(db.species[g.nextKind].name,1,true))
            local m={kind=g.donorKind,parents=g.parents,grandparents=g.grandparents,plus=g.plus,
                level=100,size=g.size,personality=peak.targetNature(g.nature) or "普通",id="new",baseStats=g.targets}
            assert(peak.predict(goal,body,m)==7 and dual.predict(goal,body,m)==9)
            local t=assert(cond.assess(policy,3,body,m,db))
            assert(not t.condition.blocked and t.condition.improving and t.training[body.id]>60)
            assert(t.condition.trainedCost==g.estimate)
            assert(g.text:find("169 → "..g.estimate,1,true))
            assert(peak.predict(goal,body,{kind="ゾーマ",parents=g.parents})<7)
            assert(dual.predict(goal,body,{kind="ほうらい大王",parents=g.parents})<9)
        """)

    def test_guidance_is_localized_idempotent_and_read_only_even_with_reversed_offers(self):
        self.vm.execute("""
            local report=dualExample()
            local c=report.condition
            c.a,c.b=c.b,c.a
            local original=report.detail
            local steps=0
            for _,lang in ipairs(locale.option("").values) do
                locale.set(lang)
                local g=assert(read(c))
                local w=require("build_guidance_text")()
                assert(g.text:find(w[7],1,true) and g.text:find(w[8],1,true),lang)
                assert(g.text:find("7/7",1,true) and g.text:find("9/9",1,true))
                assert(g.name:find(w[1],1,true) and g.text:find(g.donorName,1,true))
                guide.attach(policy,3,db,raw,false,report,{},function() steps=steps+1 end)
                assert(report.detail==g.text.."\\n"..original)
                assert(not report.pair and report.note==report.detail)
            end
            assert(steps>0 and #raw.monsters==2 and body.level==1 and body.baseStats[2]==321)
            assert(body.completed and body.favorite and goal.rework==body.completionToken)
            assert(c.blocked and mate.level==100 and mate.baseStats[2]==240)
        """)

    def test_unverified_mismatched_and_incomplete_data_never_invent_a_route(self):
        self.vm.execute("""
            local c=dualExample().condition
            body.completionUnverified=true
            assert(not read(c))
            body.completionUnverified=nil
            c.a="stale"
            assert(not read(c))
            c.a=body.id
            c.blocked=false
            assert(not read(c))
            c.blocked=true
            body.baseStats[6]=nil
            assert(not read(c))
            body.baseStats[6]=358
            c.cost=nil
            assert(not read(c))
        """)

    def test_protected_stock_and_inactive_rebuild_do_not_grant_new_permissions(self):
        self.vm.execute("""
            local c=dualExample().condition
            local g=read(c)
            local x=add("extra",g.kind,90)
            x.completed=true
            assert(read(c,{x}).text==g.text)
            x.completed=false
            policy.blockedParents={[x.id]=true}
            assert(read(c,{x}).text==g.text)
            policy.blockedParents=nil
            goal.rework="different"
            assert(not read(c,{x}))
        """)

    def test_high_prior_standard_is_not_treated_as_permission_for_a_worse_rebuild(self):
        self.vm.execute("""
            local c=dualExample().condition
            goal.reworkMiss=1
            local g=read(c)
            assert(g.stage==2 and g.text:find(require("build_guidance_text")()[14],1,true))
            assert(not g.text:find("169 → ",1,true))
            assert(body.completed and goal.rework==body.completionToken)
        """)

    def test_cold_family_examples_keep_flexible_keys_and_suppress_unverified_sites(self):
        self.vm.execute("""
            dualExample()
            locale.set("zh-Hans")
            raw.monsters={body}
            policy.buildAnchors={[body.id]=3}
            local function check(database,examples)
                local claims,sections={},{}
                require("scout_builds").append(raw,database,policy,{}, {},claims,sections,false)
                local groups={}
                for _,category in ipairs(sections) do
                    for _,row in ipairs(category.members) do
                        if row.family then
                            local key=row.familyKeys[1]
                            groups[key]=true
                            assert(row.kind=="\\0bf:"..key and row.count==1)
                            if examples then
                                assert(row.name:find("如 ",1,true),row.name)
                                assert(row.location~="按系别捕获" and row.text:find(row.location,1,true))
                                assert(row.action:find("MP 7/7",1,true) and row.action:find("敏捷 9/9",1,true))
                            else
                                assert(row.location=="按系别捕获" and not row.name:find("如 ",1,true))
                            end
                        end
                    end
                end
                assert(groups.beast and groups.undead)
            end
            check(db,true)
            check({species={[body.kind]=db.species[body.kind]}},false)
        """)

    def test_each_acquisition_advances_the_chain_without_releasing_the_originals(self):
        self.vm.execute("""
            local c=dualExample().condition
            local spare={}
            local function take(id)
                for i,m in ipairs(spare) do
                    if m.kind==id then return table.remove(spare,i) end
                end
                error("missing ingredient "..id)
            end
            local resolved
            for i=1,20 do
                local g=assert(read(c,spare))
                assert(g.stage==1 and g.location~="" and g.estimate<c.original)
                local a={id="example"..i,level=100,plus=0,parents={},grandparents={},protected=false}
                if g.kind then
                    a.kind=g.kind
                    raw.registered[a.kind]=true
                    assert(g.text:find(g.location,1,true))
                else
                    a.kind=g.nextKind
                    assert(a.kind and g.nextParents and g.location:find(db.species[a.kind].name,1,true))
                    for j,id in ipairs(g.nextParents) do
                        local m=take(id)
                        a.parents[j]=id
                        a.grandparents[2*j-1],a.grandparents[2*j]=m.parents[1],m.parents[2]
                    end
                    if a.kind==g.donorKind and a.parents[1]==g.parents[1] and a.parents[2]==g.parents[2] then
                        a.plus,a.personality,a.size=g.plus,peak.targetNature(g.nature) or "普通",g.size
                        a.baseStats=g.targets
                        local r=assert(cond.assess(policy,3,body,a,db))
                        assert(r.condition.improving and not r.condition.blocked and r.training[body.id])
                        resolved=true
                        break
                    end
                end
                spare[#spare+1]=a
            end
            assert(resolved and body.completed and raw.monsters[1]==body and raw.monsters[2]==mate)
        """)
