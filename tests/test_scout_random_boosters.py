"""A shared high-tier talent does not pay two independent builds."""
import unittest

import test_scout_builds


class RandomBoosterTasks(unittest.TestCase):
    def setUp(self):
        test_scout_builds.BuildScouting.setUp(self)
        self.vm.execute("""
            locale=require("synth_locale")
            locale.set("zh-Hans")
            gold="ゴールデンスライム"
            w1,w2,w3,w4="かしこさアップ１","かしこさアップ２","かしこさアップ３","かしこさアップ４"
            function person(uid,kind,level,...)
                local m=add(uid,kind,level)
                m.skills={}
                for i,id in ipairs({...}) do m.skills[i]={id=id,points=0} end
                return m
            end
            function duplicate()
                build(1,gold,w4,w3,w2)
                build(4,gold,w4,w3,w2)
            full=person("full",gold,100,w4,w3,w2)
                person("partial",gold,100,w4,w3,"other")
            end
            function check(items,n)
                local found
                for _,r in ipairs(items or {}) do
                    if r.mode=="talent" then
                        assert(not found and r.count==n and r.name=="智力提升1",r.name)
                        assert(r.location=="枯木平原" and r.action:find("随机") and r.action:find("巨鸦"))
                        assert(r.portraitKind=="おおがらす" and r.kind~=r.portraitKind)
                        found=true
                    end
                end
                assert((n>0)==(found==true))
            end
        """)

    def test_duplicate_slot_hud_requires_the_talent_not_just_the_species(self):
        self.vm.execute("""
            duplicate()
            check(refresh().items,1)
            person("wrong","おおがらす",100,"other")
            check(tracker.remaining(raw,true).items,1)
            check(refresh().items,1)
            local good=person("random","マンドラ",5,w1)
            local items,claims=plan(false)
            check(items,0)
            assert(claims.owners[good.id] and claims.buildNeeds[w1])
            expect(refresh(),good.kind,1,good.id)
            good.level=29
            local list=refresh()
            check(list and list.items,0)
            good.completed=true
            check(plan(false),1)
        """)

    def test_workshop_missing_leaf_and_field_lower_tier_do_not_duplicate(self):
        self.vm.execute("""
            duplicate()
            full.completed=true
            settings.builds[1]=nil
            db.maxPoints={[w1]=85,[w2]=200,[w3]=200,[w4]=200}
            db.evolutions={[w1]=w2,[w2]=w3,[w3]=w4}
            db.skills={}
            for i,id in ipairs({w1,w2,w3,w4}) do
                db.skills[id]={catalogId="かしこさアップ"..i,name="智力提升"..i}
            end
            db.recipeGroups={}
            check(plan(false),1)
            local _,text=require("build_donors").blocked({w2},db,{w1},raw,false,settings)
            assert(text:find("智力提升2") and text:find("智力提升1") and text:find("随机"))
            person("donor","マンドラ",40,w1)
            check(plan(false),0)
        """)

    def test_one_source_for_multiple_tiers_and_no_direct_scout_of_tier_two(self):
        self.vm.execute("""
            build(1,gold,w2,w3,w4)
            build(4,gold,w4,w3,w2)
            local a=person("a",gold,100,"other")
            person("b",gold,100,"other")
            check(plan(false),2)
            a.skills={{id=w1}}
            check(plan(false),1)
            local sections={}
            require("scout_talents").append(raw,db,settings,nil,{
                buildTalentCounts={[w2]=1},external={[w2]=1}},sections,false)
            local r=sections[1].members[1]
            assert(r.name=="智力提升1 → 智力提升2" and r.action:find("随机"))
        """)

    def test_unprotecting_a_lower_tier_carrier_replaces_the_capture_task(self):
        self.vm.execute("""
            duplicate()
            local spare=person("spare","マンドラ",12,w1)
            spare.favorite=true
            local items,claims=plan(false)
            check(items,1)
            local T=require("scout_talents")
            local watched=T.watch(raw,db,settings,nil,claims.buildNeeds)
            spare.favorite=false
            assert(T.changed(watched,spare,settings))
            check(plan(false),0)
        """)

    def test_unfunded_marked_booster_still_needs_an_eligible_source(self):
        self.vm.execute("""
            settings.protectTeam,settings.protectFavorite=false,false
            db.maxPoints={[w1]=100,[w2]=150}
            build(1,gold,w2,w3,w4)
            person("body",gold,100,w3,w4)
            local marked=person("marked","マンドラ",100,w1)
            marked.unspent=200
            local T=require("scout_talents")
            for _,flag in ipairs({"favorite","party","reserve"}) do
                marked[flag]=true
                marked.skills[1].points=0
                local items,claims=plan(false)
                check(items,1)
                assert(claims.buildNeeds[w1] and not claims.owners[marked.id])
                local watched=T.watch(raw,db,settings,nil,claims.buildNeeds)
                assert(not T.changed(watched,marked,settings))
                marked[flag]=false
                assert(T.changed(watched,marked,settings))
                check(plan(false),0)
                marked[flag]=true
                marked.skills[1].points=99
                check(plan(false),1)
                marked.skills[1].points=100
                check(plan(false),0)
                marked[flag]=false
            end
            marked.favorite=true
            marked.skills[1].points=0
            check(refresh().items,1)
            person("wrong","おおがらす",100,"other")
            check(refresh().items,1)
            local correct=person("donor","おおがらす",5,w1)
            local items,claims=plan(false)
            check(items,0)
            assert(claims.owners[correct.id] and not claims.owners[marked.id])
            expect(refresh(),correct.kind,1,correct.id)
            correct.completed=true
            check(plan(false),1)
            assert(marked.unspent==200 and marked.skills[1].points==0)
        """)

    def test_assigned_body_can_pass_an_exact_tier_without_funding_an_upgrade(self):
        self.vm.execute("""
            settings.protectTeam=false
            db.maxPoints={[w1]=100}
            build(1,gold,w2,w3,w4)
            local body=person("body",gold,100,w1,w3,w4)
            body.reserve=true
            check(plan(false),1)
            local donors=require("build_donors")
            local compact={skills={w1,w3,w4},points={99,0,0}}
            assert(donors.needsInvestment(db,compact,1))
            compact.points[1]=100
            assert(not donors.needsInvestment(db,compact,1))
            body.skills[1].points=100
            check(plan(false),0)
            body.skills[1].points=0
            build(1,gold,w1,w3,w4)
            check(plan(false),0)
        """)

    def test_stalled_ranches_offer_a_source_until_the_upgrade_can_be_funded(self):
        self.vm.execute("""
            -- Reduced roster at each of the six stalls, after the partial
            -- body was assembled. Keep the raw FNames used in the ranch.
            local hp,mp="HPアップ１","ＭＰアップ１"
            local mp3,mp4,hp4="MPアップ３","MPアップ４","HPアップ４"
            db.maxPoints={[hp]=100,[mp]=100,[mp3]=150,[mp4]=200,[hp4]=200}
            settings.protectFavorite,settings.protectTeam=false,false
            local cases={
                {202,"ダッシュラン","ケミカルゼリー","favorite",mp,hp4,"守護神","HPアップ３"},
                {328,"おにぎりスライム","スライムブレス","favorite",hp,mp4,mp3,"MPアップ２"},
                {564,"プテラノドン","たけやりへい","favorite",hp,"ドルマゲス",mp4,mp3},
                {771,"おばけキノコ","バブルスライム","party",hp,"ゾーマ",mp4,mp3},
                {1303,"おおにわとり","はぐれメタル","favorite",hp,mp4,mp3,"異常回復"},
                {1331,"あばれこまいぬ","ももんじゃ","favorite",hp,mp4,mp3,"かしこさアップ２"}
            }
            for _,case in ipairs(cases) do
                local number,kind,carrier,flag,root=table.unpack(case)
                raw.monsters={}
                build(1,kind,mp3,mp4,hp4)
                person("body",kind,100,table.unpack(case,6))
                local old=person("old",carrier,100,root)
                old[flag],old.unspent=true,200
                local function checkSource(expected)
                    local count=0
                    for _,task in ipairs(plan(false)) do
                        if task.mode=="talent" then
                            assert(task.portraitKind==(root==hp and "コドラ" or "メーダ"),number)
                            count=count+task.count
                        end
                    end
                    assert(count==expected,number)
                end
                checkSource(1)
                old.skills[1].points=100
                checkSource(0)
                old.skills[1].points=0
                person("fresh","マンドラ",100,root)
                checkSource(0)
            end
        """)

    def test_each_lower_carrier_can_only_pay_one_slot_and_exact_claims_win(self):
        self.vm.execute("""
            build(1,gold,w4,w3,w2)
            build(4,d,w1)
            person("gold",gold,100,w4,w3)
            person("second",d,100,"other")
            person("exact","マンドラ",40,w1)
            check(plan(false),1)
            local other=person("other","おおがらす",45,w1)
            check(plan(false),0)
            check(plan(false,{other=true}),1)
            other.favorite=true
            check(plan(false),1)
            other.favorite=false
            settings.builds[4].skills={w2}
            check(plan(false),0)
            other.completed=true
            check(plan(false),1)
        """)

    def test_all_booster_hints_are_localized_and_never_fixed_sources(self):
        self.vm.execute("""
            local donors=require("build_donors")
            for _,code in ipairs({"en","zh-Hans","zh-Hant","ja","ko","de","es","it","fr"}) do
                locale.set(code)
                for _,stem in ipairs({"かしこさ","攻撃力","守備力","すばやさ","ＭＰ","ＨＰ"}) do
                    local id=stem.."アップ１"
                    local action,area,kind=donors.randomHint(db,id)
                    assert(action and action:find(db.species[kind].name) and area~="")
                    if code=="en" then assert(action:find("random")) end
                    assert(#donors.sources(db,id,raw,false)==0)
                end
                assert(not donors.randomHint(db,"聖なる吹雪SP"))
            end
        """)
