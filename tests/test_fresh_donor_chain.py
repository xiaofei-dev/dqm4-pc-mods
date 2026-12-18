"""A fresh copy can improve through a measured donor without spending its body."""
import unittest

import test_build_mate_followup


class NewCopyDonor(unittest.TestCase):
    def setUp(self):
        test_build_mate_followup.MateFollowup.setUp(self)
        self.vm.execute("""
            -- Exercise donor search in isolation, even for the known upper-bound case.
            package.loaded.seed_certificates={}
            goal=policy.builds[3]
            goal.fresh="0011223344556677"
            goal.redo={[goal.fresh]=true}
            body.kind,goal.species="メタルスライム","メタルスライム"
            body.plus,body.size,body.personality=10,"S","情熱家"
            body.parents={"ゲリュオン",body.kind}
            body.grandparents={"タイムマスター","モヒカント","ゆうれいせんちょう",body.kind}
            body.baseStats={239,811,533,995,1024,773}
            mate.kind,mate.plus,mate.personality="まおうのつかい",50,"普通"
            mate.parents={"スカルドン","よろいのきし"}
            mate.grandparents={"ギガントドラゴン","ナイトウォーカー"}
            mate.baseStats={1087,352,556,459,380,639}
            policy.buildAnchors,policy.buildBodies={},{}
            require("build_roster").setCaps(policy,db)
            goal=policy.builds[3]
            failed=assert(cond.assess(policy,3,body,mate,db))
            assert(failed.condition.blocked and failed.condition.original>0)
            x.kind,x.plus,x.size,x.personality="フェイスボール",50,"S","普通"
            x.parents={"フェイスボール","ぴぴぼう"}
            x.grandparents={"ダークキング","マタンゴ"}
            x.baseStats={1136,494,438,682,561,710}
            y.kind,y.plus,y.size,y.personality="ポイズンリザード",0,"S","普通"
            y.parents,y.grandparents={},{}
            y.baseStats={562,225,315,240,220,275}
            local row=db.species[x.kind]
            native.children={{species=x.kind,name=row.name,rank=require("species_route_graph").grade(row.rank)}}
        """)

    def test_material_improves_score_and_preserves_the_original(self):
        self.vm.execute("""
            local cost,profile,grade=guide.trainedMate(policy,3,body,x,y,native.children[1],
                false,failed.condition.original)
            assert(grade==1 and cost>0 and cost<failed.condition.original)
            local report,info=stage()
            assert(#info.rows==1 and report.pair==info.rows[1])
            local step=info.rows[1]
            assert(step.a==x.id and step.b==y.id and step.species==x.kind)
            assert(step.buildSlot==3 and not step.buildFinal and not body.completed)
            assert(report.detail:find(failed.condition.original.." → "..cost,1,true))
            assert(not guide.trainedMate(policy,3,body,x,y,native.children[1],false,cost))
            local child=assert(cond.assess(policy,3,body,mate,db))
            assert(child.condition.blocked and not child.pair)
        """)

    def test_released_body_still_requires_ordinary_protection_and_fresh_authority(self):
        self.vm.execute("""
            for _,key in ipairs({"completed","protected","favorite","party","reserve","completionUnverified"}) do
                body[key]=true
                noStep()
                body[key]=false
            end
            policy.buildLocks[body.id]=4
            noStep()
            policy.buildLocks[body.id]=nil
            policy.buildAnchors[body.id]=4
            noStep()
            policy.buildAnchors[body.id]=nil
            noStep({loss=true})
            noStep({reject=true})
            noStep({edges={}})
            goal.fresh=nil
            noStep()
        """)

    def test_scout_pays_for_the_missing_input_then_tracks_training_without_a_duplicate(self):
        self.vm.execute("""
            local reports={[3]={body=body.id,condition=failed.condition}}
            raw.monsters={body,mate,x}
            local function ask()
                local sections={}
                require("scout_builds").append(raw,db,policy,{}, {},{},sections,true,reports)
                assert(#sections==1)
                return sections[1].members
            end
            local first=ask()
            local task=assert(first[1])
            assert(task.replacement and task.location~="" and task.uid==body.id)
            assert(task.name:find("抓 ",1,true) and task.portraitKind~=x.kind)
            local m=add("recruit",task.portraitKind,1)
            m.parents,m.grandparents,m.size,m.personality={},{},"S","普通"
            m.baseStats={11,11,11,11,11,11}
            local recruited=ask()
            local training
            for _,r in ipairs(recruited) do
                assert(not r.name:find("抓 ",1,true))
                if r.uid==m.id then training=r.threshold end
            end
            assert(training and training>=policy.minLevel)
            m.level=100
            caps(m)
            local ready=ask()
            assert(#ready==1 and ready[1].replacement and ready[1].portraitKind==x.kind)
            assert(ready[1].location:find(db.species[m.kind].name,1,true))
        """)

    def test_donors_at_the_parent_minimum_can_still_need_extra_training(self):
        self.vm.execute("""
            policy.reworkItems[3]=nil
            for _,m in ipairs({x,y}) do
                m.level=policy.minLevel
                m.baseStats={180,180,180,180,180,180}
            end
            local report,info=noStep()
            local g=assert(report.guide)
            assert(g.training and not g.incompatible and not g.kind)
            assert(info.held[x.id] and info.held[y.id])
            assert(g.training[x.id]>x.level or g.training[y.id]>y.level)
            x.level,y.level=100,100
            caps(x)
            caps(y)
            local r,batch=stage()
            assert(r.pair and #batch.rows==1 and not r.pair.buildFinal)
        """)

    def test_an_eligible_alternative_survives_a_rejected_first_review(self):
        self.vm.execute("""
            local spare=add("second",x.kind,x.level)
            for k,v in pairs(x) do if k~="id" then spare[k]=v end end
            spare.pairIdentity="live-second"
            local other={a=spare.id,b=y.id,children=native.children}
            local trials=0
            local opts=setmetatable({edges={native,native,other}}, {__index=function(_,k)
                if k=="reject" then trials=trials+1;return trials==1 end
            end})
            local r,batch=stage(opts)
            assert(trials==2 and #batch.rows==1 and r.pair.a==spare.id)
            assert(not batch.held[x.id] and not r.pair.buildFinal)
        """)

    def test_field_task_uses_the_verified_material_recipe_before_a_provisional_failure(self):
        self.vm.execute("""
            local r=stage()
            assert(r.preparedMate and not r.pair.final)
            local f=tasks.forecast(raw,db,settings,{})
            f.policy,f.wantedRoute.buildPolicy,f.prefsGeneration=policy,policy,settings.generation
            local claims={}
            local sections=tasks.sections(raw,db,f.wanted,f.wantedRoute,true,claims)
            tracker.remember({search=f,rows={}},{scoutClaims=claims,routeNotice={scouting=true,sections=sections}},true)
            assert(sync(r))
            local m=only(tracker.remaining(raw,true,true))
            assert(m.nextPair and m.uid==x.id and m.mateUid==y.id and m.action:find("F6"))
            assert(m.location:find("#"..x.id,1,true) and m.location:find("#"..y.id,1,true))
            assert(m.location:find("→ "..db.species[x.kind].name,1,true))
            assert(sync({}))
            for _,item in ipairs((tracker.remaining(raw,true,true) or {}).items or {}) do
                assert(not item.nextPair)
            end
        """)
